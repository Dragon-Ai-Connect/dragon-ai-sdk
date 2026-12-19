// Dragon Memory - part of the Dragon Library for a Dragon AI Connect agent. Put it next to dragon_ai_connect.lsl.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
//
//  The memory feed. When the owner drops one of these into the agent, it asks them what to do with it:
//    a Memory Card (any notecard with "memory card" in its name, in any case or spacing), a landmark, a sound or a texture.
//      Save to memory  saved on the server for all their agents, then taken out of this agent
//      Keep to give    left here to hand out; nothing saved
//      Both            saved, and kept here to hand out
//  Memory Cards are read line by line and uploaded (9116). A landmark goes as a place, a sound or texture as its key
//  (only full-permission ones: Second Life hides the key otherwise) to the owner's own private library (9118).
//  Other notecards are just for giving and never asked about.
//  1.7.0: in the Dragon HUD it doesn't ask: whatever you drop in (any notecard, a landmark, a sound, a texture) goes
//  straight to your account's memory feed, and to the role being set up if the HUD is running a setup.
//  9110 <- API actions (card_saved / feed_saved: say it, and take it out if asked); 9112 hello -> API; 9113 announce

string RELEASE = "1.7.0";   // the scripts' release: https://dragonaiconnect.com/releases

string SAVE = "Save to memory";  string KEEP = "Keep to give";  string BOTH = "Both";
string SAVE_ALL = "Save all";    string KEEP_ALL = "Keep all";  string BOTH_ALL = "Both for all";
float  WAIT = 120.0;             // no answer by then: kept to give

list    gKnown;               // strided [name, key]: the items of the four kinds last seen
list    gAsk;                 // waiting for the owner's answer
string  gNow;                 // being asked about
string  gAll;                 // "Save all" etc.: the answer for the rest of the queue
integer gChan;  integer gListen;  float gAskedAt;
list    gRemove;              // saved with "Save to memory": take out when the server says it's saved
list    gStart;               // Memory Cards here at the very first start (given back before they're taken out)
list    gNcQ;                 // Memory Cards to read
string  gNcName;  integer gNcLine;  integer gNcChunk;  key gNcReq;  string gNcBuf;
list    gLmQ;  string gLmName;  key gLmReq;

hello(string why)
{
    string m = "dragon-memory, " + (string)(llGetFreeMemory() / 1024) + " KB free";
    if (why == "status") { llOwnerSay(m); return; }
    llMessageLinked(LINK_THIS, 9112, m, NULL_KEY);
}

integer isCard(string n)   // "memory card" anywhere, fuzzy: any case, spaces, dashes, dots or underscores
{
    return llSubStringIndex(llDumpList2String(llParseString2List(llToLower(n), [" ", "-", "_", "."], []), ""),
                            "memorycard") != -1;
}

integer hud() { return llGetInventoryType("dragon_hud") == INVENTORY_SCRIPT; }   // I'm in the Dragon HUD

string kindOf(string n)
{
    integer t = llGetInventoryType(n);
    if (t == INVENTORY_NOTECARD) return "a notecard";
    if (t == INVENTORY_LANDMARK) return "a landmark";
    if (t == INVENTORY_SOUND) return "a sound";
    if (t == INVENTORY_TEXTURE) return "a texture";
    return "";
}

list items()   // strided [name, key] of the four kinds (notecards: Memory Cards only)
{
    list out;  list types = [INVENTORY_NOTECARD, INVENTORY_LANDMARK, INVENTORY_SOUND, INVENTORY_TEXTURE];
    integer t;  integer i;  string n;
    for (t = 0; t < 4; ++t) {
        integer ty = llList2Integer(types, t);
        for (i = 0; i < llGetInventoryNumber(ty) && i < 60; ++i) {
            n = llGetInventoryName(ty, i);
            if (ty != INVENTORY_NOTECARD || isCard(n) || hud()) out += [n, llGetInventoryKey(n)];
        }
    }
    return out;
}

