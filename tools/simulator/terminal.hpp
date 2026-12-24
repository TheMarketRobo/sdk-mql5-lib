// A small MetaTrader terminal in C++, enough of one to run the SDK's headers.
//
// It stands in for the language (string, growing arrays, object lifetimes) and for the account, the
// trade history, the clocks and WebRequest(), which a test sets through `terminal`. What stops a real
// program ("array out of range", a freed pointer) stops the test here.
//
// A function the SDK starts to use and this file does not have is a C++ compile error that names it.
// Add it here: what the MQL reference says it does, as simply as the test needs.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <deque>
#include <functional>
#include <initializer_list>
#include <set>
#include <string>
#include <type_traits>
#include <vector>
#include <sanitizer/asan_interface.h>

typedef unsigned char uchar;
typedef unsigned short ushort;
typedef unsigned int uint;
typedef unsigned long ulong;
typedef long datetime;
typedef int color;

[[noreturn]] inline void mql_stop(const std::string &why)
{
    std::fflush(stdout);
    std::fprintf(stderr, "the program stopped: %s\n", why.c_str());
    std::exit(3);
}

//--- string -------------------------------------------------------------------------------------
class string
{
public:
    std::string s;
    string() {}
    string(const char *v) : s(v ? v : "") {}
    string(const std::string &v) : s(v) {}
    string(bool v) : s(v ? "true" : "false") {}
    string(int v) : s(std::to_string(v)) {}
    string(uint v) : s(std::to_string(v)) {}
    string(long v) : s(std::to_string(v)) {}
    string(ulong v) : s(std::to_string(v)) {}
    string(double v) { char b[64]; std::snprintf(b, sizeof b, "%.10g", v); s = b; }
    string &operator+=(const string &o) { s += o.s; return *this; }
};
inline string operator""_s(const char *v, size_t n) { return string(std::string(v, n)); }
inline string operator+(const string &a, const string &b) { return string(a.s + b.s); }
inline bool operator==(const string &a, const string &b) { return a.s == b.s; }
inline bool operator!=(const string &a, const string &b) { return a.s != b.s; }

//--- arrays -------------------------------------------------------------------------------------
struct MqlSize { long n; explicit MqlSize(long v) : n(v) {} };
template <class T> class MqlArray
{
public:
    std::vector<T> v;
    MqlArray() {}
    explicit MqlArray(MqlSize n) : v((size_t)n.n) {}
    MqlArray(std::initializer_list<T> i) : v(i) {}
    void check(long i) const
    {
        if(i < 0 || i >= (long)v.size())
            mql_stop("array out of range: index " + std::to_string(i) + " of " + std::to_string(v.size()));
    }
    T &operator[](long i) { check(i); return v[(size_t)i]; }
    const T &operator[](long i) const { check(i); return v[(size_t)i]; }
};
template <> class MqlArray<bool>;   // std::vector<bool> has no references; the SDK keeps no such array
template <class T> int ArraySize(const MqlArray<T> &a) { return (int)a.v.size(); }
template <class T> int ArrayResize(MqlArray<T> &a, long n, long = 0) { a.v.resize((size_t)n); return (int)n; }
template <class T> bool ArraySort(MqlArray<T> &a) { std::sort(a.v.begin(), a.v.end()); return true; }

