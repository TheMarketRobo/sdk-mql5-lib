# Trading Robot /heartbeat Endpoint - Complete Flow Documentation

## Overview
This document provides a comprehensive explanation of the `/heartbeat` endpoint flow for trading robots in the serverless trading robot control system. The `/heartbeat` endpoint serves as the primary communication channel between an active robot session and the server, handling telemetry updates, configuration changes, and symbol management. This refactored version implements cache-based JWT validation and handles robot-side response caching for improved reliability.

## Table of Contents
1. [Robot Request Data Structure](#robot-request-data-structure)
2. [Server Processing Flow](#server-processing-flow)
3. [Configuration Change Processing](#configuration-change-processing)
4. [Symbol Change Processing](#symbol-change-processing)
5. [Database Operations](#database-operations)
6. [Security and Authentication](#security-and-authentication)
7. [Response Structure](#response-structure)
8. [Error Scenarios](#error-scenarios)
9. [Data Flow Diagrams](#data-flow-diagrams)
10. [SDK Process for Robot](#sdk-process-for-robot)

## Robot Request Data Structure

### HTTP Request Format

**Endpoint:** `POST {TMKR_API_BASE_URL}/robot/heartbeat`  
(e.g. `POST https://api.themarketrobo.com/robot/heartbeat`)  
**Authorization:** `Bearer <jwt_token>`  
**Content-Type:** `application/json`

### Request Body Structure

```json
{
  "sequence": "integer (required, monotonic incrementing)",
  "timestamp": "string (required, ISO 8601 timestamp)",
  "dynamic_data": {
    "account_balance": 10000.50,
    "account_equity": 10125.30,
    "account_margin": 250.00,
    "account_margin_free": 9875.30,
    "account_margin_level": 4050.12,
    "balance_profit": 125.30,
    "equity_profit": 125.30,
    "balance_drawdown": 0.0,
    "equity_drawdown": 0.0
  },
  "config_change_results": {
    "request_id": "42",
    "status": "all_accepted",
    "results": [
      {
        "field_name": "max_trades_per_day",
        "requested_value": 25,
        "accepted": true,
        "applied_value": 25
      }
    ]
  },
  "symbols_change_results": {
    "request_id": "43",
    "status": "partially_accepted",
    "results": [
      {
        "symbol": "EURUSD",
        "requested_active_to_trade": true,
        "accepted": true,
        "applied_active_to_trade": true
      },
      {
        "symbol": "GBPJPY",
        "requested_active_to_trade": true,
        "accepted": false,
        "error_code": "SYMBOL_NOT_FOUND",
        "error_message": "Symbol not found in session"
      }
    ]
  },
  "deals": [
    {
      "ticket": "123456789",
      "time": "2026-12-21T10:01:01",
      "symbol": "EURUSD",
      "type": "sell",
      "entry": "out",
      "volume": 0.10,
      "price": 1.08512,
      "commission": -0.35,
      "swap": 0,
      "fee": 0,
      "profit": 12.50,
      "position_id": "123456700",
      "reason": "tp"
    }
  ],
  "positions": [
    {
      "ticket": "123456790",
      "symbol": "EURUSD",
      "type": "buy",
      "volume": 0.20,
      "open_price": 1.08400,
      "profit": -1.25
    }
  ]
}
```

### Key Request Fields

#### Required Fields
- **`sequence`**: Monotonic counter (must be > previous sequence)
- **`timestamp`**: The trade server's time in ISO 8601 format. Nothing is timed by it
- **`dynamic_data`**: Real-time account and performance data

#### Dynamic Data Object
The robot sends comprehensive real-time trading data:

**Account Information:**
- `account_balance`: Current account balance (decimal 18,2)
- `account_equity`: Current account equity (decimal 18,2)
- `account_margin`: Used margin amount (decimal 18,2)
- `account_margin_free`: Available free margin (decimal 18,2)
- `account_margin_level`: Margin level percentage (decimal 18,2)

**Performance Metrics:**
- `balance_profit`: Profit/loss based on account balance (decimal 18,2, default: 0)
- `equity_profit`: Profit/loss based on account equity (decimal 18,2, default: 0)
- `balance_drawdown`: Maximum drawdown from peak balance (double, default: 0)
- `equity_drawdown`: Maximum drawdown from peak equity (double, default: 0)

#### Change Results Objects (Expert Advisors only)
For **Custom Indicators** the SDK does **not** include `config_change_results` or `symbols_change_results` in the heartbeat payload. For **Expert Advisors** only:

**Config Change Results:**
- `request_id`: The `id` of the change request that this answers
- `status`: Overall status (`all_accepted`, `all_rejected`, `partially_accepted`)
- `results`: Array of result items, each containing:
  - `field_name`: Configuration parameter name
  - `requested_value`: Value that was requested, as the server sent it
  - `accepted`: Boolean indicating if change was accepted
  - `applied_value`: The value the setting holds now, with the setting's own type (accepted changes only)
  - `error_code`: `INVALID_VALUE`, or `READ_ONLY_FIELD` when the robot has switched config changes off (refused changes only)
  - `error_message`: Human-readable reason (refused changes only)

**Symbols Change Results:**
- `request_id`: The `id` of the change request that this answers
- `status`: Overall status (`all_accepted`, `all_rejected`, `partially_accepted`)
- `results`: Array of result items, each containing:
  - `symbol`: Trading symbol identifier
  - `requested_active_to_trade`: Requested activation status
  - `accepted`: Boolean indicating if change was accepted
  - `applied_active_to_trade`: Actual status after the request: the old one when it was refused, absent for a symbol that is not in the session
  - `error_code`: `SYMBOL_NOT_FOUND`, `SYMBOL_NOT_TRADED` or `SYMBOL_UNAVAILABLE` (refused changes only)
  - `error_message`: Human-readable reason (refused changes only)

#### Trades (Expert Advisors only)
Since SDK v1.6.0. `deals` and `positions` are sent together, and only while the server's last answer said `telemetry.deals: true` ([Trade Report](#trade-report-robots-only)). Otherwise neither key is present and the heartbeat does not read the trade history. An empty array means there is nothing to list. Both keys are also left out while the terminal has had no quote yet, because it does not know the server's time.

Only trades that carry this robot's magic number are listed. A comment, a manual trade or another robot's trade is never sent, and a robot whose magic number is 0 lists nothing. Two robots with the same magic number on one account cannot be told apart: each lists the trades of both.

**`deals`:** the deals of this session that the server has not acknowledged yet, lowest ticket first, at most 50.
- `ticket`, `position_id`: decimal strings, because a 64-bit number does not fit a JSON number
- `time`: trade-server time, with no time zone
- `symbol`
- `type`: `buy` or `sell`
- `entry`: `in`, `out`, `inout` (a reversal) or `out_by` (closed by an opposite position)
- `volume`: lots
- `price`
- `commission`, `swap`, `fee`, `profit`: account currency
- `reason`: `client`, `mobile`, `web`, `expert`, `sl`, `tp`, `so` (stop out), `rollover`, `vmargin`, `split` or `unknown`

**A position can show an entry and no exit.** A MetaTrader 5 deal carries the magic number of whoever made it. When the customer or another program closes the robot's position, that exit is not the robot's deal, and it is not sent.

**A deal can arrive in two sessions.** For this list a session starts at the terminal's last quote. A deal made in that second or later is listed, even if the session before has sent it already. Count deals by account and ticket, not by session.

MetaTrader 4 has orders, not deals. A closed order is sent as the deal that closed it: `type` is the opposite of the order's, `entry` is `out`, `position_id` is the order's ticket, `commission` covers both sides, `fee` is 0 and `reason` is `unknown`. The order keeps the robot's magic number whoever closes it, so an order closed by hand is sent. The SDK sees only the closed orders that the terminal's Account History tab shows; an order outside the period chosen there is not sent.

**`positions`:** the open positions, at most 200, whenever they were opened. `profit` is the floating profit without swap. A netting account has one position per symbol, whoever trades it. One that somebody else has added to is left out, because its volume and profit are not the robot's alone. So a position missing from the list is no proof that it closed.

**For the robot's own code:** while the report is on, every heartbeat calls `HistorySelect()` and `PositionGetTicket()` (MQL4: `OrderSelect()`), which replace an earlier selection. Select in the same event that reads, and in `OnTimer()` only after the SDK's `on_timer()` has returned.

## Server Processing Flow

### Step 1: Cache-Based JWT Validation
The server validates the JWT token using cache-based validation:
1. Verify JWT signature and structure using Secrets Manager secret
2. Check JWT expiration locally
3. Check cache for API key validation
4. Verify license expiration from cache

If validation fails, appropriate error response is returned.

### Step 2: Session and Sequence Validation
The server validates:
- Session exists and is active
- Session belongs to authenticated license
- Sequence number is greater than current stored sequence (prevents replay attacks)
- Session hasn't been terminated

### Step 3: Dynamic Data Update
The server updates the session record with:
- `last_heartbeat_at`: Current timestamp
- `dynamic_data`: Complete JSON payload from robot
- `sequence`: Updated sequence number
- `updated_at`: Database update timestamp

### Step 4: Configuration Change Processing
If `config_change_results` is provided:
- **Accepted Changes**: Update `sessions.robot_config` with applied values, log successful application, clear the change request
- **Rejected Changes**: Log rejection reasons, clear the change request. A refusal is an answer: the server does not ask again

### Step 5: Symbol Change Processing
If `symbols_change_results` is provided:
- **Accepted Changes**: Update `sessions.session_symbols` with new active states, log successful application, clear the change request
- **Rejected Changes**: Log rejection reasons, clear the change request. A refusal is an answer: the server does not ask again

### Step 6: Pending Changes Check
The server checks for a configuration or symbol change request that waits for this session, and returns it to the robot. It returns the request with every heartbeat until the robot answers it.

### Step 7: Session Event Logging
The server logs heartbeat events including:
- Heartbeat received
- Config changes accepted/rejected
- Symbol changes accepted/rejected
- Sequence validation failures

### Step 8: Cache Update
The server updates Redis cache with latest session data including last heartbeat timestamp, sequence number, and dynamic data.

## Configuration Change Processing

### Accepted Configuration Changes
When configuration changes are accepted:
- Update `sessions.robot_config` with applied values
- Log successful application in `session_events`
- Clear the change request

### Rejected Configuration Changes
When configuration changes are rejected:
- Log rejection reasons in `session_events`
- Clear the change request

**Rejection Reasons:**
- `INVALID_VALUE`: the robot's `validate_field()` does not take the value; `error_message` is the reason it gives
- `READ_ONLY_FIELD`: the robot does not accept changes to its settings while it is running

## Symbol Change Processing

### Accepted Symbol Changes
When symbol changes are accepted:
- Update `sessions.session_symbols` with new active states
- Log successful application in `session_events`
- Clear the change request

### Rejected Symbol Changes
When symbol changes are rejected:
- Log rejection reasons in `session_events`
- Clear the change request

**Symbol Rejection Reasons:**
- `SYMBOL_NOT_FOUND`: the symbol is not one of the session's symbols
- `SYMBOL_NOT_TRADED`: the robot's symbol gate refused the change ([`ITMKR_SymbolGate`](../API_REFERENCE.md#itmkr_symbolgate-interface))
- `SYMBOL_UNAVAILABLE`: the terminal could not add the symbol to its Market Watch

## Database Operations

### Heartbeat Update
The server updates the session record with dynamic data, sequence number, and last heartbeat timestamp.

### Configuration Update
When configuration changes are accepted, the server updates `sessions.robot_config` with new values.

### Symbol Update
When symbol changes are accepted, the server updates `sessions.session_symbols` with new active states.

### Change Request Clearing
When changes are fully processed, the server clears the change request fields.

## Security and Authentication

### Cache-Based JWT Token Validation
The server validates JWT tokens using:
1. JWT secret from Secrets Manager (cached)
2. JWT signature verification
3. Cache lookup for API key validation
4. License expiration check from cache

### Session Context Verification
The server verifies session context by checking:
- Session exists in database
- Session is marked as active
- Session belongs to authenticated license

### Sequence Replay Protection
The server validates sequence numbers to prevent replay attacks:
- Sequence must be strictly greater than current stored sequence
- Rejects duplicate or out-of-order sequences
- Logs security events for replay attempts

## Response Structure

### Successful Response (200 OK)

```json
{
  "status": "success",
  "sequence": 12345,
  "server_timestamp": "2024-01-15T10:29:47.123Z",
  "heartbeat_interval_seconds": 60,
  "robot_config_change_request": {
    "id": "42",
    "request": [
      {
        "field_name": "max_trades_per_day",
        "new_value": 30
      },
      {
        "field_name": "stop_loss_pips",
        "new_value": 12
      }
    ],
    "created_at": "2024-01-15T10:29:12.000Z"
  },
  "session_symbols_change_request": {
    "id": "43",
    "request": [
      {
        "symbol": "GBPJPY",
        "active_to_trade": true
      },
      {
        "symbol": "AUDUSD",
        "active_to_trade": false
      }
    ],
    "created_at": "2024-01-15T10:29:12.000Z"
  },
  "telemetry": {
    "deals": true,
    "acknowledged_ticket": "123456789",
    "deals_at_end": true
  }
}
```

### Response Fields

#### Core Fields
- **`status`**: "success" for normal 200 responses; **`termination_requested`** when the server requests session termination (SDK then fires termination event and calls `/robot/end`)
- **`termination_reason`**: Present when status is `termination_requested`; human-readable reason string
- **`sequence`**: Echoed sequence number from request
- **`server_timestamp`**: Server timestamp in ISO 8601 format (optional)
- **`heartbeat_interval_seconds`**: Server-specified interval between heartbeats; SDK clamps to maximum 300 seconds

#### Configuration Changes (Robots only)
- **`robot_config_change_request`**: The configuration change that waits for the robot (absent if none): `id`, and `request`, an array whose items have `field_name` and `new_value`. The robot answers with `config_change_results` in its next heartbeat. Processed by SDK only for Expert Advisors; Indicators ignore.

#### Symbol Changes (Robots only)
- **`session_symbols_change_request`**: The symbol change that waits for the robot (absent if none): `id`, and `request`, an array whose items have `symbol` and `active_to_trade`. The robot answers with `symbols_change_results` in its next heartbeat. Processed by SDK only for Expert Advisors; Indicators ignore.

#### Trade Report (Robots only)
Since SDK v1.6.0; Indicators ignore it. A server that does not know it leaves it out, and the robot lists no trades.
- **`telemetry.deals`**: `true` asks the robot to list its trades, from the next heartbeat on. Every 200 answer decides again: absent, `false` or any other value stops the list. When an answer asks again, the deals made in the meantime are sent too.
- **`telemetry.acknowledged_ticket`** (a string, or a number below 2^53): the server now holds every deal of this request up to this ticket. The SDK does not send those again; it sends the ones above it again. It covers only the deals of this request. Leave it out when none was stored. A larger number is ignored, because JSON numbers are not exact there.
- **`telemetry.deals_at_end`**: `true`, beside `"deals": true`, says that `/robot/end` takes `deals` too. The robot then sends its last ones with the end of the session ([The Last Deals](robot-end-endpoint-flow.md#the-last-deals-robots-only)). A server that does not know it leaves it out.

A heartbeat that fails with trades in it goes out again without them, and the list stays off until an answer asks for it again. It counts as one failed try, and one failed try never ends the session, whatever the limit is, so a server that refuses the trades does not cost the robot its session. After a 409 the same heartbeat goes out again whole, with its trades. Apart from the two arrays, a robot sends exactly what it sends with the list off.

At the end of a session, a deal made after the last heartbeat, or one that was still waiting behind the 50 of a heartbeat, arrives only with `/robot/end`, and only at a server that says `deals_at_end`. The `final_stats` of `/robot/end` count them all. For a robot that makes more than 50 deals between two heartbeats, answer with a shorter `heartbeat_interval_seconds`.

## Error Scenarios

Every answer but 200 is a failed heartbeat. What the SDK does then is under [Error Recovery Strategy](#error-recovery-strategy); one failed heartbeat never ends the session.

### 1. Missing, Invalid or Expired Token, or a Session That Has Ended (403)
```json
{
  "message": "Forbidden"
}
```
The token is checked before the request reaches the heartbeat itself, so this answer has no other field.

### 2. Invalid Sequence (409)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-4001",
  "title": "Invalid Sequence Number",
  "status": 409,
  "detail": "Sequence number 12345 is not greater than current 12345. Expected: 12346",
  "instance": "/robot/heartbeat",
  "timestamp": "2024-01-15T10:30:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "INVALID_SEQUENCE",
  "code": "TMKR-4001",
  "context": {
    "provided_sequence": 12345,
    "current_sequence": 12345,
    "expected_sequence": 12346
  }
}
```
The SDK takes `context.expected_sequence` (or `context.current_sequence` plus one) as the sequence of the waiting heartbeat and sends it again. The sequence goes up only after a 200.

### 3. Invalid Request (400)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-4008",
  "title": "Validation Error",
  "status": 400,
  "detail": "Missing required field: sequence",
  "instance": "/robot/heartbeat",
  "timestamp": "2024-01-15T10:30:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "VALIDATION_ERROR",
  "code": "TMKR-4008"
}
```

## Data Flow Diagrams

### Heartbeat Processing Flow
```
Robot Heartbeat Request
    ↓
API Gateway + JWT Authorizer
    ↓
Lambda Handler Validation
    ↓
Session & Sequence Check
    ↓
Dynamic Data Update
    ↓
Process Change Results
    ↓
Check Pending Changes
    ↓
Update Cache
    ↓
Response Construction
    ↓
Robot Response
```

### Configuration Change Flow (EAs only)
```
Server Config Request → Robot Receives (Ignored by Indicators)
    ↓
Robot Applies Changes
    ↓
Robot Reports Results in Heartbeat
    ↓
Server Processes Results
    ↓
Server Logs Acceptance/Rejection
    ↓
Server Clears/Updates Requests
```

### Symbol Change Flow (EAs only)
```
Server Symbol Request → Robot Receives (Ignored by Indicators)
    ↓
Robot Validates Symbols
    ↓
Robot Reports Results in Heartbeat
    ↓
Server Updates Symbol States
    ↓
Server Logs Events
    ↓
Server Clears Requests
```

## Performance Considerations

### Database Optimization
- Composite indexes for heartbeat queries
- Session events partitioning by date
- Optimized sequence validation queries

### Caching Strategy
- Redis cache for session data
- JWT validation cache
- License expiration cache

### Batch Processing
- Efficient processing of multiple change results
- Bulk database operations for accepted changes
- Batch logging for rejected changes

## SDK Process for Robot

### Three-Layer Communication Architecture
The SDK manages communication between Server and Robot while handling data persistence:
- **Server ↔ SDK**: HTTP heartbeat requests with configuration/symbol changes
- **SDK ↔ Robot**: Parameter validation, updates, and notifications
- **Internal SDK**: Data persistence, token management, change tracking

### Heartbeat Data Persistence Mechanism
The SDK keeps a heartbeat until the server has confirmed it, so nothing is lost when a request fails:

**SDK Internal Process:**

1. **Token Refresh First**
   - The token says how long it lives (JWT payload, `exp` and `iat`). The SDK counts that time with the tick counter from the moment the token arrived, so this computer's clock and time zone do not matter
   - When less than the threshold is left (default **60 seconds**, `TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD`): call `/robot/refresh` first, then go on with the heartbeat
   - A refresh that fails does not hold the heartbeat back ([refresh flow](robot-refresh-endpoint-flow.md#error-handling-strategy))

2. **Heartbeat Data Collection**
   - Collect account information using MQL4/MQL5 AccountInfo functions
   - Calculate performance metrics (profit, drawdown) via `CTMKR_DataCollectorService.get_dynamic_data()`
   - For **Robots only**: gather any pending config_change_results and symbols_change_results; **Indicators** omit both
   - For **Robots only**, while the server asks: gather the deals it has not acknowledged and the open positions

3. **Send Heartbeat Request**
   - POST to **`/robot/heartbeat`** (relative to `TMKR_API_BASE_URL`) with Bearer token
   - Payload: sequence (monotonic), timestamp (ISO 8601, from **`TimeCurrent()`**), dynamic_data, and for Robots optional config_change_results, symbols_change_results, deals and positions
   - On 200: process response (interval, termination_requested, change requests and trade report for Robots); increment sequence; clear pending results; count the next interval with **`GetTickCount()`**, so heartbeats go on when the market is closed or the computer's clock is changed
   - On 409: read context.expected_sequence or context.current_sequence; sync sequence; replace only the waiting heartbeat's sequence; send it again at the next timer step, about a second later. A second 409 in a row waits for the interval
   - On any other answer, or none: see [Error Recovery Strategy](#error-recovery-strategy)

### Response Processing

**Successful Heartbeat Confirmation:**
1. Clear pending data - server confirmed receipt
2. Apply server-specified interval with safety limit (max 300 seconds)
3. Process configuration change requests (if any)
4. Process symbol change requests (if any)
5. Read `telemetry` (Robots only)

**Configuration Change Management:**
The server sends a request with an array of configuration changes. For each of them:
1. Validate using developer's validation method (`validate_field()`)
2. If valid: Update developer's config object (`update_field()`), notify robot via callback
3. If invalid: Collect rejection reason from validation
4. Store results for next heartbeat with proper status and results array

A robot that has switched config changes off (`set_enable_config_change_requests(false)`) answers every one of them with `READ_ONLY_FIELD`.

**Symbol Change Management:**
The server sends a request with an array of symbol changes. For each of them:
1. Ask the robot's symbol gate, if it has registered one (`set_symbol_gate()`). Without a gate every change is accepted
2. For a symbol that is switched on: make sure that the terminal has it in its Market Watch
3. If both agree: Update internal symbol list, notify robot via callback
4. If not: Collect failure reason
5. Store results for next heartbeat with proper status and results array

A robot that has switched symbol changes off (`set_enable_symbol_change_requests(false)`) ignores the request.

### Error Recovery Strategy

**A Heartbeat That Fails (no answer, or any answer but 200):**
1. The SDK keeps the heartbeat and sends it again one heartbeat interval later: every 60 seconds, unless the server has named another interval. The change results it carries go with it; its deals and positions do not
2. The journal says when the next try is and how long the product still waits
3. The first 200 ends the trouble, and the next heartbeat is an ordinary one
4. When no heartbeat has succeeded for three intervals (180 seconds with the usual interval), the session ends: the alert says that the connection was lost (`TMKR-4002`), and the product leaves the chart. One failed try alone never ends the session, however long the interval is
5. `set_max_heartbeat_failure_intervals()` changes the three; the least is one

Your robot goes on trading while the SDK tries again. The SDK does not touch its positions, and it does not call `on_termination_requested()` for a lost connection.

**Configuration Change Data Persistence:**
SDK must persist configuration change results until server confirms. Results include status and results array with proper structure.

**Symbol Change Data Persistence:**
Same principle applies to symbol change results - SDK maintains results until server confirmation.

**Sequence Number Management:**
- Maintain monotonically increasing sequence counter
- Take the sequence the server expects after a 409
- Don't increment sequence until server confirms receipt

### Developer Integration

**Required Callback Interface (Robots only):**
- **`on_config_changed(string event_json)`**: Called when server configuration change request has been applied (and validated)
- **`on_symbol_changed(string event_json)`**: Called when server symbol change request has been applied

Indicators do not receive config or symbol change requests; these callbacks are not used for Custom Indicators.

**SDK Automatic Operations:**
The following operations happen automatically without developer intervention:
- Token Management: Check expiration, refresh as needed
- Data Persistence: Keep a heartbeat until the server has confirmed it
- Parameter Validation: Use developer's validation methods
- Change Results: Report success/failure to server with proper structure
- Sequence Management: Maintain monotonic counters
- Network Recovery: Send a failed heartbeat again one interval later

**Developer Responsibilities:**
1. Implement Callback Interface: Handle configuration and symbol changes
2. Provide Validation Methods: In configuration object for parameter validation
3. React to Changes: Update robot behavior based on server parameter changes
4. Error Handling: Handle the errors of your own trading logic (SDK handles communication errors)

## Monitoring and Alerting

### Key Metrics
- Heartbeat success rate
- Sequence validation failures
- Change acceptance rates (config and symbols)
- Token refresh frequency

### Alert Conditions
- Heartbeat failure rate > 5% over 5 minutes
- Sequence validation failures > 10 per minute
- Session heartbeat older than 5 minutes
- Database update failures > 1 per minute

This comprehensive heartbeat flow ensures reliable, secure communication between trading robots and the server, with proper sequencing, change management, and real-time data synchronization.
