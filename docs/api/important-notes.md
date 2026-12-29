# SDK Architecture Notes

## Three-Layer Architecture

The SDK acts as middleware between Server and Robot/Indicator:

```
Server ↔ SDK ↔ Robot/Indicator (Developer's EA or Custom Indicator Code)
```

- **Server ↔ SDK**: HTTP/JSON communication with JWT authentication over endpoints under `TMKR_API_BASE_URL` (e.g. `https://api.themarketrobo.com`)
- **SDK ↔ Robot/Indicator**: Internal MQL4/MQL5 callbacks and method calls
- **Robot/Indicator**: Developer's EA or Custom Indicator code; Robots use configuration objects (`IRobotConfig`), Indicators do not

---

## API Endpoints (SDK Implementation)

The SDK sends requests to the following paths **relative to the base URL** (no leading slash in constant; endpoints are concatenated). All are POST with `Content-Type: application/json`.

| Purpose    | Endpoint           | Auth / body |
|-----------|--------------------|-------------|
| Start     | `/robot/start`     | API key in body; SDK sends a special Authorization value for gateway (e.g. `api-key-start`) |
| Heartbeat | `/robot/heartbeat` | `Authorization: Bearer <jwt>`; body: sequence, timestamp, dynamic_data, optional config/symbol results, and deals and positions while the server asks for them (Robots only) |
| Refresh   | `/robot/refresh`   | `Authorization: Bearer <current_jwt>`; body: `{ "jwt_token": "...", "static_fields": { "account_trade_mode": "..." } }` |
| End       | `/robot/end`       | `Authorization: Bearer <jwt>`; body: reason, final_stats (the token names the session) |

---

## Key Design Principles

### 1. Parameter Separation

| Parameter | Provider | Location | Notes |
|-----------|----------|----------|--------|
| `robot_version_uuid` / `indicator_version_uuid` | Programmer | Constructor (hardcoded) | Same UUID field name in API; Indicators use one-arg constructor |
| `IRobotConfig` schema | Programmer | `define_schema()` (Robots only) | Indicators do not use config |
| `api_key` | Customer | Input parameter | Required for both EAs and Indicators |
| `magic_number` | Customer | Input parameter (Robots only) | Indicators omit; SDK sends 0 in static_fields for indicators |
| `base_url` | SDK | `TMKR_API_BASE_URL` in CSDKConstants.mqh | Not configurable |

**Indicators:** The SDK does **not** send `magic_number` or `session_symbols` on `/robot/start`; it does not validate or receive `robot_config`; config/symbol change requests are disabled and not sent in heartbeats.

### 2. Configuration Management

- **Schema Definition**: Programmer defines field types, constraints, and validation in code using `CConfigField` and `CConfigSchema` (Robots only)
- **Server Sync**: SDK validates that all schema fields exist in server config on `/start` (Robots only; Indicators skip this)
- **Partial Updates**: Heartbeat responses may contain change requests; Robots apply and report results in the next heartbeat
- **Validation**: Each parameter change is validated against the schema before applying (Robots only)
- **Notification**: Robot is notified via `on_config_changed()` callback after validation (Indicators do not receive this)

### 3. Token Management

- **JWT Payload**: Unencrypted; robot/indicator can read `exp` claim locally (base64-decode payload)
- **Proactive Refresh**: SDK refreshes token **before** expiration (configurable threshold)
- **Default threshold**: **60 seconds** before expiration (`TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD` in CSDKConstants.mqh); configurable via `set_token_refresh_threshold(seconds)` (range 60–3600)
- **No Signing by Robot**: Robot/Indicator never modifies or signs JWT
- **Upper limit**: SDK never refreshes earlier than at half of the token's life, so a longer threshold does not make it refresh more often
- **Token's life**: The token says how long it lives; SDK counts that time from the moment the token arrived. The computer's clock and time zone do not matter

### 4. Data Persistence

