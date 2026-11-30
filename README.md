# Farseer

A World of Warcraft addon for shamans on the **Forever** (Classic+) client.

- **Maelstrom Weapon alert**: a big center-screen "LIGHTNING BOLT!" alert with a screen-edge glow at 5 Maelstrom Weapon stacks.
- **Cleanse (you)**: a calm icon under the alert when you have a Poison or Disease: the debuff's own icon, a border in the dispel type's color and a "CURE POISON" / "CURE DISEASE" label.
- **Cleanse (party)**: a glowing border on the party member's unit frame plus the debuff's icon next to it. Without usable party frames, a small row of four slots under the "you" indicator.
- **Purge**: a badge right of the alert when your hostile target has a Magic buff: the buff's icon, a purple border and a "PURGE" label.
- **Options panel**: `/sham`.

Everything works **in combat**. The Forever client hides aura data from addon code during combat ("secret values"), so the addon does not read auras itself. It hands display frames to the game's own aura engine (`CustomAuraContainerTemplate`), which lights them up. Because those frames are built once per session, turning a module or an alert part on or off takes effect after a `/reload`.

## Install

Copy the folder into `World of Warcraft\_forever_\Interface\AddOns\`, then `/reload`.

## Commands

`/sham` (also `/farseer`, `/mwa`) opens the options panel. `/sham help` lists the commands:

- `/sham test` previews every enabled indicator; `/sham unlock` / `/sham lock` lets you drag them; `/sham reset` restores the defaults.
- `/sham scale <n>` sizes the alert; the options panel also has a Size slider for the cleanse (you / party) and Purge indicators. `/sham icon|text|edge|pulse` toggles an alert part (needs `/reload`).
- `/sham filter types|rpd|raid` picks the cleanse aura filter (needs `/reload`): `types` = harmful auras of type Poison/Disease (default), `rpd` = `HARMFUL|RAID_PLAYER_DISPELLABLE`, `raid` = `HARMFUL|RAID`.
- `/sham status` shows what was built; `/sham probe` builds numbered engine test squares (gone on `/reload`).

Diagnostics go to `FarseerDB.log` in the SavedVariables file.

## Development

`bash t.sh` runs the tests with LuaJIT against a stubbed WoW API (`tests/stub.lua`).
`tools/make-textures.ps1` regenerates the TGA textures in `media/`.

## License

MIT, see [LICENSE](LICENSE).
