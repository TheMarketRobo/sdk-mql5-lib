//+------------------------------------------------------------------+
//|                                               CSessionManager.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CSESSION_MANAGER_MQH
#define TMKR_CSESSION_MANAGER_MQH

#include <Object.mqh>
#include "../Models/CFinalStats.mqh"
#include "../Utils/CSDK_Events.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../Utils/CSDKUserErrors.mqh"

class CTMKR_Context;

/**
 * @class CSessionManager
 * @brief Manages the overall robot session lifecycle (/start, /end, /refresh).
 */
class CTMKR_SessionManager : public CObject
{
private:
    ulong m_session_id;
    string m_api_key;
    string m_robot_version_uuid;
    long m_magic_number;
    bool m_is_active;
    datetime m_session_started_at;    // server time the session began here; 0 = not yet
    uint m_session_started_tick;      // GetTickCount() then: the start before a first quote
    string m_account;                 // the trading account it is for, as account_now() names one
    CTMKR_Context* m_context;

    // Why the last start_session() did not start a session (see ENUM_TMKR_START_REFUSAL)
    ENUM_TMKR_START_REFUSAL m_start_refusal;
    string m_start_refusal_code;      // TMKR-#### to alert ("" until a start is attempted)
    string m_start_refusal_detail;    // the server's problem "detail", for the Experts log
    int    m_start_http_status;       // HTTP status of the refusal (-1 = no response)
    long   m_start_active_sessions;   // problem context, -1 when the server sent none
    long   m_start_max_sessions;
    long   m_start_retry_after;
    bool   m_start_demo_only;         // context carried allowed_trade_modes (demo-only licence)

    // A row of token refreshes that brought no new token
    uint   m_failed_refreshes;        // how many so far; 0 since the last new token
    uint   m_refresh_failing_since;   // GetTickCount() at the first of them
    int    m_refresh_seconds_allowed; // how long from then on the server still takes the token
    string m_refresh_trouble;         // the same in words, for the reason a session ends; "" when 0

    void set_start_refusal(ENUM_TMKR_START_REFUSAL tmkr_reason, string tmkr_code, string tmkr_detail, int http_status);
    void record_start_refusal(int http_status, CTMKR_JAVal* body);
    void show_start_warnings(CTMKR_JAVal* body);
    string text_at(CTMKR_JAVal* body, string tmkr_key) const;
    bool   refresh_can_succeed(int http_status, string tmkr_problem) const;
    void   refresh_failed(int http_status, string tmkr_message, string tmkr_body);
    int    post_end(string tmkr_token, ENUM_TMKR_END_REASON tmkr_reason, CTMKR_FinalStats* final_stats,
                    bool tmkr_with_deals, string &tmkr_message);

public:
    CTMKR_SessionManager(string api_key, string robot_version_uuid, long magic_number, CTMKR_Context* context);
    ~CTMKR_SessionManager();

    bool start_session();
    bool resume_session(ulong session_id);
    bool end_session(ENUM_TMKR_END_REASON tmkr_reason, CTMKR_FinalStats* final_stats);
    void end_saved_session(string tmkr_token, long tmkr_expiration, string tmkr_why);
    bool refresh_token();
    string get_refresh_trouble() const;
    
    bool is_session_active() const;
    ulong get_session_id() const;
    string get_api_key() const;
    long get_magic_number() const;
    datetime get_session_started_at() const;
    void settle_start_time();
    string get_account() const;
    string account_now() const;

    // Typed start refusal — valid after start_session() returns
    ENUM_TMKR_START_REFUSAL get_start_refusal() const;
    string get_start_refusal_code() const;
    string get_start_refusal_detail() const;
    int    get_start_http_status() const;
    string get_start_refusal_message() const;
};

