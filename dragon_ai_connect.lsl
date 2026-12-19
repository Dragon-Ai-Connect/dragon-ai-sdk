// Dragon AI Connect (dragon_ai_connect.lsl) - connects a prim to Dragon AI Connect: linking, the token, HTTP, pushes, and local chat.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// On its own it's a chatbot: say its name in local chat and it answers. Add parts of the Dragon Library
// (dragon_presence, dragon_dialog, dragon_give, dragon_effects, dragon_sense, dragon_watch, dragon_motion,
// dragon_shape) for more senses and hands, or your own scripts. Full guide: https://dragonaiconnect.com/docs/api/script
//
// ---- Link messages ---------------------------------------------------------------------
//  9100  you -> API   ask the AI: JSON {"prompt": ...}; id = your request id (the reply is yours to use)
//  9101  API -> all   reply JSON; id = your request id          9102  API -> all  error {"code","error"}
//  9103  API -> all   status: ready | pairing | unpaired
//  9104  you -> API   link again (same agent)                   9105  you -> API  become a new agent (copies)
//  Library parts: 9112 hello "dragon-<part>, N KB free" -> API; 9113 API -> parts "announce yourself";
//  9110 API -> parts actions; 9114 API -> parts settings; 9119 part -> API a sense (arrival, tip, menu
//  answer...) that dragon_listen finishes and passes on as 9120, a finished ask the API sends; 9111 world, 9116 notecard, 9117 query result,
//  9118 hello / watch event -> API (forwarded to the server).
//  Linking, the first setup, updates, /88 settings and the sign live in dragon_heart.lsl (always next to this
//  script), so this one keeps its memory for talking and acting. 9140 <- heart: linked (read the link);
//  9141 -> heart: the link was refused; 9142 <- heart: print your status; 9143 -> heart: thinking 1/0.
//  Without dragon_heart, this script answers the update box itself (as 0.0.0), so the box installs it.
//  Local chat is heard by dragon_listen.lsl (always next to this script, since 1.7.1): a long chat line ran this
//  one out of memory (B169). Without it, the agent doesn't hear chat.
// ------------------------------------------------------------------------------------------

string SERVER   = "https://dragonaiconnect.com";   // no trailing slash (older scripts use 157-245-163-20.sslip.io: still served)
string LSD_PASS = "V8Z1BcapKuFvaijKJZA7Z_iI";   // the same in every copy: updates keep the link
string RELEASE  = "1.7.1";    // the scripts' release: https://dragonaiconnect.com/releases
string LINK     = "dac_link";   // where the link (session token) is saved, protected by LSD_PASS
string OLD_PASS = "test string to protect the token in linkset data";   // early copies saved it as slm_token with this

string  gMode = "unpaired";
string  gToken;
key     gBeatReq;  key gStatusReq;  key gInReq;
list    gPending;             // strided [request key, caller id]: asks from your scripts (9100)
list    gMine;                // strided [request key, body, tries * 2 + quiet]: our own asks (chat, senses); a long
                              //   body isn't kept (no retry for it): it's what ran this script out of memory (B169)
list    gEvents;              // Library event requests whose answers may carry actions
list    gEvQ;                 // Library events waiting to go: sent about one a second (Second Life throttles HTTP)
float   gLastEv;
float   gHelloAt = -100.0;   // the last "announce yourselves" to the Library parts (at most one in 30 s)
string  gPushURL;
string  gPushSecret;
list    gParts;               // Library parts that said hello (presence, dialog...)
integer gCustom;              // a script that isn't a Dragon part said hello: offer every action
string  gConfig;
integer gEars;               // dragon_listen is here (it hears local chat)
integer gUpdL;
integer gThinking;
integer gTick;

key post(string path, string body)
{
    list o = [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 4096, HTTP_VERIFY_CERT, TRUE];
    if (gToken != "") o += [HTTP_CUSTOM_HEADER, "X-Session-Token", gToken];
    return llHTTPRequest(SERVER + path, o, body);
}

string pin()   // the update PIN (dragon_heart.lsl sets it on the prim); it also proves who we are (resume)
{
    string p = llLinksetDataRead("slm_pin");
    if (p == "") { p = (string)(100000 + (integer)llFrand(899999.0));  llLinksetDataWrite("slm_pin", p); }
    return p;
}

