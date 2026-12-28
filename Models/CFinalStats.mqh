//+------------------------------------------------------------------+
//|                                                  CFinalStats.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CFINAL_STATS_MQH
#define TMKR_CFINAL_STATS_MQH

#include <Object.mqh>
#include "../Services/Json.mqh"

/**
 * Why a session ended: the six values of `reason` on POST /robot/end
 * (aws contracts/api/robot/components/robot-end.yaml, RobotEndRequest). The detail
 * (the MetaTrader deinit code, the server's own words) travels in
 * final_stats.shutdown_reason. SDK <= 1.4.4 sent that free text as `reason`.
 */
enum ENUM_TMKR_END_REASON
{
    TMKR_END_NORMAL_SHUTDOWN      = 0, // the program ended itself, or the terminal closed
    TMKR_END_ERROR_SHUTDOWN       = 1, // an error ended it (lost connection, failed init)
    TMKR_END_MAINTENANCE_SHUTDOWN = 2, // system maintenance
    TMKR_END_USER_REQUEST         = 3, // a person ended it, here or through the platform
    TMKR_END_LICENSE_EXPIRED      = 4, // the licence ended
    TMKR_END_SYSTEM_ERROR         = 5  // a system-level error
};

//+------------------------------------------------------------------+
//| The wire value of an end reason                                   |
//+------------------------------------------------------------------+
string TMKREndReasonName(ENUM_TMKR_END_REASON tmkr_reason)
{
    switch(tmkr_reason)
    {
        case TMKR_END_ERROR_SHUTDOWN:       return "error_shutdown";
        case TMKR_END_MAINTENANCE_SHUTDOWN: return "maintenance_shutdown";
        case TMKR_END_USER_REQUEST:         return "user_request";
        case TMKR_END_LICENSE_EXPIRED:      return "license_expired";
        case TMKR_END_SYSTEM_ERROR:         return "system_error";
    }
    return "normal_shutdown";
}

//+------------------------------------------------------------------+
//| The end reason for an OnDeinit() reason code                      |
//+------------------------------------------------------------------+
ENUM_TMKR_END_REASON TMKREndReasonForDeinit(const int tmkr_deinit_reason)
{
    switch(tmkr_deinit_reason)
    {
        case REASON_PROGRAM:    // the program removed itself (ExpertRemove)
        case REASON_CLOSE:      // the terminal is closing
            return TMKR_END_NORMAL_SHUTDOWN;
        case REASON_INITFAILED: // OnInit() failed after the session had started
            return TMKR_END_ERROR_SHUTDOWN;
    }
    // Removed from the chart, recompiled, chart closed or changed, inputs edited,
    // account switched, template applied: a person ended this run.
    return TMKR_END_USER_REQUEST;
}

/**
 * @class CFinalStats
 * @brief Represents the final trading statistics for a session.
 *
 * This class encapsulates all performance metrics and session details
 * that are sent to the server when a trading session is terminated via
 * the `/end` endpoint.
 */
class CTMKR_FinalStats : public CObject 
{
private:
    int m_total_trades;
    int m_winning_trades;
    int m_losing_trades;
    double m_total_pnl;
    double m_max_drawdown;
    int m_session_duration_minutes;
    string m_last_error;
    string m_shutdown_reason;

public:
    CTMKR_FinalStats();
    ~CTMKR_FinalStats();

    void set_total_trades(int total_trades);
    void set_winning_trades(int winning_trades);
    void set_losing_trades(int losing_trades);
    void set_total_pnl(double total_pnl);
    void set_max_drawdown(double max_drawdown);
    void set_session_duration_minutes(int duration);
    void set_last_error(string last_error);
    void set_shutdown_reason(string tmkr_reason);
    string get_shutdown_reason() const;

    CTMKR_JAVal* to_json();
};

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_FinalStats::CTMKR_FinalStats()
{
    m_total_trades = 0;
    m_winning_trades = 0;
    m_losing_trades = 0;
    m_total_pnl = 0.0;
    m_max_drawdown = 0.0;
    m_session_duration_minutes = 0;
    m_last_error = "";
    m_shutdown_reason = "";
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_FinalStats::~CTMKR_FinalStats()
{
}

//+------------------------------------------------------------------+
//| Setters                                                           |
//+------------------------------------------------------------------+
void CTMKR_FinalStats::set_total_trades(int total_trades) { m_total_trades = total_trades; }
void CTMKR_FinalStats::set_winning_trades(int winning_trades) { m_winning_trades = winning_trades; }
void CTMKR_FinalStats::set_losing_trades(int losing_trades) { m_losing_trades = losing_trades; }
void CTMKR_FinalStats::set_total_pnl(double total_pnl) { m_total_pnl = total_pnl; }
void CTMKR_FinalStats::set_max_drawdown(double max_drawdown) { m_max_drawdown = max_drawdown; }
void CTMKR_FinalStats::set_session_duration_minutes(int duration) { m_session_duration_minutes = duration; }
void CTMKR_FinalStats::set_last_error(string last_error) { m_last_error = last_error; }
void CTMKR_FinalStats::set_shutdown_reason(string tmkr_reason) { m_shutdown_reason = tmkr_reason; }
string CTMKR_FinalStats::get_shutdown_reason() const { return m_shutdown_reason; }

//+------------------------------------------------------------------+
//| Convert to JSON                                                   |
//+------------------------------------------------------------------+
CTMKR_JAVal* CTMKR_FinalStats::to_json()
{
    CTMKR_JAVal* json = new CTMKR_JAVal(TMKR_JA_OBJECT);
    if(json == NULL) return NULL;

    CTMKR_JAVal* total_trades_val = new CTMKR_JAVal();
    total_trades_val.set_long(m_total_trades);
    json.Add("total_trades", total_trades_val);
    
    CTMKR_JAVal* winning_trades_val = new CTMKR_JAVal();
    winning_trades_val.set_long(m_winning_trades);
    json.Add("winning_trades", winning_trades_val);

    CTMKR_JAVal* losing_trades_val = new CTMKR_JAVal();
    losing_trades_val.set_long(m_losing_trades);
    json.Add("losing_trades", losing_trades_val);

    CTMKR_JAVal* total_pnl_val = new CTMKR_JAVal();
    total_pnl_val.set_double(m_total_pnl);
    json.Add("total_pnl", total_pnl_val);

    CTMKR_JAVal* max_drawdown_val = new CTMKR_JAVal();
    max_drawdown_val.set_double(m_max_drawdown);
    json.Add("max_drawdown", max_drawdown_val);

    CTMKR_JAVal* duration_val = new CTMKR_JAVal();
    duration_val.set_long(m_session_duration_minutes);
    json.Add("session_duration_minutes", duration_val);

    CTMKR_JAVal* last_error_val = new CTMKR_JAVal();
    last_error_val.set_string(m_last_error);
    json.Add("last_error", last_error_val);

    CTMKR_JAVal* shutdown_reason_val = new CTMKR_JAVal();
    shutdown_reason_val.set_string(m_shutdown_reason);
    json.Add("shutdown_reason", shutdown_reason_val);

    return json;
}

#endif
//+------------------------------------------------------------------+

