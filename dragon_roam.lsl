// Dragon Roam - part of the Dragon Library for a Dragon AI Connect agent (Mind plan and up).
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// Put it next to dragon_ai_connect.lsl and dragon_motion.lsl. The Library is a set of small scripts, one per kind
// of ability, each with its own 64 KB. No logic and no secrets: the server decides. Guide: https://dragonaiconnect.com/docs/runtime/library
//
//  Roam's planner: Dragon Motion does the moving and asks this script where to go next.
//  9120 <- Motion  the roam action (JSON: area, r, p, z, pts, order, feet, ground, zone, room, box, save): set up
//                  and answer with the first spot; "next" / "again" (a patrol: the same stop; it was in the way)
//  9121 -> Motion  the next spot (a vector; where it is now = nowhere clear just now), or "done" (go out: it's out)
//  "out": "1" = go out of the room or building through its doorway, leg by leg, then stop
//  Spots: a patrol's stops (in order or at random; "walk": "1" = a route walked while it recorded: it keeps to it,
//  starts at its nearest point, walks back the way it came if it isn't a closed loop, and reaches a random point
//  along the route, never across), or a random spot in the area (parcel / region / radius) with a
//  clear way there: rays along the middle and both sides; never off land that won't let it in. A straight line
//  rarely leads out of a room, so now and then (and whenever no clear spot turns up) it heads the most open way,
//  up to 8 m: out of a room, that's the doorway. With no height given it follows the floor: before each leg a ray
//  down finds the floor there (a prim below knee height, or land) and it goes to floor + half its own height (+ the
//  gap it had at the start: a hovering agent keeps hovering).
//  Inside an outline: "zone" [region positions], "room": "1" (the walls around it now: 16 rays out, a doorway cut
//  back to its neighbours; with "save": a name -> 9118 {"type":"motion","event":"mapped","id","pts","region"} so
//  the server keeps the map), "box": an object's key (its footprint).
//  9110 <- API   {"do":"mark","who","id"}: where that person stands and faces (a place being saved) ->
//                9118 {"type":"motion","event":"mark","id","p","r" (degrees),"region"}
//  9110 <- API   {"do":"trace","who","id","on":"1"}: note where that person walks (a point every 2.5 m, up to 60,
//                30 minutes at most), with a Done button for them (a dialog reaches them anywhere in the
//                region); Done or "on":"0" ends it -> 9118 {"type":"motion","event":"route","id","pts","region"}
//  9112 hello; 9113 <- API "announce yourself" / "status"

string RELEASE = "1.6.10";   // the scripts' release: https://dragonaiconnect.com/releases

string  gArea;  vector gC;  float gR;  float gZ;  key gParcel;  float gHalf;  float gHalfZ;
integer gFloor;  float gGap;
integer gOut;  integer gEsc;   // go out: leave the room through its doorway; how many look-around rays found open space   // follow the floor (no height given), keeping the gap it had above it at the start
list    gPts;  integer gIdx;  integer gRandom;  integer gGround;  integer gFeet;
integer gWalk;  integer gDir = 1;  integer gTo = -1;   // a walked route: along it (back the way it came; to a random point)
list    gZone;  vector gLo;  vector gHi;          // the outline it stays inside, and the box around it
key     gRecWho;  string gRecId;  list gRec;  integer gRecUntil;  integer gRecL;   // a route being recorded

hello() { llMessageLinked(LINK_THIS, 9118, "{\"type\":\"hello\",\"part\":\"roam\"}", NULL_KEY); }

key me_() { return llList2Key(llGetObjectDetails(llGetKey(), [OBJECT_ROOT]), 0); }

integer mayGo(vector p)   // a place it can really be: inside the region, on land that lets objects in, build and run
{
    if (p.x < 2 || p.x > 254 || p.y < 2 || p.y > 254 || p.z > 4000) return FALSE;
    list d = llGetParcelDetails(p, [PARCEL_DETAILS_OWNER, PARCEL_DETAILS_GROUP]);
    if (llList2Key(d, 0) == llGetOwner()) return TRUE;
    integer f = llGetParcelFlags(p);
    integer group = llList2Key(d, 1) == llList2Key(llGetObjectDetails(llGetKey(), [OBJECT_GROUP]), 0);
    integer entry = (f & PARCEL_FLAG_ALLOW_ALL_OBJECT_ENTRY) != 0;
    integer build = (f & PARCEL_FLAG_ALLOW_CREATE_OBJECTS) != 0;
    integer scripts = (f & PARCEL_FLAG_ALLOW_SCRIPTS) != 0;
    if (group) {
        if (f & PARCEL_FLAG_ALLOW_GROUP_OBJECT_ENTRY) entry = TRUE;
        if (f & PARCEL_FLAG_ALLOW_CREATE_GROUP_OBJECTS) build = TRUE;
        if (f & PARCEL_FLAG_ALLOW_GROUP_SCRIPTS) scripts = TRUE;
    }
    if (!entry || !build || !scripts) return FALSE;
    if (llGetParcelPrimCount(p, PARCEL_COUNT_TOTAL, FALSE) >= llGetParcelMaxPrims(p, FALSE)) return FALSE;   // full
    return TRUE;
}