//--- objects ------------------------------------------------------------------------------------
enum { POINTER_INVALID, POINTER_DYNAMIC, POINTER_AUTOMATIC };
struct Heap
{
    std::set<const void *> alive, dynamic;
    std::deque<void *> deleted;   // kept for a while: CheckPointer() must not take a new object for a deleted one
    size_t refused = 0;           // there is no memory for an object of this size
};
inline Heap &heap() { static Heap h; return h; }
class CObject
{
public:
    CObject() { heap().alive.insert(this); }
    CObject(const CObject &) { heap().alive.insert(this); }
    virtual ~CObject() { heap().alive.erase(this); }
    static void *operator new(size_t n) noexcept   // so that a refusal gives NULL, as MQL's new does
    {
        if(n == heap().refused) return nullptr;
        void *p = ::operator new(n);
        heap().dynamic.insert(p);
        return p;
    }
    static void operator delete(void *p, size_t n)
    {
        heap().dynamic.erase(p);
        ASAN_POISON_MEMORY_REGION(p, n);   // its use stops the test
        heap().deleted.push_back(p);
        if(heap().deleted.size() <= 50000) return;
        ::operator delete(heap().deleted.front());
        heap().deleted.pop_front();
    }
};
template <class T> int CheckPointer(const T *p)
{
    if(!p) return POINTER_INVALID;
    if constexpr(std::is_base_of_v<CObject, T>)
    {
        const void *at = static_cast<const CObject *>(p);
        if(!heap().alive.count(at)) return POINTER_INVALID;
        return heap().dynamic.count(at) ? POINTER_DYNAMIC : POINTER_AUTOMATIC;
    }
    return POINTER_DYNAMIC;
}
template <class T> T *GetPointer(T *p) { return p; }
template <class T> T *GetPointer(T &o) { return &o; }

struct AnyObject   // MQL casts a base pointer down without being asked
{
    CObject *p;
    template <class T> operator T *() const { return static_cast<T *>(p); }
};
class CArrayObj : public CObject
{
    std::vector<CObject *> m;
    bool m_free = true;
public:
    ~CArrayObj() { if(m_free) for(CObject *o : m) if(CheckPointer(o) == POINTER_DYNAMIC) delete o; }
    bool Add(CObject *o) { if(CheckPointer(o) == POINTER_INVALID) return false; m.push_back(o); return true; }
    int Total() const { return (int)m.size(); }
    AnyObject At(int i) const { return AnyObject{i < 0 || i >= (int)m.size() ? nullptr : m[(size_t)i]}; }
    bool Delete(int i)
    {
        if(i < 0 || i >= (int)m.size()) return false;
        if(m_free && CheckPointer(m[(size_t)i]) == POINTER_DYNAMIC) delete m[(size_t)i];
        m.erase(m.begin() + i);
        return true;
    }
    void FreeMode(bool on) { m_free = on; }
};
class CArrayString : public CObject
{
    std::vector<string> m;
public:
    bool Add(const string &s) { m.push_back(s); return true; }
    int Total() const { return (int)m.size(); }
    string At(int i) const { return i < 0 || i >= (int)m.size() ? string() : m[(size_t)i]; }
};