scan()   // what's new (or changed) since last time goes in the queue
{
    list now = items();  integer i;
    for (i = 0; i < llGetListLength(now); i += 2) {
        string n = llList2String(now, i);
        integer j = llListFindList(gKnown, [n]);
        if ((j == -1 || llList2Key(gKnown, j + 1) != llList2Key(now, i + 1)) && llListFindList(gAsk, [n]) == -1
            && n != gNow) gAsk += [n];
    }
    gKnown = now;
    if (gNow == "") next();
}

next()
{
    gNow = "";
    while (gAsk != []) {
        string n = llList2String(gAsk, 0);
        gAsk = llDeleteSubList(gAsk, 0, 0);
        if (kindOf(n) != "") {
            gNow = n;
            if (hud()) { apply(SAVE); return; }               // the HUD: straight to the memory feed
            if (gAll != "") { apply(gAll); return; }
            if (!gListen) { gChan = -1 - (integer)llFrand(1000000000.0);  gListen = llListen(gChan, "", llGetOwner(), ""); }
            list b = [SAVE, KEEP, BOTH];
            if (gAsk != []) b += [SAVE_ALL, KEEP_ALL, BOTH_ALL];
            llDialog(llGetOwner(), "I got " + kindOf(n) + ": " + llGetSubString(n, 0, 60) + ". What should I do with it?\n\n"
                + "Save to memory: I save it for all your agents and take it out of my contents.\n"
                + "Keep to give: I keep it to hand out.\nBoth: saved, and kept.", b, gChan);
            gAskedAt = llGetTime();
            llSetTimerEvent(5.0);
            return;
        }
    }
    gAll = "";
    if (gListen) { llListenRemove(gListen);  gListen = 0; }
}

apply(string a)
{
    string n = gNow;
    if (a == KEEP || llGetInventoryType(n) == INVENTORY_NONE) { next(); return; }
    if (a == SAVE) gRemove += [n];
    integer t = llGetInventoryType(n);
    if (t == INVENTORY_NOTECARD) { gNcQ += [n];  if (gNcName == "") ncNext(); }
    else if (t == INVENTORY_LANDMARK) { gLmQ += [n];  if (gLmName == "") lmNext(); }
    else {
        key k = llGetInventoryKey(n);
        if (k == NULL_KEY) {
            llOwnerSay("I can only save " + n + " if you have full permissions on it (Second Life hides its key otherwise). I've kept it to give.");
            dropRemove(n);
        }
        else llMessageLinked(LINK_THIS, 9118, llList2Json(JSON_OBJECT, ["type", "feed",
            "event", llList2String(["sound", "texture"], t == INVENTORY_TEXTURE), "nm", n, "tex", llList2Json(JSON_ARRAY, [k])]), NULL_KEY);
    }
    next();
}

dropRemove(string n) { integer i = llListFindList(gRemove, [n]);  if (i != -1) gRemove = llDeleteSubList(gRemove, i, i); }

ncNext()
{
    gNcName = "";
    while (gNcQ != []) {
        gNcName = llList2String(gNcQ, 0);
        gNcQ = llDeleteSubList(gNcQ, 0, 0);
        if (llGetInventoryType(gNcName) == INVENTORY_NOTECARD) {
            gNcLine = 0;  gNcChunk = 0;  gNcBuf = "";
            gNcReq = llGetNotecardLine(gNcName, 0);
            return;
        }
        gNcName = "";
    }
}

ncSend(integer last)
{
    llMessageLinked(LINK_THIS, 9116, llList2Json(JSON_OBJECT, ["kind", "memory", "card", gNcName, "chunk", gNcChunk,
        "last", llList2String([JSON_FALSE, JSON_TRUE], last), "text", gNcBuf]), NULL_KEY);
    ++gNcChunk;  gNcBuf = "";
}

lmNext()
{
    gLmName = "";
    while (gLmQ != []) {
        gLmName = llList2String(gLmQ, 0);
        gLmQ = llDeleteSubList(gLmQ, 0, 0);
        if (llGetInventoryType(gLmName) == INVENTORY_LANDMARK) { gLmReq = llRequestInventoryData(gLmName);  return; }
        gLmName = "";
    }
}

