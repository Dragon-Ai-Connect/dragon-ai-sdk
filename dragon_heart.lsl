// Dragon Heart (dragon_heart.lsl) - the agent's heart: linking, its first setup and updates. The settings menu, the
// sign and teams are in dragon_heart_menu.lsl (Dec 7: one script had run out of memory; the box sends both).
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// It always goes next to dragon_ai_connect.lsl, which then only has to talk, act and run the Library parts (so it keeps
// its memory for that). Everything here runs rarely: linking, the first-time dialogs, updates, /88 settings.
//
//  * New prim: it asks the server at once whether its owner has an account (a pairing starts), then: an account ->
//    "Ready to pair this prim as a new agent on your account?" (Pair / Later; Pair: Dragon Server IMs a 6-digit code
//    and a box here takes it, or the code from their authenticator app: no browser, 1.6.13); no account -> "Want to use this agent? Sign up..." (Sign Up /
//    Later; the sign-up page pairs me when it's done). Later stops waiting. Touching me while I wait asks again. -> Dragon Server sends the update box by
//    itself (and a new account's Memory Cards) -> once the box has updated it, the agent says hello and opens its
//    setup windows. Touching it while it waits asks for the box again.
//  * Keeps the link (session token) in protected linkset data; Dragon AI Connect reads it from there.
//  * The update PIN, answering the Dragon Library Package (the update box) (channel -919191), the Updates menu (Check now, Restore,
//    Auto / Hold). In its first setup it answers the box with "all", so it
//    gets every skill without the box asking. After an update it checks that everything the box sent arrived (and is the new copy, by the
//    time it arrived), tells the box what's missing so it sends it again, and only then stamps the new release.
//  * Every 30 minutes: is Dragon AI Connect still running? If it stopped (a crash), Heart starts it again and tells
//    the server (the owner hears if it keeps happening).
//
//  Link messages: 9140 -> main: linked (read the link); 9141 <- main: the link was refused; 9142 <- print my status;
//  9103 -> all: pairing; 9104 <- link again; 9105 <- become a new agent; 9145 <- menu: "op|mode" to the server;
//  9146 -> menu: show the sign (a team copy's role).

string SERVER   = "https://dragonaiconnect.com";
string LSD_PASS = "V8Z1BcapKuFvaijKJZA7Z_iI";   // the same in every copy: updates keep the link
string RELEASE  = "1.7.0";    // the scripts' release: https://dragonaiconnect.com/releases
string LINK     = "dac_link";
string OLD_PASS = "test string to protect the token in linkset data";
integer UPDATER = -919191;
string  SENT    = "Click the link in your IMs to finish pairing. (The IM can take up to a minute to arrive.)\n\nOr type the pairing code below.";
integer SEAT    = 700000000;    // start parameter of a copy a team's manager rezzed: SEAT + team id * 100 + role

string  gDeviceId;  string gToken;  string gPairCode;  string gPollSecret;  integer gDeadline;  string gPairUrl;
integer gKnown;               // the owner has an account: the IMed link, or log in
integer gSent;                // a code is on its way by IM: touching me opens the box again
integer gChan;  integer gChanL;  // the IM's click-to-pair link says the code on this channel
integer gCmdL;                 // /88 reset: a factory reset before boxing a copy (Dec 10)
key     gCodeReq;
integer gGo;                  // they chose Pair or Sign Up: check for the pairing (not before)
key     gAskReq;
key     gTicketReq;           // 1.7.0: rezzed by my owner's Dragon HUD with a pass: I pair myself with it
key     gPairReq;  key gPollReq;  key gResumeReq;  key gCloneReq;  key gUpdReq;  key gSetupReq;
integer gTriedResume;
integer gNew;                 // a brand-new agent: after linking it asks to install its skills
integer gPairing;
integer gMenu;  integer gMenuL;  string gMenuKind;  integer gUpdL;
integer gOnboardAt;           // when to start the agent's setup chat (after its update has settled)
integer gWatchAt;  integer gDown;   // every 30 min: is Dragon AI Connect still running? (a crash stops it)
string  gAck;  integer gAckAt;     // an update's check, reported once the box has gone quiet (not in the startup burst)

