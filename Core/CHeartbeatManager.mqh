//+------------------------------------------------------------------+
//|                                             CHeartbeatManager.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CHEARTBEAT_MANAGER_MQH
#define TMKR_CHEARTBEAT_MANAGER_MQH

#include <Object.mqh>
#include "../Services/Json.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../Utils/CSDKUserErrors.mqh"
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
 * - deals, positions: The robot's new deals and its open positions (only while the server asks)
 *
 * ## Trade report (v1.6.0)
 * Off until the server asks. Every 200 answer, to /robot/start and to a heartbeat, sets the switch
 * (also the one that ends the session): `telemetry: { "deals": true }` turns the report
 * on; false, absent or anything else turns it off, and then nothing extra is read or sent. While it
 * is on, a robot's heartbeat carries both arrays. The deals are the lowest tickets not stored yet, at
 * most TMKR_MAX_DEALS_PER_HEARTBEAT, so one that is not acknowledged by its ticket goes out again.
 * Apart from the two arrays a robot sends exactly what it sends with the report off, also when
 * heartbeats fail: see pause_trade_report(). The deals that no heartbeat brings any more go with
 * /robot/end, when the server says that it takes them there: see add_last_deals().
 *
 * ## A heartbeat that fails
 * Every try counts for the pace, whatever becomes of it: the next one goes out one interval later.
 * The one exception: a heartbeat that is refused for its sequence number (HTTP 409) goes out again at
 * once with the number the server expects, once in a row. Only an HTTP 200 is a success. When none has
 * come for the allowed number of intervals, counted from the first try that failed, the connection is
 * lost and the session ends: see process_failure().
 */
class CTMKR_HeartbeatManager : public CObject
{
private:
    ulong m_session_id;
    uint m_sequence;
    uint m_heartbeat_interval_seconds;
    uint m_max_heartbeat_interval;
    bool m_due_now;                   // the next try is due at once
    uint m_last_try;                  // GetTickCount() at the last one: the next is due an interval later
    uint m_failed_tries;              // tries in a row without a success
    uint m_failing_since;             // GetTickCount() at the first of them
    bool m_corrected;                 // the last of them got the sequence number the server expects
    CTMKR_Context* m_context;
    CTMKR_JAVal* m_pending_heartbeat_data;
    bool m_waiting_for_confirmation;

    bool m_report_trades;    // the last answer asked for this robot's trades
    bool m_deals_at_end;     // and said that the server takes the last ones with /robot/end
    long m_stored_deals[];   // the deal tickets the server has acknowledged, ascending
    long m_sent_deals[];     // the deal tickets in the pending heartbeat, ascending
    datetime m_deals_since;  // the session's start in trade server time; 0 until the first trade report
    uint m_started_tick;     // GetTickCount() at the same moment
    
    string get_iso_timestamp();
    bool can_report_trades();
    void add_deals(CTMKR_JAVal* tmkr_payload, long &tmkr_sent[], bool tmkr_even_none);
    void add_trades(CTMKR_JAVal* tmkr_payload);

public:
    CTMKR_HeartbeatManager(CTMKR_Context* context);
    ~CTMKR_HeartbeatManager();

    void set_session_id(ulong session_id);
    void request_immediate_heartbeat();
    void set_interval(uint interval);
    bool is_time_to_send();
    void note_try();
    void process_failure(int tmkr_http_code, bool tmkr_corrected);
    CTMKR_JAVal* build_heartbeat_payload();
    void process_heartbeat_response(const CTMKR_JAVal &response);
    void read_telemetry(const CTMKR_JAVal &tmkr_answer);
    bool handle_sequence_error(const CTMKR_JAVal &error_response);
    void reset_confirmation_state();
    bool pause_trade_report();
    void add_last_deals(CTMKR_JAVal* tmkr_payload);
    void drop_last_deals();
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
    m_due_now = true;
    m_last_try = 0;
    m_failed_tries = 0;
    m_failing_since = 0;
    m_corrected = false;
    m_context = context;
    m_pending_heartbeat_data = NULL;
    m_waiting_for_confirmation = false;
    m_report_trades = false;
    m_deals_at_end = false;
    m_deals_since = 0;
    m_started_tick = 0;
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
    m_deals_since = 0;
    m_started_tick = GetTickCount();
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Session ID set to: ", m_session_id);
}

