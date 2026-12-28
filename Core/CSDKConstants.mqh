//+------------------------------------------------------------------+
//|                                               CSDKConstants.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#ifndef TMKR_CSDK_CONSTANTS_MQH
#define TMKR_CSDK_CONSTANTS_MQH

//+------------------------------------------------------------------+
//| SDK Master Toggle                                                  |
//|                                                                    |
//| The SDK is on. To build one program without it, define             |
//| TMR_SDK_DISABLED in that program, before it includes the SDK:      |
//|                                                                    |
//|   #define TMR_SDK_DISABLED                                         |
//|   #include <themarketrobo/TheMarketRobo_SDK.mqh>                   |
//|                                                                    |
//| Leave this file as it is. TMKR_SDK_ENABLED, below, is made from    |
//| that define: a program can read it (#ifdef TMKR_SDK_ENABLED), and  |
//| never defines or removes it.                                       |
//|                                                                    |
//| With the SDK a program has:                                        |
//|   - Session management (start / heartbeat / end)                   |
//|   - JWT authentication and token refresh                           |
//|   - Remote configuration and symbol change handling                |
//|   - Data collection and telemetry                                  |
//|   - DLL imports (kernel32.dll, wininet.dll). Only an indicator     |
//|     calls them; an Expert Advisor leaves them out with             |
//|     TMKR_NO_WININET                                                |
//|                                                                    |
//| Without it (standalone mode):                                      |
//|   - No network calls, no DLL imports, no session management        |
//|   - All SDK lifecycle methods become safe no-ops                   |
//|   - on_init() returns INIT_SUCCEEDED immediately                   |
//|   - Your trading/indicator logic runs normally without the SDK     |
//|   - The compiled program has no API address and no DLL reference   |
//|     of the SDK: this is decided when it is compiled, not when it   |
//|     runs                                                           |
//+------------------------------------------------------------------+
#ifndef TMR_SDK_DISABLED
#define TMKR_SDK_ENABLED
#endif

