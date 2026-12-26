# TheMarketRobo SDK Documentation

> **Licence and terms:** the code is under Apache-2.0 WITH LLVM-exception (see [`LICENSE`](../LICENSE)); the [root README](../README.md#licence) says which document governs what. These guides describe the SDK and add no terms.

## Overview

TheMarketRobo SDK is a comprehensive framework for building MQL4/MQL5 **Expert Advisors (EAs)** and **Custom Indicators** with built-in authentication, session management, and real-time configuration updates. The SDK supports both **MetaTrader 4** (build 600+) and **MetaTrader 5** through a single codebase with conditional compilation (`TMR_Platform.mqh`). Both product types are supported through a single base class (`CTheMarketRobo_Base`). Indicator support is included alongside EA support; indicators use the same session and heartbeat flow but do not use remote configuration or symbol change requests. **Config change support and symbol change support are not mandatory** — vendors can switch each of them off: the SDK then answers a config change with a refusal, so the customer reads why nothing changed, and ignores a symbol change. The SDK simplifies development by handling authentication flows, session lifecycle, and event management behind the scenes.

**Robot configuration schema:** The configuration options you define for your robot **MUST** follow the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md). The Vendor Portal validates your schema (and `default_config`) before allowing submission. See that document and its [examples](schemas/robot_config_component_schema/examples/) for the full contract.

## Architecture

The SDK follows a clean architecture pattern with the following key components:

### Core Components

1. **CTheMarketRobo_Base** - Abstract base class for all trading robots (Expert Advisors) and Custom Indicators
2. **CSDKContext** - Service container managing all SDK components
3. **Session Management** - Handles authentication and session lifecycle
4. **Configuration Management** - Real-time config updates from server with schema validation
5. **Event System** - Chart events for SDK communication

### Directory Structure

```
themarketrobo/                    # SDK root (e.g. MQL5/Include/themarketrobo/ or MQL4/Include/themarketrobo/)
├── docs/                         # Documentation
├── Interfaces/                   # Abstract interfaces
│   ├── IRobotConfig.mqh          # Robot configuration
│   └── ITMKR_SymbolGate.mqh      # Which symbol changes the strategy can apply
├── Core/                         # Core SDK components
│   ├── CSDKConstants.mqh         # SDK version, change list, constants and configuration
│   ├── CSDKErrorCatalog.generated.mqh # TMKR-#### error codes
│   ├── CSDKOptions.mqh           # Feature toggles
│   ├── CSDKContext.mqh           # Main service container
│   ├── CSessionManager.mqh       # Session lifecycle
│   ├── CHeartbeatManager.mqh     # Heartbeat communication
│   ├── CTokenManager.mqh         # JWT token management
│   ├── CConfigurationManager.mqh # Config change handling
│   └── CSymbolManager.mqh        # Symbol change handling
├── Services/                     # External service integrations
│   ├── Json.mqh                  # JSON parser
│   ├── CHttpService.mqh          # HTTP client
│   ├── CWinINetHttpService.mqh   # HTTPS through wininet.dll (indicators)
│   └── CDataCollectorService.mqh # Data collection
├── Models/                       # Data models
│   ├── CConfigField.mqh          # Config field definition
│   ├── CConfigSchema.mqh         # Config schema container
│   ├── CSessionSymbol.mqh        # Symbol data
│   └── CFinalStats.mqh           # Session statistics
├── Utils/                        # Utility classes
│   ├── CSDKLogger.mqh            # Log levels
│   ├── CSDKUserErrors.mqh        # Alerts and messages for the customer
│   └── CSDK_Events.mqh           # Event definitions
├── TMR_Platform.mqh              # MQL4/MQL5 platform compatibility layer
├── TMR_AutoWire.mqh              # Macros that write the event handlers for you
├── TMKR_Compat.mqh               # The older names of classes, functions and constants
├── CTheMarketRobo_Base.mqh       # Unified base class (EAs and Indicators)
├── CTheMarketRobo_Bot_Base.mqh   # Backwards-compat alias for CTheMarketRobo_Base
└── TheMarketRobo_SDK.mqh         # Main include file
```