#include "CSDKContext.mqh"

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_SessionManager::CTMKR_SessionManager(string api_key, string robot_version_uuid, long magic_number, CTMKR_Context* context)
{
    m_api_key = api_key;
    m_robot_version_uuid = robot_version_uuid;
    m_magic_number = magic_number;
    m_session_id = 0;
    m_is_active = false;
    m_session_started_at = 0;
    m_session_started_tick = 0;
    m_account = "";
    m_context = context;
    m_start_refusal = TMKR_START_NOT_ATTEMPTED;
    m_start_refusal_code = "";
    m_start_refusal_detail = "";
    m_start_http_status = 0;
    m_start_active_sessions = -1;
    m_start_max_sessions = -1;
    m_start_retry_after = -1;
    m_start_demo_only = false;
    m_failed_refreshes = 0;
    m_refresh_failing_since = 0;
    m_refresh_seconds_allowed = 0;
    m_refresh_trouble = "";
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_SessionManager::~CTMKR_SessionManager()
{
}

//+------------------------------------------------------------------+
//| Returns session active status                                     |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::is_session_active() const
{
    return m_is_active;
}

//+------------------------------------------------------------------+
//| Returns session ID                                                |
//+------------------------------------------------------------------+
ulong CTMKR_SessionManager::get_session_id() const
{
    return m_session_id;
}

//+------------------------------------------------------------------+
//| Returns the API key                                               |
//+------------------------------------------------------------------+
string CTMKR_SessionManager::get_api_key() const
{
    return m_api_key;
}

//+------------------------------------------------------------------+
//| The magic number the session's trades carry (0 for an indicator)  |
//+------------------------------------------------------------------+
long CTMKR_SessionManager::get_magic_number() const
{
    return m_magic_number;
}

//+------------------------------------------------------------------+
//| Server time the session began in this instance (0 = not started)  |
//+------------------------------------------------------------------+
datetime CTMKR_SessionManager::get_session_started_at() const
{
    return m_session_started_at;
}

//+------------------------------------------------------------------+
//| Work out the server time a session began before the terminal had  |
//| its first quote (TimeCurrent() was still 0): at the first quote,  |
//| that time less what the tick counter says has passed since.      |
//| final_stats counts the session's trades from it, and from 0 it    |
//| counted none (sdk-mql5-lib #39).                                  |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::settle_start_time()
{
    if(m_session_started_at > 0 || !m_is_active) return;
    datetime tmkr_now = TimeCurrent();
    if(tmkr_now <= 0) return;   // still no quote: try again on the next timer
    m_session_started_at = tmkr_now - TMR_SecondsSince(m_session_started_tick);
}

//+------------------------------------------------------------------+
//| The trading account the session is for, and the one the terminal  |
//| is on now: "login|server". Two servers can use the same number.   |
//+------------------------------------------------------------------+
string CTMKR_SessionManager::get_account() const { return m_account; }
string CTMKR_SessionManager::account_now() const
{
    return IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "|" + AccountInfoString(ACCOUNT_SERVER);
}

//+------------------------------------------------------------------+
//| Typed start refusal getters                                       |
//+------------------------------------------------------------------+
ENUM_TMKR_START_REFUSAL CTMKR_SessionManager::get_start_refusal() const { return m_start_refusal; }
string CTMKR_SessionManager::get_start_refusal_code() const   { return m_start_refusal_code; }
string CTMKR_SessionManager::get_start_refusal_detail() const { return m_start_refusal_detail; }
int    CTMKR_SessionManager::get_start_http_status() const    { return m_start_http_status; }

string CTMKR_SessionManager::get_start_refusal_message() const
{
    if(m_start_refusal_code == TMKR_ERR_3001)   // the terminal's own refusal: only the customer can change that
        return "MetaTrader does not let this product connect. Open Tools > Options > Expert Advisors, tick " +
               "\"Allow WebRequest for listed URL\", and add " + TMKR_API_BASE_URL + " to the list.";
    return TMKRStartRefusalMessage(m_start_refusal, m_start_active_sessions, m_start_max_sessions,
                                   m_start_retry_after, m_start_demo_only, m_start_http_status);
}

//+------------------------------------------------------------------+
//| Record a start refusal                                            |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::set_start_refusal(ENUM_TMKR_START_REFUSAL tmkr_reason, string tmkr_code,
                                             string tmkr_detail, int http_status)
{
    m_start_refusal = tmkr_reason;
    m_start_refusal_code = tmkr_code;
    m_start_refusal_detail = tmkr_detail;
    m_start_http_status = http_status;
}

//+------------------------------------------------------------------+
//| A text of an answer's body; "" when the body does not have it     |
//+------------------------------------------------------------------+
string CTMKR_SessionManager::text_at(CTMKR_JAVal* body, string tmkr_key) const
{
    if(CheckPointer(body) == POINTER_INVALID) return "";
    CTMKR_JAVal* tmkr_node = body[tmkr_key];
    if(CheckPointer(tmkr_node) == POINTER_INVALID) return "";
    return tmkr_node.get_string();
}