//+------------------------------------------------------------------+
//| SDK Version                                                       |
//+------------------------------------------------------------------+
// v1.7.1 (2026-12-28) — an indicator's session state is stored safely.
//   - The session an indicator keeps for its next load (another timeframe,
//     changed inputs, a template, a recompile) is in a sealed file now:
//     only the API key it was saved with opens it, under its own name and
//     unchanged (Utils/CSDKSealedFile.mqh). In any other case a new session
//     starts, as it always did without a saved one.
//   - That file and the kill file have new names, TMR_state_<chart>_<id>.dat
//     and TMR_killed_<chart>_<id>.dat. An indicator takes over what a build
//     with an older SDK left on its chart. A stopped indicator stays stopped.
//     A session that 1.7.0 saved goes on. One that 1.6.1 or older saved names
//     no trading account, so it is ended, and a new one starts.
//   - Nothing changes for a robot, for vendor code or on the wire.
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.7.0 (2026-12-26) — a product stays through a short loss of the
//   connection, and says why when it leaves. A compiled program keeps the SDK
//   it was built with, so compile your product again to get this. Your own
//   code needs no change.
//   The connection:
//   - A heartbeat that fails is sent again one interval later, and the product
//     trades or draws on. It leaves the chart when no heartbeat has succeeded
//     for three intervals: 3 minutes with the usual 60 seconds, or as many as
//     set_max_heartbeat_failure_intervals() says. The alert and the journal
//     then say that the connection was lost.
//   - A token refresh that gets no answer, or meets a fault of the server, is
//     asked again every 30 seconds, until 5 minutes after the token's end. When
//     the server refuses it, the product leaves at once, and the journal has
//     the server's reason.
//   - When all sessions of a licence are in use, a product that starts waits up
//     to 7 minutes for a free one and says so: a robot inside on_init(), an
//     indicator while it draws.
//   - on_termination_requested() is called only when the platform asks the
//     product to stop, and terminate("<text>") always takes the product off the
//     chart, with your text in the alert and in the journal.
//   - Two products on one chart do not react to each other's end. A product
//     that cannot use the settings from the server ends its session at once.
//   Clocks:
//   - Heartbeats, token refreshes and waits are counted with the terminal's
//     tick counter. Summer time, a wrong time zone or a clock that somebody
//     sets does not change them. A clock that is more than a minute off is
//     named in the journal, once.
//   - An indicator goes on in its session after a change of timeframe or
//     symbol, in every time zone. One that is loaded again and cannot go on
//     ends its old session first, so it holds one place of the licence, not
//     two.
//   Accounts, names and answers:
//   - An indicator's session belongs to one trading account. After a login to
//     another account the session ends, and one for the new account starts.
//   - The names of the account, of its server and of a symbol arrive whole in
//     any language.
//   - The answer to a config change has values with their types: a number is a
//     number, a switch is true or false. A robot that takes no config changes
//     refuses each one, and the customer reads why.
//   The headers and the documents:
//   - Every macro, and every function but four, has a name of the SDK's own,
//     so it cannot meet one of yours. The Fire_*_Event() functions are
//     TMKRFire*Event(), and the names of before still work;
//     IsNonDestructiveDeinit() is TMKRIsNonDestructiveDeinit(). The four are
//     GetUserFriendlyErrorMessage(), GetUserFriendlyHTTPMessage(),
//     GetCodeForMqlError() and GetCodeForHTTPStatus().
//   - The SDK_ names of constants, events and enums that the documents used
//     compile now (TMKR_Compat.mqh).
//   - On MetaTrader 4 an indicator without "Allow DLL imports" names that
//     setting (TMKR-3010), and MetaTrader 5 does not start one. Any other
//     request of an indicator that fails is TMKR-3011.
//   - The documents say what the headers do, and tools/test-docs.sh compares
//     them. The switch for a build without the SDK is TMR_SDK_DISABLED.
//   Additive on the wire: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.6.1 (2026-12-24) — the licence texts say what the counsel review of
//   24 December asked for. Comments and documents only: no code line changed
//   but this define.
//   - Every copyright line reads "Copyright 2025, TMKR Global, LLC": 2025 is
//     the year this code was first published.
//   - Services/CWinINetHttpService.mqh adapts an MIT-licensed file, and its
//     SPDX line now names both licences. Whoever passes on that file, or a
//     compiled program that contains it, passes the upstream MIT notice on
//     too: THIRD-PARTY-NOTICES.md has it. An Expert Advisor that defines
//     TMKR_NO_WININET does not contain it (v1.4.1).
//   - README.md says that the Programmer Obligations are a separate
//     agreement with vendors, and what the licence does not let you do with
//     the name and the logo.
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.6.0 (2026-12-21) — a robot's trades, when the server asks for them.
//   - An answer to /robot/start or to a heartbeat may carry
//     "telemetry": { "deals": true }. While it does, a robot's heartbeat
//     carries "deals" (its own deals of this session, lowest ticket
//     first, at most 50 a beat, each one until "acknowledged_ticket"
//     reaches it) and "positions" (its open positions, at most 200).
//     Absent or false, nothing extra is read or sent: a heartbeat is
//     v1.5.0's, byte for byte. Never sent: a comment, a manual trade,
//     another robot's trade, a position somebody else holds a part of (a
//     netting account), or any trade of a robot whose magic number is 0.
//   - While it is on, every heartbeat selects the deal history and the open
//     positions (MQL4: the orders). A robot that reads a selection has to
//     make it in the same event, and in OnTimer() after on_timer() returns.
//   - A heartbeat that fails with trades in it is followed by the same one
//     without them. So a server that refuses them cannot end the session,
//     and all else a robot sends is what it sends with the report off.
//   - robot-end's final_stats counts the same rows; its totals are unchanged.
//   Additive on the wire: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.5.1 (2026-12-24) — a refused heartbeat is sent again whole, and a
//   session started before the first quote knows when it began.
//   - A heartbeat the server refused with a 409 or a 5xx, or that never
//     reached it, is kept and sent again with the config and symbol change
//     results it carries; a 409 changes only its sequence number. The SDK
//     used to delete it and build a new one without them, so the server,
//     still waiting for them, sent the change again and the robot applied
//     it twice (sdk-mql5-lib #38).
//   - TimeCurrent() is 0 until the terminal's first quote, so a session
//     started before it had no start time and final_stats counted none of
//     its trades. The start is now worked out at that first quote from this
//     computer's clock (sdk-mql5-lib #39).
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.5.0 (2026-12-13) — one version, a shared magic number shown, quiet by
//   default.
//   - The version is this define and nothing else: the WinINet user agent
//     said "TheMarketRoboSDK/1.0" whatever the SDK was, and now reads
//     TMKR_SDK_VERSION; /robot/start sends it as top-level "sdk_version"
//     (never inside static_fields, whose schema takes no new keys). The
//     wrapper's gate-sdk-version-consistency.sh refuses a literal version
//     string anywhere in Services/.
//   - A started robot shows the server's MAGIC_NUMBER_IN_USE start warning
//     ("warnings" in the 200 reply: another live robot on the same trading
//     account uses this magic number on a shared symbol) as a user error.
//     The session still starts; an absent field is ignored, and a warning
//     code this SDK does not know is logged at warning level, never alerted.
//   - Behaviour change: the SDK's default log level is SDK_LOG_ERROR (was
//     SDK_LOG_ALL), so a product that never sets one no longer prints its
//     request and response bodies into the customer's Experts log. Full
//     verbosity is a development opt-in: SDKSetLogLevel(SDK_LOG_ALL).
//   - Licence (gap 17, block B2): from the release that carries it, the SDK
//     ships a LICENSE file (Apache-2.0 WITH LLVM-exception) and a
//     THIRD-PARTY-NOTICES.md for the adapted WinINet transport; every header
//     names TMKR Global, LLC and carries an SPDX line, and the guides no
//     longer name the retired staging host. Comments and documents only: no
//     code line changed. If a tag with this number is published before the
//     licence is merged, this line moves to the next version in every
//     version site, never to a moved tag.
//   Additive on the wire: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.6 (2026-12-13) — a trade is won or lost on its whole result.
//   robot-end's winning_trades / losing_trades judged an MQL5 trade on
//   its exit deal's net alone, so a trade whose exit profit did not
//   cover the commission its entry deal paid counted as won. An exit is
//   now judged on its net plus its volume's share of the commission and
//   fee its position paid on entry, and every deal's net adds DEAL_FEE
//   (total_pnl and max_drawdown too). MQL4 is unchanged: an order's
//   commission covers both sides (sdk-mql5-lib #30).
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.5 (2026-12-04) — the end-of-session contract (trade-feature-wave-1).
//   robot-end sends final_stats computed from the session's closed trades,
//   carries the shutdown detail in final_stats.shutdown_reason and a typed
//   reason code; terminate("<text>") keeps working as normal_shutdown.
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.4 (2026-10-13) — a malformed 200 reply no longer stops the program.
//   start_session(), refresh_token() and the heartbeat send read a 200
//   reply through JSON nodes that are NULL when its body does not parse
//   (CHttpService leaves json_body NULL) or lacks a key (operator[]
//   returns NULL), which stopped the program with "invalid pointer
//   access". start_session() now refuses a 200 without a jwt as a typed
//   server error (TMKR-9001); refresh_token() reports it as a failed
//   refresh and tests its payload allocations before Add()
//   (sdk-mql5-lib #20); the heartbeat confirms a 200 whose body does not
//   parse and reads no instructions from it (sdk-mql5-lib #26).
//   Behaviour change: a 200 with an empty jwt no longer starts a session.
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.3 (2026-10-07) — server bodies in error-level prints are now masked.
//   1.4.2 masked the HTTP transport's prints but left four error-level
//   messages echoing a raw server body: the start, end and refresh failures
//   in Core/CSessionManager.mqh and the heartbeat failure in
//   Core/CSDKContext.mqh. They are not debug-gated, so they print in
//   production builds that set SDK_LOG_ERROR; they now go through
//   TmrRedactForLog() like the transport's (sdk-mql5-lib #19). Also fixes
//   end_session() and refresh_token() reading response.code and
//   response.body on their failure path when post() returned NULL (an
//   allocation failure), which stopped the program with "invalid pointer
//   access": both now test the pointer first, as start_session() does, and
//   report "No HTTP response" (sdk-mql5-lib #17). Only log text and that
//   NULL path change. Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.2 (2026-10-05) — credentials masked in the HTTP transport's log prints.
//   At TMKR_LOG_ALL, the level the SDK starts at until a product lowers it,
//   Services/CHttpService.mqh printed every request's headers and body and
//   every response body to the Experts log, so a kept log held the session
//   JWT (after "Authorization: Bearer " and in the jwt/jwt_token fields) and
//   the product's api_key from the /robot/start body (MQL52026 #215). Those
//   prints, in both transports (WebRequest and WinINet), and the two "Error:"
//   prints of a transport failure now go through TmrRedactForLog(): the
//   bearer token prints as "Bearer ***" and the string value of api_key,
//   token, session_token, access_token, refresh_token, jwt and jwt_token as
//   "***". Banners, the URL, the host and the status code print as before;
//   only log text changes. The error-level prints of a server refusal body in
//   Core/CSessionManager.mqh and Core/CSDKContext.mqh are unchanged.
//   Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.1 (2026-09-17) — TMKR_NO_WININET: an EA that ships no DLL imports.
//   An EA never calls kernel32.dll or wininet.dll — it uses WebRequest() — but
//   Services/CHttpService.mqh included CWinINetHttpService.mqh unconditionally,
//   and MetaEditor records an import-table entry for every imported DLL whether
//   or not the code runs. So every SDK-integrated EA shipped as a product the
//   terminal reports as requiring DLL imports, and a customer running with
//   "Allow DLL imports" off saw a warning on a robot that needs none. Defining
//   TMKR_NO_WININET before the SDK include now compiles out the include, the
//   post_wininet() declaration and its body, so neither #import block reaches
//   the binary. Indicators must NOT define it: WebRequest() returns 4014 from
//   indicator context, so WinINet is their only transport —
//   CWinINetHttpService.mqh #errors if it is reached with the macro defined,
//   and post() refuses with TMKR-3011 naming the macro rather than failing as a
//   network error. No behaviour change when the macro is undefined, which is
//   every existing build. Additive: MIN_REQUIRED_SDK_VERSION unchanged.
// v1.4.0 (2026-09-12) — typed session-start refusals (decision D-02).
//   A refused POST /robot/start was alerted as TMKR-3020 "Could not connect
//   ... check your internet connection" whatever the server said, so an
//   expired license, an unrecognized key and the concurrent-session limit all
//   read as a network fault. The SDK now reads the RFC 7807 problem the server
//   returns (its TMKR-#### code, detail and context), classifies it as an
//   ENUM_TMKR_START_REFUSAL and alerts that reason on one code-first line
//   (TMKRStartRefusalFor/Code/Message in Utils/CSDKUserErrors.mqh). Vendor code
//   can read it after on_init() with get_start_refusal() and
//   get_start_refusal_code() — also present, returning NOT_ATTEMPTED, in
//   TMR_SDK_DISABLED builds. TMKR-2001 stays ONE reason by design: the server
//   does not reveal whether a key was mistyped, revoked or rotated, and the
//   SDK never guesses. Also fixes start_session() reading response.code from
//   a NULL response. Additive: MIN_REQUIRED_SDK_VERSION unchanged. v1.4.0 is
//   the first SDK tag since v1.3.2 — v1.3.3 (below) was never tagged.
// v1.3.3 (2026-09-12) — version-identity bump only; NO SDK source change.
//   The wrapper repo's release version and this define move in lockstep
//   (mql5-sample-lib tools/gate-sdk-version-consistency.sh, sites 1 and 3),
//   so the mql5-sample-lib v1.3.3 release carries this number with it. That
//   release is wrapper-side: blanked committed key defaults, TLS enforcement
//   and the SDK identity gates. Every commit HERE since v1.3.2 is CI,
//   githooks or workflow plumbing — no header, transport or manager changed,
//   and MIN_REQUIRED_SDK_VERSION is unchanged. The v1.3.3 git tag was never
//   published: the wrapper declared that lag in SDK_RELEASE_PENDING.md until
//   v1.4.0 repaid it with a real SDK change.
// v1.3.2 (2026-08-25) — TLS certificate validation is enforced again.
//   Services/CWinINetHttpService.mqh built its WinINet request flags with
//   INTERNET_FLAG_IGNORE_CERT_CN_INVALID | _DATE_INVALID set
//   UNCONDITIONALLY, so the indicator transport accepted any CA-issued
//   certificate for any hostname, expired or not — on every request, each
//   carrying the vendor API key and the session token. Unknown-CA was still
//   rejected, so the attack needs a certificate for a domain the attacker
//   controls; with one, any on-path position yields the key and the token.
//   Both flags now compile in ONLY under an explicit, opt-in
//   TMKR_INSECURE_TLS_DEBUG macro that is defined nowhere in the shipped
//   tree, and the wrapper repo's CI job `sdk-tls-flags` fails if they become
//   unconditional again. The EA transport (CHttpService/WebRequest) was
//   never affected. Behaviour change for anyone who was relying on a
//   mismatched or expired certificate: those requests now fail.
//   (Audit `state-path` SDK-1 / MQL-1, HIGH; plan state-path-hardening P11.)
//   MIN_REQUIRED_SDK_VERSION unchanged — this is a fix, not a floor bump.
// v1.3.1 (2026-07-19) — token-refresh self-DoS fix. CTokenManager::
//   should_refresh_token() compared TimeGMT() >= exp - threshold with no
//   knowledge of the token's actual lifetime. Emitted robots call
//   set_token_refresh_threshold(300) while the backend issues
//   expires_in:300 tokens, so refresh_time == iat: the predicate was true
//   from the moment each token was issued, and the 1-second SDK timer
//   (EventSetTimer(1)) produced ~1 POST /robot/refresh per second — 1033
//   refreshes vs 18 heartbeats in one 17-minute production session
//   (trade-audit P24 evidence). Each successful refresh minted a fresh
//   300 s token that was already "due", so the loop never settled. Fix,
//   all inside CTokenManager: (a) the EFFECTIVE refresh threshold is
//   clamped to half the token's real lifetime (exp - iat, falling back to
//   expires_in), so a 300 s token refreshes once at ~T+150 s regardless of
//   the configured threshold; (b) refresh signals carry a
//   TMKR_TOKEN_REFRESH_RETRY_SECONDS (30 s) cooldown so a FAILING refresh
//   inside the refresh window retries every 30 s instead of every tick;
//   (c) a successfully stored fresh token resets the cooldown, and a
//   warning logs once per token when the clamp engages. Also aligned the
//   dormant CSDKOptions default (was 300 — the pathological value) with
//   TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD (60). set_token_refresh_threshold
//   keeps its [60, 3600] bounds — the clamp applies at decision time
//   against each token actually received. No API change;
//   MIN_REQUIRED_SDK_VERSION unchanged (behavioral fix).
// v1.3.0 (2026-07-12) — the symbol rail tells the truth. `active_to_trade` was
//   implemented as SymbolSelect(symbol, active) — a Market Watch DATA SUBSCRIPTION,
//   not a trading gate — and the ACK was decided from its return value, before the
//   strategy was ever consulted. Two proven production consequences:
//     (a) SymbolSelect(sym,false) is refused by MQL while a symbol is in use, and an
//         EA's own chart symbol always is ⇒ a single-symbol robot could NEVER be told
//         to stop trading. The primary use case returned SYMBOL_UNAVAILABLE every time.
//     (b) The only route to the strategy — Fire_Symbol_Change_Event → on_symbol_changed
//         — is EventChartCustom(): asynchronous and void. It fired AFTER accepted_count++
//         and after the result JSON was built, so the strategy could not veto. The SDK
//         ACKed accepted:true for changes the expert never applied, and the platform
//         stored them as landed.
//   The contract (session-global.yaml) already said `accepted` = "accepted AND APPLIED
//   by the robot" and `applied_active_to_trade` = "the ACTUAL value applied" — the SDK
//   simply could not honour it, because it had no synchronous way to ask.
//   NEW Interfaces/ITMKR_SymbolGate.mqh — the symbol-side counterpart of
//   ITMKR_RobotConfig::update_field(): a SYNCHRONOUS call whose return decides the ACK.
//   Register with CTMKR_RobotBase::set_symbol_gate() BEFORE on_init(). CSymbolManager
//   now asks the gate first, applies the flag itself, keeps SymbolSelect only on the
//   ACTIVATE path (where ensuring the terminal carries the symbol's data is genuinely
//   useful), reports the real applied value on rejection, and distinguishes
//   SYMBOL_NOT_TRADED ("the robot won't") from SYMBOL_UNAVAILABLE ("the terminal can't").
//   BACKWARDS COMPATIBLE: no gate ⇒ every change accepted (the v1.2.x default), minus
//   the SymbolSelect miscarriage. MIN_REQUIRED_SDK_VERSION unchanged.
//   KNOWN, NOT FIXED HERE: CSessionSymbol.mqh:109 seeds active_to_trade from
//   SYMBOL_VISIBLE (Market Watch visibility) — the same category error on the READ side,
//   which is why session_symbols reports every visible symbol rather than the robot's
//   trading set. The gate seam added here is what a fix would hang off.
// v1.2.2 (2026-07-10) — fire the config-change event. CConfigurationManager
//   ::process_change_request now calls Fire_Config_Change_Event() per accepted
//   change (mirrors CSymbolManager), so the vendor on_config_changed() hook runs.
//   Before this it never fired: the event was defined in Utils/CSDK_Events.mqh
//   but had no call site, so config values applied + acked without notifying the
//   robot. Symbol changes already fired correctly. MIN_REQUIRED_SDK_VERSION
//   unchanged (this is a fix, not a floor bump).
// v1.2.1 (2026-07-09) — restore the pre-TMKR-rename backwards-compat
//   aliases the docs/samples promise (NEW TMKR_Compat.mqh, included last
//   from TheMarketRobo_SDK.mqh): CTheMarketRobo_Base, CTheMarketRobo_Bot_Base,
//   IRobotConfig, CJAVal/CJAObj + JA_*, CConfigField/Schema/Option/Dependency
//   + CONFIG_FIELD_* + CONDITION_EQUALS, ENUM_SDK_LOG_LEVEL + SDK_LOG_* +
//   SDKSet/GetLogLevel, SDKRemoveIndicatorFromChart, SDKUserError(WithDetails).
//   The 2026 TMKR rename (3a87e84) had renamed every definition in place
//   without shipping these aliases, so pre-rename vendor code and the
//   bundled samples could not compile. Also repairs the rename-mangled
//   `#tmkr_error` preprocessor directive in TMR_AutoWire.mqh (→ `#error`).
// v1.2.0 (2026-05-30) — searchable error codes. Every user-facing alert
//   and connectivity/auth/session/termination log line now starts with a
//   canonical TMKR-#### code (single line, code-first) plus the docs URL
//   themarketrobo.com/problems/<code>. Codes are generated into
//   Core/CSDKErrorCatalog.generated.mqh from the single source of truth at
//   aws/contracts/schemas/error_catalog/catalog.json. New helpers in
//   Utils/CSDKUserErrors.mqh: TMKRUserErrorCoded(), TMKRErrorCoded(),
//   TMKRWarnCoded(), GetCodeForMqlError(), GetCodeForHTTPStatus(). The legacy
//   TMKRUserError()/GetUserFriendly*() helpers remain for backward compat.
// v1.1.1 (2026-05-17) — fix MQL5 compile breakage from v1.1.0:
//   - TMR_Platform.mqh: legacy IsTesting/IsOptimization/IsVisualMode
//     calls (Layer 3) now wrapped in `#ifdef __MQL4__`. MetaEditor 5
//     emits `undeclared identifier` for them despite older docs claiming
//     compat-shim status.
//   - CTokenManager.mqh: base64 loop locals c0..c3 renamed to tmkr_c0..c3
//     so they don't shadow vendor globals with the same names.
// v1.1.0 (2026-05-15) — Strategy Tester bypass + defense-in-depth detection.
//   Required minimum version for products that must run in MT4/MT5
//   Strategy Tester. Older SDKs don't have TMR_IsInTester() or the
//   init_common tester gate.
#define TMKR_SDK_VERSION "1.7.1"
#define TMKR_UUID_LENGTH 36  // Standard UUID format: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx

