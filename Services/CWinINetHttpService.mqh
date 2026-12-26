//+------------------------------------------------------------------+
//|                                          CWinINetHttpService.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: MIT AND Apache-2.0 WITH LLVM-exception
//  WinINet.dll-based HTTP service for use in Custom Indicators where
//  the built-in WebRequest() is blocked (MQL5 error 4014).
//
//  Adapted from WinINet.mqh v1.7 by Geraked (MIT License).
//  https://github.com/geraked/metatrader5/blob/master/Include/WinINet.mqh
//
//  Upstream copyright: Copyright (c) 2023-2024 Geraked
//  The upstream MIT notice is reproduced in full in THIRD-PARTY-NOTICES.md,
//  and it travels with this file. LICENSE covers this repository's changes
//  to the file, not the upstream code.
//+------------------------------------------------------------------+
#ifndef CWININET_HTTP_SERVICE_MQH
#define CWININET_HTTP_SERVICE_MQH

//  TMKR_NO_WININET (SDK v1.4.1) asks the SDK to leave the wininet.dll /
//  kernel32.dll #import blocks below out of the compiled binary. Reaching this
//  file with that macro defined is a contradiction — something still wants the
//  transport this build removed — so refuse at compile time rather than emit an
//  EA that silently declares a DLL import table again.
#ifdef TMKR_NO_WININET
   #error "TMKR_NO_WININET is defined, so CWinINetHttpService.mqh must not be included. Indicators cannot define TMKR_NO_WININET: WebRequest() returns 4014 from indicator context, so WinINet is their only transport. Remove the #define, or remove the direct include."
#endif

#include "../Core/CSDKConstants.mqh"
#include "../Utils/CSDKLogger.mqh"
#include "../TMR_Platform.mqh"

#ifdef TMKR_SDK_ENABLED

#define WININET_SDK_TIMEOUT_SECS     10
#define WININET_SDK_BUFF_SIZE        16384

#define WININET_INTERNET_FLAG_RELOAD              0x80000000
#define WININET_INTERNET_FLAG_PRAGMA_NOCACHE      0x00000100
#define WININET_INTERNET_FLAG_SECURE              0x00800000
#define WININET_INTERNET_FLAG_KEEP_CONNECTION     0x00400000
#define WININET_INTERNET_FLAG_NO_AUTO_REDIRECT    0x00200000

//--- TLS certificate validation ------------------------------------------
//  These two flags are INTERNET_FLAG_IGNORE_CERT_CN_INVALID /
//  _DATE_INVALID. Setting them tells WinINet to accept a certificate whose
//  hostname does not match and/or whose validity window has expired. Until
//  SDK v1.3.2 they were part of the unconditional flag set, so every request
//  this transport made — each carrying the vendor API key and the session
//  token — accepted any CA-issued certificate for any name. (Audit
//  state-path SDK-1 / MQL-1, HIGH.)
//
//  They are now compiled in ONLY when a developer opts in explicitly by
//  defining TMKR_INSECURE_TLS_DEBUG *before* including the SDK. That macro
//  must never be defined in a shipped build: it is not defined anywhere in
//  this tree, and CI (mql5-sample-lib .github/workflows/ci.yml, job
//  `sdk-tls-flags`) fails if it becomes unconditional again.
#ifdef TMKR_INSECURE_TLS_DEBUG
   #define WININET_INTERNET_FLAG_IGNORE_CERT_CN      0x00001000
   #define WININET_INTERNET_FLAG_IGNORE_CERT_DATE    0x00002000
#endif

#define WININET_HTTP_ADDREQ_FLAG_REPLACE  0x80000000
#define WININET_HTTP_ADDREQ_FLAG_ADD      0x20000000

#define WININET_INTERNET_OPTION_HTTP_DECODING     65
#define WININET_INTERNET_OPTION_SEND_TIMEOUT      5
#define WININET_INTERNET_OPTION_RECEIVE_TIMEOUT   6
#define WININET_HTTP_QUERY_STATUS_CODE            19
#define WININET_HTTP_QUERY_RAW_HEADERS_CRLF       22

#import "kernel32.dll"
uint GetLastError(void);
#import

#import "wininet.dll"
long InternetOpenW(const ushort &lpszAgent[], int dwAccessType, const ushort &lpszProxyName[], const ushort &lpszProxyBypass[], uint dwFlags);
long InternetConnectW(long hInternet, const ushort &lpszServerName[], int nServerPort, const ushort &lpszUsername[], const ushort &lpszPassword[], int dwService, uint dwFlags, int dwContext);
long HttpOpenRequestW(long hConnect, const ushort &lpszVerb[], const ushort &lpszObjectName[], const ushort &lpszVersion[], const ushort &lpszReferer[], const ushort &lplpszAcceptTypes[][], uint dwFlags, int dwContext);
int  InternetCloseHandle(long hInternet);
int  InternetSetOptionW(long hInternet, int dwOption, long &lpBuffer, int dwBufferLength);
int  HttpAddRequestHeadersW(long hRequest, const ushort &lpszHeaders[], int dwHeadersLength, uint dwModifiers);
int  HttpSendRequestExW(long hRequest, long lpBuffersIn, long lpBuffersOut, uint dwFlags, int dwContext);
int  HttpEndRequestW(long hRequest, long lpBuffersOut, uint dwFlags, int dwContext);
int  HttpQueryInfoW(long hRequest, int dwInfoLevel, uchar &lpvBuffer[], int &lpdwBufferLength, int &lpdwIndex);
int  InternetWriteFile(long hFile, const uchar &lpBuffer[], int dwNumberOfBytesToWrite, int &lpdwNumberOfBytesWritten);
int  InternetReadFile(long hFile, uchar &lpBuffer[], int dwNumberOfBytesToRead, int &lpdwNumberOfBytesRead);
#import