key post(string path, string body)
{
    list o = [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 2048, HTTP_VERIFY_CERT, TRUE];
    if (gToken != "") o += [HTTP_CUSTOM_HEADER, "X-Session-Token", gToken];
    return llHTTPRequest(SERVER + path, o, body);
}

integer pin()
{
    integer p = (integer)llLinksetDataRead("slm_pin");
    if (!p) { p = 100000 + (integer)llFrand(899999.0);  llLinksetDataWrite("slm_pin", (string)p); }
    llSetRemoteScriptAccessPin(p);
    return p;
}

string held(integer type)
{
    list l;  integer n = llGetInventoryNumber(type);  integer i;
    for (i = 0; i < n; ++i) l += [llGetInventoryName(type, i)];
    return llDumpList2String(l, ",");
}

stamp()   // a skinned agent writes its own tag in its description (1.6.14): "dac:skin=plumey;v=1.6.14". Taken into
{           // inventory, the tag goes with it, so the box knows the copy without a version in its name. Never
            // overwrites a description the owner wrote (only an empty one or an old tag).
    string pr = llToLower(llLinksetDataRead("dac_product"));
    if (pr == "") return;
    string d = llGetObjectDesc();
    if (d != "" && d != "(No Description)" && llSubStringIndex(d, "dac:") != 0) return;
    string rel = llLinksetDataRead("slm_release");
    if (rel == "") rel = RELEASE;
    string t = "dac:skin=" + pr + ";v=" + rel;
    if (t != d) llSetObjectDesc(t);
}

string tags()   // the skin copies in my contents, by their description tag: "Plumey (1.6.14)~dac:skin=plumey;v=1.6.14^..."
{               // (B66, 1.6.14: the box goes by the tag, not the name, so a renamed copy is still known)
    list l;  integer n = llGetInventoryNumber(INVENTORY_OBJECT);  integer i;
    for (i = 0; i < n; ++i) {
        string o = llGetInventoryName(INVENTORY_OBJECT, i);
        string d = llGetInventoryDesc(o);
        if (llSubStringIndex(d, "dac:") == 0) l += [o + "~" + d];
    }
    return llDumpList2String(l, "^");
}

dialog(string kind, string text, list buttons)
{
    if (gMenuL) llListenRemove(gMenuL);
    gMenu = -4000000 - (integer)llFrand(1000000000.0);
    gMenuL = llListen(gMenu, "", llGetOwner(), "");
    gMenuKind = kind;
    llDialog(llGetOwner(), text, buttons, gMenu);
}

// ---------------- the link ----------------

token(string t)
{
    gToken = t;
    integer r = llLinksetDataWriteProtected(LINK, t, LSD_PASS);
    if (r != LINKSETDATA_OK && r != LINKSETDATA_NOUPDATE)
        llOwnerSay("I couldn't save my link (linkset data error " + (string)r + "). I'll ask you to link me again after a restart.");
    llLinksetDataWrite("slm_linked", "1");
    llLinksetDataWrite("slm_seat_done", (string)llGetKey());   // linked as itself: a team copy is settled
}

forget()
{
    gToken = "";
    llLinksetDataDeleteProtected(LINK, LSD_PASS);
    llLinksetDataDeleteProtected("slm_token", LSD_PASS);
    llLinksetDataDeleteProtected("slm_token", OLD_PASS);
}

string saved()
{
    string t = llLinksetDataReadProtected(LINK, LSD_PASS);
    if (t != "") return t;
    t = llLinksetDataReadProtected("slm_token", LSD_PASS);
    if (t == "") t = llLinksetDataReadProtected("slm_token", OLD_PASS);
    if (t != "") token(t);
    return t;
}

linked()   // tell Dragon AI Connect to read the link and go online
{
    gPairing = FALSE;  gPairCode = "";
    llMessageLinked(LINK_THIS, 9140, "linked", NULL_KEY);
}

begin() { pairing(); }   // the server says whether the owner has an account; then offer() asks the right question

