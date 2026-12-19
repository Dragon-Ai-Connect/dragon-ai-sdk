// Dragon Money - part of the Dragon Library for a Dragon AI Connect agent. Put it next to dragon_ai_connect.lsl.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// The Library is a set of small scripts, one per kind of ability, each with its own 64 KB: add only the ones
// you want. No logic and no secrets: the server decides, this script takes and pays L$. Guide: https://dragonaiconnect.com/docs/runtime/library
//
//  Takes L$: the Pay window (tips, or what the agent asks for: rent, a ticket, an entry fee), each payment told to
//  the API with what it was for. Pays L$ (prizes, refunds, payouts) from the OWNER's balance, only with the
//  owner's debit permission and only within the OWNER's limits, which live here and only the owner sets (in this
//  script's own window: say /88 money). Anything above them waits for the owner's own yes in a window here. The
//  server can ask; it can never raise a limit or press the owner's button.
//  9110 <- API actions: pay_window {for, amounts, default}, pay {id, to, amount, why}, money_menu,
//          need_debit {why} (a role that pays out: Second Life's own permission window, only if it isn't on yet)
//  9114 <- API settings (tips on/off); 9119 -> API a payment / a payout's result; 9112 hello; 9113 <- API

string RELEASE = "1.7.1";   // the scripts' release: https://dragonaiconnect.com/releases
string PASS = "dragon-money-limits";   // limits are written protected: other scripts can't change them

integer gTips;              // the tip jar is on (the Pay window shows tip amounts when nothing else is asked)
string  gFor;               // what the Pay window is for now ("" = tips)
integer gCh;                // the owner's windows
integer gL;
string  gAsk;               // which window is open: menu | max | day | approve
list    gWait;              // a payout waiting for the owner's yes: [id, to, amount, why]
integer gSetup;             // just allowed: asking for the two limits in turn
list    gSent;              // strided [transaction key, id, amount], up to 10 in flight

hello(string why)
{
    string m = "dragon-money, " + (string)(llGetFreeMemory() / 1024) + " KB free";
    if (why == "status") { llOwnerSay(m + ". " + summary()); return; }
    llMessageLinked(LINK_THIS, 9112, m, NULL_KEY);
}

integer num(string k) { return (integer)llLinksetDataReadProtected(k, PASS); }
put(string k, integer v) { llLinksetDataWriteProtected(k, (string)v, PASS); }

integer used()              // L$ paid out today (SLT day); a new day starts at 0
{
    if (llLinksetDataReadProtected("money_date", PASS) != llGetDate()) {
        llLinksetDataWriteProtected("money_date", llGetDate(), PASS);
        put("money_used", 0);
    }
    return num("money_used");
}

integer debit() { return (llGetPermissions() & PERMISSION_DEBIT) != 0; }

string summary()
{
    if (!debit()) return "Payouts: off (no permission).";
    return "Payouts: on. Limit per payment: L$" + (string)num("money_max") + ", per day: L$" + (string)num("money_day")
        + " (paid today: L$" + (string)used() + ").";
}

drop(string why)            // the payout waiting for the owner's yes won't happen
{
    if (gWait == []) return;
    report(llList2String(gWait, 0), FALSE, why, llList2Key(gWait, 1), llList2Integer(gWait, 2));
    gWait = [];
}

window(string kind, string text, list buttons)
{
    if (kind != "approve") drop("the owner opened another window instead");
    llListenRemove(gL);
    gCh = -1 - (integer)llFrand(1000000000.0);
    gL = llListen(gCh, "", llGetOwner(), "");          // only the owner's answers count
    gAsk = kind;
    if (buttons == []) llTextBox(llGetOwner(), text, gCh);
    else llDialog(llGetOwner(), text, buttons, gCh);
    llSetTimerEvent(600.0);
}

menu()
{
    list b = ["Per payment", "Per day", "Close"];
    if (debit()) b = ["Stop payouts"] + b; else b = ["Allow payouts"] + b;
    window("menu", "Dragon Money\n\n" + summary() + "\n\nYour agent pays out (prizes, refunds) only within these "
        + "limits; above them it asks you here first. Only you can change them.", b);
}

prices()
{
    if (gFor != "") return;                             // the agent asked for a payment: keep its amounts
    if (gTips) llSetPayPrice(PAY_DEFAULT, [50, 100, 250, 500]);
    else llSetPayPrice(PAY_HIDE, [PAY_HIDE, PAY_HIDE, PAY_HIDE, PAY_HIDE]);
}

report(string id, integer ok, string why, key to, integer amount)
{
    llMessageLinked(LINK_THIS, 9119, llList2Json(JSON_OBJECT, ["prompt", "", "speaker", to, "event", "payout",
        "amount", amount, "payout_id", id, "payout_ok", llList2String([JSON_FALSE, JSON_TRUE], ok),
        "payout_note", why, "max_tokens", 60]), NULL_KEY);
}

send(string id, key to, integer amount)
{
    key t = llTransferLindenDollars(to, amount);
    put("money_used", used() + amount);
    gSent = llList2List(gSent + [t, id, amount], -30, -1);
}

pay(string id, key to, integer amount, string why)
{
    if (amount <= 0 || to == NULL_KEY) { report(id, FALSE, "bad request", to, amount); return; }
    if (!debit()) { report(id, FALSE, "payouts are off (no permission: /88 money)", to, amount); return; }
    if (num("money_max") > 0 && amount <= num("money_max") && used() + amount <= num("money_day")) {
        send(id, to, amount);
        return;
    }
    if (gWait != []) { report(id, FALSE, "another payout is waiting for the owner", to, amount); return; }
    gWait = [id, to, amount, why];
    window("approve", "Pay " + llGetDisplayName(to) + " L$" + (string)amount + "?\nFor: " + llGetSubString(why, 0, 200)
        + "\n\nIt's above your limits (" + summary() + ")", ["Pay", "Don't pay"]);
}

