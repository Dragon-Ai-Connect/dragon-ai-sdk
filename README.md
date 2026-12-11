# Dragon AI SDK

Build AI agents in Second Life, and sell them under your own brand. Drop a script into any object and it talks,
remembers and acts in-world. Dragon AI Connect runs the AI: no API keys or servers to set up.

**Version 1.6.13** · [Changelog](https://dragonaiconnect.com/releases) · [Docs](https://dragonaiconnect.com/docs) · [Get started](https://dragonaiconnect.com/docs/start)

## What's here

| Script | What it is |
|---|---|
| `dragon_heart.lsl` | Required in every agent: connects the object to the AI and keeps it up to date. |
| `dragon_heart_menu.lsl` | Dragon Heart's settings menu, sign and teams (every agent has it next to the Dragon Heart). |
| `dragon_ai_connect.lsl` | Talking to the AI from your scripts, with link messages ([Script Routing](https://dragonaiconnect.com/docs/api/script)). |
| `dragon_presence.lsl`, `dragon_dialog.lsl`, `dragon_give.lsl`, `dragon_effects.lsl`, `dragon_sense.lsl`, `dragon_watch.lsl`, `dragon_motion.lsl`, `dragon_shape.lsl`, `dragon_land.lsl`, `dragon_build.lsl`, `dragon_memory.lsl`, `dragon_media.lsl`, `dragon_money.lsl`, `dragon_roam.lsl` | The [Dragon Library](https://dragonaiconnect.com/docs/library): ready-made abilities. Add only the parts you need. |
| `dragon_scout.lsl`, `dragon_block.lsl` | Region nodes for the region and building parts. |
| `dragon_chat_example.lsl` | A complete example: answer the owner in local chat. |
| `plumey_tag.lsl` | Plumey's name tag. |

## Get started

1. Put `dragon_heart.lsl` in any object you own (or get it from Dragon Server: see [Get started](https://dragonaiconnect.com/docs/start)).
2. Choose **Pair** and click the link in the IM you get.
3. Accept the Dragon Library package, then build: [the guides](https://dragonaiconnect.com/docs/guides/scripts).

Coming from other SDKs? See [how the pieces map](https://dragonaiconnect.com/docs/sdk-map).

## Stability promise

Build on the public parts (the link messages, hooks and HTTP routes in the docs) and our updates won't break your
product. If one ever has to change, we announce it in the docs and on Discord at least 30 days ahead and keep the
old way working meanwhile. Don't edit our scripts: put yours next to them.

## Releases

Every release of the in-world scripts is a tag here (`v1.6.13`). Agents in Second Life get updates from Dragon
Server automatically; this repository is for reading the code, and for using it in your own products.

## Questions and contributions

Ask on our Discord (linked from the [docs](https://dragonaiconnect.com/docs)) or open an issue. Pull requests are welcome; changes ship
in a release.

## License

MIT: see `LICENSE`. The AI service itself is Dragon AI Connect's, and needs an account and a plan.