//+------------------------------------------------------------------+
//| API Configuration                                                 |
//+------------------------------------------------------------------+
/**
 * TMKR_API_BASE_URL
 * 
 * The base URL for TheMarketRobo API. This is a hardcoded SDK constant
 * and is NOT configurable by the robot programmer or customer.
 *
 * Default: PRODUCTION. TMKR_STAGING is kept only so that code which
 * defines it still compiles: the staging environment is NOT SERVED (it
 * was decommissioned), so a build that defines it cannot connect. Develop
 * in the Strategy Tester (no key needed) or against production with a
 * test license. This compile-time gate still ensures shipped robots
 * default to production.
 *
 *   Production (default):    https://api.themarketrobo.com
 *   Staging  (TMKR_STAGING): https://api.staging.themarketrobo.com  (not served)
 */
#ifdef TMKR_STAGING
   #define TMKR_API_BASE_URL "https://api.staging.themarketrobo.com"
#else
   #define TMKR_API_BASE_URL "https://api.themarketrobo.com"
#endif

//+------------------------------------------------------------------+
//| Default Configuration Values                                      |
//+------------------------------------------------------------------+

/**
 * Default token refresh threshold in seconds.
 * Tokens will be refreshed this many seconds before expiration.
 * Minimum: 60 seconds, Maximum: 3600 seconds
 *
 * Loop safety (v1.3.1): the EFFECTIVE threshold is clamped at decision time
 * to half the token's real lifetime (exp - iat, fallback expires_in), so a
 * configured value >= the JWT expiration (default 300 seconds) can no longer
 * put the refresh predicate permanently in the past — the historical
 * ~1 refresh/second loop. See CTokenManager::get_effective_refresh_threshold_seconds().
 */
