// Plumey tag (plumey_tag.lsl) - run once in a Plumey master: it marks the object as a Plumey, then deletes itself.
// Open source under the MIT License (https://dragonaiconnect.com/download/LICENSE). Copyright (c) 2026 Dragon AI Connect.
// The mark ("dac_product" in linkset data) stays with the object and every copy of it, so when a copy is linked
// it gets the Plumey profile, its name and its look (the plume), and introduces itself. A tag like this, with
// another name, makes any object a product of its own.

string RELEASE = "1.1.0";   // the scripts' release: https://dragonaiconnect.com/releases

default
{
    state_entry()
    {
        llLinksetDataWrite("dac_product", "plumey");
        llOwnerSay("Tagged as a Plumey. This tag script removes itself now.");
        llRemoveInventory(llGetScriptName());
    }
}