//+------------------------------------------------------------------+
//| Classify a non-200 /robot/start from its RFC 7807 problem body.   |
//| "code" (TMKR-####) and "detail" are top-level; extension members |
//| (active_sessions, max_sessions, retry_after, allowed_trade_modes) |
//| sit under "context". Every lookup tolerates an absent field.      |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::record_start_refusal(int http_status, CTMKR_JAVal* body)
{
    string tmkr_code = "";
    string tmkr_detail = "";
    m_start_active_sessions = -1;
    m_start_max_sessions = -1;
    m_start_retry_after = -1;
    m_start_demo_only = false;

    if(CheckPointer(body) != POINTER_INVALID)
    {
        CTMKR_JAVal* tmkr_node = body["code"];
        if(CheckPointer(tmkr_node) != POINTER_INVALID) tmkr_code = tmkr_node.get_string();
        tmkr_node = body["detail"];
        if(CheckPointer(tmkr_node) != POINTER_INVALID) tmkr_detail = tmkr_node.get_string();

        CTMKR_JAVal* tmkr_ctx = body["context"];
        if(CheckPointer(tmkr_ctx) != POINTER_INVALID)
        {
            if(tmkr_ctx.has_key("active_sessions")) m_start_active_sessions = tmkr_ctx["active_sessions"].get_long();
            if(tmkr_ctx.has_key("max_sessions"))    m_start_max_sessions    = tmkr_ctx["max_sessions"].get_long();
            if(tmkr_ctx.has_key("retry_after"))     m_start_retry_after     = tmkr_ctx["retry_after"].get_long();
            if(tmkr_ctx.has_key("allowed_trade_modes")) m_start_demo_only   = true;
        }
    }

    ENUM_TMKR_START_REFUSAL tmkr_reason = TMKRStartRefusalFor(tmkr_code, http_status);
    set_start_refusal(tmkr_reason, TMKRStartRefusalCode(tmkr_reason, tmkr_code, http_status), tmkr_detail, http_status);
}

//+------------------------------------------------------------------+
//| Show the advice a started robot's 200 reply carries (SDK v1.5.0). |
//| "warnings" is an array of {code, message, ...} the server sends   |
//| only when it is not empty; the start itself is never refused.     |
//| MAGIC_NUMBER_IN_USE: another live session on this trading account |
//| already uses this robot's magic number on a shared symbol, and    |
//| robots that share one count, manage and close each other's        |
//| positions. The customer is told so, as advice: a robot that       |
//| stopped without /robot/end can be warned about its own previous   |
//| run until the server's reaper ends it. Every lookup tolerates an  |
//| absent or mistyped field. A code this SDK does not know is logged |
//| at warning level, never alerted.                                  |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::show_start_warnings(CTMKR_JAVal* body)
{
    if(CheckPointer(body) == POINTER_INVALID) return;
    CTMKR_JAVal* tmkr_warnings = body["warnings"];
    if(CheckPointer(tmkr_warnings) == POINTER_INVALID || tmkr_warnings.get_type() != TMKR_JA_ARRAY) return;

    for(int tmkr_i = 0; tmkr_i < tmkr_warnings.count(); tmkr_i++)
    {
        CTMKR_JAVal* tmkr_warning = tmkr_warnings[tmkr_i];
        if(CheckPointer(tmkr_warning) == POINTER_INVALID) continue;

        string tmkr_code = "";
        CTMKR_JAVal* tmkr_node = tmkr_warning["code"];
        if(CheckPointer(tmkr_node) != POINTER_INVALID) tmkr_code = tmkr_node.get_string();

        if(tmkr_code != "MAGIC_NUMBER_IN_USE")
        {
            if(SDKShouldLogWarning())
            {
                string tmkr_message = "";
                tmkr_node = tmkr_warning["message"];
                if(CheckPointer(tmkr_node) != POINTER_INVALID) tmkr_message = tmkr_node.get_string();
                Print("SDK Warning: The server sent a start warning this SDK does not show: ",
                      tmkr_code, " ", tmkr_message);
            }
            continue;
        }

        long tmkr_magic = m_magic_number;
        tmkr_node = tmkr_warning["magic_number"];
        if(CheckPointer(tmkr_node) != POINTER_INVALID && tmkr_node.get_type() == TMKR_JA_NUMBER)
            tmkr_magic = tmkr_node.get_long();

        string tmkr_symbols = "";
        CTMKR_JAVal* tmkr_list = tmkr_warning["symbols"];
        if(CheckPointer(tmkr_list) != POINTER_INVALID && tmkr_list.get_type() == TMKR_JA_ARRAY)
        {
            for(int tmkr_j = 0; tmkr_j < tmkr_list.count(); tmkr_j++)
            {
                CTMKR_JAVal* tmkr_symbol = tmkr_list[tmkr_j];
                if(CheckPointer(tmkr_symbol) == POINTER_INVALID || tmkr_symbol.get_string() == "") continue;
                if(tmkr_symbols != "") tmkr_symbols += ", ";
                tmkr_symbols += tmkr_symbol.get_string();
            }
        }

        string tmkr_others = "absent";
        tmkr_node = tmkr_warning["conflicting_session_count"];
        if(CheckPointer(tmkr_node) != POINTER_INVALID && tmkr_node.get_type() == TMKR_JA_NUMBER)
            tmkr_others = IntegerToString(tmkr_node.get_long());

        string tmkr_where = "";
        if(tmkr_symbols != "") tmkr_where = " on " + tmkr_symbols;

        TMKRUserErrorWithDetails(
            "Another robot on this trading account already uses magic number " +
            IntegerToString(tmkr_magic) + tmkr_where + ". Robots that share a magic number on a symbol" +
            " count, manage and close each other's positions: give each robot its own magic number." +
            " This robot is running. If it stopped unexpectedly a moment ago, the other robot can be" +
            " its own previous run, which the server ends by itself shortly.",
            "server start warning MAGIC_NUMBER_IN_USE: magic_number=" + IntegerToString(tmkr_magic) +
            ", symbols=[" + tmkr_symbols + "], conflicting_session_count=" + tmkr_others);
    }
}

