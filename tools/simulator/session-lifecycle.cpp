// The life of a session: how a product built on the SDK starts one, keeps it, and ends it.
//
// The SDK runs here, in one dialect, in the simulated terminal of terminal.hpp, against the test server of
// server.hpp. A case puts a test robot or indicator on a chart, lets time pass, and reads what was sent.
// bash tools/test-session-lifecycle.sh builds and runs them all for both dialects.
//
// A change of what the SDK does starts with a case that fails. Add CASE(what_should_happen) after the
// others; it gets a process, a terminal and a server of its own. In it:
//
//   - attach_robot() or attach_indicator() puts the program on the chart, run(seconds) lets time pass, and
//     detach(REASON_...) takes it off. A program that is still there at the end is closed with the terminal.
//   - The clocks are the first fields of `terminal`, and a case may set them at any moment. Summer time is
//     terminal.zone += 3600, terminal.local_time += 3600.
//   - The server answers by itself. server.next(endpoint, answer or fault, times) scripts its next answers,
//     and its public fields change how it goes on. server.hpp shows both.
//   - times(), codes() and said() read what was sent; terminal.alerts is what the customer saw. Take the
//     value to expect from docs/api/, not from the code under test.
//
// Then run the case by its name, see it fail for the reason you had in mind, and keep that output with the
// record of the change, outside this repository. It shows every call with its time and the answer's code,
// and what the terminal showed and logged.
//
//     bash tools/test-session-lifecycle.sh what_should_happen > <the record>/red-what_should_happen.txt
#include SDK_FILE
#include "server.hpp"
#include <csignal>
#include <memory>
#include <sys/wait.h>
#include <unistd.h>

static const char KEY[] = "test-api-key", VERSION[] = "11111111-2222-3333-4444-555555555555";
static const long MAGIC = 777, START = terminal.utc;
static Server server;

//--- the checks ----------------------------------------------------------------------------------
static int failures = 0;
static void expect(bool ok, const std::string &what)
{ if(!ok) { failures++; std::printf("      %s\n", what.c_str()); } }
static void expect_eq(const std::string &got, const std::string &want, const std::string &what)
{ expect(got == want, what + "\n        got  " + got + "\n        want " + want); }

//--- a robot and an indicator built on the SDK ---------------------------------------------------
static int max_trades = 3;                  // the robot's one input
static int inputs_set = 0, inputs_told = 0; // how often it was given a new value, and told that it was
class Config : public ITMKR_RobotConfig
{
public:
    Config() { define_schema(); }
    void define_schema() override
    { m_schema->add_field(CTMKR_ConfigField::create_integer("max_trades"_s, "Max trades"_s, true, 3)); }
    void apply_defaults() override {}
    string to_json() override { return "{\"max_trades\":" + std::to_string(max_trades) + "}"; }
    bool update_from_json(const CTMKR_JAVal &) override { return true; }
    bool update_field(string, string value) override { inputs_set++; max_trades = (int)StringToInteger(value); return true; }
    string get_field_as_string(string) override { return max_trades; }
};
class Robot : public CTMKR_RobotBase
{
public:
    Robot() : CTMKR_RobotBase(VERSION, new Config()) {}
    void on_config_changed(string) override { inputs_told++; }
};
class Indicator : public CTMKR_RobotBase
{
public:
    Indicator() : CTMKR_RobotBase(VERSION) { set_indicator_short_name("Test indicator"_s); }
};

//--- the chart it is on --------------------------------------------------------------------------
static std::shared_ptr<CTMKR_RobotBase> program;
static void detach(int reason)   // OnDeinit()
{
    if(!program) return expect(false, "a program is on the chart, to be taken off");
    program->on_deinit(reason);
    program.reset();
    terminal.events.clear();
}
static void handled()   // one of its handlers has returned: a program that asked to be removed goes now
{
    if(terminal.removed) detach(terminal.indicator ? REASON_REMOVE : REASON_PROGRAM);
}
static int attached(int result)   // OnInit() has returned
{
    if(result == INIT_SUCCEEDED) handled(); else detach(REASON_INITFAILED);
    return result;
}
static int attach_robot()
{
    terminal.indicator = false;
    terminal.removed = 0;
    server.config = "{\"max_trades\":3}";
    program = std::make_shared<Robot>();
    return attached(program->on_init(KEY, MAGIC));
}
static int attach_indicator()
{
    terminal.indicator = true;
    terminal.removed = 0;
    server.config = "";
    program = std::make_shared<Indicator>();
    return attached(program->on_init(KEY));
}
static void run(long seconds)   // time passes, the timer fires, the chart delivers its events
{
    for(const long end = terminal.utc + seconds; terminal.utc < end;)
    {
        terminal.pass(1000);
        if(program && terminal.timer && terminal.ticks >= terminal.timer_at)
        {
            terminal.timer_at = terminal.ticks + (ulong)terminal.timer * 1000;
            program->on_timer();
            handled();
        }
        while(program && !terminal.events.empty())
        {
            const ChartEvent event = terminal.events.front();
            terminal.events.pop_front();
            program->on_chart_event(event.id, event.number, event.real, event.text);
            handled();
        }
    }
}

