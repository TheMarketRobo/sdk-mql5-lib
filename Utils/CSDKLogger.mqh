//+------------------------------------------------------------------+
//|                                                   CSDKLogger.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#property copyright "Copyright 2025, TMKR Global, LLC"
#property link      "https://themarketrobo.com"
#property version   "1.00"

#ifndef TMKR_CSDK_LOGGER_MQH
#define TMKR_CSDK_LOGGER_MQH

#include "../Core/CSDKConstants.mqh"

//+------------------------------------------------------------------+
//| Global SDK Log Level                                              |
//|                                                                    |
//| Defaults to SDK_LOG_ERROR (errors only) since SDK v1.5.0, so a     |
//| product that never sets a level stays quiet in the customer's     |
//| Experts log. Until v1.5.0 the default was SDK_LOG_ALL and every   |
//| product had to lower it by hand; one that forgot printed its      |
//| whole debug trace on every customer terminal.                     |
//| Full verbosity is a development opt-in, set before on_init():     |
//|   SDKSetLogLevel(SDK_LOG_ALL);   or                                |
//|   myRobot.set_log_level(SDK_LOG_ALL);                              |
//| or an input whose default is SDK_LOG_ERROR. Errors always print.  |
//+------------------------------------------------------------------+
ENUM_TMKR_LOG_LEVEL g_sdk_log_level = TMKR_LOG_ERROR;

//+------------------------------------------------------------------+
//| Level-check helpers                                               |
//|                                                                    |
//| Use these before multi-argument Print() calls to skip message     |
//| construction entirely when the level is suppressed:               |
//|   if(SDKShouldLogInfo()) Print("SDK Info: ...", value);           |
//|                                                                    |
//| Errors bypass the check — they always print.                      |
//+------------------------------------------------------------------+
bool SDKShouldLogDebug(void)   { return (g_sdk_log_level <= TMKR_LOG_ALL); }
bool SDKShouldLogInfo(void)    { return (g_sdk_log_level <= TMKR_LOG_INFO); }
bool SDKShouldLogWarning(void) { return (g_sdk_log_level <= TMKR_LOG_WARNING); }

//+------------------------------------------------------------------+
//| Getter / Setter                                                   |
//+------------------------------------------------------------------+
void TMKRSetLogLevel(ENUM_TMKR_LOG_LEVEL tmkr_level)
{
    g_sdk_log_level = tmkr_level;
}

ENUM_TMKR_LOG_LEVEL TMKRGetLogLevel(void)
{
    return g_sdk_log_level;
}

//+------------------------------------------------------------------+
//| Human-readable label for the current level                        |
//+------------------------------------------------------------------+
string SDKLogLevelToString(ENUM_TMKR_LOG_LEVEL tmkr_level)
{
    switch(tmkr_level)
    {
        case TMKR_LOG_ALL:     return "ALL";
        case TMKR_LOG_INFO:    return "INFO";
        case TMKR_LOG_WARNING: return "WARNING";
        case TMKR_LOG_ERROR:   return "ERROR";
        default:                return "UNKNOWN";
    }
}

#endif
//+------------------------------------------------------------------+
