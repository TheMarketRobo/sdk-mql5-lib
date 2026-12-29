// The trade report (SDK v1.6.0): what a robot tells the server about its trades, and when it is silent.
//
// The SDK runs here, in one dialect, in the simulated terminal of terminal.hpp. A test robot starts a
// session, trades, and beats against a test server; the test reads the requests it sent.
// bash tools/test-deal-reporting.sh builds and runs it for both dialects.
//
//     deal-reporting [random sessions, 200 unless said]
#include SDK_FILE
#include <cinttypes>
#include <map>
#include <random>

//--- a robot built on the SDK --------------------------------------------------------------------
static std::string base64url(const std::string &in)
{
    static const char *t = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    std::string out;
    unsigned val = 0;
    int bits = -6;
    for(unsigned char c : in)
    {
        val = (val << 8) + c;
        for(bits += 8; bits >= 0; bits -= 6) out += t[(val >> bits) & 63];
    }
    if(bits > -6) out += t[((val << 8) >> (bits + 8)) & 63];
    return out;
}
static std::string session_token()   // valid for a year, so no token refresh gets in the way
{
    const std::string now = std::to_string(terminal.local_time), end = std::to_string(terminal.local_time + 31536000);
    return base64url("{\"alg\":\"HS256\"}") + "." + base64url("{\"iat\":" + now + ",\"exp\":" + end + "}") + ".c2ln";
}
static int changes_made = 0;   // how often the robot was given a new input
class Config : public ITMKR_RobotConfig
{
public:
    Config() { define_schema(); }
    void define_schema() override { m_schema->add_field(CTMKR_ConfigField::create_integer("lots"_s, "Lots"_s, true, 1)); }
    void apply_defaults() override {}
    string to_json() override { return "{\"lots\":1}"; }
    bool update_from_json(const CTMKR_JAVal &) override { return true; }
    bool update_field(string, string) override { changes_made++; return true; }
    string get_field_as_string(string) override { return "1"; }
};
class Robot : public CTMKR_RobotBase
{
public:
    int terminations = 0;
    Robot() : CTMKR_RobotBase("11111111-2222-3333-4444-555555555555"_s, new Config()) {}
    void on_termination_requested(string) override { terminations++; }
    void stop() { m_sdk_context->terminate("done"_s); }   // a robot ends its session before it leaves the chart
};
static void beat(Robot &robot, long seconds = 61)   // the clocks move, the timer fires, the chart delivers its events
{
    terminal.server_time += seconds; terminal.local_time += seconds; terminal.ticks += (ulong)seconds * 1000;
    robot.on_timer();
    for(; !terminal.events.empty(); terminal.events.pop_front())
    {
        const ChartEvent event = terminal.events.front();
        robot.on_chart_event(event.id, event.number, event.real, event.text);
    }
}

