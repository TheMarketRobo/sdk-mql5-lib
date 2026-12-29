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
static int max_trades = 3;                  // the robot's inputs: a whole number,
static std::map<std::string, string> others;   // and one of each other kind, as the text it was given
static bool inputs_valid = true;            // whether it takes the ones its start gives it
static int inputs_set = 0, inputs_told = 0; // how often it was given a new value, and told that it was
class Config : public ITMKR_RobotConfig
{
public:
    Config() { define_schema(); }
    void define_schema() override
    {
        m_schema->add_field(CTMKR_ConfigField::create_integer("max_trades"_s, "Max trades"_s, true, 3));
        m_schema->add_field(CTMKR_ConfigField::create_decimal("risk"_s, "Risk in percent"_s, true, 1));
        m_schema->add_field(CTMKR_ConfigField::create_boolean("fridays"_s, "Trade on Fridays"_s, true, true));
        m_schema->add_field(CTMKR_ConfigField::create_radio("style"_s, "Style"_s, true, "calm"_s)
                                ->with_option("calm"_s, "Calm"_s)->with_option("fast"_s, "Fast"_s));
        m_schema->add_field(CTMKR_ConfigField::create_multiple("markets"_s, "Markets"_s, true)
                                ->with_option("london"_s, "London"_s)->with_option("tokyo"_s, "Tokyo"_s));
    }
    void apply_defaults() override {}
    string to_json() override { return "{\"max_trades\":" + std::to_string(max_trades) + "}"; }
    bool update_from_json(const CTMKR_JAVal &) override { return inputs_valid; }
    bool update_field(string field, string value) override
    {
        inputs_set++;
        if(field == "max_trades"_s) max_trades = (int)StringToInteger(value); else others[field.s] = value;
        return true;
    }
    string get_field_as_string(string field) override { return field == "max_trades"_s ? string(max_trades) : others[field.s]; }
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
    deinit(*program, reason);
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
template <class R> static int attach()   // a robot of this class
{
    terminal.indicator = false;
    terminal.removed = 0;
    server.config = "{\"max_trades\":3}";
    program = std::make_shared<R>();
    return attached(program->on_init(KEY, MAGIC));
}
static int attach_robot() { return attach<Robot>(); }
static int attach_indicator(const char *key)
{
    terminal.indicator = true;
    terminal.removed = 0;
    server.config = "";
    program = std::make_shared<Indicator>();
    return attached(program->on_init(key));
}
static int attach_indicator() { return attach_indicator(KEY); }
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

static bool journal_says(const std::string &text)
{
    return std::any_of(terminal.journal.begin(), terminal.journal.end(),
                       [&](const std::string &line) { return line.find(text) != std::string::npos; });
}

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
static void a_refresh_names_the_kind_of_the_account()   // of the one the terminal is logged in to then
{
    run(250);
    terminal.trade_mode = ACCOUNT_TRADE_MODE_REAL;
    run(250);
    expect_eq(said("/robot/start", "static_fields.account_trade_mode"), "\"DEMO\"", "the start says what kind of account it is");
    expect_eq(said("/robot/refresh", "static_fields.account_trade_mode"), "\"DEMO\",\"REAL\"", "and so does each refresh, in the same words");
    expect_eq(codes("/robot/refresh"), "200,200", "a server that does not read it renews the token all the same");
}
CASE(each_refresh_of_a_robot_names_the_kind_of_the_account) { attach_robot(); a_refresh_names_the_kind_of_the_account(); }
CASE(each_refresh_of_an_indicator_does_so_too) { attach_indicator(); a_refresh_names_the_kind_of_the_account(); }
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
CASE(applied_values_are_sent_with_their_types)
{
    attach_robot();
    run(30);
    server.change = R"({"id":"7","request":[{"field_name":"max_trades","new_value":5},{"field_name":"risk","new_value":0.5},
        {"field_name":"fridays","new_value":false},{"field_name":"style","new_value":"fast"},
        {"field_name":"markets","new_value":["london","tokyo"]}],"created_at":"2025-12-21T10:00:30.000Z"})";
    run(100);
    const Request answer = terminal.requests.back();
    expect_eq(said(answer, "config_change_results.status"), "\"all_accepted\"", "the robot takes all five");
    const char *const values[] = {"5", "0.50000000", "false", "\"fast\"", "[\"london\",\"tokyo\"]"};
    for(int i = 0; i < 5; i++)
    {
        const std::string item = "config_change_results.results." + std::to_string(i) + ".", name = said(answer, item + "field_name");
        expect_eq(said(answer, item + "applied_value"), values[i], name + " has this value now");
        expect_eq(said(answer, item + "requested_value"), values[i], "the one that was asked for");
    }
}
CASE(an_applied_value_is_what_the_input_can_hold)   // also when it was asked for in another form
{
    attach_robot();
    run(30);
    server.change = R"({"id":"7","request":[{"field_name":"max_trades","new_value":5.7},{"field_name":"risk","new_value":"0.5"},
        {"field_name":"fridays","new_value":"true"},{"field_name":"fridays","new_value":1}],"created_at":"2025-12-21T10:00:30.000Z"})";
    run(100);
    const Request answer = terminal.requests.back();
    const std::string item = "config_change_results.results.";
    expect(max_trades == 5, "a whole number has no fraction");
    expect_eq(said(answer, item + "0.applied_value"), "5", "and none is said to be there");
    expect_eq(said(answer, item + "0.requested_value"), "5.70000000", "though it was asked for");
    expect_eq(said(answer, item + "1.applied_value"), "0.50000000", "a number is no text");
    expect_eq(said(answer, item + "2.applied_value"), "true", "a switch is on or off");
    expect_eq(said(answer, item + "3.applied_value"), "true", "and not 1 or 0");
}
// The words that docs/schemas/robot_config_component_schema/v1.json has for the condition of a "dependsOn".
CASE(each_condition_of_a_dependent_input_has_the_word_of_the_schema)
{
    const char *const words[] = {"equals", "notEquals", "greaterThan", "lessThan", "greaterThanOrEqual", "lessThanOrEqual",
                                 "contains", "notContains"};
    for(int i = 0; i < 8; i++)
    {
        CTMKR_ConfigDependency depends;
        depends.set_numeric_value("max_trades"_s, (ENUM_TMKR_DEPENDENCY_CONDITION)i, 5);
        CTMKR_JAVal *const json = depends.to_json();
        expect_eq(at(read_json(json->to_string().s), "condition"), std::string("\"") + words[i] + "\"", "condition " + std::to_string(i));
        delete json;
    }
}
class OwnConfig : public Config   // it checks an input that its schema does not name
{
public:
    bool validate_field(string, string, string &) override { return true; }
};
class OwnRobot : public CTMKR_RobotBase
{
public:
    OwnRobot() : CTMKR_RobotBase(VERSION, new OwnConfig()) {}
};
CASE(an_input_without_a_schema_has_the_value_it_was_asked_to_take)
{
    attach<OwnRobot>();
    run(30);
    server.change = R"({"id":"7","request":[{"field_name":"lots","new_value":2}],"created_at":"2025-12-21T10:00:30.000Z"})";
    run(100);
    expect_eq(said(terminal.requests.back(), "config_change_results.results.0.applied_value"), "2", "as it was asked for");
    expect(program && server.change.empty(), "and the robot goes on");
}
CASE(a_start_that_brings_no_config_change_is_not_answered)   // it says null
{
    attach_robot();
    run(70);
    expect_eq(said("/robot/heartbeat", "config_change_results.status"), "absent,absent", "nobody asked for a change");
}
class KeepsItsInputs : public Robot   // its code switches config changes off
{
public:
    KeepsItsInputs() { set_enable_config_change_requests(false); }
};
CASE(disabled_config_changes_are_rejected_not_ignored)
{
    attach<KeepsItsInputs>();
    run(30);
    server.change = R"({"id":"7","request":[{"field_name":"max_trades","new_value":5}],"created_at":"2025-12-21T10:00:30.000Z"})";
    run(210);
    expect(max_trades == 3 && inputs_set == 0 && inputs_told == 0, "the robot keeps its value, and nobody asks it");
    expect_eq(said("/robot/heartbeat", "config_change_results.request_id"), "absent,absent,\"7\",absent",
              "the heartbeat after the one that brought the change answers it");
    expect_eq(said("/robot/heartbeat", "config_change_results.status"), "absent,absent,\"all_rejected\",absent", "with a no");
    const std::string item = "config_change_results.results.0.";
    expect_eq(said("/robot/heartbeat", item + "field_name"), "absent,absent,\"max_trades\",absent", "for this input");
    expect_eq(said("/robot/heartbeat", item + "accepted"), "absent,absent,false,absent", "which was not accepted");
    expect_eq(said("/robot/heartbeat", item + "error_code"), "absent,absent,\"READ_ONLY_FIELD\",absent", "because it cannot be changed now");
    expect_eq(said("/robot/heartbeat", item + "error_message"),
              "absent,absent,\"This robot does not accept changes to its settings while it is running.\",absent", "in words for the customer");
    expect(server.change.empty(), "the server stops asking");
    expect(program && server.active && terminal.alerts.empty(), "the robot goes on, and the customer sees no alert");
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
    attach_indicator();
    run(90);
    detach(REASON_REMOVE);
    run(120);
    expect_eq(times("/robot/end"), "90", "one end, when the customer takes the indicator off the chart");
    expect_eq(said("/robot/end", "reason"), "\"user_request\"", "because the customer asked for it");
    expect(!server.active, "the server closed the session");
    expect_eq(terminal.requests.back().path, "/robot/end", "nothing is sent after that");
    expect(terminal.timer == 0, "the timer is off");
    expect(terminal.files.empty(), "no file stays behind");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(an_indicator_sends_no_trades_whatever_the_server_says)   // it places none; a robot's are in deal-reporting.cpp
{
    const std::string asks = "\"telemetry\":{\"deals\":true,\"deals_at_end\":true}";
    attach_indicator();
    server.next("/robot/heartbeat", Reply{200, "{\"status\":\"success\"," + asks + "}"});
    run(90);
    expect_eq(times("/robot/heartbeat"), "1,61", "the server asked, and a heartbeat followed");
    expect_eq(said("/robot/heartbeat", "deals") + " " + said("/robot/heartbeat", "positions"), "absent,absent absent,absent",
              "none of them carries any");
    server.next("/robot/heartbeat", Reply{200, "{\"status\":\"termination_requested\"," + asks + "}"});
    run(60);
    expect_eq(times("/robot/end"), "121", "it asked again, and ended the session");
    expect_eq(said("/robot/end", "deals"), "absent", "nor does its end");
}
static void stopped_by_the_terminal(const std::function<void()> &stop)
{
    attach_robot();
    run(90);
    stop();
    run(120);
    expect(!program, "the robot is off the chart");
    expect_eq(times("/robot/end"), "", "its end is not sent: MetaTrader sends nothing for a robot that it has told to stop");
    expect(journal_says("SDK Info: MetaTrader stopped the robot before it could end its session. "
                        "The platform ends the session by itself within a few minutes."),
           "the journal says what becomes of the session");
    expect(!journal_says("SDK Error"), "and does not call it an error");
    expect(terminal.timer == 0, "the timer is off");
    expect(terminal.files.empty(), "no file stays behind");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_robot_that_is_taken_off_the_chart_leaves_its_session_to_the_platform)
{ stopped_by_the_terminal([] { detach(REASON_REMOVE); }); }
CASE(a_robot_that_only_removes_itself_does_so_too) { stopped_by_the_terminal([] { ExpertRemove(); handled(); }); }
CASE(a_robot_whose_end_the_server_refuses_says_so)   // should a terminal send it after all
{
    attach_robot();
    run(90);
    server.next("/robot/end", Reply{500, "{\"message\":\"Internal Server Error\"}"}, 2);
    detach(REASON_INITFAILED);
    expect(journal_says("SDK Error: End session failed. Code: 500"), "with the server's answer");
    expect(!journal_says("MetaTrader stopped the robot"), "and not that the terminal sent nothing");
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
CASE(three_failed_heartbeats_span_three_intervals)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", Reply{503, "{\"message\":\"Service Unavailable\"}"}, 1000);
    run(201);   // the first one fails at 61: this is 170 seconds later
    expect_eq(times("/robot/heartbeat"), "1,61,121,181", "each try comes one interval after the one before");
    expect(program != nullptr, "170 seconds after the first failure the robot is still on the chart");
}
CASE(the_documented_time_without_a_heartbeat_ends_the_robot)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", Reply{503, "{\"message\":\"Service Unavailable\"}"}, 1000);
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(times("/robot/heartbeat"), "1,61,121,181,241", "180 seconds after the first failure, with a try every interval");
    expect_eq(times("/robot/end"), "241", "it ends its session then");
    expect_eq(said("/robot/end", "reason"), "\"error_shutdown\"", "because of an error");
    expect(terminal.alerts.size() == 1, "the customer is told once");
    expect(journal_says("no heartbeat has succeeded in 180 seconds (4 tries). The last answer was HTTP 503."),
           "and the journal gives the real reason");
}
CASE(the_documented_time_follows_the_servers_interval)
{
    server.interval = 30;
    attach_robot();
    run(20);
    server.offline = true;
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(times("/robot/heartbeat"), "1,31,61,91,121", "three intervals of 30 seconds after the first failure");
}
CASE(a_computer_that_slept_has_its_tries_left)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", NO_CONNECTION, 2);
    run(31);
    terminal.pass(200 * 1000);   // it sleeps after the first of them, and has no network yet when it wakes up
    run(120);
    expect(program != nullptr && server.active, "the robot is still on the chart, in its session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_connection_that_comes_and_goes_keeps_the_robot)
{
    attach_robot();
    for(int token = 0; token < 10; token++)   // for as long as ten tokens last
    {
        run(token ? 170 : 200);
        server.next("/robot/refresh", Reply{503, ""});
        server.next("/robot/heartbeat", NO_CONNECTION, 2);
        run(100);
    }
    expect_eq(codes("/robot/refresh"), "503,200,503,200,503,200,503,200,503,200,503,200,503,200,503,200,503,200,503,200",
              "the first refresh of every token fails, and the second one brings the next token");
    expect(program != nullptr && server.active, "each success starts the count again: the robot is still on the chart, in its session");
    expect_eq(times("/robot/start"), "0", "the one it started");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_heartbeat_refused_for_its_number_keeps_the_pace)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", Reply{409, R"({"status":409,"title":"Invalid Sequence Number","context":{"expected_sequence":2}})"}, 1000);
    run(3600);
    expect_eq(times("/robot/heartbeat"), "1,61,62,122,182,242", "the corrected number goes out at once, and then one try an interval");
    expect(!program, "the documented time holds for it too");
}
static int told_to_stop = 0;    // how often the robot was told that the server asks it to stop,
static std::string told_why;    // and with which reason
class ClosesItsTrades : public Robot
{
public:
    void on_termination_requested(string event_json) override
    {
        told_to_stop++;
        told_why = at(read_json(event_json.s), "reason");
        Robot::on_termination_requested(event_json);
    }
};
CASE(a_robot_hears_the_servers_whole_reason)
{
    terminal.event_text = 63;
    attach<ClosesItsTrades>();
    run(30);
    server.termination = R"(The licence has ended. Renew it on the page \"My licences\", then put the robot on the chart again.)";
    run(60);
    expect(!program, "the robot is off the chart");
    expect_eq(std::to_string(told_to_stop), "1", "it was told once that the server asked for it");
    expect_eq(told_why, "\"" + server.termination + "\"", "and why");
    expect(terminal.alerts.size() == 1, "the customer is told once");
}
CASE(the_end_of_another_product_leaves_this_one_alone)
{
    attach_robot();
    run(90);
    for(int event : {1005, 1002, 1003})   // termination requested, start and end, sent to every program on the chart
        EventChartCustom(0, event, 0, 0, R"({"reason":"ended","session_id":99})");
    run(60);
    expect(program != nullptr && server.active, "the robot is still on the chart, in its session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
class StopsItself : public Robot
{
public:
    void stop(const char *why) { m_sdk_context->terminate(string(why)); }
};
static void stops_itself(const char *why)
{
    attach<StopsItself>();
    run(90);
    static_cast<StopsItself *>(program.get())->stop(why);
    run(60);
    expect(!program, "the robot is off the chart");
    expect_eq(said("/robot/end", "reason"), "\"normal_shutdown\"", "its session ended once, as it wanted");
    expect(terminal.alerts.size() == 1 && terminal.alerts.front().find(why) != std::string::npos, "the customer is told why, once");
}
CASE(a_robot_that_ends_its_session_leaves_the_chart) { stops_itself("Daily loss limit reached"); }
CASE(a_robot_that_ends_its_session_leaves_the_chart_whatever_it_says) { stops_itself("Daily loss limit \"5%\" reached"); }
CASE(a_robot_that_ends_its_session_leaves_the_chart_in_any_language) { stops_itself("Дневной лимит убытка достигнут"); }
class HearsNothing : public ClosesItsTrades   // its OnChartEvent() does not pass the SDK's events on
{
public:
    void on_chart_event(const int, const long &, const double &, const string &) override {}
};
CASE(a_robot_whose_session_ended_leaves_the_chart_without_an_event_too)
{
    attach<HearsNothing>();
    run(30);
    server.termination = "The licence has ended.";
    run(60);
    expect(!program && !server.active, "the robot is off the chart, and its session is closed");
    expect_eq(std::to_string(told_to_stop), "1", "it was told once that the server asked for it");
    expect(terminal.alerts.size() == 1, "the customer is told once");
}
class StaysOnTheChart : public Robot   // its own handler replaces the SDK's
{
public:
    void on_termination_requested(string) override { told_to_stop++; }
};
CASE(a_robot_whose_own_handler_stays_leaves_the_chart_too)
{
    attach<StaysOnTheChart>();
    run(30);
    server.termination = "The licence has ended.";
    run(60);
    expect(!program && !server.active, "the robot is off the chart, and its session is closed");
    expect_eq(std::to_string(told_to_stop), "1", "it was told once that the server asked for it");
    expect(terminal.alerts.size() == 1 && terminal.alerts.front().find("The licence has ended.") != std::string::npos,
           "the customer is told why, once");
}
CASE(an_end_that_did_not_arrive_is_sent_again_with_its_reason)
{
    attach_robot();
    run(30);
    server.next("/robot/heartbeat", Reply{503, ""}, 1000);
    server.next("/robot/end", NO_CONNECTION);
    run(3600);
    const std::string why = "\"Connection lost: no heartbeat has succeeded in 180 seconds (4 tries). The last answer was HTTP 503.\"";
    expect_eq(codes("/robot/end"), "0,200", "the end is sent again before the robot leaves the chart");
    expect_eq(said("/robot/end", "reason"), "\"error_shutdown\",\"error_shutdown\"", "with the reason it had");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), why + "," + why, "in the same words");
    expect(!server.active, "and the session is closed");
}
CASE(lost_connection_is_not_reported_as_server_termination)
{
    attach<ClosesItsTrades>();
    run(30);
    server.offline = true;
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(std::to_string(told_to_stop), "0", "and was not told that the server asked for it");
    expect(journal_says("no heartbeat has succeeded in 180 seconds (4 tries). The last try got no answer. "
                        "The session token could not be renewed in 0 seconds (1 try). The last try got no answer."),
           "the journal gives the real reason, and counts one try as one");
}
static void one_refresh_fails(const Reply &reply)
{
    attach_robot();
    run(200);
    server.next("/robot/refresh", reply);   // the one at 240
    run(300);
    expect(program != nullptr && server.active, "the robot is still on the chart, in its session");
    expect_eq(times("/robot/start"), "0", "the one it started");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(transient_refresh_failure_keeps_the_robot)
{
    one_refresh_fails(Reply{503, ""});
    expect(std::count(terminal.journal.begin(), terminal.journal.end(),
                      "SDK Error: Token refresh failed. Code: 503. It is tried again in 30 seconds.") == 1,
           "the journal says what failed, and when it is tried again");
}
CASE(transient_refresh_failure_keeps_the_robot_json)
{
    one_refresh_fails(Reply{503, "{\"message\":\"Service Unavailable\"}"});
    expect(std::count(terminal.journal.begin(), terminal.journal.end(),
                      "SDK Error: Token refresh failed. Code: 503. It is tried again in 30 seconds. "
                      "Body: {\"message\":\"Service Unavailable\"}") == 1,
           "the journal says what failed, when it is tried again, and what the server answered");
}
CASE(transient_refresh_failure_keeps_the_robot_offline) { one_refresh_fails(Reply{0, "", NO_CONNECTION}); }
CASE(a_refresh_whose_answer_is_lost_keeps_the_robot) { one_refresh_fails(Reply{0, "", REPLY_LOST}); }
CASE(a_refresh_is_tried_again_after_every_fault_that_passes)
{
    attach_robot();
    run(200);
    server.next("/robot/refresh", Reply{429, R"({"title":"Too Many Requests","status":429,"code":"TMKR-3050"})"});
    server.next("/robot/refresh", Reply{408, ""});
    server.next("/robot/refresh", Reply{502, "<html>Bad Gateway</html>"});
    server.next("/robot/refresh", Reply{200, "{}"});
    server.next("/robot/refresh", Reply{200, R"({"jwt":"half-a-tok)"});
    run(300);
    expect_eq(codes("/robot/refresh"), "429,408,502,200,200,200",
              "too many requests, a request that took too long, no server, an empty answer, half an answer");
    expect_eq(times("/robot/refresh"), "240,270,300,330,360,390", "a try every 30 seconds, until one brings a new token");
    expect(!journal_says("half-a-tok"), "no part of a token is in the journal");
    expect(program != nullptr && server.active, "the robot is still on the chart, in its session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_token_that_cannot_be_renewed_ends_the_robot)
{
    server.interval = 300;   // the last heartbeat before the end is at 301
    attach_robot();
    run(30);
    server.next("/robot/refresh", Reply{503, ""}, 1000);
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(times("/robot/refresh"), "240,270,300,330,360,390,420,450,480,510,540,570,600",
              "a try every 30 seconds, until the token has been expired for 300");
    expect(terminal.alerts.size() == 1 && terminal.alerts.front().find("Connection lost") != std::string::npos,
           "the customer is told why, once");
    expect(journal_says("The session token could not be renewed in 360 seconds (13 tries). The last answer was HTTP 503."),
           "and the journal gives the real reason");
}
CASE(a_token_that_ran_out_is_named_when_its_heartbeats_end_the_robot)
{
    attach_robot();
    run(30);
    server.next("/robot/refresh", Reply{503, ""}, 1000);
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(codes("/robot/heartbeat"), "200,200,200,200,200,403,403,403,403", "the server refuses a heartbeat once the token has run out");
    expect(journal_says("[TMKR-2004]"), "the journal names the token then, not the licence key");
    expect(journal_says("no heartbeat has succeeded in 180 seconds (4 tries). The last answer was HTTP 403. "
                        "The session token could not be renewed in 240 seconds (9 tries). The last answer was HTTP 503."),
           "and in the end why it could not be renewed");
}
CASE(a_computer_clock_that_is_ahead_leaves_the_refresh_its_tries)
{
    terminal.local_time += 900;   // by more than a token lives
    a_token_that_cannot_be_renewed_ends_the_robot();
}
CASE(a_computer_that_slept_past_the_end_of_its_token_gets_a_new_one)
{
    attach_robot();
    run(100);
    terminal.pass(400 * 1000);   // the token has been expired for 200 seconds when it wakes up
    run(100);
    expect_eq(times("/robot/refresh"), "501", "it asks for a new token at once");
    expect_eq(codes("/robot/heartbeat"), "200,200,200,200", "and every heartbeat carries the one that counts");
    expect(program != nullptr && server.active, "the robot is still on the chart, in its session");
}
static void slept_and_cannot_renew_its_token(long seconds, const std::string &tries)
{
    server.interval = 300;
    attach_robot();
    run(100);
    server.next("/robot/refresh", Reply{503, ""}, 1000);
    terminal.pass(seconds * 1000);
    run(3600);
    expect(!program, "the robot is off the chart");
    expect_eq(times("/robot/refresh"), tries, "a try every 30 seconds, until the token has been expired for 300");
}
CASE(a_computer_that_slept_tries_for_as_long_as_the_server_takes_its_token) { slept_and_cannot_renew_its_token(400, "501,531,561,591,621"); }
CASE(a_computer_that_slept_for_longer_than_that_tries_once) { slept_and_cannot_renew_its_token(700, "801"); }
static void refresh_is_refused(const Reply &reply, const std::string &why)
{
    run(200);
    server.next("/robot/refresh", reply);
    run(60);
    expect(!program || program->is_killed(), "the product is off the chart, or switched off: MetaTrader 4 can keep an indicator");
    expect_eq(times("/robot/refresh"), "240", "it does not ask again");
    expect_eq(said("/robot/end", "reason"), "\"error_shutdown\"", "it ends its session once, because of an error");
    expect(terminal.alerts.size() == 1, "the customer is told once");
    expect(journal_says(why), "and the journal gives the server's own reason");
}
static const Reply EXPIRED{403, R"({"title":"License Expired","status":403,"detail":"The \"Pro\" licence ended yesterday.","code":"TMKR-2005"})"};
CASE(a_refused_refresh_removes_the_robot)
{
    attach_robot();
    refresh_is_refused(EXPIRED, "(HTTP 403): The \"Pro\" licence ended yesterday. [TMKR-2005]");
}
CASE(a_refused_refresh_removes_the_indicator)
{
    attach_indicator();
    refresh_is_refused(EXPIRED, "(HTTP 403): The \"Pro\" licence ended yesterday. [TMKR-2005]");
}
CASE(a_refused_refresh_removes_the_robot_unauthorized)
{
    attach_robot();
    refresh_is_refused(Reply{401, "{\"message\":\"Unauthorized\"}"}, "(HTTP 401): Unauthorized");
}
CASE(a_refused_refresh_removes_the_robot_forbidden)
{
    attach_robot();
    refresh_is_refused(Reply{403, "{\"message\":\"Forbidden\"}"}, "(HTTP 403): Forbidden");
}
CASE(nothing_but_the_end_follows_a_refused_refresh)
{
    server.interval = 239;    // the second heartbeat is due in the second of the refresh,
    attach<HearsNothing>();   // and the robot leaves the chart one second later
    run(200);
    server.next("/robot/refresh", EXPIRED);
    server.next("/robot/end", NO_CONNECTION);
    run(60);
    expect_eq(times("/robot/refresh"), "240", "it does not ask again");
    expect_eq(times("/robot/end"), "240,241", "the end goes out at once, and again because it did not arrive");
    expect_eq(times("/robot/heartbeat"), "1", "the heartbeat that is due then does not");
}
static const Reply FULL{409, R"({"title":"Maximum Sessions Exceeded","status":409,"code":"TMKR-4004","context":{"active_sessions":1,"max_sessions":1}})"};
CASE(refused_start_is_waited_out)
{
    server.next("/robot/start", FULL, 6);
    attach_robot();
    expect_eq(times("/robot/start"), "0,60,120,180,240,300,360", "the start is tried again every minute");
    run(90);
    expect(program != nullptr && server.active, "and the robot runs once a session is free");
    expect(terminal.alerts.size() == 1, "the customer is told once that it waits");
}
CASE(refused_start_is_waited_out_by_an_indicator)   // whose OnInit() may not wait: every chart of the symbol would
{
    server.next("/robot/start", FULL, 6);
    expect(attach_indicator() == INIT_SUCCEEDED && terminal.utc == START, "OnInit() succeeds, at once");
    expect(program && program->get_start_refusal() == TMKR_START_MAX_SESSIONS, "the reason can be read while it waits");
    run(15);
    expect(terminal.alerts.size() == 1, "the customer is told within seconds");
    run(435);
    expect_eq(times("/robot/start"), "0,60,120,180,240,300,360", "the start is tried again every minute");
    expect(program && program->get_start_refusal() == TMKR_START_OK && server.active, "and it runs once a session is free");
    expect_eq(times("/robot/heartbeat"), "361,421", "with its heartbeats");
    expect(terminal.alerts.size() == 1, "the customer is told once that it waits");
}
CASE(an_indicator_loaded_again_while_it_waits_goes_on_waiting)
{
    server.next("/robot/start", FULL, 3);
    attach_indicator();
    run(90);
    detach(REASON_CHARTCHANGE);
    expect(terminal.files.empty() && terminal.timer == 0, "it leaves nothing behind");
    expect_eq(times("/robot/end"), "", "and has no session to end");
    attach_indicator();
    run(90);
    expect_eq(times("/robot/start"), "0,60,90,150", "loaded again, it tries at once, and then every minute");
    expect(program != nullptr && server.active, "and it runs once a session is free");
}
static void waits_in_vain(int (*attach_it)(), const Reply &refusal = FULL, const std::string &code = "TMKR-4004")
{
    server.next("/robot/start", refusal, 8);
    attach_it();
    run(500);
    expect_eq(times("/robot/start"), "0,60,120,180,240,300,360,420", "the start is tried for seven minutes");
    expect(!program || program->is_killed(), "then the product leaves the chart");
    expect(terminal.alerts.size() == 2, "the customer is told that it waits, and then that it ends");
    expect(!terminal.alerts.empty() && terminal.alerts.back().find("[" + code + "]") == 0, "and why");
}
CASE(refused_start_ends_the_robot_after_the_documented_time) { waits_in_vain(attach_robot); }
CASE(refused_start_ends_the_indicator_after_the_documented_time)
{
    waits_in_vain(attach_indicator);
    if(program) detach(REASON_CHARTCHANGE);   // MetaTrader 4 cannot remove it: it is still there, switched off
    expect(attach_indicator() == INIT_SUCCEEDED && server.active, "loaded again, it starts when a session is free");
}
CASE(a_robot_taken_off_the_chart_while_it_waits_goes_at_once)
{
    server.next("/robot/start", FULL, 100);
    terminal.stop_at = START + 90;
    attach_robot();
    expect_eq(std::to_string(terminal.utc - START) + " s, tries at " + times("/robot/start"), "90 s, tries at 0,60", "it goes when it is told to");
    expect(!program && terminal.alerts.size() == 1, "and the customer, who took it off, is told nothing more");
}
CASE(a_wait_for_a_free_session_goes_on_through_other_faults)
{
    server.next("/robot/start", FULL);
    server.next("/robot/start", Reply{0, "", NO_CONNECTION});
    server.next("/robot/start", Reply{503, ""});
    server.next("/robot/start", Reply{429, R"({"title":"Too Many Requests","status":429,"code":"TMKR-3050","context":{"retry_after":30}})"});
    attach_robot();
    expect_eq(times("/robot/start"), "0,60,120,180,240", "the start is tried again after each");
    expect(program && server.active && terminal.alerts.size() == 1, "and the robot runs once a session is free");
}
static void refused_for_good(const std::string &tries, const std::string &code)
{
    attach_robot();
    expect_eq(times("/robot/start"), tries, "the start is not tried again");
    expect(!program, "the robot leaves the chart at once");
    expect(!terminal.alerts.empty() && terminal.alerts.back().find("[" + code + "]") == 0, "and says why");
}
CASE(a_start_refused_for_an_expired_license_is_not_tried_again)
{
    server.next("/robot/start", EXPIRED, 9);
    refused_for_good("0", "TMKR-2005");
}
CASE(a_license_that_expires_ends_the_wait_for_a_free_session)
{
    server.next("/robot/start", FULL);
    server.next("/robot/start", EXPIRED, 9);
    refused_for_good("0,60", "TMKR-2005");
}
// A computer that starts can load its charts before its network is up.
static const Reply NO_ANSWER{0, "", NO_CONNECTION};
CASE(a_robot_waits_for_its_connection)
{
    server.next("/robot/start", NO_ANSWER, 2);
    attach_robot();
    expect_eq(times("/robot/start"), "0,60,120", "the start is tried again every minute");
    run(90);
    expect(program && server.active, "and the robot runs once the server answers");
    expect(terminal.alerts.size() == 1, "the customer is told once that it waits");
    const std::string told = terminal.alerts.empty() ? "" : terminal.alerts.front();
    expect(told.find("[TMKR-3020]") == 0 && told.find("it tries again every 60 seconds for 7 minutes") != std::string::npos,
           "for what, and how long");
    expect(told.find("last session") == std::string::npos, "and nothing about a session that is still open");
    expect(journal_says("SDK Info: The server answered after 120 seconds. The product has started."), "the journal says that it runs");
}
CASE(a_robot_leaves_when_no_connection_comes) { waits_in_vain(attach_robot, NO_ANSWER, "TMKR-3020"); }
CASE(a_wait_for_the_connection_goes_on_as_one_for_a_free_session)   // the one that the computer's end left open
{
    server.next("/robot/start", NO_ANSWER);
    server.next("/robot/start", FULL, 3);
    attach_robot();
    expect_eq(times("/robot/start"), "0,60,120,180,240", "the start is tried again every minute");
    expect(program && server.active && terminal.alerts.size() == 1, "and the robot runs once a session is free");
    expect(journal_says("SDK Info: A session became free after 240 seconds. The product has started."), "the journal says so");
}
CASE(a_robot_that_the_terminal_does_not_let_connect_is_told_at_once)   // only the customer can change that
{
    terminal.url_allowed = false;
    attach_robot();
    expect(!program && terminal.utc == START && terminal.requests.empty(), "the robot leaves the chart at once, and has sent nothing");
    expect(terminal.alerts.size() == 1, "the customer is told once");
    const std::string told = terminal.alerts.empty() ? "" : terminal.alerts.front();
    expect(told.find("[TMKR-3001]") == 0 && told.find("\"Allow WebRequest for listed URL\"") != std::string::npos &&
           told.find("https://api.themarketrobo.com") != std::string::npos, "with the setting, and the address it needs");
}
CASE(a_robot_that_may_not_connect_any_more_stops_its_wait)
{
    server.next("/robot/start", FULL, 9);
    terminal.meanwhile = [] { terminal.url_allowed = terminal.utc < START + 30; };
    refused_for_good("0", "TMKR-3001");
    expect_eq(std::to_string(terminal.utc - START), "60", "at its next try");
}
CASE(an_indicator_without_a_connection_leaves_at_once)   // it would draw while it waits, and nobody has said that it may
{
    server.offline = true;
    attach_indicator();
    run(5);
    expect_eq(times("/robot/start"), "0", "the start is not tried again");
    expect(!program || program->is_killed(), "the indicator leaves the chart");
    expect(terminal.alerts.size() == 1 && terminal.alerts.front().find("[TMKR-3020]") == 0, "and says why");
}
// An indicator reaches the server through a DLL, which its "Allow DLL imports" has to permit.
CASE(an_indicator_that_may_not_use_its_dll_names_the_setting)
{
    terminal.dlls_allowed = false;
    attach_indicator();
    expect(!program && terminal.requests.empty(), "the indicator leaves the chart, and has sent nothing");
    expect(terminal.alerts.size() == 1, "the customer is told once");
    expect(!terminal.alerts.empty() && terminal.alerts.front().find("[TMKR-3010]") == 0 &&
           terminal.alerts.front().find("\"Allow DLL imports\"") != std::string::npos, "with the name of the setting");
}
CASE(a_robot_needs_no_dll)
{
    terminal.dlls_allowed = false;
    attach_robot();
    run(90);
    expect(program && server.active && terminal.alerts.empty(), "the robot is in a session, and the customer sees no alert");
}
CASE(an_indicator_without_a_connection_is_not_told_to_change_that_setting)   // it is on, or nothing would be sent
{
    server.offline = true;
    attach_indicator();
    expect(journal_says("[TMKR-3011] TheMarketRobo: Indicator network request failed."), "the journal names the failed request");
    expect(!journal_says("DLL"), "and no DLL");
}
CASE(a_start_with_an_invalid_configuration_ends_its_session)
{
    inputs_valid = false;
    refused_for_good("0", "TMKR-9010");
    expect(!server.active, "no session stays open at the server");
    expect_eq(said("/robot/end", "reason"), "\"error_shutdown\"", "it was ended, as an error");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Initial configuration from the server failed validation\"", "with the reason");
    expect(terminal.alerts.size() == 1, "the customer is told once");
}
// GetTickCount() starts again at 0 when a computer has been on for 49.7 days. The times stay the same.
static void counter_starts_again_after(int seconds) { terminal.ticks = 4294967296UL - 1000UL * seconds; }
CASE(the_tick_counter_starts_again_while_heartbeats_fail)
{
    counter_starts_again_after(150);
    the_documented_time_without_a_heartbeat_ends_the_robot();
}
CASE(the_tick_counter_starts_again_while_a_token_cannot_be_renewed)
{
    counter_starts_again_after(400);
    a_token_that_cannot_be_renewed_ends_the_robot();
}
CASE(the_tick_counter_starts_again_while_a_start_waits)
{
    counter_starts_again_after(150);
    refused_start_is_waited_out();
}
CASE(heartbeat_continues_when_local_clock_moves_back_one_hour)
{
    attach_robot();
    run(90);
    terminal.zone -= 3600;   // summer time ends
    terminal.local_time -= 3600;
    run(300);
    expect_eq(times("/robot/heartbeat"), "1,61,121,181,241,301,361", "the heartbeats go on, one interval apart");
    expect_eq(codes("/robot/heartbeat"), "200,200,200,200,200,200,200", "and the server takes them all");
}
CASE(a_computer_just_started_sends_the_first_heartbeat_at_once)
{
    terminal.ticks = 5000;   // five seconds ago
    attach_robot();
    run(90);
    expect_eq(times("/robot/heartbeat"), "1,61", "the first heartbeat follows the start, the next one an interval later");
}
CASE(a_timer_that_fires_a_little_early_keeps_the_pace)
{
    attach_robot();
    run(30);
    terminal.ticks -= 5; terminal.timer_at -= 5;   // the calls after this one come 5 ms before the full second
    run(120);
    expect_eq(times("/robot/heartbeat"), "1,61,121", "no heartbeat is a second late");
}
CASE(a_start_without_an_account_waits_ten_seconds_whatever_the_clock_does)
{
    terminal.login = 0;   // the terminal has not logged in yet
    terminal.meanwhile = [set = false]() mutable
    { if(!set && terminal.utc == START + 5) { set = true; terminal.local_time -= 3600; } };
    attach_robot();
    expect_eq(times("/robot/start"), "10", "the start goes out after ten seconds");
}
CASE(heartbeats_go_on_while_the_market_is_closed)
{
    terminal.meanwhile = [] { terminal.server_time = START; };   // TimeCurrent() is the time of the last quote
    attach_robot();
    run(150);
    expect_eq(times("/robot/heartbeat"), "1,61,121", "one interval apart, while no quote comes in");
}
CASE(the_debug_log_keeps_its_pace_when_the_clock_moves_back)
{
    TMKRSetLogLevel(TMKR_LOG_ALL);
    server.interval = 30;
    attach_robot();
    run(90);
    terminal.local_time -= 3600;
    terminal.journal.clear();
    run(240);
    const auto lines = [](const char *text)
    {
        return std::to_string(std::count_if(terminal.journal.begin(), terminal.journal.end(),
                                            [&](const std::string &line) { return line.find(text) != std::string::npos; }));
    };
    expect_eq(lines("Waiting for heartbeat interval"), "8", "in four minutes a line about the wait every 30 seconds");
    expect_eq(lines("Dynamic data - Connected"), "4", "and one about the account every minute");
}
static void timeframe_changed_in(int hours)   // the customer lives so many hours east of UTC
{
    terminal.zone = hours * 3600;
    terminal.local_time += hours * 3600;
    attach_indicator();
    run(100);
    detach(REASON_CHARTCHANGE);
    attach_indicator();   // the token is good for 200 seconds more
    run(90);
    expect_eq(times("/robot/start"), "0", "the session of the first start goes on");
    expect_eq(times("/robot/end"), "", "it never ended");
    expect_eq(heartbeats_taken(), "1,2,3,4", "the server sees one row of heartbeats");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(saved_session_resumes_in_utc_plus_zone) { timeframe_changed_in(2); }
CASE(saved_session_resumes_in_utc_minus_zone) { timeframe_changed_in(-5); }
CASE(expired_saved_session_is_not_resumed_in_utc_minus_zone)
{
    terminal.zone = -5 * 3600;
    terminal.local_time -= 5 * 3600;
    attach_indicator();
    run(90);
    detach(REASON_CHARTCHANGE);
    run(900);
    server.active = false;   // the server has ended the silent session by itself
    attach_indicator();
    run(90);
    expect_eq(times("/robot/start"), "0,990", "a new session starts");
    expect_eq(times("/robot/end"), "", "the old one is not ended again");
    expect(program && server.active, "and the indicator is in it");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
static void saved_session_makes_room(int deinit_reason, long later, const char *key)
{
    attach_indicator();
    run(90);
    detach(deinit_reason);
    run(later);
    attach_indicator(key);
    const std::string now = std::to_string(90 + later);
    expect_eq(times("/robot/end"), now, "the server is asked to end the session that cannot go on");
    expect_eq(codes("/robot/end"), "200", "which it does");
    expect_eq(times("/robot/start"), "0," + now, "and then a new one starts, at once");
    expect_eq(codes("/robot/start"), "200,200", "for which there is room");
    expect_eq(said("/robot/end", "reason"), "\"normal_shutdown\"", "the old one ended as sessions do");
    run(90);
    expect(program && server.active, "the indicator is on the chart, in its new session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_saved_session_whose_token_has_ended_makes_room_for_a_new_one)
{
    saved_session_makes_room(REASON_CHARTCHANGE, 300, KEY);
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Loaded again after the session token had expired\"", "for this reason");
}
CASE(a_saved_session_of_another_key_makes_room_for_a_new_one)
{
    // The saved file's name has the first 8 characters of the key, and these two have the same
    saved_session_makes_room(REASON_PARAMETERS, 0, "test-api-key-2");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Loaded again with another API key\"", "for this reason");
}
CASE(an_indicator_with_a_new_key_runs_once_there_is_room)
{
    attach_indicator();
    run(90);
    detach(REASON_PARAMETERS);
    attach_indicator("new-api-key");   // it does not know of the session that the other key opened
    run(270);
    server.active = false;   // the server has ended the silent session by itself
    run(60);
    expect(program && program->get_start_refusal() == TMKR_START_OK && server.active, "the indicator is in a session of its own");
    expect(terminal.alerts.size() <= 1, "the customer was told at most once that it waits");
}
CASE(a_saved_session_whose_end_does_not_arrive_is_waited_for)
{
    attach_indicator();
    run(90);
    detach(REASON_CHARTCHANGE);
    run(300);
    server.next("/robot/end", NO_CONNECTION);
    attach_indicator();
    run(100);
    server.active = false;   // the server has ended the silent session by itself
    run(90);
    expect_eq(times("/robot/end"), "390", "the end is tried once");
    expect_eq(times("/robot/start"), "0,390,450,510", "the start is tried until there is room");
    expect(program && server.active, "and the indicator runs then");
}
// MetaTrader 5 does not say whether it unloads the old copy of an indicator before it loads the new one, or after.
static void load_the_new_copy_first(long seconds = 0, int deinit_reason = REASON_CHARTCHANGE)   // the old one is unloaded so much later
{
    if(!program) return expect(false, "an indicator is on the chart, to be loaded again");
    const std::shared_ptr<CTMKR_RobotBase> old_copy = program;
    attach_indicator();
    run(seconds);
    const int timer = terminal.timer;   // each copy has one of its own
    const ulong timer_at = terminal.timer_at;
    old_copy->on_deinit(deinit_reason);
    terminal.timer = timer;
    terminal.timer_at = timer_at;
}
static void new_copy_goes_on_in_the_session_of_the_old_one(long seconds)
{
    attach_indicator();
    run(90);
    load_the_new_copy_first(seconds);
    run(90);
    expect_eq(times("/robot/start"), "0,90", "the new copy asks once for a session: there is no room, and none is saved yet");
    expect_eq(times("/robot/end"), "", "the session of the first start goes on");
    expect_eq(heartbeats_taken(), "1,2,3,4", "the server sees one row of heartbeats");
    expect(program && program->get_start_refusal() == TMKR_START_OK, "the product can read that all is well");
    expect(journal_says("Session resumed"), "and so can a reader of the journal, where the refusal is");
    expect(terminal.files.empty(), "a saved session is used once");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_new_copy_that_is_loaded_first_goes_on_in_the_session_of_the_old_one) { new_copy_goes_on_in_the_session_of_the_old_one(0); }
CASE(a_new_copy_that_is_loaded_first_waits_quietly_for_the_old_one) { new_copy_goes_on_in_the_session_of_the_old_one(8); }
static Server second;
static void allow_two_sessions()   // by the licence: what the first server refuses is for the second
{
    terminal.server = [](const std::string &, const std::string &)
    {
        const Reply reply = server.answer(terminal.requests.back());
        return reply.code < 400 ? reply : second.answer(terminal.requests.back());
    };
}
CASE(a_new_copy_that_is_loaded_first_and_gets_a_session_ends_the_one_of_the_old_copy)
{
    allow_two_sessions();
    attach_indicator();
    run(90);
    load_the_new_copy_first();
    expect(server.active && second.active, "both copies have a session");
    run(90);
    expect_eq(times("/robot/start"), "0,90", "the new copy starts its own at once");
    expect_eq(times("/robot/end"), "91", "and ends the one of the old copy, which nobody needs any more");
    expect_eq(said("/robot/end", "reason"), "\"normal_shutdown\"", "as sessions end");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Loaded again in a new session\"", "for this reason");
    expect(program && !server.active && second.active, "one session is open");
    expect(terminal.files.empty(), "no file stays behind");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
// Another program on the computer, one that makes a backup say, can have the file of a saved session open: the
// terminal reads the file then, and cannot delete it.
CASE(a_saved_session_whose_file_stays_goes_on)
{
    terminal.keeps_files = true;
    timeframe_changed_in(0);
}
CASE(a_saved_session_whose_file_stays_is_ended_once)
{
    terminal.keeps_files = true;
    a_saved_session_whose_end_does_not_arrive_is_waited_for();
}
CASE(a_new_copy_that_finds_an_older_file_of_its_session_goes_on)
{
    terminal.keeps_files = true;
    attach_indicator();
    run(230);
    detach(REASON_CHARTCHANGE);
    attach_indicator();
    run(20);                     // the token is replaced: the one in the file does not count any more
    load_the_new_copy_first();   // it reads that file, and then the old copy writes the token that counts
    run(300);
    expect_eq(times("/robot/start"), "0", "the session of the first start goes on");
    expect_eq(times("/robot/end"), "", "it never ended");
    expect_eq(codes("/robot/refresh"), "200,200", "each new token is asked for with the one that counts");
    expect_eq(heartbeats_taken(), "1,2,3,4,5,6,7,8,9,10", "the server sees one row of heartbeats");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
// A session is of one trading account: a login, at one of the broker's servers.
CASE(account_change_starts_a_new_indicator_session)
{
    attach_indicator();
    run(90);
    terminal.login = 7770001;
    detach(REASON_ACCOUNT);
    expect(terminal.files.empty(), "no session is saved for the other account");
    attach_indicator();
    run(90);
    expect_eq(said("/robot/start", "static_fields.account_login"), "5551234,7770001", "each account has a session of its own");
    expect_eq(times("/robot/end"), "90", "and the first one is ended");
    expect_eq(said("/robot/end", "reason"), "\"user_request\"", "because the customer asked for it");
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Indicator Shutdown: reason 6\"", "with the terminal's reason");
    expect(program && server.active, "the indicator is on the chart, in its new session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(account_change_starts_a_new_session_once_the_old_copy_has_ended_its_own)
{
    attach_indicator();
    run(90);
    terminal.login = 7770001;
    load_the_new_copy_first(0, REASON_ACCOUNT);
    run(90);
    expect_eq(times("/robot/end"), "90", "the old copy ends its session, when the new one has been refused");
    expect_eq(times("/robot/start"), "0,90,150", "the new copy tries again after a minute");
    expect_eq(said("/robot/start", "static_fields.account_login"), "5551234,7770001,7770001", "for its own account");
    expect(program && program->get_start_refusal() == TMKR_START_OK && server.active, "and is in a session then");
    expect(terminal.files.empty(), "no session is saved for the other account");
    expect(terminal.alerts.size() == 1, "the customer was told once that it waits");
}
CASE(account_change_ends_the_old_session_when_the_new_one_has_started)
{
    allow_two_sessions();
    attach_indicator();
    run(90);
    terminal.login = 7770001;
    load_the_new_copy_first(0, REASON_ACCOUNT);
    expect(!server.active && second.active, "one session is open, the one of the new account");
    run(90);
    expect_eq(times("/robot/start"), "0,90", "the new copy started it at once");
    expect_eq(times("/robot/end"), "90", "and the old copy ended the other one");
    expect(program && second.active, "the indicator is on the chart, in its session");
    expect(terminal.files.empty(), "no session is saved for the other account");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(an_indicator_that_was_switched_off_asks_the_server_again_on_another_account)
{
    attach_indicator();
    run(200);
    server.next("/robot/refresh", EXPIRED);
    run(60);
    if(!program) return;   // MetaTrader 5 has taken it off the chart; MetaTrader 4 cannot
    detach(REASON_CHARTCHANGE);
    attach_indicator();
    expect(program->is_killed(), "it stays switched off when the customer picks another timeframe");
    terminal.login = 7770001;
    detach(REASON_ACCOUNT);
    attach_indicator();
    expect(!program->is_killed() && server.active, "but the server has not judged this account yet: it starts there");
    expect_eq(said("/robot/start", "static_fields.account_login"), "5551234,7770001", "with a session of its own");
}
static void saved_session_of_another_account_makes_room(long at, void (*change_account)())   // so many seconds after the start
{
    terminal.meanwhile = [=] { if(terminal.utc == START + at) change_account(); };
    saved_session_makes_room(REASON_CHARTCHANGE, 10, KEY);   // it is unloaded at 90 and loaded again at 100
    expect_eq(said("/robot/end", "final_stats.shutdown_reason"), "\"Loaded again on another trading account\"", "for this reason");
}
static void use_another_login() { terminal.login = 7770001; }
CASE(a_saved_session_of_another_login_makes_room_for_a_new_one) { saved_session_of_another_account_makes_room(95, use_another_login); }
static void use_another_server() { terminal.texts[ACCOUNT_SERVER] = "Another-Live"; }   // which knows someone else by the same login
CASE(a_saved_session_of_another_server_makes_room_for_a_new_one) { saved_session_of_another_account_makes_room(95, use_another_server); }
// The terminal can be on the other account already when it unloads the indicator
CASE(a_session_is_saved_with_the_account_it_was_started_for) { saved_session_of_another_account_makes_room(90, use_another_login); }
static void forget_the_account()   // as an SDK up to 1.6.1 saved a session
{
    std::string &line = terminal.files.begin()->second;
    line.erase(line.find("|5551234|account"));
}
CASE(a_saved_session_that_names_no_account_makes_room_for_a_new_one) { saved_session_of_another_account_makes_room(95, forget_the_account); }
CASE(a_saved_session_goes_on_whatever_the_servers_name_is)
{
    terminal.texts[ACCOUNT_SERVER] = "Сервер|実 1";   // the file has a | between two values
    a_restart_resumes_the_saved_session();
}
// A name can have any letter, and a call brings it whole.
static void start_brings_names_in_any_language(int (*attach_it)())
{
    terminal.texts[ACCOUNT_NAME] = "Александра";          // ten letters, twenty bytes
    terminal.texts[ACCOUNT_COMPANY] = "Пример брокера";   // "an example of a broker"
    expect(attach_it() == INIT_SUCCEEDED, "OnInit() succeeds");
    expect_eq(said("/robot/start", "static_fields.account_name"), "\"Александра\"", "the start gives the customer's name");
    expect_eq(said("/robot/start", "static_fields.account_company"), "\"Пример брокера\"", "and the broker's");
    expect(server.active, "the server has a session");
}
CASE(utf8_body_is_not_truncated) { start_brings_names_in_any_language(attach_robot); }
CASE(utf8_body_of_an_indicator_is_not_truncated) { start_brings_names_in_any_language(attach_indicator); }
static void computer_clock_is_off_by(long seconds)   // and its time zone is right
{
    terminal.local_time += seconds;
    attach_robot();
    run(300);
    expect_eq(times("/robot/refresh"), "240", "one refresh, 240 seconds after the token arrived");
    expect_eq(codes("/robot/heartbeat"), "200,200,200,200,200", "and every heartbeat carries the token that counts");
    expect(program && server.active, "the robot is on the chart, in its session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(refresh_schedule_ignores_clock_offset_fast) { computer_clock_is_off_by(600); }
CASE(refresh_schedule_ignores_clock_offset_slow) { computer_clock_is_off_by(-600); }
static void computer_clock_is_set_by(long seconds)   // while a token lives, and again while it cannot be renewed
{
    attach_robot();
    run(100);
    terminal.local_time += seconds;
    run(300);
    server.next("/robot/refresh", Reply{503, ""}, 2);
    run(90);
    terminal.local_time += seconds;
    run(110);
    expect_eq(times("/robot/refresh"), "240,480,510,540", "each token is replaced in time, with a try every 30 seconds");
    expect_eq(times("/robot/heartbeat"), "1,61,121,181,241,301,361,421,481,541", "and the heartbeats keep their pace");
    expect(program && server.active, "the robot is on the chart, in its session");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(refresh_schedule_ignores_a_clock_that_is_set_back) { computer_clock_is_set_by(-3600); }
CASE(refresh_schedule_ignores_a_clock_that_is_set_forward) { computer_clock_is_set_by(3600); }
static void saved_session_renews_its_token_in_time()
{
    attach_indicator();
    run(100);
    detach(REASON_CHARTCHANGE);
    run(20);
    attach_indicator();
    run(400);
    expect_eq(times("/robot/start"), "0", "the session of the first start goes on");
    expect_eq(times("/robot/refresh"), "240,480", "each token is replaced 240 seconds after it came");
    expect_eq(heartbeats_taken(), "1,2,3,4,5,6,7,8,9", "the server sees one row of heartbeats");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_saved_session_renews_its_token_in_time) { saved_session_renews_its_token_in_time(); }
CASE(a_saved_session_renews_its_token_in_time_when_the_clock_is_fast)
{
    terminal.local_time += 600;
    saved_session_renews_its_token_in_time();
}
CASE(a_saved_session_renews_its_token_in_time_when_the_clock_is_slow)
{
    terminal.local_time -= 600;
    saved_session_renews_its_token_in_time();
}
CASE(a_saved_session_renews_its_token_at_once_when_the_clock_was_set_back)
{
    attach_indicator();
    run(100);
    detach(REASON_CHARTCHANGE);
    terminal.local_time -= 3600;
    attach_indicator();
    run(300);
    expect_eq(times("/robot/start"), "0", "the session of the first start goes on");
    expect_eq(times("/robot/refresh"), "101,341", "nothing says how old its token is, so it is replaced; the next one in time");
    expect_eq(heartbeats_taken(), "1,2,3,4,5,6,7", "the server sees one row of heartbeats");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_saved_session_whose_token_has_ended_makes_room_when_the_clock_is_fast)
{
    terminal.local_time += 600;
    a_saved_session_whose_token_has_ended_makes_room_for_a_new_one();
}
CASE(a_saved_session_whose_token_has_ended_makes_room_when_the_clock_is_slow)
{
    terminal.local_time -= 600;
    a_saved_session_whose_token_has_ended_makes_room_for_a_new_one();
}
CASE(a_token_that_does_not_tell_its_lifetime_is_replaced_in_time)
{
    server.tells_lifetime = false;
    attach_robot();
    run(500);
    expect_eq(times("/robot/refresh"), "240,480", "240 seconds after it came: a token lives 300 seconds");
}
CASE(a_token_that_no_longer_tells_its_lifetime_is_replaced_in_time)
{
    attach_robot();
    run(100);
    server.tells_lifetime = false;
    run(400);
    expect_eq(times("/robot/refresh"), "240,480", "240 seconds after it came, like the one before");
}
static std::string journal_about_the_clock()
{
    std::string all;
    for(const std::string &line : terminal.journal) if(line.find("clock") != std::string::npos) all += (all.empty() ? "" : "\n") + line;
    return all;
}
static std::string clock_is(const std::string &how)   // the line for the customer
{
    return "SDK Warning: This computer's clock is " + how + " the server's. The session does not depend on it. "
           "Check the date, the time and the time zone.";
}
static void journal_tells_of_a_clock_that_is_off_by(long seconds, const std::string &how)
{
    terminal.local_time += seconds;
    attach_robot();
    expect_eq(journal_about_the_clock(), clock_is(how), "the journal says so when the first token comes");
    run(600);
    expect_eq(codes("/robot/refresh"), "200,200", "two more tokens come");
    expect_eq(journal_about_the_clock(), clock_is(how), "and it was said once");
    expect(terminal.alerts.empty(), "the customer sees no alert");
}
CASE(a_computer_clock_that_is_fast_is_in_the_journal_once) { journal_tells_of_a_clock_that_is_off_by(600, "600 seconds ahead of"); }
CASE(a_computer_clock_that_is_slow_is_in_the_journal_once) { journal_tells_of_a_clock_that_is_off_by(-600, "600 seconds behind"); }
CASE(a_computer_clock_is_right_enough_within_a_minute)
{
    terminal.local_time += 60;
    attach_robot();
    run(250);
    terminal.local_time -= 120;   // from a minute fast to a minute slow
    run(250);
    expect_eq(codes("/robot/refresh"), "200,200", "a token came at every one of them");
    expect_eq(journal_about_the_clock(), "", "the journal has nothing to say");
    terminal.local_time -= 1;
    run(250);
    expect_eq(journal_about_the_clock(), clock_is("61 seconds behind"), "before the clock is further off when a token comes");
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