//--- constants (the numbers are this file's own) --------------------------------------------------
enum {
    INVALID_HANDLE = -1, INIT_SUCCEEDED = 0, INIT_FAILED = 1, CHARTEVENT_CUSTOM = 1000,
    TIME_DATE = 1, TIME_MINUTES = 2, TIME_SECONDS = 4, CP_UTF8 = 65001, FILE_READ = 1, FILE_WRITE = 2, FILE_TXT = 4,
    FILE_ANSI = 8, DRAW_NONE = 0, CHART_WINDOWS_TOTAL = 600, INDICATOR_SHORTNAME,
    REASON_PROGRAM = 0, REASON_REMOVE, REASON_RECOMPILE, REASON_CHARTCHANGE, REASON_CHARTCLOSE,
    REASON_PARAMETERS, REASON_ACCOUNT, REASON_TEMPLATE, REASON_INITFAILED, REASON_CLOSE,
};
enum {
    ACCOUNT_LOGIN = 100, ACCOUNT_TRADE_MODE, ACCOUNT_LEVERAGE, ACCOUNT_LIMIT_ORDERS, ACCOUNT_MARGIN_SO_MODE,
    ACCOUNT_TRADE_ALLOWED, ACCOUNT_TRADE_EXPERT, ACCOUNT_NAME, ACCOUNT_SERVER, ACCOUNT_CURRENCY, ACCOUNT_COMPANY,
    ACCOUNT_BALANCE, ACCOUNT_EQUITY, ACCOUNT_MARGIN, ACCOUNT_MARGIN_FREE, ACCOUNT_MARGIN_LEVEL,
};
enum { ACCOUNT_TRADE_MODE_DEMO, ACCOUNT_TRADE_MODE_CONTEST, ACCOUNT_TRADE_MODE_REAL };
enum { ACCOUNT_STOPOUT_MODE_PERCENT, ACCOUNT_STOPOUT_MODE_MONEY };
enum {
    TERMINAL_BUILD = 200, TERMINAL_COMMUNITY_ACCOUNT, TERMINAL_COMMUNITY_CONNECTION, TERMINAL_CONNECTED,
    TERMINAL_DLLS_ALLOWED, TERMINAL_TRADE_ALLOWED, TERMINAL_EMAIL_ENABLED, TERMINAL_FTP_ENABLED,
    TERMINAL_NOTIFICATIONS_ENABLED, TERMINAL_MAXBARS, TERMINAL_MQID, TERMINAL_CODEPAGE, TERMINAL_CPU_CORES,
    TERMINAL_MEMORY_PHYSICAL, TERMINAL_MEMORY_TOTAL, TERMINAL_MEMORY_AVAILABLE, TERMINAL_MEMORY_USED,
    TERMINAL_PATH, TERMINAL_DATA_PATH, TERMINAL_COMMONDATA_PATH, TERMINAL_NAME, TERMINAL_LANGUAGE,
};
enum {
    MQL_PROGRAM_NAME = 300, MQL_PROGRAM_TYPE, MQL_PROGRAM_PATH, MQL_TRADE_ALLOWED, MQL_OPTIMIZATION, MQL_TESTER,
    MQL_VISUAL_MODE, MQL_FRAME_MODE, MQL_FORWARD,
};
enum { PROGRAM_EXPERT = 2 };
enum {
    SYMBOL_SPREAD = 500, SYMBOL_VISIBLE, SYMBOL_TRADE_TICK_VALUE, SYMBOL_TRADE_TICK_SIZE, SYMBOL_VOLUME_MIN,
    SYMBOL_CURRENCY_PROFIT, SYMBOL_CURRENCY_MARGIN, SYMBOL_DESCRIPTION, SYMBOL_PATH,
};
enum ENUM_ACCOUNT_INFO_INTEGER : int {};
enum ENUM_ACCOUNT_INFO_DOUBLE : int {};
enum ENUM_ACCOUNT_INFO_STRING : int {};
enum ENUM_TERMINAL_INFO_INTEGER : int {};
enum ENUM_TERMINAL_INFO_STRING : int {};
enum ENUM_MQL_INFO_INTEGER : int {};
enum ENUM_MQL_INFO_STRING : int {};
enum ENUM_SYMBOL_INFO_INTEGER : int {};
enum ENUM_SYMBOL_INFO_DOUBLE : int {};
enum ENUM_SYMBOL_INFO_STRING : int {};
enum ENUM_CHART_PROPERTY_INTEGER : int {};
struct MqlTick { datetime time; double bid, ask, last; ulong volume; };
struct MqlDateTime { int year, mon, day, hour, min, sec, day_of_week, day_of_year; };
inline double _Point = 0.00001;

