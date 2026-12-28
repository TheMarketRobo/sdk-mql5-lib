// A small MetaTrader terminal in C++, enough of one to run the SDK's headers.
//
// It stands in for the language (string, growing arrays, object lifetimes) and for the account, the
// trade history, the clocks, the files and the network, which a test sets through `terminal`. What stops
// a real program ("array out of range", a freed pointer) stops the test here. Time passes only when a
// test calls terminal.pass(), and while the program sleeps or waits for an answer.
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
#include <map>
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
    std::_Exit(3);   // at once: what is left of the program is not taken down
}

//--- string -------------------------------------------------------------------------------------
inline std::u16string utf16(const std::string &s)
{
    std::u16string u;
    for(size_t i = 0; i < s.size();)
    {
        const uchar c = (uchar)s[i++];
        const int more = c < 0xC0 ? 0 : c < 0xE0 ? 1 : c < 0xF0 ? 2 : 3;
        uint code = more ? c & (0x3F >> more) : c;
        for(int k = 0; k < more && i < s.size(); k++) code = code << 6 | ((uchar)s[i++] & 63);
        if(code >= 0x10000) { u += (char16_t)(0xD7C0 + (code >> 10)); code = 0xDC00 | (code & 0x3FF); }
        u += (char16_t)code;
    }
    return u;
}
inline std::string utf8(const std::u16string &u)
{
    std::string s;
    for(size_t i = 0; i < u.size(); i++)
    {
        uint c = u[i];
        if(c >> 10 == 0x36 && i + 1 < u.size() && u[i + 1] >> 10 == 0x37) c = 0x10000 + ((c & 0x3FF) << 10) + (u[++i] & 0x3FF);
        if(c < 0x80) { s += (char)c; continue; }
        const int more = c < 0x800 ? 1 : c < 0x10000 ? 2 : 3;
        s += (char)((more == 1 ? 0xC0 : more == 2 ? 0xE0 : 0xF0) | c >> 6 * more);
        for(int k = more; k-- > 0;) s += (char)(0x80 | ((c >> 6 * k) & 63));
    }
    return s;
}
// The computer's own code page (CP_ACP) has one byte for a letter, and here the English ones only: another is lost.
template <class Text> std::string in_own_page(const Text &letters)
{ std::string s; for(auto c : letters) s += c & ~0x7F ? '?' : (char)c; return s; }
class string   // its bytes are UTF-8; its length and its indexes count UTF-16 characters, as MetaTrader's do
{
public:
    std::string s;
    bool ascii = true;   // one byte a character, so an index needs no conversion
    string() {}
    string(const char *v) : string(std::string(v ? v : "")) {}
    string(const std::string &v) : s(v) { for(char c : v) ascii &= !(c & 0x80); }
    string(bool v) : s(v ? "true" : "false") {}
    string(int v) : s(std::to_string(v)) {}
    string(uint v) : s(std::to_string(v)) {}
    string(long v) : s(std::to_string(v)) {}
    string(ulong v) : s(std::to_string(v)) {}
    string(double v) { char b[64]; std::snprintf(b, sizeof b, "%.10g", v); s = b; }
    string &operator+=(const string &o) { s += o.s; ascii &= o.ascii; return *this; }
};
inline string operator""_s(const char *v, size_t n) { return string(std::string(v, n)); }
inline string operator+(const string &a, const string &b) { return string(a.s + b.s); }
inline bool operator==(const string &a, const string &b) { return a.s == b.s; }
inline bool operator!=(const string &a, const string &b) { return a.s != b.s; }