//+------------------------------------------------------------------+
//| Force the next is_time_to_send() to return true immediately       |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::request_immediate_heartbeat()
{
    m_due_now = true;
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
    // The tick counter goes on while the market is closed, and whatever the computer's clock is set to.
    uint tmkr_since = TMR_SecondsSince(m_last_try);
    bool should_send = (m_due_now || tmkr_since >= m_heartbeat_interval_seconds);
    
    // Debug logging only when we're about to send
    if(should_send && SDKShouldLogDebug())
    {
        Print("SDK Debug: HeartbeatManager - Time to send heartbeat. ",
              (m_due_now ? "Due at once" : "Last try: " + IntegerToString(tmkr_since) + "s ago"),
              ", Interval: ", m_heartbeat_interval_seconds, "s",
              ", Sequence: ", m_sequence);
    }
    
    return should_send;
}

//+------------------------------------------------------------------+
//| A heartbeat goes out now. Whatever becomes of it, the next one is |
//| due one interval later.                                           |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::note_try()
{
    m_due_now = false;
    m_last_try = GetTickCount();
}

//+------------------------------------------------------------------+
//| It got no answer (code -1), or one that is not a success. Once    |
//| none has succeeded for the allowed time the connection is lost,   |
//| and the session ends. One failure alone never ends it, so a       |
//| server that refuses the trades in a heartbeat cannot cost the     |
//| robot its session: the next one goes without them.                |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::process_failure(int tmkr_http_code, bool tmkr_corrected)
{
    if(m_failed_tries == 0) m_failing_since = m_last_try;
    m_failed_tries++;

    bool tmkr_again_now = tmkr_corrected && !m_corrected;
    m_corrected = tmkr_corrected;
    if(tmkr_again_now)
    {
        request_immediate_heartbeat();
        return;
    }

    // GetTickCount() starts again after 49.7 days: the difference holds.
    uint tmkr_failing = (GetTickCount() - m_failing_since) / 1000;
    uint tmkr_intervals = (uint)m_context.get_max_heartbeat_failure_intervals();
    ulong tmkr_allowed = (ulong)tmkr_intervals * m_heartbeat_interval_seconds;

    // The timer fires once a second, so the last try can come a second early. The tries count too:
    // a computer that slept between two of them has not had that time to find its connection again.
    if(m_failed_tries > tmkr_intervals && (ulong)tmkr_failing + 1 >= tmkr_allowed)
    {
        // The server refuses a heartbeat whose token has run out: what kept the token from being renewed is
        // the reason then.
        string tmkr_tried = "no heartbeat has succeeded " + TMKRTriedText(tmkr_failing, m_failed_tries, tmkr_http_code);
        string tmkr_trouble = m_context.session_manager.get_refresh_trouble();
        if(tmkr_trouble != "") tmkr_tried += " " + tmkr_trouble;
        m_context.connection_lost(tmkr_tried);
        return;
    }

    string tmkr_code = GetCodeForHTTPStatus(tmkr_http_code);
    if(tmkr_http_code == 403) tmkr_code = TMKR_ERR_2004;        // the session's token, not the licence key
    else if(tmkr_http_code == 409) tmkr_code = TMKR_ERR_4001;   // the sequence number
    TMKRErrorCoded(tmkr_code, "Heartbeat failed with HTTP code " + IntegerToString(tmkr_http_code) +
                   ". The next try is " + IntegerToString(m_heartbeat_interval_seconds) +
                   " seconds after this one. The product leaves the chart after " + IntegerToString((long)tmkr_allowed) +
                   " seconds without a success (" + IntegerToString(tmkr_failing) + " so far).");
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

        if(m_report_trades) add_trades(payload);
    }
        
    m_pending_heartbeat_data = payload;
    m_waiting_for_confirmation = true;

    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Payload built successfully");
    return payload;
}