//--- its account ---------------------------------------------------------------------------------
static const long MAGIC = 777;
static Deal &close_trade(long ticket, long magic = MAGIC)   // a long position of 0.1 lots closes now
{
    Deal d;
    d.ticket = d.position = ticket; d.magic = magic; d.volume = 0.1; d.profit = 5;
#ifdef __MQL5__
    d.type = DEAL_TYPE_SELL; d.entry = DEAL_ENTRY_OUT; d.reason = DEAL_REASON_TP;
    d.time = terminal.server_time; d.price = 1.1;
    terminal.deals.push_back(d);
    return terminal.deals.back();
#else
    d.type = OP_BUY; d.time = terminal.server_time - 86400; d.price = 1.05;
    d.close_time = terminal.server_time; d.close_price = 1.1;
    terminal.orders.push_back(d);
    return terminal.orders.back();
#endif
}
#ifdef __MQL5__
static Position &open_trade(long ticket, long magic = MAGIC, long type = 0)
{
    terminal.positions.emplace_back();
    Position &p = terminal.positions.back();
    p.open_price = 1.2345;
#else
static Deal &open_trade(long ticket, long magic = MAGIC, long type = 0)
{
    terminal.orders.emplace_back();
    Deal &p = terminal.orders.back();
    p.time = terminal.server_time; p.price = 1.2345;
#endif
    p.ticket = ticket; p.magic = magic; p.type = type; p.volume = 0.2; p.profit = -1.25; p.swap = -9;
    return p;
}

//--- the server ----------------------------------------------------------------------------------
static std::string telemetry;                 // what its ordinary answers carry besides their status
static std::vector<Reply> next_replies;       // heartbeat answers to give before the ordinary ones
static std::string on(const std::string &ticket = "")   // "report", and the ticket it acknowledges
{ return ",\"telemetry\":{\"deals\":true" + (ticket.empty() ? "" : ",\"acknowledged_ticket\":" + ticket) + "}"; }
static std::string to_the_end(const std::string &ticket = "")   // the same, and it takes the last deals with the end
{ const std::string t = on(ticket); return t.substr(0, t.size() - 1) + ",\"deals_at_end\":true}"; }
static const std::string CHANGES =                // it asks for a new input and a symbol switched off
    ",\"robot_config_change_request\":{\"id\":\"7\",\"request\":[{\"field_name\":\"lots\",\"new_value\":2}],"
    "\"created_at\":\"2025-12-21T10:00:00.000Z\"},\"session_symbols_change_request\":{\"id\":\"8\",\"request\":["
    "{\"symbol\":\"EURUSD\",\"active_to_trade\":false}],\"created_at\":\"2025-12-21T10:00:00.000Z\"}";
static Reply started(const std::string &extra)
{ return {200, "{\"jwt\":\"" + session_token() + "\",\"session_id\":42,\"heartbeat_interval_seconds\":60" + extra + "}"}; }
static Reply answer(const std::string &path, const std::string &)
{
    if(path == "/robot/start") return started(telemetry);
    if(path == "/robot/heartbeat" && !next_replies.empty())
    {
        Reply reply = next_replies.front();
        next_replies.erase(next_replies.begin());
        return reply;
    }
    return {200, "{\"status\":\"success\"" + telemetry + "}"};
}

//--- the checks ----------------------------------------------------------------------------------
static int failures = 0;
static std::string scenario;
static void begin(const std::string &name, const std::string &first_telemetry)
{
    const bool comment_read = terminal.comment_read;   // one answer for the whole run
    scenario = name;
    terminal = Terminal();
    terminal.comment_read = comment_read;
    terminal.server = answer;
    telemetry = first_telemetry;
    next_replies.clear();
    changes_made = 0;
}
static void expect(bool ok, const std::string &what)
{ if(!ok) { failures++; std::printf("  FAIL: %s: %s\n", scenario.c_str(), what.c_str()); } }
static void expect_eq(const std::string &got, const std::string &want, const std::string &what)
{ expect(got == want, what + "\n        got  " + got + "\n        want " + want); }

static const std::string &last_body(const char *path = "/robot/heartbeat")
{
    static const std::string none;
    for(size_t i = terminal.requests.size(); i-- > 0;) if(terminal.requests[i].path == path) return terminal.requests[i].body;
    return none;
}
static std::string rows(const std::string &key, const std::string &body = last_body())   // one array of a body
{
    size_t from = body.find("\"" + key + "\":[");
    if(from == std::string::npos) return "absent";
    from += key.size() + 3;
    return body.substr(from, body.find(']', from) + 1 - from);
}
static std::vector<long> tickets(const std::string &list)
{
    std::vector<long> found;
    for(size_t at = 0; (at = list.find("{\"ticket\":\"", at)) != std::string::npos; at++)
        found.push_back(std::atol(&list[at + 11]));
    return found;
}
static std::string sent(const char *key = "deals", const std::string &body = last_body())   // the tickets of the last heartbeat
{
    std::string list = rows(key, body), out;
    if(list == "absent") return list;
    for(long t : tickets(list)) out += (out.empty() ? "" : ",") + std::to_string(t);
    return out;
}
static std::string column(const std::string &key, const std::string &list = rows("deals"))   // a text field of every row
{
    const std::string mark = "\"" + key + "\":\"";
    std::string out;
    for(size_t at = 0; (at = list.find(mark, at)) != std::string::npos;)
    {
        at += mark.size();
        out += list.substr(at, list.find('"', at) - at) + " ";
    }
    return out;
}
static std::string without_trades(const std::string &body)   // what the SDK sends when nobody asks for them
{
    const size_t at = body.find(",\"deals\":[");
    return at == std::string::npos ? body : body.substr(0, at) + "}";
}
static const Reply WRONG_SEQUENCE = {409, "{\"context\":{\"expected_sequence\":9}}"};
static std::string with_sequence_9(const std::string &body) { return "{\"sequence\":9" + body.substr(body.find(',')); }
static std::string range(long from, long to)
{ std::string out; for(long t = from; t <= to; t++) out += (out.empty() ? "" : ",") + std::to_string(t); return out; }
static std::string fields(const std::string &body = last_body())   // the names at a body's top level, in order
{
    std::string out;
    int depth = 0;
    for(size_t i = 0; i < body.size(); i++)
    {
        depth += (body[i] == '{' || body[i] == '[') - (body[i] == '}' || body[i] == ']');
        if(body[i] != '"') continue;
        size_t end = body.find('"', i + 1);
        if(depth == 1 && body[end + 1] == ':') out += (out.empty() ? "" : ",") + body.substr(i + 1, end - i - 1);
        i = end;
    }
    return out;
}
static const std::string PLAIN = "sequence,timestamp,dynamic_data", REPORTING = PLAIN + ",deals,positions",
                         WITH_RESULTS = PLAIN + ",config_change_results,symbols_change_results,deals,positions",
                         END = "reason,final_stats", END_WITH_DEALS = END + ",deals";
static std::string ends()   // every /robot/end so far: its top-level names, and the tickets it carries
{
    std::string out;
    for(const auto &request : terminal.requests)
        if(request.path == "/robot/end") out += (out.empty() ? "" : " | ") + fields(request.body) + " " + sent("deals", request.body);
    return out;
}

//--- the scenarios -------------------------------------------------------------------------------
static void silent_without_the_switch()
{
    for(const char *t : {"", ",\"telemetry\":{\"deals\":false}", ",\"telemetry\":{}", ",\"telemetry\":true",
                         ",\"telemetry\":null", ",\"telemetry\":{\"deals\":\"true\"}", ",\"telemetry\":{\"deals\":1}",
                         ",\"telemetry\":{\"acknowledged_ticket\":\"5\"}"})
    {
        begin(std::string("no switch: ") + t, t);
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(5);
        open_trade(6);
        terminal.balance = 10050.25;
        terminal.equity = 9980;
        beat(robot);
        // v1.5.0's heartbeat, byte for byte: a robot nobody switched on sends what it always sent.
        expect_eq(last_body(),
                  "{\"sequence\":1,\"timestamp\":\"2025-12-21T10:01:01.000Z\",\"dynamic_data\":{"
                  "\"account_balance\":10050.25000000,\"account_equity\":9980,\"account_margin\":0,"
                  "\"account_margin_free\":9980,\"account_margin_level\":0,\"balance_profit\":50.25000000,"
                  "\"equity_profit\":-20,\"balance_drawdown\":0,\"equity_drawdown\":0.20000000}}", "the whole body");
        beat(robot);
        expect_eq(fields(), PLAIN, "and the next one");
        expect(terminal.history_reads == 0 && terminal.position_reads == 0, "neither the history nor the open positions are read");
    }
    begin("a failed beat without the switch", "");
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    next_replies = {Reply{422, "{}"}};
    beat(robot);
    std::string first = last_body();
    beat(robot);
    expect_eq(last_body(), first, "a refused beat is sent again as it was, like v1.5.0's");
}
static void what_is_sent()
{
    begin("what is sent", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    beat(robot);
    expect_eq(fields(), REPORTING, "the body's fields");
    expect_eq(rows("deals") + rows("positions"), "[][]", "a robot without trades");

    Deal &d = close_trade(9007199254740993);   // 2^53 + 1, which a JSON number would round
    d.symbol = "XAU\"USD"; d.volume = 0.25; d.commission = -0.35; d.swap = -0.1; d.profit = 12.5;
#ifdef __MQL5__
    d.position = 88; d.price = 4321.5; d.fee = -0.05;
    close_trade(9007199254740994).entry = DEAL_ENTRY_IN;
#else
    d.ticket = 2147483000; d.close_price = 4321.5;
#endif
    open_trade(61);
    open_trade(62, MAGIC, 1);
    beat(robot, 60);
#ifdef __MQL5__
    expect_eq(rows("deals"),
              "[{\"ticket\":\"9007199254740993\",\"time\":\"2025-12-21T10:01:01\",\"symbol\":\"XAU\\\"USD\",\"type\":\"sell\","
              "\"entry\":\"out\",\"volume\":0.25000000,\"price\":4321.50000000,\"commission\":-0.35000000,\"swap\":-0.10000000,"
              "\"fee\":-0.05000000,\"profit\":12.50000000,\"position_id\":\"88\",\"reason\":\"tp\"},"
              "{\"ticket\":\"9007199254740994\",\"time\":\"2025-12-21T10:01:01\",\"symbol\":\"EURUSD\",\"type\":\"sell\","
              "\"entry\":\"in\",\"volume\":0.10000000,\"price\":1.10000000,\"commission\":0,\"swap\":0,"
              "\"fee\":0,\"profit\":5,\"position_id\":\"9007199254740994\",\"reason\":\"tp\"}]", "two deals");
#else
    expect_eq(rows("deals"),
              "[{\"ticket\":\"2147483000\",\"time\":\"2025-12-21T10:01:01\",\"symbol\":\"XAU\\\"USD\",\"type\":\"sell\","
              "\"entry\":\"out\",\"volume\":0.25000000,\"price\":4321.50000000,\"commission\":-0.35000000,\"swap\":-0.10000000,"
              "\"fee\":0,\"profit\":12.50000000,\"position_id\":\"2147483000\",\"reason\":\"unknown\"}]",
              "a closed buy order, as the sell deal that closed it");
#endif
    expect_eq(rows("positions"),
              "[{\"ticket\":\"61\",\"symbol\":\"EURUSD\",\"type\":\"buy\",\"volume\":0.20000000,"
              "\"open_price\":1.23450000,\"profit\":-1.25000000},"
              "{\"ticket\":\"62\",\"symbol\":\"EURUSD\",\"type\":\"sell\",\"volume\":0.20000000,"
              "\"open_price\":1.23450000,\"profit\":-1.25000000}]", "two open positions");
}
static void the_words()   // every type, entry and reason
{
    begin("types, entries and reasons", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    std::string types, entries, reasons;
    long ticket = 0;
#ifdef __MQL5__
    const std::map<int, std::string> entry_words = {{DEAL_ENTRY_IN, "in "}, {DEAL_ENTRY_OUT, "out "}, {DEAL_ENTRY_INOUT, "inout "},
        {DEAL_ENTRY_OUT_BY, "out_by "}}, reason_words = {{DEAL_REASON_CLIENT, "client "}, {DEAL_REASON_MOBILE, "mobile "},
        {DEAL_REASON_WEB, "web "}, {DEAL_REASON_EXPERT, "expert "}, {DEAL_REASON_SL, "sl "}, {DEAL_REASON_TP, "tp "},
        {DEAL_REASON_SO, "so "}, {DEAL_REASON_ROLLOVER, "rollover "}, {DEAL_REASON_VMARGIN, "vmargin "},
        {DEAL_REASON_SPLIT, "split "}, {99, "unknown "}};
    for(auto &reason : reason_words) for(auto &entry : entry_words)
    {
        Deal &d = close_trade(++ticket);
        d.entry = entry.first; d.reason = reason.first; d.type = ticket % 3 ? DEAL_TYPE_BUY : DEAL_TYPE_SELL;
        types += ticket % 3 ? "buy " : "sell "; entries += entry.second; reasons += reason.second;
    }
#else
    for(int type : {OP_SELL, OP_BUY, OP_SELL})
    {
        close_trade(++ticket).type = type;
        types += type == OP_SELL ? "buy " : "sell "; entries += "out "; reasons += "unknown ";
    }
#endif
    beat(robot);
    expect_eq(column("type"), types, "types");
    expect_eq(column("entry"), entries, "entries");
    expect_eq(column("reason"), reasons, "reasons");
}
static void only_the_robots_own()
{
    begin("only the robot's own trades", on());
    close_trade(1);                     // before the session
    terminal.server_time += 100;
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    close_trade(2);
    close_trade(3, 0);                  // by hand
    close_trade(4, MAGIC + 1);          // another robot's
    close_trade(5).type = 2;            // MQL5: a balance operation; MQL4: a cancelled pending order
    open_trade(6);
    open_trade(7, 0);
    open_trade(8, MAGIC + 1);
#ifdef __MQL4__
    open_trade(9, MAGIC, OP_SELLLIMIT); // still waiting for its price
#endif
    beat(robot);
    expect_eq(sent(), "2", "the session's own deals");
    expect_eq(sent("positions"), "6", "its own positions");

    begin("the robot's position, closed by hand", on());
    Robot opener;
    opener.on_init("key"_s, MAGIC);
#ifdef __MQL5__
    close_trade(1).entry = DEAL_ENTRY_IN;
    close_trade(2, 0).position = 1;     // the exit carries the number of whoever closed: it is not the robot's
#else
    close_trade(1);                     // the order keeps the robot's number, whoever closed it
#endif
    beat(opener);
    expect_eq(sent(), "1", "the deals that carry its number");

#ifdef __MQL5__
    begin("a netting account", on());    // one position per symbol, whoever trades it
    terminal.netting = true;
    Robot one_of_many;
    one_of_many.on_init("key"_s, MAGIC);
    long next = 100;
    auto deal = [&next](long position, long entry, long magic) { Deal &d = close_trade(++next, magic); d.position = position; d.entry = entry; };
    open_trade(1); deal(1, DEAL_ENTRY_IN, MAGIC); deal(1, DEAL_ENTRY_OUT, 0);             // closed in part by hand
    open_trade(2); deal(2, DEAL_ENTRY_IN, MAGIC); deal(2, DEAL_ENTRY_IN, 0);              // added to by hand
    open_trade(3); deal(3, DEAL_ENTRY_IN, 0); deal(3, DEAL_ENTRY_INOUT, MAGIC);           // turned round by the robot
    open_trade(4); deal(4, DEAL_ENTRY_IN, MAGIC); deal(4, DEAL_ENTRY_INOUT, MAGIC + 1);   // and by another one
    open_trade(5);                                                                        // no deal says whose it is
    open_trade(6).identifier = 60; deal(60, DEAL_ENTRY_IN, MAGIC);                        // its ticket changed since
    open_trade(7, 0); deal(7, DEAL_ENTRY_IN, 0);
    beat(one_of_many);
    expect_eq(sent("positions"), "1,3,6", "only what the robot alone holds");
    terminal.history_fails = true;
    beat(one_of_many);
    expect_eq(sent("positions"), "", "nor while the history cannot be read");
    terminal.netting = false;
    beat(one_of_many);
    expect_eq(sent("positions"), range(1, 6), "a hedging account keeps positions apart by itself");
#endif

    begin("a robot without a magic number", on());
    Robot nameless;
    nameless.on_init("key"_s, 0);
    close_trade(1, 0);
    open_trade(2, 0);
    beat(nameless);
    expect_eq(fields(), PLAIN, "its trades cannot be told from the customer's");
}
static void before_the_first_quote()
{
    for(long clock : {0L, 1L})          // the server's time while the terminal has had no quote
        for(long set : {0L, -3600L, 3600L})   // and by how much the computer's clock is set before it has one
        {
            begin("a session older than the first quote, the clock set by " + std::to_string(set), on());
            const long start = terminal.server_time + 7200;   // on the server's clock, two hours ahead of the computer's
            terminal.server_time = start - 5;
            close_trade(1);
            open_trade(2);
            terminal.server_time = clock;
            Robot robot;
            robot.on_init("key"_s, MAGIC);
            terminal.local_time += 1; terminal.ticks += 1000;
            robot.on_timer();
            expect_eq(fields(), PLAIN, "no time yet, so nothing is said about trades");
            terminal.local_time += set;
            terminal.server_time = start + 30;
            close_trade(3);
            terminal.server_time = start + 1;
            beat(robot);
            expect_eq(sent() + " " + sent("positions"), "3 2", "then the deals since the start");
            terminal.local_time += 86400; terminal.ticks += 86400000;   // the market closes: only the server's clock stops
            robot.on_timer();
            expect_eq(sent(), "3", "and never an older one");
            expect(terminal.requests.size() == 4, "in a heartbeat of its own");
        }
}
static void every_deal_until_it_is_stored()
{
    begin("fifty at a time", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    for(long t = 120; t > 0; t--) close_trade(t);
    beat(robot);
    expect_eq(sent(), range(1, 50), "the lowest tickets, in order");
    beat(robot);
    expect_eq(sent(), range(1, 50), "nothing acknowledged: the same ones again");
    telemetry = on("\"20\"");
    beat(robot);
    telemetry = on();
    beat(robot);
    expect_eq(sent(), range(21, 70), "twenty of them stored");
    telemetry = on("70");
    beat(robot);
    telemetry = on("\"999\"");          // higher than anything this robot has sent
    beat(robot);
    expect_eq(sent(), range(71, 120), "the rest");
    close_trade(130);
    close_trade(60000);
    telemetry = on();
    beat(robot);
    expect_eq(sent(), "130,60000", "an answer acknowledges only what was sent");
    for(const char *junk : {"\"\"", "\"abc\"", "0", "-5", "null", "true", "{}", "[]", "\"129\""})
    {
        telemetry = on(junk);
        beat(robot);
        expect_eq(sent(), "130,60000", std::string("not an acknowledgement: ") + junk);
    }
    telemetry = on("\"60000\"");
    beat(robot);
    close_trade(125);                    // MetaTrader 4: opened long ago, closed after the others
    telemetry = on("\"125\"");
    beat(robot);
    expect_eq(sent(), "125", "a lower ticket that closes later");
    beat(robot);
    expect_eq(sent(), "", "all stored");
#ifdef __MQL5__
    close_trade(9007199254740995);       // above 2^53 a JSON number is a neighbour of the ticket, often a higher one
    close_trade(9007199254740996);
    telemetry = on("9007199254740995");
    beat(robot);
    telemetry = on("\"9007199254740995\"");
    beat(robot);
    expect_eq(sent(), "9007199254740995,9007199254740996", "a number too large to be exact acknowledges nothing");
    beat(robot);
    expect_eq(sent(), "9007199254740996", "a string is exact");
#endif
}
static void the_switch_changes()
{
    begin("switched on and off", "");
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    close_trade(1);
    beat(robot);
    telemetry = on();
    beat(robot);
    expect_eq(sent(), "absent", "off until an answer turns it on");
    beat(robot);
    expect_eq(sent(), "1", "on");
    telemetry = ",\"telemetry\":{\"deals\":false,\"acknowledged_ticket\":\"1\"}";
    beat(robot);
    close_trade(2);
    beat(robot);
    expect_eq(fields(), PLAIN, "off again");
    telemetry = on();
    beat(robot);
    beat(robot);
    expect_eq(sent(), "2", "on again: what is not stored yet");
    next_replies = {Reply{200, ""}, Reply{200, "[]"}};
    beat(robot);
    beat(robot);
    expect_eq(sent(), "absent", "an answer without a body is an answer without the switch");
}
static void a_failed_beat()
{
    for(int code : {-1, 400, 401, 413, 422, 429, 500, 503})
    {
        begin("a beat with trades answered " + std::to_string(code), on());
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        for(int n = 0; n < 5; n++)
        {
            next_replies = {Reply{code, "{\"telemetry\":{\"deals\":true,\"acknowledged_ticket\":\"1\"}}"}};
            beat(robot);
            expect_eq(sent(), "1", "sent, and refused");
            const std::string refused = last_body();
            telemetry = on("\"1\"");   // the next one carries no deal, so there is nothing to acknowledge
            beat(robot);
            telemetry = on();
            expect_eq(fields(), PLAIN, "the next beat goes without trades");
            expect_eq(last_body(), without_trades(refused), "it is the same beat, as v1.5.1 sends it");
        }
        expect(terminal.removed == 0 && robot.terminations == 0, "the robot keeps its session");
    }
    begin("a sequence the server did not expect", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    close_trade(1);
    next_replies = {WRONG_SEQUENCE};
    beat(robot);
    const std::string refused = last_body();
    close_trade(2);
    telemetry = on("\"1\"");
    beat(robot);
    expect_eq(last_body(), with_sequence_9(refused), "sent again as it was, with the sequence the server expects");
    beat(robot);
    expect_eq(sent(), "2", "its deal is stored, and the newer one follows");
    for(int code : {-1, 422, 503})
    {
        begin("a session that one failure ends, " + std::to_string(code), on());
        Robot strict;
        strict.set_max_heartbeat_failure_intervals(1);
        strict.on_init("key"_s, MAGIC);
        next_replies = {Reply{code, "{}"}, Reply{code, "{}"}};
        beat(strict);
        expect(sent() == "" && last_body("/robot/end").empty(), "not when the beat carried trades");
        beat(strict);
        expect(fields() == PLAIN && !last_body("/robot/end").empty() && terminal.removed == 1,
               "but when the one without them fails too");
        expect(strict.terminations == 0, "which is not the server asking for it");
    }
    begin("no memory for the answer", on());
    Robot full;
    full.set_max_heartbeat_failure_intervals(1);
    full.on_init("key"_s, MAGIC);
    const size_t before = terminal.requests.size();
    heap().refused = sizeof(CTMKR_HttpResponse);
    beat(full);
    heap().refused = 0;
    expect(terminal.requests.size() == before, "nothing is sent");
    beat(full);
    expect_eq(fields(), PLAIN, "the next beat goes without trades");
    expect(terminal.removed == 0 && full.terminations == 0, "the robot keeps its session");
#ifdef __MQL5__
    begin("a history that cannot be read", on());
    Robot blind;
    blind.on_init("key"_s, MAGIC);
    close_trade(1);
    terminal.history_fails = true;
    beat(blind);
    expect_eq(sent(), "", "no deals for now");
    terminal.history_fails = false;
    beat(blind);
    expect_eq(sent(), "1", "and once it can");
#endif
}
static void a_change_is_made_once()
{
    for(const Reply &refusal : {Reply{-1, "{}"}, Reply{400, "{}"}, Reply{401, "{}"}, WRONG_SEQUENCE, Reply{409, "{}"},
                                Reply{409, ""}, Reply{413, "{}"}, Reply{422, "{}"}, Reply{429, "{}"}, Reply{500, "{}"},
                                Reply{503, "{}"}})
    {
        begin("the results of a change, answered " + std::to_string(refusal.code) + " " + refusal.body, on());
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        terminal.server = [](const std::string &path, const std::string &body) -> Reply {
            const bool refused = !next_replies.empty();
            Reply reply = answer(path, body);
            if(!refused && body.find("\"config_change_results\":") != std::string::npos) telemetry = on();
            return refused ? reply : answer(path, body);
        };
        telemetry = on() + CHANGES;     // with every answer, until the results are in
        beat(robot);
        next_replies = {refusal};
        beat(robot);
        const std::string refused = last_body();
        expect_eq(fields(), WITH_RESULTS, "the results go out with the trades");
        beat(robot);
        if(refusal.code != 409) expect_eq(last_body(), without_trades(refused), "and again without them");
        else expect_eq(last_body(), refusal.body == WRONG_SEQUENCE.body ? with_sequence_9(refused) : refused, "and again whole");
        expect(changes_made == 1, "the robot is changed " + std::to_string(changes_made) + " times");
        beat(robot);
        expect_eq(fields(), REPORTING, "then the results are in");
    }
}
static void the_totals()   // of POST /robot/end, worked out by hand; v1.5.0 sends the same
{
    begin("the session's totals", "");
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    const long start = terminal.server_time;
    auto trade = [start](long at, double profit, double commission, double swap = 0) -> Deal & {
        Deal &d = close_trade(at);
        (d.close_time ? d.close_time : d.time) = start + at;
        d.profit = profit; d.commission = commission; d.swap = swap;
        return d;
    };
#ifdef __MQL5__
    auto deal = [&trade](long at, long position, long entry, double volume, double profit, double commission) -> Deal & {
        Deal &d = trade(at, profit, commission);
        d.position = position; d.entry = entry; d.volume = volume;
        return d;
    };
    deal(60, 30, DEAL_ENTRY_INOUT, 1, 4, -1).swap = -2;   // +1: won. A reversal pays nothing for the entry before it
    deal(50, 20, DEAL_ENTRY_OUT_BY, 1, 0.75, 0);          // 0 after half of its entry's 1.5: neither won nor lost
    deal(40, 10, DEAL_ENTRY_OUT, 3, 3, 0);                // +1 after its entry's 2, once and not three times: won
    deal(55, 30, DEAL_ENTRY_IN, 1, 0, -5);
    deal(10, 10, DEAL_ENTRY_IN, 1, 0, -2);
    deal(20, 20, DEAL_ENTRY_IN, 2, 0, -1).fee = -0.5;
    deal(30, 20, DEAL_ENTRY_OUT, 1, 0.625, 0);            // -0.125 after the other half: lost
    const std::string totals = "{\"total_trades\":4,\"winning_trades\":2,\"losing_trades\":1,"
                               "\"total_pnl\":-3.12500000,\"max_drawdown\":5,\"session_duration_minutes\":1,";
#else
    trade(20, 3, -2, -0.5);   // +0.5: won
    trade(40, -3, 0);         // lost
    trade(10, 1, -2);         // -1 after its commission: lost
    trade(30, 2, -2);         // 0: neither
    trade(50, 9, 0).type = OP_BUYLIMIT;   // cancelled
    const std::string totals = "{\"total_trades\":4,\"winning_trades\":1,\"losing_trades\":2,"
                               "\"total_pnl\":-3.50000000,\"max_drawdown\":3.50000000,\"session_duration_minutes\":1,";
#endif
    close_trade(70, MAGIC + 1).profit = 1000;
    terminal.server_time = start + 100;
    robot.stop();
    expect(last_body("/robot/end").find("\"final_stats\":" + totals) != std::string::npos,
           "not " + totals + "\n        but " + last_body("/robot/end"));
}
static void the_ends()
{
    begin("a termination that also acknowledges", on());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        next_replies = {Reply{200, "{\"status\":\"termination_requested\"" + on("\"1\"") + "}"}};
        beat(robot);
        expect(last_body("/robot/end").find("{\"reason\":\"user_request\",\"final_stats\":{\"total_trades\":1,"
                                            "\"winning_trades\":1,") == 0, "the session ends with its stats");
        size_t count = terminal.requests.size();
        beat(robot);
        expect(terminal.requests.size() == count, "nothing after the end");
    }
    begin("the strategy tester", on());
    terminal.in_tester = true;
    Robot tested;
    expect(tested.on_init(""_s, MAGIC) == INIT_SUCCEEDED, "starts without a key");
    close_trade(1);
    beat(tested);
    deinit(tested, REASON_REMOVE);
    expect(terminal.requests.empty() && terminal.history_reads == 0, "no request, no history");
}
static void the_last_deals()   // those that no heartbeat brings any more go with the end, when the server takes them there
{
    begin("the last deals", to_the_end());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        beat(robot);
        const std::string row = rows("deals");
        expect_eq(fields(), REPORTING, "a heartbeat is what it was");
        close_trade(2);
        open_trade(3);
        robot.stop();
        expect_eq(ends(), END_WITH_DEALS + " 1,2", "the one that was not acknowledged, and the one since");
        expect(rows("deals", last_body("/robot/end")).find(row.substr(0, row.size() - 1) + ",{\"ticket\":\"2\",") == 0,
               "a deal is written as in a heartbeat:\n        " + row + "\n        " + last_body("/robot/end"));
    }
    begin("the last deals, some of them stored", to_the_end("\"1\""));
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        beat(robot);
        close_trade(2);
        robot.stop();
        expect_eq(ends(), END_WITH_DEALS + " 2", "only the one the server does not hold");
    }
    begin("the last deals, all of them stored", to_the_end("\"1\""));
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        beat(robot);
        robot.stop();
        expect_eq(ends(), END + " absent", "there is nothing to add");
    }
    begin("more last deals than one request carries", to_the_end());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        for(long t = 60; t > 0; t--) close_trade(t);
        robot.stop();
        expect_eq(ends(), END_WITH_DEALS + " " + range(1, 50), "the lowest tickets, in order");
    }
    for(const std::string t : {std::string(), on(), std::string(",\"telemetry\":{\"deals_at_end\":true}"),
                               std::string(",\"telemetry\":{\"deals\":false,\"deals_at_end\":true}"),
                               std::string(",\"telemetry\":{\"deals\":true,\"deals_at_end\":false}"),
                               std::string(",\"telemetry\":{\"deals\":true,\"deals_at_end\":\"true\"}"),
                               std::string(",\"telemetry\":{\"deals\":true,\"deals_at_end\":1}")})
    {
        begin("a server that does not take deals with the end: " + t, to_the_end());
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        telemetry = t;                   // the last answer decides, not the first
        beat(robot);
        close_trade(1);
        robot.stop();
        expect_eq(ends(), END + " absent", "the end is what it always was");
    }
    begin("a robot without a magic number ends", to_the_end());
    {
        Robot nameless;
        nameless.on_init("key"_s, 0);
        close_trade(1, 0);
        nameless.stop();
        expect_eq(ends(), END + " absent", "its trades cannot be told from the customer's");
    }
    for(bool quote : {false, true})
    {
        begin(quote ? "a session that gets its first quote at its end" : "a session that never had a quote", to_the_end());
        const long start = terminal.server_time;
        close_trade(1);
        terminal.server_time = 0;
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        terminal.ticks += 30000; terminal.local_time += 30;
        if(quote) { terminal.server_time = start + 40; close_trade(2); }
        robot.stop();
        expect_eq(ends(), quote ? END_WITH_DEALS + " 2" : END + " absent",
                  quote ? "the deals since the start" : "nothing can be said about trades");
    }

    //--- the answer that ends the session is the last one, so it decides ----------------------------------------
    const std::string over = "{\"status\":\"termination_requested\",\"termination_reason\":\"by a person\"";
    begin("ended by the server, which holds the first fifty", to_the_end());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        for(long t = 1; t <= 60; t++) close_trade(t);
        next_replies = {Reply{200, over + to_the_end("\"50\"") + "}"}};
        beat(robot);
        expect_eq(sent() + " / " + ends(), range(1, 50) + " / " + END_WITH_DEALS + " " + range(51, 60), "the end brings the rest");
    }
    for(const std::string t : {std::string(), std::string(",\"telemetry\":{\"deals\":false}"), on()})
    {
        begin("ended by the server, which takes no more deals: " + t, to_the_end());
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        next_replies = {Reply{200, over + t + "}"}};
        beat(robot);
        expect_eq(ends(), END + " absent", "the switch was turned off in the same answer");
    }

    //--- requests that fail ------------------------------------------------------------------------------------
    begin("the last deals after a heartbeat that failed", to_the_end());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        next_replies = {Reply{503, "{}"}};
        beat(robot);
        robot.stop();
        expect_eq(ends(), END_WITH_DEALS + " 1", "no answer has turned the report off");
    }
    static std::vector<int> end_codes;
    auto end_with = [](std::vector<int> codes) {
        end_codes = codes;
        terminal.server = [](const std::string &path, const std::string &body) -> Reply {
            if(path != "/robot/end" || end_codes.empty()) return answer(path, body);
            const int code = end_codes.front();
            end_codes.erase(end_codes.begin());
            return {code, "{}"};
        };
    };
    for(int code : {400, 413, 422, 500, 503})
    {
        begin("an end refused with its deals, " + std::to_string(code), to_the_end());
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        end_with({code, 200});
        robot.stop();
        const std::string refused = last_body("/robot/end");
        beat(robot, 1);
        expect_eq(ends(), END_WITH_DEALS + " 1 | " + END + " absent", "it is sent again without them");
        expect_eq(last_body("/robot/end"), without_trades(refused), "and is the same otherwise");
        expect(terminal.removed == 1, "the robot leaves the chart");
    }
    begin("an end without an answer", to_the_end());
    {
        Robot robot;
        robot.on_init("key"_s, MAGIC);
        close_trade(1);
        end_with({-1, 200});
        robot.stop();
        beat(robot, 1);
        expect_eq(ends(), END_WITH_DEALS + " 1 | " + END_WITH_DEALS + " 1", "that says nothing about the deals: they go again");
    }
}
static size_t the_largest_body()
{
    begin("the largest body", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    for(long t = 1; t <= 300; t++)
    {
#ifdef __MQL5__
        const long closed = 999999999999000 + t, open = closed + 1000;
#else
        const long closed = 2147483000 - t, open = closed - 1000;
#endif
        const std::string symbol = "ABCDEFGHIJKLMNOPQRSTUVWXYZ01234";
        const double lots = 1234.56, amount = -12345678.91;
        Deal &d = close_trade(closed);
        d.symbol = symbol; d.volume = lots; d.commission = d.swap = d.fee = d.profit = amount;
        d.price = d.close_price = 123456.12345; d.reason = 8;
        auto &p = open_trade(open);
        p.symbol = symbol; p.volume = lots; p.profit = amount;
    }
    beat(robot);
    expect(tickets(rows("deals")).size() == 50, "fifty deals");
    expect(tickets(rows("positions")).size() == 200, "two hundred positions");
    expect(last_body().size() < 65536, "under 64 KB");
    return last_body().size();
}
// Trades, faults and the switch at random. The server keeps the deals it is sent, some or all of them, and
// now and then its answer is lost. In the end it must hold every deal of the robot, none of anybody else's,
// and a deal it was sent twice must have been the same both times.
static void every_deal_arrives(unsigned long seed)
{
    std::mt19937_64 r(seed);
    auto pick = [&r](long lo, long hi) { return std::uniform_int_distribution<long>(lo, hi)(r); };
    begin("random session " + std::to_string(seed), "");
    std::map<long, std::string> stored;
    bool allowed = true, calm = false;
    terminal.server = [&](const std::string &path, const std::string &body) -> Reply {
        if(path == "/robot/start") return started(allowed ? on() : "");
        long fault = calm ? 9 : pick(0, 9);
        if(fault == 0) return {500, ""};
        if(fault == 1) return {409, pick(0, 1) ? "{}" : "{\"context\":{\"expected_sequence\":" + std::to_string(pick(1, 99)) + "}}"};
        std::string list = rows("deals", body), top;
        std::vector<long> given = tickets(list);
        expect(given.size() <= 50 && std::is_sorted(given.begin(), given.end()), "at most fifty, in order");
        size_t keep = calm || given.empty() || pick(0, 4) ? given.size() : (size_t)pick(0, (long)given.size());
        for(size_t i = 0, at = 0; i < keep; i++)
        {
            size_t end = list.find('}', at);
            std::string row = list.substr(at + 1, end - at);
            expect(!stored.count(given[i]) || stored[given[i]] == row, "a repeated deal is the same deal");
            stored[given[i]] = row;
            top = std::to_string(given[i]);
            at = end + 1;
        }
        if(fault == 2) return {-1, ""};                       // stored, and the answer lost
        if(!calm && pick(0, 5) == 0) allowed = !allowed;
        return {200, "{\"status\":\"success\"" + (allowed ? to_the_end(top.empty() ? "" : "\"" + top + "\"") : "") + "}"};
    };
    Robot robot;
    robot.set_max_heartbeat_failure_intervals(1000);
    robot.on_init("key"_s, MAGIC);
    std::set<long> own, used;
    for(long n = pick(1, 60); n > 0; n--)
    {
        for(long k = pick(0, 1) ? pick(0, 3) : pick(0, 40); k > 0; k--)
        {
            long ticket = pick(1, 100000), magic = pick(0, 3) ? MAGIC : pick(0, 2);
            if(!used.insert(ticket).second) continue;
            close_trade(ticket, magic).profit = (double)pick(-5000, 5000) / 100;
            if(magic == MAGIC) own.insert(ticket);
        }
        beat(robot);
    }
    calm = allowed = true;
    for(size_t n = own.size() / 50 + 4; n > 0; n--) beat(robot);
    auto all_held = [&](const std::string &when) {
        std::set<long> held;
        for(auto &row : stored) held.insert(row.first);
        expect(held == own, when + " the server holds " + std::to_string(held.size()) + " deals of " + std::to_string(own.size()));
    };
    all_held("in the end");
    expect_eq(sent(), "", "nothing left to send");
    for(long k = pick(0, 50); k > 0; k--)   // the last trades, which no heartbeat brings
    {
        long ticket = pick(1, 100000);
        if(used.insert(ticket).second) { close_trade(ticket); own.insert(ticket); }
    }
    robot.stop();
    all_held("after the end");
}
// What a robot sends in a session of trades, change requests, refusals and lost answers. The seed decides all of
// it. Whether the report is on decides nothing: the requests are logged without their trades.
static long reports = 0, last_ones = 0;
static std::vector<std::string> a_session(unsigned long seed, bool report)
{
    std::mt19937_64 r(seed);
    auto pick = [&r](long lo, long hi) { return std::uniform_int_distribution<long>(lo, hi)(r); };
    begin("the same session with and without the report, " + std::to_string(seed), "");
    std::vector<std::string> log;
    long sequence = 0;        // the last one the server took
    bool asking = false;      // it asks for changes until it has their results
    terminal.server = [&](const std::string &path, const std::string &body) -> Reply {
        log.push_back(path + " " + without_trades(body));
        if(path == "/robot/start") return started(report ? to_the_end() : "");
        if(path == "/robot/end") last_ones += rows("deals", body) != "absent";
        if(path != "/robot/heartbeat") return {200, "{}"};
        reports += rows("deals", body) != "absent";
        const int refusals[] = {-1, 400, 401, 413, 422, 429, 500, 503};
        const long fault = pick(0, 31), given = std::atol(&body[12]), seconds = pick(20, 90);
        const bool asks = pick(0, 3) == 0;
        if(fault < 8) return {refusals[fault], "{}"};
        if(fault == 8) sequence = given + 2;
        if(given < sequence) return {409, "{\"context\":{\"expected_sequence\":" + std::to_string(sequence + 1) + "}}"};
        sequence = given;
        asking = asks || (asking && body.find("\"config_change_results\":") == std::string::npos);
        if(fault == 9) return {-1, ""};      // taken, and the answer lost
        const std::vector<long> held = tickets(rows("deals", body));
        return {200, "{\"status\":\"success\",\"heartbeat_interval_seconds\":" + std::to_string(seconds) + (asking ? CHANGES : "") +
                     (!report ? "" : held.empty() ? to_the_end() : to_the_end("\"" + std::to_string(held.back()) + "\"")) + "}"};
    };
    Robot robot;
    robot.set_max_heartbeat_failure_intervals((int)pick(2, 6));
    robot.on_init("key"_s, MAGIC);
    long ticket = 0;
    for(int n = 0; n < 40; n++)
    {
        for(long k = pick(0, 3); k > 0; k--) close_trade(++ticket, pick(0, 2) ? MAGIC : 0).profit = (double)pick(-500, 500);
        if(pick(0, 4) == 0) open_trade(++ticket);
        terminal.balance = 10000 + (double)pick(-900, 900);
        terminal.equity = terminal.balance + (double)pick(-90, 90);
        beat(robot, pick(1, 90));
    }
    robot.stop();
    log.push_back(std::to_string(changes_made) + " changes made");
    return log;
}
static void the_report_changes_nothing_else(unsigned long seed)
{
    const std::vector<std::string> off = a_session(seed, false), with = a_session(seed, true);
    size_t i = 0;
    while(i < off.size() && i < with.size() && off[i] == with[i]) i++;
    expect(i == off.size() && i == with.size(), "request " + std::to_string(i + 1) + " of " + std::to_string(off.size()) +
           "\n        off " + (i < off.size() ? off[i] : "nothing") + "\n        on  " + (i < with.size() ? with[i] : "nothing"));
}

int main(int argc, char **argv)
{
    silent_without_the_switch();
    what_is_sent();
    the_words();
    only_the_robots_own();
    before_the_first_quote();
    every_deal_until_it_is_stored();
    the_switch_changes();
    a_failed_beat();
    a_change_is_made_once();
    the_totals();
    the_ends();
    the_last_deals();
    size_t largest = the_largest_body();
    const long sessions = argc > 1 ? std::atol(argv[1]) : 200;
    for(long seed = 1; seed <= sessions; seed++) every_deal_arrives((unsigned long)seed);
    for(long seed = 1; seed <= sessions; seed++) the_report_changes_nothing_else((unsigned long)seed);
    scenario = "every scenario";
    expect(reports >= 10 * sessions, "the compared sessions reported trades only " + std::to_string(reports) + " times");
    expect(last_ones >= sessions / 4, "the compared sessions ended with deals only " + std::to_string(last_ones) + " times");
    expect(!terminal.comment_read, "a comment was read");
    expect(heap().alive.empty(), std::to_string(heap().alive.size()) + " objects never deleted");
    std::printf("%d failures; %ld random sessions, and as many run twice; the largest heartbeat is %zu bytes\n", failures, sessions, largest);
    return failures != 0;
}
