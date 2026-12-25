//+------------------------------------------------------------------+
//|                                                  CSDKContext.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef CSDK_CONTEXT_MQH
#define CSDK_CONTEXT_MQH

#include <Object.mqh>
#include "CSDKOptions.mqh"
#include "CSDKConstants.mqh"
#include "CSessionManager.mqh"
#include "CHeartbeatManager.mqh"
#include "CTokenManager.mqh"
#include "CConfigurationManager.mqh"
#include "CSymbolManager.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../Utils/CSDKSealedFile.mqh"
#include "../Services/CHttpService.mqh"
#include "../Services/CDataCollectorService.mqh"
#include "../Interfaces/IRobotConfig.mqh"
#include "../Utils/CSDK_Events.mqh"

/**
 * @class CSDKContext
 * @brief A service container for managing the lifecycle and dependencies of all SDK components.
 *
 * When product_type is PRODUCT_TYPE_INDICATOR:
 * - magic_number is ignored (pass 0)
 * - config may be NULL; config_manager and symbol_manager are disabled
 * - Session start payload omits magic_number, robot_config, and session_symbols
 * - Heartbeat payload omits config/symbol change results
 */
class CTMKR_Context : public CObject
{
private:
    CTMKR_Options* m_options;

public:
    CTMKR_SessionManager*       session_manager;
    CTMKR_HeartbeatManager*     heartbeat_manager;
    CTMKR_TokenManager*         token_manager;
    CTMKR_ConfigurationManager* config_manager;
    CTMKR_SymbolManager*        symbol_manager;
    CTMKR_HttpService*          http_service;
    CTMKR_DataCollectorService* data_collector;
    ITMKR_RobotConfig*          robot_config;

public:
    CTMKR_Context(string api_key, string robot_version_uuid, long magic_number, ITMKR_RobotConfig* config,
                ENUM_TMKR_PRODUCT_TYPE product_type = PRODUCT_TYPE_ROBOT);
    ~CTMKR_Context();

    bool start();
    bool try_restore_session();
    void save_session_state();
    void clear_session_state();
    void take_over_old_files();
    void write_kill_file();
    bool check_kill_file() const;
    void clear_kill_file();
    void on_timer();
    void terminate(ENUM_TMKR_END_REASON tmkr_reason, string tmkr_detail);
    void terminate(string tmkr_reason);   // SDK <= 1.4.4's form, kept for vendor code
    
    void set_token_refresh_threshold_seconds(int seconds);
    int  get_token_refresh_threshold_seconds() const;
    
    void set_enable_config_change_requests(bool enable);
    bool is_config_change_requests_enabled() const;
    
    void set_enable_symbol_change_requests(bool enable);
    bool is_symbol_change_requests_enabled() const;

    void set_symbol_gate(ITMKR_SymbolGate* tmkr_gate);
    
    void set_max_heartbeat_failure_intervals(int intervals);
    int  get_max_heartbeat_failure_intervals() const;
    
    CTMKR_Options* get_options() const;
    void print_configuration() const;
    