#define TMKR_DEFAULT_TOKEN_REFRESH_THRESHOLD 60

/**
 * How long a token lives, in seconds, when neither the token nor the answer that brought it says so.
 */
#define TMKR_DEFAULT_TOKEN_LIFETIME_SECONDS 300

/**
 * Minimum spacing between token-refresh ATTEMPTS in seconds.
 * should_refresh_token() is polled on every 1-second timer tick; without a
 * cooldown a refresh that fails while the token is inside the refresh window
 * is retried once per second. A successfully stored fresh token resets the
 * cooldown, so this only paces retries after a FAILED or in-flight refresh.
 */
#define TMKR_TOKEN_REFRESH_RETRY_SECONDS 30

/**
 * How long after its expiry the server still takes a token that asks for a new one, in seconds.
 * A refresh that fails is tried again until then: see CTMKR_SessionManager::refresh_failed().
 */
#define TMKR_TOKEN_REFRESH_GRACE_SECONDS 300

/**
 * How far this computer's clock (GMT) can be from the server's before the journal says so, in seconds.
 * No session depends on it: the SDK measures time with GetTickCount(). The customer's trading can.
 */
#define TMKR_CLOCK_TOLERANCE_SECONDS 60

/**
 * A start the server refuses because the license already has all its sessions (TMKR-4004) is tried again
 * every TMKR_START_RETRY_SECONDS, for the last time TMKR_START_WAIT_SECONDS after the first try. The
 * session in the way can be the product's own last one: when the terminal restarts without ending it,
 * the server does so by itself within that time. See CTMKR_Context::start().
 */
