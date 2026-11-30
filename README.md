# AllInOne Shaman

A World of Warcraft addon for shamans on the **Forever** (Classic+) client.

- **Maelstrom Weapon alert**: a big center-screen "LIGHTNING BOLT!" alert with a screen-edge glow at 5 Maelstrom Weapon stacks.
- Planned: cleanse indicators for Poison/Disease on you and your party, a Purge indicator for Magic buffs on your target, and an options panel.

Everything works **in combat**. The Forever client hides aura data from addon code during combat ("secret values"), so the addon does not read auras itself. It hands display frames to the game's own aura engine (`CustomAuraContainerTemplate`), which lights them up.

## Install

Copy the folder into `World of Warcraft\_forever_\Interface\AddOns\`, then `/reload`.

## Commands

`/mwa test` previews the alert. Other commands: `/mwa unlock`, `/mwa lock`, `/mwa scale <n>`, `/mwa icon|text|edge|pulse` (toggle a layer, needs `/reload`), `/mwa status` and `/mwa reset`.

## Development

`bash t.sh` runs the tests with LuaJIT against a stubbed WoW API.
`tools/make-textures.ps1` regenerates the TGA textures in `media/`.

## License

MIT, see [LICENSE](LICENSE).