saved(string a)   // the server's answer: say it; take the item out if the owner chose Save to memory
{
    string n = llJsonGetValue(a, ["nm"]);
    if (n == JSON_INVALID) n = llJsonGetValue(a, ["card"]);
    string t = llJsonGetValue(a, ["text"]);
    if (t != JSON_INVALID && t != "") llOwnerSay(t);
    integer i = llListFindList(gRemove, [n]);
    if (i == -1) return;
    gRemove = llDeleteSubList(gRemove, i, i);
    if (llJsonGetValue(a, ["remove"]) != JSON_TRUE || llGetInventoryType(n) == INVENTORY_NONE) return;
    if (llListFindList(gStart, [n]) != -1) llGiveInventory(llGetOwner(), n);    // it may be their only copy
    integer j = llListFindList(gKnown, [n]);
    if (j != -1) gKnown = llDeleteSubList(gKnown, j, j + 1);
    llRemoveInventory(n);
    llOwnerSay("I've taken " + n + " out of my contents. Keep your own copy to change it later.");
}

default
{
    state_entry()
    {
        gKnown = items();
        if (llLinksetDataRead("slm_memory_feed") == "" && !hud()) {      // the very first start: Memory Cards already here
            llLinksetDataWrite("slm_memory_feed", RELEASE);     // (from before 1.5.3) are asked about once
            integer i;
            for (i = 0; i < llGetListLength(gKnown); i += 2)
                if (llGetInventoryType(llList2String(gKnown, i)) == INVENTORY_NOTECARD) gStart += llList2String(gKnown, i);
            gAsk = gStart;
            if (gAsk != []) llSetTimerEvent(10.0);              // once the agent has linked and settled
        }
        hello("");
    }
    on_rez(integer p) { llResetScript(); }
    changed(integer c)
    {
        if (c & CHANGED_OWNER) { llLinksetDataDelete("slm_memory_feed");  llResetScript(); }
        if (c & CHANGED_INVENTORY) llSetTimerEvent(2.0);        // one look after the last change
    }

    timer()
    {
        if (gNow != "") {                                        // waiting for an answer
            if (llGetTime() - gAskedAt < WAIT) return;
            llOwnerSay("No answer, so I kept " + gNow + " to give. Drop it in again to choose.");
            next();
            if (gNow != "") return;
        }
        llSetTimerEvent(0);
        scan();
    }

    listen(integer ch, string name, key id, string msg)
    {
        if (gNow == "") return;
        if (msg == SAVE_ALL) gAll = SAVE;
        else if (msg == KEEP_ALL) gAll = KEEP;
        else if (msg == BOTH_ALL) gAll = BOTH;
        apply(llList2String([msg, gAll], gAll != ""));
    }

    dataserver(key q, string data)
    {
        if (q == gLmReq) {                                       // a landmark's spot, from this region's corner
            vector v = (vector)data;  string r = llGetRegionName();
            if (v.x < 0.0 || v.x >= 256.0 || v.y < 0.0 || v.y >= 256.0) { v += llGetRegionCorner();  r = ""; }  // elsewhere: global
            llMessageLinked(LINK_THIS, 9118, llList2Json(JSON_OBJECT, ["type", "feed", "event", "landmark",
                "nm", gLmName, "p", (string)v, "region", r]), NULL_KEY);
            lmNext();
            return;
        }
        if (q != gNcReq) return;
        if (data == EOF) { ncSend(TRUE);  ncNext();  return; }
        if (llStringLength(gNcBuf) + llStringLength(data) > 1800) ncSend(FALSE);
        gNcBuf += data + "\n";
        gNcReq = llGetNotecardLine(gNcName, ++gNcLine);
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9113) { hello(str);  return; }
        if (num != 9110) return;
        integer i;  string a = llJsonGetValue(str, [0]);
        while (a != JSON_INVALID && i < 8) {
            string w = llJsonGetValue(a, ["do"]);
            if (w == "card_saved" || w == "feed_saved") saved(a);
            a = llJsonGetValue(str, [++i]);
        }
    }
}
