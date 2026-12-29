# SDK API Reference

> **Platform support:** This API reference applies to both MQL4 (build 600+) and MQL5. The SDK uses a single codebase; the `TMR_Platform.mqh` compatibility header handles all platform differences internally.

> **Names:** The SDK's own names start with `CTMKR_`, `ITMKR_`, `ENUM_TMKR_`, `TMKR_` or `TMR_`, so that they cannot meet one of yours. The shorter names in the examples (`CTheMarketRobo_Base`, `IRobotConfig`, `CConfigField`, `CJAVal`, `SDK_LOG_ERROR`, …) are aliases of them from `TMKR_Compat.mqh`. Both compile, so code written with the older names needs no change.

## CTheMarketRobo_Bot_Base / CTheMarketRobo_Base

The main abstract base class for creating trading robots (Expert Advisors) and Custom Indicators on both MQL4 and MQL5.
Note: Both names are aliases of `CTMKR_RobotBase`, the one parent class.

### Constructor — Expert Advisor (Robot)

```cpp
CTheMarketRobo_Base(string robot_version_uuid, IRobotConfig* robot_config)
```

**Parameters:**
- `robot_version_uuid`: Programmer-defined UUID assigned by TheMarketRobo platform (36 characters)
- `robot_config`: Pointer to your robot's configuration class implementing `IRobotConfig`

**Description:** Creates the SDK base class for a Robot with programmer-defined robot version and configuration.

### Constructor — Custom Indicator

```cpp
CTheMarketRobo_Base(string robot_version_uuid)
```

**Parameters:**
- `robot_version_uuid`: Programmer-defined UUID assigned by TheMarketRobo platform (36 characters)

**Description:** Creates the SDK base class for an Indicator. Indicators do not use remote configurations.

**Destructor:** `~CTheMarketRobo_Base()` — Frees `m_sdk_context` and `m_robot_config` (if dynamic). Call `on_deinit()` before destroying the instance (e.g. from `OnDeinit`).

---

### Lifecycle Methods

#### on_init

```cpp
// For Robots (Expert Advisors):
virtual int on_init(string api_key, long magic_number)

// For Custom Indicators:
virtual int on_init(string api_key)
```

**Parameters:**
- `api_key`: Customer-provided API key from TheMarketRobo platform (input parameter)
- `magic_number`: (Robots only) Customer-provided MT4/MT5 magic number for trade identification (input parameter)

**Returns:** `INIT_SUCCEEDED` or `INIT_FAILED`

**Description:** Initializes the SDK, establishes session with server, and starts the timer. Indicators automatically have `PRODUCT_TYPE_INDICATOR` set, bypass magic numbers, and disable config/symbol change requests. Works identically on MQL4 (build 600+) and MQL5.

**Note:** The API base URL is a constant of the SDK (`TMKR_API_BASE_URL`). Robot configuration must follow the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md); the Vendor Portal validates it at submission.

**When the server refuses the session:** `on_init()` returns `INIT_FAILED`, alerts the trader with the reason on one code-first line — e.g. `[TMKR-2005] TheMarketRobo: Your license has expired or has not started yet. …` — prints the server's technical detail to the Experts log, and removes the product (robots call `ExpertRemove()`, indicators remove themselves on the next tick). Before SDK v1.4.0 every refusal was reported as `TMKR-3020` "Could not connect".

**When all sessions of the licence are in use** (`TMKR-4004`), the SDK tries the start again every 60 seconds for 7 minutes, because a session that nobody ended closes by itself in that time. A Robot waits inside `on_init()`, so it does not trade without a session, and it tells the customer at once. An Indicator's `on_init()` returns `INIT_SUCCEEDED`: it draws, starts from its timer as soon as a session is free, and tells the customer after about ten seconds. When the 7 minutes are over, the start is refused like any other.

**When a Robot gets no answer** (`TMKR-3020`), it waits in the same way: a computer that starts can load its charts before its network is up. An Indicator does not wait for an answer, because it draws while it waits, and without an answer nobody has said that it may. When the server's address is not in the terminal's list of allowed URLs, the Robot leaves the chart at once, and the alert names the setting (`TMKR-3001`).

---

#### get_start_refusal / get_start_refusal_code

```cpp
ENUM_TMKR_START_REFUSAL get_start_refusal() const
string get_start_refusal_code() const
```

**Returns:** why `on_init()` could not start a session, and the `TMKR-####` code the SDK alerted for it (`""` when there was no refusal). The trader has already been told — read these only if your code wants to react.

