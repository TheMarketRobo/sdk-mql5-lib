# Trading Robot /end Endpoint - Complete Flow Documentation

## Overview
This document provides a comprehensive explanation of the `/end` endpoint flow for trading robots in the serverless trading robot control system. The `/end` endpoint serves as the graceful termination mechanism, allowing robots to properly close their sessions and perform cleanup operations. This refactored version uses cache-based JWT validation and provides clear error responses for SDK development.

## Table of Contents
1. [Robot Request Data Structure](#robot-request-data-structure)
2. [Server Processing Flow](#server-processing-flow)
3. [Security and Authentication](#security-and-authentication)
4. [Database Operations](#database-operations)
5. [Response Structure](#response-structure)
6. [Error Scenarios](#error-scenarios)
7. [Cleanup Operations](#cleanup-operations)
8. [Monitoring and Logging](#monitoring-and-logging)
9. [SDK Process for Robot](#sdk-process-for-robot)

## Robot Request Data Structure

### HTTP Request Format

**Endpoint:** `POST {TMKR_API_BASE_URL}/robot/end`  
(e.g. `POST https://api.themarketrobo.com/robot/end`)  
**Authorization:** `Bearer <jwt_token>`  
**Content-Type:** `application/json`

### Request Body Structure

The body is the contract's `RobotEndRequest` (aws `contracts/api/robot/components/robot-end.yaml`):
**reason** and **final_stats**, and for a server that asks for them the robot's last
[**deals**](#the-last-deals-robots-only). The bearer token names the session, so no `session_id` is sent
(SDK ≤ 1.4.4 sent one, and the server never read it).

```json
{
  "reason": "normal_shutdown",
  "final_stats": {
    "total_trades": 25,
    "winning_trades": 18,
    "losing_trades": 7,
    "total_pnl": 1250.50,
    "max_drawdown": 150.00,
    "session_duration_minutes": 480,
    "last_error": null,
    "shutdown_reason": "scheduled_maintenance"
  }
}
```

**`reason`** is one of the contract's six values, `ENUM_TMKR_END_REASON` in `Models/CFinalStats.mqh`
(`TMKREndReasonName()` gives the wire value). The SDK chooses it by how the session ended, and puts
the readable detail in `final_stats.shutdown_reason`. SDK ≤ 1.4.4 sent that detail as `reason`
(`"EA Shutdown: reason 1"`).

| How the session ended | `reason` | `shutdown_reason` |
|---|---|---|
| `OnDeinit`: removed from the chart, recompiled, chart closed or changed, inputs edited, account switched, template applied | `user_request` | `EA Shutdown: reason <code>` (`Indicator …` for an indicator). An indicator that is loaded again on its chart (another symbol or timeframe, other inputs, a recompile, a template) goes on in its session instead |
| `OnDeinit`: the program removed itself (`REASON_PROGRAM`) or the terminal closed (`REASON_CLOSE`) | `normal_shutdown` | the same |
| `OnDeinit` after a failed `OnInit` (`REASON_INITFAILED`) | `error_shutdown` | the same |
| The heartbeat answered `termination_requested` (a person asked the platform) | `user_request` | the server's `termination_reason` |
| No heartbeat succeeded for the allowed number of intervals, or the token could not be renewed in time | `error_shutdown` | `Connection lost: …` |
| The server refused to renew the token | `error_shutdown` | `The server refused to renew the session token (HTTP <status>): <the server's reason>` |
| A robot cannot use the settings that the start's answer gives it | `error_shutdown` | `Initial configuration from the server failed validation` |
| An indicator that was loaded again cannot go on in the session it had saved | `normal_shutdown` | `Loaded again after the session token had expired`, `… in a new session`, `… with another API key` or `… on another trading account`; every number is 0 |
| Vendor code calling `m_sdk_context.terminate("<text>")` | `normal_shutdown` | the text |

The three `OnDeinit` rows are for an Indicator, and for a Robot whose `OnInit` failed. Any other Robot has been told to stop by then: see
[A Robot That MetaTrader Stops](#a-robot-that-metatrader-stops).

**`final_stats`** is a `CTMKR_FinalStats` (`Models/CFinalStats.mqh`, `to_json()`), filled at the end by
`CTMKR_DataCollectorService::collect_session_stats()` from the session's own trades: those carrying
the robot's magic number, at or after the session started (server time, recorded by
`start_session()`).

- `total_trades`: the exit deals (MQL5 `DEAL_ENTRY_OUT`, `DEAL_ENTRY_INOUT`, `DEAL_ENTRY_OUT_BY`);
  on MQL4, the closed market orders (`OP_BUY`, `OP_SELL`).
- `winning_trades` / `losing_trades`: those whose result is above / below 0. A deal's net is profit +
  swap + commission, plus the fee on MQL5 (`DEAL_FEE`). On MQL5 a trade's result is its exit deal's net
  plus its share, by volume, of the commission and fee its position paid on entry; a reversal
  (`DEAL_ENTRY_INOUT`) pays both sides in its own deal. An MQL4 order's commission already covers both
  sides. (sdk-mql5-lib #30. Before it, the entry's costs were left out of the judgement, so a trade
  whose exit profit did not cover its commission counted as won, and the MQL5 net left out the fee.)
- `total_pnl`: the net of every session deal, an MQL5 entry deal's commission and fee included.
- `max_drawdown`: the deepest fall of that running total below its peak, in time order.
- `session_duration_minutes`: whole minutes since the session started. An indicator that resumed
  its session after a reinit counts from the resume.
- An indicator (no magic number) reports no trades, only the duration.
- **MQL4 counts what the terminal's account history holds.** `OrdersHistoryTotal()` lists only the closed
  orders the Account History tab is set to show (today, the last three days, the last month, all
  history, or a custom period), so on MT4 an order outside that period is not in the report. Set the
  tab to cover the session when the counts matter. MQL5 selects the session's deals by time
  (`HistorySelect`) and has no such limit.

### The Last Deals (Robots only)

The deals that a Robot made since its last heartbeat, and those that were still waiting behind the 50 of a
heartbeat, can go with the end of its session. The server says that it takes them there: `"deals_at_end": true` beside
`"deals": true` in the `telemetry` of an answer. The last answer decides, the one that ends the session included; without
the two, the end carries no `deals` and the SDK does not look for any.

```json
{
  "reason": "user_request",
  "final_stats": { "total_trades": 26, "shutdown_reason": "Stopped by the customer" },
  "deals": [
    { "ticket": "123456790", "time": "2024-01-15T14:29:41", "symbol": "EURUSD", "type": "sell", "entry": "out",
      "volume": 0.1, "price": 1.0871, "commission": -0.35, "swap": 0, "fee": 0, "profit": 12.5,
      "position_id": "123456701", "reason": "tp" }
  ]
}
```

- **`deals`**: the deals of this session that the server has not acknowledged, lowest ticket first, at most 50, with the fields
  they have in a [heartbeat](robot-heartbeat-endpoint-flow.md#trades-expert-advisors-only). The key is absent when there are none.
- **Count a deal once for each session and ticket.** A deal of a heartbeat whose answer was lost is sent again here.
- **An end that the server refuses** goes out a second time without them, because the session has to end all the same. After an
  end without an answer the second one carries them again.
- A Robot that MetaTrader stops sends no end, so its last deals do not arrive: see
  [A Robot That MetaTrader Stops](#a-robot-that-metatrader-stops).

## Server Processing Flow

### Step 1: Cache-Based JWT Validation
The server validates the JWT token for termination:
1. Verify JWT signature with Secrets Manager secret
2. Allow expired tokens with grace period (5 minutes) for termination
3. Check cache for API key validation (even for termination)
4. If cache miss, allow if JWT is structurally valid (with warning)
5. Check license expiration from cache

### Step 2: Session Verification
The server verifies the session:
- Session exists in database
- Session belongs to authenticated license
- Session is currently active
- License is still valid

### Step 3: Pre-Termination Validation
The server validates if termination request is allowed:
- Check if session is already being terminated
- Check for pending operations
- Check session age (prevent premature termination, minimum 1 minute)

### Step 4: Session Termination
The server performs session termination:
- Update session status to inactive
- Set `ended_at` timestamp
- Store final statistics if provided
- Clear session from cache
- Log termination event

### Step 5: Final Statistics Storage
After the session close commits, the server stores `reason` in
`runtime.sessions.termination_reason` and `final_stats` in
`runtime.session_dynamic_data.final_stats` (the contract's eight keys, each with its type). Neither
write can fail the request. An all-zero `final_stats` with no text is not stored: SDK ≤ 1.4.4 always
sent exactly that.

### Step 6: Session Event Logging
The server logs the session termination event with:
- Termination reason
- Termination timestamp
- Session duration
- Final statistics (if provided)

### Step 7: Cleanup Operations
The server performs cleanup:
- Clear pending change requests
- Archive session data if needed
- Update license usage statistics
- Send termination notifications

## Security and Authentication

### JWT Token Validation (Cache-Based)
The server validates JWT token for termination using cache:
1. Get JWT secret from Secrets Manager (cached)
2. Decode and verify JWT - allow grace period for termination (5 minutes)
3. Verify required claims (session_id, license_id, customer_id)
4. Check cache for additional validation
5. Check license expiration from cache

### Session Ownership Verification
The server verifies:
- Session belongs to authenticated user
- License ownership matches
- Customer ownership matches

### Termination Authorization
The server checks:
- Session must be active
- User must own the session (verified by JWT claims)
- Additional checks for enterprise features if applicable

## Database Operations

### Session Termination Query
The server updates the session record:
- Set `active` to false
- Set `ended_at` to current timestamp
- Update `updated_at` timestamp

### Final Statistics Storage Query
There is no separate statistics table: `final_stats` is written to
`runtime.session_dynamic_data.final_stats` (jsonb) and `reason` to
`runtime.sessions.termination_reason` (see Step 5).

### Session Event Logging Query
The server inserts termination event into `session_events` table with:
- Event type: 'session_terminated'
- Termination reason
- Final statistics (if provided)
- Timestamp

## Response Structure

### Successful Response (200 OK)

```json
{
  "status": "success",
  "message": "Session terminated successfully",
  "terminated_at": "2024-01-15T14:30:00.000Z",
  "session_duration_seconds": 28800,
  "cleanup_status": {
    "database": "updated",
    "cache": "cleaned"
  }
}
```

### Response Fields

#### Core Fields
- **`status`**: Always "success" for 200 responses
- **`message`**: Human-readable success message
- **`terminated_at`**: Session termination timestamp in ISO 8601 format

#### Optional Fields
- **`session_duration_seconds`**: Session duration in seconds
- **`cleanup_status`**: Status of cleanup operations: `database` (`updated`) and `cache` (`cleaned` or `failed`)
- **`final_summary`**: `final_balance`, `final_equity` and `total_profit`, when the server knows them

The SDK reads only the status code: 200 means that the session has ended.

## Error Scenarios

What the SDK does when the end fails is under [Error Handling During Termination](#error-handling-during-termination).

### 1. Missing or Invalid Token, or a Session That Has Already Ended (403)
```json
{
  "message": "Forbidden"
}
```
The token is checked before the request reaches the end itself, so this answer has no other field.

### 2. Server Error (500)
```json
{
  "type": "https://themarketrobo.com/problems/TMKR-9001",
  "title": "Internal Server Error",
  "status": 500,
  "detail": "Internal server error",
  "instance": "/robot/end",
  "timestamp": "2024-01-15T10:30:00.000Z",
  "request_id": "req_abc123def456",
  "error_code": "INTERNAL_ERROR",
  "code": "TMKR-9001"
}
```

## Cleanup Operations

### Cache Cleanup
The server removes session from all cache layers:
- Remove from Redis session cache
- Remove JWT token from cache if available
- Remove all JWT tokens for this session (fallback cleanup)
- Clear any pending heartbeat data

### Pending Changes Cleanup
The server clears all pending configuration and symbol changes:
- Clear `robot_config_change_request`
- Clear `session_symbols_change_request`

### Statistics Archival
The server archives session data for analytics and compliance:
- Move session events to archive table
- Create session summary record

## Monitoring and Logging

### Key Metrics
- Termination success/failure rates
- Average session duration
- Termination reasons distribution
- Cleanup operation success rate

### Session Termination Events
The server logs comprehensive termination events including:
- Event type: session_termination
- Session ID
- Termination reason
- Success status
- Session duration
- Cleanup status
- Final statistics stored flag

### Alert Conditions
- Termination failure rate > 5% over 10 minutes
- Database errors during termination > 1 per minute
- Sessions stuck in terminating state > 5
- Cleanup operation failures > 10 per hour

## SDK Process for Robot

### Three-Layer Termination Architecture
The SDK coordinates termination across all communication layers:
- **Server ↔ SDK**: Final statistics transmission and termination confirmation
- **SDK ↔ Robot**: Configuration cleanup and final data collection
- **Internal SDK**: Pending data resolution and resource cleanup

### Session Termination with Data Resolution
**SDK Internal Process:**

1. **Termination Triggers**
   - **Manual**: Developer or user stops EA/Indicator (OnDeinit)
   - **Automatic**: Server sends `termination_requested` in heartbeat response; SDK calls `terminate(TMKR_END_USER_REQUEST, <server reason>)`, which sends `/robot/end`, and fires the termination requested event
   - **Connection lost or token refused**: see [Error Recovery Strategy](robot-heartbeat-endpoint-flow.md#error-recovery-strategy) of the heartbeat and [Error Handling Strategy](robot-refresh-endpoint-flow.md#error-handling-strategy) of the refresh
   - **Your own code**: `m_sdk_context.terminate("<text>")` in your class ends the session, and the product leaves the chart
   - **Saved session** (Indicators): an indicator that is loaded again and cannot go on in the session it had saved ends it
   - In each case but the last, `CTMKR_Context::terminate(reason, detail)` fills the final stats and calls `end_session(reason, final_stats)` on `CTMKR_SessionManager`

2. **Pre-Termination**
   - SDK fires **termination start event** (`TMKRFireTerminationStartEvent`) before sending the request

3. **End Request**
   - Build payload: **reason** (one of the contract's six values) and **final_stats** (CFinalStats: total_trades, winning_trades, losing_trades, total_pnl, max_drawdown, session_duration_minutes, last_error, shutdown_reason); no session_id
   - For a Robot, while the server asks for them there: the [last deals](#the-last-deals-robots-only)
   - POST to **`/robot/end`** (relative to `TMKR_API_BASE_URL`) with Bearer token

4. **Post-Response**
   - On success: mark session inactive
   - On failure: log error; the session stays open in the SDK, so that its end can be sent again
   - In both cases: fire **termination end event** (`TMKRFireTerminationEndEvent`), whose `success` says which of the two it was

### Error Handling During Termination

**The end fails** (no answer, or any answer but 200):
- The journal says why
- The SDK sends the end a second time, with the same reason: a Robot before it leaves the chart, an Indicator when it is unloaded. The product leaves the chart whatever the server answers
- When that fails too, the server ends the session by itself after a while without heartbeats. Until then the session counts for the license

**The end of an indicator's saved session:**
- It is sent once, and only while the server still takes the saved token

### A Robot That MetaTrader Stops

When a Robot is taken off its chart, when the terminal closes, or after `ExpertRemove()`, MetaTrader tells it to stop (`IsStopped()` is `true`) before `OnDeinit()` runs. From then on `WebRequest()` returns 1003 at once and sends nothing, so the Robot cannot end its session:

- The journal says `SDK Info: MetaTrader stopped the robot before it could end its session. The platform ends the session by itself within a few minutes.`
- The server ends the session when it has heard no heartbeat for a while, and gets no final statistics for it
- Until then the session counts for the license. A Robot that is put on a chart again at once can find no session free, and waits for one: see [All Sessions in Use](robot-start-endpoint-flow.md#all-sessions-in-use)

A Robot that stops by itself ends its session first with `m_sdk_context.terminate("<text>")`. An Indicator sends its requests in another way, which MetaTrader does not stop, so it does end its session when it is taken off its chart.

### Developer Integration

**Manual Termination:**
Call `m_sdk_context.terminate("<text>")` in your class: the text is the reason the customer and the server read. Test the pointer first (`CheckPointer(m_sdk_context) != POINTER_INVALID`), because the Strategy Tester runs without a session. The SDK handles:
- Final statistics collection
- Server notification
- Taking the product off the chart, at its next step (about a second later at most)

**Automatic Termination:**
The SDK automatically terminates in these scenarios:
- The server asks for it in a heartbeat's answer
- The server refuses to renew the token, for example because the license has expired
- No heartbeat has succeeded for three intervals, or the token could not be renewed in time
- A robot cannot use the settings that the start's answer gives it
- An Indicator is taken off the chart, or the MetaTrader terminal closes. (For a Robot see [A Robot That MetaTrader Stops](#a-robot-that-metatrader-stops))

**Termination Status Feedback:**  
The SDK fires chart events for termination progress: **TMKR_EVENT_TERMINATION_START** (before sending end request) and **TMKR_EVENT_TERMINATION_END** (after response). For server-requested termination it also fires **TMKR_EVENT_TERMINATION_REQUESTED** with reason in sparam (JSON), and the base class calls `on_termination_requested()`. The SDK then takes the product off the chart: an EA with `ExpertRemove()`; an Indicator removes itself, and where the terminal does not allow that it stops in place.

### Final Statistics Collection

**Counted at the end:**
The SDK keeps no running counters. When the session ends it reads the terminal's trade history
(MQL5 `HistorySelect` over the session's span; MQL4 `MODE_HISTORY`) for the robot's magic number
and counts what the session closed — see Request Body Structure above.

**Statistics Structure:**
- Total trades, winning trades, losing trades
- Total P&L and max drawdown
- Session duration in minutes
- Last error message
- Shutdown reason

### Resource Cleanup

When the program is unloaded, the SDK stops its timer and frees its objects.

**Files** (Indicators only; a Robot's session leaves none):
- An indicator that is loaded again on its chart saves its session, and the next copy reads the file and deletes it
- An indicator that could not remove itself from the chart leaves a file that keeps it from starting again when the chart's symbol or timeframe changes. Removing it by hand deletes the file

### Recovery Scenarios

The SDK does not look for the last run's session when a Robot starts: each start is a new session. After a crash of the terminal, or when the Robot was taken off its chart, the last session is still open at the server, which ends it by itself after a while without heartbeats. When the license has no other session free, the start waits for that: see [All Sessions in Use](robot-start-endpoint-flow.md#all-sessions-in-use).

## Performance Considerations

### Database Optimization
- Indexes for termination operations
- Optimized queries for session status checks
- Partitioned session events table by date

### Batch Cleanup Operations
- Efficient cleanup of multiple sessions
- Batch database updates
- Batch cache cleanup

This comprehensive termination flow ensures clean session closure, proper resource cleanup, and accurate final statistics collection while maintaining security and reliability standards.