//+------------------------------------------------------------------+
//| Resume a previously saved session (no HTTP call to /robot/start). |
//| The backend session is still alive; we just restore local state.  |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::resume_session(ulong session_id)
{
    m_session_id = session_id;
    m_is_active  = true;
    // Only an indicator resumes, after a non-destructive reinit. Its final stats count no
    // trades, so the one stat this affects is the duration, which runs from the resume.
    m_session_started_at = TimeCurrent();
    m_session_started_tick = GetTickCount();
    m_account = account_now();   // the caller has compared it
    m_context.heartbeat_manager.set_session_id(session_id);
    m_context.heartbeat_manager.request_immediate_heartbeat();
    if(SDKShouldLogInfo()) Print("SDK Info: Resumed existing session. Session ID: ", m_session_id);
    return true;
}

//+------------------------------------------------------------------+
//| Start a new session with the server                               |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::start_session()
{
    bool is_indicator = m_context.is_indicator();
    
    // IMPORTANT: Wait for account data to be available before starting
    // AccountInfoDouble returns 0 when called in OnInit before the terminal
    // receives any ticks from the server
    if(SDKShouldLogInfo()) Print("SDK Info: Checking account data availability...");
    
    if(!m_context.data_collector.wait_for_account_data(10)) // Wait up to 10 seconds
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Starting session without full account data - values may be 0");
    }
    
    CTMKR_JAVal* payload = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(payload == NULL) return false;

    CTMKR_JAVal* api_key_val = new CTMKR_JAVal();
    api_key_val.set_string(m_api_key);
    payload.Add("api_key", api_key_val);

    CTMKR_JAVal* version_val = new CTMKR_JAVal();
    version_val.set_string(m_robot_version_uuid);
    payload.Add("robot_version_uuid", version_val);

    // The SDK's own version (v1.5.0), so the server can tell which SDK a robot runs.
    // Top-level, never inside static_fields, whose schema takes no new keys. TMKR_SDK_VERSION is
    // the one place the version is written; the WinINet user agent reads the same define.
    CTMKR_JAVal* tmkr_sdk_version_val = new CTMKR_JAVal();
    if(CheckPointer(tmkr_sdk_version_val) != POINTER_INVALID)
    {
        tmkr_sdk_version_val.set_string(TMKR_SDK_VERSION);
        payload.Add("sdk_version", tmkr_sdk_version_val);
    }

    // Robots send magic_number; indicators omit it (no order tracking)
    if(!is_indicator)
    {
        CTMKR_JAVal* magic_val = new CTMKR_JAVal();
        magic_val.set_long(m_magic_number);
        payload.Add("magic_number", magic_val);
    }
    
    CTMKR_JAVal* currency_val = new CTMKR_JAVal();
    currency_val.set_string(AccountInfoString(ACCOUNT_CURRENCY));
    payload.Add("account_currency", currency_val);
    
    // Get initial balance/equity (real values after waiting above)
    double initial_balance = AccountInfoDouble(ACCOUNT_BALANCE);
    double initial_equity  = AccountInfoDouble(ACCOUNT_EQUITY);
    
    if(SDKShouldLogDebug()) Print("SDK Debug: Initial Balance: ", initial_balance, ", Initial Equity: ", initial_equity);
    
    CTMKR_JAVal* balance_val = new CTMKR_JAVal();
    balance_val.set_double(NormalizeDouble(initial_balance, 2));
    payload.Add("initial_balance", balance_val);
    
    CTMKR_JAVal* equity_val = new CTMKR_JAVal();
    equity_val.set_double(NormalizeDouble(initial_equity, 2));
    payload.Add("initial_equity", equity_val);
    
    if(SDKShouldLogDebug()) Print("SDK Debug: Collecting static fields...");
    m_context.data_collector.initialize(initial_balance, initial_equity);

    // Indicators pass 0 for magic_number in static_fields; robots pass the real value
    long magic_for_static = is_indicator ? 0 : m_magic_number;
    m_account = account_now();   // which the static fields name
    payload.Add("static_fields", m_context.data_collector.get_static_fields(magic_for_static));
    
    // Robots collect and send session symbols; indicators skip this entirely
    if(!is_indicator)
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: Collecting session symbols...");
        CArrayObj* symbols_list = m_context.data_collector.get_session_symbols();
        CTMKR_JAVal* symbols_array = new CTMKR_JAVal(TMKR_JA_ARRAY);
        if(symbols_list != NULL && symbols_array != NULL)
        {
            for(int tmkr_i = 0; tmkr_i < symbols_list.Total(); tmkr_i++)
            {
                CTMKR_SessionSymbol* tmkr_symbol = symbols_list.At(tmkr_i);
                symbols_array.Add(tmkr_symbol.to_json());
            }
            payload.Add("session_symbols", symbols_array);
            m_context.symbol_manager.set_initial_symbols(symbols_list);
        }
    }

    if(SDKShouldLogDebug()) Print("SDK Debug: Serializing payload...");
    string payload_str = payload.to_string();
    if(SDKShouldLogDebug()) Print("SDK Debug: Payload size: ", StringLen(payload_str));
    if(SDKShouldLogInfo()) Print("SDK Info: Sending start request to server...");
    // API Gateway requires Authorization header to be present for the authorizer to invoke,
    // even for the /start endpoint where we use the API key in the body.
    CTMKR_HttpResponse* response = m_context.http_service.post("/robot/start", "api-key-start", payload_str);
    delete payload;

    if(CheckPointer(response) == POINTER_INVALID)
    {
        // No response object at all (allocation failure) — never dereference it.
        set_start_refusal(TMKR_START_NO_CONNECTION, TMKR_ERR_3020, "", -1);
        Print("SDK Error: Start session failed. No HTTP response.");
        return false;
    }

    if(response.code != 200)
    {
        Print("SDK Error: Start session failed. Code: ", response.code, ", Body: ", TmrRedactForLog(response.body));
        record_start_refusal(response.code, response.json_body);
        if(response.not_allowed) m_start_refusal_code = TMKR_ERR_3001;
        delete response;
        return false;
    }
    
    CTMKR_JAVal* body = response.json_body;

    // A 200 whose body did not parse (json_body NULL) or carries no jwt cannot start a session, and
    // reading through it stopped the program with "invalid pointer access" (sdk-mql5-lib #20):
    // operator[] returns NULL for a missing key or a non-object. Refuse it as a server-side failure.
    CTMKR_JAVal* tmkr_jwt_node = NULL;
    if(CheckPointer(body) != POINTER_INVALID) tmkr_jwt_node = body["jwt"];
    if(CheckPointer(tmkr_jwt_node) == POINTER_INVALID || tmkr_jwt_node.get_string() == "")
    {
        Print("SDK Error: Start session failed. Code: 200, but the response carries no session token.");
        set_start_refusal(TMKR_START_SERVER_ERROR, TMKR_ERR_9001,
                          "The server answered 200 without a session token", 200);
        delete response;
        return false;
    }

    // The session's trades are counted from here when it ends (final_stats, server time).
    // Before the terminal's first quote TimeCurrent() is 0: settle_start_time() works the
    // start out at that quote from the tick counter (sdk-mql5-lib #39).
    m_session_started_at = TimeCurrent();
    m_session_started_tick = GetTickCount();

    // Server returns session_id as string, need to parse it
    CTMKR_JAVal* session_id_node = body["session_id"];
    if(CheckPointer(session_id_node) != POINTER_INVALID)
    {
        // Try string first (server returns it as string), then fall back to long
        string session_id_str = session_id_node.get_string();
        if(session_id_str != "" && session_id_str != "0")
        {
            m_session_id = (ulong)StringToInteger(session_id_str);
        }
        else
        {
            m_session_id = (ulong)session_id_node.get_long();
        }
    }
    if(SDKShouldLogInfo()) Print("SDK Info: Session started. Session ID: ", m_session_id);
    
    // Pass session ID to heartbeat manager
    m_context.heartbeat_manager.set_session_id(m_session_id);
    
    m_context.token_manager.set_token(tmkr_jwt_node.get_string());
    
    CTMKR_JAVal* expires_in_node = body["expires_in"];
    if(CheckPointer(expires_in_node) != POINTER_INVALID)
    {
        m_context.token_manager.set_expires_in((int)expires_in_node.get_long());
    }
    
    // Indicators never receive robot_config from server — session is active immediately.
    // Robots validate the initial config from the server.
    if(is_indicator)
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Indicator session started — no robot_config expected. Session is ACTIVE.");
        m_is_active = true;
    }
    else
    {
        CTMKR_JAVal* server_config = body["robot_config"];
        if(CheckPointer(server_config) == POINTER_INVALID)
        {
            if(SDKShouldLogWarning()) Print("SDK Warning: No robot_config received from server, session will be marked as active");
            m_is_active = true;
        }
        else if(m_context.config_manager.validate_initial_config(server_config))
        {
            if(SDKShouldLogInfo()) Print("SDK Info: Initial configuration validated successfully, session is ACTIVE");
            m_is_active = true;
        }
        else
        {
            Print("SDK Error: Initial configuration from server failed validation. The session ends before its first heartbeat.");
            set_start_refusal(TMKR_START_CONFIG_INVALID, TMKR_ERR_9010,
                              "Initial configuration from the server failed validation", 200);
            delete response;
            m_is_active = true;    // it is, at the server: end it there, so that it does not count for the license
            m_context.terminate(TMKR_END_ERROR_SHUTDOWN, m_start_refusal_detail);
            m_is_active = false;   // whatever became of that
            return false;
        }
        
        // Process any initial change requests (robots only)
        CTMKR_JAVal* config_change_node = body["robot_config_change_request"];
        if(CheckPointer(config_change_node) != POINTER_INVALID)
        {
            m_context.config_manager.process_change_request(config_change_node);
        }
        
        CTMKR_JAVal* symbol_change_node = body["session_symbols_change_request"];
        if(CheckPointer(symbol_change_node) != POINTER_INVALID)
        {
            m_context.symbol_manager.process_change_request(symbol_change_node);
        }
    }

    // A started robot can carry the server's advice in "warnings" (absent when there is none).
    // The only warning today is about the magic number, which indicators do not send.
    if(m_is_active && !is_indicator) show_start_warnings(body);

    // The server says in "telemetry" whether this robot reports its trades (absent: it does not).
    if(!is_indicator) m_context.heartbeat_manager.read_telemetry(body);

    delete response;
    if(m_is_active) set_start_refusal(TMKR_START_OK, "", "", 200);
    return m_is_active;
}