## Getting Started — Expert Advisor

### 1. Include the SDK

Use the **lowercase** folder name `themarketrobo` so the path matches the repository and works on case-sensitive systems:

```cpp
#include <themarketrobo/TheMarketRobo_SDK.mqh>
```

### 2. Define Input Parameters (Customer-Provided)

```cpp
// These are provided by the customer, not hardcoded
input string InpApiKey = "";           // API Key from TheMarketRobo
input long   InpMagicNumber = 12345;   // Magic Number for trade identification
```

### 3. Create Your Robot Configuration with Schema

```cpp
class CMyRobotConfig : public IRobotConfig
{
private:
    // Actual config values
    int    m_max_trades;
    double m_stop_loss_percent;
    bool   m_use_trailing_stop;
    string m_trading_mode;

public:
    CMyRobotConfig()
    {
        define_schema();   // Define field types and constraints
        apply_defaults();  // Set initial values from schema
    }

protected:
    virtual void define_schema() override
    {
        // Integer field with range
        m_schema.add_field(
            CConfigField::create_integer("max_trades", "Maximum Trades", true, 5)
                .with_range(1, 20)
                .with_description("Maximum concurrent trades")
                .with_group("Risk Management", 1)
        );
        
        // Decimal field
        m_schema.add_field(
            CConfigField::create_decimal("stop_loss_percent", "Stop Loss %", true, 1.5)
                .with_range(0.5, 5.0)
                .with_precision(1)
                .with_group("Risk Management", 2)
        );
        
        // Boolean field
        m_schema.add_field(
            CConfigField::create_boolean("use_trailing_stop", "Use Trailing Stop", true, false)
                .with_group("Features", 1)
        );
        
        // Radio field with options
        m_schema.add_field(
            CConfigField::create_radio("trading_mode", "Trading Mode", true, "moderate")
                .with_option("conservative", "Conservative")
                .with_option("moderate", "Moderate")
                .with_option("aggressive", "Aggressive")
                .with_group("Strategy", 1)
        );
    }
    
    virtual void apply_defaults() override
    {
        m_max_trades = m_schema.get_default_int("max_trades");
        m_stop_loss_percent = m_schema.get_default_double("stop_loss_percent");
        m_use_trailing_stop = m_schema.get_default_bool("use_trailing_stop");
        m_trading_mode = m_schema.get_default_string("trading_mode");
    }

public:
    // Implement remaining abstract methods...
    virtual string to_json() override { /* serialize to JSON */ }
    virtual bool update_from_json(const CJAVal &config_json) override { /* update from server */ }
    virtual bool update_field(string field_name, string new_value) override { /* update specific field */ }
    virtual string get_field_as_string(string field_name) override { /* get field value */ }
};
```

### 4. Create Your Robot Class

Your EA can extend either `CTheMarketRobo_Base` or the alias `CTheMarketRobo_Bot_Base`; both refer to the same unified base class.

```cpp
class CMyRobot : public CTheMarketRobo_Base
{
public:
    // Programmer sets robot_version_uuid and config in constructor
    CMyRobot() : CTheMarketRobo_Base(
        "550e8400-e29b-41d4-a716-446655440000",  // Programmer-defined UUID
        new CMyRobotConfig()                      // Programmer-defined config
    ) {}

    virtual void on_tick() override
    {
        // Your trading logic here
    }

    virtual void on_config_changed(string event_json) override
    {
        // Handle config changes
    }

    virtual void on_symbol_changed(string event_json) override
    {
        // Handle symbol changes
    }
};
```

### 5. Setup MQL4/MQL5 Entry Points

The event handler names (`OnInit`, `OnDeinit`, `OnTick`, `OnTimer`, `OnChartEvent`) are the same in both MQL4 (build 600+) and MQL5. The code below works on both platforms without changes.

