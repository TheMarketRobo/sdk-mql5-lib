//+------------------------------------------------------------------+
//|                                        CDataCollectorService.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CDATA_COLLECTOR_SERVICE_MQH
#define TMKR_CDATA_COLLECTOR_SERVICE_MQH

#include <Object.mqh>
#include "Json.mqh"
#include "../Models/CSessionSymbol.mqh"
#include "../Models/CFinalStats.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../TMR_Platform.mqh"

/**
 * One of the robot's own deals, for the final stats and for the trade report. Never add a comment
 * to it: a comment can carry the customer's own words, and the report's consent does not name it.
 */
struct STMKR_DealRow
{
    long     ticket;
    datetime time;          // trade server time
    string   symbol;
    string   type;          // "buy" or "sell"
    string   entry;         // "in", "out", "inout" (a reversal) or "out_by" (closed by an opposite position)
    double   volume;
    double   price;
    double   commission;
    double   swap;
    double   fee;
    double   profit;
    long     position_id;
    string   reason;        // "expert", "sl", "tp"…; "unknown" where the platform does not say
};

/**
 * @class CDataCollectorService
 * @brief Service to collect static and dynamic data from the MQL5 environment.
 *
 * ## Static Data (matches contracts/schemas/static_data/v1.json)
 * - Account information (login, company, server, currency, trade mode, etc.)
 * - Terminal information (build, path, memory, CPU, etc.)
 * - MQL program information (name, type, path, etc.)
 *
 * ## Dynamic Data (matches contracts/api/robot/components/robot.yaml#RobotDynamicData)
 * - Account balance, equity, margin, margin_free, margin_level
 * - Performance metrics: balance_profit, equity_profit
 * - Risk metrics: balance_drawdown, equity_drawdown
 *
 * ## Trades (the robot's own, by magic number)
 * - collect_session_stats(): the totals POST /robot/end sends
 * - collect_new_deals(), collect_open_positions(): the trade report a heartbeat carries while the
 *   server asks for it (`telemetry.deals`, see CHeartbeatManager)
 */
class CTMKR_DataCollectorService : public CObject
{
private:
    double m_initial_balance;
    double m_initial_equity;
    double m_peak_balance;
    double m_peak_equity;
    bool   m_initialized;

    void add_json_string(CTMKR_JAVal* json, string tmkr_key, string tmkr_value);
    void add_json_long(CTMKR_JAVal* json, string tmkr_key, long tmkr_value);
    void add_json_int(CTMKR_JAVal* json, string tmkr_key, int tmkr_value);
    void add_json_bool(CTMKR_JAVal* json, string tmkr_key, bool tmkr_value);
    void add_json_double(CTMKR_JAVal* json, string tmkr_key, double tmkr_value);
    
    string get_account_trade_mode_string(int tmkr_mode);
    string get_account_margin_so_mode_string(int tmkr_mode);
    string get_account_margin_mode_string(int tmkr_mode);
    int    position_slot(const long &tmkr_ids[], int tmkr_count, long tmkr_id);

    bool   is_listed(const long &tmkr_sorted[], long tmkr_value);
    int    read_session_deals(long tmkr_magic, datetime tmkr_started_at, const long &tmkr_skip[],
                              STMKR_DealRow &tmkr_rows[]);
#ifdef __MQL5__
    string get_deal_entry_string(int tmkr_entry);
    string get_deal_reason_string(int tmkr_reason);
    bool   is_shared_position(long tmkr_position_id, long tmkr_magic);
#endif
    CTMKR_JAVal* deal_to_json(const STMKR_DealRow &tmkr_deal);
    void   add_position(CTMKR_JAVal* tmkr_list, long tmkr_ticket, string tmkr_symbol, bool tmkr_is_buy,
                        double tmkr_volume, double tmkr_open_price, double tmkr_profit);

public:
    CTMKR_DataCollectorService();
    ~CTMKR_DataCollectorService();

    void initialize(double initial_balance, double initial_equity);
    bool is_account_data_available();
    bool wait_for_account_data(int timeout_seconds = 10);
    
    CTMKR_JAVal* get_static_fields(long expert_magic_number = 0);
    CTMKR_JAVal* get_refresh_fields();
    CArrayObj* get_session_symbols();
    CTMKR_JAVal* get_dynamic_data();
    void collect_session_stats(CTMKR_FinalStats* tmkr_stats, long tmkr_magic, datetime tmkr_started_at);
    CTMKR_JAVal* collect_new_deals(long tmkr_magic, datetime tmkr_started_at, const long &tmkr_stored[],
                                   int tmkr_limit, long &tmkr_sent[]);
    CTMKR_JAVal* collect_open_positions(long tmkr_magic, int tmkr_limit);
    