//+------------------------------------------------------------------+
//| A robot whose magic number is 0 reports nothing: its trades       |
//| cannot be told from the customer's. Neither does one whose        |
//| terminal has had no quote yet: there is no trade server time      |
//| then, and an empty list would say all is closed.                  |
//+------------------------------------------------------------------+
bool CTMKR_HeartbeatManager::can_report_trades()
{
    datetime tmkr_now = TimeCurrent();
    if(m_context.session_manager.get_magic_number() == 0 || tmkr_now < TMKR_FIRST_SERVER_TIME) return false;

    if(m_deals_since == 0)
    {
        m_deals_since = m_context.session_manager.get_session_started_at();
        // Started before the first quote: this session is as old as the tick counter says.
        if(m_deals_since < TMKR_FIRST_SERVER_TIME) m_deals_since = tmkr_now - TMR_SecondsSince(m_started_tick);
    }
    return true;
}

//+------------------------------------------------------------------+
//| Add the deals the server has not stored yet, the lowest tickets   |
//| first. tmkr_sent receives their tickets.                          |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::add_deals(CTMKR_JAVal* tmkr_payload, long &tmkr_sent[], bool tmkr_even_none)
{
    CTMKR_JAVal* tmkr_deals = m_context.data_collector.collect_new_deals(
        m_context.session_manager.get_magic_number(), m_deals_since, m_stored_deals,
        TMKR_MAX_DEALS_PER_HEARTBEAT, tmkr_sent);
    if(CheckPointer(tmkr_deals) == POINTER_INVALID) return;
    if(tmkr_even_none || ArraySize(tmkr_sent) > 0) tmkr_payload.Add("deals", tmkr_deals);
    else delete tmkr_deals;
}

//+------------------------------------------------------------------+
//| Add the robot's new deals and its open positions to a heartbeat.  |
//| An empty array says there are none.                               |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::add_trades(CTMKR_JAVal* tmkr_payload)
{
    if(!can_report_trades()) return;
    add_deals(tmkr_payload, m_sent_deals, true);

    CTMKR_JAVal* tmkr_positions = m_context.data_collector.collect_open_positions(
        m_context.session_manager.get_magic_number(), TMKR_MAX_POSITIONS_PER_HEARTBEAT);
    if(CheckPointer(tmkr_positions) != POINTER_INVALID) tmkr_payload.Add("positions", tmkr_positions);
}

//+------------------------------------------------------------------+
//| Process heartbeat response                                        |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::process_heartbeat_response(const CTMKR_JAVal &response)
{
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Processing heartbeat response");
    
    m_sequence++;
    m_failed_tries = 0;
    m_corrected = false;
    m_waiting_for_confirmation = false;
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Sequence updated to ", m_sequence);
    
    // Clear pending change results only for robots (indicators never have them)
    if(m_context.is_robot())
    {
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
            if(m_context.is_robot()) read_telemetry(response);   // the last answer decides what the end carries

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
            TMKRFireTerminationRequestedEvent(0, event_str);
            
            // Also terminate the SDK session. A termination request is always a person's
            // act on the platform (its row needs a human actor), so the reason is
            // user_request and the server's words are the detail.
            if(SDKShouldLogInfo())
                Print("SDK Info: Initiating session termination...");
            m_context.terminate(TMKR_END_USER_REQUEST, tmkr_reason, TMKR_ERR_6001);
            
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

        read_telemetry(response);
    }
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Response processed successfully");
}