```cpp
CMyRobot* robot = NULL;

int OnInit()
{
    robot = new CMyRobot();

    // Optional: Configure SDK features before init
    robot.set_enable_config_change_requests(true);
    robot.set_enable_symbol_change_requests(true);
    robot.set_token_refresh_threshold(60);   // 60 seconds before the token ends (the default)

    // Initialize with customer-provided inputs
    return robot.on_init(InpApiKey, InpMagicNumber);
}

void OnDeinit(const int reason)
{
    if(CheckPointer(robot) != POINTER_INVALID)
    {
        robot.on_deinit(reason);
        delete robot;
        robot = NULL;
    }
}

void OnTimer()
{
    if(CheckPointer(robot) != POINTER_INVALID)
        robot.on_timer();
}
void OnTick()
{
    if(CheckPointer(robot) != POINTER_INVALID)
        robot.on_tick();
}
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
    if(CheckPointer(robot) != POINTER_INVALID)
        robot.on_chart_event(id, lparam, dparam, sparam);
}
```

## Getting Started — Custom Indicator

Building a Custom Indicator uses the same SDK and the same base class (`CTheMarketRobo_Base`) with the **one-argument constructor** (indicator version UUID only). Indicators do not use `IRobotConfig` classes and initialize with `on_init(api_key)` (no magic number). Session registration, heartbeats, and termination are still handled by the SDK; config and symbol change requests are not used for indicators.

### 1. Include the SDK and Define Inputs

```cpp
#include <themarketrobo/TheMarketRobo_SDK.mqh>

input string InpApiKey = "";           // API Key from TheMarketRobo
```

### 2. Create Your Indicator Class

```cpp
class CMyIndicator : public CTheMarketRobo_Base
{
public:
    CMyIndicator() : CTheMarketRobo_Base("550e8400-e29b-41d4-a716-446655440000") {}

    virtual int on_calculate(const int rates_total, const int prev_calculated,
                             const datetime &time[], const double &open[],
                             const double &high[], const double &low[],
                             const double &close[], const long &tick_volume[],
                             const long &volume[], const int &spread[]) override
    {
        // Your custom indicator logic here
        return rates_total;
    }
};
```

### 3. Setup MQL4/MQL5 Entry Points

For indicators, set up your indicator buffers in `OnInit` as usual; create your indicator instance and call `on_init(InpApiKey)`. Forward `OnCalculate`, `OnTimer`, and `OnChartEvent` to the SDK instance so heartbeats and termination work.

> **MQL4 note:** Indicator buffer setup syntax differs between platforms. MQL5 uses `SetIndexBuffer(idx, buf, INDICATOR_DATA)` and `IndicatorSetInteger()`; MQL4 uses `SetIndexBuffer(idx, buf)` and `SetIndexStyle()` / `IndicatorDigits()` / `IndicatorShortName()`. See the MQL4 sample indicator for the exact pattern.

```cpp
CMyIndicator* indicator = NULL;

int OnInit()
{
    indicator = new CMyIndicator();
    if(CheckPointer(indicator) == POINTER_INVALID)
        return INIT_FAILED;

    // Required: the SDK finds the indicator by this name to take it off the chart, and it hides
    // that many plots when the terminal does not let it
    IndicatorSetString(INDICATOR_SHORTNAME, "My Indicator");   // MQL4: IndicatorShortName("My Indicator");
    indicator.set_indicator_short_name("My Indicator");
    indicator.set_indicator_buffer_count(1);
    return indicator.on_init(InpApiKey);
}

void OnDeinit(const int reason)
{
    if(CheckPointer(indicator) != POINTER_INVALID)
    {
        indicator.on_deinit(reason);
        delete indicator;
        indicator = NULL;
    }
}

void OnTimer()
{
    if(CheckPointer(indicator) != POINTER_INVALID)
        indicator.on_timer();
}

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[],
                const double &open[], const double &high[], const double &low[],
                const double &close[], const long &tick_volume[], const long &volume[], const int &spread[])
{
    if(CheckPointer(indicator) != POINTER_INVALID)
        return indicator.on_calculate(rates_total, prev_calculated, time, open, high, low, close, tick_volume, volume, spread);
    return rates_total;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
    if(CheckPointer(indicator) != POINTER_INVALID)
        indicator.on_chart_event(id, lparam, dparam, sparam);
}
```

## Parameter Categories