//--- arrays -------------------------------------------------------------------------------------
struct MqlSize { long n; explicit MqlSize(long v) : n(v) {} };
// An element that nobody has set: MQL promises no value for it, so a number is not 0 here.
template <class T> T unset() { if constexpr(std::is_arithmetic_v<T>) return (T)0xA5A5A5A5u; else return T(); }
template <class T> class MqlArray
{
public:
    std::vector<T> v;
    bool sized = false;   // declared with a size, or with its values: it never grows
    MqlArray() {}
    explicit MqlArray(MqlSize n) : v((size_t)n.n, unset<T>()), sized(true) {}
    MqlArray(std::initializer_list<T> i) : v(i), sized(true) {}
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
template <class T> int ArrayResize(MqlArray<T> &a, long n, long = 0) { a.v.resize((size_t)n, unset<T>()); return (int)n; }
template <class T, class V> int ArrayInitialize(MqlArray<T> &a, V value) { a.v.assign(a.v.size(), (T)value); return ArraySize(a); }
template <class T> bool ArraySort(MqlArray<T> &a) { std::sort(a.v.begin(), a.v.end()); return true; }
#ifdef __MQL4__
enum { WHOLE_ARRAY = 0 };
#else
enum { WHOLE_ARRAY = -1 };
#endif
template <class A, class B> int ArrayCopy(MqlArray<A> &to, const MqlArray<B> &from, int start = 0, int at = 0, int n = WHOLE_ARRAY)
{
    long count = std::max(0L, (long)from.v.size() - at);
    if(n > WHOLE_ARRAY) count = std::min(count, (long)n);
    if(to.sized) count = std::max(0L, std::min(count, (long)to.v.size() - start));   // what does not fit is left out
    else if((long)to.v.size() < start + count) to.v.resize((size_t)(start + count), unset<A>());
    std::copy_n(from.v.begin() + at, count, to.v.begin() + start);
    return (int)count;
}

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
    TIME_DATE = 1, TIME_MINUTES = 2, TIME_SECONDS = 4, CP_ACP = 0, CP_UTF8 = 65001, FILE_READ = 1, FILE_WRITE = 2, FILE_TXT = 4,
    FILE_ANSI = 8, FILE_BIN = 16, DRAW_NONE = 0, CHART_WINDOWS_TOTAL = 600, INDICATOR_SHORTNAME,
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
    MQL_VISUAL_MODE, MQL_FRAME_MODE, MQL_FORWARD, MQL_DLLS_ALLOWED,
};
enum { PROGRAM_EXPERT = 2, PROGRAM_INDICATOR = 4 };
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
enum Fault
{
    ANSWERED,
    NO_CONNECTION,   // the call fails at once and never reaches the server
    TIMED_OUT,       // it does not reach the server either, but the program waits as long as it said it would
    REPLY_LOST,      // the server did what was asked; the program waits for an answer that never comes
};
struct Reply { int code = 200; std::string body = "{}"; Fault fault = ANSWERED; };
struct Request
{
    std::string path, body, headers;
    bool secure = false;   // over TLS, with the server's certificate checked
    long at = 0;           // when it was sent, by the right time
    int code = 0;          // the answer's code; 0: the program got none
};
struct NetHandle { Request request; Reply reply; long timeout = 30000; size_t read = 0; };   // one of wininet.dll's
struct OpenFile { std::string name; size_t at; int flags; bool utf8; };
struct Remains { std::string name, bytes; };
struct ChartEvent { int id; long number; double real; string text; };
struct Terminal
{
    //--- The clocks. A test sets any of them by hand; pass() moves them all together.
    long server_time = 1766311200;      // TimeCurrent(): 2025-12-21 10:00:00
    long local_time = 1766311200;       // TimeLocal(): what the computer's clock shows, right or wrong
    long zone = 0;                      // seconds its time zone is ahead of GMT: TimeGMT() is local_time - zone
    ulong ticks = 86400000;             // GetTickCount64(): milliseconds since the computer started; never set back
    long utc = 1766311200;              // the right time, which the server keeps. No function gives it to a program.
    long part = 0;                      // of a second, in milliseconds
    void pass(long ms)
    {
        const long seconds = (part + ms) / 1000;
        part = (part + ms) % 1000;
        ticks += (ulong)ms;
        server_time += seconds; local_time += seconds; utc += seconds;
        if(meanwhile) meanwhile();
    }
    std::function<void()> meanwhile;    // what else happens as time passes, also while one of the program's calls runs

