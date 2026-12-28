//+------------------------------------------------------------------+
//|                                                  CSDKOptions.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CSDK_OPTIONS_MQH
#define TMKR_CSDK_OPTIONS_MQH

#include "CSDKConstants.mqh"
#include "../Utils/CSDKLogger.mqh"

//--- Constants for token refresh thresholds
#define TMKR_MIN_REFRESH_THRESHOLD  60
#define TMKR_MAX_REFRESH_THRESHOLD  3600
// v1.3.1: aligned with TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD — the old value
// (300) equalled the backend's token lifetime, the immediate-refresh footgun.
#define TMKR_DEFAULT_REFRESH_THRESHOLD TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD

/**
 * @class CSDKOptions
 * @brief Configuration options for SDK features and behavior.
 *
 * Encapsulates all SDK configuration including product type, feature toggles,
 * and token management settings.
 *
 * Key rule: config and symbol change requests are always disabled for
 * PRODUCT_TYPE_INDICATOR and cannot be re-enabled.
 */
class CTMKR_Options
{
private:
    ENUM_TMKR_PRODUCT_TYPE m_product_type;
    bool m_enable_config_change_requests;
    bool m_enable_symbol_change_requests;
    int  m_token_refresh_threshold_seconds;
    int  m_max_heartbeat_failure_intervals;

public:
    CTMKR_Options();
    ~CTMKR_Options();
    
    void set_product_type(ENUM_TMKR_PRODUCT_TYPE tmkr_type);
    ENUM_TMKR_PRODUCT_TYPE get_product_type() const;
    bool is_indicator() const;
    bool is_robot() const;
    
    void set_enable_config_change_requests(bool enable);
    bool is_config_change_requests_enabled() const;
    
    void set_enable_symbol_change_requests(bool enable);
    bool is_symbol_change_requests_enabled() const;
    
    void set_token_refresh_threshold_seconds(int seconds);
    int get_token_refresh_threshold_seconds() const;
    
    void set_max_heartbeat_failure_intervals(int intervals);
    int get_max_heartbeat_failure_intervals() const;
    
    CTMKR_Options* clone() const;
    void print_options() const;
};

//+------------------------------------------------------------------+
//| Constructor                                                       |
//+------------------------------------------------------------------+
CTMKR_Options::CTMKR_Options()
{
    m_product_type = PRODUCT_TYPE_ROBOT;
    m_enable_config_change_requests = true;
    m_enable_symbol_change_requests = true;
    m_token_refresh_threshold_seconds = TMKR_DEFAULT_REFRESH_THRESHOLD;
    m_max_heartbeat_failure_intervals = TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS;
}

//+------------------------------------------------------------------+
//| Destructor                                                        |
//+------------------------------------------------------------------+
CTMKR_Options::~CTMKR_Options()
{
}

//+------------------------------------------------------------------+
//| Product type                                                      |
//+------------------------------------------------------------------+
void CTMKR_Options::set_product_type(ENUM_TMKR_PRODUCT_TYPE tmkr_type)
{
    m_product_type = tmkr_type;
    if(tmkr_type == PRODUCT_TYPE_INDICATOR)
    {
        // Indicators never support remote config or symbol changes — enforce immediately.
        m_enable_config_change_requests = false;
        m_enable_symbol_change_requests = false;
        if(SDKShouldLogInfo()) Print("SDK Info: Product type set to INDICATOR. ",
              "Config and symbol change requests are permanently disabled.");
    }
}

ENUM_TMKR_PRODUCT_TYPE CTMKR_Options::get_product_type() const
{
    return m_product_type;
}

bool CTMKR_Options::is_indicator() const
{
    return m_product_type == PRODUCT_TYPE_INDICATOR;
}

bool CTMKR_Options::is_robot() const
{
    return m_product_type == PRODUCT_TYPE_ROBOT;
}

//+------------------------------------------------------------------+
//| Config change requests toggle                                     |
//+------------------------------------------------------------------+
void CTMKR_Options::set_enable_config_change_requests(bool enable)
{
    if(m_product_type == PRODUCT_TYPE_INDICATOR)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Config change requests cannot be enabled for INDICATOR product type. Ignored.");
        return;
    }
    m_enable_config_change_requests = enable;
    if(!enable)
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Configuration change requests DISABLED. ",
              "Server config change requests will be rejected.");
    }
}

