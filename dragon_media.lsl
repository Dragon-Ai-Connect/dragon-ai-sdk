// Dragon Media - part of the Dragon Library for a Dragon AI Connect agent: the AI DJ. Put it next to dragon_ai_connect.lsl.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// Guide: https://dragonaiconnect.com/docs/runtime/library
//
//  Video: the agent's own screen (a Dragon Block it builds; the server talks to it), or a screen linked to the agent,
//    a prim named "Dragon Screen" (a flattened box works). The player page is
//    put on one face of it as shared media: the top face, or the face number written in the screen's description.
//    People hear it with media turned on in their viewer.
//  Land-wide: the same player as the land's media (About Land > Media), shown on the screen's face (given the
//    standard media texture) and heard all over the parcel. Like the radio, only for land the agent's owner owns.
//  Radio: the parcel's music stream. Second Life only lets an object owned by the land's owner change it (on
//    group land: an object deeded to the group).
//
//  9110 <- API   {"do":"media","op":"screen"|"screen_off"|"land"|"land_off"|"radio"|"radio_off","url"}
//  9118 -> API   {"type":"hello","part":"media"} on start      9113 <- API  "announce yourself"

string RELEASE = "1.6.2";   // the scripts' release: https://dragonaiconnect.com/releases
string SCREEN = "Dragon Screen";
integer gBuilt;             // the agent built its own screen (a Dragon Block): the server talks to it

hello(string why)
{
    if (why == "status") { llOwnerSay("dragon-media, " + (string)(llGetFreeMemory() / 1024) + " KB free"); return; }
    llMessageLinked(LINK_THIS, 9118, "{\"type\":\"hello\",\"part\":\"media\"}", NULL_KEY);
}

integer screen()   // the link number of the Dragon Screen, or 0
{
    integer n = llGetNumberOfPrims();  integer i;
    for (i = 1; i <= n; ++i) if (llGetLinkName(i) == SCREEN) return i;
    if (n == 1 && llGetObjectName() == SCREEN) return LINK_THIS;
    return 0;
}

integer face(integer link)
{
    string d = llStringTrim(llList2String(llGetLinkPrimitiveParams(link, [PRIM_DESC]), 0), STRING_TRIM);
    if (d != "" && (string)((integer)d) == d) return (integer)d;
    return 0;
}

landCheck(string what)
{
    key o = llGetLandOwnerAt(llGetPos());
    if (o != llGetOwner() && !llSameGroup(o))
        llOwnerSay("Heads up: Second Life only lets an object owned by the land's owner change the parcel's " + what
            + " (on group land, an object deeded to the group). If nothing changes, that's why.");
}

media(string op, string url)
{
    if (op == "radio" || op == "radio_off") {
        if (op == "radio") { llSetParcelMusicURL(url);  landCheck("music"); } else llSetParcelMusicURL("");
        return;
    }
    integer l = screen();
    if (op == "land_off") { llParcelMediaCommandList([PARCEL_MEDIA_COMMAND_STOP, PARCEL_MEDIA_COMMAND_URL, ""]);  return; }
    if (op == "land") {
        if (l) {                                  // the screen shows the land's media: the standard media texture
            llClearLinkMedia(l, face(l));
            llSetLinkPrimitiveParamsFast(l, [PRIM_TEXTURE, face(l), TEXTURE_MEDIA, <1, 1, 0>, ZERO_VECTOR, 0.0]);
        }
        else if (!gBuilt) llOwnerSay("Playing through the land's media. YouTube's player must be seen: link a flat box named "
            + SCREEN + " to me so it shows.");
        llParcelMediaCommandList([PARCEL_MEDIA_COMMAND_URL, url, PARCEL_MEDIA_COMMAND_TYPE, "text/html",
            PARCEL_MEDIA_COMMAND_TEXTURE, TEXTURE_MEDIA, PARCEL_MEDIA_COMMAND_SIZE, 1024, 576, PARCEL_MEDIA_COMMAND_PLAY]);
        landCheck("media");
        return;
    }
    if (!l) {
        if (op == "screen" && !gBuilt) llOwnerSay("To show the DJ's videos I need a screen: make a flat box, name it " + SCREEN
            + ", and link it to me. The video plays on its top face (or put a face number in its description).");
        return;
    }
    integer f = face(l);
    if (op == "screen_off") { llClearLinkMedia(l, f);  return; }
    llSetLinkPrimitiveParamsFast(l, [PRIM_COLOR, f, <1, 1, 1>, 1.0, PRIM_FULLBRIGHT, f, TRUE]);   // media is tinted by the face
    integer r = llSetLinkMedia(l, f, [PRIM_MEDIA_CURRENT_URL, url, PRIM_MEDIA_HOME_URL, url,
        PRIM_MEDIA_AUTO_PLAY, TRUE, PRIM_MEDIA_AUTO_SCALE, TRUE, PRIM_MEDIA_AUTO_ZOOM, FALSE,
        PRIM_MEDIA_WIDTH_PIXELS, 1024, PRIM_MEDIA_HEIGHT_PIXELS, 576,
        PRIM_MEDIA_FIRST_CLICK_INTERACT, FALSE, PRIM_MEDIA_CONTROLS, PRIM_MEDIA_CONTROLS_MINI,
        PRIM_MEDIA_PERMS_INTERACT, PRIM_MEDIA_PERM_NONE, PRIM_MEDIA_PERMS_CONTROL, PRIM_MEDIA_PERM_NONE,
        PRIM_MEDIA_WHITELIST_ENABLE, FALSE]);
    if (r != STATUS_OK) llOwnerSay("I couldn't put the player on " + SCREEN + " (face " + (string)f + "): error " + (string)r + ".");
}

default
{
    state_entry() { hello(""); }
    on_rez(integer p) { llResetScript(); }
    changed(integer c) { if (c & CHANGED_OWNER) llResetScript(); }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == 9113) { hello(str);  return; }
        if (num != 9110) return;
        integer i;  string a = llJsonGetValue(str, [0]);
        while (a != JSON_INVALID && i < 8) {
            if (llJsonGetValue(a, ["do"]) == "media") {
                string u = llJsonGetValue(a, ["url"]);
                if (u == JSON_INVALID) u = "";
                gBuilt = llJsonGetValue(a, ["built"]) == "1";
                media(llJsonGetValue(a, ["op"]), u);
            }
            a = llJsonGetValue(str, [++i]);
        }
    }
}