    //--- The program, and what it does
    bool indicator = false;             // else a robot
    long chart = 77;                    // ChartID()
    bool dlls_allowed = true;           // "Allow DLL imports" in its properties. Off: MetaTrader 4 stops it at its first
                                        // call of a DLL; MetaTrader 5 does not load it, if it imports one
    int timer = 0;                      // seconds between two calls of OnTimer(); 0: no timer
    long stop_at = 0;                   // the right time at which the user takes the program off the chart while one of
                                        // its handlers runs; 0: never
    ulong timer_at = 0;                 // when the next one is due, in `ticks`
    int event_text = -1;                // the most characters of an event's text that arrive (MetaTrader's documents
                                        // say 63); -1: all of it
    std::vector<std::string> alerts, journal;            // what Alert() showed and Print() wrote
    int last_error = 0;                 // GetLastError()
    std::map<std::string, std::string> files;            // by name; they outlive the program that wrote them
    std::map<int, OpenFile> open_files;
    std::map<long, std::deque<std::string>> searches;    // what FileFindFirst() found and nobody has read yet
    std::vector<Remains> remains;       // what a file held when it was deleted or emptied: neither overwrites the disk
    bool read_only = false;             // no file can be opened to write
    size_t disk_room = SIZE_MAX;        // how many bytes can still be written
    bool keeps_files = false;           // another program on the computer has them open, and FileDelete() fails
    std::map<long, NetHandle> net;      // wininet.dll's open handles
    uint system_error = 0;              // and kernel32::GetLastError()
    int last_handle = 0;

    //--- The account
    long login = 5551234;
    std::map<int, std::string> texts;   // AccountInfoString() and TerminalInfoString(), where a test wants its own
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
    std::vector<Request> requests;      // what the program sent, or tried to
    std::deque<ChartEvent> events;      // what EventChartCustom() sent and the chart has not delivered yet
    std::function<Reply(const std::string &, const std::string &)> server;   // (path, body) -> the answer
};
inline Terminal terminal;

