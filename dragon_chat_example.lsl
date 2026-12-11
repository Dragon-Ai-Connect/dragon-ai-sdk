// Dragon AI Connect example: a minimal chat front-end. Put it in the same prim as dragon_ai_connect.lsl.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// Owner says "ai <question>" in local chat; the prim answers.

string RELEASE = "1.1.0";   // the scripts' release: https://dragonaiconnect.com/releases

integer SLM_CHAT  = 9100;
integer SLM_REPLY = 9101;
integer SLM_ERROR = 9102;

default
{
    state_entry()
    {
        llListen(0, "", llGetOwner(), "");
    }

    listen(integer ch, string name, key id, string msg)
    {
        if (llToLower(llGetSubString(msg, 0, 2)) != "ai ") return;
        // speaker = the avatar's key from listen(): this is what gives each resident their own memory.
        // Personality and knowledge are set on the agent's page of your dashboard.
        string body = llList2Json(JSON_OBJECT, [
            "prompt", llGetSubString(msg, 3, -1),
            "speaker", (string)id,
            "speaker_name", name,
            "max_tokens", 200,
            "max_chars", 1000
        ]);
        llMessageLinked(LINK_THIS, SLM_CHAT, body, llGenerateKey());
    }

    link_message(integer sender, integer num, string str, key id)
    {
        if (num == SLM_REPLY) llSay(0, llJsonGetValue(str, ["text"]));
        else if (num == SLM_ERROR) llOwnerSay("AI error: " + llJsonGetValue(str, ["code"])
                                              + " - " + llJsonGetValue(str, ["error"]));
    }
}