offer()
{
    if (gKnown) dialog("begin", "Ready to pair this prim as a new agent on your account?", ["Pair", "Later"]);
    else dialog("begin", "Want to use this agent? Sign up for a Dragon AI Connect account.", ["Sign Up", "Later"]);
}

web()   // link on the website (a new owner, or they chose it)
{
    gGo = TRUE;
    llLoadURL(llGetOwner(), "Link this object to your Dragon AI Connect account", gPairUrl);
    llOwnerSay("Link me to your account: " + gPairUrl);
}

codeBox(string text)   // their authenticator code, typed here (two-step verification)
{
    if (gMenuL) llListenRemove(gMenuL);
    gMenu = -4000000 - (integer)llFrand(1000000000.0);
    gMenuL = llListen(gMenu, "", llGetOwner(), "");
    gMenuKind = "code";
    llTextBox(llGetOwner(), text, gMenu);
}

askLink()   // they have an account: Dragon Server IMs them a one-time link
{
    gGo = TRUE;
    if (!gChan) gChan = 100000 + (integer)llFrand(1000000000.0);
    if (gChanL) llListenRemove(gChanL);
    gChanL = llListen(gChan, "", llGetOwner(), "");
    gAskReq = post("/v1/pair/ask", llList2Json(JSON_OBJECT, ["code", gPairCode, "poll_secret", gPollSecret, "want", "code",
        "chan", gChan]));
}

pairing()
{
    forget();
    gPairing = TRUE;  gGo = FALSE;  gSent = FALSE;
    llMessageLinked(LINK_SET, 9103, "pairing", NULL_KEY);
    gPairReq = post("/v1/pair/start", llList2Json(JSON_OBJECT, ["device_id", gDeviceId,
        "owner_username", llGetUsername(llGetOwner())]));
}

resume()   // linked before: prove it's us with the update PIN and get a new link, no link window
{
    gTriedResume = TRUE;
    gPairing = TRUE;
    gResumeReq = post("/v1/pair/resume", llList2Json(JSON_OBJECT, ["device_id", gDeviceId, "pin", (string)pin()]));
}

newDevice(integer team)   // a copy becomes its own agent (team: a manager rezzed it for that team's open seat)
{
    gDeviceId = (string)llGenerateKey();
    llLinksetDataWrite("slm_device_id", gDeviceId);
    list b = ["new_device_id", gDeviceId];
    if (team) b += ["seat", team];
    if (gToken != "") gCloneReq = post("/v1/pair/clone", llList2Json(JSON_OBJECT, b));
    else pairing();
}

integer ticket()   // rezzed by the owner's Dragon HUD with a one-time pass (1.7.0), not used yet: the pass, else 0
{
    integer p = llGetStartParameter();
    if (p >= 100000000 && p < 700000000 && llLinksetDataRead("slm_ticket_done") != (string)llGetKey()) return p;
    return 0;
}

byTicket(integer t)   // a fresh agent of my own, whatever link this copy carried: no IM, no code
{
    forget();
    list k = ["slm_linked", "slm_seat_done", "dac_setup", "dac_setup_done", "dac_boxed", "slm_repair"];
    integer i;
    for (i = 0; i < llGetListLength(k); ++i) llLinksetDataDelete(llList2String(k, i));
    gDeviceId = (string)llGenerateKey();
    llLinksetDataWrite("slm_device_id", gDeviceId);
    gPairing = TRUE;  gNew = TRUE;
    llMessageLinked(LINK_SET, 9103, "pairing", NULL_KEY);
    gTicketReq = post("/v1/pair/ticket", llList2Json(JSON_OBJECT, ["ticket", t, "device_id", gDeviceId]));
}

integer seat()   // rezzed by a team's manager and not linked as a new agent yet: the team seat, else 0
{
    integer p = llGetStartParameter();
    if (p > SEAT && llLinksetDataRead("slm_seat_done") != (string)llGetKey()) return p;
    return 0;
}

// ---------------- first setup: skills, then the agent's own setup chat ----------------