- **Kept Heartbeat**: A heartbeat that the server did not confirm is kept and sent again ([When the Connection Fails](#when-the-connection-fails))
- **Change Results**: Config/symbol change results are included in heartbeat until server confirms (Robots only)
- **Trade Report**: A deal is sent until the server acknowledges its ticket: at most 50 in a heartbeat, lowest ticket first, and none in the heartbeat after a failed one (Robots only, since v1.6.0; [what is sent](robot-heartbeat-endpoint-flow.md#trades-expert-advisors-only))
- **Sequence Numbers**: Monotonically increasing; not incremented until server confirms (200 response)

### 5. Heartbeat Interval

- **Server-Specified**: Server may return `heartbeat_interval_seconds` in heartbeat response; SDK applies it
- **Maximum Limit**: SDK enforces **300 seconds** (5 minutes) maximum (`TMKR_MAX_HEARTBEAT_INTERVAL`)
- **Timing**: SDK counts the interval with the terminal's tick counter (**`GetTickCount()`**), not with a clock: heartbeats go on when the market is closed (weekends/holidays), and a change of the computer's time or time zone changes nothing
- **Default**: `TMKR_DEFAULT_HEARTBEAT_INTERVAL` is 60 seconds if server does not specify

---

## Robot vs Indicator Behavior

| Feature | Robot (EA) | Indicator |
|--------|------------|-----------|
| `/robot/start` payload | Sends magic_number, session_symbols, full static_fields | Omits magic_number and session_symbols; static_fields with expert_magic 0 |
| robot_config | Validated on start; receives change requests | Not used |
| Heartbeat | Sends config_change_results, symbols_change_results when pending; deals and positions while the server asks | Omits all four; no change requests |
| Termination (session end, server request, no heartbeat that succeeds for three intervals, or a refused token refresh) | Calls `ExpertRemove()` | 3-layer secure termination: tries `ChartIndicatorDelete`, then functional death (hides draws, blocks calc), then persistent kill file |
| Callbacks | `on_config_changed()`, `on_symbol_changed()` | Not used |

---

## SDK Process Summary

### On `/robot/start`:
1. (Optional) Wait for account data (`wait_for_account_data` up to 10 seconds) so balance/equity are non-zero when available
2. Collect static fields using MQL4/MQL5 `AccountInfo*()`, `TerminalInfo*()` functions (the few MQL5-only properties — `ACCOUNT_MARGIN_MODE`, `TERMINAL_X64`, certain `SYMBOL_*` strings — are gracefully omitted on MQL4 via `TMR_Platform.mqh`); for Indicators use magic 0 in static_fields
3. Build payload: api_key, robot_version_uuid, sdk_version, (magic_number and session_symbols for Robots only), account_currency, initial_balance, initial_equity, static_fields
4. Send POST to `/robot/start` with API key in body and special Authorization header
5. On success: store session_id (string or number), JWT, expires_in; for Robots validate initial robot_config; for Indicators mark session active immediately. A Robot that cannot use the server's settings ends the session at once and refuses the start (`TMKR-9010`)
6. Process any initial robot_config_change_request and session_symbols_change_request (Robots only)
7. Start timer for heartbeats

### On `/robot/heartbeat`:
1. When the token is due for a refresh, call `/robot/refresh` first. A refresh that fails does not hold the heartbeat back
2. Build payload: sequence (m_sequence + 1), timestamp (ISO 8601), dynamic_data; for Robots add config_change_results and symbols_change_results when pending, and deals and positions while the server asks for them
3. Send POST to `/robot/heartbeat` with Bearer token
4. On 200: increment sequence, start the next interval, clear pending results (Robots), process heartbeat_interval_seconds, termination_requested (status + termination_reason), robot_config_change_request, session_symbols_change_request, telemetry (Robots only)
5. On 409: handle sequence error (context.expected_sequence or context.current_sequence), sync sequence, keep the waiting heartbeat with only its sequence replaced, and send it again at the next timer step, about a second later. A second 409 in a row waits for the interval. A 5xx or a transport failure keeps the heartbeat too: it is sent again one interval later with the change results it carries (sdk-mql5-lib #38), and without its deals and positions

### On `/robot/refresh`:
1. Send current JWT in body as `jwt_token` and as `Authorization: Bearer <current_jwt>`; say in `static_fields` what kind of account the terminal is logged in to now
2. POST to `/robot/refresh`
3. On 200: store new JWT from response; fire token refresh event
4. SDK uses **JWT-only** refresh (no api_key + session_id fallback in current implementation)
5. On no answer or a server error: try again every 30 seconds. On a refusal: end the session and give the server's reason ([When the Connection Fails](#when-the-connection-fails))

### On `/robot/end`:
1. Build payload: reason, final_stats (CFinalStats: total_trades, winning_trades, losing_trades, total_pnl, max_drawdown, session_duration_minutes, last_error, shutdown_reason); for Robots add the last deals while the server asks for them there
2. Fire termination start event; send POST to `/robot/end` with Bearer token
3. On success: mark session inactive
4. Fire termination end event; its `success` says whether the server confirmed the end. An end that failed is sent a second time, with the same reason, and without the deals when the server refused it: by a Robot before it leaves the chart, by an Indicator when it is unloaded
5. Clear all SDK state

A Robot that MetaTrader has told to stop sends no end, because the terminal sends nothing for it any more: see [A Robot That MetaTrader Stops](robot-end-endpoint-flow.md#a-robot-that-metatrader-stops).

---

## When the Connection Fails

One request that fails does not end a session. The SDK tries again, and the product goes on meanwhile: a Robot trades, an Indicator draws.

| What fails | What the SDK does | When it gives up |
|---|---|---|
| A heartbeat gets no answer, or any answer but 200 | Keeps the heartbeat and sends it again one interval later, with the change results it carries | When no heartbeat has succeeded for three intervals: 180 seconds with the usual interval of 60 seconds. The alert says that the connection was lost (`TMKR-4002`), and the product leaves the chart. `set_max_heartbeat_failure_intervals()` changes the three |
| A token refresh gets no answer, a server error (5xx), 408, 429, or a 200 without a token | Tries again every 30 seconds. Heartbeats go on | 300 seconds after the token's end, also with `TMKR-4002` |
| The server refuses a token refresh (any other 4xx) | Does not try again | At once. The product leaves the chart, and the journal gives the server's reason (`TMKR-6002`) |
| All sessions of the licence are in use at the start (409 with `TMKR-4004`) | Tells the customer and tries again every 60 seconds. A Robot waits inside `on_init()`; an Indicator draws meanwhile and starts from its timer | After 7 minutes |
| A Robot's start gets no answer (`TMKR-3020`) | The same: it waits inside `on_init()` and tries again every 60 seconds | After 7 minutes. At once when the server's address is not in the terminal's list of allowed URLs (`TMKR-3001`) |
| Any other start fails | Does not try again: `on_init()` tells the customer the reason | At once |

- **Your positions**: The SDK never opens, changes or closes a position or an order. What becomes of them when the Robot leaves the chart is up to your own code.
- **Callback**: `on_termination_requested()` is called only when the server asks for the end, not when the connection is lost.

---

## Error Response Requirements

All errors should specify:
- **Error code**: Machine-readable identifier (e.g., `TOKEN_EXPIRED`)
- **Message**: Human-readable description
- **Action required**: What the robot/user should do
- **Details**: Additional context (e.g., expired_at timestamp)

This enables the SDK to handle errors appropriately without guessing.

---

## Feature Toggles (Robots only)

The SDK supports disabling optional features:

```cpp
robot.set_enable_config_change_requests(false);  // Refuse config changes
robot.set_enable_symbol_change_requests(false);  // Ignore symbol changes
```

When disabled:
- **Config changes** are refused: the next heartbeat answers with `all_rejected` and the error code `READ_ONLY_FIELD`, so the customer reads why nothing changed
- **Symbol changes** are ignored: no result is sent
- Neither callback is fired

Indicators have these effectively disabled by default (config/symbol managers disabled).

---

## Naming Conventions

The SDK follows MQL4/MQL5 style:
- Classes: `CTMKR_` prefix (e.g., `CTMKR_RobotBase`, `CTMKR_Context`)
- Interfaces: `ITMKR_` prefix (e.g., `ITMKR_RobotConfig`, `ITMKR_SymbolGate`)
- Methods: `snake_case` (e.g., `on_init`, `on_config_changed`, `get_token`)
- Constants: `TMKR_` prefix, `UPPER_CASE` (e.g., `TMKR_API_BASE_URL`, `TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD`)

The names from before the prefix still work: `CTheMarketRobo_Base`, `IRobotConfig`, `SDK_API_BASE_URL` and the others in `TMKR_Compat.mqh`.