//--- what it sent --------------------------------------------------------------------------------
static std::string each(const std::string &path, const std::function<std::string(const Request &)> &of)
{
    std::string all;
    for(const Request &r : terminal.requests) if(r.path == path) all += (all.empty() ? "" : ",") + of(r);
    return all;
}
static std::string times(const std::string &path)   // the seconds at which an endpoint was called: "1,31,61"
{ return each(path, [](const Request &r) { return std::to_string(r.at - START); }); }
static std::string codes(const std::string &path)   // and how it answered; 0: the program got no answer
{ return each(path, [](const Request &r) { return std::to_string(r.code); }); }
static std::string heartbeats_taken()   // the numbers the server took, each once: one can come again when its answer is lost
{
    std::string all;
    long last = 0;
    for(long number : server.accepted) if(number != last) all += (all.empty() ? "" : ",") + std::to_string(last = number);
    return all;
}
static std::string said(const Request &r, const std::string &place) { return at(read_json(r.body), place); }
static std::string said(const std::string &path, const std::string &place)   // by every call of an endpoint
{ return each(path, [&](const Request &r) { return said(r, place); }); }

static std::string without_tokens(std::string text)   // the server's look real to a secret scan
{
    for(size_t at; (at = text.find("eyJ")) != std::string::npos;) text.replace(at, text.find('"', at) - at, "<token>");
    return text;
}
static void tell_all()   // what happened, for the reader of a failed case
{
    for(const Request &r : terminal.requests)
        std::printf("      %+5ld s  %-16s %3d  %.300s\n", r.at - START, r.path.c_str(), r.code, without_tokens(r.body).c_str());
    for(const std::string &alert : terminal.alerts) std::printf("      alert    %s\n", alert.c_str());
    for(const std::string &line : terminal.journal) std::printf("      journal  %s\n", line.c_str());
}
struct Case { const char *name; void (*run)(); };
static std::vector<Case> cases;
#define CASE(name) \
    static void name(); static const bool name##_is_listed = (cases.push_back({#name, name}), true); static void name()