#define TMKR_START_RETRY_SECONDS 60
#define TMKR_START_WAIT_SECONDS 420

/**
 * When the symbol or the timeframe of the chart changes, or an input, the terminal loads a new copy of an
 * indicator. MetaTrader 5 does not say whether it unloads the old copy before that or after it. For this
 * many seconds the new copy looks for the session that the old one saves, before it tells the customer
 * that it waits for a free session: the one that is open can be its own.
 */
#define TMKR_RELOAD_SECONDS 10

/**
 * Default heartbeat interval in seconds.
 * This is the fallback interval if the server doesn't specify one.
 */
#define TMKR_DEFAULT_HEARTBEAT_INTERVAL 60

/**
 * Maximum heartbeat interval in seconds.
 * Server-specified intervals greater than this will be clamped.
 */
#define TMKR_MAX_HEARTBEAT_INTERVAL 300

/**
 * Default number of heartbeat intervals without a success before the product (EA or indicator) is
 * removed from the chart. It is time that counts, from the first heartbeat that failed, and the
 * heartbeats go on at their interval meanwhile. Example: interval=60s, default=3 -> removed when none
 * has succeeded for 3*60 = 180 seconds.
 */
#define TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS 3

/**
 * The most deals and open positions one heartbeat carries while the server asks for the robot's
 * trades (`telemetry.deals`, since v1.6.0). Further deals follow in the next heartbeats; further
 * positions are left out, so a list of exactly this length may be cut short. The two together keep
 * the request under 64 KB.
 */