    double get_initial_balance() const;
    double get_initial_equity() const;
    double get_current_balance() const;
    double get_current_equity() const;
};

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_DataCollectorService::CTMKR_DataCollectorService()
{
    m_initial_balance = 0.0;
    m_initial_equity = 0.0;
    m_peak_balance = 0.0;
    m_peak_equity = 0.0;
    m_initialized = false;
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_DataCollectorService::~CTMKR_DataCollectorService() {}

//+------------------------------------------------------------------+
//| Getters                                                           |
//+------------------------------------------------------------------+
double CTMKR_DataCollectorService::get_initial_balance() const { return m_initial_balance; }
double CTMKR_DataCollectorService::get_initial_equity() const { return m_initial_equity; }
double CTMKR_DataCollectorService::get_current_balance() const { return AccountInfoDouble(ACCOUNT_BALANCE); }
double CTMKR_DataCollectorService::get_current_equity() const { return AccountInfoDouble(ACCOUNT_EQUITY); }

//+------------------------------------------------------------------+
//| Wait for account data to be available (with timeout)              |
//| This is useful when starting during OnInit                        |
//+------------------------------------------------------------------+
bool CTMKR_DataCollectorService::wait_for_account_data(int timeout_seconds)
{
    if(SDKShouldLogInfo()) Print("SDK Info: Waiting for account data to be available...");
    
    uint tmkr_began = GetTickCount();
    int wait_count = 0;
    
    while(!is_account_data_available())
    {
        if((int)((GetTickCount() - tmkr_began) / 1000) >= timeout_seconds)
        {
            if(SDKShouldLogWarning()) Print("SDK Warning: Timeout waiting for account data after ", timeout_seconds, " seconds");
            return false;
        }
        
        // Note: Sleep() is a no-op in custom indicator context (both MQL4/MQL5).
        // In that case this becomes a busy-wait. The tick counter ends it, whatever the clock is set to.
        Sleep(100);
        wait_count++;
        
        if(wait_count % 10 == 0) // Every second
        {
            if(SDKShouldLogDebug()) Print("SDK Debug: Still waiting for account data... (", wait_count / 10, "s)");
        }
    }
    
    // Account data is now available
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    double equity = AccountInfoDouble(ACCOUNT_EQUITY);
    if(SDKShouldLogInfo()) Print("SDK Info: Account data available. Balance: ", balance, ", Equity: ", equity);
    
    return true;
}

//+------------------------------------------------------------------+
//| Initialize with starting values                                   |
//+------------------------------------------------------------------+
void CTMKR_DataCollectorService::initialize(double initial_balance, double initial_equity)
{
    m_initial_balance = initial_balance;
    m_initial_equity = initial_equity;
    m_peak_balance = initial_balance;
    m_peak_equity = initial_equity;
    m_initialized = true;
}

//+------------------------------------------------------------------+
//| Get static fields matching static_data/v1.json                    |
//| expert_magic_number: pass the EA magic number for robots,         |
//|                      or 0 for indicators (no order tracking).     |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::get_static_fields(long expert_magic_number)
{
    CTMKR_JAVal* static_fields = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(static_fields == NULL) return NULL;

    // Account Information
    add_json_long(static_fields, "account_login", AccountInfoInteger(ACCOUNT_LOGIN));
    add_json_string(static_fields, "account_trade_mode", 
                    get_account_trade_mode_string((int)AccountInfoInteger(ACCOUNT_TRADE_MODE)));
    add_json_long(static_fields, "account_leverage", AccountInfoInteger(ACCOUNT_LEVERAGE));
    add_json_long(static_fields, "account_limit_orders", AccountInfoInteger(ACCOUNT_LIMIT_ORDERS));
    add_json_string(static_fields, "account_margin_so_mode",
                    get_account_margin_so_mode_string((int)AccountInfoInteger(ACCOUNT_MARGIN_SO_MODE)));
    add_json_bool(static_fields, "account_trade_allowed", (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED));
    add_json_bool(static_fields, "account_trade_expert", (bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
    if(TMR_IsAccountPropertyAvailable(ACCOUNT_MARGIN_MODE))
        add_json_string(static_fields, "account_margin_mode",
                        get_account_margin_mode_string((int)AccountInfoInteger(ACCOUNT_MARGIN_MODE)));
    if(TMR_IsAccountPropertyAvailable(ACCOUNT_CURRENCY_DIGITS))
        add_json_long(static_fields, "account_currency_digits", AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS));
    if(TMR_IsAccountPropertyAvailable(ACCOUNT_FIFO_CLOSE))
        add_json_bool(static_fields, "account_fifo_close", (bool)AccountInfoInteger(ACCOUNT_FIFO_CLOSE));
    if(TMR_IsAccountPropertyAvailable(ACCOUNT_HEDGE_ALLOWED))
        add_json_bool(static_fields, "account_hedge_allowed", (bool)AccountInfoInteger(ACCOUNT_HEDGE_ALLOWED));
    add_json_string(static_fields, "account_name", AccountInfoString(ACCOUNT_NAME));
    add_json_string(static_fields, "account_server", AccountInfoString(ACCOUNT_SERVER));
    add_json_string(static_fields, "account_currency", AccountInfoString(ACCOUNT_CURRENCY));
    add_json_string(static_fields, "account_company", AccountInfoString(ACCOUNT_COMPANY));

    // Terminal Information (all properties exist in both MQL4 and MQL5 except TERMINAL_X64)
    add_json_long(static_fields, "terminal_build", TerminalInfoInteger(TERMINAL_BUILD));
    add_json_bool(static_fields, "terminal_community_account", (bool)TerminalInfoInteger(TERMINAL_COMMUNITY_ACCOUNT));
    add_json_bool(static_fields, "terminal_community_connection", (bool)TerminalInfoInteger(TERMINAL_COMMUNITY_CONNECTION));
    add_json_bool(static_fields, "terminal_connected", (bool)TerminalInfoInteger(TERMINAL_CONNECTED));
    add_json_bool(static_fields, "terminal_dlls_allowed", (bool)TerminalInfoInteger(TERMINAL_DLLS_ALLOWED));
    add_json_bool(static_fields, "terminal_trade_allowed", (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
    add_json_bool(static_fields, "terminal_email_enabled", (bool)TerminalInfoInteger(TERMINAL_EMAIL_ENABLED));
    add_json_bool(static_fields, "terminal_ftp_enabled", (bool)TerminalInfoInteger(TERMINAL_FTP_ENABLED));
    add_json_bool(static_fields, "terminal_notifications_enabled", (bool)TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED));
    add_json_long(static_fields, "terminal_maxbars", TerminalInfoInteger(TERMINAL_MAXBARS));
    add_json_bool(static_fields, "terminal_mqid", (bool)TerminalInfoInteger(TERMINAL_MQID));
    add_json_long(static_fields, "terminal_codepage", TerminalInfoInteger(TERMINAL_CODEPAGE));
    add_json_long(static_fields, "terminal_cpu_cores", TerminalInfoInteger(TERMINAL_CPU_CORES));
    add_json_long(static_fields, "terminal_memory_physical", TerminalInfoInteger(TERMINAL_MEMORY_PHYSICAL));
    add_json_long(static_fields, "terminal_memory_total", TerminalInfoInteger(TERMINAL_MEMORY_TOTAL));
    add_json_long(static_fields, "terminal_memory_available", TerminalInfoInteger(TERMINAL_MEMORY_AVAILABLE));
    add_json_long(static_fields, "terminal_memory_used", TerminalInfoInteger(TERMINAL_MEMORY_USED));
    if(TMR_IsTerminalPropertyAvailable(TERMINAL_X64))
        add_json_bool(static_fields, "terminal_x64", (bool)TerminalInfoInteger(TERMINAL_X64));
    add_json_string(static_fields, "terminal_path", TerminalInfoString(TERMINAL_PATH));
    add_json_string(static_fields, "terminal_data_path", TerminalInfoString(TERMINAL_DATA_PATH));
    add_json_string(static_fields, "terminal_commondata_path", TerminalInfoString(TERMINAL_COMMONDATA_PATH));
    add_json_string(static_fields, "terminal_name", TerminalInfoString(TERMINAL_NAME));
    add_json_string(static_fields, "terminal_language", TerminalInfoString(TERMINAL_LANGUAGE));

    // Platform identifier (mt4 or mt5)
    add_json_string(static_fields, "platform", TMR_PLATFORM);

    // MQL Program Information
    add_json_string(static_fields, "mql_program_name", TMR_MQLInfoString(MQL_PROGRAM_NAME));
    add_json_int(static_fields, "mql_program_type", TMR_MQLInfoInteger(MQL_PROGRAM_TYPE));
    add_json_string(static_fields, "mql_program_path", TMR_MQLInfoString(MQL_PROGRAM_PATH));
    add_json_int(static_fields, "mql_trade_allowed", TMR_MQLInfoInteger(MQL_TRADE_ALLOWED));
    add_json_int(static_fields, "mql_optimization", TMR_MQLInfoInteger(MQL_OPTIMIZATION));
    add_json_int(static_fields, "expert_magic", (int)expert_magic_number);

    return static_fields;
}

//+------------------------------------------------------------------+
//| The static fields that a token refresh sends again: the terminal  |
//| can log in to another kind of account while a session runs.       |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::get_refresh_fields()
{
    CTMKR_JAVal* tmkr_fields = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(tmkr_fields == NULL) return NULL;

    add_json_string(tmkr_fields, "account_trade_mode",
                    get_account_trade_mode_string((int)AccountInfoInteger(ACCOUNT_TRADE_MODE)));
    return tmkr_fields;
}

//+------------------------------------------------------------------+
//| Enum conversion helpers                                           |
//+------------------------------------------------------------------+
string CTMKR_DataCollectorService::get_account_trade_mode_string(int tmkr_mode)
{
    switch(tmkr_mode)
    {
        case ACCOUNT_TRADE_MODE_REAL:    return "REAL";
        case ACCOUNT_TRADE_MODE_DEMO:    return "DEMO";
        case ACCOUNT_TRADE_MODE_CONTEST: return "CONTEST";
        default: return "DEMO";
    }
}

string CTMKR_DataCollectorService::get_account_margin_so_mode_string(int tmkr_mode)
{
    switch(tmkr_mode)
    {
        case ACCOUNT_STOPOUT_MODE_PERCENT: return "PERCENT";
        case ACCOUNT_STOPOUT_MODE_MONEY:   return "MONEY";
        default: return "PERCENT";
    }
}

string CTMKR_DataCollectorService::get_account_margin_mode_string(int tmkr_mode)
{
    switch(tmkr_mode)
    {
        case ACCOUNT_MARGIN_MODE_RETAIL_NETTING: return "NETTING";
        case ACCOUNT_MARGIN_MODE_RETAIL_HEDGING: return "HEDGING";
        case ACCOUNT_MARGIN_MODE_EXCHANGE:       return "EXCHANGE";
        default: return "NETTING";
    }
}

//+------------------------------------------------------------------+
//| Get session symbols                                               |
//+------------------------------------------------------------------+
CArrayObj* CTMKR_DataCollectorService::get_session_symbols()
{
    CArrayObj* symbols_list = new CArrayObj();
    if(symbols_list == NULL) return NULL;

    // STRICT REQUIREMENT: Only collect symbols from the "Market Watch" (watchlist)
    // We use SymbolsTotal(true) and SymbolName(i, true) to ensure this.
    // Do NOT change 'true' to 'false' as that would collect ALL available symbols (thousands),
    // causing massive payload size and timeout issues.
    int total_symbols = SymbolsTotal(true);
    if(SDKShouldLogDebug()) Print("SDK Debug: Found ", total_symbols, " symbols in Market Watch (Watchlist).");
    for(int tmkr_i = 0; tmkr_i < total_symbols; tmkr_i++)
    {
        if(tmkr_i % 100 == 0 && SDKShouldLogDebug()) Print("SDK Debug: Processing watchlist symbol ", tmkr_i, " / ", total_symbols);
        string symbol_name = SymbolName(tmkr_i, true);
        CTMKR_SessionSymbol* tmkr_symbol = new CTMKR_SessionSymbol(symbol_name);
        if(tmkr_symbol != NULL)
        {
            tmkr_symbol.populate_data();
            symbols_list.Add(tmkr_symbol);
        }
    }
    return symbols_list;
}

//+------------------------------------------------------------------+
//| Check if account data is available (terminal connected)           |
//+------------------------------------------------------------------+
bool CTMKR_DataCollectorService::is_account_data_available()
{
    // Check if terminal is connected to the trade server
    if(!TerminalInfoInteger(TERMINAL_CONNECTED))
    {
        return false;
    }
    
    // Check if account info is valid (login != 0 means we have account data)
    if(AccountInfoInteger(ACCOUNT_LOGIN) == 0)
    {
        return false;
    }
    
    return true;
}

//+------------------------------------------------------------------+
//| Get dynamic data matching RobotDynamicData schema                 |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::get_dynamic_data()
{
    CTMKR_JAVal* dynamic_data = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(dynamic_data == NULL) return NULL;

    // Check if account data is available
    bool data_available = is_account_data_available();
    
    double current_balance = AccountInfoDouble(ACCOUNT_BALANCE);
    double current_equity = AccountInfoDouble(ACCOUNT_EQUITY);
    double current_margin = AccountInfoDouble(ACCOUNT_MARGIN);
    double current_margin_free = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
    double current_margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

    // Debug: Log the raw values being read
    static uint last_debug_log = 0;
    if(TMR_SecondsSince(last_debug_log) >= 60) // Log every 60 seconds
    {
        if(SDKShouldLogDebug()) Print("SDK Debug: Dynamic data - Connected: ", data_available,
              ", Balance: ", current_balance,
              ", Equity: ", current_equity,
              ", Margin: ", current_margin,
              ", MarginFree: ", current_margin_free,
              ", MarginLevel: ", current_margin_level);
        last_debug_log = GetTickCount();
    }
    
    // If not connected and values are 0, try to wait or warn
    if(!data_available && current_balance == 0)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Terminal not connected or account data not available yet. Values may be 0.");
    }

    add_json_double(dynamic_data, "account_balance", NormalizeDouble(current_balance, 2));
    add_json_double(dynamic_data, "account_equity", NormalizeDouble(current_equity, 2));
    add_json_double(dynamic_data, "account_margin", NormalizeDouble(current_margin, 2));
    add_json_double(dynamic_data, "account_margin_free", NormalizeDouble(current_margin_free, 2));
    add_json_double(dynamic_data, "account_margin_level", NormalizeDouble(current_margin_level, 2));

    double balance_profit = 0.0;
    double equity_profit = 0.0;
    
    if(m_initialized)
    {
        balance_profit = current_balance - m_initial_balance;
        equity_profit = current_equity - m_initial_equity;
    }
    
    add_json_double(dynamic_data, "balance_profit", NormalizeDouble(balance_profit, 2));
    add_json_double(dynamic_data, "equity_profit", NormalizeDouble(equity_profit, 2));

    if(current_balance > m_peak_balance) m_peak_balance = current_balance;
    if(current_equity > m_peak_equity) m_peak_equity = current_equity;
    
    double balance_drawdown = 0.0;
    double equity_drawdown = 0.0;
    
    if(m_peak_balance > 0)
    {
        balance_drawdown = ((m_peak_balance - current_balance) / m_peak_balance) * 100.0;
        if(balance_drawdown < 0) balance_drawdown = 0.0;
    }
    
    if(m_peak_equity > 0)
    {
        equity_drawdown = ((m_peak_equity - current_equity) / m_peak_equity) * 100.0;
        if(equity_drawdown < 0) equity_drawdown = 0.0;
    }
    
    add_json_double(dynamic_data, "balance_drawdown", NormalizeDouble(balance_drawdown, 2));
    add_json_double(dynamic_data, "equity_drawdown", NormalizeDouble(equity_drawdown, 2));

    return dynamic_data;
}

//+------------------------------------------------------------------+
//| Private Helper Implementations                                   |
//+------------------------------------------------------------------+
void CTMKR_DataCollectorService::add_json_string(CTMKR_JAVal* json, string tmkr_key, string tmkr_value)
{
    CTMKR_JAVal* tmkr_val = new CTMKR_JAVal();
    if(tmkr_val == NULL) return;
    tmkr_val.set_string(tmkr_value);
    json.Add(tmkr_key, tmkr_val);
}

void CTMKR_DataCollectorService::add_json_long(CTMKR_JAVal* json, string tmkr_key, long tmkr_value)
{
    CTMKR_JAVal* tmkr_val = new CTMKR_JAVal();
    if(tmkr_val == NULL) return;
    tmkr_val.set_long(tmkr_value);
    json.Add(tmkr_key, tmkr_val);
}

void CTMKR_DataCollectorService::add_json_int(CTMKR_JAVal* json, string tmkr_key, int tmkr_value)
{
    CTMKR_JAVal* tmkr_val = new CTMKR_JAVal();
    if(tmkr_val == NULL) return;
    tmkr_val.set_long((long)tmkr_value);
    json.Add(tmkr_key, tmkr_val);
}

void CTMKR_DataCollectorService::add_json_bool(CTMKR_JAVal* json, string tmkr_key, bool tmkr_value)
{
    CTMKR_JAVal* tmkr_val = new CTMKR_JAVal();
    if(tmkr_val == NULL) return;
    tmkr_val.set_bool(tmkr_value);
    json.Add(tmkr_key, tmkr_val);
}

void CTMKR_DataCollectorService::add_json_double(CTMKR_JAVal* json, string tmkr_key, double tmkr_value)
{
    CTMKR_JAVal* tmkr_val = new CTMKR_JAVal();
    if(tmkr_val == NULL) return;
    tmkr_val.set_double(tmkr_value);
    json.Add(tmkr_key, tmkr_val);
}

//+------------------------------------------------------------------+
//| The slot of position tmkr_id among the first tmkr_count ids, or  |
//| -1. Searched from the newest: a position closes soon after it    |
//| opens in most sessions, so the search is short.                  |
//+------------------------------------------------------------------+
int CTMKR_DataCollectorService::position_slot(const long &tmkr_ids[], int tmkr_count, long tmkr_id)
{
    for(int tmkr_k = tmkr_count - 1; tmkr_k >= 0; tmkr_k--)
        if(tmkr_ids[tmkr_k] == tmkr_id) return tmkr_k;
    return -1;
}

//+------------------------------------------------------------------+
//| Is tmkr_value in the ascending list tmkr_sorted?                  |
//+------------------------------------------------------------------+
bool CTMKR_DataCollectorService::is_listed(const long &tmkr_sorted[], long tmkr_value)
{
    int tmkr_low  = 0;
    int tmkr_high = ArraySize(tmkr_sorted) - 1;
    while(tmkr_low <= tmkr_high)
    {
        int tmkr_mid = (tmkr_low + tmkr_high) / 2;
        if(tmkr_sorted[tmkr_mid] == tmkr_value) return true;
        if(tmkr_sorted[tmkr_mid] < tmkr_value) tmkr_low = tmkr_mid + 1;
        else tmkr_high = tmkr_mid - 1;
    }
    return false;
}

#ifdef __MQL5__
string CTMKR_DataCollectorService::get_deal_entry_string(int tmkr_entry)
{
    switch(tmkr_entry)
    {
        case DEAL_ENTRY_IN:     return "in";
        case DEAL_ENTRY_OUT:    return "out";
        case DEAL_ENTRY_INOUT:  return "inout";
        case DEAL_ENTRY_OUT_BY: return "out_by";
        default: return "unknown";
    }
}

string CTMKR_DataCollectorService::get_deal_reason_string(int tmkr_reason)
{
    switch(tmkr_reason)
    {
        case DEAL_REASON_CLIENT:   return "client";
        case DEAL_REASON_MOBILE:   return "mobile";
        case DEAL_REASON_WEB:      return "web";
        case DEAL_REASON_EXPERT:   return "expert";
        case DEAL_REASON_SL:       return "sl";
        case DEAL_REASON_TP:       return "tp";
        case DEAL_REASON_SO:       return "so";
        case DEAL_REASON_ROLLOVER: return "rollover";
        case DEAL_REASON_VMARGIN:  return "vmargin";
        case DEAL_REASON_SPLIT:    return "split";
        default: return "unknown";
    }
}
#endif

//+------------------------------------------------------------------+
//| The session's own deals, one row each, in the history's order.   |
//| A deal belongs to the session when it carries the robot's magic  |
//| number and happened at or after the session started (server      |
//| time). A ticket in tmkr_skip (ascending) is left out. Returns the|
//| number of rows.                                                  |
//| MQL4 has orders, not deals: a closed order is one row, the exit  |
//| deal MQL5 would have recorded for it. So its side is the opposite|
//| of the order's, its position is the order, its commission covers |
//| both sides, it has no fee, and no reason is known for it.        |
//+------------------------------------------------------------------+
int CTMKR_DataCollectorService::read_session_deals(long tmkr_magic, datetime tmkr_started_at,
                                                    const long &tmkr_skip[], STMKR_DealRow &tmkr_rows[])
{
    int tmkr_count = 0;
    ArrayResize(tmkr_rows, 0);

#ifdef __MQL5__
    if(!HistorySelect(tmkr_started_at, TimeCurrent() + 3600)) return 0;
    int tmkr_total = HistoryDealsTotal();
    for(int tmkr_i = 0; tmkr_i < tmkr_total; tmkr_i++)
    {
        ulong tmkr_ticket = HistoryDealGetTicket(tmkr_i);
        if(tmkr_ticket == 0) continue;
        if(HistoryDealGetInteger(tmkr_ticket, DEAL_MAGIC) != tmkr_magic) continue;
        long tmkr_type = HistoryDealGetInteger(tmkr_ticket, DEAL_TYPE);
        if(tmkr_type != DEAL_TYPE_BUY && tmkr_type != DEAL_TYPE_SELL) continue;   // not a balance operation
        if(is_listed(tmkr_skip, (long)tmkr_ticket)) continue;

        ArrayResize(tmkr_rows, tmkr_count + 1, tmkr_count + 256);
        tmkr_rows[tmkr_count].ticket      = (long)tmkr_ticket;
        tmkr_rows[tmkr_count].time        = (datetime)HistoryDealGetInteger(tmkr_ticket, DEAL_TIME);
        tmkr_rows[tmkr_count].symbol      = HistoryDealGetString(tmkr_ticket, DEAL_SYMBOL);
        tmkr_rows[tmkr_count].type        = (tmkr_type == DEAL_TYPE_BUY) ? "buy" : "sell";
        tmkr_rows[tmkr_count].entry       = get_deal_entry_string((int)HistoryDealGetInteger(tmkr_ticket, DEAL_ENTRY));
        tmkr_rows[tmkr_count].volume      = HistoryDealGetDouble(tmkr_ticket, DEAL_VOLUME);
        tmkr_rows[tmkr_count].price       = HistoryDealGetDouble(tmkr_ticket, DEAL_PRICE);
        tmkr_rows[tmkr_count].commission  = HistoryDealGetDouble(tmkr_ticket, DEAL_COMMISSION);
        tmkr_rows[tmkr_count].swap        = HistoryDealGetDouble(tmkr_ticket, DEAL_SWAP);
        tmkr_rows[tmkr_count].fee         = HistoryDealGetDouble(tmkr_ticket, DEAL_FEE);
        tmkr_rows[tmkr_count].profit      = HistoryDealGetDouble(tmkr_ticket, DEAL_PROFIT);
        tmkr_rows[tmkr_count].position_id = HistoryDealGetInteger(tmkr_ticket, DEAL_POSITION_ID);
        tmkr_rows[tmkr_count].reason      = get_deal_reason_string((int)HistoryDealGetInteger(tmkr_ticket, DEAL_REASON));
        tmkr_count++;
    }
#endif
#ifdef __MQL4__
    int tmkr_total = OrdersHistoryTotal();
    for(int tmkr_i = 0; tmkr_i < tmkr_total; tmkr_i++)
    {
        if(!OrderSelect(tmkr_i, SELECT_BY_POS, MODE_HISTORY)) continue;
        if(OrderMagicNumber() != tmkr_magic) continue;
        if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;   // not cancelled pending orders
        if(OrderCloseTime() < tmkr_started_at) continue;
        if(is_listed(tmkr_skip, OrderTicket())) continue;

        ArrayResize(tmkr_rows, tmkr_count + 1, tmkr_count + 256);
        tmkr_rows[tmkr_count].ticket      = OrderTicket();
        tmkr_rows[tmkr_count].time        = OrderCloseTime();
        tmkr_rows[tmkr_count].symbol      = OrderSymbol();
        tmkr_rows[tmkr_count].type        = (OrderType() == OP_BUY) ? "sell" : "buy";
        tmkr_rows[tmkr_count].entry       = "out";
        tmkr_rows[tmkr_count].volume      = OrderLots();
        tmkr_rows[tmkr_count].price       = OrderClosePrice();
        tmkr_rows[tmkr_count].commission  = OrderCommission();
        tmkr_rows[tmkr_count].swap        = OrderSwap();
        tmkr_rows[tmkr_count].fee         = 0.0;
        tmkr_rows[tmkr_count].profit      = OrderProfit();
        tmkr_rows[tmkr_count].position_id = OrderTicket();
        tmkr_rows[tmkr_count].reason      = "unknown";
        tmkr_count++;
    }
#endif

    return tmkr_count;
}

//+------------------------------------------------------------------+
//| A session's own trades, counted into its final stats             |
//| (POST /robot/end, final_stats), from the rows of                 |
//| read_session_deals(). total_trades counts the exit               |
//| deals (MQL5: DEAL_ENTRY_OUT, _INOUT, _OUT_BY; MQL4: closed market|
//| orders). A deal's net is profit + swap + commission, plus the fee|
//| on MQL5 (DEAL_FEE). A trade wins or loses by its result: on MQL5 |
//| its exit deal's net plus its share, by volume, of the commission |
//| and fee its position paid on entry (a reversal pays both sides in|
//| its own deal); an MQL4 order's commission covers both sides      |
//| (sdk-mql5-lib #30). total_pnl is the net of every session deal,  |
//| and max_drawdown the deepest fall of that running total below its|
//| peak, in time order. MQL4 reads the closed orders the terminal's |
//| account history holds, so an order outside the period that tab   |
//| shows is not counted. An indicator (magic 0) or a session that   |
//| never started counts no trades.                                  |
//+------------------------------------------------------------------+
void CTMKR_DataCollectorService::collect_session_stats(CTMKR_FinalStats* tmkr_stats, long tmkr_magic,
                                                        datetime tmkr_started_at)
{
    if(CheckPointer(tmkr_stats) == POINTER_INVALID || tmkr_started_at <= 0) return;

    datetime tmkr_now = TimeCurrent();
    long tmkr_seconds = 0;
    if(tmkr_now > tmkr_started_at) tmkr_seconds = (long)(tmkr_now - tmkr_started_at);
    tmkr_stats.set_session_duration_minutes((int)(tmkr_seconds / 60));
    if(tmkr_magic == 0) return;

    int    tmkr_closed = 0;
    int    tmkr_won    = 0;
    int    tmkr_lost   = 0;
    double tmkr_pnl    = 0.0;
    STMKR_DealRow tmkr_deals[];
    long   tmkr_none[];                  // every deal counts: no ticket to skip
    int    tmkr_count = read_session_deals(tmkr_magic, tmkr_started_at, tmkr_none, tmkr_deals);
    const int tmkr_max_rows = 1048575;   // 2^20 - 1: the row number must fit under the shift below

    // What each position paid on entry (commission + fee) and its entry volume, read before any
    // exit: the history list is not guaranteed to be in time order (sdk-mql5-lib #30). MQL4 has no
    // entry rows; an order's commission covers both sides.
    long   tmkr_pos_ids[];
    double tmkr_pos_costs[];
    double tmkr_pos_volumes[];
    int    tmkr_positions = 0;
    for(int tmkr_i = 0; tmkr_i < tmkr_count; tmkr_i++)
    {
        if(tmkr_deals[tmkr_i].entry != "in") continue;

        int tmkr_slot = position_slot(tmkr_pos_ids, tmkr_positions, tmkr_deals[tmkr_i].position_id);
        if(tmkr_slot < 0)
        {
            if(tmkr_positions >= tmkr_max_rows) continue;
            tmkr_slot = tmkr_positions;
            tmkr_positions++;
            ArrayResize(tmkr_pos_ids, tmkr_positions, 256);
            ArrayResize(tmkr_pos_costs, tmkr_positions, 256);
            ArrayResize(tmkr_pos_volumes, tmkr_positions, 256);
            tmkr_pos_ids[tmkr_slot]     = tmkr_deals[tmkr_i].position_id;
            tmkr_pos_costs[tmkr_slot]   = 0.0;
            tmkr_pos_volumes[tmkr_slot] = 0.0;
        }
        tmkr_pos_costs[tmkr_slot]   += tmkr_deals[tmkr_i].commission + tmkr_deals[tmkr_i].fee;
        tmkr_pos_volumes[tmkr_slot] += tmkr_deals[tmkr_i].volume;
    }

    // tmkr_keys[n] = deal time << 20 | n, so a single ArraySort orders the deals by time (the
    // history list is not guaranteed to be in time order).
    int    tmkr_rows = MathMin(tmkr_count, tmkr_max_rows);
    long   tmkr_keys[];
    double tmkr_nets[];
    ArrayResize(tmkr_keys, tmkr_rows);
    ArrayResize(tmkr_nets, tmkr_rows);
    for(int tmkr_n = 0; tmkr_n < tmkr_count; tmkr_n++)
    {
        double tmkr_net = tmkr_deals[tmkr_n].profit
                        + tmkr_deals[tmkr_n].swap
                        + tmkr_deals[tmkr_n].commission
                        + tmkr_deals[tmkr_n].fee;
        tmkr_pnl += tmkr_net;
        if(tmkr_n < tmkr_rows)
        {
            tmkr_keys[tmkr_n] = ((long)tmkr_deals[tmkr_n].time << 20) | tmkr_n;
            tmkr_nets[tmkr_n] = tmkr_net;
        }

        string tmkr_entry = tmkr_deals[tmkr_n].entry;
        if(tmkr_entry != "out" && tmkr_entry != "inout" && tmkr_entry != "out_by") continue;
        tmkr_closed++;
        // The trade's result: this exit's net plus its volume's share of what the position paid
        // on entry. A reversal (inout) pays both sides in its own deal.
        double tmkr_result = tmkr_net;
        if(tmkr_entry != "inout")
        {
            int tmkr_paid = position_slot(tmkr_pos_ids, tmkr_positions, tmkr_deals[tmkr_n].position_id);
            if(tmkr_paid >= 0 && tmkr_pos_volumes[tmkr_paid] > 0.0)
            {
                double tmkr_share = tmkr_deals[tmkr_n].volume / tmkr_pos_volumes[tmkr_paid];
                if(tmkr_share > 1.0) tmkr_share = 1.0;
                tmkr_result += tmkr_pos_costs[tmkr_paid] * tmkr_share;
            }
        }
        if(tmkr_result > 0.0) tmkr_won++;
        else if(tmkr_result < 0.0) tmkr_lost++;
    }

    double tmkr_running  = 0.0;
    double tmkr_peak     = 0.0;
    double tmkr_drawdown = 0.0;
    if(tmkr_rows > 0) ArraySort(tmkr_keys);
    for(int tmkr_k = 0; tmkr_k < tmkr_rows; tmkr_k++)
    {
        tmkr_running += tmkr_nets[(int)(tmkr_keys[tmkr_k] & 0xFFFFF)];
        if(tmkr_running > tmkr_peak) tmkr_peak = tmkr_running;
        if(tmkr_peak - tmkr_running > tmkr_drawdown) tmkr_drawdown = tmkr_peak - tmkr_running;
    }

    tmkr_stats.set_total_trades(tmkr_closed);
    tmkr_stats.set_winning_trades(tmkr_won);
    tmkr_stats.set_losing_trades(tmkr_lost);
    tmkr_stats.set_total_pnl(tmkr_pnl);
    tmkr_stats.set_max_drawdown(tmkr_drawdown);
}

//+------------------------------------------------------------------+
//| One deal of the trade report. These thirteen fields are the ones |
//| the customer agreed to; a new one needs their agreement first.   |
//| Tickets are strings: a JSON number is exact only up to 2^53.     |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::deal_to_json(const STMKR_DealRow &tmkr_deal)
{
    CTMKR_JAVal* tmkr_json = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(tmkr_json == NULL) return NULL;

    string tmkr_time = TimeToString(tmkr_deal.time, TIME_DATE|TIME_SECONDS);   // "yyyy.mm.dd hh:mi:ss"
    StringReplace(tmkr_time, ".", "-");
    StringReplace(tmkr_time, " ", "T");

    add_json_string(tmkr_json, "ticket", IntegerToString(tmkr_deal.ticket));
    add_json_string(tmkr_json, "time", tmkr_time);
    add_json_string(tmkr_json, "symbol", tmkr_deal.symbol);
    add_json_string(tmkr_json, "type", tmkr_deal.type);
    add_json_string(tmkr_json, "entry", tmkr_deal.entry);
    add_json_double(tmkr_json, "volume", tmkr_deal.volume);
    add_json_double(tmkr_json, "price", tmkr_deal.price);
    add_json_double(tmkr_json, "commission", tmkr_deal.commission);
    add_json_double(tmkr_json, "swap", tmkr_deal.swap);
    add_json_double(tmkr_json, "fee", tmkr_deal.fee);
    add_json_double(tmkr_json, "profit", tmkr_deal.profit);
    add_json_string(tmkr_json, "position_id", IntegerToString(tmkr_deal.position_id));
    add_json_string(tmkr_json, "reason", tmkr_deal.reason);
    return tmkr_json;
}

//+------------------------------------------------------------------+
//| The session's deals the server does not hold yet, as JSON: the   |
//| tmkr_limit lowest tickets, ascending. tmkr_stored lists the       |
//| tickets it holds (ascending); tmkr_sent receives the tickets of  |
//| the rows returned. A list, not the highest stored ticket alone:  |
//| MetaTrader 4 numbers an order when it opens, so an order held for |
//| days closes with a lower ticket than deals already stored.       |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::collect_new_deals(long tmkr_magic, datetime tmkr_started_at,
                                                             const long &tmkr_stored[], int tmkr_limit,
                                                             long &tmkr_sent[])
{
    ArrayResize(tmkr_sent, 0);
    CTMKR_JAVal* tmkr_list = new CTMKR_JAVal(TMKR_JA_ARRAY);
    if(tmkr_list == NULL) return NULL;

    STMKR_DealRow tmkr_deals[];
    int  tmkr_count = read_session_deals(tmkr_magic, tmkr_started_at, tmkr_stored, tmkr_deals);
    long tmkr_last  = 0;
    for(int tmkr_n = 0; tmkr_n < tmkr_limit; tmkr_n++)
    {
        int tmkr_next = -1;   // the lowest ticket above the last one taken
        for(int tmkr_i = 0; tmkr_i < tmkr_count; tmkr_i++)
        {
            if(tmkr_deals[tmkr_i].ticket <= tmkr_last) continue;
            if(tmkr_next < 0 || tmkr_deals[tmkr_i].ticket < tmkr_deals[tmkr_next].ticket) tmkr_next = tmkr_i;
        }
        if(tmkr_next < 0) break;

        CTMKR_JAVal* tmkr_row = deal_to_json(tmkr_deals[tmkr_next]);
        if(tmkr_row == NULL) break;
        tmkr_list.Add(tmkr_row);
        tmkr_last = tmkr_deals[tmkr_next].ticket;
        ArrayResize(tmkr_sent, tmkr_n + 1);
        tmkr_sent[tmkr_n] = tmkr_last;
    }
    return tmkr_list;
}

//+------------------------------------------------------------------+
//| One open position of the trade report: six agreed fields.        |
//+------------------------------------------------------------------+
void CTMKR_DataCollectorService::add_position(CTMKR_JAVal* tmkr_list, long tmkr_ticket, string tmkr_symbol,
                                                bool tmkr_is_buy, double tmkr_volume, double tmkr_open_price,
                                                double tmkr_profit)
{
    CTMKR_JAVal* tmkr_json = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(tmkr_json == NULL) return;
    add_json_string(tmkr_json, "ticket", IntegerToString(tmkr_ticket));
    add_json_string(tmkr_json, "symbol", tmkr_symbol);
    add_json_string(tmkr_json, "type", tmkr_is_buy ? "buy" : "sell");
    add_json_double(tmkr_json, "volume", tmkr_volume);
    add_json_double(tmkr_json, "open_price", tmkr_open_price);
    add_json_double(tmkr_json, "profit", tmkr_profit);
    tmkr_list.Add(tmkr_json);
}

#ifdef __MQL5__
//+------------------------------------------------------------------+
//| A netting account has one position per symbol, whoever trades it. |
//| Does somebody else hold a part of this one? Its deals tell, in   |
//| time order: an entry adds to it, and a reversal closes all of it |
//| and opens the other side. Without its deals: maybe, so true.     |
//+------------------------------------------------------------------+
bool CTMKR_DataCollectorService::is_shared_position(long tmkr_position_id, long tmkr_magic)
{
    if(!HistorySelectByPosition(tmkr_position_id)) return true;
    int  tmkr_total  = HistoryDealsTotal();
    bool tmkr_shared = (tmkr_total == 0);
    for(int tmkr_i = 0; tmkr_i < tmkr_total; tmkr_i++)
    {
        ulong tmkr_ticket = HistoryDealGetTicket(tmkr_i);
        if(tmkr_ticket == 0) return true;
        bool tmkr_own   = (HistoryDealGetInteger(tmkr_ticket, DEAL_MAGIC) == tmkr_magic);
        long tmkr_entry = HistoryDealGetInteger(tmkr_ticket, DEAL_ENTRY);
        if(tmkr_entry == DEAL_ENTRY_INOUT) tmkr_shared = !tmkr_own;
        else if(tmkr_entry == DEAL_ENTRY_IN && !tmkr_own) tmkr_shared = true;
    }
    return tmkr_shared;
}
#endif

//+------------------------------------------------------------------+
//| The robot's own open positions, as JSON, at most tmkr_limit of   |
//| them. Whenever they were opened: the session does not limit them. |
//| On a netting account a position it shares is left out: its volume|
//| and profit are not the robot's alone.                            |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_DataCollectorService::collect_open_positions(long tmkr_magic, int tmkr_limit)
{
    CTMKR_JAVal* tmkr_list = new CTMKR_JAVal(TMKR_JA_ARRAY);
    if(tmkr_list == NULL) return NULL;
    int tmkr_count = 0;

#ifdef __MQL5__
    bool tmkr_netting = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
    int tmkr_total = PositionsTotal();
    for(int tmkr_i = 0; tmkr_i < tmkr_total && tmkr_count < tmkr_limit; tmkr_i++)
    {
        ulong tmkr_ticket = PositionGetTicket(tmkr_i);   // and selects it for the reads below
        if(tmkr_ticket == 0) continue;
        if(PositionGetInteger(POSITION_MAGIC) != tmkr_magic) continue;
        if(tmkr_netting && is_shared_position(PositionGetInteger(POSITION_IDENTIFIER), tmkr_magic)) continue;
        add_position(tmkr_list, (long)tmkr_ticket, PositionGetString(POSITION_SYMBOL),
                     PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY, PositionGetDouble(POSITION_VOLUME),
                     PositionGetDouble(POSITION_PRICE_OPEN), PositionGetDouble(POSITION_PROFIT));
        tmkr_count++;
    }
#endif
#ifdef __MQL4__
    int tmkr_total = OrdersTotal();
    for(int tmkr_i = 0; tmkr_i < tmkr_total && tmkr_count < tmkr_limit; tmkr_i++)
    {
        if(!OrderSelect(tmkr_i, SELECT_BY_POS, MODE_TRADES)) continue;
        if(OrderMagicNumber() != tmkr_magic) continue;
        if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;   // a pending order is not a position
        add_position(tmkr_list, OrderTicket(), OrderSymbol(), OrderType() == OP_BUY, OrderLots(),
                     OrderOpenPrice(), OrderProfit());
        tmkr_count++;
    }
#endif

    return tmkr_list;
}

#endif
//+------------------------------------------------------------------+