integer clear(vector a, vector b, float w)   // nothing solid between a and b (the middle, and w out to each side)
{
    vector side = llVecNorm(<b.y - a.y, a.x - b.x, 0>) * w;
    vector run = llVecNorm(b - a) * gHalf;                          // and room for my own size at the end
    integer k;
    for (k = -1; k <= 1; ++k) {
        list h = llCastRay(a + side * (float)k, b + run + side * (float)k, [RC_REJECT_TYPES, RC_REJECT_AGENTS,
            RC_DATA_FLAGS, RC_GET_ROOT_KEY, RC_MAX_HITS, 3]);
        integer n = llList2Integer(h, -1);
        integer i;
        for (i = 0; i < n; ++i) if (llList2Key(h, i * 2) != me_()) return FALSE;    // not me: in the way
    }
    return TRUE;
}

integer inZone(vector p)   // inside the outline (none = anywhere)
{
    integer n = llGetListLength(gZone);
    if (!n) return TRUE;
    integer i;  integer j = n - 1;  integer in;
    for (i = 0; i < n; ++i) {
        vector a = llList2Vector(gZone, i);  vector b = llList2Vector(gZone, j);
        if ((a.y > p.y) != (b.y > p.y)) {                 // (nested: LSL evaluates both sides of &&)
            if (p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) in = !in;
        }
        j = i;
    }
    return in;
}

integer roomy(vector c)   // all of me fits inside the outline there
{
    return inZone(c) && inZone(c + <gHalf, 0, 0>) && inZone(c - <gHalf, 0, 0>) && inZone(c + <0, gHalf, 0>)
        && inZone(c - <0, gHalf, 0>);
}

zone(list pts)   // the outline (region positions) and the box around it
{
    gZone = [];  gLo = <999, 999, 0>;  gHi = <-999, -999, 0>;
    integer i;
    for (i = 0; i < llGetListLength(pts); ++i) {
        vector v = llList2Vector(pts, i);
        if (llGetListEntryType(pts, i) == TYPE_STRING) v = (vector)llList2String(pts, i);
        gZone += v;
        if (v.x < gLo.x) gLo.x = v.x;
        if (v.y < gLo.y) gLo.y = v.y;
        if (v.x > gHi.x) gHi.x = v.x;
        if (v.y > gHi.y) gHi.y = v.y;
    }
    if (llGetListLength(gZone) < 3) gZone = [];
}

room(vector me)   // the walls around me: 16 rays out; an opening (a door) is cut back to its neighbours
{
    list d;  integer i;  integer open;
    for (i = 0; i < 16; ++i) {
        vector dir = <llCos(i * PI / 8), llSin(i * PI / 8), 0>;
        list h = llCastRay(me, me + dir * 40, [RC_REJECT_TYPES, RC_REJECT_AGENTS, RC_DATA_FLAGS,
            RC_GET_ROOT_KEY, RC_MAX_HITS, 4]);
        float r = 40;  integer k;
        for (k = llList2Integer(h, -1) - 1; k >= 0; --k)    // the nearest that isn't me
            if (llList2Key(h, k * 2) != me_()) r = llVecDist(me, llList2Vector(h, k * 2 + 1));
        if (r >= 40) ++open;
        d += r;
    }
    if (open > 5) { gZone = [];  llOwnerSay("I can't see walls around me here, so I'm roaming near here instead.");  return; }
    list pts;
    for (i = 0; i < 16; ++i) {
        float r = llList2Float(d, i);
        float m = (llList2Float(d, (i + 15) % 16) + llList2Float(d, (i + 1) % 16)) * 0.75;
        if (r > m) r = m;                                 // a doorway: not out through it
        r -= gHalf + 0.3;
        if (r < 0.2) r = 0.2;
        pts += me + <llCos(i * PI / 8), llSin(i * PI / 8), 0> * r;
    }
    zone(pts);
}