#define TMKR_MAX_DEALS_PER_HEARTBEAT 50
#define TMKR_MAX_POSITIONS_PER_HEARTBEAT 200

/**
 * 2000-01-01 in seconds. TimeCurrent() below it is not a time: the terminal has had no quote yet.
 */
#define TMKR_FIRST_SERVER_TIME 946684800

//+------------------------------------------------------------------+
//| Error Codes (matching API contract)                               |
//+------------------------------------------------------------------+

// Configuration error codes
#define TMKR_ERROR_INVALID_VALUE     "INVALID_VALUE"
#define TMKR_ERROR_OUT_OF_RANGE      "OUT_OF_RANGE"
#define TMKR_ERROR_FIELD_NOT_FOUND   "FIELD_NOT_FOUND"
#define TMKR_ERROR_READ_ONLY_FIELD   "READ_ONLY_FIELD"

// Symbol error codes
#define TMKR_ERROR_SYMBOL_NOT_FOUND      "SYMBOL_NOT_FOUND"
#define TMKR_ERROR_SYMBOL_UNAVAILABLE    "SYMBOL_UNAVAILABLE"
#define TMKR_ERROR_TRADING_DISABLED      "TRADING_DISABLED"
#define TMKR_ERROR_SYMBOL_NOT_TRADED     "SYMBOL_NOT_TRADED"