integer has(string a, string b)   // a script here whose name starts with a or b
{
    integer i = llGetInventoryNumber(INVENTORY_SCRIPT);
    while (i--) {
        string low = llToLower(llGetInventoryName(INVENTORY_SCRIPT, i));
        if (llSubStringIndex(low, a) == 0 || llSubStringIndex(low, b) == 0) return TRUE;
    }
    return FALSE;
}

integer heart() { return has("dragon_heart", "dragon heart"); }

key beat() { return post("/v1/heartbeat", llList2Json(JSON_OBJECT, ["release", release(), "pin", pin(),
    "product", llLinksetDataRead("dac_product")])); }

lost()   // the server refused our link: Dragon Heart recovers it (or links again)
{
    gToken = "";
    mode("unpaired");
    if (heart()) llMessageLinked(LINK_THIS, 9141, "lost", NULL_KEY);
    else llOwnerSay("My link was refused, and I need my dragon_heart script to link again. Rez a Dragon Library Package and choose Install all.");
}

string release()   // the agent's release: stamped by Dragon Heart once an update is checked (this script may be older)
{
    string r = llLinksetDataRead("slm_release");
    if (r == "") r = RELEASE;
    return r;
}

updatable()   // only one Dragon AI Connect script (an update may add one); our release, for dragon_update.lsl
{
    llSetRemoteScriptAccessPin((integer)pin());
    if (llLinksetDataRead("slm_release") == "") llLinksetDataWrite("slm_release", RELEASE);   // a new agent
    string me = llGetScriptName();
    string was = llLinksetDataRead("slm_main");          // the main script before this one (any name it had)
    if (was != "" && was != me && llGetInventoryType(was) == INVENTORY_SCRIPT) llRemoveInventory(was);
    llLinksetDataWrite("slm_main", me);
    integer i = llGetInventoryNumber(INVENTORY_SCRIPT);
    while (i--) {
        string s = llGetInventoryName(INVENTORY_SCRIPT, i);
        string low = llToLower(s);
        if (s != me && (llSubStringIndex(low, "dragon_ai_connect") == 0 || llSubStringIndex(low, "dragon_api") == 0
                        || llSubStringIndex(low, "dragon_connect") == 0))
            llRemoveInventory(s);
    }
}

string inv(integer type)   // the scripts or objects in this prim, comma-separated (for the update box)
{
    list l;  integer n = llGetInventoryNumber(type);  integer i;
    for (i = 0; i < n; ++i) l += [llGetInventoryName(type, i)];
    return llDumpList2String(l, ",");
}

helper()   // no dragon_heart next to us: answer the update box ourselves, as release 0.0.0 so it installs it
{
    if (gUpdL) llListenRemove(gUpdL);
    gUpdL = 0;
    if (!heart()) gUpdL = llListen(-919191, "", NULL_KEY, "");
}

mode(string m) { if (m != gMode) { gMode = m; llMessageLinked(LINK_SET, 9103, m, NULL_KEY); } }

sendEvent()   // the next queued Library event; one the throttle refuses stays queued and the timer tries again
{             // (no sleeping here: a sleeping script misses messages, and Second Life drops what doesn't fit)
    if (gEvQ == []) return;
    if (gMode != "ready") return;
    key r = post("/v1/toolkit/event", llList2String(gEvQ, 0));
    gLastEv = llGetTime();
    if (r == NULL_KEY) return;                    // throttled: the timer tries again
    gEvQ = llDeleteSubList(gEvQ, 0, 0);
    gEvents = llList2List(gEvents + [r], -6, -1);
}

string err(string c, string m) { return llList2Json(JSON_OBJECT, ["error", m, "code", c]); }

renew(string body)   // the server couldn't reach our URL (gone while we stayed in world): get a new one
{
    if (llJsonGetValue(body, ["renew_url"]) != JSON_TRUE) return;
    if (gPushURL != "") llReleaseURL(gPushURL);
    gPushURL = "";
    llRequestSecureURL();
}

integer gone(string c) { return c == "INVALID_TOKEN" || c == "TOKEN_EXPIRED" || c == "DEVICE_REVOKED"; }

ready()
{
    if (gPushURL != "") llReleaseURL(gPushURL);
    gPushURL = "";
    llRequestSecureURL();
    mode("ready");
    gBeatReq = beat();
    if (llGetTime() - gHelloAt > 30.0) {          // rez calls this ~3 times in 2 s: 7 parts x 3 hellos tripped
        gHelloAt = llGetTime();                   // Second Life's HTTP throttle (25 per 20 s)
        llMessageLinked(LINK_THIS, 9113, "", NULL_KEY);   // library: send hello + world again
    }
}

