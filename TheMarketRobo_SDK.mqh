//+------------------------------------------------------------------+
//|                                           TheMarketRobo_SDK.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#property copyright "Copyright 2025, TMKR Global, LLC"
#property link      "https://themarketrobo.com"
#property version   "1.00"
#property strict

/**
 * @file TheMarketRobo_SDK.mqh
 * @brief Main include file for TheMarketRobo SDK.
 *
 * Include this file in your Expert Advisor or Custom Indicator to access all SDK functionality.
 *
 * @note Programmer obligations: A product distributed through TheMarketRobo follows the Programmer
 *       Obligations (see docs/PROGRAMMER_OBLIGATIONS.md), which the vendor accepted when joining.
 *       You must not include any name, link, or
 *       address that redirects the customer to the vendor or any third party; the product must
 *       always be identified as The Market Robo with the sole URL https://www.themarketrobo.com/.
 *       You must not implement any function or behaviour that triggers after a certain time or
 *       condition (e.g. alerts or messages) that introduce or promote third parties or other programmers.
 *
 * ## Quick Start — Expert Advisor (Robot)
 * ```cpp
 * #include <themarketrobo/TheMarketRobo_SDK.mqh>
 *
 * input string InpApiKey      = "";      // API Key
 * input long   InpMagicNumber = 12345;   // Magic Number
 *
 * class CMyRobotConfig : public IRobotConfig { ... };
 *
 * class CMyRobot : public CTheMarketRobo_Base
 * {
 * public:
 *     CMyRobot() : CTheMarketRobo_Base("uuid-here", new CMyRobotConfig()) {}
 *     virtual void on_tick() override { ... }
 *     virtual void on_config_changed(string event_json) override { ... }
 *     virtual void on_symbol_changed(string event_json) override { ... }
 * };
 *
 * CMyRobot* robot = NULL;
 * int OnInit()    { robot = new CMyRobot(); return robot.on_init(InpApiKey, InpMagicNumber); }
 * void OnDeinit(const int reason) { robot.on_deinit(reason); delete robot; }
 * void OnTick()   { robot.on_tick(); }
 * void OnTimer()  { robot.on_timer(); }
 * void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
 *     { robot.on_chart_event(id, lparam, dparam, sparam); }
 * ```
 *
 * ## Quick Start — Custom Indicator
 * ```cpp
 * #include <themarketrobo/TheMarketRobo_SDK.mqh>
 *
 * input string InpApiKey = "";           // API Key
 *
 * class CMyIndicator : public CTheMarketRobo_Base
 * {
 * public:
 *     // No IRobotConfig needed — pass only the UUID
 *     CMyIndicator() : CTheMarketRobo_Base("uuid-here") {}
 *     virtual int on_calculate(const int rates_total, const int prev_calculated,
 *                              const datetime &time[], const double &open[],
 *                              const double &high[], const double &low[],
 *                              const double &close[], const long &tick_volume[],
 *                              const long &volume[], const int &spread[]) override
 *     { ... return rates_total; }
 * };
 *
 * CMyIndicator* indicator = NULL;
 * int OnInit()    { indicator = new CMyIndicator(); return indicator.on_init(InpApiKey); }
 * void OnDeinit(const int reason) { indicator.on_deinit(reason); delete indicator; }
 * int OnCalculate(const int rates_total, const int prev_calculated,
 *                 const datetime &time[], const double &open[], const double &high[],
 *                 const double &low[], const double &close[], const long &tick_volume[],
 *                 const long &volume[], const int &spread[])
 *     { return indicator.on_calculate(rates_total, prev_calculated, time, open, high, low,
 *                                     close, tick_volume, volume, spread); }
 * void OnTimer()  { indicator.on_timer(); }
 * void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
 *     { indicator.on_chart_event(id, lparam, dparam, sparam); }
 * ```
 *
 * ## Log Level (Final Product Requirement)
 * The SDK supports configurable log levels: SDK_LOG_ALL, SDK_LOG_INFO, SDK_LOG_WARNING, SDK_LOG_ERROR.
 * For the final product delivered to customers, the programmer MUST set the log level to SDK_LOG_ERROR
 * (errors only). Use higher verbosity (e.g. SDK_LOG_ALL) only during development. Set via
 * SDKSetLogLevel(SDK_LOG_ERROR) or set_log_level(SDK_LOG_ERROR) before on_init(), or expose an input
 * with default SDK_LOG_ERROR. Since v1.5.0 SDK_LOG_ERROR is also the default, so a product that sets
 * nothing is quiet; full verbosity is opted into with SDKSetLogLevel(SDK_LOG_ALL).
 *
 * ## Backwards Compatibility
 * CTheMarketRobo_Bot_Base is still available as a typedef alias for CTheMarketRobo_Base.
 * Existing robots require NO code changes.
 */