//+------------------------------------------------------------------+
//| Change Result Status Values                                       |
//+------------------------------------------------------------------+
#define TMKR_STATUS_ALL_ACCEPTED       "all_accepted"
#define TMKR_STATUS_ALL_REJECTED       "all_rejected"
#define TMKR_STATUS_PARTIALLY_ACCEPTED "partially_accepted"

//+------------------------------------------------------------------+
//| HTTP Configuration                                                |
//+------------------------------------------------------------------+
#define TMKR_HTTP_TIMEOUT 5000  // 5 seconds

//+------------------------------------------------------------------+
//| Session States                                                    |
//+------------------------------------------------------------------+
enum ENUM_TMKR_SESSION_STATE
{
    SDK_SESSION_NONE,       // No session
    SDK_SESSION_STARTING,   // Session is being started
    SDK_SESSION_ACTIVE,     // Session is active
    SDK_SESSION_REFRESHING, // Token is being refreshed
    SDK_SESSION_ENDING,     // Session is being terminated
    SDK_SESSION_ENDED       // Session has ended
};

//+------------------------------------------------------------------+
//| Heartbeat States                                                  |
//+------------------------------------------------------------------+
enum ENUM_TMKR_HEARTBEAT_STATE
{
    SDK_HEARTBEAT_IDLE,             // Waiting for next heartbeat
    SDK_HEARTBEAT_SENDING,          // Heartbeat is being sent
    SDK_HEARTBEAT_WAITING_CONFIRM,  // Waiting for server confirmation
    SDK_HEARTBEAT_FAILED            // Last heartbeat failed
};

