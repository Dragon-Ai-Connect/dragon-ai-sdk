// Dragon Effects - part of the Dragon Library for a Dragon AI Connect agent. Put it next to dragon_ai_connect.lsl.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// The Library is a set of small scripts, one per kind of ability, each with its own 64 KB: add only the ones
// you want. No logic and no secrets: the server decides, this script puts on a show. Guide: https://dragonaiconnect.com/docs/runtime/library
//
//  Hands: particles (the recipe comes from the server), play_sound, loop_sound, play_animation (animesh),
//  set_look (colour and glow), spin.
//  Standing look: the agent's profile can give it a particle effect it always shows (a Plumey's plume). Any other
//  effect replaces it for a moment, then it comes back. It's kept in linkset data ("dac_look"), so it shows from
//  the moment the object is rezzed, even before it's linked or while it's offline.
//  9110 <- API actions; 9112 hello -> API; 9113 <- API; 9114 <- settings (the look)

string RELEASE = "1.1.0";   // the scripts' release: https://dragonaiconnect.com/releases

integer gFxUntil;
integer gFx;              // a temporary effect is playing (the look waits)
string  gLook;            // the standing look: {"rules", "palette", "every", "glow"}; "" = none
list    gPalette;  float gEvery;  integer gPal;

hello(string why)
{
    string m = "dragon-effects, " + (string)(llGetFreeMemory() / 1024) + " KB free";
    if (why == "status") { llOwnerSay(m); return; }
    llMessageLinked(LINK_THIS, 9112, m, NULL_KEY);
}

list build(string rules, integer recolor)
{
    // [rule, type, value, ...], type i (integer), f (float), v (vector), k (key: who the effect flies to).
    // recolor: the look's palette sets the start and end colours (it moves through them).
    list r = llJson2List(rules);  list p;  integer i;
    integer n = llGetListLength(gPalette);
    vector c1 = (vector)llList2String(gPalette, gPal % (n + (n == 0)));
    vector c2 = (vector)llList2String(gPalette, (gPal + 1) % (n + (n == 0)));
    for (i = 0; i + 2 < llGetListLength(r); i += 3) {
        integer rule = llList2Integer(r, i);
        string t = llList2String(r, i + 1);  string v = llList2String(r, i + 2);
        p += rule;
        if (recolor && n > 1 && rule == PSYS_PART_START_COLOR) p += c1;
        else if (recolor && n > 1 && rule == PSYS_PART_END_COLOR) p += c2;
        else if (t == "i") p += (integer)v;  else if (t == "f") p += (float)v;
        else if (t == "k") p += (key)v;  else p += (vector)v;
    }
    return p;
}

show()   // back to the standing look (or nothing), and its colour shifting
{
    gFx = FALSE;  gFxUntil = 0;
    if (gLook == "") { llParticleSystem([]);  llSetTimerEvent(0);  return; }
    llParticleSystem(build(llJsonGetValue(gLook, ["rules"]), TRUE));
    if (llGetListLength(gPalette) > 1) llSetTimerEvent(gEvery);
    else llSetTimerEvent(0);
}

look(string l)   // a new standing look from the settings (or the one kept in the object)
{
    if (l == JSON_INVALID || l == JSON_NULL) l = "";
    gLook = l;  gPalette = [];  gEvery = 2.5;  gPal = 0;
    if (l != "") {
        gPalette = llJson2List(llJsonGetValue(l, ["palette"]));
        float e = (float)llJsonGetValue(l, ["every"]);
        if (e >= 1.0) gEvery = e;
        float g = (float)llJsonGetValue(l, ["glow"]);
        if (g > 0) llSetLinkPrimitiveParamsFast(LINK_THIS, [PRIM_GLOW, ALL_SIDES, g]);
    }
    if (llLinksetDataRead("dac_look") != l) llLinksetDataWrite("dac_look", l);   // shown on rez, even offline
    if (!gFx) show();
}

particles(string rules, integer secs)   // a temporary effect: it replaces the look, which comes back after
{
    gFx = TRUE;
    llParticleSystem(build(rules, FALSE));
    if (secs <= 0) { gFxUntil = 0; llSetTimerEvent(0); return; }   // 0 = until someone says stop
    gFxUntil = llGetUnixTime() + secs;
    llSetTimerEvent(1.0);
}

