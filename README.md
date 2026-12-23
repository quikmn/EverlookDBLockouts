# EverlookDB Lockouts

Counts your dungeon runs against WoW Forever's hourly limit, keeps a history of them, and lists your raid lockouts.
`/elock` opens the window.

The game has no function that says how many instances you entered, so the addon counts them:

- Going into a dungeon starts a run. "Dire Maul has been reset." ends it, and the next visit is a new run.
- Dying, a repair, `/reload`, a disconnect or a failed reset goes on with the same run.
- When a group leader resets and you don't see the message, a boss that dies a second time shows it was reset.
- Coming back after more than an hour counts as a new run with a question mark. Any run can be removed or added by hand.

The limit is per dungeon (5 an hour since Blizzard's hotfix of 20 November 2026, a setting here), so each dungeon has
its own count.

## Where it shows

A small box you can drag. Its minus sign folds it into a minimap button; a click on the button brings it back. With
EverlookDB Bar loaded it is a plugin on the bar instead. Any LibDataBroker bar can show it. EverlookDB's Dungeons page
(`/edb`) shows a dungeon's count too.

## Data

Everything stays in this addon's saved file on your computer. Nothing is uploaded or sent to other players.

## Development

    python -P tests/run.py             the offline tests (needs lupa)
    python -P tools/render.py <dir>    pictures of the window and the box
    python tools/make_dungeons.py      Dungeons.lua from EverlookDB's zones.json