//+------------------------------------------------------------------+
//| POST /robot/end {reason, final_stats, deals}                      |
//| (aws contracts/api/robot/components/robot-end.yaml). `reason` is  |
//| one of the contract's six values; the detail rides in             |
//| final_stats.shutdown_reason. The token names the session, so no   |
//| session_id is sent (SDK <= 1.4.4 sent one the server never read). |
//| `deals` is there only for a robot whose server takes its last     |
//| deals this way: see CTMKR_HeartbeatManager::add_last_deals().     |
//| Returns the server's answer, 200 when it ended the session and 0  |
//| when there is none, and says so in tmkr_message.                  |
//+------------------------------------------------------------------+
int CTMKR_SessionManager::post_end(string tmkr_token, ENUM_TMKR_END_REASON tmkr_reason, CTMKR_FinalStats* final_stats,
                                   bool tmkr_with_deals, string &tmkr_message)
{
    tmkr_message = "End session failed. No HTTP response.";   // nor a request, when there is no memory for one
    CTMKR_JAVal* payload = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(payload == NULL) return 0;

    CTMKR_JAVal* reason_val = new CTMKR_JAVal();
    if(reason_val == NULL) { delete payload; return 0; }
    reason_val.set_string(TMKREndReasonName(tmkr_reason));
    payload.Add("reason", reason_val);

    if(CheckPointer(final_stats) != POINTER_INVALID)
    {
        payload.Add("final_stats", final_stats.to_json());
    }
    if(tmkr_with_deals) m_context.heartbeat_manager.add_last_deals(payload);

    string payload_str = payload.to_string();
    CTMKR_HttpResponse* response = m_context.http_service.post("/robot/end", tmkr_token, payload_str);
    delete payload;

    // No response object at all (allocation failure) — never dereference it.
    if(CheckPointer(response) == POINTER_INVALID) return 0;

    int tmkr_answer = response.code;
    tmkr_message = "Session terminated successfully.";
    if(tmkr_answer != 200)
        tmkr_message = "End session failed. Code: " + (string)tmkr_answer + ", Body: " + TmrRedactForLog(response.body);
    delete response;
    return (tmkr_answer >= 100 && tmkr_answer <= 599) ? tmkr_answer : 0;   // else it is the terminal's own error
}

