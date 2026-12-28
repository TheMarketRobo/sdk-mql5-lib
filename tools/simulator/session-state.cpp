// The session an indicator keeps for its next load.
//
// The terminal takes an indicator off the chart and loads it again when the customer picks another
// timeframe, changes an input or applies a template, and after an update of the product. The SDK writes
// the session to a file then, and the program that is loaded next goes on in it. All programs of a
// terminal share the folder of that file, so it is sealed: only the same licence key opens it.
//
// The SDK runs here, in one dialect, in the simulated terminal of terminal.hpp. A case puts a test
// indicator on a chart, loads it again, and looks at the files and at what reached the test server.
// bash tools/test-session-state.sh builds and runs them all for both dialects.
#include SDK_FILE
#include <cstring>
#include <memory>
#include <random>
#include <sys/wait.h>
#include <unistd.h>

//--- the checks ----------------------------------------------------------------------------------
static int failures = 0;
static void expect(bool ok, const std::string &what)
{ if(!ok) { failures++; std::printf("      not so: %s\n", what.c_str()); } }

//--- licence keys and tokens: made while the test runs, with the look of real ones -----------------
static const std::string BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
static std::string any(size_t n, const std::string &of)
{
    static std::mt19937 random(17);
    std::string text;
    while(text.size() < n) text += of[random() % of.size()];
    return text;
}
static std::string licence_key()
{
    std::string key = any(36, "0123456789abcdef");
    for(size_t dash : {8, 13, 18, 23}) key[dash] = '-';
    return key;
}
static std::string base64url(const std::string &in)
{
    std::string out;
    unsigned val = 0;
    int bits = -6;
    for(unsigned char c : in)
    {
        val = (val << 8) + c;
        for(bits += 8; bits >= 0; bits -= 6) out += BASE64[(val >> bits) & 63];
    }
    if(bits > -6) out += BASE64[((val << 8) >> (bits + 8)) & 63];
    return out;
}
static const std::string KEY = licence_key(), OTHER_KEY = licence_key();

//--- the test server -----------------------------------------------------------------------------
static const long LIFETIME = 300;   // of a token, in seconds
static const long GRACE = 300;      // and how long after its end the server still lets it end a session, which SDK 1.7.0 uses
static struct Server
{
    std::vector<std::string> tokens;   // every one it gave out; the last one counts
    int starts = 0, ends = 0, heartbeats = 0, refused = 0;
    bool stop = false;                 // it asks the program to stop

    std::string new_token()
    {
        tokens.push_back(base64url("{\"alg\":\"HS256\"}") + "." +
                         base64url("{\"session_id\":\"" + std::to_string(starts) + "\",\"iat\":" + std::to_string(terminal.utc) +
                                   ",\"exp\":" + std::to_string(terminal.utc + LIFETIME) + "}") + "." + any(43, BASE64));
        return tokens.back();
    }
    Reply answer(const Request &request)
    {
        if(request.path == "/robot/start")
        {
            starts++;
            return Reply{200, "{\"jwt\":\"" + new_token() + "\",\"session_id\":\"" + std::to_string(starts) +
                              "\",\"expires_in\":" + std::to_string(LIFETIME) + "}"};
        }
        if(tokens.empty() || request.headers.find("Authorization: Bearer " + tokens.back() + "\r\n") == std::string::npos)
        { refused++; return Reply{403, "{\"message\":\"Forbidden\"}"}; }
        if(request.path == "/robot/end") { ends++; return Reply{200, "{\"status\":\"success\"}"}; }
        heartbeats++;
        return Reply{200, stop ? "{\"status\":\"termination_requested\",\"termination_reason\":\"The licence has ended.\"}"
                               : "{\"status\":\"success\"}"};
    }
} server;