//+------------------------------------------------------------------+
//| Parse an HTTPS URL into host and path components.                |
//| Input:  "https://api.themarketrobo.com"                          |
//| Output: host = "api.themarketrobo.com", path = "/"               |
//+------------------------------------------------------------------+
bool WinINetParseUrl(const string url, string &host, string &path, int &port)
{
    string work = url;

    if(StringFind(work, "https://") == 0)
    {
        work = StringSubstr(work, 8);
        port = 443;
    }
    else if(StringFind(work, "http://") == 0)
    {
        work = StringSubstr(work, 7);
        port = 80;
    }
    else
    {
        port = 443;
    }

    // Remove trailing slash
    if(StringLen(work) > 0 && StringGetCharacter(work, StringLen(work) - 1) == '/')
        work = StringSubstr(work, 0, StringLen(work) - 1);

    int slash_pos = StringFind(work, "/");
    if(slash_pos < 0)
    {
        host = work;
        path = "/";
    }
    else
    {
        host = StringSubstr(work, 0, slash_pos);
        path = StringSubstr(work, slash_pos);
    }

    // Check for explicit port in host (e.g. "host:8443")
    int colon_pos = StringFind(host, ":");
    if(colon_pos > 0)
    {
        string port_str = StringSubstr(host, colon_pos + 1);
        host = StringSubstr(host, 0, colon_pos);
        port = (int)StringToInteger(port_str);
    }

    return (StringLen(host) > 0);
}

//+------------------------------------------------------------------+
//| Internal: log WinINet error and clean up handles.                |
//+------------------------------------------------------------------+
int _sdkWinINetErr(string title, long session = 0, long connection = 0, long request = 0)
{
    // Renamed from `err` to avoid shadowing vendor globals — MQL4 EAs
    // commonly declare `int err;` at file scope for trade error tracking.
    uint sdk_last_err = kernel32::GetLastError();
    PrintFormat("SDK WinINet Error (%s): kernel32 error #%d", title, sdk_last_err);
    if(request > 0)    InternetCloseHandle(request);
    if(connection > 0) InternetCloseHandle(connection);
    if(session > 0)    InternetCloseHandle(session);
    return -1;
}