//+------------------------------------------------------------------+
//| End a saved session that cannot go on, before a new one starts:   |
//| while it is open it counts for the license. The server takes a    |
//| token for that TMKR_TOKEN_REFRESH_GRACE_SECONDS after its expiry; |
//| by then it has ended a session it no longer hears from. An end    |
//| that does not arrive changes nothing: the start waits for it.     |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::end_saved_session(string tmkr_token, long tmkr_expiration, string tmkr_why)
{
    if((long)TimeGMT() >= tmkr_expiration + TMKR_TOKEN_REFRESH_GRACE_SECONDS) return;

    CTMKR_FinalStats tmkr_stats;
    tmkr_stats.set_shutdown_reason(tmkr_why);
    string tmkr_message = "";
    if(post_end(tmkr_token, TMKR_END_NORMAL_SHUTDOWN, GetPointer(tmkr_stats), false, tmkr_message) == 200)
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Saved session: ", tmkr_message);
    }
    else if(SDKShouldLogWarning()) Print("SDK Warning: Saved session: ", tmkr_message);
}

//+------------------------------------------------------------------+
//| End the current session                                           |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::end_session(ENUM_TMKR_END_REASON tmkr_reason, CTMKR_FinalStats* final_stats)
{
    if(!m_is_active) return false;

    // The termination events keep carrying the readable detail, as they always have.
    string tmkr_detail = TMKREndReasonName(tmkr_reason);
    if(CheckPointer(final_stats) != POINTER_INVALID)
    {
        if(final_stats.get_shutdown_reason() != "") tmkr_detail = final_stats.get_shutdown_reason();
    }
    
    STMKR_TerminationEvent start_event;
    start_event.reason = tmkr_detail;
    start_event.success = false;
    start_event.message = "Termination started";
    start_event.session_id = m_session_id;
    TMKRFireTerminationStartEvent(0, start_event);
    
    string tmkr_message = "";
    int  tmkr_answer = post_end(m_context.token_manager.get_token(), tmkr_reason, final_stats, m_context.is_robot(), tmkr_message);
    bool success = (tmkr_answer == 200);
    if(tmkr_answer >= 400) m_context.heartbeat_manager.drop_last_deals();
    if(success)
    {
        m_is_active = false;
        if(SDKShouldLogInfo()) Print("SDK Info: ", tmkr_message);
    }
    else if(tmkr_answer == 0 && IsStopped() && m_context.is_robot())
    {
        // MetaTrader has told the robot to stop, and WebRequest() returns 1003 then without sending anything. That
        // is so whenever a robot is taken off its chart, and no error. Always printed: until the session has ended
        // it counts for the license, so the customer can meet it at the next start.
        Print("SDK Info: MetaTrader stopped the robot before it could end its session. ",
              "The platform ends the session by itself within a few minutes.");
    }
    else Print("SDK Error: ", tmkr_message);

    STMKR_TerminationEvent end_event;
    end_event.reason = tmkr_detail;
    end_event.success = success;
    end_event.message = tmkr_message;
    end_event.session_id = m_session_id;
    TMKRFireTerminationEndEvent(0, end_event);
    
    return success;
}