    bool is_indicator() const;
    bool is_robot() const;
    ENUM_TMKR_PRODUCT_TYPE get_product_type() const;

private:
    string get_api_key() const;
    string get_state_filename() const;
    string get_kill_filename() const;
    bool   has_ended(long tmkr_expiration_ts) const;
    int   m_consecutive_heartbeat_failures;
};

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_Context::CTMKR_Context(string api_key, string robot_version_uuid, long magic_number, ITMKR_RobotConfig* config,
                         ENUM_TMKR_PRODUCT_TYPE product_type)
{
    m_options             = NULL;
    session_manager       = NULL;
    heartbeat_manager     = NULL;
    token_manager         = NULL;
    config_manager        = NULL;
    symbol_manager        = NULL;
    http_service          = NULL;
    data_collector        = NULL;
    robot_config          = NULL;

    m_consecutive_heartbeat_failures = 0;

    if(SDKShouldLogInfo()) Print("SDK Info: TheMarketRobo SDK v", TMKR_SDK_VERSION);
    if(SDKShouldLogInfo()) Print("SDK Info: API Base URL = ", TMKR_API_BASE_URL);
    if(SDKShouldLogInfo()) Print("SDK Info: Product type = ", (product_type == PRODUCT_TYPE_INDICATOR) ? "INDICATOR" : "ROBOT");

    robot_config = config;
    
    m_options = new CTMKR_Options();
    if(CheckPointer(m_options) == POINTER_INVALID) { Print("SDK Error: Failed to create CSDKOptions"); return; }
    
    // Apply product type — this also enforces indicator restrictions on config/symbol toggles
    m_options.set_product_type(product_type);

    http_service = new CTMKR_HttpService(product_type);
    if(CheckPointer(http_service) == POINTER_INVALID) { Print("SDK Error: Failed to create CHttpService"); return; }

    data_collector = new CTMKR_DataCollectorService();
    if(CheckPointer(data_collector) == POINTER_INVALID) { Print("SDK Error: Failed to create CDataCollectorService"); return; }

    token_manager = new CTMKR_TokenManager();
    if(CheckPointer(token_manager) == POINTER_INVALID) { Print("SDK Error: Failed to create CTokenManager"); return; }

    // For indicators, robot_config is NULL — config_manager is created but permanently disabled.
    config_manager = new CTMKR_ConfigurationManager(robot_config);
    if(CheckPointer(config_manager) == POINTER_INVALID) { Print("SDK Error: Failed to create CConfigurationManager"); return; }
    if(product_type == PRODUCT_TYPE_INDICATOR)
        config_manager.set_enabled(false);

    symbol_manager = new CTMKR_SymbolManager();
    if(CheckPointer(symbol_manager) == POINTER_INVALID) { Print("SDK Error: Failed to create CSymbolManager"); return; }
    if(product_type == PRODUCT_TYPE_INDICATOR)
        symbol_manager.set_enabled(false);
    
    session_manager = new CTMKR_SessionManager(api_key, robot_version_uuid, magic_number, GetPointer(this));
    if(CheckPointer(session_manager) == POINTER_INVALID) { Print("SDK Error: Failed to create CSessionManager"); return; }

    heartbeat_manager = new CTMKR_HeartbeatManager(GetPointer(this));
    if(CheckPointer(heartbeat_manager) == POINTER_INVALID) { Print("SDK Error: Failed to create CHeartbeatManager"); return; }
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_Context::~CTMKR_Context()
{
    if(CheckPointer(heartbeat_manager) == POINTER_DYNAMIC) delete heartbeat_manager;
    if(CheckPointer(session_manager) == POINTER_DYNAMIC) delete session_manager;
    if(CheckPointer(symbol_manager) == POINTER_DYNAMIC) delete symbol_manager;
    if(CheckPointer(config_manager) == POINTER_DYNAMIC) delete config_manager;
    if(CheckPointer(token_manager) == POINTER_DYNAMIC) delete token_manager;
    if(CheckPointer(data_collector) == POINTER_DYNAMIC) delete data_collector;
    if(CheckPointer(http_service) == POINTER_DYNAMIC) delete http_service;
    if(CheckPointer(m_options) == POINTER_DYNAMIC) delete m_options;
}

//+------------------------------------------------------------------+
//| Start session                                                     |
//+------------------------------------------------------------------+
bool CTMKR_Context::start()
{
    if(CheckPointer(session_manager) == POINTER_INVALID) return false;
    return session_manager.start_session();
}

//+------------------------------------------------------------------+
//| The licence key the product was given                             |
//+------------------------------------------------------------------+
string CTMKR_Context::get_api_key() const
{
    if(CheckPointer(session_manager) == POINTER_INVALID) return "";
    return session_manager.get_api_key();
}

//+------------------------------------------------------------------+
//| Build the state filename unique to this chart + API key           |
//+------------------------------------------------------------------+
string CTMKR_Context::get_state_filename() const
{
    return "TMR_state_" + IntegerToString(ChartID()) + "_" + TMKRFileId(get_api_key()) + ".dat";
}

//+------------------------------------------------------------------+
//| Has a saved token ended? 0: its end is not known.                 |
//+------------------------------------------------------------------+
bool CTMKR_Context::has_ended(long tmkr_expiration_ts) const
{
    return tmkr_expiration_ts > 0 && (long)TimeLocal() >= tmkr_expiration_ts;
}

//+------------------------------------------------------------------+
//| Save session state to file for resumption after non-destructive   |
//| deinit (chart change, parameter change, recompile, etc.). Only    |
//| the same API key opens the file (Utils/CSDKSealedFile.mqh).       |
//+------------------------------------------------------------------+
void CTMKR_Context::save_session_state()
{
    if(CheckPointer(session_manager) == POINTER_INVALID || !session_manager.is_session_active())
        return;

    ulong sid = session_manager.get_session_id();

    // Format: session_id|expires_in|expiration_ts|jwt (jwt last because it contains no '|')
    string tmkr_line = IntegerToString(sid) + "|"
                + IntegerToString(token_manager.get_expires_in()) + "|"
                + IntegerToString(token_manager.get_expiration_timestamp()) + "|"
                + token_manager.get_token();
    if(!TMKRSealedWrite(get_state_filename(), get_api_key(), tmkr_line))
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Could not save session state; the next load starts a new session.");
        return;
    }

    if(SDKShouldLogInfo()) Print("SDK Info: Session state saved for resumption (session ", sid, ").");
}

