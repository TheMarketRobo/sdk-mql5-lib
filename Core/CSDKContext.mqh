//+------------------------------------------------------------------+
//|                                                  CSDKContext.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CSDK_CONTEXT_MQH
#define TMKR_CSDK_CONTEXT_MQH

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

    // The end of the session, from the moment it is asked for. The first reason stays, and nothing but
    // /robot/end is sent after it. The program reads here what to tell the customer: the text of a chart
    // event can be cut, and every program on the chart gets it.
    bool                 m_ending;
    ENUM_TMKR_END_REASON m_end_kind;
    string               m_end_reason;   // in words: the server's, the program's or the SDK's
    string               m_end_code;     // the TMKR-#### the customer is told; "" when the program ended it itself

    // A start that waits for a free session
    bool m_start_waiting;     // the last try was refused, and another one can succeed
    uint m_start_first_try;   // GetTickCount() at the first try
    uint m_start_last_try;    // and at the last one

    uint m_loaded_at;         // GetTickCount() when the program was loaded
    string m_saved_line;      // the saved session it read last: the terminal cannot always delete the file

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
    bool is_start_waiting() const;
    bool is_start_due() const;
    bool is_just_loaded() const;
    bool try_restore_session();
    void save_session_state();
    void clear_session_state();
    void take_over_old_files();
    void write_kill_file();
    bool check_kill_file() const;
    void clear_kill_file();
    void on_timer();
    void terminate(ENUM_TMKR_END_REASON tmkr_reason, string tmkr_detail, string tmkr_code = "");
    void terminate(string tmkr_reason);   // SDK <= 1.4.4's form, kept for vendor code
    void connection_lost(string tmkr_tried);
    bool   is_ending() const;
    string get_end_reason() const;
    string get_end_code() const;
    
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
};

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_Context::CTMKR_Context(string api_key, string robot_version_uuid, long magic_number, ITMKR_RobotConfig* config,
                         ENUM_TMKR_PRODUCT_TYPE product_type)
{
    m_options             = NULL;
    m_ending              = false;
    m_end_kind            = TMKR_END_NORMAL_SHUTDOWN;
    m_end_reason          = "";
    m_end_code            = "";
    m_start_waiting       = false;
    m_start_first_try     = 0;
    m_start_last_try      = 0;
    m_loaded_at           = GetTickCount();
    m_saved_line          = "-";   // none yet: a file that this key does not open reads as ""
    session_manager       = NULL;
    heartbeat_manager     = NULL;
    token_manager         = NULL;
    config_manager        = NULL;
    symbol_manager        = NULL;
    http_service          = NULL;
    data_collector        = NULL;
    robot_config          = NULL;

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
//| Start session. One that is refused because the license already    |
//| has all its sessions waits for a free one: while                  |
//| is_start_waiting(), call start() again whenever is_start_due().   |
//+------------------------------------------------------------------+
bool CTMKR_Context::start()
{
    if(CheckPointer(session_manager) == POINTER_INVALID) return false;

    m_start_last_try = GetTickCount();
    if(!m_start_waiting) m_start_first_try = m_start_last_try;
    uint tmkr_waited = (m_start_last_try - m_start_first_try) / 1000;

    if(session_manager.start_session())
    {
        // Always printed: the customer was told that it waits.
        if(m_start_waiting) Print("SDK Info: A session became free after ", tmkr_waited, " seconds. The product has started.");
        m_start_waiting = false;
        return true;
    }

    // A fault that passes by itself does not end the wait. Any other refusal does.
    ENUM_TMKR_START_REFUSAL tmkr_refusal = session_manager.get_start_refusal();
    bool tmkr_passes = (tmkr_refusal == TMKR_START_NO_CONNECTION || tmkr_refusal == TMKR_START_SERVER_ERROR ||
                        tmkr_refusal == TMKR_START_RATE_LIMITED);
    m_start_waiting = (tmkr_refusal == TMKR_START_MAX_SESSIONS || (m_start_waiting && tmkr_passes)) &&
                      tmkr_waited < TMKR_START_WAIT_SECONDS;
    return false;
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
//| Whether the start that failed is to be tried again, and whether   |
//| that is due now                                                   |
//+------------------------------------------------------------------+
bool CTMKR_Context::is_start_waiting() const { return m_start_waiting; }
bool CTMKR_Context::is_start_due() const
{
    return m_start_waiting && (GetTickCount() - m_start_last_try) / 1000 >= TMKR_START_RETRY_SECONDS;
}

//+------------------------------------------------------------------+
//| Whether the old copy of this indicator can still be loaded, and   |
//| has not saved its session yet: see TMKR_RELOAD_SECONDS            |
//+------------------------------------------------------------------+
bool CTMKR_Context::is_just_loaded() const { return TMR_SecondsSince(m_loaded_at) <= TMKR_RELOAD_SECONDS; }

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
    return tmkr_expiration_ts > 0 && (long)TimeGMT() >= tmkr_expiration_ts;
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

    // Format: session_id|expires_in|expiration_ts|jwt|login|server (last, because its name may hold a '|')
    string tmkr_line = IntegerToString(sid) + "|"
                + IntegerToString(token_manager.get_expires_in()) + "|"
                + IntegerToString(token_manager.get_expiration_timestamp()) + "|"
                + token_manager.get_token() + "|"
                + session_manager.get_account();
    if(!TMKRSealedWrite(get_state_filename(), get_api_key(), tmkr_line))
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Could not save session state; the next load starts a new session.");
        return;
    }

    if(SDKShouldLogInfo()) Print("SDK Info: Session state saved for resumption (session ", sid, ").");
}