//--- the terminal -------------------------------------------------------------------------------
struct Deal   // MQL5: a deal; MQL4: an order (close_time 0 = still open)
{
    long ticket = 0, time = 0, magic = 0, type = 0, entry = 0, position = 0, reason = 0, close_time = 0;
    double volume = 0, price = 0, close_price = 0, commission = 0, swap = 0, fee = 0, profit = 0;
    std::string symbol = "EURUSD", comment = "never send this";
};
struct Position
{
    long ticket = 0, magic = 0, type = 0, identifier = 0;   // identifier 0: the ticket
    double volume = 0, open_price = 0, profit = 0, swap = 0;
    std::string symbol = "EURUSD", comment = "never send this";
};
struct Reply { int code = 200; std::string body = "{}"; };
struct Request { std::string path, body; };
struct ChartEvent { int id; long number; double real; string text; };
struct Terminal
{
    long server_time = 1766311200, local_time = 1766311200;   // 2025-12-21 10:00:00
    double balance = 10000, equity = 10000;
    std::vector<Deal> deals;            // MQL5's history
    std::vector<Position> positions;    // MQL5's open positions
    std::vector<Deal> orders;           // MQL4's orders, open and closed
    std::vector<size_t> selected;       // what HistorySelect() cached
    long selected_position = -1, selected_order = -1;
    bool in_tester = false, history_fails = false;
    bool netting = false;               // MQL5: one position per symbol, whoever trades it
    bool comment_read = false;          // set once a comment property is read
    int history_reads = 0, position_reads = 0, removed = 0;
    std::vector<Request> requests;      // what WebRequest() sent
    std::deque<ChartEvent> events;      // what EventChartCustom() sent and the chart has not delivered yet
    std::function<Reply(const std::string &, const std::string &)> server;   // (path, body) -> the answer
};
inline Terminal terminal;

//--- strings and numbers ------------------------------------------------------------------------
inline int StringLen(const string &s) { return (int)s.s.size(); }
inline ushort StringGetCharacter(const string &s, int i)
{ return i < 0 || i >= (int)s.s.size() ? (ushort)0 : (ushort)(uchar)s.s[(size_t)i]; }
inline string StringSubstr(const string &s, int from, int n = -1)
{
    if(from < 0 || from >= (int)s.s.size() || n == 0) return string();
    return string(s.s.substr((size_t)from, n < 0 ? std::string::npos : (size_t)n));
}
inline int StringFind(const string &s, const string &what, int from = 0)
{ size_t at = s.s.find(what.s, (size_t)from); return at == std::string::npos ? -1 : (int)at; }
inline int StringReplace(string &s, const string &a, const string &b)
{
    int n = 0;
    for(size_t at = 0; !a.s.empty() && (at = s.s.find(a.s, at)) != std::string::npos; at += b.s.size(), n++)
        s.s.replace(at, a.s.size(), b.s);
    return n;
}
inline int StringSplit(const string &s, ushort sep, MqlArray<string> &out)
{
    out.v.clear();
    std::string part;
    for(char c : s.s) if((ushort)(uchar)c == sep) { out.v.push_back(string(part)); part.clear(); } else part += c;
    out.v.push_back(string(part));
    return (int)out.v.size();
}
inline string ShortToString(ushort c)
{
    std::string r;
    if(c < 0x80) r += (char)c;
    else if(c < 0x800) { r += (char)(0xC0 | c >> 6); r += (char)(0x80 | (c & 63)); }
    else { r += (char)(0xE0 | c >> 12); r += (char)(0x80 | ((c >> 6) & 63)); r += (char)(0x80 | (c & 63)); }
    return string(r);
}
template <class C> int StringToCharArray(const string &s, MqlArray<C> &a, int = 0, int n = -1, uint = 0)
{
    size_t len = n < 0 ? s.s.size() + 1 : std::min((size_t)n, s.s.size() + 1);
    a.v.assign(len, 0);
    for(size_t i = 0; i < len && i < s.s.size(); i++) a.v[i] = (C)s.s[i];
    return (int)len;
}
template <class C> string CharArrayToString(const MqlArray<C> &a, int from = 0, int n = -1, uint = 0)
{
    std::string r;
    for(size_t i = (size_t)from; i < a.v.size() && (n < 0 || i < (size_t)(from + n)) && a.v[i]; i++) r += (char)a.v[i];
    return string(r);
}
inline long StringToInteger(const string &s) { return std::strtol(s.s.c_str(), nullptr, 10); }
inline double StringToDouble(const string &s) { return std::strtod(s.s.c_str(), nullptr); }
inline string IntegerToString(long v, int = 0, ushort = ' ') { return string(v); }
inline string DoubleToString(double v, int digits = 8)
{ char b[400]; std::snprintf(b, sizeof b, "%.*f", digits, v); return string(b); }
inline double NormalizeDouble(double v, int digits) { double p = std::pow(10.0, digits); return std::round(v * p) / p; }
inline double MathFloor(double v) { return std::floor(v); }
inline double MathAbs(double v) { return std::fabs(v); }
template <class A, class B> auto MathMin(A a, B b) { return a < b ? a : (decltype(a < b ? a : b))b; }
template <class T> T mql_arg(T v) { return v; }
inline const char *mql_arg(const string &v) { return v.s.c_str(); }
template <class... A> string StringFormat(const string &f, const A &...a)
{ char b[8192]; std::snprintf(b, sizeof b, f.s.c_str(), mql_arg(a)...); return string(b); }
inline bool TimeToStruct(datetime t, MqlDateTime &d)
{
    std::time_t raw = (std::time_t)t;
    std::tm *u = std::gmtime(&raw);
    d = MqlDateTime{u->tm_year + 1900, u->tm_mon + 1, u->tm_mday, u->tm_hour, u->tm_min, u->tm_sec, u->tm_wday, u->tm_yday};
    return true;
}
inline string TimeToString(datetime t, int flags = TIME_DATE | TIME_MINUTES)
{
    MqlDateTime d; TimeToStruct(t, d);
    string day = StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day);
    string clock = StringFormat(flags & TIME_SECONDS ? "%02d:%02d:%02d" : "%02d:%02d", d.hour, d.min, d.sec);
    return !(flags & (TIME_MINUTES | TIME_SECONDS)) ? day : flags & TIME_DATE ? day + string(" ") + clock : clock;
}