#ifndef THEMARKETROBO_SDK_MQH
#define THEMARKETROBO_SDK_MQH

//+------------------------------------------------------------------+
//| Core SDK Components                                               |
//+------------------------------------------------------------------+

// SDK Constants — always included (reads TMR_SDK_DISABLED, the switch)
#include "Core/CSDKConstants.mqh"

// Platform compatibility — MQL4/MQL5 abstraction layer
#include "TMR_Platform.mqh"

// ----- Always compiled (pure data structures, no network/DLL code) -----

// JSON parser
#include "Services/Json.mqh"

// Models
#include "Models/CConfigField.mqh"
#include "Models/CConfigSchema.mqh"
#include "Models/CSessionSymbol.mqh"
#include "Models/CFinalStats.mqh"

// Interfaces (developer config classes extend IRobotConfig)
#include "Interfaces/IRobotConfig.mqh"
#include "Interfaces/ITMKR_SymbolGate.mqh"

// Logger (global log level + level-check helpers — include before other utils)
#include "Utils/CSDKLogger.mqh"

// Utilities (events, error messages)
#include "Utils/CSDK_Events.mqh"
#include "Utils/CSDKUserErrors.mqh"

// ----- Only compiled when SDK is enabled (network, managers, DLLs) -----

#ifdef TMKR_SDK_ENABLED

// SDK Options
#include "Core/CSDKOptions.mqh"

// HTTP Services (includes WinINet DLL imports for indicators)
#include "Services/CHttpService.mqh"
#include "Services/CDataCollectorService.mqh"

// Core Managers
#include "Core/CTokenManager.mqh"
#include "Core/CConfigurationManager.mqh"
#include "Core/CSymbolManager.mqh"
#include "Core/CHeartbeatManager.mqh"
#include "Core/CSessionManager.mqh"
#include "Core/CSDKContext.mqh"

#endif // TMKR_SDK_ENABLED

// Unified Base Class (supports both robots and indicators)
// The full implementation, or a lightweight stub when TMR_SDK_DISABLED is defined
#include "CTheMarketRobo_Base.mqh"

// Backwards-compatibility alias — existing robots using CTheMarketRobo_Bot_Base compile unchanged
#include "CTheMarketRobo_Bot_Base.mqh"

// Boilerplate-elimination macros (TMR_DECLARE_ROBOT, TMR_DECLARE_INDICATOR,
// TMR_FORWARD_*) — let vendors collapse ~80 lines of OnInit/OnDeinit/OnTimer/
// OnTick/OnChartEvent boilerplate into a single macro call.
#include "TMR_AutoWire.mqh"

// Backwards-compatibility aliases for the pre-TMKR-rename public API
// (CTheMarketRobo_Base, IRobotConfig, CJAVal, CConfigDependency, ...).
// MUST stay the LAST include: aliases are plain token defines and the
// real definitions above must compile before the legacy names map onto
// them.
#include "TMKR_Compat.mqh"

#endif // THEMARKETROBO_SDK_MQH
//+------------------------------------------------------------------+