### Programmer-Defined (Hardcoded in Robot or Indicator)
- **robot_version_uuid / indicator_version_uuid**: Unique identifier assigned when registering the robot or indicator on TheMarketRobo platform
- **IRobotConfig implementation**: Configuration schema and handling logic (Expert Advisors only; indicators do not use config)

### Customer-Provided (Input Parameters)
- **api_key**: API key from TheMarketRobo platform. **For local testing**, generate a new **test license** from your Vendor Portal and use its API key with the production API (`https://api.themarketrobo.com`).
- **magic_number**: MT4/MT5 magic number for trade identification (Expert Advisors only; indicators omit this)

### SDK Constants (Hardcoded in SDK)
- **base_url**: API endpoint (`TMKR_API_BASE_URL` in `Core/CSDKConstants.mqh`)

## Feature Configuration

The SDK supports optional features that can be enabled/disabled. **Config change and symbol change support are not mandatory** — implement them only if your robot needs to react to remote config or symbol updates from the dashboard.

```cpp
// Call BEFORE on_init()
robot.set_enable_config_change_requests(false);  // Answer each config change with a refusal
robot.set_enable_symbol_change_requests(false);  // Ignore symbol changes
robot.set_token_refresh_threshold(120);          // Refresh 2 min before expiry, at most half of the token's life
robot.set_log_level(SDK_LOG_ERROR);              // Required for final product (see below)
```

### Log Level — Required for Final Product

The SDK log level controls how much is written to the Experts tab (`SDK_LOG_ALL`, `SDK_LOG_INFO`, `SDK_LOG_WARNING`, `SDK_LOG_ERROR`). **For the final product delivered to customers, the programmer must set the log level to error level (`SDK_LOG_ERROR`).** Use `SDK_LOG_ALL`, `SDK_LOG_INFO`, or `SDK_LOG_WARNING` only during development. Errors always print regardless of level.

- Set globally: `SDKSetLogLevel(SDK_LOG_ERROR);` before `on_init()`.
- Or on the instance: `robot.set_log_level(SDK_LOG_ERROR);` / `indicator.set_log_level(SDK_LOG_ERROR);` before `on_init()`.
- Or expose an input with default `SDK_LOG_ERROR`: `input ENUM_SDK_LOG_LEVEL InpLogLevel = SDK_LOG_ERROR;` then `SDKSetLogLevel(InpLogLevel);` in `OnInit()`.

## Event Handling

The SDK uses MQL4/MQL5 Chart Events for communication (`CHARTEVENT_CUSTOM` and `EventChartCustom` exist on both platforms since MQL4 build 600+):

| Event ID | Description |
|----------|-------------|
| `TMKR_EVENT_CONFIG_CHANGED` | Configuration updated from server |
| `TMKR_EVENT_SYMBOL_CHANGED` | Trading symbol status changed |
| `TMKR_EVENT_TERMINATION_START` | Session termination initiated |
| `TMKR_EVENT_TERMINATION_END` | Session termination completed |
| `TMKR_EVENT_TERMINATION_REQUESTED` | Server requested session termination |
| `TMKR_EVENT_TOKEN_REFRESH` | Authentication token refreshed |

## API Contract Compliance

The SDK produces data structures matching the API contracts exactly:

### Start Request (matches RobotStartRequest)
- api_key, robot_version_uuid, magic_number
- account_currency, initial_balance, initial_equity
- static_fields (matches static_data/v1.json)
- session_symbols (matches session_symbols/v1.json)

### Heartbeat Request (matches RobotHeartbeatRequest)
- sequence, timestamp (ISO 8601)
- dynamic_data (account_balance, account_equity, etc.)
- config_change_results (optional, with status enum)
- symbols_change_results (optional, with status enum)
- deals, positions (Robots only, while the server asks for them; since v1.6.0)

### Change Result Status Values
- `all_accepted`: All changes were applied
- `all_rejected`: No changes were applied
- `partially_accepted`: Some changes were applied

## API Reference

### CTheMarketRobo_Base / CTheMarketRobo_Bot_Base

The unified base class for both Expert Advisors and Custom Indicators. `CTheMarketRobo_Bot_Base` is a backwards-compatibility alias for `CTheMarketRobo_Base`; both refer to the same class.

