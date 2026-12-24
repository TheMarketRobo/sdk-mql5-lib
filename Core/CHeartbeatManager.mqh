//+------------------------------------------------------------------+
//|                                             CHeartbeatManager.mqh |
//|                        Copyright 2024, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef CHEARTBEAT_MANAGER_MQH
#define CHEARTBEAT_MANAGER_MQH

#include <Object.mqh>
#include "../Services/Json.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../Models/CFinalStats.mqh"

class CTMKR_Context;

/**
 * @class CHeartbeatManager
 * @brief Manages the periodic heartbeat communication with the server.
 *
 * ## Heartbeat Payload (matches RobotHeartbeatRequest)
 * - sequence: Monotonically increasing sequence number
 * - timestamp: ISO 8601 formatted timestamp in UTC
 * - dynamic_data: Real-time account data and performance metrics
 * - config_change_results: Results of configuration change requests (optional)
 * - symbols_change_results: Results of symbol change requests (optional)
 */
class CTMKR_HeartbeatManager : public CObject
{
private:
    ulong m_session_id;
    uint m_sequence;
    uint m_heartbeat_interval_seconds;
    uint m_max_heartbeat_interval;
    datetime m_last_heartbeat_time;
    CTMKR_Context* m_context;
    CTMKR_JAVal* m_pending_heartbeat_data;
    bool m_waiting_for_confirmation;
    
    string get_iso_timestamp();

public:
    CTMKR_HeartbeatManager(CTMKR_Context* context);
    ~CTMKR_HeartbeatManager();

    void set_session_id(ulong session_id);
    void request_immediate_heartbeat();
    void set_interval(uint interval);
    bool is_time_to_send();
    CTMKR_JAVal* build_heartbeat_payload();
    void process_heartbeat_response(const CTMKR_JAVal &response);
    bool handle_sequence_error(const CTMKR_JAVal &error_response);
    void reset_confirmation_state();
};