string saved()   // the link Dragon Heart saved (an older copy's slot too, until Heart moves it)
{
    string t = llLinksetDataReadProtected(LINK, LSD_PASS);
    if (t == "") t = llLinksetDataReadProtected("slm_token", LSD_PASS);
    if (t == "") t = llLinksetDataReadProtected("slm_token", OLD_PASS);
    return t;
}

config(string c)
{
    if (c == JSON_INVALID || c == "" || c == gConfig) return;
    gConfig = c;
    string n = llJsonGetValue(c, ["name"]);
    if (n != JSON_INVALID && n != "" && llGetSubString(n, 0, 62) != llGetObjectName())
        llSetObjectName(llGetSubString(n, 0, 62));    // the object takes the agent's name
    llMessageLinked(LINK_THIS, 9114, c, NULL_KEY);    // dragon_listen: its name, the chat mode, moderation
}

// ---------------- asking: dragon_listen's finished asks ----------------

string caps(string b)   // which hands this object has, so the AI is only offered what can really happen
{
    if (gCustom) return llJsonSetValue(b, ["caps"], "[\"actions\"]");
    return llJsonSetValue(llJsonSetValue(b, ["caps"], "[\"actions\"]"), ["parts"], llList2Json(JSON_ARRAY, gParts));
}

send(string b, integer tries)
{
    key r = post("/v1/chat", b);
    if (r == NULL_KEY) return;
    integer quiet = llJsonGetValue(b, ["overheard"]) == JSON_TRUE || llJsonGetValue(b, ["event"]) != JSON_INVALID;
    if (llStringLength(b) > 1500) b = "";
    gMine = llList2List(gMine + [r, b, tries * 2 + quiet], -9, -1);   // at most 3 waiting
    thinking(TRUE);
}

// ---------------- the API's own hands: speech, owner IM, your scripts, the owner menu ----------------


speak(string acts)   // runs for every action list on 9110: from the server (via act) or from your scripts
{
    integer i;  string a = llJsonGetValue(acts, [0]);
    while (a != JSON_INVALID && i < 8) {
        string w = llJsonGetValue(a, ["do"]);
        string t = llJsonGetValue(a, ["text"]);
        key to = (key)llJsonGetValue(a, ["to"]);
        if (w == "say") llSay(0, t);
        else if (w == "whisper") llWhisper(0, t);
        else if (w == "shout") llShout(0, t);
        else if (w == "notify_owner") llInstantMessage(llGetOwner(), t);
        else if (w == "say_to") { if (to) llRegionSayTo(to, 0, t); }     // (dragon_listen: they may answer unnamed)
        else if (w == "link_message") llMessageLinked(LINK_SET, (integer)llJsonGetValue(a, ["num"]), t, to);
        else if (w == "config") config(a);
        a = llJsonGetValue(acts, [++i]);                                  // (menu and status: Dragon Heart's)
    }
}

// Every script in this prim gets it, this one too (speak), and each part carries out its own actions.
act(string acts, key caller) { if (llJsonValueType(acts, []) == JSON_ARRAY && acts != "[]") llMessageLinked(LINK_THIS, 9110, acts, caller); }

thinking(integer on)   // "..." on the sign while it thinks (Dragon Heart draws the sign)
{
    if (on) { if (gThinking++ == 0) llMessageLinked(LINK_THIS, 9143, "1", NULL_KEY); }
    else if (gThinking > 0) { if (--gThinking == 0) llMessageLinked(LINK_THIS, 9143, "0", NULL_KEY); }
}


ears()   // dragon_listen hears local chat; without it the agent is deaf, so say so
{
    integer was = gEars;
    gEars = has("dragon_listen", "dragon listen");
    if (!gEars && (was || gMode == "")) llOwnerSay("I can't hear local chat: my dragon_listen script is missing. Rez the latest Dragon Library Package and choose Install all.");
}

