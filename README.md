# TheMarketRobo SDK for MQL4/MQL5

This directory contains `TheMarketRobo` MQL4/MQL5 Software Development Kit (SDK). It provides an object-oriented, clean interface to interact with TheMarketRobo ecosystem securely and reliably from within the MetaTrader 4 (build 600+) or MetaTrader 5 terminal.

## Licence

The code in this repository is licensed under Apache-2.0 WITH LLVM-exception: see [`LICENSE`](LICENSE).

The SDK's code is licensed to everyone under Apache-2.0 with the LLVM exception, which asks nothing more; the [Programmer Obligations](docs/PROGRAMMER_OBLIGATIONS.md) are a separate agreement that binds only a vendor who registers with The Market Robo or distributes a product through it, and the licence grants no right to use our platform or its services and does not limit those obligations.

The Market Robo name and logo are trademarks of TMKR Global, LLC. The licence does not let you use them as the name of your fork or product, or in a way that suggests we made or endorse it. You may say truthfully that your work uses or is based on the SDK.

The licence applies from the first release that carries the `LICENSE` file; earlier releases carry none. Which document governs what:

| Document | What it governs | Whom it binds |
|---|---|---|
| [`LICENSE`](LICENSE) | What anyone may do with the code in this repository | Everyone |
| [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) | The upstream MIT notice for `Services/CWinINetHttpService.mqh`, which adapts a third party's file; `LICENSE` covers our changes to it only | Anyone who redistributes that file, or a compiled program that contains it: every indicator that uses the SDK, and every Expert Advisor that does not define `TMKR_NO_WININET` |
| [`docs/PROGRAMMER_OBLIGATIONS.md`](docs/PROGRAMMER_OBLIGATIONS.md) | What a product distributed through TheMarketRobo must do | Vendors, who accepted it when joining |
| The guides under [`docs/`](docs/README.md) | How to use the SDK; they add no terms | — |

## Automatic SDK Integration Tool

**New:** TheMarketRobo provides an **AI-powered SDK Integration Tool** in the Vendor Portal that can automatically integrate the SDK into your existing MQL4/MQL5 source code.

Instead of manually adding the SDK boilerplate, you can:
1. Go to the **SDK Integration** page in the Vendor Portal (or use it within the Submission workflow)
2. Upload your `.mq5` or `.mq4` source file
3. Select your reserved Version UUID
4. Click **Integrate SDK** — the tool parses your code, generates the config schema, and produces the fully integrated source file

The tool handles:
- **Simple indicators** — integrated instantly using a deterministic template (free, ~200ms)
- **Complex indicators** — AI-assisted integration for indicators with class hierarchies, custom timers, etc.
- **Expert Advisors** — automatically maps your `input` parameters to the config schema, generates the `IRobotConfig` class, and wires up all event handlers

> **Tip:** For EAs with many input parameters (30+), the tool uses a deterministic mapper that produces results instantly with zero API cost. For smaller EAs (<30 inputs), it uses AI for better semantic labels and grouping.

The generated code follows all SDK best practices documented below. You can review and customize the output before compiling in MetaEditor.

## Integration Documentation

The SDK is heavily documented. Whether you are building an Expert Advisor or a Custom Indicator, you can find start-to-finish guides in the `docs/` folder:

1. 📖 **[SDK Integration Booklet](docs/SDK_INTEGRATION_BOOKLET.md)** - The best place to start. A step-by-step tutorial explaining core concepts and providing full examples for both EAs and Indicators.
2. 📐 **[Robot Config Component Schema](docs/schemas/robot_config_component_schema/README.md)** - **Robots only.** The configuration you define for your EA **MUST** conform to this schema. The Vendor Portal validates it before you can submit a robot version.
3. 🚀 **[Quick Start](docs/QUICK_START.md)** - 5-minute integration templates if you just want to get up and running quickly.
4. 📚 **[API Reference](docs/API_REFERENCE.md)** - Raw documentation on the `CTheMarketRobo_Base` class and its lifecycle hooks.
5. 🏗️ **[Architecture Overview](docs/README.md)** - Deep dive into how the SDK structures its state and syncs with the server.
6. ⚖️ **[Programmer Obligations](docs/PROGRAMMER_OBLIGATIONS.md)** - Legal obligations and prohibited conduct for a product distributed through The Market Robo.
7. ✅ **[Indicator Integration Checklist](docs/INDICATOR_INTEGRATION_CHECKLIST.md)** - **Indicators only.** Pre-release checklist: code structure, programmer obligations, and testing all server-connection scenarios with a test license.
8. 🔄 **[MQL4 Cross-Platform & Indicator Security](docs/MQL4_CROSS_PLATFORM.md)** - How the SDK supports both MQL4 and MQL5 from a single codebase: sentinel pattern, platform differences, and the 3-layer secure indicator termination model.

For advanced developers looking to understand the underlying HTTP calls and JWT session management, check the [API Flow Docs](docs/api/important-notes.md).

## Core Capabilities

