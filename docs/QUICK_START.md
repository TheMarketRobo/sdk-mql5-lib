# Quick Start Guide

## Get Started in 5 Minutes

This guide will help you create your first trading robot using TheMarketRobo SDK.

> **Prefer automatic integration?** The Vendor Portal includes an **SDK Integration Tool** that can automatically integrate the SDK into your existing source code. Upload your `.mq5`/`.mq4` file, select your Version UUID, and get a fully integrated file back — no manual coding required. The tool handles config schema generation, event handler wiring, and all boilerplate. Use it from the **SDK Integration** page or within the **Submission** workflow.

### Prerequisites

- **MetaTrader 5** or **MetaTrader 4** (build 600+) installed
- Valid TheMarketRobo API key
- Robot version UUID from TheMarketRobo platform
- Basic MQL4 or MQL5 knowledge
- **Indicators only:** "Allow DLL imports" must be enabled in MT4/MT5, because the SDK uses `kernel32.dll` and `wininet.dll` for HTTP communication in indicators. EAs use the built-in `WebRequest()` instead ([DLL Imports](#dll-imports))

> **Programmer obligations (required)**  
> You must not include any name, link, or address that redirects customers to the vendor or any third party. The product must always be identified as **The Market Robo** with the sole URL **https://www.themarketrobo.com/**. You must not implement any function or behaviour that triggers after a certain time or condition (e.g. alerts or messages) that introduce or promote third parties or other programmers. See [PROGRAMMER_OBLIGATIONS.md](PROGRAMMER_OBLIGATIONS.md) for the full list and legal effect.

**For local testing:** Generate a new **test license** from your Vendor Portal and use its API key with the production API (`https://api.themarketrobo.com`); the Strategy Tester needs no key. Do not use production licenses for development.

**Robot config schema:** The configuration you define for your robot **MUST** follow the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md). The Vendor Portal validates it before you can submit. **Config change and symbol change support are optional** — you can disable them with `set_enable_config_change_requests(false)` and `set_enable_symbol_change_requests(false)` if you do not need remote updates.

**Final product — log level:** For the product you deliver to customers, you **must** set the SDK log level to error level (`SDK_LOG_ERROR`). Use `SDKSetLogLevel(SDK_LOG_ERROR)` or `robot.set_log_level(SDK_LOG_ERROR)` before `on_init()`, or an input with default `SDK_LOG_ERROR`. Higher verbosity is for development only.

### Step 1: Create Your Robot Configuration

Create a new file `MyBotConfig.mqh`:

```cpp
#include <themarketrobo/TheMarketRobo_SDK.mqh>

class CMyRobotConfig : public IRobotConfig
{
private:
    // Actual configuration values
    double m_max_risk;
    int    m_max_trades;
    bool   m_use_news_filter;
    string m_trading_mode;

public:
    CMyRobotConfig()
    {
        define_schema();
        apply_defaults();
    }

protected:
    // Define configuration fields using schema
    virtual void define_schema() override
    {
        m_schema.add_field(
            CConfigField::create_decimal("max_risk", "Max Risk %", true, 1.5)
                .with_range(0.1, 5.0)
                .with_precision(1)
                .with_description("Maximum risk per trade")
                .with_group("Risk Management", 1)
        );
        
        m_schema.add_field(
            CConfigField::create_integer("max_trades", "Max Trades/Day", true, 10)
                .with_range(0, 100)
                .with_group("Risk Management", 2)
        );
        
        m_schema.add_field(
            CConfigField::create_boolean("use_news_filter", "News Filter", true, true)
                .with_description("Filter trades during news events")
                .with_group("Features", 1)
        );
        
        m_schema.add_field(
            CConfigField::create_radio("trading_mode", "Trading Mode", true, "moderate")
                .with_option("conservative", "Conservative")
                .with_option("moderate", "Moderate")
                .with_option("aggressive", "Aggressive")
                .with_group("Strategy", 1)
        );
    }
    
    // Apply default values from schema
    virtual void apply_defaults() override
    {
        m_max_risk = m_schema.get_default_double("max_risk");
        m_max_trades = m_schema.get_default_int("max_trades");
        m_use_news_filter = m_schema.get_default_bool("use_news_filter");
        m_trading_mode = m_schema.get_default_string("trading_mode");
    }

public:
    // Serialize to JSON
    virtual string to_json() override
    {
        return StringFormat(
            "{\"max_risk\":%.2f,\"max_trades\":%d,\"use_news_filter\":%s,\"trading_mode\":\"%s\"}",
            m_max_risk, m_max_trades, 
            m_use_news_filter ? "true" : "false",
            m_trading_mode
        );
    }

    // Update from server JSON
    virtual bool update_from_json(const CJAVal &config_json) override
    {
        if(config_json.has_key("max_risk"))
            m_max_risk = config_json["max_risk"].get_double();
        if(config_json.has_key("max_trades"))
            m_max_trades = (int)config_json["max_trades"].get_long();
        if(config_json.has_key("use_news_filter"))
            m_use_news_filter = config_json["use_news_filter"].get_bool();
        if(config_json.has_key("trading_mode"))
            m_trading_mode = config_json["trading_mode"].get_string();
        return true;
    }

    // Update a specific field
    virtual bool update_field(string field_name, string new_value) override
    {
        if(field_name == "max_risk")
            m_max_risk = StringToDouble(new_value);
        else if(field_name == "max_trades")
            m_max_trades = (int)StringToInteger(new_value);
        else if(field_name == "use_news_filter")
            m_use_news_filter = (new_value == "true");
        else if(field_name == "trading_mode")
            m_trading_mode = new_value;
        else 
            return false;
        return true;
    }

    // Get field value as string
    virtual string get_field_as_string(string field_name) override
    {
        if(field_name == "max_risk")
            return DoubleToString(m_max_risk, 2);
        if(field_name == "max_trades")
            return IntegerToString(m_max_trades);
        if(field_name == "use_news_filter")
            return m_use_news_filter ? "true" : "false";
        if(field_name == "trading_mode")
            return m_trading_mode;
        return "";
    }
    
    // Getters for trading logic
    double get_max_risk() const { return m_max_risk; }
    int    get_max_trades() const { return m_max_trades; }
    bool   use_news_filter() const { return m_use_news_filter; }
    string get_trading_mode() const { return m_trading_mode; }
};
```

### Step 2: Create Your Trading Robot

Create a new file `MyTradingBot.mq5` (or `MyTradingBot.mq4` for MetaTrader 4 — the class code is identical):

```cpp
#include "MyBotConfig.mqh"

//--- Customer-provided input parameters
input string InpApiKey = "";           // API Key (from TheMarketRobo)
input long   InpMagicNumber = 12345;   // Magic Number

//--- Programmer-defined robot version UUID
#define ROBOT_VERSION_UUID "550e8400-e29b-41d4-a716-446655440000"

//+------------------------------------------------------------------+
//| Expert Advisor Class                                             |
//+------------------------------------------------------------------+
// CTheMarketRobo_Base is the unified base class; CTheMarketRobo_Bot_Base is an alias for backwards compatibility.
class CMyRobot : public CTheMarketRobo_Base
{
private:
    CMyRobotConfig* m_config;

public:
    CMyRobot() : CTheMarketRobo_Base(ROBOT_VERSION_UUID, new CMyRobotConfig())
    {
        m_config = (CMyRobotConfig*)m_robot_config;
    }

    virtual void on_tick() override
    {
        if(m_config.use_news_filter() && is_buy_signal())
        {
            Print("Buy signal detected! Risk: ", m_config.get_max_risk(), "%");
            // Add your buy order logic here
        }
    }

    // Optional: react after SDK has applied config changes (config already updated in m_robot_config)
    virtual void on_config_changed(string event_json) override
    {
        CJAVal event;
        if(event.parse(event_json))
        {
            string field = event["field"].get_string();
            string value = event["new_value"].get_string();
            PrintFormat("Config updated: %s = %s", field, value);
        }
    }

    // Optional: react after SDK has applied symbol changes (e.g. close positions when symbol disabled)
    virtual void on_symbol_changed(string event_json) override
    {
        CJAVal event;
        if(event.parse(event_json))
        {
            string symbol = event["symbol"].get_string();
            bool active = event["active_to_trade"].get_bool();
            PrintFormat("Symbol %s: %s", symbol, active ? "ACTIVE" : "INACTIVE");
        }
    }

private:
    // An example rule that reads the same in MQL4 and MQL5: the last closed bar is above
    // the mean of the 20 bars before it. Put your own in its place.
    bool is_buy_signal()
    {
        double sum = 0;
        for(int i = 2; i < 22; i++)
            sum += iClose(Symbol(), PERIOD_H1, i);
        return iClose(Symbol(), PERIOD_H1, 1) > sum / 20;
    }
};

//--- Global variables
CMyRobot* robot = NULL;

//+------------------------------------------------------------------+
//| MQL4/MQL5 Entry Points (identical on both platforms)             |
//+------------------------------------------------------------------+
int OnInit()
{
    robot = new CMyRobot();
    if(CheckPointer(robot) == POINTER_INVALID)
        return INIT_FAILED;

    // Optional: Configure SDK features (config/symbol change support are optional)
    robot.set_enable_config_change_requests(true);   // set false to refuse remote config changes
    robot.set_enable_symbol_change_requests(true);   // set false to ignore remote symbol changes
    robot.set_token_refresh_threshold(60);           // seconds before the token ends (60 is the default)

    // Initialize with customer inputs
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

### Step 3: Configure Your Robot

1. **Get your robot version UUID:**
   - Register your robot on TheMarketRobo platform
   - Copy the assigned UUID
   - Replace `ROBOT_VERSION_UUID` in your code

2. **Ensure the SDK is available:**
   - The sample library [mql5-sample-lib](https://github.com/TheMarketRobo/mql5-sample-lib) holds the SDK as a submodule at `Include/themarketrobo`. Clone it with `--recursive` or run `git submodule update --init --recursive`.
   - The correct include path is `#include <themarketrobo/TheMarketRobo_SDK.mqh>` (folder name is lowercase).

3. **Compile the Expert Advisor:**
   - Press F7 in MetaEditor
   - Fix any compilation errors

### Step 4: Run Your Robot

1. **Attach to a chart:**
   - Open a chart (EURUSD recommended for testing)
   - Drag your compiled EA onto the chart
   - Enter your API key in the input parameters (use a **test license** API key from your Vendor Portal for local testing)
   - Set your preferred magic number
   - Click "OK"

2. **Monitor the logs:**
   - Check the Experts tab for messages
   - The SDK prints its version first: `SDK Info: TheMarketRobo SDK v<version> | platform=<mt4 or mt5> | …`
   - While you develop, call `SDKSetLogLevel(SDK_LOG_INFO);` before `on_init()` and look for `SDK Info: Session started successfully!`. At the default level (`SDK_LOG_ERROR`, the one for your customers) that line is not printed
   - A start that fails tells the reason in an alert, at every level ([Troubleshooting](#troubleshooting))

### What's Different from the Old API?

| Old API | New API |
|---------|---------|
| `on_init(api_key, version, magic, base_url)` | `on_init(api_key, magic_number)` |
| `Irobot_Config` with manual validation | `IRobotConfig` with schema-based validation |
| base_url as parameter | TMKR_API_BASE_URL constant |
| Constructor takes config pointer | Constructor takes UUID + config pointer |

### Parameter Responsibilities

| Parameter | Who Provides | Where Defined |
|-----------|--------------|---------------|
| robot_version_uuid | Programmer | In constructor |
| config schema | Programmer | In IRobotConfig.define_schema() |
| api_key | Customer | Input parameter |
| magic_number | Customer | Input parameter |
| base_url | SDK | CSDKConstants.mqh |

## Next Steps

1. **Add Trading Logic**: Implement your strategy in `on_tick()`
2. **Configure Risk**: Set up proper position sizing
3. **Add More Config Fields**: Extend your schema
4. **Test Thoroughly**: Backtest before going live

## Troubleshooting

**"Invalid robot_version_uuid"**
- UUID must be exactly 36 characters
- Format: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx

An alert of the SDK starts with a code. `https://themarketrobo.com/problems/<code>` explains it.

**"Could not connect to TheMarketRobo service"** (`TMKR-3020`)
- Verify internet connection
- An EA tries again by itself every 60 seconds for 7 minutes. An indicator leaves the chart at once: attach it again

**"MetaTrader does not let this product connect"** (`TMKR-3001`)
- For an EA, ensure the API URL (`https://api.themarketrobo.com`) is in MT4/MT5's Allow WebRequest list

**"API key not recognized"** (`TMKR-2001`)
- Check your API key is correct
- **For local testing:** Use an API key from a **test license** generated in your Vendor Portal

**"Maximum concurrent sessions reached"** (`TMKR-4004`)
- Stop the product on the other chart or terminal that uses the same license
- An EA that was taken off its chart a moment ago still has its session: MetaTrader does not let it end the session any more, and the platform does so within a few minutes
- Or wait: the SDK tries the start again every 60 seconds for 7 minutes, and a session that nobody ended closes by itself in that time

**"Connection lost"** (`TMKR-4002`)
- No heartbeat has succeeded for three intervals (180 seconds). The SDK had tried again until then: see [When the Connection Fails](api/important-notes.md#when-the-connection-fails)

**A config change is refused with "Field not found"**
- Ensure `define_schema()` is called in constructor, and that it adds the field

## Full Example (Expert Advisor)

See the complete EA example in:
- [README.md](README.md) - Full documentation
- [mql5-sample-lib](https://github.com/TheMarketRobo/mql5-sample-lib) - The sample robot (`Experts/sample-ea/`) and the sample indicator (`Indicators/sample-in/`), each for MQL5 and MQL4

## Quick Start — Custom Indicator

If you are building a Custom Indicator instead of an Expert Advisor, the process is simpler: indicators use the same SDK base class (`CTheMarketRobo_Base`) with the **one-argument constructor** (indicator version UUID only). They do not support remote configuration or symbol change requests; the SDK still handles session registration, heartbeats, and termination.

### Step 1: Create Your Indicator

Create a new file `MyIndicator.mq5` (or `MyIndicator.mq4` for MQL4 — the class code is identical; only buffer setup syntax differs):

> **MQL4 note:** Replace `SetIndexBuffer(idx, buf, INDICATOR_DATA)` with `SetIndexBuffer(idx, buf)` and `SetIndexStyle(idx, ...)`. Replace `IndicatorSetInteger(INDICATOR_DIGITS, ...)` with `IndicatorDigits(...)` and `IndicatorSetString(INDICATOR_SHORTNAME, ...)` with `IndicatorShortName(...)`. See the MQL4 sample indicator for the complete pattern.

```cpp
#include <themarketrobo/TheMarketRobo_SDK.mqh>

//--- Customer-provided input parameters
input string InpApiKey = "";           // API Key (from TheMarketRobo)

//--- Programmer-defined indicator version UUID (from TheMarketRobo platform)
#define INDICATOR_VERSION_UUID "550e8400-e29b-41d4-a716-446655440000"

//+------------------------------------------------------------------+
//| Custom Indicator Class                                           |
//+------------------------------------------------------------------+
class CMyIndicator : public CTheMarketRobo_Base
{
public:
    // Pass only the UUID to the constructor (no IRobotConfig for indicators)
    CMyIndicator() : CTheMarketRobo_Base(INDICATOR_VERSION_UUID) {}

    // Override on_calculate instead of on_tick
    virtual int on_calculate(const int rates_total,
                             const int prev_calculated,
                             const datetime &time[],
                             const double   &open[],
                             const double   &high[],
                             const double   &low[],
                             const double   &close[],
                             const long     &tick_volume[],
                             const long     &volume[],
                             const int      &spread[]) override
    {
        // Your custom indicator logic here
        
        return rates_total;
    }
};

//--- Global variables
CMyIndicator* indicator = NULL;

//+------------------------------------------------------------------+
//| MQL4/MQL5 Entry Points (identical on both platforms)             |
//+------------------------------------------------------------------+
int OnInit()
{
    indicator = new CMyIndicator();
    if(CheckPointer(indicator) == POINTER_INVALID)
        return INIT_FAILED;

    // Set up indicator buffers here (syntax differs between MQL4 and MQL5)

    // Required: the SDK finds the indicator by this name to take it off the chart, and it hides
    // that many plots when the terminal does not let it
    IndicatorSetString(INDICATOR_SHORTNAME, "My Indicator");   // MQL4: IndicatorShortName("My Indicator");
    indicator.set_indicator_short_name("My Indicator");
    indicator.set_indicator_buffer_count(1);

    // Initialize with customer inputs (Indicators do not use magic numbers)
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

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double   &open[],
                const double   &high[],
                const double   &low[],
                const double   &close[],
                const long     &tick_volume[],
                const long     &volume[],
                const int      &spread[])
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

## DLL Imports

**Custom Indicators need them.** The SDK uses `kernel32.dll` and `wininet.dll` for HTTP communication in Custom Indicators (since `WebRequest()` is not available in indicators). Ensure **"Allow DLL imports"** is checked when attaching the indicator to a chart in MT4 or MT5. Without it the indicator cannot connect. MetaTrader 5 does not start it: the Experts log has the terminal's own line, `<program name> DLL loading is not allowed`, and nothing is drawn. On MetaTrader 4 the SDK tells the customer which setting to change (`TMKR-3010`) and takes the indicator off the chart.

**Expert Advisors (Robots) never call a DLL**: they use the built-in `WebRequest()`. Define `TMKR_NO_WININET` **before** including `<themarketrobo/TheMarketRobo_SDK.mqh>`, and the compiled EA does not import one either; without it the terminal reports the EA as needing DLL imports ([details](README.md#eas-with-no-dll-imports-at-all-tmkr_no_wininet-sdk-v141)). Do **not** define it in an indicator — the SDK `#error`s, because WinINet is an indicator's only transport.

## Building Without the SDK (`TMR_SDK_DISABLED`)

To compile your robot or indicator without any SDK functionality, for example while you debug your own logic, define the switch in your program, before the include:

```cpp
#define TMR_SDK_DISABLED
#include <themarketrobo/TheMarketRobo_SDK.mqh>
```

All SDK methods become safe no-ops and `on_init()` returns `INIT_SUCCEEDED` immediately. No network calls or DLL imports are compiled into the binary. Remove the define for the product that you submit: a product distributed through TheMarketRobo is always built with the SDK. More: [Building without the SDK](README.md#building-without-the-sdk-tmr_sdk_disabled).

**You're ready to build with TheMarketRobo SDK!**