//+------------------------------------------------------------------+
//| Product Types                                                     |
//+------------------------------------------------------------------+
/**
 * Determines which MQL4/MQL5 program type is using the SDK.
 * - PRODUCT_TYPE_ROBOT:     Expert Advisor — can trade, uses magic_number,
 *                           supports remote config and symbol change requests.
 * - PRODUCT_TYPE_INDICATOR: Custom Indicator — read-only, no magic_number,
 *                           no config or symbol change requests.
 */
enum ENUM_TMKR_PRODUCT_TYPE
{
    PRODUCT_TYPE_ROBOT,      // Expert Advisor (EA) — trading program
    PRODUCT_TYPE_INDICATOR   // Custom Indicator — chart analysis program
};

// Product type string identifiers (must match API contract values)
#define TMKR_PRODUCT_TYPE_ROBOT     "robot"
#define TMKR_PRODUCT_TYPE_INDICATOR "indicator"

//+------------------------------------------------------------------+
//| Session Start Refusal Reasons                                     |
//+------------------------------------------------------------------+
/**
 * Why on_init() could not start a session with POST /robot/start.
 *
 * A refused start answers RFC 7807 problem+json whose "code" is the
 * canonical TMKR-####. The SDK classifies it (TMKRStartRefusalFor() in
 * Utils/CSDKUserErrors.mqh), alerts the trader with a matching sentence,
 * and keeps the reason readable after on_init() through
 * get_start_refusal() / get_start_refusal_code().
 *
 * TMKR_START_KEY_NOT_RECOGNIZED is deliberately ONE reason. The server
 * answers an unknown, malformed, deleted or rotated-out key with the same
 * TMKR-2001 so the endpoint is not an oracle for "this key once existed" —
 * the SDK cannot tell a typo from a revocation, and never claims to.
 */
enum ENUM_TMKR_START_REFUSAL
{
    TMKR_START_NOT_ATTEMPTED = 0,       // No start was attempted (tester, local validation, kill file)
    TMKR_START_OK,                      // Session started (or an indicator session resumed)
    TMKR_START_KEY_NOT_RECOGNIZED,      // TMKR-2001 — API key not recognized
    TMKR_START_LICENSE_EXPIRED,         // TMKR-2005 — license expired or not yet started
    TMKR_START_LICENSE_INACTIVE,        // TMKR-2006 — license not active (or not for this account type)
    TMKR_START_VERSION_NOT_COVERED,     // TMKR-2008 — this build is not covered by the license
    TMKR_START_SUBMISSION_NOT_TESTABLE, // TMKR-2009 — test license whose submission is not testable
    TMKR_START_MAX_SESSIONS,            // TMKR-4004 — concurrent-session limit reached
    TMKR_START_RATE_LIMITED,            // TMKR-3050 — too many start attempts
    TMKR_START_REQUEST_REJECTED,        // TMKR-4008/4009/4010 — request failed server validation
    TMKR_START_SERVER_ERROR,            // TMKR-9xxx or HTTP 5xx — server-side failure
    TMKR_START_NO_CONNECTION,           // TMKR-3020 — no HTTP response (network, WebRequest, DLLs)
    TMKR_START_CONFIG_INVALID,          // TMKR-9010 — the server's initial config failed validation
    TMKR_START_UNKNOWN                  // Any other refusal — the server's own code is still shown
};

//+------------------------------------------------------------------+
//| Log Levels                                                        |
//+------------------------------------------------------------------+
/**
 * Controls the verbosity of SDK log output.
 * Each level includes all levels above it:
 *   ALL     = debug + info + warning + error  (most verbose)
 *   INFO    = info + warning + error
 *   WARNING = warning + error
 *   ERROR   = error only                      (least verbose)
 *
 * Errors always print regardless of the configured level.
 *
 * IMPORTANT — Final product: The programmer MUST set the log level to
 * SDK_LOG_ERROR for the final product delivered to customers. Use
 * SDK_LOG_ALL, SDK_LOG_INFO, or SDK_LOG_WARNING only during development.
 * Set via input (e.g. input ENUM_SDK_LOG_LEVEL InpLogLevel = SDK_LOG_ERROR)
 * or SDKSetLogLevel(SDK_LOG_ERROR) before on_init(). Since v1.5.0
 * SDK_LOG_ERROR is also the default, so a product that sets nothing is
 * quiet; setting it explicitly keeps a product quiet on older SDKs too.
 */
enum ENUM_TMKR_LOG_LEVEL
{
    TMKR_LOG_ALL     = 0,   // All (debug + info + warning + error)
    TMKR_LOG_INFO    = 1,   // Info + Warning + Error
    TMKR_LOG_WARNING = 2,   // Warning + Error
    TMKR_LOG_ERROR   = 3    // Error only (recommended for production)
};

#endif
//+------------------------------------------------------------------+