//+------------------------------------------------------------------+
//| Try to restore a previously saved session. Returns true if the    |
//| session was successfully resumed (no /robot/start needed).        |
//+------------------------------------------------------------------+
bool CTMKR_Context::try_restore_session()
{
    string fname = get_state_filename();

    if(!FileIsExist(fname))
        return false;

    string tmkr_line = TMKRSealedRead(fname, get_api_key());
    FileDelete(fname);

    // Parse: session_id|expires_in|expiration_ts|jwt
    string parts[];
    if(StringSplit(tmkr_line, '|', parts) < 4)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Saved session could not be read — starting fresh session.");
        return false;
    }

    ulong  saved_sid     = (ulong)StringToInteger(parts[0]);
    int    saved_exp_in  = (int)StringToInteger(parts[1]);
    long   saved_exp_ts  = (long)StringToInteger(parts[2]);
    string saved_jwt     = parts[3];

    // Check token expiry — if already expired, start fresh
    if(has_ended(saved_exp_ts))
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Saved session token expired — starting fresh session.");
        return false;
    }

    // Restore token and resume session
    token_manager.restore_token(saved_jwt, saved_exp_in);
    if(!token_manager.is_token_set())
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Saved token could not be decoded — starting fresh session.");
        return false;
    }

    session_manager.resume_session(saved_sid);
    if(SDKShouldLogInfo()) Print("SDK Info: Session resumed after chart reinit (session ", saved_sid, ").");
    return true;
}

//+------------------------------------------------------------------+
//| Delete saved session state file (destructive deinit)              |
//+------------------------------------------------------------------+
void CTMKR_Context::clear_session_state()
{
    string fname = get_state_filename();
    if(FileIsExist(fname))
        FileDelete(fname);
}

//+------------------------------------------------------------------+
//| Build the kill filename (same pattern as session state file)       |
//+------------------------------------------------------------------+
string CTMKR_Context::get_kill_filename() const
{
    return "TMR_killed_" + IntegerToString(ChartID()) + "_" + TMKRFileId(get_api_key()) + ".dat";
}

//+------------------------------------------------------------------+
//| Write a persistent kill file — blocks indicator restart after      |
//| timeframe change. Deleted only on destructive deinit (user removes |
//| indicator from chart) to allow a fresh session later.              |
//+------------------------------------------------------------------+
void CTMKR_Context::write_kill_file()
{
    string fname = get_kill_filename();
    int handle = FileOpen(fname, FILE_WRITE | FILE_TXT | FILE_ANSI);
    if(handle != INVALID_HANDLE)
    {
        FileWriteString(handle, "KILLED:" + TimeToString(TimeLocal()));
        FileClose(handle);
        if(SDKShouldLogInfo()) Print("SDK Security: Kill file written — indicator blocked from restart.");
    }
}

