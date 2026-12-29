# Trading Robot /start Endpoint - Complete Flow Documentation

## Overview
This document provides a comprehensive explanation of the `/start` endpoint flow for trading robots in the serverless trading robot control system. The `/start` endpoint serves as the initial handshake between a trading robot and the server, establishing a session and providing all necessary configuration and credentials. This refactored version removes payload encryption and implements cache-based API key validation for simplified SDK integration.

## Table of Contents
1. [Robot Request Data Structure](#robot-request-data-structure)
2. [Server Processing Flow](#server-processing-flow)
3. [Security and Authentication](#security-and-authentication)
4. [Response Structure](#response-structure)
5. [Error Scenarios](#error-scenarios)
6. [Data Flow Diagrams](#data-flow-diagrams)
7. [SDK Process for Robot](#sdk-process-for-robot)

## Robot Request Data Structure

### HTTP Request Format

**Endpoint:** `POST {TMKR_API_BASE_URL}/robot/start`  
(e.g. `POST https://api.themarketrobo.com/robot/start`)  
**Content-Type:** `application/json` (the body is UTF-8)  
**Authorization:** The SDK sends a special value (e.g. `api-key-start`) so the gateway accepts the request; the API key is sent in the request body.

### Request Body Structure

```json
{
  "api_key": "string (required)",
  "robot_version_uuid": "string (required)",
  "sdk_version": "string (since SDK v1.5.0)",
  "magic_number": "integer (required)",
  "account_currency": "string (required, ISO 4217 format)",
  "initial_balance": "number (required)",
  "initial_equity": "number (required)",
  "static_fields": {
    "account_login": "integer",
    "account_name": "string",
    "account_server": "string",
    "account_currency": "string",
    "account_company": "string",
    "account_trade_mode": "string (enum: REAL, DEMO, CONTEST)",
    "account_leverage": "integer",
    "account_limit_orders": "integer",
    "account_margin_so_mode": "string (enum: PERCENT, MONEY)",
    "account_trade_allowed": "boolean",
    "account_trade_expert": "boolean",
    "account_margin_mode": "string (enum)",
    "account_currency_digits": "integer",
    "account_fifo_close": "boolean",
    "account_hedge_allowed": "boolean",
    "terminal_build": "integer",
    "terminal_community_account": "boolean",
    "terminal_community_connection": "boolean",
    "terminal_connected": "boolean",
    "terminal_dlls_allowed": "boolean",
    "terminal_trade_allowed": "boolean",
    "terminal_email_enabled": "boolean",
    "terminal_ftp_enabled": "boolean",
    "terminal_notifications_enabled": "boolean",
    "terminal_maxbars": "integer",
    "terminal_mqid": "boolean",
    "terminal_codepage": "integer",
    "terminal_cpu_cores": "integer",
    "terminal_memory_physical": "integer",
    "terminal_memory_total": "integer",
    "terminal_memory_available": "integer",
    "terminal_memory_used": "integer",
    "terminal_x64": "boolean",
    "terminal_path": "string",
    "terminal_data_path": "string",
    "terminal_commondata_path": "string",
    "terminal_name": "string",
    "terminal_language": "string",
    "mql_program_name": "string",
    "mql_program_type": "integer",
    "mql_program_path": "string",
    "mql_trade_allowed": "integer",
    "mql_optimization": "integer",
    "expert_magic": "integer"
  },
  "session_symbols": [
    {
      "symbol": "EURUSD",
      "active_to_trade": true,
      "spread": 1.2,
      "lot_size": 0.01,
      "pip_value": 10.0,
      "margin_required": 100.0
    }
  ]
}
```

### Key Request Fields

#### Required Fields
- **`api_key`**: License key obtained from customer purchase (customer input parameter)
- **`robot_version_uuid`**: Robot or indicator version identifier (programmer-defined, hardcoded)
- **`magic_number`**: MT5 magic number for trade identification — **sent only for Expert Advisors**; Custom Indicators omit this field (SDK does not send it for indicators)
- **`account_currency`**: Account currency code in ISO 4217 format (e.g., "USD", "EUR")
- **`initial_balance`**: Initial account balance at session start
- **`initial_equity`**: Initial account equity at session start
- **`static_fields`**: Complete account and terminal information object (for indicators, `expert_magic` in static_fields is 0)
- **`session_symbols`**: Array of trading symbols — **sent only for Expert Advisors**; Custom Indicators omit this field entirely (SDK does not send it for indicators)

#### Static Fields (Account/Terminal Information)
The SDK sends comprehensive static information about the trading account and terminal (see request body example for full key list): account login, name, server, company, trade mode, leverage, margin settings, terminal paths, build, language, MQL program name/type/path, etc. The names (`account_name`, `account_server`, `account_company`) can have letters of any language.

**SDK behavior before sending start:**
- The SDK may **wait for account data** to be available (e.g. up to 10 seconds) so `initial_balance` and `initial_equity` are non-zero when the terminal has received data; if timeout occurs, it proceeds with 0 values and logs a warning.
- Static data is collected via `CTMKR_DataCollectorService` (AccountInfo, TerminalInfo, MQLInfo); for Indicators, `expert_magic` in static_fields is set to 0.

#### Session Symbols Array (Robots only)
The SDK generates this array **only for Expert Advisors**. For Custom Indicators, the SDK omits `session_symbols` from the start payload. For EAs:
1. Retrieving symbols from the **Market Watch** (Watchlist) using MQL4/MQL5 `SymbolsTotal(true)` and `SymbolName(i, true)`
2. Checking watchlist status — symbols in watchlist get `active_to_trade: true`
3. Collecting symbol specifications using `SymbolInfoDouble()` and `SymbolInfoInteger()`

Each symbol object contains:
- **`symbol`**: Trading pair name (e.g., "EURUSD")
- **`active_to_trade`**: `true` if symbol is in watchlist, `false` otherwise
- **`spread`**: Current spread value
- **`lot_size`**: Minimum lot size
- **`pip_value`**: Value per pip calculation
- **`margin_required`**: Margin required for 1 lot

## Server Processing Flow

### Step 1: Request Validation
The server performs multiple validation checks:
1. Extract API key from header or body
2. Validate required fields are present
3. Validate field formats and types

### Step 2: License Verification
The server queries the database to:
- Verify API key exists and is valid
- Check license is within validity period
- Verify license is active
- Confirm associated plan type allows robot operation

### Step 3: Session Limit Verification
The server counts current active sessions for the license and compares against plan limits. If limit exceeded, request is rejected.

### Step 4: Session Creation
The server creates a new session record with:
- License ID reference
- Session configuration from robot type defaults
- Initial robot configuration
- Session symbols from request
- Signing key ID for JWT generation
- IP address from request
- Sequence initialized to 0
- Status set to 'active'

### Step 5: Static Fields Storage
All static fields from `static_fields` object are stored as key-value pairs in the `session_static_fields` table.

### Step 6: JWT Token Generation and Cache Management
The server generates a JWT token using:
- **Algorithm**: HS256 (HMAC with SHA-256)
- **Secret Source**: AWS Secrets Manager with automatic rotation
- **Token TTL**: 5 minutes (300 seconds)
- **Cache TTL**: 6 minutes (token expiration + 1 minute buffer)

**JWT Claims Structure (Readable by Robot):**
- `iss`: Issuer ('trading-robot-server')
- `aud`: Audience ('trading-robot')
- `jti`: JWT ID (unique token identifier)
- `iat`: Issued at timestamp (Unix timestamp)
- `exp`: Expiration timestamp (Unix timestamp, robot can check locally)
- `license_id`: License identifier
- `session_id`: Session identifier
- `customer_id`: Customer identifier

**Cache Structure:**
The server stores in Redis cache:
- API key associated with the JWT
- License expiration timestamp
- Session ID and License ID

### Step 7: Configuration Retrieval
The server retrieves robot configuration from `robot_types` table:
1. Use `robot_types.default_config` if available
2. Fallback to `robot_types.fields` for backward compatibility
3. Return empty object if neither available

### Step 8: Pending Changes Check
The server checks for any pending configuration or symbol changes that need to be sent to the robot.

### Step 9: Session Event Logging
The server logs the session start event with metadata including partial API key, client IP, symbol count, and default config applied flag.

## Security and Authentication

### JWT Signing Process
1. **Key Management**: Uses AWS Secrets Manager with automatic rotation
2. **Algorithm**: HS256 (HMAC with SHA-256)
3. **Token TTL**: 5 minutes (300 seconds)
4. **Clock Skew**: 30 seconds allowance
5. **Secret Rotation**: Automatic rotation every 90 days

### Cache-Based Validation Architecture
The server stores API key information in cache for fast validation:
- Cache key format: `jwt:{jwt_token}`
- Cache data includes: API key, license expiration, session ID, license ID
- Cache TTL matches JWT expiration + buffer

### Authorization Context
The JWT token contains all necessary authorization context in readable format:
- Session ownership verification
- License validation (cached for performance)
- Customer identification
- **Robot can decode token locally to check expiration**

## Response Structure

### Successful Response (200 OK)

```json
{
  "jwt": "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9...",
  "expires_in": 300,
  "session_id": 12345,
  "robot_config": {
    "risk_level": "medium",
    "max_trades_per_day": 20,
    "stop_loss_pips": 15,
    "take_profit_pips": 25,
    "trading_hours": {
      "start": "08:00",
      "end": "22:00"
    }
  },
  "robot_config_change_request": null,
  "session_symbols_change_request": null,
  "telemetry": { "deals": false }
}
```

### Response Fields

#### Authentication Fields
- **`jwt`**: JWT token for subsequent requests (contains all session context in readable payload)
- **`expires_in`**: Token validity duration in seconds (typically 300 seconds)
- **`session_id`**: Unique session identifier — server may return as string or number; SDK parses both. Stored in SDK for heartbeats and end.

#### Configuration Fields
- **`robot_config`**: Canonical robot configuration — **validated by SDK only for Expert Advisors**; for Custom Indicators the SDK does not expect or validate `robot_config` and marks the session active immediately
- **`robot_config_change_request`**: Pending configuration changes (if any; processed by SDK for Robots only)
- **`session_symbols_change_request`**: Pending symbol changes (if any; processed by SDK for Robots only)
- **`telemetry.deals`** (optional; since v1.6.0, processed by SDK for Robots only): `true` asks the robot to list its trades from the first heartbeat on. Absent or `false`, it lists none. Every heartbeat answer sets it again, and `telemetry.deals_at_end` with it: see the [heartbeat flow](robot-heartbeat-endpoint-flow.md#trade-report-robots-only)

#### JWT Payload Structure (Readable by Robot)
The JWT token contains the following claims that robots can decode locally:

```json
{
  "iss": "trading-robot-server",
  "aud": "trading-robot",
  "jti": "session_12345_1705968000",
  "iat": 1705968000,
  "exp": 1705968300,
  "license_id": 123,
  "session_id": 12345,
  "customer_id": 101
}
```

## Error Scenarios

Every refusal is a JSON problem document. The SDK reads `code`, `detail` and `context`, tells the customer the reason in an alert, and keeps the reason for your own code: `get_start_refusal()` and `get_start_refusal_code()` after `on_init()`.

| Status | `error_code` | `code` | `get_start_refusal()` |
|---|---|---|---|
| 403 | `INVALID_API_KEY` | `TMKR-2001` | `TMKR_START_KEY_NOT_RECOGNIZED` |
| 403 | `LICENSE_EXPIRED` (also a license that has not started yet) | `TMKR-2005` | `TMKR_START_LICENSE_EXPIRED` |
| 403 | `LICENSE_INACTIVE` | `TMKR-2006` | `TMKR_START_LICENSE_INACTIVE` |
| 403 | `ROBOT_VERSION_MISMATCH` | `TMKR-2008` | `TMKR_START_VERSION_NOT_COVERED` |
| 403 | `SUBMISSION_NOT_TESTABLE` (test licenses) | `TMKR-2009` | `TMKR_START_SUBMISSION_NOT_TESTABLE` |
| 409 | `MAX_SESSIONS_EXCEEDED` | `TMKR-4004` | `TMKR_START_MAX_SESSIONS` |
| 429 | `RATE_LIMIT_EXCEEDED` | `TMKR-3050` | `TMKR_START_RATE_LIMITED` |
| 400 | `VALIDATION_ERROR` | `TMKR-4008` | `TMKR_START_REQUEST_REJECTED` |
| 5xx | `INTERNAL_ERROR` and others | `TMKR-9001` and others | `TMKR_START_SERVER_ERROR` |
| No answer | – | `TMKR-3020`, or `TMKR-3001` when the server's address is not in the terminal's list of allowed URLs (Robots) | `TMKR_START_NO_CONNECTION` |

### API Key Not Recognized (403)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-2001",
  "title": "Invalid API Key",
  "status": 403,
  "detail": "API key not found",
  "instance": "/robot/start",
  "timestamp": "2024-01-20T15:45:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "INVALID_API_KEY",
  "code": "TMKR-2001"
}
```

### Session Limit Reached (409)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-4004",
  "title": "Maximum Sessions Exceeded",
  "status": 409,
  "detail": "Maximum concurrent sessions (3) reached",
  "instance": "/robot/start",
  "timestamp": "2024-01-20T15:45:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "MAX_SESSIONS_EXCEEDED",
  "code": "TMKR-4004",
  "context": {
    "active_sessions": 3,
    "max_sessions": 3
  }
}
```
This is the one refusal the SDK waits for: see [All Sessions in Use](#all-sessions-in-use).

### Too Many Starts (429)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-3050",
  "title": "Rate Limit Exceeded",
  "status": 429,
  "detail": "Too many session starts. Try again shortly.",
  "instance": "/robot/start",
  "timestamp": "2024-01-20T15:45:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "RATE_LIMIT_EXCEEDED",
  "code": "TMKR-3050",
  "context": {
    "retry_after": 42
  }
}
```

## Data Flow Diagrams

### High-Level Flow
```
Robot Request
    ↓
API Gateway → Lambda Handler
    ↓
License Validation (Database)
    ↓
Session Limit Check
    ↓
Session Creation
    ↓
Static Fields Storage
    ↓
JWT Generation (Secrets Manager)
    ↓
Cache API Key + Expiration
    ↓
Configuration Retrieval
    ↓
Response Construction
    ↓
Robot Response (with readable JWT)
```

### Database Operations Sequence
1. SELECT licenses + robot_types + plan_types
2. SELECT COUNT active sessions
3. INSERT sessions
4. INSERT session_static_fields (multiple rows)
5. SELECT robot_config
6. SELECT pending changes
7. INSERT session_events

### Security Flow
```
Request → API Gateway
    ↓
Lambda Handler
    ↓
Secrets Manager Get Secret
    ↓
JWT Sign with HMAC
    ↓
Cache API Key for Validation
    ↓
Response with JWT (Robot can decode locally)
```

### Cache Architecture
```
JWT Token Creation:
    ↓
Store in Redis: jwt:{token} → {
    api_key: "abc123...",
    license_expires_at: "2024-12-31T23:59:59Z",
    session_id: 12345,
    license_id: 123
}
    ↓
Robot receives JWT (can read payload locally)
    ↓
Future requests: Server validates via cache lookup
```

## Performance Considerations

### Database Indexes
- `idx_licenses_api_key`: Fast license lookup
- `idx_sessions_license_id`: Session counting
- `idx_sessions_active`: Active session queries

### Caching Strategy
- JWT tokens + API key info cached in Redis for 6 minutes
- Secrets Manager JWT secrets cached locally for performance
- Database connection pooling enabled

### Optimization Points
- Batch static field insertions
- Async session event logging
- Redis cache for fast authentication validation
- JWT payload readable by robot (no server decoding needed)

## SDK Process for Robot

### Three-Layer Architecture
The SDK acts as middleware between Server and Robot:
- **Server ↔ SDK**: HTTP/JSON communication with authentication
- **SDK ↔ Robot**: Internal MQL4/MQL5 function calls and callbacks
- **Robot**: Developer's EA code with configuration objects

### Initialization Phase

**SDK Internal Process:**

1. **Account data wait (optional)**
   SDK waits for account data to be available (e.g. up to 10 seconds) so balance/equity are non-zero when possible; if timeout, proceeds with 0 and logs a warning.

2. **Configuration Object Processing (Expert Advisors only)**
   For EAs: receive developer's configuration object, store reference, convert to JSON for validation; validate that all required methods are implemented. For Indicators: no config object; config manager is disabled.

3. **Static Data Collection**
   Use MQL4/MQL5 AccountInfo, TerminalInfo functions; store in internal structures. For Indicators, `expert_magic` in static_fields is 0. The `TMR_Platform.mqh` compatibility layer handles the few MQL5-only properties — certain `ACCOUNT_*` values (e.g. `ACCOUNT_MARGIN_MODE`), `TERMINAL_X64`, and several `SYMBOL_*` string properties are omitted on MQL4. Most terminal and account properties exist on both platforms. A `platform` field (`"mt4"` or `"mt5"`) is included in static_fields.

4. **Session Symbols Array Generation (Expert Advisors only)**  
   For EAs: iterate Market Watch symbols, collect specifications, set `active_to_trade` by watchlist. For Indicators: omit `session_symbols` entirely.

5. **Server Communication**  
   Build JSON payload (api_key, robot_version_uuid, sdk_version, [magic_number and session_symbols for EAs only], account_currency, initial_balance, initial_equity, static_fields). Send POST to **`/robot/start`** (relative to `TMKR_API_BASE_URL`). Store JWT, session_id (parsed as string or number), expires_in.

### Success Handling

**Configuration Validation Against Server Response (Robots only):**  
For Custom Indicators the SDK does not validate `robot_config`; session is marked active immediately. For Expert Advisors:
1. Parse `robot_config` from response; if missing, SDK marks session active with a warning.
2. If present, hand it to the robot's `IRobotConfig` (`update_from_json()`).
3. If the robot cannot use it (`update_from_json()` returns `false`), the SDK ends the session at the server at once, so that it does not count for the license, and refuses the start (`TMKR-9010`, `TMKR_START_CONFIG_INVALID`). No heartbeat is sent.
4. If validation passes or config absent, mark session active and process any `robot_config_change_request` and `session_symbols_change_request`.

**Authentication and Session Management:**
- Store JWT token and session ID in memory
- Decode JWT payload locally to learn how long the token lives
- Initialize heartbeat timer with server requirements
- Set up configuration change monitoring
- Prepare heartbeat data persistence mechanism

**Robot Notification:**
- Call developer's configuration update callback (if provided)
- Provide initial configuration values to robot
- Set up symbol change notification mechanism

### Error Handling

When the start fails, the SDK shows one alert that says why, and the product leaves the chart. For example:

- **API key not recognized**: `API key not recognized. Check that the key in this product's settings matches the one in your account.`
- **License expired, or not started yet**: `Your license has expired or has not started yet. Check its dates in your account.`
- **Another version of the product**: `This version of the product is not covered by your license. Use the version your license covers.`
- **No connection**: `Could not connect to TheMarketRobo service. Please check your internet connection and try again.`
- **The server's address is not in the terminal's list of allowed URLs** (Robots): `MetaTrader does not let this product connect. …`
- **The server's settings cannot be used**: `The product's settings from the server could not be applied. Please contact support.`

### All Sessions in Use

A session that lost its connection stays open at the server for a while, and it counts for the license until the server ends it. So a product that was started again after a crash can find no session free. The SDK waits for one:

1. The alert says how many sessions are in use, and that the product tries again every 60 seconds for 7 minutes. An Indicator shows it after about ten seconds, a Robot at once
2. A Robot waits inside `on_init()`, so its `OnTick()` does not run yet. An Indicator's `on_init()` returns `INIT_SUCCEEDED` at once: it draws, and it starts from its timer
3. When a session is free, the product starts, and the journal says so: `SDK Info: A session became free after <N> seconds. The product has started.`
4. After 7 minutes the product leaves the chart. A refusal with another reason ends the wait at once; a lost connection, a server error or a rate limit does not

While it waits, `get_start_refusal()` is `TMKR_START_MAX_SESSIONS`.

### No Answer

A computer that starts can load its charts before its network is up. So a Robot that gets no answer waits for one as it waits for a free session: one alert, and the start again every 60 seconds for 7 minutes, counted from the first try. Then the journal says `SDK Info: The server answered after <N> seconds. The product has started.` When the answer is that all sessions are in use, the wait goes on for one of them.

Two cases are not waited for:

- **An Indicator** leaves the chart at once. It draws while it waits, and without an answer nobody has said that it may
- **An address that the terminal does not allow** (`TMKR-3001`) stays refused until the customer adds it to the list, so the Robot leaves at once and says how to do that

## Monitoring and Logging

### Key Metrics
- Session creation success/failure rates
- JWT generation latency
- Database query performance
- License validation errors

### Log Entries
- Session creation events
- License validation failures
- JWT generation errors
- Database operation timings

This comprehensive flow ensures secure, reliable session establishment between trading robots and the server, with proper validation, configuration management, and error handling throughout the process.
