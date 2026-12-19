// Dragon Heart menu (dragon_heart_menu.lsl) - the settings menu, the sign and teams, next to Dragon Heart.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// Split from dragon_heart.lsl (Dec 7, 2026): one script had run out of memory. Dragon Heart keeps linking, the first
// setup and updates (a prim with only Dragon Heart still links and gets its box, which brings this script too: every
// script whose name starts with dragon_heart goes to every agent).
//
//  * /88 settings: Status (every script's free memory), Re-link, New device, Updates, Features.
//  * /88 features: the features menu (the server draws it, through the dialog part).
//  * The sign: the owner's own text, a work status with moving dots, "..." while the agent thinks.
//  * Teams: the manager rezzes copies of itself ("rez_team": a copy of itself in its contents, as Take Copy names it),
//    one per open seat, in a grid in front of its owner (or of itself, if the owner isn't near): a cluster per role.
//
//  Link messages: 9142 -> all: print your status; 9143 <- main: thinking 1/0; 9110 <- actions (menu, status,
//  rez_team, die); 9114 <- settings (Auto/Hold, Restore asked); 9115 <- open the menu; 9104 -> Heart: link again;
//  9105 -> Heart: become a new agent; 9145 -> Heart: "op|mode" to the server; 9146 <- Heart: show the sign.

string RELEASE  = "1.6.14";    // the scripts' release: https://dragonaiconnect.com/releases

integer gMenu;  integer gMenuL;  string gMenuKind;  integer gCmdL;
integer gThinking;  integer gStatusOn;  integer gStatusUntil;
string  gPhase;  string gPhaseRest;  integer gDots;

integer linked() { return llLinksetDataRead("slm_linked") == "1"; }

ask(string op, string mode) { llMessageLinked(LINK_THIS, 9145, op + "|" + mode, NULL_KEY); }   // Dragon Heart sends it

dialog(string kind, string text, list buttons)
{
    if (gMenuL) llListenRemove(gMenuL);
    gMenu = -4000000 - (integer)llFrand(1000000000.0);
    gMenuL = llListen(gMenu, "", llGetOwner(), "");
    gMenuKind = kind;
    llDialog(llGetOwner(), text, buttons, gMenu);
}

rezTeam(string groups, string item)   // copies of me in front of me: a cluster per role, rows of up to 5
{
    if (llGetInventoryType(item) != INVENTORY_OBJECT) {      // or the copy the update box gave, by its tag (1.6.14)
        string pr = llToLower(llLinksetDataRead("dac_product"));
        integer t = llGetInventoryNumber(INVENTORY_OBJECT);
        while (pr != "" && t-- > 0) {
            string c = llGetInventoryName(INVENTORY_OBJECT, t);
            if (llSubStringIndex(llGetInventoryDesc(c), "dac:skin=" + pr + ";") == 0) { item = c;  t = 0; }
        }
    }
    if (llGetInventoryType(item) != INVENTORY_OBJECT) {      // or a copy the update box gave ("Plumey" for "Plumey 1.0")
        string w = llToLower(llList2String(llParseString2List(item, [" ", "_", "."], []), 0));
        integer k = llGetInventoryNumber(INVENTORY_OBJECT);
        while (k-- > 0) {
            string o = llGetInventoryName(INVENTORY_OBJECT, k);
            if (w != "" && llToLower(llList2String(llParseString2List(o, [" ", "_", "."], []), 0)) == w) { item = o;  k = 0; }
        }
    }
    if (llGetInventoryType(item) != INVENTORY_OBJECT) {
        llOwnerSay("To rez new teammates I need a copy of myself in my contents, taken after my latest update: right-click me > "
            + "Take Copy, then drag that copy ('" + item + "' in your inventory) into my contents (Edit > Contents). Then ask me again.");
        return;
    }
    vector base = llGetPos();  rotation r = llGetRot();  rotation face = llGetRot();  float d = 2.0;
    list o = llGetObjectDetails(llGetOwner(), [OBJECT_POS, OBJECT_ROT]);     // in front of the owner, if near
    if (llGetListLength(o) == 2 && llVecDist(llList2Vector(o, 0), base) < 8.0) {
        vector me = base;
        base = llList2Vector(o, 0);  base.z = me.z;                          // at my height
        vector f = llRot2Fwd(llList2Rot(o, 1));  f.z = 0.0;                    // the way they face, level
        r = llRotBetween(<1.0, 0.0, 0.0>, llVecNorm(f));  d = 3.0;
        face = llEuler2Rot(<0.0, 0.0, PI>) * r;                               // turned to face the owner
    }
    vector fwd = llRot2Fwd(r);  vector left = llRot2Left(r);
    integer made;  integer g;
    string grp = llJsonGetValue(groups, [0]);
    while (grp != JSON_INVALID && made < 10) {
        integer sp = (integer)llJsonGetValue(grp, [0]);
        integer n = (integer)llJsonGetValue(grp, [1]);
        integer j;
        for (j = 0; j < n && made < 10; ++j) {
            integer row = j / 5;  integer cols = n - row * 5;
            if (cols > 5) cols = 5;
            vector at = base + fwd * (d + row * 1.0) + left * (((float)(j % 5) - (cols - 1) / 2.0) * 1.0);
            if (llVecDist(at, llGetPos()) < 9.5) { llRezObject(item, at, ZERO_VECTOR, face, sp);  ++made; }
        }
        d += ((n - 1) / 5 + 1) * 1.0 + 1.0;            // the next role's cluster, a gap behind this one
        grp = llJsonGetValue(groups, [++g]);
    }
}