box(key k)   // an object's footprint (a house, a club), a little inside its edges
{
    list o = llGetObjectDetails(k, [OBJECT_POS, OBJECT_ROT]);
    if (o == []) { llOwnerSay("I can't find that object in this region.");  return; }
    list bb = llGetBoundingBox(k);
    vector a = llList2Vector(bb, 0) + <0.3, 0.3, 0>;  vector b = llList2Vector(bb, 1) - <0.3, 0.3, 0>;
    vector p = llList2Vector(o, 0);  rotation r = llList2Rot(o, 1);
    zone([p + <a.x, a.y, 0> * r, p + <b.x, a.y, 0> * r, p + <b.x, b.y, 0> * r, p + <a.x, b.y, 0> * r]);
}

setup(string a, vector me)   // a new roam
{
    gArea = llJsonGetValue(a, ["area"]);
    if (gArea != "region" && gArea != "radius") gArea = "parcel";
    gC = me;
    if (llJsonGetValue(a, ["p"]) != JSON_INVALID) gC = (vector)llJsonGetValue(a, ["p"]);
    gParcel = llList2Key(llGetParcelDetails(me, [PARCEL_DETAILS_ID]), 0);
    gR = (float)llJsonGetValue(a, ["r"]);
    if (gArea == "parcel") gR = llSqrt((float)llList2Integer(llGetParcelDetails(me, [PARCEL_DETAILS_AREA]), 0)) * 0.75;
    if (gR <= 0) gR = 10;
    list bb = llGetBoundingBox(llGetKey());
    vector size = llList2Vector(bb, 1) - llList2Vector(bb, 0);
    gHalf = size.x;  if (size.y > gHalf) gHalf = size.y;
    gHalf = gHalf / 2;  gHalfZ = size.z / 2;
    gFeet = llJsonGetValue(a, ["feet"]) == "1";
    gGround = llJsonGetValue(a, ["ground"]) == "1";
    gRandom = llJsonGetValue(a, ["order"]) == "random";
    gPts = [];  gIdx = -1;  gDir = 1;  gTo = -1;
    gWalk = llJsonGetValue(a, ["walk"]) == "1";
    gOut = llJsonGetValue(a, ["out"]) == "1";
    if (llJsonGetValue(a, ["pts"]) != JSON_INVALID) gPts = llJson2List(llJsonGetValue(a, ["pts"]));
    gZone = [];
    if (llJsonGetValue(a, ["zone"]) != JSON_INVALID) zone(llJson2List(llJsonGetValue(a, ["zone"])));
    if (llJsonGetValue(a, ["room"]) == "1") {
        room(me);
        if (gZone != [] && llJsonGetValue(a, ["save"]) != JSON_INVALID)    // mapped once: the server keeps it
            llMessageLinked(LINK_THIS, 9118, llList2Json(JSON_OBJECT, ["type", "motion", "event", "mapped",
                "id", llJsonGetValue(a, ["save"]), "pts", llList2Json(JSON_ARRAY, gZone),
                "region", llGetRegionName()]), NULL_KEY);
    }
    if (llJsonGetValue(a, ["box"]) != JSON_INVALID) box((key)llJsonGetValue(a, ["box"]));
    gZ = (float)llJsonGetValue(a, ["z"]);
    gFloor = gZ <= 0;  gGap = 0;
    if (gFloor) {                                                    // no height given: follow the floor
        gZ = me.z;
        gGap = 0;  gGap = me.z - gHalfZ - floor(me, me);             // how high I am above the floor now
        if (gGap < 0.1) gGap = 0;                                    // standing on it: stay on it
    }
    else if (gFeet) gZ += gHalfZ;
}

float floor(vector c, vector me)   // the floor's height there: the first thing below knee height (a prim, or land)
{
    float knee = me.z - gHalfZ - gGap + 0.5;            // my feet's floor where I am now, plus a step
    list h = llCastRay(<c.x, c.y, knee>, <c.x, c.y, knee - 30>, [RC_REJECT_TYPES, RC_REJECT_AGENTS,
        RC_DATA_FLAGS, RC_GET_ROOT_KEY, RC_MAX_HITS, 3]);
    integer k;
    for (k = 0; k < llList2Integer(h, -1); ++k)
        if (llList2Key(h, k * 2) != me_()) { vector p = llList2Vector(h, k * 2 + 1);  return p.z; }
    return llGround(c - me);
}