//+------------------------------------------------------------------+
//| Send an HTTPS POST request via WinINet.dll.                      |
//| Returns HTTP status code (200, 403, etc.) or -1 on failure.      |
//+------------------------------------------------------------------+
int WinINetPost(const string host,
                const string url_path,
                int          port,
                const string headers_str,
                const string body,
                string       &response_body)
{
    ushort buff[WININET_SDK_BUFF_SIZE / 2];
    ushort buff2[WININET_SDK_BUFF_SIZE / 2];
    uchar  cbuff[WININET_SDK_BUFF_SIZE];
    ushort nill[2]     = {0, 0};
    ushort nill2[2][2] = {{0, 0}, {0, 0}};
    long   lval;
    int    bLen, bLen2, bIdx;

    // --- Open session ---
    //  The version is TMKR_SDK_VERSION, the one place it is defined. Until
    //  v1.5.0 this line carried its own literal ("1.0"), so every indicator
    //  told the server it ran SDK 1.0 whatever it really ran. The wrapper's
    //  gate-sdk-version-consistency.sh now refuses a literal version string
    //  anywhere in Services/.
    string agent = StringFormat("TheMarketRoboSDK/%s (%s)",
                                TMKR_SDK_VERSION,
                                TerminalInfoString(TERMINAL_NAME));
    StringToShortArray(agent, buff);
    long session = InternetOpenW(buff, 0, nill, nill, 0);
    if(session <= 0)
        return _sdkWinINetErr("InternetOpen");

    // Enable gzip/deflate decoding
    lval = 1;
    if(!InternetSetOptionW(session, WININET_INTERNET_OPTION_HTTP_DECODING, lval, sizeof(int)))
        return _sdkWinINetErr("InternetSetOption DECODING", session);

    // Set timeouts
    lval = WININET_SDK_TIMEOUT_SECS * 1000;
    InternetSetOptionW(session, WININET_INTERNET_OPTION_SEND_TIMEOUT, lval, sizeof(int));
    lval = WININET_SDK_TIMEOUT_SECS * 1000;
    InternetSetOptionW(session, WININET_INTERNET_OPTION_RECEIVE_TIMEOUT, lval, sizeof(int));

    // --- Connect ---
    StringToShortArray(host, buff);
    long connection = InternetConnectW(session, buff, port, nill, nill, 3, 0, 0);
    if(connection <= 0)
        return _sdkWinINetErr("InternetConnect", session);

    // --- Open request ---
    StringToShortArray("POST", buff);
    StringToShortArray(url_path, buff2);
    uint tmkr_flags = WININET_INTERNET_FLAG_RELOAD
               | WININET_INTERNET_FLAG_PRAGMA_NOCACHE
               | WININET_INTERNET_FLAG_KEEP_CONNECTION
               | WININET_INTERNET_FLAG_NO_AUTO_REDIRECT;
    if(port == 443)
        tmkr_flags |= WININET_INTERNET_FLAG_SECURE;
#ifdef TMKR_INSECURE_TLS_DEBUG
    //  Opt-in ONLY — see the flag definitions above. Never ship a build that
    //  defines TMKR_INSECURE_TLS_DEBUG.
    tmkr_flags |= WININET_INTERNET_FLAG_IGNORE_CERT_CN
               |  WININET_INTERNET_FLAG_IGNORE_CERT_DATE;
    Print("SDK Warning: TMKR_INSECURE_TLS_DEBUG is defined — TLS hostname and "
          "expiry validation are DISABLED for this build. Never ship this.");
#endif

    long request = HttpOpenRequestW(connection, buff, buff2, nill, nill, nill2, tmkr_flags, 0);
    if(request <= 0)
        return _sdkWinINetErr("HttpOpenRequest", session, connection);

    // --- Prepare body bytes ---
    uchar body_data[];
    int body_len = StringToCharArray(body, body_data, 0, -1, CP_UTF8);   // all of it; WHOLE_ARRAY is 0 in MQL4
    if(body_len > 0 && body_data[body_len - 1] == 0)
        body_len--;

    // --- Add headers ---
    string all_headers = StringFormat("Accept-Encoding: gzip, deflate\r\nContent-Length: %d\r\n%s",
                                      body_len, headers_str);
    bLen = StringToShortArray(all_headers, buff);
    if(bLen > 0 && buff[bLen - 1] == 0) bLen--;
    if(!HttpAddRequestHeadersW(request, buff, bLen, WININET_HTTP_ADDREQ_FLAG_ADD | WININET_HTTP_ADDREQ_FLAG_REPLACE))
        return _sdkWinINetErr("HttpAddRequestHeaders", session, connection, request);

    // --- Send request ---
    int attempts = 0;
    while(!HttpSendRequestExW(request, 0, 0, 0, 0))
    {
        attempts++;
        if(attempts >= 3)
            return _sdkWinINetErr("HttpSendRequestEx", session, connection, request);
        // Note: Sleep() is a no-op in indicator context; retries will be immediate.
        Sleep(500);
    }

    // --- Write body ---
    bIdx = 0;
    while(bIdx < body_len)
    {
        bLen = MathMin(WININET_SDK_BUFF_SIZE, body_len - bIdx);
        ArrayCopy(cbuff, body_data, 0, bIdx, bLen);
        bLen2 = 0;
        if(!InternetWriteFile(request, cbuff, bLen, bLen2))
            return _sdkWinINetErr("InternetWriteFile", session, connection, request);
        bIdx += bLen2;
    }

    if(!HttpEndRequestW(request, 0, 0, 0))
        return _sdkWinINetErr("HttpEndRequest", session, connection, request);

    // --- Read status code ---
    bLen = WININET_SDK_BUFF_SIZE;
    bIdx = 0;
    if(!HttpQueryInfoW(request, WININET_HTTP_QUERY_STATUS_CODE, cbuff, bLen, bIdx))
        return _sdkWinINetErr("HttpQueryInfo STATUS_CODE", session, connection, request);

    // Convert wide-char status code bytes to string
    ushort status_arr[];
    int status_chars = bLen / 2;
    ArrayResize(status_arr, status_chars);
    for(int tmkr_i = 0; tmkr_i < status_chars; tmkr_i++)
        status_arr[tmkr_i] = (ushort)(cbuff[tmkr_i * 2] | (cbuff[tmkr_i * 2 + 1] << 8));
    int status_code = (int)StringToInteger(ShortArrayToString(status_arr, 0, status_chars));

    // --- Read response body ---
    uchar tmkr_result[];
    bLen = 0;
    while(true)
    {
        if(!InternetReadFile(request, cbuff, WININET_SDK_BUFF_SIZE, bLen))
            return _sdkWinINetErr("InternetReadFile", session, connection, request);
        if(bLen <= 0)
            break;
        ArrayCopy(tmkr_result, cbuff, ArraySize(tmkr_result), 0, bLen);
    }

    response_body = CharArrayToString(tmkr_result, 0, -1, CP_UTF8);

    // --- Cleanup ---
    InternetCloseHandle(request);
    InternetCloseHandle(connection);
    InternetCloseHandle(session);

    return status_code;
}

#endif // SDK_ENABLED

#endif // CWININET_HTTP_SERVICE_MQH
//+------------------------------------------------------------------+
