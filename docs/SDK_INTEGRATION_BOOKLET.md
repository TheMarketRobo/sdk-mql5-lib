# TheMarketRobo SDK — Developer Integration Booklet

**A Step-by-Step Guide for MQL4/MQL5 Programmers**

> Version 1.0 · February 2026
> Copyright 2025, TMKR Global, LLC
> https://themarketrobo.com

---

## Table of Contents

1. [Welcome](#1-welcome)
2. [What Is TheMarketRobo SDK?](#2-what-is-themarketrobo-sdk)
3. [Prerequisites](#3-prerequisites)
4. [Installation](#4-installation)
5. [Architecture Overview](#5-architecture-overview)
6. [Quick Start — Your First Integration in 15 Minutes](#6-quick-start--your-first-integration-in-15-minutes)
7. [Step-by-Step: Building Your Configuration Class](#7-step-by-step-building-your-configuration-class)
8. [Step-by-Step: Building Your Robot Class](#8-step-by-step-building-your-robot-class)
9. [Step-by-Step: Wiring Up the MQL4/MQL5 Event Handlers](#9-step-by-step-wiring-up-the-mql4mql5-event-handlers)
10. [Field Types Reference](#10-field-types-reference)
11. [Advanced Features](#11-advanced-features)
12. [SDK Lifecycle — What Happens Under the Hood](#12-sdk-lifecycle--what-happens-under-the-hood)
13. [Error Handling & Troubleshooting](#13-error-handling--troubleshooting)
14. [Best Practices & Tips](#14-best-practices--tips)
15. [Complete Template — Copy & Customize](#15-complete-template--copy--customize)
16. [FAQ](#16-faq)
17. [DLL Usage (Indicators Only)](#17-dll-usage-indicators-only)
18. [Building Without the SDK](#18-building-without-the-sdk-tmr_sdk_disabled)
19. [Glossary](#19-glossary)

---

## 1. Welcome

Welcome to TheMarketRobo SDK integration guide! This booklet will teach you, step by step, how to integrate MQL4/MQL5 **Expert Advisors (EAs)** and **Custom Indicators** with TheMarketRobo platform.

**Who is this for?**
- MQL4 or MQL5 developers who have (or want to build) an EA or Custom Indicator

> **Automatic integration available:** If you prefer not to follow these manual steps, the Vendor Portal provides an **SDK Integration Tool** that can do this automatically. Upload your source file, select your Version UUID, and get fully integrated code back. The tool generates the config schema, wires event handlers, and follows all best practices from this booklet. Access it from the **SDK Integration** page or during the **Submission** workflow.
- Beginner to intermediate programmers who want to connect their robot or indicator to TheMarketRobo cloud dashboard
- Vendors who want to distribute their robots or indicators through TheMarketRobo marketplace

> **Platform support:** The SDK works on both MetaTrader 4 (build 600+) and MetaTrader 5 from a single codebase. All class code, event handlers, and SDK lifecycle methods are identical on both platforms. The only differences are indicator buffer setup syntax (MQL4 vs MQL5 style) — see the MQL4 sample indicator for the exact pattern.

**What you will learn:**
- How to install the SDK files
- How to define a configuration schema (EAs only) so customers can adjust your robot's settings from the web dashboard — your schema **MUST** follow the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md) (validated at submission on the Vendor Portal)
- That **config change and symbol change support are optional** — you can disable them or leave callbacks empty if you don't need remote updates
- How the SDK delivers config/symbol change requests and how you implement the robot side (request → SDK applies / your `update_field()` → response in next heartbeat; optional `on_config_changed` / `on_symbol_changed` to react)
- How to properly initialize, run, and shut down the SDK alongside your EA or Indicator
- How **Custom Indicators** use the same base class with a simpler flow (no config, no magic number)

**What you will NOT need:**
- You do **not** need to write any HTTP, networking, or JSON code
- You do **not** need to understand JWT tokens or authentication
- You do **not** need to change your trading logic

The SDK handles all of that for you. You just need to tell it **what your settings are** and **what to do when they change**.

> **A product distributed through TheMarketRobo follows the [Programmer Obligations and Prohibited Conduct](PROGRAMMER_OBLIGATIONS.md), which the vendor accepted when joining.** You must not include any name, link, or address that redirects the customer to the vendor or any third party; the product must always be identified as **The Market Robo** app with the sole URL **https://www.themarketrobo.com/**. You must not implement any function or behaviour that triggers after a certain time or condition (e.g. alerts or messages) that introduce or promote third parties or other programmers.

---

## 2. What Is TheMarketRobo SDK?

TheMarketRobo SDK is a **library** that you include in your MQL4 or MQL5 **Expert Advisor or Custom Indicator**. It creates a **live connection** between your program running on MetaTrader 4 or MetaTrader 5 and TheMarketRobo cloud platform.

**Supported platforms:**
- **MetaTrader 5** — Any version
- **MetaTrader 4** — Build 600+ (required for OOP support)

**Supported product types:**
- **Expert Advisor (Robot)** — Full integration: config schema, magic number, session symbols, remote config and symbol changes.
- **Custom Indicator** — Same base class (`CTheMarketRobo_Base`) with a **one-argument constructor** (indicator version UUID only); no config class, no magic number, no config/symbol change requests; session registration and heartbeats only.

This connection allows:

| Feature | Description |
|---|---|
| **Remote Configuration** | Customers change robot settings from a web dashboard (no need to restart the EA) |
| **Symbol Management** | Customers can enable/disable trading symbols remotely |
| **Session Monitoring** | Real-time heartbeats report account balance, equity, drawdown, and profit |
| **Authentication** | Secure JWT-based authentication with automatic token refresh |
| **Graceful Shutdown** | Server can request the EA/Indicator to stop; the EA reports final stats; Indicators apply 3-layer secure termination (try removal → functional death → kill file) |

```
┌─────────────────────┐         ┌──────────────────────────┐
│   MetaTrader 5      │         │  TheMarketRobo Cloud     │
│                     │         │                          │
│  ┌───────────────┐  │  HTTPS  │  ┌────────────────────┐  │
│  │ Your EA or    │  │◄───────►│  │ Customer Dashboard │  │
│  │ Indicator     │  │         │  └────────────────────┘  │
│  │  + SDK        │  │         │                          │
│  └───────────────┘  │         │                          │
└─────────────────────┘         └──────────────────────────┘
(Works with both MT4 build 600+ and MT5)
```

---

## 3. Prerequisites

Before starting, make sure you have:

- [x] **MetaTrader 5** or **MetaTrader 4** (build 600+) installed and running
- [x] **MetaEditor** for writing MQL4/MQL5 code
- [x] **An existing EA or Custom Indicator** that you want to integrate (or a new project)
- [x] **API Key** from TheMarketRobo platform (you'll get this after registration)
- [x] **Robot Version UUID** or **Indicator Version UUID** assigned on the platform (same UUID field in API; use it in the one-arg constructor for indicators, two-arg for EAs)
- [x] **Indicators only:** "Allow DLL imports" enabled in MetaTrader 4 or 5 (the SDK uses `kernel32.dll` and `wininet.dll` for HTTP communication in indicators; EAs use the built-in `WebRequest()` instead)

> [!IMPORTANT]
> **Expert Advisors:** you must add TheMarketRobo API URL to MetaTrader's "Allowed URLs" list.
> Go to: **Tools → Options → Expert Advisors → Allow WebRequest for listed URL:**
> Add: `https://api.themarketrobo.com`
>
> An indicator does not use this list. It needs "Allow DLL imports" ([section 17](#17-dll-usage-indicators-only)).

> **Local testing:** Generate a new **test license** from your Vendor Portal and use its API key for development. Use the URL above; do not use production licenses for testing.

**Documentation scope — data covered here vs elsewhere**
- **This booklet:** Integration steps, config schema (EAs), callbacks, lifecycle, token/heartbeat defaults, Indicator vs EA differences, troubleshooting, template. All code samples and constants (e.g. token refresh 60s, heartbeat 60s max 300s) match the SDK source.
- **Not covered in detail here (see API_REFERENCE.md and docs/api/important-notes.md):** Exact request/response JSON for `/robot/start`, `/robot/heartbeat`, `/robot/refresh`, `/robot/end`; full list of HTTP/API error codes and retry behavior; `TMKR_API_BASE_URL` handling inside the SDK; heartbeat payload field names and types; `CFinalStats` and shutdown reason values.

---

## 4. Installation

### Step 1 — Copy SDK Files

Copy the entire `themarketrobo` folder into your MetaTrader 5 `Include` directory:

```
MQL5/
├── Experts/
│   └── MyRobot/
│       └── MyRobot.mq5          ← Your EA file
├── Include/
│   └── themarketrobo/           ← Copy this folder here (lowercase name)
│       ├── TheMarketRobo_SDK.mqh   (main include file)
│       ├── CTheMarketRobo_Base.mqh (unified base for EAs and Indicators)
│       ├── CTheMarketRobo_Bot_Base.mqh (alias for CTheMarketRobo_Base; backwards compatibility)
│       ├── Core/
│       ├── Interfaces/
│       ├── Models/
│       ├── Services/
│       └── Utils/
```

### Step 2 — Verify Installation

In MetaEditor, create a new test file and add this line:

```mql5
#include <themarketrobo/TheMarketRobo_SDK.mqh>
```

If it compiles without errors, the SDK is installed correctly. ✅

> [!TIP]
> You only need to include **one file** — `TheMarketRobo_SDK.mqh`. It automatically includes all the other SDK components for you.

---

## 5. Architecture Overview

The SDK has a clean, layered architecture. Here's what each piece does:

```
┌──────────────────────────────────────────────────────────┐
│                    YOUR EXPERT ADVISOR                    │
│  ┌─────────────────────┐  ┌─────────────────────────┐   │
│  │  YourRobotConfig    │  │  YourBot / YourIndicator│   │
│  │  (extends           │  │  (extends               │   │
│  │   IRobotConfig)     │  │   CTheMarketRobo_Base)   │   │
│  └──────────┬──────────┘  └──────────┬──────────────┘   │
└─────────────┼───────────────────────┼───────────────────┘
              │ YOUR CODE ABOVE       │
──────────────┼───────────────────────┼─── SDK BOUNDARY ───
              │ SDK CODE BELOW        │
┌─────────────┼───────────────────────┼───────────────────┐
│  ┌──────────▼───────────────────────▼──────────────┐    │
│  │              CSDKContext (orchestrator)          │    │
│  │  ┌──────────────┐  ┌────────────────────────┐   │    │
│  │  │ SessionMgr   │  │ HeartbeatMgr           │   │    │
│  │  │ (start/end)  │  │ (periodic pings)       │   │    │
│  │  ├──────────────┤  ├────────────────────────┤   │    │
│  │  │ TokenMgr     │  │ ConfigMgr              │   │    │
│  │  │ (JWT auth)   │  │ (setting changes)      │   │    │
│  │  ├──────────────┤  ├────────────────────────┤   │    │
│  │  │ SymbolMgr    │  │ DataCollector          │   │    │
│  │  │ (watchlist)  │  │ (account/terminal)     │   │    │
│  │  └──────────────┘  └────────────────────────┘   │    │
│  └─────────────────────────────────────────────────┘    │
│  ┌───────────────────────────────────────────────────┐  │
│  │  HttpService  │  Json  │  Events  │  Constants    │  │
│  └───────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────┘
```

**As a developer, you only interact with two classes:**
1. **`IRobotConfig`** — Define your robot's configurable settings (**Expert Advisors only**; Custom Indicators do not use this)
2. **`CTheMarketRobo_Base`** — Your EA or Custom Indicator class extends this base. (The name `CTheMarketRobo_Bot_Base` is an alias and works the same for EAs.)

Everything else (HTTP calls, heartbeats, tokens, JSON) is handled automatically.

---

## 6. Quick Start — Your First Integration in 15 Minutes

Here is the **minimum viable integration**. We'll explain each part in detail later.

```mql5
//+------------------------------------------------------------------+
//| MyRobot.mq5 — Minimal SDK Integration                            |
//+------------------------------------------------------------------+
#include <themarketrobo/TheMarketRobo_SDK.mqh>

// ===== INPUT PARAMETERS =====
input string InpApiKey = "";  // API Key (from TheMarketRobo dashboard)

// ===== CONSTANTS =====
const string ROBOT_VERSION_UUID = "your-uuid-here";  // From TheMarketRobo

// ===== STEP 1: Configuration Class =====
class CMyConfig : public IRobotConfig
{
private:
    double m_lot_size;

public:
    CMyConfig() : IRobotConfig()
    {
        define_schema();
        apply_defaults();
    }
    ~CMyConfig() {}

    virtual void define_schema() override
    {
        if(CheckPointer(m_schema) == POINTER_INVALID) return;

        m_schema.add_field(
            CConfigField::create_decimal("lot_size", "Lot Size", true, 0.01)
                .with_range(0.01, 10.0)
                .with_step(0.01)
                .with_precision(2)
                .with_description("Trade size in lots")
                .with_group("Risk", 1)
        );
    }

    virtual void apply_defaults() override
    {
        m_lot_size = 0.01;
    }

    virtual string to_json() override
    {
        CJAVal config(JA_OBJECT);
        CJAVal* v = new CJAVal(); v.set_double(m_lot_size);
        config.Add("lot_size", v);
        return config.serialize();
    }

    virtual bool update_from_json(const CJAVal &config_json) override
    {
        if(config_json.has_key("lot_size"))
            m_lot_size = config_json["lot_size"].get_double();
        return true;
    }

    virtual bool update_field(string field_name, string new_value) override
    {
        if(field_name == "lot_size")
        {
            m_lot_size = StringToDouble(new_value);
            return true;
        }
        return false;
    }

    virtual string get_field_as_string(string field_name) override
    {
        if(field_name == "lot_size")
            return DoubleToString(m_lot_size, 2);
        return "";
    }

    // Getter for your trading logic
    double get_lot_size() const { return m_lot_size; }
};


// ===== STEP 2: Robot Class =====
// You can use CTheMarketRobo_Base or the alias CTheMarketRobo_Bot_Base; both refer to the same class.
class CMyBot : public CTheMarketRobo_Base
{
public:
    CMyBot() : CTheMarketRobo_Base(ROBOT_VERSION_UUID, new CMyConfig())
    {
    }
    ~CMyBot() {}

    virtual void on_tick() override
    {
        // *** YOUR TRADING LOGIC GOES HERE ***
        // Use ((CMyConfig*)m_robot_config).get_lot_size()
        // to access the current lot size
    }

    virtual void on_config_changed(string event_json) override
    {
        Print("Config changed! Details: ", event_json);
        // The SDK already applied the change.
        // React here if needed (e.g. recalculate indicators).
    }

    virtual void on_symbol_changed(string event_json) override
    {
        Print("Symbol changed! Details: ", event_json);
    }
};


// ===== STEP 3: Global Variable =====
CMyBot* g_robot = NULL;


// ===== STEP 4: MQL5 Event Handlers =====
int OnInit()
{
    if(InpApiKey == "" && !TMR_IsInTester())   // the Strategy Tester needs no key
    {
        Alert("API Key is required!");
        return INIT_PARAMETERS_INCORRECT;
    }

    MathSrand((int)TimeLocal());
    long magic = MathRand() * MathRand() + (long)GetTickCount();

    g_robot = new CMyBot();
    if(CheckPointer(g_robot) == POINTER_INVALID) return INIT_FAILED;

    int result = g_robot.on_init(InpApiKey, magic);
    if(result != INIT_SUCCEEDED) return result;

    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
    {
        g_robot.on_deinit(reason);
        delete g_robot;
        g_robot = NULL;
    }
}

void OnTick()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_tick();
}

void OnTimer()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_timer();
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_chart_event(id, lparam, dparam, sparam);
}
```

That's it for Expert Advisors! Compile and attach to a chart with a valid API key.

---

## 6.5 Quick Start — Your First Indicator in 15 Minutes

The process is simpler for a **Custom Indicator**: use the same base class with the **one-argument constructor** (indicator version UUID only). No config class and no magic number; the SDK handles session registration and heartbeats only.

```mql5
//+------------------------------------------------------------------+
//| MyIndicator.mq5 — Minimal SDK Integration                        |
//+------------------------------------------------------------------+
#include <themarketrobo/TheMarketRobo_SDK.mqh>

// ===== INPUT PARAMETERS =====
input string InpApiKey = "";  // API Key (from TheMarketRobo dashboard)

// ===== CONSTANTS =====
const string INDICATOR_VERSION_UUID = "your-uuid-here";  // From TheMarketRobo (indicator version)

// ===== STEP 1: Indicator Class =====
class CMyIndicator : public CTheMarketRobo_Base
{
public:
    CMyIndicator() : CTheMarketRobo_Base(INDICATOR_VERSION_UUID) {}  // One-arg constructor only
    ~CMyIndicator() {}

    virtual int on_calculate(const int rates_total, const int prev_calculated,
                             const datetime &time[], const double &open[],
                             const double &high[], const double &low[],
                             const double &close[], const long &tick_volume[],
                             const long &volume[], const int &spread[]) override
    {
        // *** YOUR CUSTOM INDICATOR LOGIC GOES HERE ***
        return rates_total;
    }
};

// ===== STEP 2: Global Variable =====
CMyIndicator* g_indicator = NULL;

// ===== STEP 3: MQL5 Event Handlers =====
int OnInit()
{
    if(InpApiKey == "" && !TMR_IsInTester())   // the Strategy Tester needs no key
    {
        Alert("API Key is required!");
        return INIT_PARAMETERS_INCORRECT;
    }

    g_indicator = new CMyIndicator();
    if(CheckPointer(g_indicator) == POINTER_INVALID) return INIT_FAILED;

    // Required: the SDK finds the indicator by this name to take it off the chart, and it hides
    // that many plots when the terminal does not let it
    IndicatorSetString(INDICATOR_SHORTNAME, "My Indicator");   // MQL4: IndicatorShortName("My Indicator");
    g_indicator.set_indicator_short_name("My Indicator");
    g_indicator.set_indicator_buffer_count(1);

    // No magic number required for custom indicators
    return g_indicator.on_init(InpApiKey);
}

void OnDeinit(const int reason)
{
    if(CheckPointer(g_indicator) != POINTER_INVALID)
    {
        g_indicator.on_deinit(reason);
        delete g_indicator;
        g_indicator = NULL;
    }
}

void OnTimer()
{
    if(CheckPointer(g_indicator) != POINTER_INVALID) g_indicator.on_timer();
}

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[],
                const double &open[], const double &high[], const double &low[],
                const double &close[], const long &tick_volume[], const long &volume[], const int &spread[])
{
    if(CheckPointer(g_indicator) != POINTER_INVALID)
        return g_indicator.on_calculate(rates_total, prev_calculated, time, open, high, low, close, tick_volume, volume, spread);
    return rates_total;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
    if(CheckPointer(g_indicator) != POINTER_INVALID) g_indicator.on_chart_event(id, lparam, dparam, sparam);
}
```

That's it for Indicators! Compile and attach to a chart with a valid API key.

---

## 7. Step-by-Step: Building Your Configuration Class

The **configuration class** is the most important part of your integration. It tells TheMarketRobo what settings your robot has, so customers can adjust them from the web dashboard. **Your schema MUST conform to the [Robot Config Component Schema](schemas/robot_config_component_schema/README.md)**; the Vendor Portal validates it before you can submit a robot version.

### 7.1 — Create the Class

Your config class must extend `IRobotConfig` and implement **six methods**:

```mql5
class CMyConfig : public IRobotConfig
{
public:
    // Required: constructor MUST call define_schema() then apply_defaults()
    CMyConfig() : IRobotConfig()
    {
        define_schema();      // Tell the SDK about your fields
        apply_defaults();     // Set the initial values
    }

    virtual void   define_schema() override;
    virtual void   apply_defaults() override;
    virtual string to_json() override;
    virtual bool   update_from_json(const CJAVal &config_json) override;
    virtual bool   update_field(string field_name, string new_value) override;
    virtual string get_field_as_string(string field_name) override;
};
```

| Method | Purpose | When the SDK calls it |
|---|---|---|
| `define_schema()` | Declares field names, types, ranges, defaults | Once, during constructor |
| `apply_defaults()` | Sets your member variables to default values | Once, during constructor |
| `to_json()` | Serializes current config → JSON string | When reporting to server |
| `update_from_json()` | Bulk update from server JSON | When session starts |
| `update_field()` | Update a single field by name | When a config change is received |
| `get_field_as_string()` | Return any field as a string | For SDK validation |

### 7.2 — Declaring Member Variables

For every setting your robot has, declare a private member variable:

```mql5
class CMyConfig : public IRobotConfig
{
private:
    // Numeric settings
    int    m_max_trades;           // How many trades to open at once
    double m_lot_size;             // Trade size
    double m_stop_loss_pips;       // Stop loss distance

    // Boolean settings
    bool   m_use_trailing_stop;    // Enable/disable feature

    // Selection settings
    string m_strategy;             // "scalping", "swing", etc.

    // Multi-select settings
    string m_active_sessions[];    // Array of selected options

    // ...more fields as needed
};
```

### 7.3 — Defining the Schema

Inside `define_schema()`, you use the **builder pattern** to define each field. The SDK provides five field types:

#### Integer Field

```mql5
m_schema.add_field(
    CConfigField::create_integer("max_trades", "Maximum Trades", true, 5)
        .with_range(1, 50)          // Min and max values
        .with_step(1)               // Increment step
        .with_description("Maximum concurrent trades")
        .with_tooltip("Recommended: 3-10 for beginners")
        .with_group("Risk Management", 1)  // Group name + order within group
);
```

#### Decimal Field

```mql5
m_schema.add_field(
    CConfigField::create_decimal("lot_size", "Lot Size", true, 0.01)
        .with_range(0.01, 10.0)
        .with_step(0.01)
        .with_precision(2)          // Decimal places
        .with_description("Trade size in lots")
        .with_group("Risk Management", 2)
);
```

#### Boolean Field

```mql5
m_schema.add_field(
    CConfigField::create_boolean("use_trailing", "Use Trailing Stop", true, false)
        .with_description("Enable trailing stop loss")
        .with_group("Advanced", 1)
);
```

#### Radio Field (Single Selection)

```mql5
m_schema.add_field(
    CConfigField::create_radio("strategy", "Trading Strategy", true, "scalping")
        .with_option("scalping", "Scalping")        // value, label
        .with_option("swing", "Swing Trading")
        .with_option("position", "Position Trading")
        .with_description("Select your trading strategy")
        .with_group("Strategy", 1)
);
```

#### Multiple Field (Multi Selection)

```mql5
string defaults[];
ArrayResize(defaults, 2);
defaults[0] = "london";
defaults[1] = "newyork";

m_schema.add_field(
    CConfigField::create_multiple("sessions", "Trading Sessions", true)
        .with_option("tokyo", "Tokyo Session")
        .with_option("london", "London Session")
        .with_option("newyork", "New York Session")
        .with_option("sydney", "Sydney Session")
        .with_selection_limits(1, 4)       // Min 1, max 4 selections
        .with_default_selections(defaults)
        .with_description("Select active trading sessions")
        .with_group("Schedule", 1)
);
```

### 7.4 — Field Dependencies

Some fields should only appear when another field has a specific value. Use **dependencies**:

```mql5
// "trailing_distance" only shows when "use_trailing" is TRUE
CConfigDependency* dep = new CConfigDependency();
dep.set_bool_value("use_trailing", CONDITION_EQUALS, true);

m_schema.add_field(
    CConfigField::create_decimal("trailing_distance", "Trailing Distance (pips)", true, 15.0)
        .with_range(5.0, 100.0)
        .with_depends_on(dep)    // ← This is the dependency
        .with_group("Advanced", 2)
);
```

Available dependency conditions:

| Condition | Description |
|---|---|
| `CONDITION_EQUALS` | Field equals the specified value |
| `CONDITION_NOT_EQUALS` | Field does NOT equal the specified value |
| `CONDITION_GREATER_THAN` | Field is greater than (numeric) |
| `CONDITION_LESS_THAN` | Field is less than (numeric) |
| `CONDITION_GREATER_THAN_OR_EQUAL` | Field is ≥ (numeric) |
| `CONDITION_LESS_THAN_OR_EQUAL` | Field is ≤ (numeric) |
| `CONDITION_CONTAINS` | Field contains value |
| `CONDITION_NOT_CONTAINS` | Field does not contain value |

Dependency type setters:

```mql5
dep.set_string_value("field_name", CONDITION_EQUALS, "some_value");
dep.set_numeric_value("field_name", CONDITION_GREATER_THAN, 5.0);
dep.set_bool_value("field_name", CONDITION_EQUALS, true);
```

### 7.5 — Implementing apply_defaults()

Simply set each member variable to its default value:

```mql5
virtual void apply_defaults() override
{
    m_max_trades = 5;
    m_lot_size = 0.01;
    m_stop_loss_pips = 20.0;
    m_use_trailing_stop = false;
    m_strategy = "scalping";

    ArrayResize(m_active_sessions, 2);
    m_active_sessions[0] = "london";
    m_active_sessions[1] = "newyork";
}
```

> [!IMPORTANT]
> The default values in `apply_defaults()` **must match** the defaults you declared in `define_schema()`. If `create_integer(...)` says default is `5`, then `apply_defaults()` must also set the variable to `5`.

### 7.6 — Implementing to_json()

Serialize your current settings into a JSON object:

```mql5
virtual string to_json() override
{
    CJAVal config(JA_OBJECT);

    // Integer: use set_long()
    CJAVal* v1 = new CJAVal(); v1.set_long(m_max_trades);
    config.Add("max_trades", v1);

    // Decimal: use set_double()
    CJAVal* v2 = new CJAVal(); v2.set_double(m_lot_size);
    config.Add("lot_size", v2);

    // Boolean: use set_bool()
    CJAVal* v3 = new CJAVal(); v3.set_bool(m_use_trailing_stop);
    config.Add("use_trailing", v3);

    // String/Radio: use set_string()
    CJAVal* v4 = new CJAVal(); v4.set_string(m_strategy);
    config.Add("strategy", v4);

    // Array/Multiple: build a JA_ARRAY
    CJAVal* arr = new CJAVal(JA_ARRAY);
    for(int i = 0; i < ArraySize(m_active_sessions); i++)
    {
        CJAVal* s = new CJAVal(); s.set_string(m_active_sessions[i]);
        arr.Add(s);
    }
    config.Add("sessions", arr);

    return config.serialize();
}
```

### 7.7 — Implementing update_from_json()

This is called when the session starts and the server sends the current configuration:

```mql5
virtual bool update_from_json(const CJAVal &config_json) override
{
    // Use has_key() to safely check before reading
    if(config_json.has_key("max_trades"))
        m_max_trades = (int)config_json["max_trades"].get_long();

    if(config_json.has_key("lot_size"))
        m_lot_size = config_json["lot_size"].get_double();

    if(config_json.has_key("use_trailing"))
        m_use_trailing_stop = config_json["use_trailing"].get_bool();

    if(config_json.has_key("strategy"))
        m_strategy = config_json["strategy"].get_string();

    // For arrays: handled separately through other mechanisms

    Print("Config updated from server JSON");
    return true;
}
```

### 7.8 — Implementing update_field() and get_field_as_string()

These handle individual field changes:

```mql5
virtual bool update_field(string field_name, string new_value) override
{
    if(field_name == "max_trades")
    {
        m_max_trades = (int)StringToInteger(new_value);
        return true;
    }
    if(field_name == "lot_size")
    {
        m_lot_size = StringToDouble(new_value);
        return true;
    }
    if(field_name == "use_trailing")
    {
        m_use_trailing_stop = (new_value == "true" || new_value == "1");
        return true;
    }
    if(field_name == "strategy")
    {
        m_strategy = new_value;
        return true;
    }

    Print("Unknown field: ", field_name);
    return false;
}

virtual string get_field_as_string(string field_name) override
{
    if(field_name == "max_trades")   return IntegerToString(m_max_trades);
    if(field_name == "lot_size")     return DoubleToString(m_lot_size, 2);
    if(field_name == "use_trailing") return m_use_trailing_stop ? "true" : "false";
    if(field_name == "strategy")     return m_strategy;
    return "";
}
```

### 7.9 — Adding Getter Methods

Add public getter methods so your robot class can read the current config values:

```mql5
public:
    int    get_max_trades()      const { return m_max_trades; }
    double get_lot_size()        const { return m_lot_size; }
    double get_stop_loss_pips()  const { return m_stop_loss_pips; }
    bool   get_use_trailing()    const { return m_use_trailing_stop; }
    string get_strategy()        const { return m_strategy; }
```

---

## 8. Step-by-Step: Building Your Robot Class

### 8.1 — Extend The Base Class

Your EA class extends **CTheMarketRobo_Base** (or the alias **CTheMarketRobo_Bot_Base**). The base class provides **default empty implementations** for the three callbacks, so you override them in your EA; they are not pure virtual.

```mql5
class CMyBot : public CTheMarketRobo_Base
{
public:
    CMyBot();
    ~CMyBot();

    // Override these three methods for your EA:
    virtual void on_tick() override;
    virtual void on_config_changed(string event_json) override;
    virtual void on_symbol_changed(string event_json) override;

    // Optional: override for custom termination handling (default: Alert + ExpertRemove)
    // virtual void on_termination_requested(string event_json) override;
};
```

### 8.2 — Constructor

The constructor **must** call the parent constructor with two arguments:
1. Your **Robot Version UUID** (string)
2. A **new instance** of your config class (pointer)

```mql5
CMyBot::CMyBot()
    : CTheMarketRobo_Base(ROBOT_VERSION_UUID, new CMyConfig())
{
    // Your initialization code here
    Print("My robot initialized!");
}
```

(You can also use `CTheMarketRobo_Bot_Base` — it is an alias for `CTheMarketRobo_Base`.)

> [!CAUTION]
> Use `new CMyConfig()` — the SDK takes ownership and will delete it automatically. Do NOT delete it yourself.

### 8.3 — on_tick() — Your Trading Logic

This is where your **existing trading logic** goes. The SDK does not interfere with it.

```mql5
virtual void on_tick() override
{
    // Access your config values through the m_robot_config pointer:
    CMyConfig* config = (CMyConfig*)m_robot_config;

    double lot = config.get_lot_size();
    int max  = config.get_max_trades();

    // === YOUR EXISTING TRADING LOGIC ===
    // Open trades, manage positions, etc.
    // The SDK does NOT touch your trades.
    // ===================================
}
```

### 8.4 — on_config_changed() — React to Config Changes

This method is called when the SDK has applied one or more config changes from the server. **The new values are already in your config object** when this runs. Override it only if you need to react (e.g. recalculate, log, alert). For the full request/response flow and what you must implement (`update_field`, `validate_field`), see **section 8.6**.

```mql5
virtual void on_config_changed(string event_json) override
{
    Print("Configuration changed! Details: ", event_json);

    // Example: recalculate based on new lot size
    CMyConfig* config = (CMyConfig*)m_robot_config;
    double new_lot = config.get_lot_size();
    Print("New lot size: ", new_lot);

    // Optionally alert the user
    Alert("Robot settings have been updated from the dashboard!");
}
```

**What `event_json` contains:**
```json
{
    "type": "config_change",
    "field": "lot_size",
    "old_value": "0.01",
    "new_value": "0.05"
}
```

### 8.5 — on_symbol_changed() — React to Symbol Changes

This method is called when the SDK has accepted a symbol change and updated its list of the session's symbols. Override it only if you need to react (e.g. close positions when a symbol is disabled). For the full request/response flow and a complete example, see **section 8.6**.

```mql5
virtual void on_symbol_changed(string event_json) override
{
    Print("Symbol changed! Details: ", event_json);

    // Example: close all positions on a disabled symbol
    CJAVal event;
    if(event.parse(event_json))
    {
        string symbol  = event["symbol"].get_string();
        bool   active  = event["active_to_trade"].get_bool();

        if(!active)
        {
            Print("Symbol ", symbol, " has been disabled. Consider closing positions.");
            // Your logic to close positions for this symbol
        }
    }
}
```

### 8.6 — Config and symbol change: full flow and how to handle them

The server can send **config change** and **symbol change** requests inside the heartbeat response (or in the start response). The SDK **delivers** these to your robot, **applies** them with your config class (config) or to its own list of the session's symbols, after your symbol gate has agreed if you registered one (symbols), and **sends the result** back in the **next** heartbeat. You implement the config application and optionally react in callbacks.

---

#### When do change requests arrive?

- In the **start response**: the server may include `robot_config_change_request` and/or `session_symbols_change_request` so the robot starts with the latest settings.
- In **heartbeat responses**: when a customer changes config or symbols on the dashboard, the server includes the change request in the next heartbeat reply. The SDK processes it immediately and sends the result in the **following** heartbeat (not the same one).

---

#### Config change: request format (from server)

The server sends an object with an `id` (request identifier) and a `request` array. Each item has `field_name` (your schema key) and `new_value` (the new value; the SDK passes it to you as a string).

```json
{
  "id": "req-config-abc-123",
  "request": [
    { "field_name": "lot_size", "new_value": 0.05 },
    { "field_name": "max_trades", "new_value": 10 }
  ]
}
```

---

#### Config change: what the SDK does (step by step)

1. For each item in `request`, the SDK gets `field_name` and converts `new_value` to a string (e.g. `"0.05"`, `"10"`).
2. It calls your **`validate_field(field_name, new_value_str, reason)`**. If this returns `false`, the SDK does **not** call `update_field()` and records a rejected result with `error_code` and `error_message` (your `reason`).
3. If validation passes, the SDK calls your **`update_field(field_name, new_value_str)`**. You must update your member variable (e.g. `m_lot_size = StringToDouble(new_value_str)`) and return `true`.
4. The SDK builds a result object: per-item `accepted`, `applied_value` (on success) or `error_code`/`error_message` (on failure), and overall `status`: `all_accepted`, `all_rejected`, or `partially_accepted`. `applied_value` is the value your robot holds now, in the field's own type: an integer field that is asked for 3.7 answers 3.
5. On the **next** heartbeat the SDK sends this in `config_change_results`.

---

#### Config change: response format (SDK sends in next heartbeat)

```json
"config_change_results": {
  "request_id": "req-config-abc-123",
  "status": "all_accepted",
  "results": [
    { "field_name": "lot_size", "requested_value": 0.05, "accepted": true, "applied_value": 0.05 },
    { "field_name": "max_trades", "requested_value": 10, "accepted": true, "applied_value": 10 }
  ]
}
```

If a field is rejected:

```json
{ "field_name": "lot_size", "requested_value": 100, "accepted": false, "error_code": "INVALID_VALUE", "error_message": "Lot size must be between 0.01 and 10" }
```

---

#### Config change: what you must implement

For config changes to work, you must implement:

- **`update_field(string field_name, string new_value)`** — Update the corresponding member variable and return `true`. Parse the string (e.g. `StringToDouble`, `StringToInteger`, compare to `"true"`/`"false"` for bool). Return `false` for unknown fields.
- **`get_field_as_string(string field_name)`** — Return the current value as a string (used by the SDK for validation and reporting).
- **`validate_field(string field_name, string new_value, string &reason)`** — Return `true` if the value is valid, `false` otherwise and set `reason` to an error message. You can use the base implementation (schema-based) or override for custom rules (e.g. business logic).
- **`to_json()`**, **`update_from_json()`**, **`define_schema()`**, **`apply_defaults()`** — Required for session start and schema; see section 7.

Example **update_field** and **validate_field**:

```mql5
virtual bool update_field(string field_name, string new_value) override
{
    if(field_name == "lot_size")
    {
        m_lot_size = StringToDouble(new_value);
        return true;
    }
    if(field_name == "max_trades")
    {
        m_max_trades = (int)StringToInteger(new_value);
        return true;
    }
    if(field_name == "use_trailing")
    {
        m_use_trailing_stop = (new_value == "true" || new_value == "1");
        return true;
    }
    if(field_name == "strategy")
    {
        m_strategy = new_value;
        return true;
    }
    return false;
}

virtual bool validate_field(string field_name, string new_value, string &reason) override
{
    if(field_name == "lot_size")
    {
        double v = StringToDouble(new_value);
        if(v < 0.01 || v > 10.0)
        {
            reason = "Lot size must be between 0.01 and 10";
            return false;
        }
        return true;
    }
    if(field_name == "max_trades")
    {
        long v = StringToInteger(new_value);
        if(v < 1 || v > 50)
        {
            reason = "Max trades must be between 1 and 50";
            return false;
        }
        return true;
    }
    // Use base implementation for other fields (schema-based)
    return IRobotConfig::validate_field(field_name, new_value, reason);
}
```

---

#### Config change: optional — on_config_changed()

After the SDK has applied one or more config changes, it may notify your robot by calling **`on_config_changed(string event_json)`**. At that point your config object **already holds the new values**; you can also read them in the next `on_tick()`. Override this only if you need to **react** (e.g. recalculate indicators, log, alert the user).

Example — parse event and react:

```mql5
virtual void on_config_changed(string event_json) override
{
    Print("Config change received: ", event_json);

    CJAVal event;
    if(event.parse(event_json))
    {
        if(event.has_key("field"))
        {
            string field = event["field"].get_string();
            string new_val = event["new_value"].get_string();
            Print("Field ", field, " set to ", new_val);
        }
    }

    CMyConfig* config = (CMyConfig*)m_robot_config;
    double lot = config.get_lot_size();
    int max = config.get_max_trades();
    // React: e.g. recalculate position size, Alert("Settings updated from dashboard")
}
```

---

#### Symbol change: request format (from server)

```json
{
  "id": "req-sym-456",
  "request": [
    { "symbol": "EURUSD", "active_to_trade": true },
    { "symbol": "GBPUSD", "active_to_trade": false }
  ]
}
```

---

#### Symbol change: what the SDK does

1. For each item the SDK asks your **symbol gate**, if you registered one: it answers whether your strategy can apply the change ([below](#symbol-change-optional--your-own-gate)). Without a gate the SDK accepts a change of every symbol of the session.
2. A symbol that is switched **on** is then selected in the terminal (`SymbolSelect(symbol_name, true)`), so that its prices arrive. One that is switched off stays in Market Watch.
3. It updates its internal list of the session's symbols, and it builds a result (per-symbol `accepted`, `applied_active_to_trade` or `error_code`/`error_message`; overall `status`).
4. For each **accepted** symbol change it fires an event so your **`on_symbol_changed(string event_json)`** is called with JSON like `{ "type": "symbol_change", "symbol": "GBPUSD", "active_to_trade": false }`.
5. On the **next** heartbeat the SDK sends the result in `symbols_change_results`.

---

#### Symbol change: response format (SDK sends in next heartbeat)

```json
"symbols_change_results": {
  "request_id": "req-sym-456",
  "status": "all_accepted",
  "results": [
    { "symbol": "EURUSD", "requested_active_to_trade": true, "accepted": true, "applied_active_to_trade": true },
    { "symbol": "GBPUSD", "requested_active_to_trade": false, "accepted": true, "applied_active_to_trade": false }
  ]
}
```

---

#### Symbol change: optional — on_symbol_changed()

You do **not** have to implement anything for a symbol change to be accepted. The SDK keeps the list, but it does not stop your own code from trading a symbol that was switched off. Override **`on_symbol_changed(string event_json)`** if you want to **react** — for example close all positions when a symbol is disabled.

Example — close positions when symbol is disabled:

```mql5
virtual void on_symbol_changed(string event_json) override
{
    CJAVal event;
    if(!event.parse(event_json)) return;

    string symbol = event["symbol"].get_string();
    bool active = event["active_to_trade"].get_bool();

    if(!active)
    {
        Print("Symbol ", symbol, " disabled — closing all positions for this symbol");
        for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
            if(PositionGetSymbol(i) == symbol)
            {
                ulong ticket = PositionGetInteger(POSITION_TICKET);
                if(!trade.PositionClose(ticket))
                    Print("Failed to close position ", ticket, " for ", symbol);
            }
        }
    }
}
```

---

#### Symbol change: optional — your own gate

A robot that trades one symbol cannot switch trading on for another one. Register a gate, and the SDK answers the server with your robot's decision:

```mql5
class CMySymbolGate : public ITMKR_SymbolGate
{
public:
    virtual bool can_apply_symbol_change(const string symbol, const bool active_to_trade) override
    {
        return !active_to_trade || symbol == _Symbol;   // this robot trades the chart's symbol only
    }
};

CMySymbolGate g_symbol_gate;          // the SDK does not own it: it must live as long as the robot

// In OnInit(), before on_init():
g_robot.set_symbol_gate(GetPointer(g_symbol_gate));
```

A change that the gate refuses is sent back as `accepted: false` with the code `SYMBOL_NOT_TRADED`, and `on_symbol_changed()` is not called for it. The reference: [ITMKR_SymbolGate](API_REFERENCE.md#itmkr_symbolgate-interface).

---

#### Disabling config or symbol change support

If your robot does not need remote config or symbol updates, switch them off. A config change is then answered with a refusal (`READ_ONLY_FIELD`), so that the dashboard does not wait for it; a symbol change is ignored:

```mql5
g_robot = new CMyBot();
g_robot.set_enable_config_change_requests(false);  // Refuse config change requests
g_robot.set_enable_symbol_change_requests(false);  // Ignore symbol change requests
int result = g_robot.on_init(InpApiKey, magic_number);
```

Call these **before** `on_init()`.

### 8.7 — on_termination_requested() — Optional Override

By default, when the server requests the EA to stop, the SDK shows an alert and calls `ExpertRemove()`. Only the server's request calls this method: a connection that stays lost, or a token that the server refuses, ends the session without it. For **Custom Indicators**, the SDK applies a 3-layer secure termination: (1) tries `ChartIndicatorDelete` — works on MQL5 and for self-deletion on many MQL4 builds; (2) if removal fails, functionally kills the indicator — hides all draws via `SetIndexStyle(DRAW_NONE)`, blocks `OnCalculate`, renames to "TMR: DISABLED"; (3) writes a persistent kill file so the indicator cannot restart on timeframe change. You can override this for custom cleanup:

```mql5
virtual void on_termination_requested(string event_json) override
{
    CJAVal event_data;
    if(event_data.parse(event_json))
    {
        string reason = event_data["reason"].get_string();
        Print("Server wants us to stop. Reason: ", reason);
    }

    // Close all open positions first (EA only)
    // ... your cleanup logic ...

    // Your method replaces the SDK's own alert, so tell the customer
    Alert("Shutting down as requested by server.");
}
```

An override does not keep the product on the chart. The SDK takes it off by itself at its next step, at most about a second after your method returns, so finish the cleanup inside the method.

To stop the EA yourself, for example after a daily loss limit, call `m_sdk_context.terminate("Daily loss limit reached")` and not `ExpertRemove()`: MetaTrader sends nothing for an EA after `ExpertRemove()`, so its session would stay open for a few minutes and count for the license ([API reference](API_REFERENCE.md#ending-the-session-yourself)).

---

## 9. Step-by-Step: Wiring Up the MQL4/MQL5 Event Handlers

MQL4/MQL5 use specific event handler functions that MetaTrader calls automatically. You need to connect five of them to your robot:

### 9.1 — Global Variable

```mql5
CMyBot* g_robot = NULL;
```

### 9.2 — OnInit()

```mql5
int OnInit()
{
    // 1. Validate API Key
    if(InpApiKey == "" && !TMR_IsInTester())   // the Strategy Tester needs no key
    {
        Alert("API Key is required!");
        return INIT_PARAMETERS_INCORRECT;
    }

    // 2. Generate a unique magic number
    MathSrand((int)TimeLocal());
    long magic = MathRand() * MathRand() + (long)GetTickCount();

    // 3. Create robot instance
    g_robot = new CMyBot();
    if(CheckPointer(g_robot) == POINTER_INVALID)
        return INIT_FAILED;

    // 4. Initialize SDK connection
    //    This will: authenticate, collect account data,
    //    gather watchlist symbols, start the session
    int result = g_robot.on_init(InpApiKey, magic);
    if(result != INIT_SUCCEEDED)
        return result;

    Print("Robot ready and connected to TheMarketRobo!");
    return INIT_SUCCEEDED;
}
```

### 9.3 — OnDeinit()

```mql5
void OnDeinit(const int reason)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
    {
        // Ends the session, if MetaTrader still lets the EA send something
        g_robot.on_deinit(reason);

        // Free memory
        delete g_robot;
        g_robot = NULL;
    }
}
```

### 9.4 — OnTick()

```mql5
void OnTick()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_tick();
}
```

### 9.5 — OnTimer()

```mql5
void OnTimer()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_timer();
}
```

> [!NOTE]
> The SDK automatically sets up a 1-second timer during `on_init()`. The timer handles heartbeats and token refreshing. **Do not call `EventKillTimer()`** yourself — the SDK manages it.

### 9.6 — OnChartEvent()

```mql5
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_chart_event(id, lparam, dparam, sparam);
}
```

> [!IMPORTANT]
> The SDK uses **custom chart events** internally to dispatch config/symbol changes. If you already use `OnChartEvent` for your own purposes, make sure to call `g_robot.on_chart_event()` **first**, then handle your own events.

---

## 10. Field Types Reference

| Type | Create Method | Value Type | Example |
|---|---|---|---|
| **Integer** | `create_integer(key, label, required, default)` | Whole numbers | Max trades: 5 |
| **Decimal** | `create_decimal(key, label, required, default)` | Floating-point | Lot size: 0.01 |
| **Boolean** | `create_boolean(key, label, required, default)` | True/False | Use trailing: false |
| **Radio** | `create_radio(key, label, required, default)` | Single selection | Strategy: "scalping" |
| **Multiple** | `create_multiple(key, label, required)` | Multi selection | Sessions: ["london","newyork"] |

### Builder Methods (available on all field types):

| Method | Description |
|---|---|
| `.with_description(text)` | Help text shown to the customer |
| `.with_tooltip(text)` | Hover tooltip text |
| `.with_placeholder(text)` | Placeholder text for input fields |
| `.with_group(name, order)` | Group name and position within the group |
| `.with_disabled(bool)` | Disable the field (read-only) |
| `.with_hidden(bool)` | Hide the field from the UI |
| `.with_range(min, max)` | Min/max constraints (integer & decimal) |
| `.with_step(value)` | Increment step (integer & decimal) |
| `.with_precision(digits)` | Decimal places (decimal only) |
| `.with_option(value, label)` | Add a selectable option (radio & multiple) |
| `.with_option_numeric(value, label)` | Add numeric option (radio & multiple) |
| `.with_selection_limits(min, max)` | Min/max selections (multiple only) |
| `.with_default_selections(arr)` | Default selected options (multiple only) |
| `.with_depends_on(dependency)` | Conditional visibility |

For a choice that the customer may change while the robot runs, use `.with_option()` with a text.

---

## 11. Advanced Features

### 11.1 — Config and symbol change support are optional

**Config change and symbol change support are not mandatory.** If your robot does not need remote config or symbol updates, you can switch them off. A config change is then answered with a refusal (`READ_ONLY_FIELD`), and a symbol change is ignored.

### 11.2 — Disabling Config Change Requests

If you don't want the server to be able to change your config remotely:

```mql5
CMyBot::CMyBot()
    : CTheMarketRobo_Base(ROBOT_VERSION_UUID, new CMyConfig())
{
    set_enable_config_change_requests(false);
}
```

### 11.3 — Disabling Symbol Change Requests

```mql5
set_enable_symbol_change_requests(false);
```

### 11.4 — Adjusting Token Refresh Threshold

By default, the JWT token is refreshed **60 seconds** before expiration (`TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD` in the SDK). You can change this:

```mql5
set_token_refresh_threshold(120);  // Refresh 120 seconds before expiration
```

Valid range: **60–3600** seconds. Call **before** `on_init()`. The SDK never refreshes earlier than at half of the token's life: with a token that lives 300 seconds, a threshold above 150 works like 150.

### 11.5 — Printing SDK Configuration

For debugging, you can print the current SDK configuration. It is printed at the levels `SDK_LOG_INFO` and `SDK_LOG_ALL` only (see 11.6):

```mql5
g_robot.print_sdk_configuration();
```

Output:
```
=== SDK Configuration ===
  Version UUID: 263b48b2-efae-4528-9acf-b4456d7c9e37
  API Base URL: https://api.themarketrobo.com
  Log level: INFO
=== SDK Options ===
  Product type: ROBOT
  Config change requests: ENABLED
  Symbol change requests: ENABLED
  Token refresh threshold: 60 seconds
  Max heartbeat failure intervals: 3 (remove product after this many without a heartbeat that succeeds)
  Log level: INFO
===================
=========================
```

### 11.6 — Log Level (Final Product Requirement)

The SDK supports configurable log levels: `SDK_LOG_ALL`, `SDK_LOG_INFO`, `SDK_LOG_WARNING`, `SDK_LOG_ERROR`. **For the final product delivered to customers, you must set the log level to `SDK_LOG_ERROR` (errors only).** Use higher verbosity only during development.

```mql5
// In OnInit(), before on_init():
SDKSetLogLevel(SDK_LOG_ERROR);           // Global
// or
g_robot.set_log_level(SDK_LOG_ERROR);    // On instance

// Or expose an input with default SDK_LOG_ERROR:
input ENUM_SDK_LOG_LEVEL InpLogLevel = SDK_LOG_ERROR;  // SDK Log Level
// ...
SDKSetLogLevel(InpLogLevel);
```

This is a [Programmer Obligation](PROGRAMMER_OBLIGATIONS.md) (see §4.12).

---

## 12. SDK Lifecycle — What Happens Under the Hood

Understanding the SDK lifecycle helps with debugging. The flow below is for **Expert Advisors**. For **Custom Indicators**, use `on_init(api_key)` only (no magic); start payload omits magic and session symbols; heartbeats omit config/symbol change requests and results; when the session ends, the SDK tells the customer why and takes the indicator off the chart (`ExpertRemove()` is for EAs only).

```
┌────────────────────────────────────────────────────────────────┐
│                     SDK LIFECYCLE FLOW                         │
└────────────────────────────────────────────────────────────────┘

  OnInit()
    │
    ▼
  g_robot.on_init(api_key, magic)
    │
    ├─ 1. Validate API key & UUID
    ├─ 2. Wait for account data (up to 10 seconds)
    ├─ 3. Create SDK Context (all managers)
    ├─ 4. Collect static data (account, terminal, broker info)
    ├─ 5. Collect watchlist symbols (Market Watch)
    ├─ 6. POST /robot/start → Server
    │     ├─ Send: api_key, uuid, magic, static_data, symbols
    │     └─ Receive: session_id, jwt, config, change_requests
    ├─ 7. Store JWT token
    ├─ 8. Validate initial server configuration
    ├─ 9. Start 1-second timer for heartbeats
    └─ 10. Session is now ACTIVE ✅

          ┌─────────────── RUNNING ───────────────┐
          │                                        │
  OnTick  │  g_robot.on_tick()                     │
    │     │   └─ Calls YOUR on_tick()             │
    │     │      (your trading logic runs here)    │
    │     │                                        │
  OnTimer │  g_robot.on_timer()                    │
    │     │   ├─ Check if token needs refresh      │
    │     │   ├─ If time to heartbeat:             │
    │     │   │    POST /robot/heartbeat → Server  │
    │     │   │    ├─ Send: sequence, dynamic_data │
    │     │   │    │        config_results,         │
    │     │   │    │        symbol_results,         │
    │     │   │    │        trades (if asked)       │
    │     │   │    └─ Receive: interval,            │
    │     │   │              config_changes,        │
    │     │   │              symbol_changes,        │
    │     │   │              termination_request,    │
    │     │   │              telemetry                │
    │     │   └─ Process server commands            │
    │     │       ├─ Config changes → on_config_changed()
    │     │       ├─ Symbol changes → on_symbol_changed()
    │     │       └─ Termination  → on_termination_requested()
          └────────────────────────────────────────┘

  OnDeinit()
    │
    ▼
  g_robot.on_deinit(reason)
    │
    ├─ 1. POST /robot/end → Server
    │     ├─ Send: reason, final_stats
    │     ├─ Receive: confirmation
    │     └─ An EA that MetaTrader has told to stop can send nothing:
    │        the platform ends its session within a few minutes
    ├─ 2. Kill timer
    └─ 3. Session ENDED

  delete g_robot
    │
    └─ Destructor cleans up all managers and memory
```

### Key Concepts:

- **Heartbeat** — The SDK sends a periodic "I'm alive" message to the server. The default interval is **60 seconds** (`TMKR_DEFAULT_HEARTBEAT_INTERVAL`); the server can adjust it (max **300 seconds**). The SDK counts the seconds with the terminal's tick counter (`GetTickCount()`), so heartbeats go on while the market is closed and whatever the computer's clock shows.
- **When a heartbeat fails** — It is sent again one interval later, with the change results it carries. One failure never ends the session. When no heartbeat has succeeded for three intervals (**180 seconds** at the default; `set_max_heartbeat_failure_intervals()` changes the number), the SDK tells the customer that the connection was lost and takes the product off the chart.
- **When a token refresh fails** — Without an answer, or with a server fault, it is tried again **every 30 seconds** until 300 seconds after the token's end. When the server refuses the refresh, the session ends at once, and the customer reads the server's reason.
- **When all sessions of the license are in use** — The product waits up to **7 minutes** for a free one and tries every minute. An EA waits inside `on_init()`; an indicator draws while it waits and starts its session from the timer.
- **When an EA gets no answer at the start** — It waits in the same way: a computer that starts can load its charts before its network is up. An indicator leaves the chart at once.
- **Sequence Number** — Each heartbeat has an incrementing sequence number. If they get out of sync (HTTP 409 error), the SDK auto-corrects from the server response (`context.expected_sequence` or `context.current_sequence`).
- **Dynamic Data** — Every heartbeat includes current balance, equity, margin, drawdown, and profit/loss since session start.
- **Trade Report** (EAs only, since v1.6.0) — While the server asks for it, every heartbeat also lists this EA's new deals and its open positions, chosen by its magic number. It is off until the server asks. The [heartbeat flow](api/robot-heartbeat-endpoint-flow.md#trades-expert-advisors-only) names every field.
- **Change Results** — When the server requests a config/symbol change (EAs only), the results (accepted/rejected) are included in the next heartbeat. Indicators do not send or receive config/symbol change requests.

---

## 13. Error Handling & Troubleshooting

### Common Errors and Solutions

An alert of the SDK starts with a code. `https://themarketrobo.com/problems/<code>` explains it.

| Error Message | Cause | Solution |
|---|---|---|
| `MetaTrader does not let this product connect.` (`TMKR-3001`; the terminal's own error is 4014 in MetaTrader 5 and 4060 in MetaTrader 4) | URL not in allowed list (EAs) | Add the API URL to Tools → Options → Expert Advisors, then attach the EA again |
| `Could not connect to TheMarketRobo service.` (`TMKR-3020`) | The server did not answer the start | An EA tries again every minute and starts when the server answers. After 7 minutes it gives up. An indicator does so at once: check the internet connection, then attach it again |
| `This indicator cannot connect while "Allow DLL imports" is off.` (`TMKR-3010`) | The setting is off (MetaTrader 4; MetaTrader 5 does not start the indicator then) | Check "Allow DLL imports" in the Common tab ([section 17](#17-dll-usage-indicators-only)) |
| `API Key is required!` | Empty API key | Set the `InpApiKey` input parameter |
| `Invalid robot_version_uuid` | Wrong UUID length | Ensure UUID is exactly 36 characters (e.g., `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`) |
| `Start session failed` | Server rejected the request, or did not answer | The alert names the reason. Check API key validity and internet connection; for local testing use a **test license** API key from your Vendor Portal against the production API |
| `Maximum concurrent sessions reached` (`TMKR-4004`) | All sessions of the license are in use | The product tries again every minute and starts when one becomes free. After 7 minutes it gives up: end a session on another chart or computer, then attach it again |
| `Heartbeat failed` | Connection cut, or a server fault | It is sent again one interval later; no action needed |
| `Heartbeat sequence mismatch (HTTP 409)` | Out-of-sync heartbeats | SDK auto-corrects this; no action needed |
| `Token refresh failed` | Connection cut, or a server fault | It is tried again every 30 seconds. A refresh that the server refuses ends the session at once, and the alert names the reason (`TMKR-6002`) |
| `Connection lost.` (`TMKR-4002`) | No heartbeat succeeded for three intervals (180 seconds at the default), or the token ran out in the meantime | Check the internet connection, then attach the product again |

### Debugging Tips

1. **Check the Experts tab** in MetaTrader — the lines of the SDK start with `SDK Info:`, `SDK Debug:`, `SDK Warning:` or `SDK Error:`.

2. **Turn the logging up** while you develop. Since v1.5.0 the default level is `SDK_LOG_ERROR`, which prints errors only:
   ```mql5
   SDKSetLogLevel(SDK_LOG_ALL);   // before on_init(); never in the build for your customers
   // The HTTP service now logs all requests/responses
   // Look for "SENDING HTTP REQUEST" and "HTTP RESPONSE RECEIVED" blocks
   ```

3. **Test with a test license** before you ship. For local testing, generate a new **test license** from your Vendor Portal and use its API key with the production API (`https://api.themarketrobo.com`).

4. **Use `Alert()`** in your `on_config_changed()` and `on_symbol_changed()` methods during development to visually see when changes arrive.

---

## 14. Best Practices & Tips

### Programmer obligations and prohibited conduct

> [!WARNING]
> **Programmer obligations (legal)**  
> You must not include any name, link, or address in the product that redirects the customer to the vendor or any third party. The product must always be identified as **The Market Robo** app with the sole official URL **https://www.themarketrobo.com/**. You must not implement any function or behaviour that triggers after a certain time or condition (e.g. alerts or messages) that introduce or promote third parties or other programmers. For the full list of prohibited acts and legal effect, see [Programmer Obligations and Prohibited Conduct](PROGRAMMER_OBLIGATIONS.md).

### ✅ DO

- **Set log level to `SDK_LOG_ERROR` for final product** — For the product you deliver to customers, call `SDKSetLogLevel(SDK_LOG_ERROR)` or `set_log_level(SDK_LOG_ERROR)` before `on_init()`, or use an input with default `SDK_LOG_ERROR`. Higher verbosity is for development only (see [§4.12 Programmer Obligations](PROGRAMMER_OBLIGATIONS.md)).
- **Keep field keys consistent** — Use `snake_case` for all field keys (e.g., `max_trades`, `lot_size`)
- **Always check pointers** — Use `CheckPointer(ptr) != POINTER_INVALID` before accessing any pointer
- **Match defaults** — Ensure `define_schema()` and `apply_defaults()` use the same default values
- **Group related fields** — Use `.with_group()` to organize settings logically for customers
- **Add descriptions** — Every field should have a clear `.with_description()` for customer understanding
- **Use tooltips** — Add `.with_tooltip()` for fields that need extra explanation
- **Handle all fields** — Every field in `define_schema()` must be handled by `update_field()`, `get_field_as_string()`, `to_json()`, and `update_from_json()`
- **Use dependencies** — Hide fields that are irrelevant (e.g., trailing stop distance when trailing stop is off)
- **Validate in on_tick()** — Always use getters from your config object rather than hardcoded values

### ❌ DON'T

- **Don't delete `m_robot_config`** — The base class destructor handles this
- **Don't call `EventKillTimer()`** — The SDK manages the timer
- **Don't call `EventSetTimer()`** after `on_init()` — This could overwrite the SDK's timer
- **Don't modify SDK source files** — Treat the SDK as a black box; customization happens in your classes only
- **Don't measure a time span with a clock** — `TimeCurrent()` stands still while the market is closed, `TimeLocal()` jumps by an hour twice a year, and anybody can set the computer's clock. For "so many seconds later" use the tick counter and the difference of two `uint` values: `uint start = GetTickCount();` and later `if(GetTickCount() - start >= 30000)`. This also holds when the counter starts again at 0 after 49.7 days. For a date, use `TimeGMT()`
- **Don't block `OnTimer()`** — Keep your timer processing fast so heartbeats run on schedule

---

## 15. Complete Template — Copy & Customize

Below is a complete, production-ready template you can copy and modify for your own robot. Replace the `TODO` comments with your actual implementation.

```mql5
//+------------------------------------------------------------------+
//| MyTradingRobot.mq5                                                |
//| Copyright 2024, Your Company Name                                 |
//| https://yourwebsite.com                                           |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024, Your Company Name"
#property link      "https://yourwebsite.com"
#property version   "1.00"
#property strict

// SDK Include
#include <themarketrobo/TheMarketRobo_SDK.mqh>

// Input Parameters
input string InpApiKey = "";  // API Key

// Constants
const string ROBOT_VERSION_UUID = "TODO-your-uuid-here";


//+------------------------------------------------------------------+
//| CONFIGURATION CLASS                                                |
//+------------------------------------------------------------------+
class CMyRobotConfig : public IRobotConfig
{
private:
    // TODO: Declare your configuration member variables
    int    m_max_trades;
    double m_lot_size;
    double m_stop_loss;
    double m_take_profit;
    bool   m_use_trailing;
    double m_trailing_distance;

public:
    CMyRobotConfig() : IRobotConfig()
    {
        define_schema();
        apply_defaults();
    }
    ~CMyRobotConfig() {}

    // ----- Getters (for your trading logic) -----
    int    get_max_trades()        const { return m_max_trades; }
    double get_lot_size()          const { return m_lot_size; }
    double get_stop_loss()         const { return m_stop_loss; }
    double get_take_profit()       const { return m_take_profit; }
    bool   get_use_trailing()      const { return m_use_trailing; }
    double get_trailing_distance() const { return m_trailing_distance; }

    // ----- Schema Definition -----
    virtual void define_schema() override
    {
        if(CheckPointer(m_schema) == POINTER_INVALID) return;

        // TODO: Define your fields here

        m_schema.add_field(
            CConfigField::create_integer("max_trades", "Max Trades", true, 3)
                .with_range(1, 20)
                .with_step(1)
                .with_description("Maximum concurrent trades")
                .with_group("Risk", 1)
        );

        m_schema.add_field(
            CConfigField::create_decimal("lot_size", "Lot Size", true, 0.01)
                .with_range(0.01, 5.0)
                .with_step(0.01)
                .with_precision(2)
                .with_description("Position size in lots")
                .with_group("Risk", 2)
        );

        m_schema.add_field(
            CConfigField::create_decimal("stop_loss", "Stop Loss (pips)", true, 30.0)
                .with_range(5.0, 200.0)
                .with_step(5.0)
                .with_precision(1)
                .with_description("Stop loss distance")
                .with_group("Risk", 3)
        );

        m_schema.add_field(
            CConfigField::create_decimal("take_profit", "Take Profit (pips)", true, 60.0)
                .with_range(5.0, 500.0)
                .with_step(5.0)
                .with_precision(1)
                .with_description("Take profit distance")
                .with_group("Risk", 4)
        );

        m_schema.add_field(
            CConfigField::create_boolean("use_trailing", "Use Trailing Stop", true, false)
                .with_description("Enable trailing stop loss")
                .with_group("Advanced", 1)
        );

        CConfigDependency* dep_trail = new CConfigDependency();
        dep_trail.set_bool_value("use_trailing", CONDITION_EQUALS, true);
        m_schema.add_field(
            CConfigField::create_decimal("trailing_distance", "Trailing Distance (pips)", true, 15.0)
                .with_range(5.0, 100.0)
                .with_step(5.0)
                .with_precision(1)
                .with_description("Trailing stop distance in pips")
                .with_group("Advanced", 2)
                .with_depends_on(dep_trail)
        );
    }

    // ----- Default Values -----
    virtual void apply_defaults() override
    {
        m_max_trades = 3;
        m_lot_size = 0.01;
        m_stop_loss = 30.0;
        m_take_profit = 60.0;
        m_use_trailing = false;
        m_trailing_distance = 15.0;
    }

    // ----- Serialize to JSON -----
    virtual string to_json() override
    {
        CJAVal c(JA_OBJECT);
        CJAVal* v1 = new CJAVal(); v1.set_long(m_max_trades);            c.Add("max_trades", v1);
        CJAVal* v2 = new CJAVal(); v2.set_double(m_lot_size);            c.Add("lot_size", v2);
        CJAVal* v3 = new CJAVal(); v3.set_double(m_stop_loss);           c.Add("stop_loss", v3);
        CJAVal* v4 = new CJAVal(); v4.set_double(m_take_profit);         c.Add("take_profit", v4);
        CJAVal* v5 = new CJAVal(); v5.set_bool(m_use_trailing);          c.Add("use_trailing", v5);
        CJAVal* v6 = new CJAVal(); v6.set_double(m_trailing_distance);   c.Add("trailing_distance", v6);
        return c.serialize();
    }

    // ----- Bulk Update from JSON -----
    virtual bool update_from_json(const CJAVal &j) override
    {
        if(j.has_key("max_trades"))        m_max_trades        = (int)j["max_trades"].get_long();
        if(j.has_key("lot_size"))          m_lot_size          = j["lot_size"].get_double();
        if(j.has_key("stop_loss"))         m_stop_loss         = j["stop_loss"].get_double();
        if(j.has_key("take_profit"))       m_take_profit       = j["take_profit"].get_double();
        if(j.has_key("use_trailing"))      m_use_trailing      = j["use_trailing"].get_bool();
        if(j.has_key("trailing_distance")) m_trailing_distance = j["trailing_distance"].get_double();
        return true;
    }

    // ----- Single Field Update -----
    virtual bool update_field(string f, string v) override
    {
        if(f == "max_trades")        { m_max_trades        = (int)StringToInteger(v);              return true; }
        if(f == "lot_size")          { m_lot_size          = StringToDouble(v);                    return true; }
        if(f == "stop_loss")         { m_stop_loss         = StringToDouble(v);                    return true; }
        if(f == "take_profit")       { m_take_profit       = StringToDouble(v);                    return true; }
        if(f == "use_trailing")      { m_use_trailing      = (v == "true" || v == "1");            return true; }
        if(f == "trailing_distance") { m_trailing_distance = StringToDouble(v);                    return true; }
        return false;
    }

    // ----- Get Field as String -----
    virtual string get_field_as_string(string f) override
    {
        if(f == "max_trades")        return IntegerToString(m_max_trades);
        if(f == "lot_size")          return DoubleToString(m_lot_size, 2);
        if(f == "stop_loss")         return DoubleToString(m_stop_loss, 1);
        if(f == "take_profit")       return DoubleToString(m_take_profit, 1);
        if(f == "use_trailing")      return m_use_trailing ? "true" : "false";
        if(f == "trailing_distance") return DoubleToString(m_trailing_distance, 1);
        return "";
    }
};


//+------------------------------------------------------------------+
//| ROBOT CLASS                                                        |
//+------------------------------------------------------------------+
class CMyRobot : public CTheMarketRobo_Base
{
public:
    CMyRobot()
        : CTheMarketRobo_Base(ROBOT_VERSION_UUID, new CMyRobotConfig())
    {
        Print("My Robot initialized!");
    }

    ~CMyRobot()
    {
        Print("My Robot destroyed.");
    }

    virtual void on_tick() override
    {
        CMyRobotConfig* cfg = (CMyRobotConfig*)m_robot_config;

        // TODO: Your trading logic here
        // Examples of reading config:
        //   double lot   = cfg.get_lot_size();
        //   double sl    = cfg.get_stop_loss();
        //   double tp    = cfg.get_take_profit();
        //   int    max   = cfg.get_max_trades();
        //   bool   trail = cfg.get_use_trailing();
    }

    virtual void on_config_changed(string event_json) override
    {
        Print("Config changed: ", event_json);
        Alert("Robot configuration has been updated!");

        // TODO: React to config changes if needed
        // The new values are already applied at this point.
    }

    virtual void on_symbol_changed(string event_json) override
    {
        Print("Symbol changed: ", event_json);
        Alert("Symbol status changed!");

        // TODO: React to symbol changes (e.g., close positions)
    }
};


//+------------------------------------------------------------------+
//| GLOBAL VARIABLE                                                    |
//+------------------------------------------------------------------+
CMyRobot* g_robot = NULL;


//+------------------------------------------------------------------+
//| MQL5 EVENT HANDLERS                                                |
//+------------------------------------------------------------------+
int OnInit()
{
    if(InpApiKey == "" && !TMR_IsInTester())   // the Strategy Tester needs no key
    {
        Alert("API Key is required!");
        return INIT_PARAMETERS_INCORRECT;
    }

    MathSrand((int)TimeLocal());
    long magic = MathRand() * MathRand() + (long)GetTickCount();

    g_robot = new CMyRobot();
    if(CheckPointer(g_robot) == POINTER_INVALID) return INIT_FAILED;

    int result = g_robot.on_init(InpApiKey, magic);
    if(result != INIT_SUCCEEDED) return result;

    Print("Robot connected to TheMarketRobo! Ready to trade.");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
    {
        g_robot.on_deinit(reason);
        delete g_robot;
        g_robot = NULL;
    }
}

void OnTick()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_tick();
}

void OnTimer()
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_timer();
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
    if(CheckPointer(g_robot) != POINTER_INVALID)
        g_robot.on_chart_event(id, lparam, dparam, sparam);
}
//+------------------------------------------------------------------+
```

---

## 16. FAQ

### Q: Do I need to change my trading logic?
**A:** No. Your trading logic stays exactly the same. You just wrap it inside the `on_tick()` method and read settings from the config object instead of hard-coded values or MQL5 `input` parameters.

### Q: Can I still use MQL5 `input` parameters?
**A:** Yes, for the API Key (and anything not controlled by the dashboard). But for settings that customers should control remotely, use the SDK config schema instead.

### Q: What happens if the internet disconnects?
**A:** Your EA trades on while the SDK tries again: a heartbeat at every interval, a token refresh every 30 seconds. When the connection is back in time, the session goes on as before. When no heartbeat has succeeded for three intervals (180 seconds at the default), the SDK tells the customer that the connection was lost and takes the EA off the chart. It does not touch the EA's positions and orders, and it does not call `on_termination_requested()` then; `OnDeinit()` runs as always.

### Q: Can I have fields that are NOT sent to the dashboard?
**A:** Yes. Simply don't define them in `define_schema()`. You can still have private member variables and `input` parameters for internal use.

### Q: What is the Magic Number for?
**A:** The Magic Number uniquely identifies orders placed by this specific EA instance. It's sent to the server for session tracking. You pass it to `on_init()`; the examples in this booklet make a random one at every start. Take a fixed one (an `input`, for example) when your EA must recognize its own positions after a restart.

### Q: How many config fields can I define?
**A:** There is no hard limit. The sample EA demonstrates 19 fields, but you can have as many as needed.

### Q: What happens when a field update fails validation?
**A:** The SDK automatically validates changes against your schema (min/max ranges, valid options, etc.). Rejected changes are reported back to the server with an error code. Your EA is only updated with valid values.

### Q: Can I reject a config change programmatically?
**A:** Yes. Override `validate_field()`: return `false` and set `reason` to the text that says why. The base implementation checks your schema (ranges, valid options), so call it for the fields that need no rule of their own ([section 8.6](#86--config-and-symbol-change-full-flow-and-how-to-handle-them) has an example). A symbol change is refused by your symbol gate.

### Q: How often do heartbeats occur?
**A:** Default is every 60 seconds. The server can adjust this interval (up to 300 seconds max) via heartbeat responses.

### Q: Does the SDK collect my trading data?
**A:** The SDK collects and reports **account-level** data (balance, equity, margin, drawdown) during heartbeats. When a session ends, it reports totals of this EA's closed trades. Since v1.6.0 the server can also ask for the trades themselves. While it does, each heartbeat lists this EA's own deals of the session and its open positions; without that request, neither is listed. Comments, manual trades, other EAs' trades and your trading strategy are never sent. The SDK knows this EA's trades by its magic number, so give every EA its own.

### Q: Can the SDK change a trade history or position my EA has selected?
**A:** Yes, while the server asks for the EA's trades. Every heartbeat then calls `HistorySelect()` and `PositionGetTicket()` (MQL4: `OrderSelect()`). Heartbeats run from `OnTimer()`, so they never interrupt your code, but a selection you made in an earlier event may be gone. Select in the same event that reads. In `OnTimer()` itself, select after `on_timer()` has returned.

### Q: Why do Indicators not require a magic number or config class?
**A:** Indicators are used for chart analysis and do not place orders, so no magic number is needed for trade identification. The platform supports remote configuration and symbol tracking for **Expert Advisors**; Custom Indicators use the same SDK for session registration and heartbeats only, with a **one-argument constructor** (indicator version UUID). When its session ends, the SDK applies a 3-layer secure termination: tries `ChartIndicatorDelete`, then functional death (hides all draws, blocks calculation), then writes a persistent kill file to prevent restart.

---

## 17. DLL Usage (Indicators Only)

Custom Indicators cannot use the built-in `WebRequest()` function, in MQL4 or in MQL5 (runtime error 4014). The SDK works around this by using Windows DLLs for HTTP communication **only when the program is a Custom Indicator**.

### DLLs Used

| DLL | Functions Used | Purpose |
|-----|---------------|---------|
| `kernel32.dll` | `GetLastError()` | Retrieve Windows error codes for diagnostics |
| `wininet.dll` | `InternetOpenW`, `InternetConnectW`, `HttpOpenRequestW`, `HttpSendRequestExW`, `HttpEndRequestW`, `HttpQueryInfoW`, `InternetWriteFile`, `InternetReadFile`, `InternetCloseHandle`, `InternetSetOptionW`, `HttpAddRequestHeadersW` | Full HTTPS POST request lifecycle |

These imports are defined in `Services/CWinINetHttpService.mqh`.

**Expert Advisors (EAs/Robots) never call a DLL**: they use the built-in `WebRequest()` function. Define `TMKR_NO_WININET` before the include, and the compiled EA does not import one either; without it the terminal reports the EA as needing DLL imports ([how](README.md#eas-with-no-dll-imports-at-all-tmkr_no_wininet-sdk-v141)).

### Enabling DLL Imports

End users must check **"Allow DLL imports"** for any indicator that uses the SDK, in the window that opens when they add it to a chart:

- MetaTrader 5: at the top of the **Dependencies** tab
- MetaTrader 4: on the **Common** tab

> [!WARNING]
> Without it the indicator cannot connect. **MetaTrader 5** does not start it: the Experts log has the terminal's own line, `<program name> DLL loading is not allowed`, and nothing is drawn. On **MetaTrader 4** the SDK tells the customer which setting to change (`TMKR-3010`) and takes the indicator off the chart. Add it again with the setting checked.

### Without the SDK

When your program defines `TMR_SDK_DISABLED` (see the next section), the two `#import` blocks are not compiled, and the compiled program imports no DLL.

---

## 18. Building Without the SDK (`TMR_SDK_DISABLED`)

A robot or indicator can be compiled without any SDK functionality. It then runs on its own — no sessions, no heartbeats, no network calls, no DLL imports. This is useful while you develop and debug your own logic: it needs no API key and no connection. A product distributed through TheMarketRobo is always built with the SDK (see the [Programmer Obligations](PROGRAMMER_OBLIGATIONS.md)).

### How to Switch

Define the switch in your program, before the include. The rest of your code stays the same:

```mql5
#define TMR_SDK_DISABLED
#include <themarketrobo/TheMarketRobo_SDK.mqh>

class CMyRobot : public CTheMarketRobo_Base
{
public:
    CMyRobot() : CTheMarketRobo_Base("uuid-here", new CMyRobotConfig()) {}
    virtual void on_tick() override { /* runs in both builds */ }
};
```

- **To build without the SDK:** add the `#define` line
- **To build with the SDK:** remove it (this is the default)

Leave `Core/CSDKConstants.mqh` as it is: it defines `TMKR_SDK_ENABLED` by itself whenever your program does not define the switch. The one thing that needs a guard of yours is code that uses `m_sdk_context`, a member that exists only with the SDK: put it between `#ifdef TMKR_SDK_ENABLED` and `#endif`.

### What Changes

| Feature | With the SDK (default) | With `TMR_SDK_DISABLED` |
|---------|----------------------|--------------|
| `on_init()` | Starts session, authenticates | Returns `INIT_SUCCEEDED` immediately |
| `on_timer()` | Sends heartbeats | No-op |
| `on_deinit()` | Terminates session | No-op |
| `on_chart_event()` | Handles SDK events | No-op |
| `on_tick()` / `on_calculate()` | Your logic runs normally | Your logic runs normally |
| DLL imports | Compiled for indicators, and for EAs without `TMKR_NO_WININET` | Not compiled |
| Network calls | Active | None |
| Compiled program | Holds all of the SDK | Holds your code and the SDK's configuration, JSON and logging classes; no session or HTTP code and no API address |

This is decided when the program is compiled, not while it runs. At the info log level such a build says so: `SDK Info: TMR_SDK_DISABLED is defined — running in standalone mode.`

---

## 19. Glossary

| Term | Definition |
|---|---|
| **API Key** | A secret string that authenticates your customer with TheMarketRobo backend |
| **Robot Version UUID** / **Indicator Version UUID** | A unique identifier (36 characters) assigned to your robot or indicator version on the platform. Same API field name; use in constructor (one-arg for indicators, two-arg for EAs). |
| **JWT (JSON Web Token)** | A secure authentication token used for API communication after login |
| **Heartbeat** | A periodic message sent to the server saying "I'm still running" with current account data |
| **Session** | The period from when the EA starts (`/start`) to when it stops (`/end`) |
| **Schema** | The definition of what configuration fields your robot has (types, ranges, defaults) |
| **Config Change Request** | A server message telling the robot to update a setting value |
| **Symbol Change Request** | A server message telling the robot to enable/disable a trading symbol |
| **Magic Number** | A unique number identifying trades opened by this specific EA instance |
| **Watchlist / Market Watch** | The list of symbols currently visible in MetaTrader's Market Watch panel |
| **Builder Pattern** | A coding pattern where you chain method calls (`.with_range().with_step()`) to configure an object |
| **Dynamic Data** | Real-time data sent in heartbeats (balance, equity, margin, drawdown) |
| **Trade Report** | This EA's own deals and open positions, listed in heartbeats while the server asks for them (EAs only) |
| **Static Data** | One-time data sent at session start (account info, terminal info, broker info) |
| **Sequence Number** | An incrementing counter ensuring heartbeats are processed in order |
| **Dependency** | A rule that makes a field visible only when another field has a specific value |

---

> **Need help?** Contact TheMarketRobo support at support@themarketrobo.com
> **API Documentation:** https://api.themarketrobo.com/docs
> **Dashboard:** https://app.themarketrobo.com

---

*Copyright 2025, TMKR Global, LLC. Licensed under Apache-2.0 WITH LLVM-exception; see the LICENSE file.*