//+------------------------------------------------------------------+
//| Check if a kill file exists (indicator was previously terminated)  |
//+------------------------------------------------------------------+
bool CTMKR_Context::check_kill_file() const
{
    return FileIsExist(get_kill_filename());
}

//+------------------------------------------------------------------+
//| Delete the kill file (destructive deinit — allow fresh start)      |
//+------------------------------------------------------------------+
void CTMKR_Context::clear_kill_file()
{
    string fname = get_kill_filename();
    if(FileIsExist(fname))
    {
        FileDelete(fname);
        if(SDKShouldLogInfo()) Print("SDK Info: Kill file cleared — fresh session allowed.");
    }
}

//+------------------------------------------------------------------+
//| Take over the files of a build with SDK 1.6.1 or older. It named  |
//| both of them in another way, and kept a session as one line:      |
//| session_id|expires_in|expiration_ts|api_key|jwt                   |
//| This product's files on this chart get their new form. A session  |
//| that has ended is removed, whoever left it. Any other file stays  |
//| as it is, for the product that still uses it.                     |
//+------------------------------------------------------------------+
void CTMKR_Context::take_over_old_files()
{
    string tmkr_mine = "_" + IntegerToString(ChartID()) + "_" + StringSubstr(get_api_key(), 0, 8) + ".dat";

    if(FileIsExist("TMR_killed" + tmkr_mine))
    {
        write_kill_file();
        FileDelete("TMR_killed" + tmkr_mine);
    }

    string tmkr_names[];
    string tmkr_name = "";
    long tmkr_search = FileFindFirst("TMR_session_*", tmkr_name);
    if(tmkr_search == INVALID_HANDLE)
        return;
    do
    {
        ArrayResize(tmkr_names, ArraySize(tmkr_names) + 1);
        tmkr_names[ArraySize(tmkr_names) - 1] = tmkr_name;
    }
    while(FileFindNext(tmkr_search, tmkr_name));
    FileFindClose(tmkr_search);

    for(int tmkr_i = 0; tmkr_i < ArraySize(tmkr_names); tmkr_i++)
    {
        int tmkr_handle = FileOpen(tmkr_names[tmkr_i], FILE_READ | FILE_TXT | FILE_ANSI);
        if(tmkr_handle == INVALID_HANDLE)
            continue;
        string tmkr_parts[];
        int tmkr_count = StringSplit(FileReadString(tmkr_handle), '|', tmkr_parts);
        FileClose(tmkr_handle);

        bool tmkr_is_mine = (tmkr_names[tmkr_i] == "TMR_session" + tmkr_mine);
        bool tmkr_is_over = (tmkr_count == 5 && has_ended((long)StringToInteger(tmkr_parts[2])));
        if(tmkr_is_mine && tmkr_count == 5 && tmkr_parts[3] == get_api_key())
            TMKRSealedWrite(get_state_filename(), get_api_key(),
                            tmkr_parts[0] + "|" + tmkr_parts[1] + "|" + tmkr_parts[2] + "|" + tmkr_parts[4]);
        if(tmkr_is_mine || tmkr_is_over)
            TMKRFileWipe(tmkr_names[tmkr_i]);
    }
}