#include "CSDKContext.mqh"

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_HeartbeatManager::CTMKR_HeartbeatManager(CTMKR_Context* context)
{
    m_session_id = 0;
    m_sequence = 0;
    m_heartbeat_interval_seconds = 60;
    m_max_heartbeat_interval = 300;
    m_last_heartbeat_time = 0;
    m_context = context;
    m_pending_heartbeat_data = NULL;
    m_waiting_for_confirmation = false;
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_HeartbeatManager::~CTMKR_HeartbeatManager()
{
    if(CheckPointer(m_pending_heartbeat_data) == POINTER_DYNAMIC)
        delete m_pending_heartbeat_data;
}

//+------------------------------------------------------------------+
//| Set session ID                                                    |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::set_session_id(ulong session_id)
{
    m_session_id = session_id;
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Session ID set to: ", m_session_id);
}

//+------------------------------------------------------------------+
//| Force the next is_time_to_send() to return true immediately       |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::request_immediate_heartbeat()
{
    m_last_heartbeat_time = 0;
}

//+------------------------------------------------------------------+
//| Set heartbeat interval                                            |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::set_interval(uint interval)
{
    uint old_interval = m_heartbeat_interval_seconds;
    m_heartbeat_interval_seconds = MathMin(interval, m_max_heartbeat_interval);
    if(old_interval != m_heartbeat_interval_seconds)
    {
        if(SDKShouldLogDebug())
            Print("SDK Debug: HeartbeatManager - Interval changed from ", old_interval, 
                  " to ", m_heartbeat_interval_seconds, " seconds");
    }
}

//+------------------------------------------------------------------+
//| Check if it's time to send heartbeat                              |
//+------------------------------------------------------------------+
bool CTMKR_HeartbeatManager::is_time_to_send()
{
    // IMPORTANT: Use TimeLocal() instead of TimeCurrent()!
    // TimeCurrent() returns the last known server quote time, which does NOT
    // advance when the market is closed (weekends, holidays). This would cause
    // heartbeats to never be sent outside market hours.
    // TimeLocal() returns the local computer time which always advances.
    datetime current_time = TimeLocal();
    datetime next_heartbeat_time = m_last_heartbeat_time + m_heartbeat_interval_seconds;
    bool should_send = (current_time >= next_heartbeat_time);
    
    // Debug logging only when we're about to send
    if(should_send && SDKShouldLogDebug())
    {
        Print("SDK Debug: HeartbeatManager - Time to send heartbeat. ",
              "Last sent: ", (m_last_heartbeat_time == 0 ? "never" : TimeToString(m_last_heartbeat_time, TIME_DATE|TIME_SECONDS)),
              ", Interval: ", m_heartbeat_interval_seconds, "s",
              ", Sequence: ", m_sequence);
    }
    
    return should_send;
}

//+------------------------------------------------------------------+
//| Generate ISO 8601 timestamp                                       |
//+------------------------------------------------------------------+
string CTMKR_HeartbeatManager::get_iso_timestamp()
{
    datetime tmkr_current = TimeCurrent();
    // Renamed from `dt` to avoid shadowing vendor globals — MQL EAs commonly
    // declare `datetime dt = 0;` at file scope for per-bar timestamp tracking.
    MqlDateTime ts_parts;
    TimeToStruct(tmkr_current, ts_parts);

    return StringFormat("%04d-%02d-%02dT%02d:%02d:%02d.000Z",
                        ts_parts.year, ts_parts.mon, ts_parts.day,
                        ts_parts.hour, ts_parts.min, ts_parts.sec);
}

//+------------------------------------------------------------------+
//| Build heartbeat payload                                           |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_HeartbeatManager::build_heartbeat_payload()
{
    if(m_waiting_for_confirmation && CheckPointer(m_pending_heartbeat_data) != POINTER_INVALID)
    {
        if(SDKShouldLogDebug())
            Print("SDK Debug: HeartbeatManager - Reusing pending heartbeat data (waiting for confirmation)");
        return m_pending_heartbeat_data;
    }

    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Building new heartbeat payload for sequence ", m_sequence + 1);
    
    CTMKR_JAVal* payload = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(payload == NULL)
    {
        Print("SDK Error: HeartbeatManager - Failed to create payload object");
        return NULL;
    }

    CTMKR_JAVal* sequence_val = new CTMKR_JAVal();
    sequence_val.set_long(m_sequence + 1);
    payload.Add("sequence", sequence_val);
    
    CTMKR_JAVal* timestamp_val = new CTMKR_JAVal();
    timestamp_val.set_string(get_iso_timestamp());
    payload.Add("timestamp", timestamp_val);
    
    CTMKR_JAVal* dynamic_data = m_context.data_collector.get_dynamic_data();
    if(CheckPointer(dynamic_data) == POINTER_INVALID)
    {
        if(SDKShouldLogWarning())
            Print("SDK Warning: HeartbeatManager - Failed to get dynamic data");
    }
    payload.Add("dynamic_data", dynamic_data);
    
    // Config and symbol change results are only relevant for robots.
    // Indicators never receive or acknowledge change requests.
    if(m_context.is_robot())
    {
        CTMKR_JAVal* config_results = m_context.config_manager.get_pending_results();
        if(CheckPointer(config_results) != POINTER_INVALID)
        {
            if(SDKShouldLogDebug())
                Print("SDK Debug: HeartbeatManager - Including config change results");
            payload.Add("config_change_results", config_results);
        }

        CTMKR_JAVal* symbol_results = m_context.symbol_manager.get_pending_results();
        if(CheckPointer(symbol_results) != POINTER_INVALID)
        {
            if(SDKShouldLogDebug())
                Print("SDK Debug: HeartbeatManager - Including symbol change results");
            payload.Add("symbols_change_results", symbol_results);
        }
    }
        
    m_pending_heartbeat_data = payload;
    m_waiting_for_confirmation = true;

    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Payload built successfully");
    return payload;
}

//+------------------------------------------------------------------+
//| Process heartbeat response                                        |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::process_heartbeat_response(const CTMKR_JAVal &response)
{
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Processing heartbeat response");
    
    m_sequence++;
    // Use TimeLocal() to match is_time_to_send() - this ensures consistent timing
    // even when the market is closed and TimeCurrent() doesn't advance
    m_last_heartbeat_time = TimeLocal();
    m_waiting_for_confirmation = false;
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Sequence updated to ", m_sequence, 
              ", last heartbeat time: ", TimeToString(m_last_heartbeat_time, TIME_DATE|TIME_SECONDS));
    
    // Clear pending change results only for robots (indicators never have them)
    if(m_context.is_robot())
    {
        if(m_context.config_manager.is_enabled())
            m_context.config_manager.clear_pending_results();
        
        if(m_context.symbol_manager.is_enabled())
            m_context.symbol_manager.clear_pending_results();
    }
    
    if(CheckPointer(m_pending_heartbeat_data) == POINTER_DYNAMIC)
    {
        delete m_pending_heartbeat_data;
        m_pending_heartbeat_data = NULL;
    }

    // Termination request check applies to both robots and indicators
    // Server sends: { "status": "termination_requested", "termination_reason": "..." }
    CTMKR_JAVal* status_node = response["status"];
    if(CheckPointer(status_node) != POINTER_INVALID)
    {
        string tmkr_status = status_node.get_string();
        if(tmkr_status == "termination_requested")
        {
            string tmkr_reason = "Server requested termination";
            CTMKR_JAVal* reason_node = response["termination_reason"];
            if(CheckPointer(reason_node) != POINTER_INVALID)
            {
                tmkr_reason = reason_node.get_string();
            }
            
            string product_label = m_context.is_indicator() ? "Indicator" : "Expert Advisor";
            if(SDKShouldLogWarning())
                Print("SDK Warning: Server requested ", product_label, " session termination. Reason: ", tmkr_reason);
            
            // Fire termination event — the program should handle this
            CTMKR_JAVal event_json(TMKR_JA_OBJECT);
            CTMKR_JAVal* reason_val = new CTMKR_JAVal();
            reason_val.set_string(tmkr_reason);
            event_json.Add("reason", reason_val);
            
            string event_str = event_json.to_string();
            Fire_Termination_Requested_Event(0, event_str);
            
            // Also terminate the SDK session. A termination request is always a person's
            // act on the platform (its row needs a human actor), so the reason is
            // user_request and the server's words are the detail.
            if(SDKShouldLogInfo())
                Print("SDK Info: Initiating session termination...");
            m_context.terminate(TMKR_END_USER_REQUEST, tmkr_reason);
            
            return; // Don't process other fields if terminating
        }
    }

    CTMKR_JAVal* interval_node = response["heartbeat_interval_seconds"];
    if(CheckPointer(interval_node) != POINTER_INVALID && interval_node.get_type() == TMKR_JA_NUMBER)
    {
        uint new_interval = (uint)interval_node.get_long();
        if(SDKShouldLogDebug())
            Print("SDK Debug: HeartbeatManager - Server requested interval: ", new_interval, " seconds");
        set_interval(new_interval);
    }
    
    // Config and symbol change requests from server are only processed for robots
    if(m_context.is_robot())
    {
        CTMKR_JAVal* config_change_node = response["robot_config_change_request"];
        if(CheckPointer(config_change_node) != POINTER_INVALID)
        {
            if(SDKShouldLogDebug())
                Print("SDK Debug: HeartbeatManager - Processing config change request from server");
            m_context.config_manager.process_change_request(config_change_node);
        }
        
        CTMKR_JAVal* symbol_change_node = response["session_symbols_change_request"];
        if(CheckPointer(symbol_change_node) != POINTER_INVALID)
        {
            if(SDKShouldLogDebug())
                Print("SDK Debug: HeartbeatManager - Processing symbol change request from server");
            m_context.symbol_manager.process_change_request(symbol_change_node);
        }
    }
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Response processed successfully");
}