bool CTMKR_Options::is_config_change_requests_enabled() const
{
    return m_enable_config_change_requests;
}

//+------------------------------------------------------------------+
//| Symbol change requests toggle                                     |
//+------------------------------------------------------------------+
void CTMKR_Options::set_enable_symbol_change_requests(bool enable)
{
    if(m_product_type == PRODUCT_TYPE_INDICATOR)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Symbol change requests cannot be enabled for INDICATOR product type. Ignored.");
        return;
    }
    m_enable_symbol_change_requests = enable;
    if(!enable)
    {
        if(SDKShouldLogInfo()) Print("SDK Info: Symbol change requests DISABLED. ",
              "Server symbol change requests will be ignored.");
    }
}

bool CTMKR_Options::is_symbol_change_requests_enabled() const
{
    return m_enable_symbol_change_requests;
}

//+------------------------------------------------------------------+
//| Token refresh threshold                                           |
//+------------------------------------------------------------------+
void CTMKR_Options::set_token_refresh_threshold_seconds(int seconds)
{
    if(seconds < TMKR_MIN_REFRESH_THRESHOLD)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Token refresh threshold too low. ",
              "Setting to minimum: ", TMKR_MIN_REFRESH_THRESHOLD, " seconds.");
        seconds = TMKR_MIN_REFRESH_THRESHOLD;
    }
    else if(seconds > TMKR_MAX_REFRESH_THRESHOLD)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Token refresh threshold too high. ",
              "Setting to maximum: ", TMKR_MAX_REFRESH_THRESHOLD, " seconds.");
        seconds = TMKR_MAX_REFRESH_THRESHOLD;
    }
    
    m_token_refresh_threshold_seconds = seconds;
}

int CTMKR_Options::get_token_refresh_threshold_seconds() const
{
    return m_token_refresh_threshold_seconds;
}

//+------------------------------------------------------------------+
//| Max heartbeat failure intervals (connection-lost removal)          |
//+------------------------------------------------------------------+
void CTMKR_Options::set_max_heartbeat_failure_intervals(int intervals)
{
    if(intervals < 1)
    {
        if(SDKShouldLogWarning()) Print("SDK Warning: Max heartbeat failure intervals must be at least 1. Setting to 1.");
        intervals = 1;
    }
    m_max_heartbeat_failure_intervals = intervals;
}

int CTMKR_Options::get_max_heartbeat_failure_intervals() const
{
    return m_max_heartbeat_failure_intervals;
}

//+------------------------------------------------------------------+
//| Clone                                                             |
//+------------------------------------------------------------------+
CTMKR_Options* CTMKR_Options::clone() const
{
    CTMKR_Options* copy = new CTMKR_Options();
    if(copy != NULL)
    {
        copy.m_product_type = m_product_type;
        copy.m_enable_config_change_requests = m_enable_config_change_requests;
        copy.m_enable_symbol_change_requests = m_enable_symbol_change_requests;
        copy.m_token_refresh_threshold_seconds = m_token_refresh_threshold_seconds;
        copy.m_max_heartbeat_failure_intervals = m_max_heartbeat_failure_intervals;
    }
    return copy;
}

//+------------------------------------------------------------------+
//| Print options                                                     |
//+------------------------------------------------------------------+
void CTMKR_Options::print_options() const
{
    if(!SDKShouldLogInfo()) return;
    Print("=== SDK Options ===");
    Print("  Product type: ", (m_product_type == PRODUCT_TYPE_INDICATOR) ? "INDICATOR" : "ROBOT");
    Print("  Config change requests: ", m_enable_config_change_requests ? "ENABLED" : "DISABLED");
    Print("  Symbol change requests: ", m_enable_symbol_change_requests ? "ENABLED" : "DISABLED");
    Print("  Token refresh threshold: ", m_token_refresh_threshold_seconds, " seconds");
    Print("  Max heartbeat failure intervals: ", m_max_heartbeat_failure_intervals, " (remove product after this many without a heartbeat that succeeds)");
    Print("  Log level: ", SDKLogLevelToString(TMKRGetLogLevel()));
    Print("===================");
}

#endif
//+------------------------------------------------------------------+