//+------------------------------------------------------------------+
//| On timer                                                          |
//+------------------------------------------------------------------+
void CTMKR_Context::on_timer()
{
    // Check if session manager is valid
    if(CheckPointer(session_manager) == POINTER_INVALID)
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: on_timer() - Session manager is INVALID, skipping");
        return;
    }
    
    // Check if session is active
    if(!session_manager.is_session_active())
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: on_timer() - Session is NOT ACTIVE, skipping heartbeat");
        return;
    }

    // A session started before the terminal's first quote gets its server start time at that quote.
    session_manager.settle_start_time();

    // Check if token needs refresh
    if(token_manager.should_refresh_token())
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: Token refresh required, refreshing...");
        session_manager.refresh_token();
    }
    
    // Check heartbeat manager validity
    if(CheckPointer(heartbeat_manager) == POINTER_INVALID)
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: on_timer() - Heartbeat manager is INVALID");
        return;
    }
    
    // Check if it's time to send heartbeat
    if(!heartbeat_manager.is_time_to_send())
    {
        // Only log occasionally to avoid spam (every 30 seconds)
        // Use TimeLocal() instead of TimeCurrent() because TimeCurrent() doesn't
        // advance when the market is closed (weekends/holidays)
        static datetime last_waiting_log = 0;
        if(TimeLocal() - last_waiting_log >= 30)
        {
            if(SDKShouldLogDebug()) Print("SDK Debug: Waiting for heartbeat interval...");
            last_waiting_log = TimeLocal();
        }
        return;
    }
    
    // Build heartbeat payload
    if(SDKShouldLogDebug()) Print("SDK Debug: Building heartbeat payload...");
    CTMKR_JAVal* payload = heartbeat_manager.build_heartbeat_payload();
    if(CheckPointer(payload) == POINTER_INVALID)
    {
        Print("SDK Error: Failed to build heartbeat payload");
        return;
    }
    
    // Send heartbeat
    string payload_str = payload.to_string();
    if(SDKShouldLogDebug()) Print("SDK Debug: Sending heartbeat request...");
    CTMKR_HttpResponse* response = http_service.post("/robot/heartbeat", token_manager.get_token(), payload_str);

    if(CheckPointer(response) == POINTER_INVALID)
    {
        Print("SDK Error: Heartbeat request failed - NULL response");
        bool tmkr_had_trades = heartbeat_manager.pause_trade_report();
        m_consecutive_heartbeat_failures++;
        if(!tmkr_had_trades && m_consecutive_heartbeat_failures >= m_options.get_max_heartbeat_failure_intervals())
        {
            TMKRErrorCoded(TMKR_ERR_4002,
                  "Connection lost — " + IntegerToString(m_consecutive_heartbeat_failures) +
                  " consecutive heartbeat failures (max " +
                  IntegerToString(m_options.get_max_heartbeat_failure_intervals()) +
                  "). Removing product from chart.");
            string tmkr_reason = "Connection lost: maximum heartbeat failure intervals (" +
                            IntegerToString(m_options.get_max_heartbeat_failure_intervals()) + ") exceeded.";
            terminate(TMKR_END_ERROR_SHUTDOWN, tmkr_reason);
            CTMKR_JAVal event_json(TMKR_JA_OBJECT);
            CTMKR_JAVal* reason_val = new CTMKR_JAVal();
            reason_val.set_string(tmkr_reason);
            event_json.Add("reason", reason_val);
            Fire_Termination_Requested_Event(0, event_json.to_string());
        }
        return;
    }
    
    if(response.code == 200)
    {
        m_consecutive_heartbeat_failures = 0;
        if(SDKShouldLogInfo()) Print("SDK Info: Heartbeat sent successfully (HTTP 200)");
        // process_heartbeat_response() takes a reference, and json_body is NULL when the body did not
        // parse: binding it stopped the program with "invalid pointer access" (sdk-mql5-lib #26, the
        // class of #20). Every field of a heartbeat reply is optional, so a 200 whose body does not
        // parse confirms the beat and carries no instructions.
        if(CheckPointer(response.json_body) != POINTER_INVALID)
        {
            heartbeat_manager.process_heartbeat_response(response.json_body);
        }
        else
        {
            if(SDKShouldLogWarning()) Print("SDK Warning: Heartbeat answered HTTP 200 without a JSON body; no server instructions read.");
            CTMKR_JAVal tmkr_empty_reply(TMKR_JA_OBJECT);
            heartbeat_manager.process_heartbeat_response(tmkr_empty_reply);
        }
    }
    else if(response.code == 409)
    {
        // Sequence error - sync with server and retry
        TMKRWarnCoded(TMKR_ERR_4001, "Heartbeat sequence mismatch (HTTP 409) — syncing with server.");
        if(CheckPointer(response.json_body) != POINTER_INVALID)
        {
            if(heartbeat_manager.handle_sequence_error(response.json_body))
            {
                if(SDKShouldLogInfo()) Print("SDK Info: Sequence synced successfully, will retry next interval");
            }
            else
            {
                // The waiting heartbeat is sent again as it is: a fresh one would carry the same
                // sequence and lose the change results it holds (sdk-mql5-lib #38).
                if(SDKShouldLogWarning()) Print("SDK Warning: Could not sync sequence from server response");
            }
        }
        else
        {
            if(SDKShouldLogWarning()) Print("SDK Warning: No JSON body in 409 response; the waiting heartbeat is sent again");
        }
    }
    else
    {
        TMKRErrorCoded(GetCodeForHTTPStatus(response.code),
                       "Heartbeat failed with HTTP code " + (string)response.code + ".");
        Print("SDK Error: Response body: ", TmrRedactForLog(response.body));
        
        // A heartbeat with trades never ends the session: the next one, without them, decides.
        bool tmkr_had_trades = heartbeat_manager.pause_trade_report();
        m_consecutive_heartbeat_failures++;
        if(!tmkr_had_trades && m_consecutive_heartbeat_failures >= m_options.get_max_heartbeat_failure_intervals())
        {
            TMKRErrorCoded(TMKR_ERR_4002,
                  "Connection lost — " + IntegerToString(m_consecutive_heartbeat_failures) +
                  " consecutive heartbeat failures (max " +
                  IntegerToString(m_options.get_max_heartbeat_failure_intervals()) +
                  "). Removing product from chart.");
            string tmkr_reason = "Connection lost: maximum heartbeat failure intervals (" +
                            IntegerToString(m_options.get_max_heartbeat_failure_intervals()) + ") exceeded.";
            terminate(TMKR_END_ERROR_SHUTDOWN, tmkr_reason);
            CTMKR_JAVal event_json(TMKR_JA_OBJECT);
            CTMKR_JAVal* reason_val = new CTMKR_JAVal();
            reason_val.set_string(tmkr_reason);
            event_json.Add("reason", reason_val);
            Fire_Termination_Requested_Event(0, event_json.to_string());
            delete response;
            return;
        }
        
        // A transient error (5xx, network) keeps the waiting heartbeat, as every other failure
        // does: it is sent again with the change results it carries (sdk-mql5-lib #38).
        if(response.code >= 500 || response.code == 0)
        {
            if(SDKShouldLogInfo()) Print("SDK Info: Transient error, will retry heartbeat (failure count: ", m_consecutive_heartbeat_failures, "/", m_options.get_max_heartbeat_failure_intervals(), ")");
        }
    }
    
    delete response;
}

