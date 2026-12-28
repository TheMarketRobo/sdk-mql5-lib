# TheMarketRobo SDK — Indicator Integration Checklist

**Pre-release verification for Custom Indicators**

This checklist is for programmers who have integrated the TheMarketRobo SDK into a **Custom Indicator** (e.g. with AI assistance) and need to verify the integration before release. It covers code correctness, programmer obligations, and **full testing of server connection scenarios using a test license**. It applies **only to indicators**, not to Expert Advisors. The SDK supports both **MetaTrader 4** (build 600+) and **MetaTrader 5**.

---

## References

- [SDK Integration Booklet](SDK_INTEGRATION_BOOKLET.md) — Indicator quick start (§6.5), DLL usage (§17), lifecycle
- [API Reference](API_REFERENCE.md) — `CTheMarketRobo_Base` (indicator constructor, `on_init(api_key)`, `on_calculate`)
- [Programmer Obligations](PROGRAMMER_OBLIGATIONS.md) — Mandatory branding, log level, prohibited conduct
- [README (docs)](README.md) — Architecture, indicator vs robot, DLL requirement

---

## Part 1 — Code and structure (indicator-specific)

Use this section to confirm the integration matches the SDK contract for indicators.

- [ ] **Include path**  
  `#include <themarketrobo/TheMarketRobo_SDK.mqh>` (lowercase folder name).

- [ ] **Constructor**  
  Indicator uses the **one-argument** constructor only:  
  `CTheMarketRobo_Base(indicator_version_uuid)`.  
  No second argument (no `IRobotConfig`).

- [ ] **No robot-only code**  
  No `IRobotConfig` class, no `magic_number`, no `on_init(api_key, magic_number)`.  
  Use `on_init(api_key)` only.

- [ ] **Indicator version UUID**  
  UUID is exactly 36 characters and matches the **indicator** version UUID from the Vendor Portal (not a robot UUID).

- [ ] **Input parameter**  
  API key is provided via an input (e.g. `input string InpApiKey = "";`). Not hardcoded.

- [ ] **OnInit**  
  Creates indicator instance, tells it the indicator's name on the chart and the number of its plots (`set_indicator_short_name()`, `set_indicator_buffer_count()`), then calls `indicator.on_init(InpApiKey)`.  
  No magic number passed.  
  Returns `INIT_SUCCEEDED` / `INIT_FAILED` (or `INIT_PARAMETERS_INCORRECT` if API key empty, except in the Strategy Tester, which needs no key: `TMR_IsInTester()`).

- [ ] **OnDeinit**  
  Calls `indicator.on_deinit(reason)` then `delete indicator` and sets pointer to `NULL`.

- [ ] **OnTimer**  
  Implemented and forwards to `indicator.on_timer()` (required for heartbeats).

- [ ] **OnChartEvent**  
  Implemented and forwards to `indicator.on_chart_event(id, lparam, dparam, sparam)`.

- [ ] **OnCalculate**
  Forwards to `indicator.on_calculate(...)` and returns its result (e.g. `rates_total`).
  Indicator buffers are set in `OnInit` as usual.
  **MQL5:** `SetIndexBuffer(idx, buf, INDICATOR_DATA)`, `IndicatorSetInteger()`, `IndicatorSetString()`.
  **MQL4:** `SetIndexBuffer(idx, buf)`, `SetIndexStyle()`, `IndicatorDigits()`, `IndicatorShortName()`.

- [ ] **Pointer checks**  
  Before every call to the indicator instance, use `CheckPointer(indicator) != POINTER_INVALID` (or equivalent).

- [ ] **Config/symbol change**  
  Indicators do not use config or symbol change requests; no need to call `set_enable_config_change_requests` / `set_enable_symbol_change_requests` (they are not used for indicators).

---

## Part 2 — Programmer obligations and delivery

Must be satisfied before distributing the indicator to customers.

- [ ] **Log level for final product**  
  SDK log level is set to **`SDK_LOG_ERROR`** (errors only).  
  Use `SDKSetLogLevel(SDK_LOG_ERROR)` or `indicator.set_log_level(SDK_LOG_ERROR)` before `on_init()`, or an input with default `SDK_LOG_ERROR`.  
  Higher verbosity (`SDK_LOG_ALL`, `SDK_LOG_INFO`, `SDK_LOG_WARNING`) is used only during development.  
  See [PROGRAMMER_OBLIGATIONS.md §4.12](PROGRAMMER_OBLIGATIONS.md).

- [ ] **Product identification**  
  No vendor or third-party names, links, or URLs in the indicator (UI, comments, alerts, objects).  
  Product is identified only as **The Market Robo** with the sole URL **https://www.themarketrobo.com/**.

- [ ] **No redirects**  
  No links or references to the programmer’s site, social media, or messaging (Telegram, Discord, etc.).