//+------------------------------------------------------------------+
//| Read `telemetry` in a 200 answer to /robot/start or a heartbeat:  |
//| does the server want this robot's trades, and which of the deals  |
//| just sent does it hold? The acknowledged ticket covers the sent   |
//| deals up to it and no other, so an answer never skips a deal that |
//| this session has not sent. A JSON number is exact only below 2^53:|
//| a larger one could name a deal the server does not hold.          |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::read_telemetry(const CTMKR_JAVal &tmkr_answer)
{
    bool tmkr_report = false;
    bool tmkr_at_end = false;
    long tmkr_acknowledged = 0;
    CTMKR_JAVal* tmkr_telemetry = tmkr_answer["telemetry"];
    if(CheckPointer(tmkr_telemetry) != POINTER_INVALID)
    {
        CTMKR_JAVal* tmkr_switch = tmkr_telemetry["deals"];
        if(CheckPointer(tmkr_switch) != POINTER_INVALID && tmkr_switch.get_type() == TMKR_JA_BOOL)
            tmkr_report = tmkr_switch.get_bool();

        tmkr_switch = tmkr_telemetry["deals_at_end"];
        if(CheckPointer(tmkr_switch) != POINTER_INVALID && tmkr_switch.get_type() == TMKR_JA_BOOL)
            tmkr_at_end = tmkr_switch.get_bool();

        CTMKR_JAVal* tmkr_ticket = tmkr_telemetry["acknowledged_ticket"];
        if(CheckPointer(tmkr_ticket) != POINTER_INVALID)
        {
            if(tmkr_ticket.get_type() != TMKR_JA_NUMBER) tmkr_acknowledged = StringToInteger(tmkr_ticket.get_string());
            else if(tmkr_ticket.get_double() < 9007199254740992.0) tmkr_acknowledged = tmkr_ticket.get_long();
        }
    }

    int tmkr_stored = ArraySize(m_stored_deals);
    for(int tmkr_i = 0; tmkr_i < ArraySize(m_sent_deals); tmkr_i++)
    {
        if(m_sent_deals[tmkr_i] > tmkr_acknowledged) break;
        ArrayResize(m_stored_deals, tmkr_stored + 1, 256);
        m_stored_deals[tmkr_stored] = m_sent_deals[tmkr_i];
        tmkr_stored++;
    }
    if(tmkr_stored > 0) ArraySort(m_stored_deals);
    ArrayResize(m_sent_deals, 0);

    if(tmkr_report != m_report_trades && SDKShouldLogInfo())
        Print("SDK Info: Trade report turned ", (tmkr_report ? "on" : "off"), " by the server");
    m_report_trades = tmkr_report;
    m_deals_at_end = tmkr_report && tmkr_at_end;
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
    ArrayResize(m_sent_deals, 0);   // not acknowledged: the next trade report sends them again
    
    if(SDKShouldLogDebug())
        Print("SDK Debug: HeartbeatManager - Confirmation state reset");
}

//+------------------------------------------------------------------+
//| A heartbeat failed. If it carried trades, take them out of it and |
//| return true: the next one goes without them, until an answer asks |
//| for them again. A server that refuses the trades must not cost    |
//| the robot its session, which ends after a few failures in a row.  |
//| All else in the pending heartbeat stays, or the results of a      |
//| change request would be lost and the change made a second time.   |
//+------------------------------------------------------------------+
bool CTMKR_HeartbeatManager::pause_trade_report()
{
    if(CheckPointer(m_pending_heartbeat_data) == POINTER_INVALID) return false;
    bool tmkr_had_trades = m_pending_heartbeat_data.Remove("deals");
    if(m_pending_heartbeat_data.Remove("positions")) tmkr_had_trades = true;
    if(!tmkr_had_trades) return false;

    m_report_trades = false;
    ArrayResize(m_sent_deals, 0);   // not acknowledged: the next trade report sends them again
    return true;
}

//+------------------------------------------------------------------+
//| The session ends. The deals that the server has not stored go     |
//| with the end when its last answer said that it takes them there:  |
//| `telemetry: { "deals": true, "deals_at_end": true }`. Nothing is  |
//| added when there are none. A heartbeat that failed does not stop  |
//| them, as it stops the report: only an answer of the server does.  |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::add_last_deals(CTMKR_JAVal* tmkr_payload)
{
    if(!m_deals_at_end || !can_report_trades()) return;
    long tmkr_sent[];
    add_deals(tmkr_payload, tmkr_sent, false);
}

//+------------------------------------------------------------------+
//| The server refused an end. It may be for the deals, and the       |
//| session has to end all the same: the next try goes without them.  |
//+------------------------------------------------------------------+
void CTMKR_HeartbeatManager::drop_last_deals() { m_deals_at_end = false; }

#endif
//+------------------------------------------------------------------+