//--- strings and numbers ------------------------------------------------------------------------
inline int StringLen(const string &s) { return (int)(s.ascii ? s.s.size() : utf16(s.s).size()); }
inline ushort StringGetCharacter(const string &s, int i)
{ return i < 0 || i >= StringLen(s) ? (ushort)0 : s.ascii ? (ushort)(uchar)s.s[(size_t)i] : (ushort)utf16(s.s)[(size_t)i]; }
inline string StringSubstr(const string &s, int from, int n = -1)
{
    if(from < 0 || from >= StringLen(s) || n == 0) return string();
    const size_t count = n < 0 ? std::string::npos : (size_t)n;
    return s.ascii ? string(s.s.substr((size_t)from, count)) : string(utf8(utf16(s.s).substr((size_t)from, count)));
}
inline int StringFind(const string &s, const string &what, int from = 0)
{
    const size_t at = s.ascii ? s.s.find(what.s, (size_t)from) : utf16(s.s).find(utf16(what.s), (size_t)from);
    return at == std::string::npos ? -1 : (int)at;
}
inline int StringReplace(string &s, const string &a, const string &b)
{
    int n = 0;
    for(size_t at = 0; !a.s.empty() && (at = s.s.find(a.s, at)) != std::string::npos; at += b.s.size(), n++)
        s.s.replace(at, a.s.size(), b.s);
    s = string(std::string(s.s));
    return n;
}
inline int StringSplit(const string &s, ushort sep, MqlArray<string> &out)
{
    out.v.clear();
    if(s.s.empty()) return 0;
    std::string part;
    for(char c : s.s) if((ushort)(uchar)c == sep) { out.v.push_back(string(part)); part.clear(); } else part += c;
    out.v.push_back(string(part));
    return (int)out.v.size();
}
inline string ShortToString(ushort c) { return string(utf8(std::u16string(1, (char16_t)c))); }
// `n` counts the elements of the array: bytes, or UTF-16 characters. The text's closing 0 is one of them; -1 is all.
template <class C, class Text> int text_to_array(const Text &text, MqlArray<C> &a, int start, int n)
{
    if(n == 0) mql_stop("the reference does not say how much of a text a count of 0 is (WHOLE_ARRAY is 0 in MQL4)");
    MqlArray<C> all;
    all.v.assign(text.begin(), text.end());
    all.v.push_back(0);
    return ArrayCopy(a, all, start, 0, n);
}
template <class C> int StringToCharArray(const string &s, MqlArray<C> &a, int start = 0, int n = -1, uint page = CP_ACP)
{ return text_to_array(s.ascii ? s.s : page == CP_UTF8 ? utf8(utf16(s.s)) : in_own_page(utf16(s.s)), a, start, n); }
inline int StringToShortArray(const string &s, MqlArray<ushort> &a, int start = 0, int n = -1)
{ return text_to_array(utf16(s.s), a, start, n); }
template <class C> size_t text_end(const MqlArray<C> &a, int from, int n)   // a text ends at its 0
{
    size_t end = (size_t)from;
    while(end < a.v.size() && (n < 0 || end < (size_t)(from + n)) && a.v[end]) end++;
    return end;
}
template <class C> string CharArrayToString(const MqlArray<C> &a, int from = 0, int n = -1, uint page = CP_ACP)
{
    const std::string bytes(a.v.begin() + from, a.v.begin() + (long)text_end(a, from, n));
    return string(page == CP_UTF8 ? bytes : in_own_page(bytes));
}
inline string ShortArrayToString(const MqlArray<ushort> &a, int from = 0, int n = -1)
{ return string(utf8(std::u16string(a.v.begin() + from, a.v.begin() + (long)text_end(a, from, n)))); }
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
template <class... A> std::string joined(const A &...a) { std::string all; ((all += string(a).s), ...); return all; }
template <class... A> void Print(const A &...a) { terminal.journal.push_back(joined(a...)); }
template <class... A> void PrintFormat(const A &...a) { Print(StringFormat(a...)); }
template <class... A> void Alert(const A &...a) { terminal.alerts.push_back(joined(a...)); }
inline datetime TimeCurrent() { return terminal.server_time; }
inline datetime TimeLocal() { return terminal.local_time; }
inline datetime TimeGMT() { return terminal.local_time - terminal.zone; }
inline int TimeGMTOffset() { return (int)-terminal.zone; }
inline uint GetTickCount() { return (uint)terminal.ticks; }   // starts again at 0 after 49.7 days
#ifdef __MQL5__
inline ulong GetTickCount64() { return terminal.ticks; }
#endif
inline void Sleep(int ms) { terminal.pass(terminal.indicator ? 1 : ms); }   // an indicator may not sleep, but its loop takes time
inline bool IsStopped() { return terminal.stop_at && terminal.utc >= terminal.stop_at; }
inline int GetLastError() { return terminal.last_error; }
#ifdef __MQL5__
enum { ACCOUNT_MARGIN_MODE = 150, ACCOUNT_CURRENCY_DIGITS, ACCOUNT_FIFO_CLOSE, ACCOUNT_HEDGE_ALLOWED };
enum { ACCOUNT_MARGIN_MODE_RETAIL_NETTING, ACCOUNT_MARGIN_MODE_EXCHANGE, ACCOUNT_MARGIN_MODE_RETAIL_HEDGING };
#endif
inline long AccountInfoInteger(int p)
{
#ifdef __MQL5__
    if(p == ACCOUNT_MARGIN_MODE) return terminal.netting ? ACCOUNT_MARGIN_MODE_RETAIL_NETTING : ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
#endif
    return p == ACCOUNT_LOGIN ? terminal.login : p == ACCOUNT_LEVERAGE ? 100 :
           p == ACCOUNT_TRADE_MODE ? ACCOUNT_TRADE_MODE_DEMO : 0;
}
inline double AccountInfoDouble(int p)
{ return p == ACCOUNT_BALANCE ? terminal.balance : p == ACCOUNT_EQUITY || p == ACCOUNT_MARGIN_FREE ? terminal.equity : 0.0; }
inline string text_of(int p, const char *usual) { return terminal.texts.count(p) ? string(terminal.texts[p]) : string(usual); }
inline string AccountInfoString(int p) { return text_of(p, p == ACCOUNT_CURRENCY ? "USD" : "account"); }
inline long TerminalInfoInteger(int p) { return p == TERMINAL_CONNECTED ? 1 : 7; }
inline string TerminalInfoString(int p) { return text_of(p, "terminal"); }
inline int MQLInfoInteger(int p)
{
    return p == MQL_PROGRAM_TYPE ? (terminal.indicator ? PROGRAM_INDICATOR : PROGRAM_EXPERT) :
           p == MQL_TESTER ? terminal.in_tester : p == MQL_DLLS_ALLOWED ? terminal.dlls_allowed : 0;
}
inline string MQLInfoString(int) { return "robot"; }
inline int SymbolsTotal(bool) { return 1; }
inline string SymbolName(int, bool) { return "EURUSD"; }
inline bool SymbolSelect(const string &, bool) { return true; }
inline long SymbolInfoInteger(const string &, int) { return 5; }
inline double SymbolInfoDouble(const string &, int) { return 0.5; }
inline string SymbolInfoString(const string &, int) { return "text"; }
inline bool SymbolInfoTick(const string &, MqlTick &t) { t = MqlTick{terminal.server_time, 1.1, 1.2, 1.1, 1}; return true; }
inline bool EventSetTimer(int seconds)
{ terminal.timer = seconds; terminal.timer_at = terminal.ticks + (ulong)seconds * 1000; return true; }
inline void EventKillTimer() { terminal.timer = 0; }
inline bool EventChartCustom(long, int id, long number, double real, const string &text)
{ terminal.events.push_back({CHARTEVENT_CUSTOM + id, number, real, StringSubstr(text, 0, terminal.event_text)}); return true; }
inline void ExpertRemove() { terminal.removed++; }
inline long ChartID() { return terminal.chart; }
inline void ChartRedraw(long = 0) {}
inline int ChartIndicatorsTotal(long, int) { return 0; }
inline string ChartIndicatorName(long, int, int) { return ""; }
inline bool ChartIndicatorDelete(long, int, const string &) { terminal.removed++; return true; }
inline int ChartWindowFind() { return 0; }
inline int ChartWindowFind(long, const string &) { return 0; }
inline long ChartGetInteger(long, int, int = 0) { return 0; }

