//+------------------------------------------------------------------+
//|                                                CSDK_Events.mqh |
//|                        Copyright 2025, TMKR Global, LLC     |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#property copyright "Copyright 2025, TMKR Global, LLC"
#property link      "https://themarketrobo.com"
#property version   "1.00"

#ifndef TMKR_CSDK_EVENTS_MQH
#define TMKR_CSDK_EVENTS_MQH

#include "../Services/Json.mqh"

//+------------------------------------------------------------------+
//| SDK Event Constants                                              |
//+------------------------------------------------------------------+
#define TMKR_EVENT_CONFIG_CHANGED          (CHARTEVENT_CUSTOM + 1000)
#define TMKR_EVENT_SYMBOL_CHANGED          (CHARTEVENT_CUSTOM + 1001)
#define TMKR_EVENT_TERMINATION_START       (CHARTEVENT_CUSTOM + 1002)
#define TMKR_EVENT_TERMINATION_END         (CHARTEVENT_CUSTOM + 1003)
#define TMKR_EVENT_TOKEN_REFRESH           (CHARTEVENT_CUSTOM + 1004)
#define TMKR_EVENT_TERMINATION_REQUESTED   (CHARTEVENT_CUSTOM + 1005)  // Server requested termination

//+------------------------------------------------------------------+
//| A text as the event's JSON holds it, in its quotes. It can be the |
//| server's or the vendor's, with any character in it.               |
//+------------------------------------------------------------------+
string TMKREventText(string tmkr_text)
{
    CTMKR_JAVal tmkr_value;
    tmkr_value.set_string(tmkr_text);
    return tmkr_value.to_string();
}

//+------------------------------------------------------------------+
//| Event Data Structures                                            |
//+------------------------------------------------------------------+

/**
 * @struct SConfig_Change_Event
 * @brief Event data for configuration changes
 */
struct STMKR_ConfigChangeEvent
{
    string field_name;
    string old_value;
    string new_value;
    
    /**
     * @brief Converts the event data to JSON string for sparam
     */
    string to_json()
    {
        return StringFormat("{\"type\":\"config_change\",\"field\":%s,\"old_value\":%s,\"new_value\":%s}",
                          TMKREventText(field_name), TMKREventText(old_value), TMKREventText(new_value));
    }
};

/**
 * @struct SSymbol_Change_Event
 * @brief Event data for symbol status changes
 */
struct STMKR_SymbolChangeEvent
{
    string symbol;
    bool active_to_trade;
    
    /**
     * @brief Converts the event data to JSON string for sparam
     */
    string to_json()
    {
        return StringFormat("{\"type\":\"symbol_change\",\"symbol\":%s,\"active_to_trade\":%s}",
                          TMKREventText(symbol), active_to_trade ? "true" : "false");
    }
};

/**
 * @struct STermination_Event
 * @brief Event data for session termination
 */
struct STMKR_TerminationEvent
{
    string reason;
    bool success;
    string message;
    ulong session_id;
    
    /**
     * @brief Converts the event data to JSON string for sparam
     */
    string to_json()
    {
        return StringFormat("{\"type\":\"termination\",\"reason\":%s,\"success\":%s,\"message\":%s,\"session_id\":%s}",
                          TMKREventText(reason), success ? "true" : "false", TMKREventText(message),
                          IntegerToString(session_id));
    }
};

/**
 * @struct SToken_Refresh_Event
 * @brief Event data for token refresh
 */
struct STMKR_TokenRefreshEvent
{
    bool success;
    string message;
    
    /**
     * @brief Converts the event data to JSON string for sparam
     */
    string to_json()
    {
        return StringFormat("{\"type\":\"token_refresh\",\"success\":%s,\"message\":%s}",
                          success ? "true" : "false", TMKREventText(message));
    }
};

//+------------------------------------------------------------------+
//| Event Helper Functions                                           |
//+------------------------------------------------------------------+

/**
 * @brief Fires a configuration change event
 * @param chart_id Chart ID (0 for current chart)
 * @param event_data The configuration change event data
 */
void TMKRFireConfigChangeEvent(long chart_id, const STMKR_ConfigChangeEvent &event_data)
{
    STMKR_ConfigChangeEvent temp_event;
    temp_event.field_name = event_data.field_name;
    temp_event.old_value = event_data.old_value;
    temp_event.new_value = event_data.new_value;
    EventChartCustom(chart_id, TMKR_EVENT_CONFIG_CHANGED - CHARTEVENT_CUSTOM, 0, 0, temp_event.to_json());
}

/**
 * @brief Fires a symbol change event
 * @param chart_id Chart ID (0 for current chart)
 * @param event_data The symbol change event data
 */
void TMKRFireSymbolChangeEvent(long chart_id, const STMKR_SymbolChangeEvent &event_data)
{
    STMKR_SymbolChangeEvent temp_event;
    temp_event.symbol = event_data.symbol;
    temp_event.active_to_trade = event_data.active_to_trade;
    EventChartCustom(chart_id, TMKR_EVENT_SYMBOL_CHANGED - CHARTEVENT_CUSTOM, 0, 0, temp_event.to_json());
}

/**
 * @brief Fires a termination start event
 * @param chart_id Chart ID (0 for current chart)
 * @param event_data The termination event data
 */
void TMKRFireTerminationStartEvent(long chart_id, const STMKR_TerminationEvent &event_data)
{
    STMKR_TerminationEvent temp_event;
    temp_event.reason = event_data.reason;
    temp_event.success = event_data.success;
    temp_event.message = event_data.message;
    temp_event.session_id = event_data.session_id;
    EventChartCustom(chart_id, TMKR_EVENT_TERMINATION_START - CHARTEVENT_CUSTOM, 0, 0, temp_event.to_json());
}

/**
 * @brief Fires a termination end event
 * @param chart_id Chart ID (0 for current chart)
 * @param event_data The termination event data
 */
void TMKRFireTerminationEndEvent(long chart_id, const STMKR_TerminationEvent &event_data)
{
    STMKR_TerminationEvent temp_event;
    temp_event.reason = event_data.reason;
    temp_event.success = event_data.success;
    temp_event.message = event_data.message;
    temp_event.session_id = event_data.session_id;
    EventChartCustom(chart_id, TMKR_EVENT_TERMINATION_END - CHARTEVENT_CUSTOM, 0, 0, temp_event.to_json());
}

/**
 * @brief Fires a token refresh event
 * @param chart_id Chart ID (0 for current chart)
 * @param event_data The token refresh event data
 */
void TMKRFireTokenRefreshEvent(long chart_id, const STMKR_TokenRefreshEvent &event_data)
{
    STMKR_TokenRefreshEvent temp_event;
    temp_event.success = event_data.success;
    temp_event.message = event_data.message;
    EventChartCustom(chart_id, TMKR_EVENT_TOKEN_REFRESH - CHARTEVENT_CUSTOM, 0, 0, temp_event.to_json());
}

/**
 * @brief Fires a termination requested event (server requested termination)
 * @param chart_id Chart ID (0 for current chart)
 * @param event_json JSON string with termination details ({"reason": "..."})
 */
void TMKRFireTerminationRequestedEvent(long chart_id, string event_json)
{
    EventChartCustom(chart_id, TMKR_EVENT_TERMINATION_REQUESTED - CHARTEVENT_CUSTOM, 0, 0, event_json);
}

#endif // TMKR_CSDK_EVENTS_MQH
//+------------------------------------------------------------------+