//--- clocks, account, program, chart ------------------------------------------------------------
template <class... A> void Print(const A &...) {}
template <class... A> void Alert(const A &...) {}
inline datetime TimeCurrent() { return terminal.server_time; }
inline datetime TimeLocal() { return terminal.local_time; }
inline datetime TimeGMT() { return terminal.local_time; }
inline void Sleep(int) {}
inline int GetLastError() { return 0; }
#ifdef __MQL5__
enum { ACCOUNT_MARGIN_MODE = 150, ACCOUNT_CURRENCY_DIGITS, ACCOUNT_FIFO_CLOSE, ACCOUNT_HEDGE_ALLOWED };
enum { ACCOUNT_MARGIN_MODE_RETAIL_NETTING, ACCOUNT_MARGIN_MODE_EXCHANGE, ACCOUNT_MARGIN_MODE_RETAIL_HEDGING };
#endif
inline long AccountInfoInteger(int p)
{
#ifdef __MQL5__
    if(p == ACCOUNT_MARGIN_MODE) return terminal.netting ? ACCOUNT_MARGIN_MODE_RETAIL_NETTING : ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
#endif
    return p == ACCOUNT_LOGIN ? 5551234 : p == ACCOUNT_LEVERAGE ? 100 : p == ACCOUNT_TRADE_MODE ? ACCOUNT_TRADE_MODE_DEMO : 0;
}
inline double AccountInfoDouble(int p)
{ return p == ACCOUNT_BALANCE ? terminal.balance : p == ACCOUNT_EQUITY || p == ACCOUNT_MARGIN_FREE ? terminal.equity : 0.0; }
inline string AccountInfoString(int p) { return p == ACCOUNT_CURRENCY ? "USD" : "account"; }
inline long TerminalInfoInteger(int p) { return p == TERMINAL_CONNECTED ? 1 : 7; }
inline string TerminalInfoString(int) { return "terminal"; }
inline int MQLInfoInteger(int p) { return p == MQL_PROGRAM_TYPE ? PROGRAM_EXPERT : p == MQL_TESTER ? terminal.in_tester : 0; }
inline string MQLInfoString(int) { return "robot"; }
inline int SymbolsTotal(bool) { return 1; }
inline string SymbolName(int, bool) { return "EURUSD"; }
inline bool SymbolSelect(const string &, bool) { return true; }
inline long SymbolInfoInteger(const string &, int) { return 5; }
inline double SymbolInfoDouble(const string &, int) { return 0.5; }
inline string SymbolInfoString(const string &, int) { return "text"; }
inline bool SymbolInfoTick(const string &, MqlTick &t) { t = MqlTick{terminal.server_time, 1.1, 1.2, 1.1, 1}; return true; }
inline bool EventSetTimer(int) { return true; }
inline void EventKillTimer() {}
inline bool EventChartCustom(long, int id, long number, double real, const string &text)
{ terminal.events.push_back({CHARTEVENT_CUSTOM + id, number, real, text}); return true; }
inline void ExpertRemove() { terminal.removed++; }
inline long ChartID() { return 77; }
inline void ChartRedraw(long = 0) {}
inline int ChartIndicatorsTotal(long, int) { return 0; }
inline string ChartIndicatorName(long, int, int) { return ""; }
inline bool ChartIndicatorDelete(long, int, const string &) { return true; }
inline int ChartWindowFind() { return 0; }
inline int ChartWindowFind(long, const string &) { return 0; }
inline long ChartGetInteger(long, int, int = 0) { return 0; }