vector at(vector c, vector me)   // a spot at the roam's height (or on the ground), never below it
{
    c.z = gZ;
    if (gFloor) c.z = floor(c, me) + gHalfZ + gGap;     // on the floor there (or hovering as high above it)
    if (gGround) c.z = llGround(c - me) + gHalfZ;
    if (c.z < llGround(c - me) + 0.3) c.z = llGround(c - me) + 0.3;
    return c;
}

integer ok(vector c, vector me)   // a spot it may go to, with a clear way there
{
    return llVecDist(c, me) > 1.0 && roomy(c) && roomy((c + me) / 2) && mayGo(c)
        && (gArea != "parcel" || llList2Key(llGetParcelDetails(c, [PARCEL_DETAILS_ID]), 0) == gParcel)
        && (gArea != "radius" || llVecDist(<c.x, c.y, 0>, <gC.x, gC.y, 0>) <= gR)
        && clear(me, c, gHalf);
}

vector open(vector me)   // towards the most open way (out of a room: its doorway), up to 8 m
{
    vector to = me;  float best;  integer i;  gEsc = 0;
    for (i = 0; i < 24; ++i) {
        float a = (i + llFrand(1.0)) * PI / 12;
        vector dir = <llCos(a), llSin(a), 0>;
        list h = llCastRay(me, me + dir * 20, [RC_REJECT_TYPES, RC_REJECT_AGENTS | RC_REJECT_LAND, RC_DATA_FLAGS,
            RC_GET_ROOT_KEY, RC_MAX_HITS, 4]);
        float r = 20;  integer k;
        for (k = llList2Integer(h, -1) - 1; k >= 0; --k)
            if (llList2Key(h, k * 2) != me_()) r = llVecDist(me, llList2Vector(h, k * 2 + 1));
        if (r >= 20) ++gEsc;
        r -= gHalf + 0.5;
        if (r > 8) r = 8;
        float score = r + llFrand(2.0);
        if (r > 1.5 && score > best) {
            vector c = at(me + dir * r, me);
            if (llVecDist(c, me) > 1.0 && mayGo(c) && clear(me, c, gHalf * 0.4)       // (a doorway: a narrower check)
                && (gArea != "parcel" || llList2Key(llGetParcelDetails(c, [PARCEL_DETAILS_ID]), 0) == gParcel)
                && (gArea != "radius" || llVecDist(<c.x, c.y, 0>, <gC.x, gC.y, 0>) <= gR)
                && roomy(c) && roomy((c + me) / 2)) { best = score;  to = c; }
        }
    }
    return to;
}

vector goal(vector me, integer again)   // the next stop of a patrol, or a random spot with a clear way there
{
    integer i;
    integer n = llGetListLength(gPts);
    if (n) {
        if (again && gIdx >= 0) { }                                    // the same stop: it was in the way
        else if (gWalk && gIdx < 0) {                                  // a walked route: start at its nearest point
            float near = 9999;
            for (i = 0; i < n; ++i)
                if (llVecDist(me, (vector)llList2String(gPts, i)) < near) { near = llVecDist(me, (vector)llList2String(gPts, i));  gIdx = i; }
        }
        else if (gWalk && gRandom && n > 1) {                          // to a random point, along the route
            if (gTo < 0 || gTo == gIdx) { gTo = gIdx;  while (gTo == gIdx) gTo = (integer)llFrand(n); }
            if (gTo > gIdx) ++gIdx; else --gIdx;
        }
        else if (gWalk && llVecDist((vector)llList2String(gPts, 0), (vector)llList2String(gPts, -1)) > 5) {
            if (gIdx + gDir >= n || gIdx + gDir < 0) gDir = -gDir;    // not a closed loop: back the way it came
            gIdx += gDir;
        }
        else if (gRandom && n > 1) { i = gIdx;  while (i == gIdx) i = (integer)llFrand(n);  gIdx = i; }
        else gIdx = (gIdx + 1) % n;
        vector s = (vector)llList2String(gPts, gIdx);
        if (gFeet) s.z += gHalfZ;
        if (gGround) s.z = llGround(s - me) + gHalfZ;
        return s;
    }
    if (gOut) {                                         // going out: the most open way, until it's outside
        vector o = open(me);
        if (gEsc >= 12) return <0, 0, -1>;              // more than half the way round is open: outside
        if (o == me) return <0, 0, -2>;                 // no way out (a closed door?)
        return o;
    }
    if (gZone == [] && llFrand(1.0) < 0.35) {           // now and then: the most open way (out through doors)
        vector o = open(me);
        if (o != me) return o;
    }
    for (i = 0; i < 20; ++i) {
        vector c = <2 + llFrand(252.0), 2 + llFrand(252.0), 0>;
        if (gZone != []) c = gLo + <llFrand(gHi.x - gLo.x), llFrand(gHi.y - gLo.y), 0>;
        else if (gArea != "region") {
            float a = llFrand(TWO_PI);  float d = llFrand(gR);
            c = gC + <d * llCos(a), d * llSin(a), 0>;
        }
        c = at(c, me);
        if (ok(c, me)) return c;
    }
    return open(me);                                    // nothing clear in a straight line: the most open way
}