//--- the cases -----------------------------------------------------------------------------------
CASE(a_start_opens_one_session)
{
    expect(attach_robot() == INIT_SUCCEEDED, "OnInit() succeeds");
    expect(server.active, "the server has a session");
    expect_eq(times("/robot/start"), "0", "one start, at once");
    expect(!terminal.requests.empty() && terminal.requests.front().secure, "it goes over TLS");
    expect_eq(said("/robot/start", "api_key"), "\"test-api-key\"", "it says which licence it is for");
    expect_eq(said("/robot/start", "robot_version_uuid"), "\"11111111-2222-3333-4444-555555555555\"",
              "and which version of the product");
    expect_eq(said("/robot/start", "magic_number"), "777", "and the robot's magic number");
    expect_eq(said("/robot/start", "static_fields.account_login"), "5551234", "and the trading account");
    expect(terminal.timer == 1, "the timer fires every second");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(three_heartbeats_one_interval_apart)
{
    server.interval = 30;
    attach_robot();
    run(90);
    expect_eq(times("/robot/heartbeat"), "1,31,61", "the first heartbeat follows the start, the next ones the server's interval");
    expect_eq(said("/robot/heartbeat", "sequence"), "1,2,3", "each has the next number");
    expect_eq(codes("/robot/heartbeat"), "200,200,200", "and the server takes them all");
}
CASE(a_token_is_refreshed_before_it_expires)
{
    attach_robot();
    run(600);
    expect_eq(times("/robot/refresh"), "240,480", "a token of 300 seconds is replaced 60 seconds before its end");
    expect_eq(codes("/robot/refresh"), "200,200", "with the token it replaces");
    expect_eq(codes("/robot/heartbeat"), "200,200,200,200,200,200,200,200,200,200",
              "and every heartbeat carries the one that counts");
}
CASE(a_config_change_is_applied_once_and_acknowledged)
{
    attach_robot();
    run(90);
    server.change = R"({"id":"7","request":[{"field_name":"max_trades","new_value":5}],"created_at":"2025-12-21T10:01:30.000Z"})";
    run(180);
    expect(max_trades == 5, "the robot trades with the new value");
    expect(inputs_set == 1 && inputs_told == 1, "it was given it once, and told so once");
    expect_eq(said("/robot/heartbeat", "config_change_results.request_id"), "absent,absent,absent,\"7\",absent",
              "the heartbeat after the one that brought the change says what became of it");
    const Request *answer = nullptr;
    for(const Request &r : terminal.requests) if(said(r, "config_change_results") != "absent") answer = &r;
    if(!answer) return expect(false, "a heartbeat acknowledges the change");
    expect_eq(said(*answer, "config_change_results.status"), "\"all_accepted\"", "all of it");
    expect_eq(said(*answer, "config_change_results.results.0.field_name"), "\"max_trades\"", "this input");
    expect_eq(said(*answer, "config_change_results.results.0.accepted"), "true", "was accepted");
    expect(server.change.empty(), "the server stops asking");
}
CASE(a_termination_the_server_asks_for_removes_the_robot)
{
    attach_robot();
    run(30);
    server.termination = "The licence has ended.";
    run(300);
    expect(!program, "the robot is off the chart");
    expect_eq(said("/robot/end", "reason"), "\"user_request\"", "it ends its session once");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"The licence has ended.\"", "in the server's own words");
    expect(!server.active, "the server closed the session");
    expect_eq(terminal.requests.back().path, "/robot/end", "nothing is sent after that");
    expect(terminal.alerts.size() == 1, "the customer is told once");
}
CASE(a_clean_end_closes_the_session)
{
    attach_robot();
    run(90);
    detach(REASON_REMOVE);
    run(120);
    expect_eq(times("/robot/end"), "90", "one end, when the customer takes the robot off the chart");
    expect_eq(said("/robot/end", "reason"), "\"user_request\"", "because the customer asked for it");
    expect(!server.active, "the server closed the session");
    expect_eq(terminal.requests.back().path, "/robot/end", "nothing is sent after that");
    expect(terminal.timer == 0, "the timer is off");
    expect(terminal.files.empty(), "no file stays behind");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_restart_resumes_the_saved_session)
{
    attach_indicator();
    run(90);
    detach(REASON_CHARTCHANGE);   // the customer picks another timeframe: the terminal loads the indicator again
    expect(terminal.files.size() == 1, "the session is saved");
    attach_indicator();
    run(90);
    expect_eq(times("/robot/start"), "0", "the session of the first start goes on");
    expect_eq(times("/robot/end"), "", "it never ended");
    expect_eq(heartbeats_taken(), "1,2,3,4", "the server sees one row of heartbeats");
    expect(terminal.files.empty(), "a saved session is used once");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_connection_that_comes_back_keeps_the_session)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", NO_CONNECTION);
    server.next("/robot/heartbeat", REPLY_LOST);
    run(400);
    expect(program != nullptr, "the robot stays on the chart");
    expect_eq(times("/robot/start"), "0", "in the session it started");
    expect_eq(times("/robot/end"), "", "which goes on");
    expect_eq(heartbeats_taken().substr(0, 8), "1,2,3,4,", "no heartbeat is missing at the server");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_lost_connection_ends_the_robot)
{
    attach_robot();
    run(30);
    server.offline = true;
    run(3600);
    expect(!program, "the robot is off the chart");
    expect(!terminal.alerts.empty() && terminal.alerts.front().find("Connection lost") != std::string::npos,
           "the customer is told why");
}
CASE(summer_time_keeps_the_session)
{
    attach_robot();
    run(90);
    terminal.zone += 3600;   // the computer's clock and its time zone move on together
    terminal.local_time += 3600;
    run(500);
    long before = START;
    for(const Request &r : terminal.requests) if(r.path == "/robot/heartbeat")
    {
        expect(r.at - before <= server.interval, "the heartbeats are never further apart than the server's interval");
        before = r.at;
    }
    expect(terminal.utc - before <= server.interval, "and go on to the end");
    expect_eq(times("/robot/refresh"), "240,480", "the token is refreshed when it would have been");
    expect_eq(times("/robot/start"), "0", "the robot stays in its session");
    expect_eq(times("/robot/end"), "", "which goes on");
}

int main(int n, char **names)
{
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    for(int i = 1; i < n; i++)
        if(std::none_of(cases.begin(), cases.end(), [&](const Case &c) { return !std::strcmp(c.name, names[i]); }))
        { std::printf("there is no case %s\n", names[i]); return 2; }
    int ran = 0, failed = 0;
    for(const Case &c : cases)
    {
        if(n > 1 && std::none_of(names + 1, names + n, [&](const char *name) { return !std::strcmp(c.name, name); })) continue;
        std::fflush(stdout);
        const pid_t child = fork();   // a process of its own: a fresh terminal, server and SDK, and a crash ends one case
        if(child == 0)
        {
            alarm(20);
            terminal.server = [](const std::string &, const std::string &) { return server.answer(terminal.requests.back()); };
            const size_t objects = heap().alive.size();
            c.run();
            if(program) detach(REASON_CLOSE);   // the customer closes the terminal
            expect(heap().alive.size() == objects, "every object is deleted");
            expect(terminal.open_files.empty() && terminal.net.empty(), "every handle is closed");
            if(failures) tell_all();
            std::fflush(stdout);
            _exit(failures != 0);
        }
        int status = 0;
        waitpid(child, &status, 0);
        ran++;
        failed += status != 0;
        std::printf("  %s  %s%s\n", status ? "FAIL" : "ok  ", c.name,
                    WIFSIGNALED(status) ? WTERMSIG(status) == SIGALRM ? ": it does not end" : ": it crashed" : "");
    }
    std::printf("%d of %d cases passed\n", ran - failed, ran);
    return failed != 0;
}