//--- files: one folder, which every program of the terminal can read --------------------------------
inline bool FileIsExist(const string &name, int = 0) { return terminal.files.count(name.s) > 0; }
inline void leave_remains(const string &name) { if(FileIsExist(name)) terminal.remains.push_back({name.s, terminal.files[name.s]}); }
inline bool FileDelete(const string &name, int = 0)
{
    if(terminal.keeps_files) return false;
    leave_remains(name);
    return terminal.files.erase(name.s) > 0;
}
inline int FileOpen(const string &name, int flags, short = 0, uint page = CP_ACP)
{
    const bool reads = flags & FILE_READ, writes = flags & FILE_WRITE;
    if((!reads && !writes) || !(flags & FILE_TXT) == !(flags & FILE_BIN)) mql_stop("this way to open a file is not simulated");
    if(writes ? terminal.read_only : !FileIsExist(name)) { terminal.last_error = 5004; return INVALID_HANDLE; }
    if(!reads) { leave_remains(name); terminal.files[name.s].clear(); }   // FILE_WRITE alone makes the file again, empty
    // Where FILE_READ|FILE_WRITE begins the reference does not say. Here it is the end, so a program has to seek.
    const size_t at = reads && writes ? terminal.files[name.s].size() : 0;
    terminal.open_files[++terminal.last_handle] = OpenFile{name.s, at, flags, page == CP_UTF8};
    return terminal.last_handle;
}
inline OpenFile &open_file(int handle, int flags = 0)
{
    if(!terminal.open_files.count(handle)) mql_stop("a file handle that is not open");
    if((terminal.open_files[handle].flags & flags) != flags) mql_stop("the file was not opened for this");
    return terminal.open_files[handle];
}
inline void FileClose(int handle) { open_file(handle); terminal.open_files.erase(handle); }
inline void FileFlush(int handle) { open_file(handle); }
inline ulong FileSize(int handle) { return terminal.files[open_file(handle).name].size(); }
inline bool FileSeek(int handle, long offset, int origin)
{
    OpenFile &file = open_file(handle);
    const long size = (long)FileSize(handle), to = offset + (origin == SEEK_SET ? 0 : origin == SEEK_CUR ? (long)file.at : size);
    if(to < 0 || to > size) return false;
    file.at = (size_t)to;
    return true;
}
inline uint write_bytes(int handle, int kind, std::string bytes)
{
    OpenFile &file = open_file(handle, FILE_WRITE | kind);
    bytes.resize(std::min(bytes.size(), terminal.disk_room));
    terminal.disk_room -= bytes.size();
    terminal.files[file.name].replace(file.at, bytes.size(), bytes);
    file.at += bytes.size();
    return (uint)bytes.size();
}
inline uint FileWriteString(int handle, const string &text, int = -1)   // in the file's code page
{ return write_bytes(handle, FILE_TXT, open_file(handle).utf8 ? text.s : in_own_page(utf16(text.s))); }
inline string FileReadString(int handle, int = -1)   // one line
{
    OpenFile &file = open_file(handle, FILE_READ | FILE_TXT);
    const std::string &all = terminal.files[file.name];
    const size_t end = std::min(all.find("\r\n", file.at), all.size());
    const std::string line = all.substr(file.at, end - file.at);
    file.at = std::min(end + 2, all.size());
    return file.utf8 ? line : in_own_page(line);
}
inline uint FileWriteArray(int handle, const MqlArray<uchar> &a, int start = 0, int n = WHOLE_ARRAY)
{
    MqlArray<uchar> part;
    ArrayCopy(part, a, 0, start, n);
    return write_bytes(handle, FILE_BIN, std::string(part.v.begin(), part.v.end()));
}
inline uint FileReadArray(int handle, MqlArray<uchar> &a, int start = 0, int n = WHOLE_ARRAY)   // to the file's end, unless n says less
{
    OpenFile &file = open_file(handle, FILE_READ | FILE_BIN);
    const std::string bytes = terminal.files[file.name].substr(file.at);
    MqlArray<uchar> all;
    all.v.assign(bytes.begin(), bytes.end());
    const int count = ArrayCopy(a, all, start, 0, n);
    file.at += (size_t)count;
    return (uint)count;
}
inline bool FileFindNext(long search, string &name)
{
    if(!terminal.searches.count(search)) mql_stop("a search that is not open");
    std::deque<std::string> &found = terminal.searches[search];
    if(found.empty()) return false;
    name = found.front();
    found.pop_front();
    return true;
}
inline void FileFindClose(long search)
{ if(!terminal.searches.erase(search)) mql_stop("a search that is not open"); }
inline long FileFindFirst(const string &filter, string &name, int = 0)
{
    const std::string head = filter.s.substr(0, filter.s.find('*'));
    if(head.size() + 1 != filter.s.size()) mql_stop("only a filter that ends in its one * is simulated");
    std::deque<std::string> found;
    for(const auto &file : terminal.files) if(!file.first.compare(0, head.size(), head)) found.push_back(file.first);
    if(found.empty()) return INVALID_HANDLE;
    const long search = ++terminal.last_handle;
    terminal.searches[search] = found;
    FileFindNext(search, name);
    return search;
}

