---
paths:
  - "**/Core/**"
  - "**/Services/**"
  - "**/TheMarketRobo_SDK.mqh"
  - "**/CTheMarketRobo_Base.mqh"
  - "**/Utils/CSDK_Events.mqh"
  - "**/Utils/CSDKSealedFile.mqh"
---
> SDK internal architecture (extracted verbatim from CLAUDE.md, 2026-05-31 split). Read when editing managers/services or the public entry class.

# Architecture

## Include Chain

`TheMarketRobo_SDK.mqh` is the single public include. It pulls in everything:

```
TheMarketRobo_SDK.mqh
├── Core/CSDKConstants.mqh        (SDK_ENABLED toggle, constants, enums)
├── TMR_Platform.mqh              (MQL4/MQL5 compat: sentinels, wrappers)
├── Services/Json.mqh             (CJAVal JSON parser)
├── Models/*                      (Pure data: CConfigField, CConfigSchema, CSessionSymbol, CFinalStats)
├── Interfaces/IRobotConfig.mqh   (Abstract base for vendor config)
├── Utils/*                       (CSDKLogger, CSDK_Events, CSDKUserErrors)
└── [#ifdef SDK_ENABLED only:]
    ├── Services/CHttpService.mqh          (WebRequest vs WinINet dispatch)
    ├── Services/CWinINetHttpService.mqh   (DLL-based HTTP for indicators)
    ├── Services/CDataCollectorService.mqh (Account/terminal telemetry)
    ├── Core/CTokenManager.mqh             (JWT decode, expiry, refresh)
    ├── Core/CSessionManager.mqh           (POST /robot/start, /robot/end)
    ├── Core/CHeartbeatManager.mqh         (Periodic POST /robot/heartbeat)
    ├── Core/CConfigurationManager.mqh     (Config change validation)
    ├── Core/CSymbolManager.mqh            (Symbol change tracking)
    ├── Utils/CSDKSealedFile.mqh           (A file only its API key opens: an indicator's saved session)
    ├── Core/CSDKContext.mqh               (Service container)
    └── CTheMarketRobo_Base.mqh            (Public entry point class)
```

When `SDK_ENABLED` is not defined, `CTheMarketRobo_Base` compiles as a no-op stub — zero network code, zero DLL imports.

## Service Container Pattern

`CSDKContext` is the central orchestrator. It owns all manager instances and drives the timer loop:

```
CSDKContext.on_timer()
  → TokenManager: check if refresh needed → POST /robot/refresh
  → HeartbeatManager: check if send needed → POST /robot/heartbeat
    → ConfigurationManager: attach pending config change results
    → SymbolManager: attach pending symbol change results
    → DataCollectorService: collect dynamic data (balance, equity, margin)
```

Managers never call each other directly — they communicate through CSDKContext or via the event system.

## HTTP Dispatch (Product Type)

`CHttpService.post()` routes by product type:
- **Robot (EA)**: Uses built-in `WebRequest()` — no DLL needed
- **Indicator**: Uses `CWinINetHttpService` (kernel32.dll + wininet.dll) — because `WebRequest()` returns error 4014 from indicator context on both MQL4 and MQL5

## Event System

SDK components communicate via MQL's custom chart event mechanism (`CSDK_Events.mqh`):
- Events are `CHARTEVENT_CUSTOM + offset` constants (1000-1005)
- `Fire_*_Event()` helpers serialize structs to JSON and call `EventChartCustom()`
- `CTheMarketRobo_Base::on_chart_event()` dispatches by event ID to handlers
- Used for: config changes, symbol changes, termination requests, token refresh results

## Session Persistence (Indicators Only)

Indicators undergo non-destructive deinit/reinit on chart changes, timeframe changes, and recompiles. The SDK saves session state (JWT, session_id) to a sealed file on non-destructive deinit and restores it on reinit, avoiding a new `/robot/start` call. Destructive deinit (indicator removed from chart) sends `/robot/end`.

- **The file** is `TMR_state_{chartId}_{id}.dat`, used once: `try_restore_session()` reads and deletes it. The kill file is `TMR_killed_{chartId}_{id}.dat`. `{id}` is `TMKRFileId(api_key)`.
- **Every program of the terminal shares the folder of these files.** So session data goes there only through `TMKRSealedWrite()` / `TMKRSealedRead()` (`Utils/CSDKSealedFile.mqh`), and a file's name takes from the API key only its `TMKRFileId()`. The kill file holds the time it was written, nothing else.
- **A file that does not open** (another API key, another name, a changed byte) is treated as no file: a new session starts.
- **Files of SDK 1.6.1 and older:** `take_over_old_files()` runs before both files are looked for. It is the only code that knows their names and layout.
- `bash tools/test-session-state.sh` runs all of this in the simulated terminal, in both dialects.