install()
{
    if (llLinksetDataRead("dac_setup") == "installing")
        dialog("install", "I'm waiting for my update box. Rez it in this sim and it updates my skills by itself.\n\n"
            + "Didn't get it? Install asks Dragon Server for it again.", ["Install", "Later"]);
    else dialog("install", "Congratulations, I've been paired to your account!\n\nPlease install all my skills so I can become a fully operational agent.",
        ["Install", "Later"]);
}

setup(string skills)   // the skills step is over: the agent introduces itself and offers its setup (once)
{
    llLinksetDataDelete("dac_setup");
    llLinksetDataWrite("dac_setup_done", "1");
    gOnboardAt = 0;
    if (gToken != "") gSetupReq = post("/v1/update/request", llList2Json(JSON_OBJECT, ["op", "onboard", "mode", skills]));
}

// ---------------- keeping the main script running ----------------

watch()   // a script that ran out of memory (Stack-Heap Collision) stops for good: start it again, and say so
{
    gWatchAt = llGetUnixTime() + 1800;
    string mn = llLinksetDataRead("slm_main");
    if (gToken == "" || mn == "" || llGetInventoryType(mn) != INVENTORY_SCRIPT) return;
    if (llGetScriptState(mn)) { gDown = 0;  return; }
    if (++gDown < 2) return;                 // stopped twice in a row, so not an update box mid-load
    gDown = 0;
    llResetOtherScript(mn);
    llSetScriptState(mn, TRUE);
    post("/v1/update/request", llList2Json(JSON_OBJECT, ["op", "restarted"]));
}

// ---------------- checking an update ----------------

integer older(string a, string b)   // timestamp a before b? (to the second; LSL can't compare strings with <)
{
    a = llGetSubString(a, 0, 18);  b = llGetSubString(b, 0, 18);
    return a != b && llList2String(llListSort([a, b], 1, TRUE), 0) == a;
}

check(key box, string msg)   // done|release|since|attempt|names: did everything arrive, and is it the new copy?
{
    list p = llParseStringKeepNulls(msg, ["|"], []);
    string rel = llList2String(p, 1);  string since = llList2String(p, 2);
    list names = llParseString2List(llList2String(p, 4), [","], []);
    list miss;  integer i;
    for (i = 0; i < llGetListLength(names); ++i) {
        string n = llList2String(names, i);
        string at = llGetInventoryAcquireTime(n);
        if (llGetInventoryType(n) == INVENTORY_NONE || (at != "" && since != "" && older(at, since))) miss += [n];
    }
    string m = llDumpList2String(miss, ",");
    if (miss == []) {
        llLinksetDataWrite("slm_release", rel);        // only now: the agent really has this release
        stamp();                                        // and a skin's tag says so
        llRegionSayTo(box, UPDATER, "dragon-agent-check|ok");
    }
    else llRegionSayTo(box, UPDATER, "dragon-agent-check|missing|" + m);
    gAck = llList2Json(JSON_OBJECT, ["op", "verify", "mode", rel, "missing", m, "attempt", llList2Integer(p, 3)]);
    gAckAt = llGetUnixTime() + 45;     // another try from the box pushes this back: one report, after the last
}

// ---------------- menus ----------------

ask(string op, string mode)
{
    if (gToken == "") { llOwnerSay("Link me first.");  return; }
    gUpdReq = post("/v1/update/request", llList2Json(JSON_OBJECT, ["op", op, "mode", mode]));
}