//--- an indicator built on the SDK, and the chart it is on -----------------------------------------
class Indicator : public CTMKR_RobotBase
{
public:
    Indicator() : CTMKR_RobotBase("11111111-2222-3333-4444-555555555555"_s) {}
};
static std::shared_ptr<Indicator> program;
static void load(const std::string &key = KEY)   // OnInit()
{
    program = std::make_shared<Indicator>();
    expect(program->on_init(key) == INIT_SUCCEEDED, "OnInit() succeeds");
}
static void unload(int reason)   // OnDeinit()
{
    program->on_deinit(reason);
    program.reset();
    terminal.events.clear();
}
static void run(long seconds)   // time passes, the timer fires, the chart delivers its events
{
    for(const long end = terminal.utc + seconds; terminal.utc < end;)
    {
        terminal.pass(1000);
        if(terminal.timer) program->on_timer();
        for(; !terminal.events.empty(); terminal.events.pop_front())
        {
            const ChartEvent event = terminal.events.front();
            program->on_chart_event(event.id, event.number, event.real, event.text);
        }
    }
}
static void saved_session()   // a session has started, and the indicator is off the chart until its next load
{
    load();
    run(5);
    unload(REASON_CHARTCHANGE);
}
static bool goes_on(const std::string &key = KEY)   // it is loaded again: in the session it had, or in a new one?
{
    const int starts = server.starts, heartbeats = server.heartbeats;
    load(key);
    run(5);
    expect(server.heartbeats > heartbeats && !server.refused, "the server takes its heartbeats");
    return server.starts == starts;
}

//--- what the folder shows -------------------------------------------------------------------------
static bool shows(const std::string &bytes, const std::string &secret)   // as text of one byte a character, or of two
{
    std::string narrow = bytes;
    narrow.erase(std::remove(narrow.begin(), narrow.end(), '\0'), narrow.end());
    return bytes.find(secret) != std::string::npos || narrow.find(secret) != std::string::npos;
}
static void expect_nothing_to_read(const std::string &when)
{
    std::string names, bytes, left;
    for(const auto &file : terminal.files) { names += file.first + "\n"; bytes += file.second + "\n"; }
    for(const Remains &r : terminal.remains) left += r.bytes + "\n";
    std::vector<std::string> secrets = {KEY.substr(0, 8), KEY.substr(24), OTHER_KEY.substr(0, 8), OTHER_KEY.substr(24)};
    for(const std::string &token : server.tokens)   // what it says, and its signature
        for(size_t dot : {token.find('.'), token.rfind('.')}) secrets.push_back(token.substr(dot + 1, 16));
    for(const std::string &secret : secrets)
    {
        const std::string what = &secret - &secrets[0] < 4 ? "of a licence key " : "of a token ";
        expect(!shows(names, secret), "no file name shows a part " + what + when);
        expect(!shows(bytes, secret), "no file shows a part " + what + when);
        expect(!shows(left, secret), "no deleted file leaves a part " + what + "on the disk " + when);
    }
}

//--- the files of SDK 1.7.0 and older: one line of text, under a name with the start of the key ------
static std::string old_name(const std::string &kind, long chart, const std::string &key)
{ return "TMR_" + kind + "_" + std::to_string(chart) + "_" + key.substr(0, 8) + ".dat"; }
static void old_session(long chart, const std::string &key, long ends, const std::string &account = "")   // of the newest token
{
    terminal.files[old_name("session", chart, key)] = std::to_string(server.starts) + "|" + std::to_string(LIFETIME) + "|" +
                                                      std::to_string(ends) + "|" + key + "|" + server.tokens.back() + account;
}
static void old_session_of_this_chart(const std::string &account = "")   // left by an older build that is about to be loaded again
{
    saved_session();
    terminal.files.clear();
    terminal.remains.clear();
    old_session(terminal.chart, KEY, terminal.utc + LIFETIME - 5, account);
}
static void expect_old_file_is_used_up(size_t size)
{
    expect(terminal.files.empty(), "the file is used once");
    expect_nothing_to_read("after the first load");
    bool written_over = false;
    for(const Remains &r : terminal.remains) written_over |= r.name == old_name("session", 77, KEY) && r.bytes.size() == size;
    expect(written_over, "the old file was written over, all of it, before it was deleted");
}

struct Case { const char *name; void (*run)(); };
static std::vector<Case> cases;
#define CASE(name) \
    static void name(); static const bool name##_is_listed = (cases.push_back({#name, name}), true); static void name()