perform(string a)
{
    string w = llJsonGetValue(a, ["do"]);
    if (w == "pay") pay(llJsonGetValue(a, ["id"]), (key)llJsonGetValue(a, ["to"]),
        (integer)llJsonGetValue(a, ["amount"]), llJsonGetValue(a, ["why"]));
    else if (w == "pay_window") {
        gFor = llJsonGetValue(a, ["for"]);
        if (gFor == JSON_INVALID) gFor = "";
        list got = llJson2List(llJsonGetValue(a, ["amounts"]));
        list b;  integer i;
        for (i = 0; i < 4; ++i) {
            integer v = llList2Integer(got, i);
            if (v > 0) b += v; else b += PAY_HIDE;
        }
        integer d = (integer)llJsonGetValue(a, ["default"]);
        if (gFor == "") prices();
        else llSetPayPrice(llList2Integer([PAY_HIDE, d], d > 0), b);
    }
    else if (w == "money_menu") menu();
    else if (w == "need_debit" && !debit()) {           // you, Dec 12: "it didn't request money permissions on rez"
        string why = llJsonGetValue(a, ["why"]);
        if (why != JSON_INVALID && why != "") llOwnerSay(why);
        llRequestPermissions(llGetOwner(), PERMISSION_DEBIT);   // Second Life asks you; only you can say yes
    }
}

default
{
    state_entry() { prices(); hello(""); llListen(88, "", llGetOwner(), ""); }
    on_rez(integer p) { hello(""); }                    // (not a reset: the debit permission stays)
    changed(integer c) { if (c & CHANGED_OWNER) { llLinksetDataDeleteProtected("money_max", PASS);
        llLinksetDataDeleteProtected("money_day", PASS); llResetScript(); } }

    money(key who, integer amount)
    {
        llMessageLinked(LINK_THIS, 9119, llList2Json(JSON_OBJECT, ["prompt", "", "speaker", who,
            "speaker_name", llGetDisplayName(who), "event", "payment", "amount", amount, "pay_for", gFor,
            "max_tokens", 120]), NULL_KEY);
    }

    run_time_permissions(integer p)
    {
        if (p & PERMISSION_DEBIT) {
            if (num("money_max") <= 0) { put("money_max", 10); put("money_day", 50); }    // small until you choose
            llOwnerSay("Payouts are on. " + summary() + " Change them: /88 money.");
            gSetup = TRUE;                                   // you choose your own limits now (you, Dec 9)
            window("max", "Payouts are on. Most I may pay in one payment without asking you (L$; now "
                + (string)num("money_max") + "). Above it I ask you first:", []);
        }
    }

    transaction_result(key t, integer ok, string data)
    {
        integer i = llListFindList(gSent, [t]);
        if (i == -1) return;
        integer amount = llList2Integer(gSent, i + 2);
        if (!ok) put("money_used", used() - amount);   // it didn't go: it doesn't count
        report(llList2String(gSent, i + 1), ok, data, NULL_KEY, amount);
        gSent = llDeleteSubList(gSent, i, i + 2);
    }

    listen(integer ch, string name, key id, string msg)
    {
        if (ch == 88) { if (llToLower(llStringTrim(msg, STRING_TRIM)) == "money") menu(); return; }
        if (ch != gCh) return;
        llListenRemove(gL);  gL = 0;  llSetTimerEvent(0.0);
        if (gAsk == "approve") {
            string pid = llList2String(gWait, 0);  key to = llList2Key(gWait, 1);  integer amount = llList2Integer(gWait, 2);
            gWait = [];
            if (msg == "Pay") send(pid, to, amount);
            else report(pid, FALSE, "the owner said no", to, amount);
        }
        else if (gAsk == "menu") {
            if (msg == "Allow payouts") llRequestPermissions(llGetOwner(), PERMISSION_DEBIT);
            else if (msg == "Stop payouts") { llResetScript(); }   // a reset drops the permission
            else if (msg == "Per payment") window("max", "Most it may pay in one payment, without asking you (L$):", []);
            else if (msg == "Per day") window("day", "Most it may pay in one day, without asking you (L$):", []);
        }
        else if (gAsk == "max" || gAsk == "day") {
            msg = llStringTrim(msg, STRING_TRIM);
            integer v = (integer)msg;
            if ((string)v == msg && v >= 0) put("money_" + gAsk, v);   // a whole number; anything else changes nothing
            if (gSetup && gAsk == "max") {
                window("day", "Most I may pay in one day without asking you (L$; now " + (string)num("money_day") + "):", []);
                return;
            }
            gSetup = FALSE;  menu();
        }
    }

    timer()                                             // a window nobody answered
    {
        llSetTimerEvent(0.0);  llListenRemove(gL);  gL = 0;
        drop("the owner didn't answer");
    }

    link_message(integer sender, integer n, string str, key id)
    {
        if (n == 9113) hello(str);
        else if (n == 9114) {
            string t = llJsonGetValue(str, ["tips"]);
            if (t != JSON_INVALID) { gTips = (t == JSON_TRUE);  prices(); }
        }
        else if (n == 9110) {                           // a list of actions: this script does its own
            integer i;  string a = llJsonGetValue(str, [0]);
            while (a != JSON_INVALID && i < 8) { perform(a); a = llJsonGetValue(str, [++i]); }
        }
    }
}