init()
{
    if (llSubStringIndex(llGetObjectName(), "Dragon AI Update") == 0 || llSubStringIndex(llGetObjectName(), "Dragon Library Package") == 0) {   // cargo in the box (renamed in 1.6.14)
        llOwnerSay(llGetScriptName() + " is cargo in this update box: set it to not running (it won't link the box).");
        llSetScriptState(llGetScriptName(), FALSE);
        return;
    }
    llSetTimerEvent(5.0);
    updatable();
    gMode = "";  gParts = [];  gCustom = FALSE;  gThinking = 0;
    llMessageLinked(LINK_THIS, 9143, "0", NULL_KEY);       // never a "..." left on the sign by a reset
    helper();
    ears();
    gToken = "";
    string owner = llLinksetDataRead("slm_owner");          // given or sold: Dragon Heart forgets the old link
    if (owner == "" || owner == (string)llGetOwner()) gToken = saved();
    if (llGetStartParameter() > 700000000 && llLinksetDataRead("slm_seat_done") != (string)llGetKey() && heart()) {
        gToken = "";  mode("pairing");  return;              // a team's new copy: Dragon Heart links it first (9140)
    }
    if (gToken != "") ready();
    else {
        mode("unpaired");
        if (!heart()) llOwnerSay("I need my dragon_heart script to link to your account. Rez a Dragon Library Package and choose Install all.");
    }
}