//--- files (an indicator's saved session; a robot keeps none) -----------------------------------
inline bool FileIsExist(const string &, int = 0) { return false; }
inline int FileOpen(const string &, int, short = 0, uint = 0) { return INVALID_HANDLE; }
inline void FileClose(int) {}
inline bool FileDelete(const string &, int = 0) { return true; }
inline uint FileWriteString(int, const string &, int = -1) { return 0; }
inline string FileReadString(int, int = -1) { return ""; }

//--- the network --------------------------------------------------------------------------------
template <class C> int WebRequest(const string &, const string &url, const string &, int, const MqlArray<C> &data,
                                  MqlArray<C> &result, string &headers)
{
    std::string body;
    for(C c : data.v) if(c) body += (char)c;
    std::string path = url.s.substr(url.s.find("/robot/"));
    terminal.requests.push_back(Request{path, body});
    Reply reply = terminal.server(path, body);
    result.v.assign(reply.body.begin(), reply.body.end());
    headers = "";
    return reply.code;
}

//--- MQL5: the trade history, positions, and what MQL4 does not have ----------------------------
#ifdef __MQL5__
enum { DEAL_TICKET = 400, DEAL_TIME, DEAL_TYPE, DEAL_ENTRY, DEAL_MAGIC, DEAL_REASON, DEAL_POSITION_ID, DEAL_VOLUME,
       DEAL_PRICE, DEAL_COMMISSION, DEAL_SWAP, DEAL_FEE, DEAL_PROFIT, DEAL_SYMBOL, DEAL_COMMENT, DEAL_EXTERNAL_ID };
enum { DEAL_TYPE_BUY, DEAL_TYPE_SELL, DEAL_TYPE_BALANCE };
enum { DEAL_ENTRY_IN, DEAL_ENTRY_OUT, DEAL_ENTRY_INOUT, DEAL_ENTRY_OUT_BY };
enum { DEAL_REASON_CLIENT, DEAL_REASON_MOBILE, DEAL_REASON_WEB, DEAL_REASON_EXPERT, DEAL_REASON_SL, DEAL_REASON_TP,
       DEAL_REASON_SO, DEAL_REASON_ROLLOVER, DEAL_REASON_VMARGIN, DEAL_REASON_SPLIT };