//+------------------------------------------------------------------+
//| Whether another try can still bring a new token. Only a refusal   |
//| settles it. No answer, a server error, too many requests or a 200 |
//| that was cut short do not; nor does a 403 that gives no reason    |
//| after a failed try, whose answer can have been lost on its way.   |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::refresh_can_succeed(int http_status, string tmkr_problem) const
{
    if(http_status < 400 || http_status >= 500 || http_status == 408 || http_status == 429) return true;
    return http_status == 403 && tmkr_problem == "" && m_failed_refreshes > 0;
}

//+------------------------------------------------------------------+
//| A refresh brought no new token, and the next one still can: the   |
//| token manager asks for it TMKR_TOKEN_REFRESH_RETRY_SECONDS later. |
//| When the server no longer takes the token, its grace time         |
//| included, the connection is lost and the session ends.            |
//+------------------------------------------------------------------+
void CTMKR_SessionManager::refresh_failed(int http_status, string tmkr_message, string tmkr_body)
{
    if(m_failed_refreshes == 0)
    {
        m_refresh_failing_since = GetTickCount();
        m_refresh_seconds_allowed = m_context.token_manager.get_seconds_until_expiration() + TMKR_TOKEN_REFRESH_GRACE_SECONDS;
        if(m_refresh_seconds_allowed < 0) m_refresh_seconds_allowed = 0;   // the computer slept for longer than that
    }
    m_failed_refreshes++;

    uint tmkr_failing = (GetTickCount() - m_refresh_failing_since) / 1000;
    m_refresh_trouble = "The session token could not be renewed " + TMKRTriedText(tmkr_failing, m_failed_refreshes, http_status);
    if(tmkr_failing >= (uint)m_refresh_seconds_allowed)
    {
        m_context.connection_lost(m_refresh_trouble);
        return;
    }
    if(tmkr_body != "") tmkr_body = " Body: " + tmkr_body;
    Print("SDK Error: ", tmkr_message, ". It is tried again in ", TMKR_TOKEN_REFRESH_RETRY_SECONDS, " seconds.", tmkr_body);
}