string where(key t)   // "Blake is 23 m north-east of me, 2 m up", worked out right now
{
    vector d = llList2Vector(llGetObjectDetails(t, [OBJECT_POS]), 0);
    if (d == ZERO_VECTOR) return "";
    d -= llGetPos();
    float flat = llVecMag(<d.x, d.y, 0>);
    list dirs = ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"];
    integer i = (integer)llRound(llAtan2(d.y, d.x) / (PI / 4));
    if (i < 0) i += 8;
    string s = llKey2Name(t) + " is " + (string)llRound(flat) + " m " + llList2String(dirs, i % 8) + " of me";
    if (d.z > 2) s += ", " + (string)llRound(d.z) + " m up";
    else if (d.z < -2) s += ", " + (string)llRound(-d.z) + " m down";
    if (flat < 1.5) s = llKey2Name(t) + " is right here";
    return s + ".";
}

perform(string a)
{
    string w = llJsonGetValue(a, ["do"]);
    if (w == "point") {   // a particle pointer: a beam to someone or something, and where it is
        key t = (key)llJsonGetValue(a, ["t"]);
        string s = where(t);
        key who = (key)llJsonGetValue(a, ["who"]);
        if (s == "") { if (who) llRegionSayTo(who, 0, "I can't find that in this region."); return; }
        particles(llJsonGetValue(a, ["rules"]), (integer)llJsonGetValue(a, ["seconds"]));
        if (who) {
            if (llJsonGetValue(a, ["quiet"]) != "1") llRegionSayTo(who, 0, s + " Follow the beam.");
        }
        return;
    }
    if (w == "particles") {
        if (llJsonGetValue(a, ["effect"]) == "stop") show();          // stop: back to the standing look
        else particles(llJsonGetValue(a, ["rules"]), (integer)llJsonGetValue(a, ["seconds"]));
    }
    else if (w == "play_sound") {
        string s = llJsonGetValue(a, ["sound"]);
        integer ok = (llGetInventoryType(s) == INVENTORY_SOUND);     // a name inside, or a library key
        if ((key)s) ok = TRUE;
        if (ok) llPlaySound(s, 1.0);
    }
    else if (w == "loop_sound") {
        string s = llJsonGetValue(a, ["sound"]);
        if (s == "" || s == JSON_INVALID) llStopSound();
        else {
            integer ok = (llGetInventoryType(s) == INVENTORY_SOUND);
            if ((key)s) ok = TRUE;
            if (ok) llLoopSound(s, 1.0);
        }
    }
    else if (w == "play_animation") {
        string an = llJsonGetValue(a, ["anim"]);
        if (llGetInventoryType(an) != INVENTORY_ANIMATION) return;
        list p = llGetObjectAnimationNames();  integer i;
        for (i = 0; i < llGetListLength(p); ++i) llStopObjectAnimation(llList2String(p, i));
        llStartObjectAnimation(an);
    }
    else if (w == "set_look") {
        vector c = <1.0, 1.0, 1.0>;  float g;
        if (llJsonGetValue(a, ["color"]) != "normal") {
            c = <(float)llJsonGetValue(a, ["color", 0]), (float)llJsonGetValue(a, ["color", 1]), (float)llJsonGetValue(a, ["color", 2])>;
            g = (float)llJsonGetValue(a, ["glow"]);
        }
        llSetLinkPrimitiveParamsFast(LINK_THIS, [PRIM_COLOR, ALL_SIDES, c, 1.0, PRIM_GLOW, ALL_SIDES, g]);
    }
    else if (w == "spin") {
        if (llJsonGetValue(a, ["on"]) == JSON_TRUE) llTargetOmega(<0.0, 0.0, 1.0>, 0.5, 1.0);
        else llTargetOmega(ZERO_VECTOR, 0.0, 0.0);
    }
}

default
{
    state_entry() { hello("");  look(llLinksetDataRead("dac_look")); }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) { if (c & CHANGED_OWNER) llResetScript(); }
    timer()
    {
        if (gFx) { if (gFxUntil && llGetUnixTime() >= gFxUntil) show(); }   // the effect is over: the look returns
        else { ++gPal;  show(); }                                          // the look moves to its next colours
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9113) { hello(str); return; }
        if (num == 9114) {                     // settings: the standing look (null = none)
            string l = llJsonGetValue(str, ["look"]);
            if (l != JSON_INVALID && l != gLook && !(l == JSON_NULL && gLook == "")) look(l);
            return;
        }
        if (num != 9110) return;
        integer i;  string a = llJsonGetValue(str, [0]);
        while (a != JSON_INVALID && i < 8) { perform(a); a = llJsonGetValue(str, [++i]); }
    }
}