//--- the network --------------------------------------------------------------------------------
// One call of the server, over either transport. False: the program gets no answer.
inline bool call_server(const Request &request, long timeout, Reply &reply)
{
    const size_t nth = terminal.requests.size();
    terminal.requests.push_back(request);
    terminal.requests[nth].at = terminal.utc;
    reply = terminal.server(request.path, request.body);   // it finds the rest in terminal.requests.back()
    if(reply.fault == ANSWERED) { terminal.requests[nth].code = reply.code; return true; }
    if(reply.fault != NO_CONNECTION) terminal.pass(timeout);
    return false;
}
inline std::string endpoint(const string &url) { return url.s.substr(url.s.find("/robot/")); }
template <class C> int WebRequest(const string &, const string &url, const string &headers, int timeout, const MqlArray<C> &data,
                                  MqlArray<C> &result, string &result_headers)
{
    if(terminal.indicator) { terminal.last_error = 4014; return -1; }   // an indicator may not call it
    Reply reply;
    const std::string body(data.v.begin(), data.v.end());
    const bool answered = call_server(Request{endpoint(url), body, headers.s, url.s.rfind("https://", 0) == 0}, timeout, reply);
    result_headers = "";
    if(!answered) { terminal.last_error = reply.fault == NO_CONNECTION ? 5201 : 5202; return -1; }
    result.v.assign(reply.body.begin(), reply.body.end());
    return reply.code;
}