//+------------------------------------------------------------------+
//| Terminate session: POST /robot/end with why it ended and the      |
//| session's final stats, counted from its own closed deals.         |
//| tmkr_detail (a deinit code, the server's words) is kept in        |
//| final_stats.shutdown_reason.                                      |
//+------------------------------------------------------------------+
void CTMKR_Context::terminate(ENUM_TMKR_END_REASON tmkr_reason, string tmkr_detail)
{
    if(CheckPointer(session_manager) != POINTER_INVALID && session_manager.is_session_active())
    {
        CTMKR_FinalStats* stats = new CTMKR_FinalStats();
        if(CheckPointer(stats) != POINTER_INVALID)
        {
            stats.set_shutdown_reason(tmkr_detail);
            if(CheckPointer(data_collector) != POINTER_INVALID)
            {
                long tmkr_magic = 0;   // an indicator places no trades
                if(!is_indicator()) tmkr_magic = session_manager.get_magic_number();
                session_manager.settle_start_time();   // a quote may have come since the last timer
                data_collector.collect_session_stats(stats, tmkr_magic, session_manager.get_session_started_at());
            }
        }
        session_manager.end_session(tmkr_reason, stats);
        if(CheckPointer(stats) == POINTER_DYNAMIC) delete stats;
    }
}