enum { POSITION_TICKET = 450, POSITION_TYPE, POSITION_MAGIC, POSITION_VOLUME, POSITION_PRICE_OPEN, POSITION_SWAP,
       POSITION_PROFIT, POSITION_SYMBOL, POSITION_COMMENT, POSITION_IDENTIFIER };
enum { POSITION_TYPE_BUY, POSITION_TYPE_SELL };
enum { TERMINAL_X64 = 250 };
enum { SYMBOL_BANK = 550, SYMBOL_BASIS, SYMBOL_CATEGORY, SYMBOL_COUNTRY, SYMBOL_EXCHANGE, SYMBOL_FORMULA,
       SYMBOL_INDUSTRY_NAME, SYMBOL_ISIN, SYMBOL_PAGE, SYMBOL_SECTOR_NAME };
enum { PLOT_DRAW_TYPE = 610 };
enum ENUM_ORDER_TYPE { ORDER_TYPE_BUY, ORDER_TYPE_SELL };
inline bool OrderCalcMargin(int, const string &, double, double, double &m) { m = 12.5; return true; }
inline bool IndicatorSetString(int, const string &) { return true; }
inline bool PlotIndexSetInteger(int, int, int) { return true; }

inline bool HistorySelect(datetime from, datetime to)
{
    terminal.history_reads++;
    terminal.selected.clear();
    if(terminal.history_fails) return false;
    for(size_t i = 0; i < terminal.deals.size(); i++)
        if(terminal.deals[i].time >= from && terminal.deals[i].time <= to) terminal.selected.push_back(i);
    return true;
}
inline bool HistorySelectByPosition(long position)
{
    terminal.history_reads++;
    terminal.selected.clear();
    if(terminal.history_fails) return false;
    for(size_t i = 0; i < terminal.deals.size(); i++) if(terminal.deals[i].position == position) terminal.selected.push_back(i);
    return true;
}
inline int HistoryDealsTotal() { return (int)terminal.selected.size(); }
inline ulong HistoryDealGetTicket(int i)
{ return i < 0 || i >= (int)terminal.selected.size() ? 0 : (ulong)terminal.deals[terminal.selected[(size_t)i]].ticket; }
inline const Deal &selected_deal(ulong ticket)
{
    for(size_t i : terminal.selected) if((ulong)terminal.deals[i].ticket == ticket) return terminal.deals[i];
    mql_stop("deal " + std::to_string(ticket) + " is not in the selected history");
}
inline long HistoryDealGetInteger(ulong ticket, int p)
{
    const Deal &d = selected_deal(ticket);
    switch(p)
    {
        case DEAL_TICKET: return d.ticket;   case DEAL_TIME: return d.time;     case DEAL_TYPE: return d.type;
        case DEAL_ENTRY: return d.entry;     case DEAL_MAGIC: return d.magic;   case DEAL_REASON: return d.reason;
        case DEAL_POSITION_ID: return d.position;
    }
    mql_stop("a deal has no such integer property");
}
inline double HistoryDealGetDouble(ulong ticket, int p)
{
    const Deal &d = selected_deal(ticket);
    switch(p)
    {
        case DEAL_VOLUME: return d.volume;   case DEAL_PRICE: return d.price;   case DEAL_COMMISSION: return d.commission;
        case DEAL_SWAP: return d.swap;       case DEAL_FEE: return d.fee;       case DEAL_PROFIT: return d.profit;
    }
    mql_stop("a deal has no such number");
}
inline string HistoryDealGetString(ulong ticket, int p)
{
    if(p != DEAL_SYMBOL) terminal.comment_read = true;
    return p == DEAL_SYMBOL ? selected_deal(ticket).symbol : selected_deal(ticket).comment;
}
inline int PositionsTotal() { terminal.position_reads++; return (int)terminal.positions.size(); }
inline ulong PositionGetTicket(int i)
{
    terminal.selected_position = i < 0 || i >= (int)terminal.positions.size() ? -1 : i;
    return terminal.selected_position < 0 ? 0 : (ulong)terminal.positions[(size_t)i].ticket;
}
inline const Position &selected_position()
{
    if(terminal.selected_position < 0) mql_stop("no position is selected");
    return terminal.positions[(size_t)terminal.selected_position];
}
inline long PositionGetInteger(int p)
{
    const Position &o = selected_position();
    switch(p)
    {
        case POSITION_TICKET: return o.ticket;   case POSITION_MAGIC: return o.magic;   case POSITION_TYPE: return o.type;
        case POSITION_IDENTIFIER: return o.identifier ? o.identifier : o.ticket;
    }
    mql_stop("a position has no such integer property");
}
inline double PositionGetDouble(int p)
{
    const Position &o = selected_position();
    switch(p)
    {
        case POSITION_VOLUME: return o.volume;   case POSITION_PRICE_OPEN: return o.open_price;
        case POSITION_PROFIT: return o.profit;   case POSITION_SWAP: return o.swap;
    }
    mql_stop("a position has no such number");
}
inline string PositionGetString(int p)
{
    if(p != POSITION_SYMBOL) terminal.comment_read = true;
    return p == POSITION_SYMBOL ? selected_position().symbol : selected_position().comment;
}
#endif