// ---------------- the sign ----------------

own_sign()
{
    string s = llLinksetDataRead("slm_sign");
    vector c = (vector)llLinksetDataRead("slm_sign_color");      // a team role's colour; white otherwise
    if (c == ZERO_VECTOR) c = <1.0, 1.0, 1.0>;
    if (s == "") llSetText(" ", ZERO_VECTOR, 0.0);
    else llSetText(s, c, 1.0);
}

status(string t)   // a work status on the sign; "" puts the owner's sign back
{
    if (t != "" && t != JSON_INVALID) {
        gStatusOn = TRUE;
        gStatusUntil = llGetUnixTime() + 600;
        integer nl = llSubStringIndex(t, "\n");
        string first = t;  gPhaseRest = "";
        if (nl >= 0) { first = llGetSubString(t, 0, nl - 1);  gPhaseRest = llGetSubString(t, nl, -1); }
        if (llGetSubString(first, -3, -1) == "...") {
            gPhase = llGetSubString(first, 0, -4);  gDots = 3;
            llSensorRepeat("dragon-no-such-avatar", NULL_KEY, AGENT, 0.1, 0.1, 0.6);
        }
        else { gPhase = "";  llSensorRemove(); }
        llSetText(t, <1.0, 0.8, 0.35>, 1.0);
        return;
    }
    gPhase = "";  llSensorRemove();
    gStatusOn = FALSE;
    if (gThinking) llSetText("...", <0.4, 0.9, 0.85>, 1.0);
    else own_sign();
}

thinking(integer on)
{
    gThinking = on;
    if (gStatusOn) return;
    if (on) llSetText("...", <0.4, 0.9, 0.85>, 1.0);
    else own_sign();
}

// ---------------- menus ----------------

features()   // the features menu is the server's: ask for it as the owner's answer (main sends it, the dialog part shows it)
{
    if (!linked()) { llOwnerSay("Link me first.");  return; }
    llMessageLinked(LINK_THIS, 9119, llList2Json(JSON_OBJECT, ["prompt", "features", "speaker", llGetOwner(),
        "speaker_name", llKey2Name(llGetOwner())]), NULL_KEY);
}

menu()
{
    string v = llLinksetDataRead("slm_release");
    if (v == "") v = RELEASE;
    string m = "online";
    if (!linked()) m = "not linked";
    dialog("settings", "Dragon AI Connect " + v + ": " + m + "\n\nRe-link: link again (keeps name, personality, memory)."
        + "\nUpdates: check for a new version, restore (repair) me, or choose how I'm updated."
        + "\nNew device: make this object its own agent (use on copies).\nFeatures: a tour of what I can do.",
        ["Features", "Cancel", "Status", "Re-link", "New device", "Updates"]);
}

updates()
{
    string m = "Auto: any Dragon Library Package rezzed in my region updates me.";
    if (llLinksetDataRead("slm_update_mode") == "hold") m = "Hold: Dragon Library Packages skip me until you choose Auto.";
    string v = llLinksetDataRead("slm_release");
    if (v == "") v = RELEASE;
    dialog("updates", "Updates · Dragon AI Connect " + v + "\n\n" + m
        + "\n\nCheck now: get the newest version if there is one.\nRestore: a repair kit that reloads all my scripts "
        + "and parts (I keep my name, memory and settings).", ["Check now", "Restore", "Back", "Auto", "Hold"]);
}