- [ ] **No time- or condition-based third-party promotion**  
  No alerts, messages, or behaviour that trigger after a time or condition and promote the programmer or any third party.  
  No “time bombs” or expiry messages that direct users away from the platform.

- [ ] **Copyright / link**  
  `#property copyright` and `#property link` (if used) do not replace or contradict The Market Robo / TMKR GLOBAL, LLC identification.  
  No removal or alteration of SDK/Company branding.

- [ ] **No external URLs or executables**  
  No `ShellExecuteW` or other means to open a browser or executable to any URL other than the sole permitted one (and only where necessary for product identification).

- [ ] **SDK not bypassed for platform distribution**  
  The version distributed via or in connection with The Market Robo platform does **not** have the SDK disabled (`TMR_SDK_DISABLED` is not defined).

- [ ] **SDK source unchanged**  
  No modification to SDK files (e.g. `CSDKConstants.mqh`, `TMKR_API_BASE_URL`) to redirect traffic or change platform identity.

---

## Part 3 — DLL and MT4/MT5 setup (indicators only)

Indicators use Windows DLLs for HTTP; EAs do not.

- [ ] **Allow DLL imports**
  Documented or communicated to the user: for the indicator to connect, **”Allow DLL imports”** must be checked in the window that opens when it is added to a chart (MetaTrader 5: **Dependencies** tab; MetaTrader 4: **Common** tab).
  Verified what the customer sees when it is unchecked ([5.3](#53--dll-imports-disabled-indicator-only)).

- [ ] **DLLs used**
  Acknowledged that the SDK uses `kernel32.dll` and `wininet.dll` only when running as an indicator (see [README](../README.md), [SDK_INTEGRATION_BOOKLET.md §17](SDK_INTEGRATION_BOOKLET.md)).

---

## Part 4 — Test license and API URL

All connection tests must use a **test license** against the production API (`https://api.themarketrobo.com`); the Strategy Tester needs no key.

- [ ] **Test license**  
  A **test license** has been created in the Vendor Portal and its **API key** is used for all tests below.  
  Production licenses are **not** used for development/testing.

- [ ] **API URL**  
  The API base URL is **`https://api.themarketrobo.com`** (no trailing slash).  
  An indicator does not use MetaTrader's list **“Allow WebRequest for listed URL”**: that list is for `WebRequest()`, and an indicator sends its requests via DLL (wininet). Ensure that no firewall or proxy on the computer blocks the terminal.

---

## Part 5 — Server connection scenarios (test license)

Test each scenario with the indicator attached and **Allow DLL imports** enabled (unless testing the “DLL disabled” case). Use the **test license** API key against the production API.

### 5.1 — Successful session start

- [ ] **Valid test API key, DLL allowed**  
  Attach indicator with correct test license API key.  
  **Expected:** Session starts. With `SDKSetLogLevel(SDK_LOG_INFO)` before `on_init()`, the Experts tab shows `SDK Info: Session started successfully!`; at the customers' level, `SDK_LOG_ERROR`, it shows no error.  
  No `INIT_FAILED` or session start error.

- [ ] **Heartbeats**  
  Leave indicator running for at least 2–3 heartbeat intervals (e.g. 2–3 minutes if interval is 60 s).  
  **Expected:** No heartbeat errors in Experts tab; session remains active.

- [ ] **Timer**  
  Confirm that `OnTimer` is called (SDK sets a 1-second timer).  
  **Expected:** Heartbeats and token refresh run via timer; no need to call `EventSetTimer()` yourself.

### 5.2 — Invalid or missing API key

- [ ] **Empty API key**  
  Attach indicator with empty API key.  
  **Expected:** Initialization fails with a clear error (e.g. “API Key is required!”) and appropriate return code (e.g. `INIT_PARAMETERS_INCORRECT` or `INIT_FAILED`).  
  No crash, no successful session.

- [ ] **Invalid API key**  
  Use an invalid or expired key (e.g. random string or wrong key).  
  **Expected:** Session start fails; the alert names the reason (e.g. “API key not recognized.”, `TMKR-2001`).  
  Indicator does not run with an active session.

### 5.3 — DLL imports disabled (indicator only)

- [ ] **DLL imports unchecked**  
  Attach indicator with valid test API key but **uncheck “Allow DLL imports”** in the window that opens.  
  **Expected on MetaTrader 5:** The terminal does not start the indicator. The Experts tab has the terminal's own line, `<program name> DLL loading is not allowed`, and nothing is drawn.  
  **Expected on MetaTrader 4:** The alert says that the indicator cannot connect while “Allow DLL imports” is off (`TMKR-3010`), and the indicator leaves the chart.  
  Re-checking “Allow DLL imports” and re-attaching allows session to start.

### 5.4 — Network and server behaviour

- [ ] **API reachable**  
  With valid test key and DLL allowed, session starts and heartbeats continue.  
  **Expected:** No `Heartbeat failed` line in the Experts tab.

- [ ] **Short loss of the connection**  
  Cut the network for a minute, then connect it again.  
  **Expected:** The indicator stays on the chart. The Experts tab may show `Heartbeat failed` lines; the session goes on after the connection is back.

- [ ] **Long loss of the connection**  
  Cut the network for more than three heartbeat intervals (180 seconds at the default).  
  **Expected:** The alert says `Connection lost.` (`TMKR-4002`), and the indicator leaves the chart.

- [ ] **Token refresh**  
  Let the session run at least until the first token refresh (see SDK constants for threshold, e.g. 60 s before expiry).  
  **Expected:** No “Token refresh failed” or session drop due to expiry; session stays active.

- [ ] **Another time zone**  
  Set the computer to another time zone, attach the indicator, then change the chart's timeframe.  
  **Expected:** One session only (`/robot/start` is sent once): the indicator goes on in it, and heartbeats go on.

- [ ] **A clock that is set back**  
  Set the computer's clock back by one hour while the session runs.  
  **Expected:** Heartbeats go on at the same pace; session stays active.

- [ ] **Another trading account**  
  With the indicator on the chart, log in to another trading account.  
  **Expected:** The session of the first account ends, and one for the new account starts within a minute.

- [ ] **Graceful shutdown**  
  Remove the indicator from the chart (or close the chart).  
  **Expected:** `OnDeinit` runs; SDK sends session end request to the server (`/robot/end` or equivalent); no crash; cleanup (e.g. timer killed, instance deleted).

### 5.5 — Server-requested termination (indicator)

- [ ] **Termination request**  
  End the session from the dashboard while the indicator runs. The SDK hears of it with its next heartbeat.  
  **Expected:** The alert says `Session stopped by server. The indicator will be removed from the chart.` (`TMKR-6001`), and the SDK takes the indicator off the chart (`ChartIndicatorDelete()`, **not** `ExpertRemove()`, which is for EAs only).  
  Where the terminal does not allow that (some MetaTrader 4 builds), the indicator draws nothing any more, its name becomes `TMR: DISABLED`, and it does not start again until somebody removes it from the chart.  
  Session end is reported to the server.

### 5.6 — Multiple instances and reattach

- [ ] **Two charts**  
  Attach the same indicator to two different charts (same or different symbols), each with the same test API key. Each chart takes one session of the license.  
  **Expected:** Each instance starts its own session; no cross-chart crash or shared state; both send heartbeats.  
  When the license has only one session, the second indicator draws while it waits: after about ten seconds it says that all sessions are in use (`TMKR-4004`), and it starts by itself when the first one is removed within 7 minutes.

- [ ] **Reattach**  
  Remove indicator, then attach again with the same test key.  
  **Expected:** New session starts cleanly; previous session was properly ended on removal.

### 5.7 — Standalone build (SDK disabled)

- [ ] **SDK disabled build**  
  Put `#define TMR_SDK_DISABLED` before the include of the SDK in your own file, recompile, run indicator (with or without API key).  
  **Expected:** `on_init(api_key)` returns `INIT_SUCCEEDED` immediately; no network calls; no DLL usage; indicator logic still runs.  
  Use this only for non-platform builds (e.g. standalone); do **not** distribute this build as the platform-connected product. Remove the line again afterwards.

---

## Part 6 — Final sign-off

- [ ] All items in **Parts 1–5** that apply to your indicator have been checked.
- [ ] Tests were performed with a **test license**; no customer's production license was used.
- [ ] Programmer obligations (Part 2) are met for the build you intend to deliver to customers.
- [ ] Log level for the **delivered** indicator is **`SDK_LOG_ERROR`**.

---

## Quick reference — Indicator vs EA

| Item              | Indicator                         | EA (for reference only)        |
|-------------------|-----------------------------------|--------------------------------|
| Platforms         | MT4 (build 600+) and MT5          | MT4 (build 600+) and MT5      |
| Constructor       | `CTheMarketRobo_Base(uuid)`        | `CTheMarketRobo_Base(uuid, config)` |
| Init              | `on_init(api_key)`                | `on_init(api_key, magic)`      |
| HTTP              | Via DLL (wininet)                 | `WebRequest()`                 |
| DLL imports       | Must be allowed                   | Not used                       |
| Config/symbol     | Not used                          | Optional                       |
| On termination (MT5) | `ChartIndicatorDelete()` auto-removal | `ExpertRemove()`          |
| On termination (MT4) | 3-layer: try `ChartIndicatorDelete` → functional death → kill file | `ExpertRemove()` |
| Buffer setup (MT5)   | `SetIndexBuffer(idx,buf,INDICATOR_DATA)` | N/A                  |
| Buffer setup (MT4)   | `SetIndexBuffer(idx,buf)` + `SetIndexStyle()` | N/A             |

---

*This checklist is part of the TheMarketRobo SDK documentation. For legal obligations, see [PROGRAMMER_OBLIGATIONS.md](PROGRAMMER_OBLIGATIONS.md).*
