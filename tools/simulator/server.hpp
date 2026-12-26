// A test server for the SDK: the four /robot/ endpoints that docs/api/ describes.
//
// It keeps one session and holds the program to the platform's rules: the licence allows no second session
// while the first is open, a body is valid JSON, the number of a heartbeat never goes back, and a call after
// the start carries a token that counts: see takes(). Left alone, it answers as the platform does when all
// is well. A test changes that through the public fields, and with next(), which gives the next calls of one
// endpoint an answer, or a fault, of the test's own:
//
//     server.next("/robot/heartbeat", Reply{500, "{}"});   // the next heartbeat is refused
//     server.next("/robot/refresh", REPLY_LOST, 2);        // the answers to two refreshes are lost
//     server.offline = true;                               // from now on no call gets through
#pragma once
#include <cstring>
#include "terminal.hpp"

//--- JSON ---------------------------------------------------------------------------------------
// What a body says, by place. {"a":{"b":[7,"x"]}} says 7 at a.b.0 and "x", in its quotes, at a.b.1; an
// object or an array is there as it was written. A body that is not valid JSON (RFC 8259) says nothing.
typedef std::map<std::string, std::string> Fields;
class JsonReader
{
    const std::string &t;
    Fields &fields;
    size_t i = 0;
    bool take(const char *one_of) { if(!t[i] || !std::strchr(one_of, t[i])) return false; i++; return true; }
    bool word(const std::string &w) { if(t.compare(i, w.size(), w)) return false; i += w.size(); return true; }
    void spaces() { while(take(" \t\r\n")) {} }
    bool digits() { const size_t from = i; while(take("0123456789")) {} return i > from; }
    bool number()
    {
        take("-");
        if(!take("0") && !digits()) return false;
        if(take(".") && !digits()) return false;
        return !take("eE") || (take("+-"), digits());
    }
    bool text()   // after its opening quote
    {
        while(i < t.size() && t[i] != '"')
        {
            if((uchar)t[i] < ' ') return false;
            if(!take("\\")) i++;
            else if(take("u")) { for(int k = 0; k < 4; k++) if(!take("0123456789abcdefABCDEF")) return false; }
            else if(!take("\"\\/bfnrt")) return false;
        }
        return take("\"");
    }
    bool inside(const std::string &place, const char *closing)   // an object or an array, after its opening bracket
    {
        spaces();
        if(take(closing)) return true;
        int nth = 0;
        do
        {
            std::string name = std::to_string(nth++);
            if(*closing == '}')
            {
                spaces();
                const size_t from = i + 1;
                if(!take("\"") || !text()) return false;
                name = t.substr(from, i - 1 - from);
                spaces();
                if(!take(":")) return false;
            }
            if(!value(place.empty() ? name : place + "." + name)) return false;
        } while(take(","));
        return take(closing);
    }
    bool value(const std::string &place)
    {
        spaces();
        const size_t from = i;
        const bool ok = take("{") ? inside(place, "}") : take("[") ? inside(place, "]") : take("\"") ? text() :
                        word("true") || word("false") || word("null") || number();
        fields[place] = t.substr(from, i - from);
        spaces();
        return ok;
    }
public:
    JsonReader(const std::string &body, Fields &into) : t(body), fields(into) {}
    bool read() { return value("") && i == t.size(); }
};
inline Fields read_json(const std::string &body)
{
    Fields fields;
    return JsonReader(body, fields).read() ? fields : Fields();
}
inline std::string at(const Fields &fields, const std::string &place)
{ return fields.count(place) ? fields.at(place) : "absent"; }

//--- the server ---------------------------------------------------------------------------------
class Server
{
public:
    //--- What a test sets
    int interval = 60;           // seconds from one heartbeat to the next
    int token_lifetime = 300;    // seconds
    bool tells_lifetime = true;  // a token says when it was issued, and the answer that brings it how long it lives
    std::string config;          // a robot's inputs, which the answer to its start carries; an indicator has none
    std::string change;          // the config change it asks for until a heartbeat says what became of it:
                                 // {"id":"7","request":[{"field_name":"lots","new_value":2}]}
    std::string termination;     // why it asks the program to stop
    bool offline = false;
    void next(const std::string &path, const Reply &reply, int times = 1) { while(times-- > 0) script[path].push_back(reply); }
    void next(const std::string &path, Fault fault, int times = 1) { next(path, Reply{0, "", fault}, times); }

    //--- What it knows
    bool active = false;         // the session is open
    std::vector<long> accepted;  // the numbers of its heartbeats