init()
{
    if (llSubStringIndex(llGetObjectName(), "Dragon AI Update") == 0 || llSubStringIndex(llGetObjectName(), "Dragon Library Package") == 0) {   // cargo in the box (renamed in 1.6.14)
        llSetScriptState(llGetScriptName(), FALSE);        // cargo in an update box
        return;
    }
    if (llGetInventoryType("dragon_menu") == INVENTORY_SCRIPT) llRemoveInventory("dragon_menu");   // my old name (Dec 10)
    if (gCmdL) llListenRemove(gCmdL);
    gCmdL = llListen(88, "", llGetOwner(), "");
    gThinking = FALSE;  gStatusOn = FALSE;  gPhase = "";  llSensorRemove();
    own_sign();
    llSetTimerEvent(30.0);
}

default
{
    state_entry() { init(); }
    on_rez(integer p) { init(); }
    changed(integer c) { if (c & CHANGED_OWNER) init(); }

    no_sensor()   // the moving dots of a working phase (the sensor never finds anyone: it's just a fast tick)
    {
        if (!gStatusOn || gPhase == "") { llSensorRemove();  return; }
        gDots = (gDots + 1) % 4;
        llSetText(gPhase + llList2String(["", ".", "..", "..."], gDots) + gPhaseRest, <1.0, 0.8, 0.35>, 1.0);
    }

    timer() { if (gStatusOn && llGetUnixTime() > gStatusUntil) status(""); }

    listen(integer ch, string name, key id, string msg)
    {
        if (ch == 88) {
            msg = llToLower(llStringTrim(msg, STRING_TRIM));
            if (msg == "settings") menu();
            else if (msg == "features") features();
            return;
        }
        if (ch != gMenu) return;
        llListenRemove(gMenuL);  gMenuL = 0;
        if (gMenuKind == "settings") {
            if (msg == "Status") {
                llOwnerSay("Dragon Heart menu " + RELEASE + ": " + (string)(llGetFreeMemory() / 1024) + " KB free.");
                llMessageLinked(LINK_THIS, 9142, "status", NULL_KEY);     // Dragon Heart, then the main script and its parts
            }
            else if (msg == "Re-link") llMessageLinked(LINK_THIS, 9104, "", NULL_KEY);
            else if (msg == "New device") llMessageLinked(LINK_THIS, 9105, "", NULL_KEY);
            else if (msg == "Updates") updates();
            else if (msg == "Features") features();
        }
        else if (gMenuKind == "updates") {
            if (msg == "Check now") ask("check", "");
            else if (msg == "Restore") ask("restore", "");
            else if (msg == "Auto" || msg == "Hold") ask("mode", llToLower(msg));
            else if (msg == "Back") menu();
        }
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9143) thinking(str == "1");
        else if (num == 9146) own_sign();
        else if (num == 9115) menu();
        else if (num == 9110) {                                // actions: the ones that are mine
            if (llSubStringIndex(str, "\"menu\"") < 0 && llSubStringIndex(str, "\"status\"") < 0
                && llSubStringIndex(str, "\"rez_team\"") < 0 && llSubStringIndex(str, "\"die\"") < 0) return;   // a build batch etc.
            integer i;  string a = llJsonGetValue(str, [0]);
            while (a != JSON_INVALID && i < 8) {
                string w = llJsonGetValue(a, ["do"]);
                if (w == "menu") menu();
                else if (w == "status") status(llJsonGetValue(a, ["text"]));
                else if (w == "rez_team") rezTeam(llJsonGetValue(a, ["groups"]), llJsonGetValue(a, ["item"]));
                else if (w == "die") llDie();   // removed by the owner: gone for good
                a = llJsonGetValue(str, [++i]);
            }
        }
        else if (num == 9114) {                                // settings: Auto/Hold, and Restore asked (Dragon Heart reads them)
            string um = llJsonGetValue(str, ["update_mode"]);
            if ((um == "auto" || um == "hold") && um != llLinksetDataRead("slm_update_mode")) llLinksetDataWrite("slm_update_mode", um);
            if (llJsonGetValue(str, ["repair"]) == JSON_TRUE) llLinksetDataWrite("slm_repair", "1");
        }
    }
}