default
{
    state_entry() { init(); }
    on_rez(integer p) { init(); }

    changed(integer c)
    {
        if (c & CHANGED_OWNER) { init(); return; }
        if (c & CHANGED_INVENTORY) { helper();  ears(); }   // dragon_heart / dragon_listen added or removed
        if (c & (CHANGED_REGION_START | CHANGED_REGION | CHANGED_TELEPORT)) { if (gMode == "ready") ready(); }
    }

    timer()
    {
        ++gTick;   // 5-second ticks
        if (gEvQ != []) sendEvent();                  // retry anything the throttle held back
        if (gMode == "ready" && gTick % 4320 == 0) gBeatReq = beat();   // every 6 h
    }

    listen(integer ch, string name, key id, string msg)
    {
        if (ch == -919191) {   // the update box, and no dragon_heart here (helper): we answer as 0.0.0 to get it
            if (llGetOwnerKey(id) == llGetOwner() && llSubStringIndex(msg, "dragon-updater|") == 0 && !heart())
                llRegionSayTo(id, -919191, "dragon-agent|" + pin() + "|0.0.0|" + llGetScriptName() + "|"
                    + inv(INVENTORY_SCRIPT) + "|" + inv(INVENTORY_OBJECT) + "|" + llLinksetDataRead("dac_product"));
            return;
        }
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9100) {
            if (gMode != "ready") { llMessageLinked(LINK_SET, 9102, err("NOT_PAIRED", "Not linked yet."), id); return; }
            if (gParts != [] || gCustom) str = caps(str);
            key r = post("/v1/chat", str);
            if (r == NULL_KEY) { llMessageLinked(LINK_SET, 9102, err("THROTTLED", "Too many requests; slow down."), id); return; }
            gPending = llList2List(gPending + [r, id], -16, -1);
            thinking(TRUE);
        }
        else if (num == 9110) speak(str);
        else if (num == 9120) { if (gMode == "ready") send(caps(str), 0); }     // dragon_listen: chat or a sense
        else if (num == 9119 && !gEars) { if (gMode == "ready") send(caps(str), 0); }   // no dragon_listen: senses still go
        else if (num == 9140) { gToken = saved();  if (gToken != "") ready(); }      // Dragon Heart linked us
        else if (num == 9103 && str == "pairing") { gToken = "";  gMode = "pairing"; } // Heart is linking again
        else if (num == 9142) {                                                       // /88 settings, Status
            string p = "none (add parts of the Dragon Library for more abilities)";
            if (gParts != []) p = llDumpList2String(gParts, ", ");
            if (gCustom) p += " + your own scripts";
            llOwnerSay("Dragon AI Connect " + release() + " (script " + RELEASE + "): " + gMode + ", " + (string)(llGetFreeMemory() / 1024) + " KB free. Library parts: " + p + ".");
            if (gMode == "ready") gStatusReq = beat();
            llMessageLinked(LINK_THIS, 9113, "status", NULL_KEY);   // each part reports its own memory
        }
        else if (num == 9112) {
            string p = llList2String(llParseString2List(str, [","], []), 0);
            if (llGetSubString(p, 0, 6) == "dragon-" && p != "dragon-library") {
                p = llGetSubString(p, 7, -1);
                if (llListFindList(gParts, [p]) == -1) gParts += p;
            }
            else gCustom = TRUE;
            if (gConfig != "") llMessageLinked(LINK_THIS, 9114, gConfig, NULL_KEY);
        }
        else if (num == 9111) { if (gMode == "ready") post("/v1/world", str); }
        else if (num == 9116) { if (gMode == "ready") post("/v1/notecard", str); }
        else if (num == 9117) { if (gMode == "ready") post("/v1/toolkit/result", str); }
        else if (num == 9118) {
            if (gMode == "ready") {
                gEvQ = llList2List(gEvQ + [str], -6, -1);               // small: this script has 64 KB
                if (llGetFreeMemory() < 16000) gEvQ = llList2List(gEvQ, -2, -1);  // never run out of memory
                if (llGetListLength(gEvQ) == 1) sendEvent();
            }
        }
    }

    http_request(key id, string method, string body)
    {
        if (method == URL_REQUEST_GRANTED) {
            gPushURL = body;
            gPushSecret = (string)llGenerateKey() + (string)llGenerateKey();
            gInReq = post("/v1/inbound", llList2Json(JSON_OBJECT, ["url", body, "secret", gPushSecret,
                "setup", llLinksetDataRead("dac_setup"),      // still installing its skills: no hello yet
                "product", llLinksetDataRead("dac_product")]));   // 1.7.0: "hud" = the Dragon HUD (no setup interview)
            return;
        }
        if (method == URL_REQUEST_DENIED) return;
        if (gPushSecret == "" || llGetHTTPHeader(id, "x-query-string") != "s=" + gPushSecret) { llHTTPResponse(id, 403, "no"); return; }
        llHTTPResponse(id, 200, "ok");
        string t = llJsonGetValue(body, ["text"]);
        if (t != "" && t != JSON_INVALID) llSay(0, t);
        act(llJsonGetValue(body, ["actions"]), NULL_KEY);
    }

    http_response(key req, integer status, list meta, string body)
    {
        string code = llJsonGetValue(body, ["code"]);
        if (req == gInReq) return;
        integer e = llListFindList(gEvents, [req]);
        if (e != -1) {   // a Library event: the server may answer with actions (rules, a reply, an IM...)
            gEvents = llDeleteSubList(gEvents, e, e);
            if (status == 200) act(llJsonGetValue(body, ["actions"]), NULL_KEY);
            sendEvent();                              // the next one in line
            return;
        }
        if (req == gBeatReq || req == gStatusReq) {
            if (status == 200) {
                config(llJsonGetValue(body, ["config"]));
                renew(body);
                act(llJsonGetValue(body, ["actions"]), NULL_KEY);      // anything that couldn't be pushed
                if (req == gStatusReq) llOwnerSay("Spent $" + llJsonGetValue(body, ["spent_usd"]) + " of $" + llJsonGetValue(body, ["limit_usd"]) + ".");
            } else if (gone(code)) lost();
            return;
        }
        integer m = llListFindList(gMine, [req]);
        if (m != -1) {   // our own ask: speak the reply and carry out its actions
            if (m % 3) return;
            string b = llList2String(gMine, m + 1);
            integer f = llList2Integer(gMine, m + 2);
            gMine = llDeleteSubList(gMine, m, m + 2);
            thinking(FALSE);
            if (status == 200) {
                config(llJsonGetValue(body, ["config"]));
                renew(body);
                string t = llJsonGetValue(body, ["text"]);
                if (t != "" && t != JSON_INVALID && llJsonGetValue(body, ["silent"]) != JSON_TRUE) llSay(0, t);
                act(llJsonGetValue(body, ["actions"]), NULL_KEY);
                return;
            }
            if (f < 2 && b != "" && (status >= 500 || status == 499 || code == "UPSTREAM_TIMEOUT")) { llSleep(3.0); send(b, 1); return; }
            if (gone(code)) { lost(); return; }
            llOwnerSay("Dragon error: " + code);
            if (!(f % 2)) llSay(0, "Sorry, I couldn't think just now. Please try again.");
            return;
        }
        integer i = llListFindList(gPending, [req]);
        if (i == -1 || i % 2) return;
        key caller = llList2Key(gPending, i + 1);
        gPending = llDeleteSubList(gPending, i, i + 1);
        thinking(FALSE);
        if (status == 200) {
            config(llJsonGetValue(body, ["config"]));
            llMessageLinked(LINK_SET, 9101, body, caller);
            act(llJsonGetValue(body, ["actions"]), caller);
            return;
        }
        if (llJsonValueType(body, []) != JSON_OBJECT) body = err("HTTP_" + (string)status, "Request failed.");
        llMessageLinked(LINK_SET, 9102, body, caller);
        if (gone(code)) lost();
    }
}