    Reply answer(const Request &request)
    {
        if(offline) return Reply{0, "", NO_CONNECTION};
        std::deque<Reply> &planned = script[request.path];
        if(planned.empty()) return handle(request);
        const Reply reply = planned.front();
        planned.pop_front();
        if(reply.fault == REPLY_LOST) handle(request);
        return reply;
    }

private:
    static const int GRACE = 300;   // seconds a token may be expired when it asks for a new one, or for the end
    std::map<std::string, std::deque<Reply>> script;
    std::string token;              // the one it gave last
    std::map<std::string, long> expires;   // when each token of the session runs out
    int session = 0, tokens = 0;
    inline static int sessions = 0;   // that all servers have opened: no two of them have the same number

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
    std::string new_token()
    {
        const long end = terminal.utc + token_lifetime;
        const std::string issued = tells_lifetime ? ",\"iat\":" + std::to_string(terminal.utc) : "";
        token = base64url("{\"alg\":\"HS256\"}") + "." +
                base64url("{\"jti\":\"" + std::to_string(++tokens) + "\",\"session_id\":\"" + std::to_string(session) + "\"" +
                          issued + ",\"exp\":" + std::to_string(end) + "}") + ".c2ln";
        expires[token] = end;
        return "\"jwt\":\"" + token + "\"" + (tells_lifetime ? ",\"expires_in\":" + std::to_string(token_lifetime) : "");
    }
    bool takes(const Request &request, long grace) const   // the token this call carries
    {
        static const std::string before = "Authorization: Bearer ";
        const size_t from = request.headers.find(before) + before.size();
        const auto given = expires.find(request.headers.substr(from, request.headers.find("\r\n", from) - from));
        if(!active || given == expires.end()) return false;
        return terminal.utc < given->second ? given->first == token : terminal.utc < given->second + grace;
    }
    static Reply refused(int code, const std::string &why, const std::string &more = "")
    { return Reply{code, "{\"status\":" + std::to_string(code) + ",\"title\":\"" + why + "\"" + more + "}"}; }

    Reply handle(const Request &request)
    {
        const Fields said = read_json(request.body);
        if(said.empty()) return refused(400, "The body is not valid JSON");
        if(request.path == "/robot/start") return start();
        const bool beats = request.path == "/robot/heartbeat";
        if(!takes(request, beats ? 0 : GRACE)) return Reply{403, "{\"message\":\"Forbidden\"}"};
        if(beats) return heartbeat(said);
        if(request.path == "/robot/refresh") return Reply{200, "{" + new_token() + "}"};
        if(request.path != "/robot/end") return refused(404, "No such endpoint");
        active = false;
        return Reply{200, "{\"status\":\"success\",\"message\":\"Session terminated successfully\"}"};
    }
    Reply start()
    {
        if(active) return refused(409, "Maximum Sessions Exceeded",
                                  ",\"code\":\"TMKR-4004\",\"context\":{\"active_sessions\":1,\"max_sessions\":1}");
        active = true;
        accepted.clear();
        expires.clear();
        session = ++sessions;
        return Reply{200, "{" + new_token() + ",\"session_id\":\"" + std::to_string(session) + "\"" +
                          (config.empty() ? "" : ",\"robot_config\":" + config + ",\"robot_config_change_request\":" +
                                               (change.empty() ? "null" : change)) + "}"};
    }
    Reply heartbeat(const Fields &said)
    {
        const std::string given = at(said, "sequence");
        if(given.find_first_not_of("0123456789") != std::string::npos) return refused(400, "sequence is not a whole number");
        const long number = std::atol(given.c_str()), last = accepted.empty() ? 0 : accepted.back();
        if(number == 0 || number < last)   // the last one again is a heartbeat whose answer was lost
            return refused(409, "Invalid Sequence Number",
                           ",\"context\":{\"provided_sequence\":" + given + ",\"current_sequence\":" + std::to_string(last) +
                           ",\"expected_sequence\":" + std::to_string(last + 1) + "}");
        const std::string result = at(said, "config_change_results.request_id");
        if(result != "absent" && config.empty()) return refused(400, "An indicator has no inputs to change");
        if(result == at(read_json(change), "id")) change.clear();
        accepted.push_back(number);

        const std::time_t now = terminal.utc;
        char timestamp[32];
        std::strftime(timestamp, sizeof timestamp, "%Y-%m-%dT%H:%M:%S.000Z", std::gmtime(&now));
        return Reply{200, "{\"status\":\"" + std::string(termination.empty() ? "success" : "termination_requested") +
                          "\",\"sequence\":" + given + ",\"server_timestamp\":\"" + timestamp +
                          "\",\"heartbeat_interval_seconds\":" + std::to_string(interval) +
                          (termination.empty() ? "" : ",\"termination_reason\":\"" + termination + "\"") +
                          (change.empty() ? "" : ",\"robot_config_change_request\":" + change) + "}"};
    }
};