// wininet.dll, as far as the SDK uses it: a session, a connection and a request, each opened from the one before.
namespace kernel32 { inline uint GetLastError() { return terminal.system_error; } }
inline NetHandle &net_handle(long handle)
{
    if(!terminal.net.count(handle)) mql_stop("a network handle that is not open");
    return terminal.net[handle];
}
inline long open_handle(const NetHandle &from) { terminal.net[++terminal.last_handle] = from; return terminal.last_handle; }
inline int InternetCloseHandle(long handle) { net_handle(handle); terminal.net.erase(handle); return 1; }
typedef MqlArray<ushort> Text;
inline long InternetOpenW(const Text &agent, int, const Text &, const Text &, uint)   // the first call of every request
{
    if(!terminal.dlls_allowed) mql_stop("a DLL was called, and \"Allow DLL imports\" is off");
    NetHandle session;
    session.request.headers = "User-Agent: " + ShortArrayToString(agent).s + "\r\n";
    return open_handle(session);
}
inline int InternetSetOptionW(long handle, int option, long &value, int)
{ if(option == 6) net_handle(handle).timeout = value; return 1; }   // the time to wait for an answer
inline long InternetConnectW(long session, const Text &, int, const Text &, const Text &, int, uint, int)
{ return open_handle(NetHandle(net_handle(session))); }
inline long HttpOpenRequestW(long connection, const Text &, const Text &path, const Text &, const Text &, const MqlArray<Text> &,
                             uint flags, int)
{
    NetHandle request = net_handle(connection);
    request.request.path = endpoint(ShortArrayToString(path));
    request.request.secure = (flags & 0x00800000) && !(flags & 0x00003000);   // TLS, and no fault of a certificate is ignored
    return open_handle(request);
}
inline int HttpAddRequestHeadersW(long handle, const Text &headers, int n, uint)
{ net_handle(handle).request.headers += ShortArrayToString(headers, 0, n).s; return 1; }
inline int HttpSendRequestExW(long handle, long, long, uint, int) { net_handle(handle); return 1; }
inline int InternetWriteFile(long handle, const MqlArray<uchar> &bytes, int n, int &written)
{
    for(written = 0; written < n; written++) net_handle(handle).request.body += (char)bytes[written];
    return 1;
}
inline int HttpEndRequestW(long handle, long, uint, int)   // the request is whole: the server gets it
{
    NetHandle &h = net_handle(handle);
    if(call_server(h.request, h.timeout, h.reply)) return 1;
    terminal.system_error = h.reply.fault == NO_CONNECTION ? 12029 : 12002;
    return 0;
}
inline int HttpQueryInfoW(long handle, int what, MqlArray<uchar> &out, int &bytes, int &)
{
    if(what != 19) mql_stop("only the status code of an answer is simulated");
    const std::string code = std::to_string(net_handle(handle).reply.code);
    for(size_t i = 0; i < code.size(); i++) { out[(long)i * 2] = (uchar)code[i]; out[(long)i * 2 + 1] = 0; }
    bytes = (int)code.size() * 2;
    return 1;
}
inline int InternetReadFile(long handle, MqlArray<uchar> &out, int n, int &read)
{
    NetHandle &h = net_handle(handle);
    for(read = 0; read < n && h.read < h.reply.body.size(); read++) out[read] = (uchar)h.reply.body[h.read++];
    return 1;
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