//--- MQL4: orders, and what MQL5 does not have --------------------------------------------------
#ifdef __MQL4__
enum { OP_BUY, OP_SELL, OP_BUYLIMIT, OP_SELLLIMIT, OP_BUYSTOP, OP_SELLSTOP };
enum { SELECT_BY_POS, SELECT_BY_TICKET };
enum { MODE_TRADES, MODE_HISTORY };
inline bool IsTesting() { return terminal.in_tester; }
inline bool IsOptimization() { return false; }
inline bool IsVisualMode() { return false; }
inline void IndicatorShortName(const string &) {}
inline void SetIndexStyle(int, int) {}

inline std::vector<long> order_pool[2];   // as of the last OrdersTotal() or OrdersHistoryTotal()
inline int count_orders(int pool)
{
    order_pool[pool].clear();
    for(size_t i = 0; i < terminal.orders.size(); i++)
        if((terminal.orders[i].close_time != 0) == (pool == MODE_HISTORY)) order_pool[pool].push_back((long)i);
    return (int)order_pool[pool].size();
}
inline int OrdersHistoryTotal() { terminal.history_reads++; return count_orders(MODE_HISTORY); }
inline int OrdersTotal() { terminal.position_reads++; return count_orders(MODE_TRADES); }
inline bool OrderSelect(int index, int select, int pool = MODE_TRADES)
{
    if(select != SELECT_BY_POS) mql_stop("OrderSelect() by ticket is not simulated");
    if(index < 0 || index >= (int)order_pool[pool].size()) return false;
    terminal.selected_order = order_pool[pool][(size_t)index];
    return true;
}
inline const Deal &selected_order()
{
    if(terminal.selected_order < 0) mql_stop("no order is selected");
    return terminal.orders[(size_t)terminal.selected_order];
}
inline int OrderTicket() { return (int)selected_order().ticket; }
inline int OrderMagicNumber() { return (int)selected_order().magic; }
inline int OrderType() { return (int)selected_order().type; }
inline datetime OrderOpenTime() { return selected_order().time; }
inline datetime OrderCloseTime() { return selected_order().close_time; }
inline string OrderSymbol() { return selected_order().symbol; }
inline string OrderComment() { terminal.comment_read = true; return selected_order().comment; }
inline double OrderLots() { return selected_order().volume; }
inline double OrderOpenPrice() { return selected_order().price; }
inline double OrderClosePrice() { return selected_order().close_price; }
inline double OrderProfit() { return selected_order().profit; }
inline double OrderSwap() { return selected_order().swap; }
inline double OrderCommission() { return selected_order().commission; }
#endif