mark(string a)   // where someone stands and which way they face: a place being saved
{
    list d = llGetObjectDetails((key)llJsonGetValue(a, ["who"]), [OBJECT_POS, OBJECT_ROT]);
    string p = "";  float deg;
    if (llGetListLength(d) == 2) {
        p = (string)llList2Vector(d, 0);
        vector e = llRot2Euler(llList2Rot(d, 1));
        deg = e.z * RAD_TO_DEG;
    }
    llMessageLinked(LINK_THIS, 9118, llList2Json(JSON_OBJECT, ["type", "motion", "event", "mark",
        "id", llJsonGetValue(a, ["id"]), "p", p, "r", deg, "region", llGetRegionName()]), NULL_KEY);
}

sample()   // a route being recorded: where they are now, if they've moved on
{
    list d = llGetObjectDetails(gRecWho, [OBJECT_POS]);
    if (d != []) {
        vector p = llList2Vector(d, 0);
        if (gRec == [] || llVecDist(p, (vector)llList2String(gRec, -1)) > 2.5)
            gRec += "<" + (string)((integer)(p.x * 10) / 10.0) + "," + (string)((integer)(p.y * 10) / 10.0) + ","
                + (string)((integer)(p.z * 10) / 10.0) + ">";
    }
    if (llGetListLength(gRec) >= 60 || llGetUnixTime() > gRecUntil) traced();
}

traced()   // the route is done: send it
{
    llSetTimerEvent(0);  llListenRemove(gRecL);
    if (gRecWho == NULL_KEY) return;
    llMessageLinked(LINK_THIS, 9118, llList2Json(JSON_OBJECT, ["type", "motion", "event", "route", "id", gRecId,
        "pts", llList2Json(JSON_ARRAY, gRec), "region", llGetRegionName()]), NULL_KEY);
    gRecWho = NULL_KEY;  gRec = [];
}

default
{
    state_entry() { hello(); }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) { if (c & CHANGED_OWNER) llResetScript(); }
    timer() { if (gRecWho != NULL_KEY) sample(); }
    listen(integer ch, string n, key id, string m) { if (m == "Done") { sample();  traced(); } }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9120) {
            vector me = llGetRootPosition();
            if (llGetSubString(str, 0, 0) == "{") { setup(str, me);  str = "next"; }
            vector g = goal(me, str == "again");
            if (g.z == -2) llOwnerSay("I can't see a way out of here: the door may be closed.");
            if (g.z < 0) { gOut = FALSE;  llMessageLinked(LINK_THIS, 9121, "done", NULL_KEY); }   // out (or no way)
            else llMessageLinked(LINK_THIS, 9121, (string)g, NULL_KEY);
            return;
        }
        if (num == 9113) {
            if (str == "status") llOwnerSay("dragon-roam, " + (string)(llGetFreeMemory() / 1024) + " KB free");
            else hello();
            return;
        }
        if (num != 9110) return;
        integer i;  string a = llJsonGetValue(str, [0]);
        while (a != JSON_INVALID && i < 8) {
            string w = llJsonGetValue(a, ["do"]);
            if (w == "mark") mark(a);
            else if (w == "trace") {
                if (llJsonGetValue(a, ["on"]) != "1") traced();
                else {
                    gRecWho = (key)llJsonGetValue(a, ["who"]);  gRecId = llJsonGetValue(a, ["id"]);
                    gRec = [];  gRecUntil = llGetUnixTime() + 1800;
                    llSetTimerEvent(1.0);
                    integer ch = -100000 - (integer)llFrand(1000000.0);
                    llListenRemove(gRecL);  gRecL = llListen(ch, "", gRecWho, "Done");
                    llDialog(gRecWho, "Recording the route '" + gRecId + "'. Walk it now; press Done when you've "
                        + "finished (I note a point every few metres).", ["Done"], ch);
                    sample();
                }
            }
            a = llJsonGetValue(str, [++i]);
        }
    }
}