//+------------------------------------------------------------------+
//| Try to restore a previously saved session. Returns true if the    |
//| session was successfully resumed (no /robot/start needed). One    |
//| that cannot go on, or need not, is ended at the server.           |
//+------------------------------------------------------------------+
bool CTMKR_Context::try_restore_session()
{
    take_over_old_files();   // here too: the old copy can save its session after this one was loaded

    string fname = get_state_filename();

    if(!FileIsExist(fname))
        return false;

    string tmkr_line = TMKRSealedRead(fname, get_api_key());
    FileDelete(fname);

    if(tmkr_line == m_saved_line)
        return false;
    m_saved_line = tmkr_line;

    // Parse: session_id|expires_in|expiration_ts|jwt|login|server. SDK 1.6.1 and older named no account.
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
    string saved_account = StringSubstr(tmkr_line, StringLen(parts[0] + parts[1] + parts[2] + parts[3]) + 4);

    // The old copy of this indicator has saved it only now, and this copy has started one of its own
    if(session_manager.is_session_active() && saved_sid != session_manager.get_session_id())
    {
        session_manager.end_saved_session(saved_jwt, saved_exp_ts, "Loaded again in a new session");
        return false;
    }

    // A session is of one trading account
    if(saved_account != session_manager.account_now())
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Saved session is of another trading account — starting fresh session.");
        session_manager.end_saved_session(saved_jwt, saved_exp_ts, "Loaded again on another trading account");
        return false;
    }

    // Check token expiry — if already expired, start fresh
    if(has_ended(saved_exp_ts))
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Saved session token expired — starting fresh session.");
        session_manager.end_saved_session(saved_jwt, saved_exp_ts, "Loaded again after the session token had expired");
        return false;
    }

    // Restore token and resume session
    token_manager.restore_token(saved_jwt, saved_exp_in, saved_exp_ts);
    if(!token_manager.is_token_set())
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Saved token could not be decoded — starting fresh session.");
        return false;
    }

    session_manager.resume_session(saved_sid);
    // Always printed after a start that was refused: the journal says that one failed.
    if(m_start_waiting || SDKShouldLogInfo()) Print("SDK Info: Session resumed after chart reinit (session ", saved_sid, ").");
    m_start_waiting = false;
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
//| Take over the files of a build with SDK 1.7.0 or older. It named  |
//| both of them in another way, and kept a session as one line:      |
//| session_id|expires_in|expiration_ts|api_key|jwt, and from 1.7.0   |
//| on |login|server after it.                                        |
//| This product's files on this chart get their new form. A session  |
//| that nobody can use or end any more is removed, whoever left it.  |
//| Any other file stays as it is, for the product that still uses it.|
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
        int tmkr_handle = FileOpen(tmkr_names[tmkr_i], FILE_READ | FILE_TXT | FILE_ANSI, '\t', CP_UTF8);
        if(tmkr_handle == INVALID_HANDLE)
            continue;
        string tmkr_line = FileReadString(tmkr_handle);
        FileClose(tmkr_handle);
        string tmkr_parts[];
        bool tmkr_is_session = (StringSplit(tmkr_line, '|', tmkr_parts) >= 5);

        bool tmkr_is_mine = (tmkr_names[tmkr_i] == "TMR_session" + tmkr_mine);
        // SDK 1.7.0 still ends a session that long after its token has ended: see end_saved_session()
        bool tmkr_is_over = (tmkr_is_session &&
                             has_ended((long)StringToInteger(tmkr_parts[2]) + TMKR_TOKEN_REFRESH_GRACE_SECONDS));
        if(tmkr_is_mine && tmkr_is_session && tmkr_parts[3] == get_api_key())
        {
            // The same line without the key
            string tmkr_head = tmkr_parts[0] + "|" + tmkr_parts[1] + "|" + tmkr_parts[2] + "|";
            TMKRSealedWrite(get_state_filename(), get_api_key(),
                            tmkr_head + StringSubstr(tmkr_line, StringLen(tmkr_head + tmkr_parts[3]) + 1));
        }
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

    // The old copy of an indicator can be unloaded after this one was loaded: the session it saves is ended.
    if(is_indicator() && is_just_loaded()) try_restore_session();

    // A session started before the terminal's first quote gets its server start time at that quote.
    session_manager.settle_start_time();

    // Check if token needs refresh
    if(token_manager.should_refresh_token())
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: Token refresh required, refreshing...");
        session_manager.refresh_token();
        if(m_ending) return;   // the server will not renew it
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
        static uint last_waiting_log = 0;
        if(TMR_SecondsSince(last_waiting_log) >= 30)
        {
            if(SDKShouldLogDebug()) Print("SDK Debug: Waiting for heartbeat interval...");
            last_waiting_log = GetTickCount();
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
    heartbeat_manager.note_try();
    CTMKR_HttpResponse* response = http_service.post("/robot/heartbeat", token_manager.get_token(), payload_str);

    if(CheckPointer(response) == POINTER_INVALID)
    {
        Print("SDK Error: Heartbeat request failed - NULL response");
        heartbeat_manager.pause_trade_report();
        heartbeat_manager.process_failure(-1, false);
        return;
    }
    
    if(response.code == 200)
    {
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
        bool tmkr_corrected = false;
        if(CheckPointer(response.json_body) != POINTER_INVALID)
        {
            tmkr_corrected = heartbeat_manager.handle_sequence_error(response.json_body);
            if(tmkr_corrected)
            {
                if(SDKShouldLogInfo()) Print("SDK Info: Sequence synced successfully, the heartbeat is sent again");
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
        heartbeat_manager.process_failure(response.code, tmkr_corrected);
    }
    else
    {
        Print("SDK Error: Response body: ", TmrRedactForLog(response.body));

        // Every failure keeps the waiting heartbeat: it is sent again with the change results it
        // carries (sdk-mql5-lib #38), but without its trades.
        heartbeat_manager.pause_trade_report();
        heartbeat_manager.process_failure(response.code, false);
    }

    delete response;
}

//+------------------------------------------------------------------+
//| Terminate session: POST /robot/end with why it ended and the      |
//| session's final stats, counted from its own closed deals.         |
//| tmkr_detail (a deinit code, the server's words) is kept in        |
//| final_stats.shutdown_reason. An end that did not reach the server |
//| is sent again when the program is taken off the chart, with the   |
//| reason it had. tmkr_code is the TMKR-#### the customer is told,   |
//| for an end that the program did not ask for.                      |
//+------------------------------------------------------------------+
void CTMKR_Context::terminate(ENUM_TMKR_END_REASON tmkr_reason, string tmkr_detail, string tmkr_code)
{
    if(CheckPointer(session_manager) != POINTER_INVALID && session_manager.is_session_active())
    {
        if(!m_ending)
        {
            m_ending     = true;
            m_end_kind   = tmkr_reason;
            m_end_reason = tmkr_detail;
            m_end_code   = tmkr_code;
        }
        CTMKR_FinalStats* stats = new CTMKR_FinalStats();
        if(CheckPointer(stats) != POINTER_INVALID)
        {
            stats.set_shutdown_reason(m_end_reason);
            if(CheckPointer(data_collector) != POINTER_INVALID)
            {
                long tmkr_magic = 0;   // an indicator places no trades
                if(!is_indicator()) tmkr_magic = session_manager.get_magic_number();
                session_manager.settle_start_time();   // a quote may have come since the last timer
                data_collector.collect_session_stats(stats, tmkr_magic, session_manager.get_session_started_at());
            }
        }
        session_manager.end_session(m_end_kind, stats);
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
//| The connection is lost, and the session ends. tmkr_tried is what  |
//| was tried, for how long, and what the last answer was.            |
//+------------------------------------------------------------------+
void CTMKR_Context::connection_lost(string tmkr_tried)
{
    terminate(TMKR_END_ERROR_SHUTDOWN, "Connection lost: " + tmkr_tried, TMKR_ERR_4002);
}

//+------------------------------------------------------------------+
//| Why the session ends, once its end was asked for                  |
//+------------------------------------------------------------------+
bool   CTMKR_Context::is_ending() const      { return m_ending; }
string CTMKR_Context::get_end_reason() const { return m_end_reason; }
string CTMKR_Context::get_end_code() const   { return m_end_code; }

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