| `ENUM_TMKR_START_REFUSAL` | Code | Meaning |
|---|---|---|
| `TMKR_START_OK` | — | Session started (or an indicator session resumed) |
| `TMKR_START_NOT_ATTEMPTED` | `TMKR-9010` if a start failed internally | No start was attempted (Strategy Tester, local validation, kill file, or an Indicator on MetaTrader 4 without "Allow DLL imports") |
| `TMKR_START_KEY_NOT_RECOGNIZED` | `TMKR-2001` | API key not recognized. The server answers an unknown, mistyped, deleted or rotated-out key identically, so the SDK cannot say which |
| `TMKR_START_LICENSE_EXPIRED` | `TMKR-2005` | License expired or not yet started |
| `TMKR_START_LICENSE_INACTIVE` | `TMKR-2006` | License not active (or restricted to another account type) |
| `TMKR_START_VERSION_NOT_COVERED` | `TMKR-2008` | This build is not covered by the license |
| `TMKR_START_SUBMISSION_NOT_TESTABLE` | `TMKR-2009` | Test license whose submission is not in a testable state |
| `TMKR_START_MAX_SESSIONS` | `TMKR-4004` | Concurrent-session limit reached. An Indicator has this value also while it waits for a free session |
| `TMKR_START_RATE_LIMITED` | `TMKR-3050` | Too many start attempts |
| `TMKR_START_REQUEST_REJECTED` | `TMKR-4008`–`4010` | The request failed server validation |
| `TMKR_START_SERVER_ERROR` | `TMKR-9xxx` / HTTP 5xx | Server-side failure |
| `TMKR_START_NO_CONNECTION` | `TMKR-3020` | No HTTP response. For a Robot the code is `TMKR-3001` when the server's address is not in the terminal's list of allowed URLs |
| `TMKR_START_CONFIG_INVALID` | `TMKR-9010` | The server's initial configuration failed validation |
| `TMKR_START_UNKNOWN` | the server's code, else `TMKR-3020` | Any other refusal |

A code the SDK does not know yet is still shown verbatim, with its `themarketrobo.com/problems/<code>` link. Added in SDK v1.4.0; in `TMR_SDK_DISABLED` builds `get_start_refusal()` always returns `TMKR_START_NOT_ATTEMPTED`.

---

#### on_deinit

```cpp
virtual void on_deinit(const int reason)
```

**Parameters:**
- `reason`: MQL4/MQL5 deinitialization reason code

**Description:** Ends the session and cleans up SDK resources. An Indicator that the terminal unloads only to load it again (another timeframe, symbol or input, a new compilation, a template) saves its session instead and goes on in it. Taken off the chart, or on another trading account, it ends its session.