//--- the cases -----------------------------------------------------------------------------------
CASE(the_seal_is_hmac_sha256)
{
    struct { int number; std::string key, data, mac; } examples[] = {   // RFC 4231's test cases
        {1, std::string(20, '\x0b'), "Hi There", "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"},
        {2, "Jefe", "what do ya want for nothing?", "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"},
        {3, std::string(20, '\xaa'), std::string(50, '\xdd'), "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe"},
        {6, std::string(131, '\xaa'), "Test Using Larger Than Block-Size Key - Hash Key First",
         "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"},
        {7, std::string(131, '\xaa'), "This is a test using a larger than block-size key and a larger than block-size data. The key needs "
                                      "to be hashed before being used by the HMAC algorithm.",
         "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2"},
    };
    for(const auto &example : examples)
    {
        MqlArray<uchar> key, data, mac;
        key.v.assign(example.key.begin(), example.key.end());
        data.v.assign(example.data.begin(), example.data.end());
        TMKRHmacSha256(key, data, mac);
        std::string hex;
        for(uchar byte : mac.v) hex += StringFormat("%02x", byte).s;
        expect(hex == example.mac, "it is the published one of test case " + std::to_string(example.number));
    }
}
CASE(a_sealed_file_keeps_any_text)
{
    std::string text = "caf\u00e9 \u20ac|";
    for(int length = 0; length < 200; length += 13, text += any(13, BASE64))
    {
        expect(TMKRSealedWrite("any.dat", KEY, text), "it is written");
        expect(TMKRSealedRead("any.dat", KEY) == string(text), "and read as it was");
        expect(terminal.files["any.dat"].size() == 32 + text.size(), "in its own bytes, and 32 for the seal");
    }
}
CASE(a_sealed_file_shows_no_pattern_of_its_text)
{
    std::string bytes[2];
    for(int i = 0; i < 2; i++)   // the same letter 320 times, and once with another letter at the end
    {
        expect(TMKRSealedWrite("any.dat", KEY, std::string(319, 'a') + (i ? "b" : "a")), "it is written");
        bytes[i] = terminal.files["any.dat"];
    }
    std::set<std::string> blocks;
    for(size_t at = 0; at < bytes[0].size(); at += 32) blocks.insert(bytes[0].substr(at, 32));
    expect(blocks.size() == bytes[0].size() / 32, "no block comes twice");
    int same = 0;
    for(size_t at = 0; at < bytes[0].size(); at++) same += bytes[0][at] == bytes[1][at];
    expect(same < 16, "one changed letter changes all of the file: " + std::to_string(same) + " bytes are the same");
}
CASE(the_next_load_goes_on_in_the_session)
{
    saved_session();
    expect(terminal.files.size() == 1, "one file keeps the session");
    expect(goes_on(), "the session goes on");
    expect(terminal.files.empty(), "the file is used once");
    expect(server.ends == 0 && terminal.alerts.empty(), "the server and the customer notice nothing");
}
CASE(no_file_shows_the_key_or_the_token)
{
    saved_session();
    expect_nothing_to_read("while the indicator is off the chart");
    goes_on();
    expect_nothing_to_read("after its next load");
}
CASE(a_restart_of_the_terminal_keeps_the_session)
{
    saved_session();
    Terminal next;   // its files are all it has from the one before
    next.files = terminal.files;
    next.server = terminal.server;
    next.indicator = true;
    next.server_time = next.local_time = next.utc = terminal.utc + 60;
    next.ticks = 90000;
    terminal = next;
    expect(goes_on(), "the session goes on");
}
CASE(a_session_whose_token_has_ended_is_not_used)
{
    saved_session();
    terminal.pass(LIFETIME * 1000);
    expect(!goes_on(), "a new session starts");
    expect(terminal.files.empty(), "the file is gone");
}
CASE(another_licence_key_opens_nothing)
{
    saved_session();
    const std::string sealed = terminal.files.begin()->second;
    terminal.files.clear();
    load(OTHER_KEY);
    unload(REASON_PARAMETERS);
    terminal.files.begin()->second = sealed;   // under the name the other key looks for
    expect(!goes_on(OTHER_KEY), "a new session starts");
}
CASE(a_file_under_another_name_opens_nothing)
{
    saved_session();
    const std::string sealed = terminal.files.begin()->second;
    terminal.files.clear();
    terminal.chart = 88;
    saved_session();
    terminal.files.begin()->second = sealed;   // the file of chart 77
    expect(!goes_on(), "a new session starts");
}
CASE(a_file_that_was_changed_opens_nothing)
{
    saved_session();
    const auto whole = *terminal.files.begin();
    std::vector<std::string> changed = {"", whole.second.substr(0, 1), whole.second.substr(0, 32), whole.second + "0",
                                        whole.second.substr(0, whole.second.size() - 1)};
    for(size_t at = 0; at < whole.second.size(); at += 1 + whole.second.size() / 40)
    {
        changed.push_back(whole.second);
        changed.back()[at] ^= 1;
    }
    for(const std::string &bytes : changed)
    {
        terminal.files = {{whole.first, bytes}};
        expect(!goes_on(), "a new session starts, with file " + std::to_string(&bytes - &changed[0]));
        expect(terminal.files.empty(), "and the file is gone");
        if(failures) return;
        program.reset();
    }
}
CASE(a_session_that_cannot_be_kept_costs_a_new_start_and_no_more)
{
    saved_session();
    const size_t size = terminal.files.begin()->second.size();
    for(const size_t room : {SIZE_MAX, (size_t)0, (size_t)20, (size_t)32, size - 1})   // SIZE_MAX: the file cannot be opened
    {
        load();
        run(5);
        terminal.read_only = room == SIZE_MAX;
        terminal.disk_room = room;
        unload(REASON_CHARTCHANGE);
        terminal.read_only = false;
        terminal.disk_room = SIZE_MAX;
        expect(terminal.files.empty(), "no file stays, with room for " + std::to_string(room) + " bytes");
        expect(!goes_on() && terminal.alerts.empty(), "a new session starts, and the customer sees no alert");
        unload(REASON_REMOVE);
    }
}
CASE(an_indicator_that_is_removed_leaves_no_file)
{
    saved_session();
    goes_on();
    unload(REASON_REMOVE);
    expect(terminal.files.empty(), "no file stays");
    expect(server.ends == 1, "and the session is over");
}
CASE(an_older_build_s_session_makes_room_for_a_new_one)   // SDK 1.6.1 or older: nobody can tell whose account it is for
{
    old_session_of_this_chart();
    const size_t size = terminal.files.begin()->second.size();
    expect(!goes_on(), "a new session starts");
    expect(server.ends == 1 && terminal.alerts.empty(), "the old one is over, and the customer notices nothing");
    expect_old_file_is_used_up(size);
}
CASE(a_session_that_names_its_account_goes_on)   // SDK 1.7.0
{
    terminal.texts[ACCOUNT_SERVER] = "Сервер|実 1";   // the file has a | between two values
    old_session_of_this_chart("|5551234|Сервер|実 1");
    const size_t size = terminal.files.begin()->second.size();
    expect(goes_on(), "the session goes on");
    expect(server.ends == 0 && terminal.alerts.empty(), "the server and the customer notice nothing");
    expect_old_file_is_used_up(size);
}
CASE(a_session_that_names_another_account_makes_room_for_a_new_one)
{
    old_session_of_this_chart("|7770001|account");
    const size_t size = terminal.files.begin()->second.size();
    expect(!goes_on(), "a new session starts");
    expect(server.ends == 1, "the old one is over");
    expect_old_file_is_used_up(size);
}
CASE(an_older_build_s_session_that_has_ended_is_cleaned_up)
{
    old_session_of_this_chart();
    terminal.pass(LIFETIME * 1000);
    expect(!goes_on(), "a new session starts");
    expect(terminal.files.empty(), "the old file is gone");
    expect_nothing_to_read("after the first load");
}
CASE(an_older_build_s_file_that_makes_no_sense_is_cleaned_up)
{
    for(const std::string &text : {std::string(), std::string("|"), KEY, "1|300|" + KEY, "x|y|z|" + KEY + "|" + KEY})
    {
        terminal.files[old_name("session", terminal.chart, KEY)] = text;
        expect(!goes_on(), "a new session starts");
        expect(terminal.files.empty(), "the old file is gone");
        program.reset();
    }
    expect_nothing_to_read("after the first load");
}
CASE(an_older_build_s_session_of_another_key_is_not_used)
{
    saved_session();
    terminal.files.clear();
    old_session(77, KEY.substr(0, 8) + OTHER_KEY.substr(8), terminal.utc + 60);   // its name is the one of KEY
    expect(!goes_on(), "a new session starts");
    expect(terminal.files.empty(), "the old file is gone");
    expect_nothing_to_read("after the first load");
}
CASE(older_files_that_nobody_will_use_are_cleaned_up)
{
    saved_session();
    terminal.files.clear();
    old_session(88, KEY, terminal.utc - GRACE);                             // left on another chart
    old_session(77, OTHER_KEY, terminal.utc - GRACE, "|5551234|account");   // by another product, or before the key was changed
    load();
    expect(terminal.files.empty(), "they are gone");
    expect_nothing_to_read("after the load");
}
CASE(older_files_that_are_still_in_use_stay_as_they_are)
{
    saved_session();
    terminal.files.clear();
    old_session(88, KEY, terminal.utc + 60);
    old_session(77, OTHER_KEY, terminal.utc - GRACE + 1, "|5551234|account");
    terminal.files["TMR_session_notes.txt"] = "not a session";
    const auto before = terminal.files;
    load();
    expect(terminal.files == before, "another chart's, another product's and a file that is none of the SDK's");
}
CASE(an_indicator_the_server_stopped_stays_stopped)
{
    server.stop = true;
    load();
    run(5);
    expect(server.ends == 1, "the session is over");
    unload(REASON_CHARTCHANGE);
    expect_nothing_to_read("while the indicator is off the chart");
    load();
    run(60);
    expect(server.starts == 1, "its next load starts nothing");
    unload(REASON_REMOVE);
    expect(terminal.files.empty(), "taking it off the chart ends that");
    server.stop = false;
    expect(!goes_on(), "and a new session can start");
}
CASE(an_indicator_an_older_build_stopped_stays_stopped)
{
    terminal.files[old_name("killed", terminal.chart, KEY)] = "KILLED:2025.12.21 09:00";
    load();
    run(60);
    expect(server.starts == 0, "its next load starts nothing");
    unload(REASON_CHARTCHANGE);
    load();
    expect(server.starts == 0, "nor does the one after it");
    unload(REASON_REMOVE);
    expect(terminal.files.empty(), "taking it off the chart ends that");
    expect(!goes_on(), "and a new session can start");
}

int main(int n, char **names)
{
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    int ran = 0, failed = 0;
    for(const Case &c : cases)
    {
        if(n > 1 && std::none_of(names + 1, names + n, [&](const char *name) { return !std::strcmp(c.name, name); })) continue;
        const pid_t child = fork();   // a process of its own: a fresh terminal, server and SDK, and a crash ends one case
        if(child == 0)
        {
            alarm(60);
            terminal.indicator = true;
            terminal.server = [](const std::string &, const std::string &) { return server.answer(terminal.requests.back()); };
            const size_t objects = heap().alive.size();
            c.run();
            program.reset();
            expect(heap().alive.size() == objects, "every object is deleted");
            expect(terminal.open_files.empty() && terminal.searches.empty() && terminal.net.empty(), "every handle is closed");
            std::fflush(stdout);
            _exit(failures != 0);
        }
        int status = 0;
        waitpid(child, &status, 0);
        ran++;
        failed += status != 0;
        std::printf("  %s  %s%s\n", status ? "FAIL" : "ok  ", c.name, WIFSIGNALED(status) ? ": it crashed or did not end" : "");
    }
    std::printf("%d of %d cases passed\n", ran - failed, ran);
    return failed != 0 || ran == 0;
}