//+------------------------------------------------------------------+
//| Handle sequence error (409 response) - sync with server           |
//+------------------------------------------------------------------+
bool CTMKR_HeartbeatManager::handle_sequence_error(const CTMKR_JAVal &error_response)
{
    // Extract expected sequence from error context
    // Server returns: { "context": { "expected_sequence": N } }
    CTMKR_JAVal* context_node = error_response["context"];
    if(CheckPointer(context_node) == POINTER_INVALID)
    {
        if(SDKShouldLogWarning())
            Print("SDK Warning: HeartbeatManager - No context in sequence error response");
        return false;
    }
    
    CTMKR_JAVal* expected_node = context_node["expected_sequence"];
    if(CheckPointer(expected_node) == POINTER_INVALID)
    {
        // Try current_sequence as fallback
        CTMKR_JAVal* current_node = context_node["current_sequence"];
        if(CheckPointer(current_node) == POINTER_INVALID)
        {
            if(SDKShouldLogWarning())
                Print("SDK Warning: HeartbeatManager - No sequence info in error response");
            return false;
        }
        
        // Server has current_sequence, we need to send current_sequence + 1
        // So our m_sequence should be set to current_sequence (we send m_sequence + 1)
        uint server_current = (uint)current_node.get_long();
        m_sequence = server_current;
        if(SDKShouldLogInfo())
            Print("SDK Info: HeartbeatManager - Synced sequence from current_sequence. Server has: ", 
                  server_current, ", next will send: ", m_sequence + 1);
    }
    else
    {
        // expected_sequence is what server wants, so m_sequence = expected - 1
        uint expected = (uint)expected_node.get_long();
        m_sequence = expected - 1;
        if(SDKShouldLogInfo())
            Print("SDK Info: HeartbeatManager - Synced sequence from expected_sequence. Expected: ", 
                  expected, ", m_sequence set to: ", m_sequence);
    }
    
    // Keep the waiting heartbeat and give it the sequence the server expects. It may carry
    // config or symbol change results: deleting it deleted them too, so the server, still
    // waiting for them, sent the change again and the robot made it twice (sdk-mql5-lib #38).
    if(m_waiting_for_confirmation && CheckPointer(m_pending_heartbeat_data) != POINTER_INVALID)
    {
        CTMKR_JAVal* tmkr_sequence_node = m_pending_heartbeat_data["sequence"];
        if(CheckPointer(tmkr_sequence_node) != POINTER_INVALID)
            tmkr_sequence_node.set_long(m_sequence + 1);
    }

    return true;
}

//+------------------------------------------------------------------+
//| Reset confirmation state to allow new heartbeat                   |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::reset_confirmation_state()
{
    m_waiting_for_confirmation = false;
    
    if(CheckPointer(m_pending_heartbeat_data) == POINTER_DYNAMIC)
    {
        delete m_pending_heartbeat_data;
        m_pending_heartbeat_data = NULL;
    }
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Confirmation state reset");
}

#endif
//+------------------------------------------------------------------+