A Robot that MetaTrader has told to stop cannot end its session here. The terminal sends nothing for it any more, whether somebody took it off the chart or its own code called `ExpertRemove()`. The journal says so, and the platform ends the session by itself within a few minutes. Until then the session counts for the license. A Robot that stops by itself avoids that with [`terminate()`](#ending-the-session-yourself).

---

#### on_timer

```cpp
virtual void on_timer()
```

**Description:** Handles periodic tasks including heartbeats and proactive token refresh. The SDK sets the timer to one second; call this from your `OnTimer()`. Here the SDK also tries again what has failed, and takes the product off the chart when its session has ended.

---

#### on_chart_event

```cpp
virtual void on_chart_event(const int id, const long &lparam, const double &dparam, const string &sparam)
```

**Parameters:**
- `id`: Event identifier
- `lparam`: Long parameter
- `dparam`: Double parameter
- `sparam`: String parameter (contains JSON for SDK events)

**Description:** Processes SDK chart events. The SDK handles: `TMKR_EVENT_CONFIG_CHANGED`, `TMKR_EVENT_SYMBOL_CHANGED` (Robots only), `TMKR_EVENT_TERMINATION_START`, `TMKR_EVENT_TERMINATION_END`, `TMKR_EVENT_TERMINATION_REQUESTED`. For config/symbol events, only Robots receive callbacks; `sparam` contains the event JSON. The SDK also sends `TMKR_EVENT_TOKEN_REFRESH` and does nothing on it itself: it is there for your own code.

---

### Feature Configuration Methods

Call these **BEFORE** `on_init()` for best results.

#### set_token_refresh_threshold

```cpp
void set_token_refresh_threshold(int seconds)
```

**Parameters:**
- `seconds`: Number of seconds before token expiration to trigger proactive refresh

**Default:** 60 seconds (`TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD` in CSDKConstants.mqh)  
**Range:** 60–3600 seconds  

**Note (v1.3.1):** The EFFECTIVE threshold is clamped to half the token's real lifetime (`exp - iat`, fallback `expires_in`), so a value equal to or greater than the JWT expiration time (e.g. 300 seconds against 300-second tokens) no longer triggers an immediate-refresh loop — such a token refreshes once at ~half its life. A refresh that gets no answer, or a server error, is tried again every 30 seconds (`TMKR_TOKEN_REFRESH_RETRY_SECONDS`); a refusal ends the session at once.

---

#### set_max_heartbeat_failure_intervals

```cpp
void set_max_heartbeat_failure_intervals(int intervals)
```

**Parameters:**
- `intervals`: How many heartbeat intervals may pass without a heartbeat that succeeds; at least 1

**Default:** 3 (`TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS` in CSDKConstants.mqh). With the usual interval of 60 seconds, the product leaves the chart after 180 seconds without a success.

**Note:** A heartbeat that fails is sent again one interval later, and one failure alone never ends a session. The product goes on meanwhile. See [When the Connection Fails](api/important-notes.md#when-the-connection-fails).

---

#### set_enable_config_change_requests

```cpp
void set_enable_config_change_requests(bool enable)
```

**Parameters:**
- `enable`: When `false`, SDK refuses config change requests from server: it answers `all_rejected`, and each field with `READ_ONLY_FIELD` and "This robot does not accept changes to its settings while it is running."

**Default:** `true` (enabled)

**Note:** Config change support is **not mandatory**. Disable it if your robot does not need remote config updates. Call before `on_init()`.

---

#### set_enable_symbol_change_requests

```cpp
void set_enable_symbol_change_requests(bool enable)
```

**Parameters:**
- `enable`: When `false`, SDK ignores symbol change requests from server

**Default:** `true` (enabled)

**Note:** Symbol change support is **not mandatory**. Disable it if you do not need to react to remote symbol enable/disable. Call before `on_init()`.

---

#### set_symbol_gate

```cpp
void set_symbol_gate(ITMKR_SymbolGate* gate)
```

**Parameters:**
- `gate`: Your implementation of [`ITMKR_SymbolGate`](#itmkr_symbolgate-interface), or `NULL` for none

**Description:** **Robots only.** Registers the object that decides whether your robot takes a symbol change. Without one, every symbol change is accepted. The SDK does not delete the object: it is yours, and it must live as long as the robot does. Call before `on_init()`.

---

#### set_log_level

```cpp
void set_log_level(ENUM_TMKR_LOG_LEVEL level)
```

**Parameters:**
- `level`: One of `SDK_LOG_ALL`, `SDK_LOG_INFO`, `SDK_LOG_WARNING`, `SDK_LOG_ERROR`

**Description:** Sets the SDK log verbosity. Errors always print regardless of level. **For the final product delivered to customers, the programmer must set the log level to `SDK_LOG_ERROR`.** Use higher verbosity only during development. Call before `on_init()`, or set globally with `SDKSetLogLevel(level)`.

**Default:** `SDK_LOG_ERROR` since v1.5.0 (it was `SDK_LOG_ALL` before), so a product that never calls this is quiet.

---

#### get_log_level

```cpp
ENUM_TMKR_LOG_LEVEL get_log_level() const
```

**Returns:** Current log level.

---

#### set_indicator_short_name

```cpp
void set_indicator_short_name(string short_name)
```

**Parameters:** `short_name` — The indicator's short name set via `IndicatorShortName()`.

**Description:** **Required for indicators.** Must be called during `OnInit()` before `on_init()`. The SDK uses this name for `ChartIndicatorDelete()` self-removal on termination. If not set, the SDK cannot auto-remove the indicator and logs a security warning.

---

#### set_indicator_buffer_count

```cpp
void set_indicator_buffer_count(int count)
```

**Parameters:** `count` — Number of indicator buffers registered with `SetIndexBuffer()`.

**Description:** **Required for indicators.** Call during `OnInit()` after `SetIndexBuffer()` calls. Used by the SDK's secure termination to hide all indicator draw styles (`DRAW_NONE`) when the indicator is killed. Without this, terminated indicators may still display stale visual output.

---

#### is_killed

```cpp
bool is_killed() const
```

**Returns:** `true` if the indicator has been functionally killed: its session has ended and the terminal did not take it off the chart, or a kill file from such an end was found at the start.

**Description:** Check this at the top of `OnCalculate()` in your indicator code. If `true`, return `rates_total` immediately to skip all calculation. The SDK base class checks this in `on_timer()` automatically, but `OnCalculate()` is called by MetaTrader directly before the SDK can intercept it.

---

#### print_sdk_configuration

```cpp
void print_sdk_configuration() const
```

**Description:** Prints current SDK configuration to the Experts log for debugging. It prints only at the log levels `SDK_LOG_INFO` and `SDK_LOG_ALL`.

---

### Virtual Callbacks (Override in Robot or Indicator)

These methods have **default empty implementations** (not pure virtual). Override them in your EA or Indicator as needed.

#### on_tick

```cpp
virtual void on_tick() {}  // Default: no-op. Override in Robot.
```

**Description:** Main trading logic for Expert Advisors. Your own `OnTick()` calls it, so it runs on every tick while the robot is on the chart, also while the SDK tries again after a lost connection. Indicators do not use this.

---

#### on_calculate

```cpp
virtual int on_calculate(const int rates_total, const int prev_calculated,
                         const datetime &time[], const double &open[],
                         const double &high[], const double &low[],
                         const double &close[], const long &tick_volume[],
                         const long &volume[], const int &spread[]) { return rates_total; }
```

**Description:** Main indicator logic. Override when building a Custom Indicator. Return `rates_total`. Robots use the default no-op.

---

#### on_config_changed

```cpp
virtual void on_config_changed(string event_json) {}  // Override in Robot.
```

**Parameters:** `event_json` — JSON string with `field`, `old_value` and `new_value`, each a text ([the event](#configuration-change-event)). One call for each field that was changed.

**Description:** Called when the server has sent a configuration change request and the SDK has applied it (via your `update_field()`). **Robots only**; Indicators do not receive this event. **Optional:** Override only if you need to react (e.g. recalculate, log); the config object already holds the new values. To support config changes at all, you must implement `IRobotConfig::update_field()` and `validate_field()`; see the section *Config change and symbol change — request/response* below.

---

#### on_symbol_changed

```cpp
virtual void on_symbol_changed(string event_json) {}  // Override in Robot.
```

**Parameters:** `event_json` — JSON string with symbol change details (e.g. `symbol`, `active_to_trade`).

**Description:** Called when the server has sent a symbol change request and the SDK has accepted it. **Robots only**; Indicators do not receive this event. **Optional:** Override only if you need to react (e.g. close positions when a symbol is disabled). To decide whether your robot takes a change, register a [symbol gate](#itmkr_symbolgate-interface): this callback comes after the decision. You can disable symbol change requests with `set_enable_symbol_change_requests(false)`.

---

#### on_termination_requested

```cpp
virtual void on_termination_requested(string event_json);
```

**Parameters:** `event_json` — JSON string with a `reason` field (server-requested termination).

**Description:** Called when the server requested session termination (e.g. from heartbeat response or customer "End Session" button), and only then: not when the connection is lost or a token refresh is refused. Default behavior: Alert the user; for Robots call `ExpertRemove()`; for Indicators apply 3-layer secure termination (try `ChartIndicatorDelete` → functional death → persistent kill file).

Override it to tell the customer in your own words or to finish your own work. The session has ended, so an override does not keep the product on the chart: when it does not take the product off, the SDK does so at its next step, at most about a second later.

---

### Public Getters (Read-Only)

#### get_robot_version_uuid

```cpp
string get_robot_version_uuid() const
```

**Returns:** The version UUID passed to the constructor (robot or indicator).

---

#### get_token_refresh_threshold

```cpp
int get_token_refresh_threshold() const
```

**Returns:** Current token refresh threshold in seconds (before expiration).

---

#### is_indicator_mode / is_robot_mode

```cpp
bool is_indicator_mode() const
bool is_robot_mode() const
```

**Returns:** `true` if the instance was initialized as an Indicator or Robot respectively. Useful inside shared code or `on_termination_requested`.

---

#### get_max_heartbeat_failure_intervals

```cpp
int get_max_heartbeat_failure_intervals() const
```

**Returns:** How many heartbeat intervals may pass without a heartbeat that succeeds, before the product leaves the chart.

---

#### is_config_change_requests_enabled / is_symbol_change_requests_enabled

```cpp
bool is_config_change_requests_enabled() const
bool is_symbol_change_requests_enabled() const
```

**Returns:** Whether the robot takes config changes and symbol changes from the server. `false` for an Indicator.

---

#### is_in_tester_mode

```cpp
bool is_in_tester_mode() const
```

**Returns:** `true` when `on_init()` found the Strategy Tester. The SDK is offline then: no API key, no requests. Your `on_tick()` and `on_calculate()` run as usual. See the [Strategy Tester Guide](STRATEGY_TESTER_GUIDE.md).

---

#### is_pending_removal

```cpp
bool is_pending_removal() const
```

**Returns:** `true` for an Indicator whose `on_init()` failed and that takes itself off the chart at its next event. An Indicator cannot do that inside `OnInit()`.

---

### Ending the Session Yourself

`m_sdk_context` is a protected member of the base class. Your own class can end its session with it, for example after a daily loss limit:

```cpp
// The Strategy Tester runs without a session, so test the pointer first
if(CheckPointer(m_sdk_context) != POINTER_INVALID)
    m_sdk_context.terminate("Daily loss limit reached");
```

The customer reads your text in an alert, the server gets it with the end of the session, and the SDK takes the product off the chart at its next step. A Robot must not call `ExpertRemove()` for that: MetaTrader sends nothing for it afterwards, so its session stays open and counts for the license until the platform ends it. If your product must also compile without the SDK, put the call between `#ifdef TMKR_SDK_ENABLED` and `#endif` ([Building without the SDK](README.md#building-without-the-sdk-tmr_sdk_disabled)).

---

## IRobotConfig Interface

Abstract base class for robot configuration with schema support.

### Schema Definition Methods (Override)

#### define_schema

```cpp
virtual void define_schema() = 0
```

**Description:** Define your configuration fields using `m_schema.add_field()` with `CConfigField` factory methods.

---

#### apply_defaults

```cpp
virtual void apply_defaults() = 0
```

**Description:** Set member variables to default values using `m_schema.get_default_*()` methods.

---

### Configuration Methods (Override)

#### to_json

```cpp
virtual string to_json() = 0
```

**Returns:** JSON string representation of current configuration values

---

#### update_from_json

```cpp
virtual bool update_from_json(const CJAVal &config_json) = 0
```

**Parameters:**
- `config_json`: JSON object from server

**Returns:** `true` if update successful

---

#### update_field

```cpp
virtual bool update_field(string field_name, string new_value) = 0
```

**Parameters:**
- `field_name`: Field to update
- `new_value`: New value as string

**Returns:** `true` if update successful

---

#### get_field_as_string

```cpp
virtual string get_field_as_string(string field_name) = 0
```

**Parameters:**
- `field_name`: Field name

**Returns:** Field value as string

---

### Provided Methods (Use Schema)

#### validate_field

```cpp
virtual bool validate_field(string field_name, string new_value, string &reason)
```

**Description:** Validates value using schema. Override only if you need custom validation.

---

#### get_field_names

```cpp
virtual void get_field_names(string &field_names[])
```

**Description:** Returns all field names from schema.

---

#### get_schema

```cpp
CConfigSchema* get_schema()
```

**Returns:** Pointer to the configuration schema object.

---

#### get_schema_json

```cpp
string get_schema_json()
```

**Returns:** Schema serialized as a JSON string.

---

#### get_field_definition

```cpp
CConfigField* get_field_definition(string key)
```

**Parameters:** `key` — Field key (e.g. `"max_trades"`).

**Returns:** Pointer to the `CConfigField` for that key, or `NULL` if not found.

---

## ITMKR_SymbolGate Interface

Lets your robot refuse a symbol change **before** the SDK answers the server. Defined in `Interfaces/ITMKR_SymbolGate.mqh`; `TheMarketRobo_SDK.mqh` includes it.

#### can_apply_symbol_change

```cpp
virtual bool can_apply_symbol_change(const string symbol, const bool active_to_trade) = 0
```

**Parameters:**
- `symbol`: The symbol that the server asks about
- `active_to_trade`: `true` to switch trading on for it, `false` to switch it off

**Returns:** `true` when your robot takes the change. `false` refuses it: the server gets `accepted: false` with the code `SYMBOL_NOT_TRADED`, and `on_symbol_changed()` is not called.

**Description:** The SDK calls it once for each symbol of a request. Keep it cheap, and change nothing in it: on `true` the SDK makes the change itself and then calls `on_symbol_changed()`. A symbol that is not in the session is refused before your gate is asked.

**Example:** a robot that trades one symbol only.

```cpp
class CMySymbolGate : public ITMKR_SymbolGate
{
public:
    virtual bool can_apply_symbol_change(const string symbol, const bool active_to_trade) override
    {
        return !active_to_trade || symbol == _Symbol;
    }
};

CMySymbolGate g_symbol_gate;

// In OnInit(), before on_init():
robot.set_symbol_gate(GetPointer(g_symbol_gate));
```

---

## CConfigField

Factory class for creating configuration field definitions.

### Factory Methods

```cpp
static CConfigField* create_integer(string key, string label, bool required, int default_value)
static CConfigField* create_decimal(string key, string label, bool required, double default_value)
static CConfigField* create_boolean(string key, string label, bool required, bool default_value)
static CConfigField* create_radio(string key, string label, bool required, string default_value)
static CConfigField* create_multiple(string key, string label, bool required)
```

### Fluent Setters

```cpp
CConfigField* with_description(string description)
CConfigField* with_placeholder(string placeholder)
CConfigField* with_tooltip(string tooltip)
CConfigField* with_group(string group_name, int order)
CConfigField* with_disabled(bool disabled)
CConfigField* with_hidden(bool hidden)
CConfigField* with_range(double min_val, double max_val)
CConfigField* with_step(double step_val)
CConfigField* with_precision(int precision_val)  // Decimal only
CConfigField* with_option(string value, string label)  // Radio/Multiple
CConfigField* with_option_numeric(double value, string label)
CConfigField* with_selection_limits(int min_sel, int max_sel)  // Multiple only
CConfigField* with_default_selections(string &selections[])  // Multiple only
CConfigField* with_depends_on(CConfigDependency* dependency)
```

**Options:** For a choice that the customer may change while the robot runs, use `with_option()` with a text.

**Dependencies:** Use `CConfigDependency` (Models/CConfigField.mqh) to show a field only when another field matches a condition. Example: `dep.set_bool_value("use_trailing_stop", CONDITION_EQUALS, true);` then `.with_depends_on(dep)` on the dependent field. Conditions: `CONDITION_EQUALS`, `CONDITION_NOT_EQUALS`, `CONDITION_GREATER_THAN`, `CONDITION_LESS_THAN`, `CONDITION_GREATER_THAN_OR_EQUAL`, `CONDITION_LESS_THAN_OR_EQUAL`, `CONDITION_CONTAINS`, `CONDITION_NOT_CONTAINS`.

### Usage Example

```cpp
virtual void define_schema() override
{
    m_schema.add_field(
        CConfigField::create_integer("max_trades", "Max Trades", true, 5)
            .with_range(1, 20)
            .with_description("Maximum concurrent trades")
            .with_group("Risk Management", 1)
    );
    
    m_schema.add_field(
        CConfigField::create_decimal("stop_loss", "Stop Loss %", true, 1.5)
            .with_range(0.5, 5.0)
            .with_precision(1)
    );
    
    m_schema.add_field(
        CConfigField::create_radio("mode", "Trading Mode", true, "moderate")
            .with_option("conservative", "Conservative")
            .with_option("moderate", "Moderate")
            .with_option("aggressive", "Aggressive")
    );
}
```

---

## CConfigSchema

Container for robot configuration schema. Defined in `Models/CConfigSchema.mqh`.

### Methods

```cpp
void add_field(CConfigField* field)
CConfigField* get_field(string key)
CConfigField* get_field_by_index(int index)
int get_field_count()
void get_field_keys(string &keys[])

// Default value getters (key = field key string, e.g. "max_trades")
int get_default_int(string key)
double get_default_double(string key)
bool get_default_bool(string key)
string get_default_string(string key)

// Validation
bool validate_field_value(string key, int value, string &reason)
bool validate_field_value(string key, double value, string &reason)
bool validate_field_value(string key, bool value, string &reason)
bool validate_field_value(string key, string value, string &reason)

// Serialization
CJAVal* to_json()           // Returns JSON object (caller must delete)
string to_json_string()     // Returns JSON string
```

---

## SDK Events

Defined in `Utils/CSDK_Events.mqh`. Event IDs are based on `CHARTEVENT_CUSTOM` so they do not collide with MQL4/MQL5 built-in events.

### Event Constants

```cpp
#define TMKR_EVENT_CONFIG_CHANGED          (CHARTEVENT_CUSTOM + 1000)
#define TMKR_EVENT_SYMBOL_CHANGED          (CHARTEVENT_CUSTOM + 1001)
#define TMKR_EVENT_TERMINATION_START       (CHARTEVENT_CUSTOM + 1002)
#define TMKR_EVENT_TERMINATION_END         (CHARTEVENT_CUSTOM + 1003)
#define TMKR_EVENT_TOKEN_REFRESH           (CHARTEVENT_CUSTOM + 1004)
#define TMKR_EVENT_TERMINATION_REQUESTED   (CHARTEVENT_CUSTOM + 1005)  // Server requested termination
```

The numeric offset (1000–1005) is used when calling `EventChartCustom()`. The base class switches on the full constant (e.g. `TMKR_EVENT_CONFIG_CHANGED`) in `on_chart_event`.

Every program on the chart gets these events, also those of another SDK product. The SDK looks at its own session before it acts on the end of one.

### Event Data Structures

Each event but the requested termination names itself in `type`.

#### Configuration Change Event

```json
{
  "type": "config_change",
  "field": "max_trades",
  "old_value": "5",
  "new_value": "10"
}
```

#### Symbol Change Event

```json
{
  "type": "symbol_change",
  "symbol": "EURUSD",
  "active_to_trade": true
}
```

#### Termination Event

Sent before (`TMKR_EVENT_TERMINATION_START`, `success` is `false`) and after (`TMKR_EVENT_TERMINATION_END`) the request to `/robot/end`. After it, `success` says whether the server confirmed the end.

```json
{
  "type": "termination",
  "reason": "normal_shutdown",
  "success": true,
  "message": "Session terminated successfully.",
  "session_id": 12345
}
```

#### Requested Termination Event

```json
{
  "reason": "Session terminated by server"
}
```

#### Token Refresh Event

Sent after each refresh that worked. A refresh that failed sends no event: it is tried again.

```json
{
  "type": "token_refresh",
  "success": true,
  "message": "Token refreshed successfully"
}
```

---

## Config change and symbol change — request/response

Config change and symbol change support are **optional**. Disable with `set_enable_config_change_requests(false)` and `set_enable_symbol_change_requests(false)`. A config change is refused then, with an answer to the server; a symbol change is ignored.

### Config change

1. **Request:** Server sends `robot_config_change_request` in heartbeat (or start) response: `{ "id": "...", "request": [ { "field_name": "key", "new_value": value }, ... ] }`.
2. **SDK:** For each item calls your `validate_field(field_name, new_value_str, reason)`; if valid, calls `update_field(field_name, new_value_str)`. Builds result: per-item `accepted`, `applied_value` or `error_code`/`error_message`; overall `status` (`all_accepted`/`all_rejected`/`partially_accepted`).
3. **Response:** SDK sends result in `config_change_results` on the **next** heartbeat.
4. **Vendor must implement:** `update_field()`, `get_field_as_string()`, `to_json()`, `update_from_json()`, and `define_schema()`/`apply_defaults()` matching the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md). Optionally `validate_field()` (or use schema); optionally override `on_config_changed()` to react.

### Symbol change

1. **Request:** Server sends `session_symbols_change_request`: `{ "id": "...", "request": [ { "symbol": "EURUSD", "active_to_trade": true/false }, ... ] }`.
2. **SDK:** For each item asks your [symbol gate](#itmkr_symbolgate-interface), if you registered one. A symbol that is switched on is selected in the terminal. Then updates internal list, builds result, fires `on_symbol_changed` event for each change that was accepted. Per-item `accepted`, `applied_active_to_trade` or `error_code`/`error_message`: `SYMBOL_NOT_TRADED` (your gate refused), `SYMBOL_UNAVAILABLE` (the terminal does not have it), `SYMBOL_NOT_FOUND` (not in this session).
3. **Response:** SDK sends result in `symbols_change_results` on the **next** heartbeat.
4. **Vendor:** Optionally register a gate with `set_symbol_gate()` to decide, and override `on_symbol_changed()` to react (e.g. close positions when a symbol is disabled). The SDK keeps the symbol list, but it does not stop your own code from trading a symbol that was switched off.

---

## SDK Constants

Defined in `Core/CSDKConstants.mqh`:

```cpp
// SDK Version: the one place it is written. The WinINet user agent
// ("TheMarketRoboSDK/<version>") and /robot/start's "sdk_version" read it.
#define TMKR_SDK_VERSION "<major>.<minor>.<patch>"

// UUID Length
#define TMKR_UUID_LENGTH 36

// API Configuration (no trailing slash; endpoints are concatenated, e.g. base_url + "/robot/start")
#define TMKR_API_BASE_URL "https://api.themarketrobo.com"

// Token refresh
#define TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD 60    // Seconds before token expiry to refresh
#define TMKR_TOKEN_REFRESH_RETRY_SECONDS 30        // A refresh that failed is tried again after this time
#define TMKR_TOKEN_REFRESH_GRACE_SECONDS 300       // ... until this long after the token's end

// Start while all sessions of the licence are in use; for a Robot also a start without an answer
#define TMKR_START_RETRY_SECONDS 60                // It is tried again after this time
#define TMKR_START_WAIT_SECONDS 420                // ... for this long

// Heartbeat
#define TMKR_DEFAULT_HEARTBEAT_INTERVAL 60         // Fallback heartbeat interval (seconds)
#define TMKR_MAX_HEARTBEAT_INTERVAL 300            // Max heartbeat interval (seconds)
#define TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS 3  // Intervals without a heartbeat that succeeds, before removal

// Trade report (since v1.6.0): the most one heartbeat carries. The end of a session carries as many deals at most
#define TMKR_MAX_DEALS_PER_HEARTBEAT 50
#define TMKR_MAX_POSITIONS_PER_HEARTBEAT 200

// HTTP
#define TMKR_HTTP_TIMEOUT 5000  // 5 seconds

// Error Codes (for config/symbol change result reporting)
#define TMKR_ERROR_INVALID_VALUE      "INVALID_VALUE"
#define TMKR_ERROR_OUT_OF_RANGE       "OUT_OF_RANGE"
#define TMKR_ERROR_FIELD_NOT_FOUND    "FIELD_NOT_FOUND"
#define TMKR_ERROR_READ_ONLY_FIELD    "READ_ONLY_FIELD"
#define TMKR_ERROR_SYMBOL_NOT_FOUND   "SYMBOL_NOT_FOUND"
#define TMKR_ERROR_SYMBOL_UNAVAILABLE "SYMBOL_UNAVAILABLE"
#define TMKR_ERROR_TRADING_DISABLED   "TRADING_DISABLED"
#define TMKR_ERROR_SYMBOL_NOT_TRADED  "SYMBOL_NOT_TRADED"

// Change Result Status (for heartbeat config/symbol results)
#define TMKR_STATUS_ALL_ACCEPTED       "all_accepted"
#define TMKR_STATUS_ALL_REJECTED       "all_rejected"
#define TMKR_STATUS_PARTIALLY_ACCEPTED "partially_accepted"
```

These names with `SDK_` instead of `TMKR_` (`SDK_API_BASE_URL`, `SDK_EVENT_CONFIG_CHANGED`, `ENUM_SDK_SESSION_STATE`, …), as earlier editions of this page printed them, are aliases and compile too.

---

## Session States

```cpp
enum ENUM_TMKR_SESSION_STATE
{
    SDK_SESSION_NONE,       // No session
    SDK_SESSION_STARTING,   // Session is being started
    SDK_SESSION_ACTIVE,     // Session is active
    SDK_SESSION_REFRESHING, // Token is being refreshed
    SDK_SESSION_ENDING,     // Session is being terminated
    SDK_SESSION_ENDED       // Session has ended
};
```

**Defined in:** `Core/CSDKConstants.mqh`

---

## Product Types

```cpp
enum ENUM_TMKR_PRODUCT_TYPE
{
    PRODUCT_TYPE_ROBOT,      // Expert Advisor (EA)
    PRODUCT_TYPE_INDICATOR   // Custom Indicator
};

#define TMKR_PRODUCT_TYPE_ROBOT     "robot"
#define TMKR_PRODUCT_TYPE_INDICATOR "indicator"
```

---

## Heartbeat States

```cpp
enum ENUM_TMKR_HEARTBEAT_STATE
{
    SDK_HEARTBEAT_IDLE,             // Waiting for next heartbeat
    SDK_HEARTBEAT_SENDING,          // Heartbeat is being sent
    SDK_HEARTBEAT_WAITING_CONFIRM,  // Waiting for server confirmation
    SDK_HEARTBEAT_FAILED            // Last heartbeat failed
};
```

---

## Error Handling

### Initialization Errors

- `"Invalid robot_version_uuid"` (`TMKR-1001`) - UUID must be exactly 36 characters
- `"API Key is required"` (`TMKR-1002`) - Customer must provide API key
- `"Robot configuration is not valid"` (`TMKR-1003`) - Config object is NULL
- `"Could not connect to TheMarketRobo service"` (`TMKR-3020`) - No HTTP response. A Robot tries again before it gives up: see [Runtime Errors](#runtime-errors).
- `"MetaTrader does not let this product connect"` (`TMKR-3001`, Robots) - `https://api.themarketrobo.com` is not in the terminal's list "Allow WebRequest for listed URL" (Tools > Options > Expert Advisors).
- `"Allow DLL imports" is off` (`TMKR-3010`, Indicators on MetaTrader 4) - The customer adds the indicator again with that setting ticked. MetaTrader 5 does not start such an indicator at all; its Experts log has the terminal's own line, `<program name> DLL loading is not allowed`.
- A start that the server refuses has the server's reason: see the table at [get_start_refusal](#get_start_refusal--get_start_refusal_code). **For local testing**, use an API key from a **test license** generated in your Vendor Portal.

### Runtime Errors

- **A heartbeat fails:** The SDK sends it again one interval later. When no heartbeat has succeeded for three intervals (180 seconds with the usual interval of 60 seconds), the customer is told that the connection was lost (`TMKR-4002`) and the product leaves the chart.
- **A token refresh fails:** It is tried again every 30 seconds, until 300 seconds after the token's end. A refresh that the server refuses ends the session at once, with the server's reason (`TMKR-6002`).
- **All sessions of the licence are in use at the start:** The start is tried again every 60 seconds for 7 minutes (`TMKR-4004`).
- **The start gets no answer:** A Robot does the same (`TMKR-3020`). An Indicator leaves the chart at once.
- **Robots** leave the chart with `ExpertRemove()`, after the end of their session was sent.
- **Indicators** leave it with `ChartIndicatorDelete()`. When the terminal does not take the indicator off (this happens on MQL4), the SDK stops it in place: it hides all draws, blocks `OnCalculate`, renames it to "TMR: DISABLED" and writes a kill file, so that it cannot restart on a timeframe change. The user then removes it from the chart.
- Invalid configurations are rejected with detailed messages. A Robot that cannot use the settings the server sends at the start does not start (`TMKR-9010`).

The full account, with what each failure means for a running robot: [When the Connection Fails](api/important-notes.md#when-the-connection-fails).

### Best Practices

1. Always validate robot_version_uuid format before using
2. Use input parameters for customer-provided values (api_key, magic_number)
3. For local testing, generate a new **test license** from your Vendor Portal and use its API key with the production API (`https://api.themarketrobo.com`)
4. Handle `on_config_changed` and `on_symbol_changed` callbacks
5. Monitor Expert Advisor logs for SDK messages
6. For MQL4: ensure MetaTrader 4 is build 600+ (required for OOP support)

---

## Complete Example

Use the **lowercase** include path `themarketrobo` so it matches the repository folder and works on case-sensitive systems:

```cpp
#include <themarketrobo/TheMarketRobo_SDK.mqh>

input string InpApiKey = "";           // API Key
input long   InpMagicNumber = 12345;   // Magic Number

class CMyConfig : public IRobotConfig
{
private:
    int m_max_trades;
    double m_risk;

public:
    CMyConfig() { define_schema(); apply_defaults(); }
    
protected:
    virtual void define_schema() override
    {
        m_schema.add_field(CConfigField::create_integer("max_trades", "Max", true, 5).with_range(1, 20));
        m_schema.add_field(CConfigField::create_decimal("risk", "Risk %", true, 1.5).with_range(0.5, 5.0));
    }
    
    virtual void apply_defaults() override
    {
        m_max_trades = m_schema.get_default_int("max_trades");
        m_risk = m_schema.get_default_double("risk");
    }

public:
    virtual string to_json() override { return StringFormat("{\"max_trades\":%d,\"risk\":%.2f}", m_max_trades, m_risk); }
    virtual bool update_from_json(const CJAVal &j) override { m_max_trades = (int)j["max_trades"].get_long(); m_risk = j["risk"].get_double(); return true; }
    virtual bool update_field(string f, string v) override { if(f=="max_trades") m_max_trades=(int)StringToInteger(v); else if(f=="risk") m_risk=StringToDouble(v); return true; }
    virtual string get_field_as_string(string f) override { if(f=="max_trades") return IntegerToString(m_max_trades); if(f=="risk") return DoubleToString(m_risk,2); return ""; }
};

class CMyRobot : public CTheMarketRobo_Base
{
public:
    CMyRobot() : CTheMarketRobo_Base("550e8400-e29b-41d4-a716-446655440000", new CMyConfig()) {}
    virtual void on_tick() override { /* Trading logic */ }
    virtual void on_config_changed(string json) override { Print("Config changed: ", json); }
    virtual void on_symbol_changed(string json) override { Print("Symbol changed: ", json); }
};

CMyRobot* robot = NULL;

int OnInit()
{
    robot = new CMyRobot();
    if(CheckPointer(robot) == POINTER_INVALID) return INIT_FAILED;
    robot.set_token_refresh_threshold(60);  // Optional; default is 60
    return robot.on_init(InpApiKey, InpMagicNumber);
}

void OnDeinit(const int reason)
{
    if(CheckPointer(robot) != POINTER_INVALID) { robot.on_deinit(reason); delete robot; robot = NULL; }
}
void OnTimer()
{
    if(CheckPointer(robot) != POINTER_INVALID) robot.on_timer();
}
void OnTick()
{
    if(CheckPointer(robot) != POINTER_INVALID) robot.on_tick();
}
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
    if(CheckPointer(robot) != POINTER_INVALID) robot.on_chart_event(id, lparam, dparam, sparam);
}
```