//+------------------------------------------------------------------+
//| Why the session has no new token; "" while refreshes succeed      |
//+------------------------------------------------------------------+
string CTMKR_SessionManager::get_refresh_trouble() const
{
    return m_refresh_trouble;
}

//+------------------------------------------------------------------+
//| Refresh the JWT token. One failure does not end the session: see  |
//| refresh_failed(). A refusal does, and the reason is the server's. |
//| The event tells of a new token only.                              |
//+------------------------------------------------------------------+
bool CTMKR_SessionManager::refresh_token()
{
    string current_token = m_context.token_manager.get_token();
    
    CTMKR_JAVal* payload = new CTMKR_JAVal(TMKR_JA_OBJECT);
    CTMKR_JAVal* token_val = new CTMKR_JAVal();
    if(payload == NULL || token_val == NULL)
    {
        // An allocation failure: never call through a NULL pointer (sdk-mql5-lib #20).
        if(payload != NULL) delete payload;
        if(token_val != NULL) delete token_val;
        refresh_failed(-1, "Token refresh failed. Could not allocate the request payload", "");
        return false;
    }
    token_val.set_string(current_token);
    payload.Add("jwt_token", token_val);
    CTMKR_JAVal* tmkr_fields = m_context.data_collector.get_refresh_fields();
    if(tmkr_fields != NULL) payload.Add("static_fields", tmkr_fields);
    
    string payload_str = payload.to_string();
    // Pass current token for Authorization header - required by the authorizer
    CTMKR_HttpResponse* response = m_context.http_service.post("/robot/refresh", current_token, payload_str);
    delete payload;
    
    if(CheckPointer(response) == POINTER_INVALID)
    {
        // No response object at all (allocation failure) — never dereference it.
        refresh_failed(-1, "Token refresh failed. No HTTP response", "");
        return false;
    }

    // json_body is NULL when the body is not JSON, and a body can lack any of these: text_at() says "".
    int    tmkr_status  = response.code;
    string tmkr_new_jwt = (tmkr_status == 200) ? text_at(response.json_body, "jwt") : "";
    string tmkr_problem = text_at(response.json_body, "code");
    string tmkr_reason  = text_at(response.json_body, "detail");
    if(tmkr_reason == "") tmkr_reason = text_at(response.json_body, "title");
    if(tmkr_reason == "") tmkr_reason = text_at(response.json_body, "message");
    if(tmkr_reason == "") tmkr_reason = "no reason given";
    string tmkr_body    = TmrRedactForLog(response.body);
    string tmkr_message = "Token refresh failed. Code: " + (string)tmkr_status;
    if(tmkr_status == 200) tmkr_message = "Token refresh failed. Code: 200, no jwt in body";
    delete response;

    if(tmkr_new_jwt != "")
    {
        m_context.token_manager.set_token(tmkr_new_jwt);
        m_failed_refreshes = 0;
        m_refresh_trouble = "";
        if(SDKShouldLogInfo()) Print("SDK Info: Authentication token refreshed successfully.");

        STMKR_TokenRefreshEvent event_data;
        event_data.success = true;
        event_data.message = "Token refreshed successfully";
        TMKRFireTokenRefreshEvent(0, event_data);
        return true;
    }

    if(refresh_can_succeed(tmkr_status, tmkr_problem))
    {
        refresh_failed(tmkr_status, tmkr_message, tmkr_body);
        return false;
    }

    Print("SDK Error: ", tmkr_message, ", Body: ", tmkr_body);
    if(tmkr_problem != "") tmkr_reason = tmkr_reason + " [" + tmkr_problem + "]";
    m_context.terminate(TMKR_END_ERROR_SHUTDOWN, "The server refused to renew the session token (HTTP " +
                        (string)tmkr_status + "): " + TmrRedactForLog(tmkr_reason), TMKR_ERR_6002);
    return false;
}

#endif
//+------------------------------------------------------------------+