#### Constructors

**Expert Advisor (Robot):**
```cpp
CTheMarketRobo_Base(string robot_version_uuid, IRobotConfig* robot_config)
```

**Custom Indicator:**
```cpp
CTheMarketRobo_Base(string indicator_version_uuid)   // One argument only; no config
```

#### Lifecycle Methods

- `on_init(string api_key, long magic_number)` — Initialize SDK for **Robot** (returns INIT_SUCCEEDED/INIT_FAILED)
- `on_init(string api_key)` — Initialize SDK for **Indicator** (no magic number)
- `on_deinit(int reason)` — Cleanup resources
- `on_timer()` — Handle timer events (heartbeats; must be forwarded from MQL4/MQL5 `OnTimer`)
- `on_chart_event(...)` — Handle chart events (must be forwarded from MQL4/MQL5 `OnChartEvent`)

#### Feature Configuration
- `set_token_refresh_threshold(int seconds)` - Set proactive token refresh
- `set_enable_config_change_requests(bool enable)` - Toggle config changes
- `set_enable_symbol_change_requests(bool enable)` - Toggle symbol changes
- `set_symbol_gate(ITMKR_SymbolGate* gate)` - Let your strategy decide which symbol changes it can apply
- `set_max_heartbeat_failure_intervals(int intervals)` - How many heartbeat intervals without a success end the session
- `set_log_level(ENUM_SDK_LOG_LEVEL level)` - Set SDK log verbosity. **For final product, must be `SDK_LOG_ERROR`.**
- `get_log_level()` - Get current log level

#### Abstract / Override Methods

- **Robot:** `on_tick()` — Main trading logic. `on_config_changed(string event_json)` — Handle config updates. `on_symbol_changed(string event_json)` — Handle symbol changes.
- **Indicator:** Override `on_calculate(rates_total, prev_calculated, time, open, high, low, close, tick_volume, volume, spread)` — return `rates_total`.

### IRobotConfig Interface

Your config class defines the **schema** (field types, keys, ranges, defaults) and implements how the SDK reads/writes config. The schema you define **MUST** conform to the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md); the Vendor Portal validates it at submission.

#### Schema Definition (Override)
- `define_schema()` - Define configuration fields using CConfigSchema
- `apply_defaults()` - Set member variables from schema defaults

#### Required Methods (Override)
- `to_json()` - Serialize to JSON
- `update_from_json(const CJAVal &config_json)` - Update from server JSON
- `update_field(string field_name, string new_value)` - Update specific field (used by SDK when applying config change requests)
- `get_field_as_string(string field_name)` - Get field as string

#### Provided Methods (Use Schema)
- `validate_field(...)` - Uses schema for validation (SDK calls this before applying each config change)
- `get_field_names(...)` - Gets keys from schema

### CConfigField Factory Methods

```cpp
CConfigField::create_integer(key, label, required, default_value)
CConfigField::create_decimal(key, label, required, default_value)
CConfigField::create_boolean(key, label, required, default_value)
CConfigField::create_radio(key, label, required, default_value)
CConfigField::create_multiple(key, label, required)
```

### CConfigField Fluent Setters

```cpp
.with_description(string)
.with_range(double min, double max)
.with_step(double)
.with_precision(int)
.with_option(string value, string label)
.with_group(string group_name, int order)
```

## Config Change and Symbol Change — Request/Response and Vendor Implementation

**Config change and symbol change support are not mandatory.** Vendors can disable them with `set_enable_config_change_requests(false)` and `set_enable_symbol_change_requests(false)`. If enabled, the SDK applies the server’s requests and builds the response; the vendor implements the config side, registers a symbol gate if the strategy cannot trade every symbol, and optionally reacts in callbacks. A config change that arrives while config changes are switched off is answered with `all_rejected`; a symbol change that arrives while symbol changes are switched off is ignored.

### Config change: request → SDK → your config → response