init(integer fresh)
{
    if (llSubStringIndex(llGetObjectName(), "Dragon AI Update") == 0 || llSubStringIndex(llGetObjectName(), "Dragon Library Package") == 0) {   // cargo in the box (renamed in 1.6.14)
        llSetScriptState(llGetScriptName(), FALSE);        // cargo in an update box
        return;
    }
    string me = llGetScriptName();                      // one heart: a copy under another name gives way to dragon_heart
    if (me != "dragon_heart" && llGetInventoryType("dragon_heart") == INVENTORY_SCRIPT) { llRemoveInventory(me);  return; }
    if (llGetInventoryType("dragon_update") == INVENTORY_SCRIPT) llRemoveInventory("dragon_update");   // I replace it
    if (llGetInventoryType("dragon_update.lsl") == INVENTORY_SCRIPT) llRemoveInventory("dragon_update.lsl");
    pin();
    stamp();
    if (gUpdL) llListenRemove(gUpdL);
    gUpdL = llListen(UPDATER, "", NULL_KEY, "");
    string owner = llLinksetDataRead("slm_owner");     // given or sold: forget the old account
    if (owner != "" && owner != (string)llGetOwner()) {
        llLinksetDataDelete("slm_device_id");  llLinksetDataDelete("slm_linked");
        llLinksetDataDelete("dac_setup");  llLinksetDataDelete("dac_setup_done");
        forget();
    }
    llLinksetDataWrite("slm_owner", (string)llGetOwner());
    if (gCmdL) llListenRemove(gCmdL);
    gCmdL = llListen(88, "", llGetOwner(), "reset");
    gDeviceId = llLinksetDataRead("slm_device_id");
    if (gDeviceId == "") { gDeviceId = (string)llGenerateKey();  llLinksetDataWrite("slm_device_id", gDeviceId); }
    gToken = saved();
    gTriedResume = FALSE;  gPairing = FALSE;  gNew = FALSE;
    llSetTimerEvent(5.0);
    integer tk = ticket();
    if (tk) { byTicket(tk);  return; }                 // my owner's Dragon HUD just rezzed me
    if (gToken != "" && seat()) newDevice(seat());     // a manager just rezzed me for its team
    else if (gToken != "") {
        linked();
        string s = llLinksetDataRead("dac_setup");
        if (s == "installing" && fresh) gOnboardAt = llGetUnixTime() + 20;   // the update box just loaded me
        else if (s == "ask" || s == "installing") install();
    }
    else if (llLinksetDataRead("slm_linked") == "1") resume();
    else if (fresh && llLinksetDataRead("dac_boxed") == "1") return;   // just factory-reset: wait to be boxed
    else { llLinksetDataDelete("dac_boxed");  gNew = TRUE;  begin(); }
}