//+------------------------------------------------------------------+
//| SDK <= 1.4.4's terminate: the text becomes the detail, and the    |
//| program ending its own session is a normal shutdown.              |
//+------------------------------------------------------------------+
void CTMKR_Context::terminate(string tmkr_reason)
{
    terminate(TMKR_END_NORMAL_SHUTDOWN, tmkr_reason);
}

//+------------------------------------------------------------------+
//| Token refresh threshold                                           |
//+------------------------------------------------------------------+
void CTMKR_Context::set_token_refresh_threshold_seconds(int seconds)
{
    if(CheckPointer(token_manager) != POINTER_INVALID)
        token_manager.set_refresh_threshold_seconds(seconds);
}

int CTMKR_Context::get_token_refresh_threshold_seconds() const
{
    if(CheckPointer(token_manager) != POINTER_INVALID)
        return token_manager.get_refresh_threshold_seconds();
    return 300;
}

//+------------------------------------------------------------------+
//| Config change requests toggle                                     |
//+------------------------------------------------------------------+
void CTMKR_Context::set_enable_config_change_requests(bool enable)
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        m_options.set_enable_config_change_requests(enable);
    if(CheckPointer(config_manager) != POINTER_INVALID)
        config_manager.set_enabled(enable);
}

bool CTMKR_Context::is_config_change_requests_enabled() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.is_config_change_requests_enabled();
    return true;
}

//+------------------------------------------------------------------+
//| Symbol change requests toggle                                     |
//+------------------------------------------------------------------+
void CTMKR_Context::set_enable_symbol_change_requests(bool enable)
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        m_options.set_enable_symbol_change_requests(enable);
    if(CheckPointer(symbol_manager) != POINTER_INVALID)
        symbol_manager.set_enabled(enable);
}

//+------------------------------------------------------------------+
//| Register the strategy's symbol gate (v1.3.0)                      |
//+------------------------------------------------------------------+
void CTMKR_Context::set_symbol_gate(ITMKR_SymbolGate* tmkr_gate)
{
    if(CheckPointer(symbol_manager) != POINTER_INVALID)
        symbol_manager.set_symbol_gate(tmkr_gate);
}

bool CTMKR_Context::is_symbol_change_requests_enabled() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.is_symbol_change_requests_enabled();
    return true;
}

//+------------------------------------------------------------------+
//| Max heartbeat failure intervals (connection-lost removal)         |
//+------------------------------------------------------------------+
void CTMKR_Context::set_max_heartbeat_failure_intervals(int intervals)
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        m_options.set_max_heartbeat_failure_intervals(intervals);
}

int CTMKR_Context::get_max_heartbeat_failure_intervals() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.get_max_heartbeat_failure_intervals();
    return TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS;
}

//+------------------------------------------------------------------+
//| Options access                                                    |
//+------------------------------------------------------------------+
CTMKR_Options* CTMKR_Context::get_options() const
{
    return m_options;
}

//+------------------------------------------------------------------+
//| Print configuration                                               |
//+------------------------------------------------------------------+
void CTMKR_Context::print_configuration() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        m_options.print_options();
}

//+------------------------------------------------------------------+
//| Product type helpers                                              |
//+------------------------------------------------------------------+
bool CTMKR_Context::is_indicator() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.is_indicator();
    return false;
}

bool CTMKR_Context::is_robot() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.is_robot();
    return true;
}

ENUM_TMKR_PRODUCT_TYPE CTMKR_Context::get_product_type() const
{
    if(CheckPointer(m_options) != POINTER_INVALID)
        return m_options.get_product_type();
    return PRODUCT_TYPE_ROBOT;
}

#endif
//+------------------------------------------------------------------+