1. **Request:** The server sends a config change request in the heartbeat response (or start response): `robot_config_change_request` with `id` and `request` array of `{ "field_name": "key", "new_value": value }`.
2. **SDK:** For each item the SDK calls your `validate_field(field_name, new_value_str, reason)`. If valid, it calls `update_field(field_name, new_value_str)` to apply the change. It builds a result (per-item `accepted`/`applied_value` or `error_code`/`error_message`, and overall `status`: `all_accepted`/`all_rejected`/`partially_accepted`).
3. **Response:** On the **next** heartbeat the SDK sends this result in `config_change_results`.
4. **What you must implement:** `define_schema()`, `apply_defaults()`, `update_field()`, `get_field_as_string()`, `to_json()`, `update_from_json()`, and optionally `validate_field()` (or use schema-based validation). Your schema must follow the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md).
5. **Optional:** Override `on_config_changed(string event_json)` to react after changes (e.g. recalculate, log). The config object already holds the new values when this is called (or by the next `on_tick()`).

### Symbol change: request → SDK → response

1. **Request:** The server sends a symbol change request: `session_symbols_change_request` with `id` and `request` array of `{ "symbol": "EURUSD", "active_to_trade": true/false }`.
2. **SDK:** For each item the SDK asks the [symbol gate](API_REFERENCE.md#itmkr_symbolgate-interface) you registered with `set_symbol_gate()` whether your strategy can apply it; without a gate every change is accepted. A symbol that is switched on is also selected in the Market Watch with `SymbolSelect(symbol, true)`. The SDK updates its internal symbol list, builds a result, and fires a symbol change event for each accepted change so your `on_symbol_changed` is called.
3. **Response:** On the **next** heartbeat the SDK sends the result in `symbols_change_results`.
4. **Optional:** Override `on_symbol_changed(string event_json)` to react (e.g. close positions when a symbol is disabled). Event JSON contains `symbol` and `active_to_trade`.

### Summary

| Who | Responsibility |
|-----|----------------|
| SDK | Receive change request, validate it (config) or ask the gate (symbol), apply it, build results, send in next heartbeat |
| You (config) | Implement `update_field()` and `validate_field()` so the SDK can apply config changes |
| You (symbols) | Implement `ITMKR_SymbolGate` and register it with `set_symbol_gate()` if your strategy cannot trade every symbol a customer may switch on |
| You (optional) | Override `on_config_changed` / `on_symbol_changed` to react |

## Security Considerations

1. **API Key Protection**: Never hardcode API keys - use input parameters
2. **Session Monitoring**: The SDK sends a heartbeat every 60 seconds, and tries again when one fails ([what it does when the connection fails](api/important-notes.md#when-the-connection-fails))
3. **Automatic Removal**: The product takes itself off the chart when the server refuses it, when the connection stays lost for 180 seconds, and when the server ends its session
4. **Token Management**: Proactive token refresh before expiration
5. **Builds without the SDK**: `TMR_SDK_DISABLED` compiles a program without the SDK's network code, for your own development ([below](#building-without-the-sdk-tmr_sdk_disabled))

### Programmer obligations and prohibited conduct

By using this SDK you agree to the [Programmer Obligations and Prohibited Conduct](PROGRAMMER_OBLIGATIONS.md). In particular:

- **No vendor or third-party redirects.** You must not include any name, link, or address in the product that redirects the customer to the vendor or any third party. The product must always be identified as **The Market Robo** app with the sole official URL **https://www.themarketrobo.com/**.
- **No time- or condition-based third-party promotion.** You must not implement any function or behaviour that triggers after a certain time or condition (e.g. alerts or messages) that introduce or promote third parties or other programmers. See [PROGRAMMER_OBLIGATIONS.md](PROGRAMMER_OBLIGATIONS.md) for the full list of prohibited acts and legal effect.

## DLL Usage (Indicators Only)

Custom Indicators in MQL4/MQL5 cannot use the built-in `WebRequest()` function (runtime error 4014). To work around this, the SDK uses Windows DLLs for HTTP communication **only when the program is a Custom Indicator**:

| DLL | Functions Used | Purpose |
|-----|---------------|---------|
| `kernel32.dll` | `GetLastError()` | Retrieve Windows error codes for diagnostics |
| `wininet.dll` | `InternetOpenW`, `InternetConnectW`, `HttpOpenRequestW`, `HttpSendRequestExW`, `HttpEndRequestW`, `HttpQueryInfoW`, `InternetWriteFile`, `InternetReadFile`, `InternetCloseHandle`, `InternetSetOptionW`, `HttpAddRequestHeadersW` | Full HTTPS POST request lifecycle |

These imports are defined in [`Services/CWinINetHttpService.mqh`](../Services/CWinINetHttpService.mqh).

**Expert Advisors (EAs/Robots) never call a DLL**: they use the built-in MQL4/MQL5 `WebRequest()` function. Define `TMKR_NO_WININET`, as the next section shows, and the compiled EA does not import one either.

### EAs with no DLL imports at all (`TMKR_NO_WININET`, SDK v1.4.1+)

An EA never *calls* `kernel32.dll` or `wininet.dll`, but until v1.4.1 it still **compiled the two
`#import` blocks in**, because `Services/CHttpService.mqh` included `CWinINetHttpService.mqh`
unconditionally. MetaEditor records an import-table entry for every imported DLL whether or not the
code runs, so the terminal reported an SDK-integrated EA as requiring DLL imports, and a customer
running with "Allow DLL imports" off saw a warning on a robot that needs none.

Define the macro **before** the SDK include to compile the transport out:

```cpp
#define TMKR_NO_WININET            // EAs and scripts only — never in an indicator
#include <themarketrobo/TheMarketRobo_SDK.mqh>
```

| State | Compiled binary |
|-------|-----------------|
| default | `#import "kernel32.dll"` + `#import "wininet.dll"` present (unused by an EA) |
| `TMKR_NO_WININET` defined | no `#import` at all; `post_wininet()` and the include are gone |

🚫 **Never define it in an indicator.** `WebRequest()` returns 4014 from indicator context, so
WinINet is the only transport an indicator has. `CWinINetHttpService.mqh` `#error`s if it is reached
with the macro defined, and if an indicator somehow reaches `post()` anyway it is refused with
`TMKR-3011` naming the macro rather than failing as a network error.

`TMR_SDK_DISABLED` (below) is the bigger hammer — it removes the whole SDK, including the imports.
`TMKR_NO_WININET` keeps sessions, heartbeats and config management and removes only the DLL
transport an EA cannot use.

### Indicator Setup Requirement

End users must enable **"Allow DLL imports"** in MetaTrader 4 or MetaTrader 5 for any indicator that uses the SDK:

1. When attaching the indicator, in the **Common** tab, check **"Allow DLL imports"**
2. Or: Right-click an already-running indicator → **Properties** → **Common** tab → check **"Allow DLL imports"**

Without it the indicator cannot connect. MetaTrader 5 does not start it: the Experts log has the terminal's own line, `<program name> DLL loading is not allowed`, and nothing is drawn. On MetaTrader 4 the SDK tells the customer which setting to change (`TMKR-3010`) and takes the indicator off the chart. A request that fails while DLL imports are on is logged as `TMKR-3011`.

## Building Without the SDK (`TMR_SDK_DISABLED`)

A robot or indicator can be compiled without any SDK functionality. It then runs on its own — no sessions, no heartbeats, no network calls, no DLL imports. This is useful while you develop and debug your own logic: it needs no API key and no connection. A product distributed through TheMarketRobo is always built with the SDK (see the [Programmer Obligations](PROGRAMMER_OBLIGATIONS.md)).

### Usage Example

Define the switch in your program, before the include. The rest of your code stays the same:

```cpp
#define TMR_SDK_DISABLED
#include <themarketrobo/TheMarketRobo_SDK.mqh>

class CMyRobot : public CTheMarketRobo_Base
{
public:
    CMyRobot() : CTheMarketRobo_Base("uuid-here", new CMyRobotConfig()) {}
    virtual void on_tick() override { /* your logic runs in both builds */ }
};
```

Remove the define, and the SDK is back. Leave `Core/CSDKConstants.mqh` as it is: it defines `TMKR_SDK_ENABLED` by itself whenever your program does not define the switch. The one thing that needs a guard of yours is code that uses `m_sdk_context`, a member that exists only with the SDK: put it between `#ifdef TMKR_SDK_ENABLED` and `#endif`.

### Behavior

| State | Description |
|-------|-------------|
| **`TMR_SDK_DISABLED` not defined** (default) | Full SDK: sessions, heartbeats, JWT auth, config/symbol management, DLL imports (indicators) |
| **`TMR_SDK_DISABLED` defined** | Stub mode: `on_init()` returns `INIT_SUCCEEDED` immediately, all other SDK methods are no-ops, your trading/indicator logic runs normally |

### What Happens When It Is Defined

- `on_init(api_key, magic_number)` / `on_init(api_key)` → returns `INIT_SUCCEEDED`; at the info log level it also prints `SDK Info: TMR_SDK_DISABLED is defined — running in standalone mode.`
- `on_deinit()`, `on_timer()`, `on_chart_event()` → no-ops
- `on_tick()`, `on_calculate()` → your overridden logic executes normally
- `CSDKContext`, `CSessionManager`, `CTokenManager` and the HTTP services are not compiled; the configuration, JSON and logging classes are, so that your code compiles in both builds
- The compiled program imports no DLL, makes no HTTP request and holds no API address

This is decided when the program is compiled, not while it runs.

## MQL4 Platform Notes

The SDK supports both MetaTrader 4 (build 600+) and MetaTrader 5 from a single codebase. The `TMR_Platform.mqh` header handles all platform differences automatically.

### What works identically on both platforms
- Session registration, heartbeats, termination
- JWT authentication and token refresh
- Remote configuration and symbol change handling (EAs)
- JSON serialization, HTTP communication, timer management
- All OOP patterns (classes, inheritance, virtual functions)
- Event handlers: `OnInit`, `OnDeinit`, `OnTick`, `OnTimer`, `OnChartEvent`, `OnCalculate`

### MQL4 limitations (handled gracefully)

> For a complete reference on MQL4/MQL5 platform differences, sentinel values, and the indicator security model, see **[MQL4 Cross-Platform & Indicator Security](MQL4_CROSS_PLATFORM.md)**.

| Feature | MQL4 Behavior |
|---------|--------------|
| **Indicator self-removal** | MQL4 has `ChartIndicatorDelete()` but restricts chart operations to EAs/scripts. The SDK uses 3-layer secure termination: (1) tries `ChartIndicatorDelete` (works for self-deletion on many MT4 builds), (2) functional death — hides all draws and blocks calculation, (3) persistent kill file — blocks restart on timeframe change. |
| **Some symbol metadata** | Properties like `SYMBOL_COUNTRY`, `SYMBOL_SECTOR_NAME`, `SYMBOL_INDUSTRY_NAME` are MQL5-only. These fields are omitted from the session payload on MQL4. |
| **OrderCalcMargin** | MQL4 has no equivalent. Margin data is reported as 0 (unavailable) on MQL4. |
| **Some account properties** | `ACCOUNT_MARGIN_MODE`, `ACCOUNT_CURRENCY_DIGITS`, `ACCOUNT_FIFO_CLOSE`, `ACCOUNT_HEDGE_ALLOWED` are MQL5-only and omitted on MQL4. Most `TERMINAL_*` properties exist on both platforms; only `TERMINAL_X64` is MQL5-exclusive. |

### Indicator buffer setup (MQL4 vs MQL5)
The indicator buffer setup syntax differs between platforms. This affects **sample code only**, not the SDK core:

**MQL5:**
```cpp
SetIndexBuffer(0, Buffer, INDICATOR_DATA);
IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
IndicatorSetString(INDICATOR_SHORTNAME, "MyIndicator");
```

**MQL4:**
```cpp
SetIndexBuffer(0, Buffer);
SetIndexStyle(0, DRAW_LINE);
IndicatorDigits(Digits);
IndicatorShortName("MyIndicator");
```

## Support

For additional support:
- Review the SDK source code for implementation details
- Contact TheMarketRobo support team

---

*Last updated: 2026*
*SDK version: `TMKR_SDK_VERSION` in [`Core/CSDKConstants.mqh`](../Core/CSDKConstants.mqh), with the change list above it*