default
{
    state_entry() { init(TRUE); }
    on_rez(integer p) { init(FALSE); }
    changed(integer c) { if (c & CHANGED_OWNER) init(FALSE); }

    touch_start(integer n)
    {
        if (llDetectedKey(0) != llGetOwner()) return;
        string s = llLinksetDataRead("dac_setup");
        if (gToken == "" && !gPairing) { gNew = llLinksetDataRead("slm_linked") != "1";  begin(); }
        else if (gToken == "" && gPairCode != "" && gSent) codeBox(SENT);   // the code is in their IMs: the box again
        else if (gToken == "" && gPairCode != "") offer();     // waiting to be paired: the choice again
        else if (s == "ask" || s == "installing") install();
    }

    timer()
    {
        integer now = llGetUnixTime();
        if (gOnboardAt && now >= gOnboardAt) setup("installed");
        if (gAckAt && now >= gAckAt && gToken != "") {     // SL drops a throttled request (NULL_KEY): try again later
            gAckAt = 0;
            if (post("/v1/update/request", gAck) == NULL_KEY) gAckAt = now + 30;
        }
        if (now >= gWatchAt) watch();
        if (gPairing && gPairCode != "") {
            if (now > gDeadline) {
                gPairing = FALSE;  gPairCode = "";
                llMessageLinked(LINK_SET, 9103, "unpaired", NULL_KEY);
                llOwnerSay("Linking timed out. Touch me (or type /88 settings, Re-link) to try again.");
            }
            else if (gGo) gPollReq = post("/v1/pair/poll", llList2Json(JSON_OBJECT, ["code", gPairCode, "poll_secret", gPollSecret,
                "bare", llGetInventoryNumber(INVENTORY_SCRIPT) <= 1]));   // only me in here: my update box at once
        }
    }

    listen(integer ch, string name, key id, string msg)
    {
        if (ch == gChan && gChan && gPairCode != "") {          // the IM's click-to-pair link: the code, said for them
            gCodeReq = post("/v1/pair/code", llList2Json(JSON_OBJECT, ["code", gPairCode, "poll_secret", gPollSecret,
                "otp", llStringTrim(msg, STRING_TRIM)]));
            return;
        }
        if (ch == 88) {                                          // /88 reset
            dialog("reset", "Factory reset? I forget my link to your account and my setup, so a copy of me pairs as a "
                + "brand-new agent. (Remove my old agent on your dashboard if you won't use it.)", ["Reset", "Cancel"]);
            return;
        }
        if (ch == gMenu) {
            llListenRemove(gMenuL);  gMenuL = 0;
            if (gMenuKind == "reset") {
                if (msg != "Reset") return;
                forget();
                list k = ["slm_device_id", "slm_linked", "slm_owner", "slm_seat_done", "slm_ticket_done", "dac_setup", "dac_setup_done",
                          "slm_sign", "slm_sign_color", "slm_repair", "slm_memory_feed", "slm_update_mode",
                          "dragon_search_home"];   // slm_pin stays (B71, 1.6.14): a new one made by two scripts at once
                                                   // could disagree and the update box was refused
                integer i;
                for (i = 0; i < llGetListLength(k); ++i) llLinksetDataDelete(llList2String(k, i));
                llLinksetDataWrite("dac_boxed", "1");           // quiet until I'm rezzed again (no pairing offer now)
                llOwnerSay("Factory reset done. Take me into your inventory now: each copy pairs as a new agent.");
                integer n = llGetInventoryNumber(INVENTORY_SCRIPT);
                for (i = 0; i < n; ++i) {
                    string sc = llGetInventoryName(INVENTORY_SCRIPT, i);
                    if (sc != llGetScriptName()) llResetOtherScript(sc);
                }
                llResetScript();
            }
            if (gMenuKind == "begin") {
                if (gPairCode == "") return;
                if (msg == "Pair") askLink();
                else if (msg == "Sign Up") web();
                else {                                       // Later: stop waiting (no polling until they touch me)
                    gPairing = FALSE;  gPairCode = "";
                    llMessageLinked(LINK_SET, 9103, "unpaired", NULL_KEY);
                    llOwnerSay("OK. Touch me anytime to pair me.");
                }
            }
            else if (gMenuKind == "code" && gPairCode != "") {
                string c = llToLower(llStringTrim(msg, STRING_TRIM));
                if (c == "") return;
                if (c == "resend") { askLink();  return; }
                gCodeReq = post("/v1/pair/code", llList2Json(JSON_OBJECT, ["code", gPairCode, "poll_secret", gPollSecret,
                    "otp", llStringTrim(msg, STRING_TRIM)]));
            }
            else if (gMenuKind == "install") {
                if (msg == "Install") {
                    llLinksetDataWrite("dac_setup", "installing");
                    gUpdReq = post("/v1/update/request", llList2Json(JSON_OBJECT, ["op", "install_all"]));
                    dialog("ok", "OK, I've requested an updater from our server. Please rez it in this sim and wait: it will update my skills automatically.",
                        ["OK"]);
                }
                else setup("later");
            }
            return;
        }
        if (ch != UPDATER || llGetOwnerKey(id) != llGetOwner()) return;          // only our owner's update box
        if (llSubStringIndex(msg, "dragon-updater|") == 0) {
            integer repair = llLinksetDataRead("slm_repair") == "1";
            integer setting = llLinksetDataRead("dac_setup") == "installing";
            if (llLinksetDataRead("slm_update_mode") == "hold" && !repair && !setting) { llRegionSayTo(id, UPDATER, "dragon-agent-held|" + llGetObjectName());  return; }
            string rel = llLinksetDataRead("slm_release");
            string mn = llLinksetDataRead("slm_main");
            if (mn == "" || llGetInventoryType(mn) != INVENTORY_SCRIPT) rel = "0.0.0";   // no Dragon AI Connect: get it
            if (repair) { rel = "0.0.0";  llLinksetDataDelete("slm_repair");  ask("repaired", ""); }
            llRegionSayTo(id, UPDATER, "dragon-agent|" + (string)pin() + "|" + rel + "|" + mn
                + "|" + held(INVENTORY_SCRIPT) + "|" + held(INVENTORY_OBJECT) + "|" + llLinksetDataRead("dac_product")
                + "|" + llList2String(["", "all"], setting) + "|" + tags());   // tags: 1.6.14     // first setup chose Install: every skill, no question
        }
        else if (llSubStringIndex(msg, "dragon-updater-done|") == 0) check(id, msg);
        else if (llSubStringIndex(msg, "dragon-updater-remove|") == 0) {
            list old = llParseString2List(llGetSubString(msg, 22, -1), [","], []);
            integer i;
            for (i = 0; i < llGetListLength(old); ++i) {        // and its numbered copies ("Dragon Block 1"...)
                integer k;
                for (k = 0; k < 10; ++k) {
                    string c = llList2String(old, i);
                    if (k) c += " " + (string)k;
                    if (llGetInventoryType(c) == INVENTORY_OBJECT) llRemoveInventory(c);
                }
            }
            llRegionSayTo(id, UPDATER, "dragon-agent-removed|" + (string)llGetListLength(old));
        }
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9141) {                                // Dragon AI Connect: the server refused our link
            if (llLinksetDataRead("slm_linked") == "1" && !gTriedResume) resume();
            else { llOwnerSay("My link was revoked; re-linking...");  gNew = FALSE;  pairing(); }
        }
        else if (num == 9142) llOwnerSay("Dragon Heart " + RELEASE + ": " + (string)(llGetFreeMemory() / 1024) + " KB free.");
        else if (num == 9145) { list a = llParseStringKeepNulls(str, ["|"], []);  ask(llList2String(a, 0), llList2String(a, 1)); }
        else if (num == 9104) { gNew = FALSE;  pairing(); }
        else if (num == 9105) newDevice(0);
    }

    http_response(key req, integer status, list meta, string body)
    {
        if (req == gResumeReq) {
            if (status == 200) { token(llJsonGetValue(body, ["token"]));  llOwnerSay("Reconnected (same agent, nothing lost).");  linked(); }
            else { gNew = FALSE;  pairing(); }
            return;
        }
        if (req == gPairReq) {
            if (status != 200) {
                gPairing = FALSE;
                llMessageLinked(LINK_SET, 9103, "unpaired", NULL_KEY);
                llOwnerSay("Couldn't start linking (" + (string)status + "). Touch me to try again.");
                return;
            }
            gPairCode = llJsonGetValue(body, ["code"]);
            gPollSecret = llJsonGetValue(body, ["poll_secret"]);
            gDeadline = llGetUnixTime() + (integer)llJsonGetValue(body, ["expires_in"]);
            gPairUrl = llJsonGetValue(body, ["url"]);
            gKnown = llJsonGetValue(body, ["known"]) == JSON_TRUE;
            offer();
            return;
        }
        if (req == gCodeReq) {
            string r = llJsonGetValue(body, ["result"]);
            if (status == 200 && r == "linked") { gGo = TRUE;  gSent = FALSE;  if (gChanL) llListenRemove(gChanL);  gChanL = 0;
                if (gMenuL) llListenRemove(gMenuL);  gMenuL = 0;  llOwnerSay("Code accepted: pairing now..."); }
            else if (status == 200 && r == "wrong") codeBox("That code isn't right. Type the code from your newest IM (or your authenticator app):");
            else if (status == 200 && r == "locked") llOwnerSay("Too many wrong authenticator codes: wait 15 minutes, then touch me.");
            else { gSent = FALSE;  gPairCode = "";  gPairing = FALSE;  llMessageLinked(LINK_SET, 9103, "unpaired", NULL_KEY);
                   llOwnerSay("That pairing has ended (too many wrong codes, or it expired). Touch me to start again."); }
            return;
        }
        if (req == gAskReq) {
            string r = llJsonGetValue(body, ["result"]);
            if (status == 200 && r == "sent") { gSent = TRUE;  codeBox(SENT); }
            else if (status == 200 && r == "sent_link") { gSent = TRUE;  gGo = TRUE;  codeBox("Two-step is on for pairing: Dragon Server IMed you a link. Open it and confirm with your authenticator app or a passkey. Or type your authenticator code here:"); }
            else if (status == 200 && r == "busy") { gSent = TRUE;  codeBox("I've already sent you a few codes this hour: type the newest one from your IMs:"); }
            else { gKnown = FALSE;  offer(); }
            return;
        }
        if (req == gPollReq) {
            if (status == 200 && llJsonGetValue(body, ["status"]) == "approved") {
                string nd = llJsonGetValue(body, ["device_id"]);   // linked as one of the owner's existing agents
                if (nd != JSON_INVALID && nd != "" && nd != gDeviceId) { gDeviceId = nd;  llLinksetDataWrite("slm_device_id", nd);  gNew = FALSE; }
                token(llJsonGetValue(body, ["token"]));
                integer bare = llGetInventoryNumber(INVENTORY_SCRIPT) <= 1;   // only me: my skills come in the box
                if (gNew && bare && llLinksetDataRead("dac_setup_done") != "1") llLinksetDataWrite("dac_setup", "installing");
                linked();                                // the server sends my update box by itself (and Memory Cards)
                if (llLinksetDataRead("dac_setup") == "installing")
                    dialog("ok", "Congratulations, I've been paired to your account!\n\nDragon Server is sending you my update box with all my skills: "
                        + "accept it and rez it in this sim, and it updates me by itself. Didn't get it? Touch me.", ["OK"]);
                else llOwnerSay("Paired! I'm ready.");   // a full agent (a Plumey, a skin): its setup comes next
            }
            else if (status == 410 || status == 404) {
                gPairing = FALSE;  gPairCode = "";
                llMessageLinked(LINK_SET, 9103, "unpaired", NULL_KEY);
                llOwnerSay("Linking expired. Touch me (or type /88 settings, Re-link) to try again.");
            }
            return;
        }
        if (req == gTicketReq) {
            llLinksetDataWrite("slm_ticket_done", (string)llGetKey());   // the pass is spent either way
            if (status == 200) {
                string nd = llJsonGetValue(body, ["device_id"]);   // set up first by the HUD: I become that agent
                if (nd != JSON_INVALID && nd != "" && nd != gDeviceId) { gDeviceId = nd;  llLinksetDataWrite("slm_device_id", nd);  gNew = FALSE; }
                token(llJsonGetValue(body, ["token"]));
                string nm = llJsonGetValue(body, ["config", "name"]);
                if (nm != JSON_INVALID && nm != "") llSetObjectName(llGetSubString(nm, 0, 62));
                llOwnerSay("Paired by your Dragon HUD.");
                linked();
            }
            else { gPairing = FALSE;  llOwnerSay("My pass from the Dragon HUD didn't work (" + (string)status + "): let's pair the usual way.");  begin(); }
            return;
        }
        if (req == gCloneReq) {
            if (status == 200) {
                token(llJsonGetValue(body, ["token"]));
                string nm = llJsonGetValue(body, ["config", "name"]);   // its new name first (the hello is in it)
                if (nm != JSON_INVALID && nm != "") llSetObjectName(llGetSubString(nm, 0, 62));
                string hi = llJsonGetValue(body, ["hello"]);
                string sg = llJsonGetValue(body, ["sign"]);
                if (sg != JSON_INVALID && sg != "") {       // a team role: its name on the sign, in its colour
                    llLinksetDataWrite("slm_sign", sg);
                    llLinksetDataWrite("slm_sign_color", llJsonGetValue(body, ["sign_color"]));
                    llMessageLinked(LINK_THIS, 9146, "", NULL_KEY);
                }
                if (hi != JSON_INVALID && hi != "") llSay(0, hi);
                else llOwnerSay("Done! I'm my own agent now.");
                linked();
            }
            else pairing();
            return;
        }
        if (req == gUpdReq || req == gSetupReq) {
            if (status != 200) { llOwnerSay("Couldn't reach Dragon AI Connect right now (" + (string)status + ")."); return; }
            string t = llJsonGetValue(body, ["text"]);
            if (t != JSON_INVALID && t != "" && req == gUpdReq) llOwnerSay(t);
        }
    }
}