By inheriting from `CTheMarketRobo_Base`, your MQL4/MQL5 application gains:
- **Licensing & Telemetry:** Establishes secure JWT sessions and reports live account margin, PnL, and drawdown. It lists no trades unless the server asks for them (since v1.6.0), and then only this robot's own deals and open positions.
- **Remote Configuration (EA):** Defines local variable schemas that sync directly with the web platform, allowing realtime hot-swapping of parameters without recompiling. Robot config **MUST** follow the [Robot Config Component Schema](docs/schemas/robot_config_component_schema/README.md); the Vendor Portal validates it at submission.
- **Symbol Control (EA):** Fetches the active pairs allowed by the web interface.
- **Config change & symbol change support (EA):** Optional. Vendors can enable or disable remote config/symbol change requests. If enabled, the SDK applies each request through the robot's `IRobotConfig` (settings) or asks its symbol gate (symbols), and reports the results in the next heartbeat; override `on_config_changed` / `on_symbol_changed` only to react to a change.

## Programmer Obligations

**A product distributed through TheMarketRobo follows the [Programmer Obligations and Prohibited Conduct](docs/PROGRAMMER_OBLIGATIONS.md), which the vendor accepted when joining.** In particular:

- **No vendor or third-party redirects.** You must not include any name, link, or address in the product that redirects the customer to the vendor or any third party. The product must always be identified as **The Market Robo** app with the sole official URL **https://www.themarketrobo.com/**.
- **No time- or condition-based third-party promotion.** You must not implement any function or behaviour that triggers after a certain time or condition (e.g. alerts or messages) that introduce or promote third parties or other programmers. See [PROGRAMMER_OBLIGATIONS.md](docs/PROGRAMMER_OBLIGATIONS.md) for the full list of prohibited acts and legal effect.

## DLL Usage (Indicators Only)

Custom Indicators cannot use the built-in `WebRequest()` function (error 4014 on MQL5, similar restriction on MQL4). The SDK works around this by using Windows DLLs for HTTP communication **only when running as an indicator**:

| DLL | Purpose |
|-----|---------|
| `kernel32.dll` | Error handling (`GetLastError`) |
| `wininet.dll` | HTTPS requests (`InternetOpenW`, `HttpSendRequestExW`, etc.) |

**Expert Advisors (EAs/Robots) never call a DLL**: they use the built-in `WebRequest()`. Define `TMKR_NO_WININET` before the include, and the compiled EA does not import one either; without it the terminal reports the EA as needing DLL imports ([details](docs/README.md#eas-with-no-dll-imports-at-all-tmkr_no_wininet-sdk-v141)).

### Indicator Setup Requirement

To use the SDK in an indicator, the end user must check **"Allow DLL imports"** in the window that opens when the indicator is added to a chart:
- MetaTrader 5: at the top of the **Dependencies** tab
- MetaTrader 4: on the **Common** tab

Without it the indicator cannot connect. MetaTrader 5 does not start it: the Experts log has the terminal's own line, `<program name> DLL loading is not allowed`, and nothing is drawn. On MetaTrader 4 the SDK tells the customer which setting to change (`TMKR-3010`) and takes the indicator off the chart.

## Building Without the SDK (`TMR_SDK_DISABLED`)

A robot or indicator can be compiled **without any SDK functionality**. This is useful while you develop and debug your own logic: it needs no API key and no connection. A product distributed through TheMarketRobo is always built with the SDK (see the [Programmer Obligations](docs/PROGRAMMER_OBLIGATIONS.md)).

Define the switch in your program, before the include:

```cpp
#define TMR_SDK_DISABLED
#include <themarketrobo/TheMarketRobo_SDK.mqh>
```

- **Not defined (default):** all SDK features are active — sessions, heartbeats, authentication, DLL imports (indicators).
- **Defined:** all SDK methods are safe no-ops, and `on_init()` returns `INIT_SUCCEEDED` immediately. The compiled program makes no network calls, imports no DLL and holds no API address.

Leave `Core/CSDKConstants.mqh` as it is: the SDK is on whenever your program does not define the switch. It is decided when the program is compiled, not while it runs. More: [Building without the SDK](docs/README.md#building-without-the-sdk-tmr_sdk_disabled).

## Log Level (Final Product)

The SDK supports configurable log levels (`SDK_LOG_ALL`, `SDK_LOG_INFO`, `SDK_LOG_WARNING`, `SDK_LOG_ERROR`). **For the final product delivered to customers, the programmer must set the log level to error level (`SDK_LOG_ERROR`).** Use higher verbosity only during development. Set via `SDKSetLogLevel(SDK_LOG_ERROR)` or `set_log_level(SDK_LOG_ERROR)` before `on_init()`, or expose an input parameter with default `SDK_LOG_ERROR`. Since v1.5.0 `SDK_LOG_ERROR` is also the SDK's default, so a product that sets no level stays quiet; opt into full verbosity while developing with `SDKSetLogLevel(SDK_LOG_ALL)`.
