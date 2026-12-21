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
class Config : public ITMKR_RobotConfig
{
public:
    Config() { define_schema(); }
    void define_schema() override { m_schema->add_field(CTMKR_ConfigField::create_integer("lots"_s, "Lots"_s, true, 1)); }
    void apply_defaults() override {}
    string to_json() override { return "{\"lots\":1}"; }
    bool update_from_json(const CTMKR_JAVal &) override { return true; }
    bool update_field(string, string) override { return true; }
    string get_field_as_string(string) override { return "1"; }
};
class Robot : public CTMKR_RobotBase
{
public:
    int terminations = 0;
    Robot() : CTMKR_RobotBase("11111111-2222-3333-4444-555555555555"_s, new Config()) {}
    void on_termination_requested(string) override { terminations++; }
};
static void beat(Robot &robot, long seconds = 61)   // the clocks move, then the timer fires
{ terminal.server_time += seconds; terminal.local_time += seconds; robot.on_timer(); }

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
static std::string sent(const char *key = "deals")   // the tickets of the last heartbeat
{
    std::string list = rows(key), out;
    if(list == "absent") return list;
    for(long t : tickets(list)) out += (out.empty() ? "" : ",") + std::to_string(t);
    return out;
}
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
static const std::string PLAIN = "sequence,timestamp,dynamic_data", REPORTING = PLAIN + ",deals,positions";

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
        expect(terminal.history_reads == 0, "the history is not even read");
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

    begin("a robot without a magic number", on());
    Robot nameless;
    nameless.on_init("key"_s, 0);
    close_trade(1, 0);
    open_trade(2, 0);
    beat(nameless);
    expect_eq(fields(), PLAIN, "its trades cannot be told from the customer's");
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
            telemetry = on("\"1\"");   // it carried no deal, so there is nothing to acknowledge
            beat(robot);
            telemetry = on();
            expect_eq(fields(), PLAIN, "the next beat goes without trades");
        }
        expect(terminal.removed == 0 && robot.terminations == 0, "the robot keeps its session");
    }
    begin("a sequence the server did not expect", on());
    Robot robot;
    robot.on_init("key"_s, MAGIC);
    close_trade(1);
    next_replies = {Reply{409, "{\"context\":{\"expected_sequence\":9}}"}};
    beat(robot);
    close_trade(2);
    beat(robot);
    expect_eq(sent(), "1,2", "sent again with the right sequence");
    expect(last_body().find("{\"sequence\":9,") == 0, "sequence 9");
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
    tested.on_deinit(REASON_REMOVE);
    expect(terminal.requests.empty() && terminal.history_reads == 0, "no request, no history");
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
        if(fault == 1) return {409, "{}"};
        std::string list = rows("deals", body), top;
        std::vector<long> given = tickets(list);
        expect(given.size() <= 50 && std::is_sorted(given.begin(), given.end()), "at most fifty, in order");
        size_t keep = given.empty() || pick(0, 4) ? given.size() : (size_t)pick(0, (long)given.size());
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
        return {200, "{\"status\":\"success\"" + (allowed ? on(top.empty() ? "" : "\"" + top + "\"") : "") + "}"};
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
    std::set<long> held;
    for(auto &row : stored) held.insert(row.first);
    expect(held == own, "the server holds " + std::to_string(held.size()) + " deals of " + std::to_string(own.size()));
    expect_eq(sent(), "", "nothing left to send");
}

int main(int argc, char **argv)
{
    silent_without_the_switch();
    what_is_sent();
    only_the_robots_own();
    every_deal_until_it_is_stored();
    the_switch_changes();
    a_failed_beat();
    the_ends();
    size_t largest = the_largest_body();
    const long sessions = argc > 1 ? std::atol(argv[1]) : 200;
    for(long seed = 1; seed <= sessions; seed++) every_deal_arrives((unsigned long)seed);
    scenario = "every scenario";
    expect(!terminal.comment_read, "a comment was read");
    expect(heap().alive.empty(), std::to_string(heap().alive.size()) + " objects never deleted");
    std::printf("%d failures; %ld random sessions; the largest heartbeat is %zu bytes\n", failures, sessions, largest);
    return failures != 0;
}
