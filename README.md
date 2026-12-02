# Adventure Clan

Formerly "Arcane Clanfolk". Internal names (repo, `ArcaneClanfolk.rbxl`, the DataStore
`ArcaneClanfolk_Colonies_v2`) keep the old name on purpose: renaming the DataStore would
lose every save.

A cozy 2D pixel-art colony sim for Roblox: guide a small clan on a wild island, set
job priorities, let villagers gather, haul and build on their own, or jump in and
**play as** any villager yourself. Full design in [PRD.md](PRD.md).

Villagers and item icons are the creator's own drawings (`art/`), compiled into
`src/client/Controllers/UserSprites.luau` by `python3 tools/make_user_sprites.py`.
Terrain, trees and buildings are still drawn in code (`PixelArt.luau`) until their
drawings arrive. Nothing needs to be uploaded to Roblox.

## Run it (easiest)

1. Download `ArcaneClanfolk.rbxl` from this repo.
2. Open Roblox Studio, then **File → Open from File...** and pick `ArcaneClanfolk.rbxl`.
3. Press **Play**.

After changing code, rebuild the file with `rojo build -o ArcaneClanfolk.rbxl`.

## Run it with Rojo (live sync while coding)

1. Install [Rojo](https://rojo.space) 7.x and the Rojo Studio plugin.
2. In this folder: `rojo serve`
3. In Roblox Studio open a new Baseplate, click **Connect** in the Rojo plugin.
4. Press **Play**.

Optional but recommended:

- **Changing the art:** put PNGs in `art/characters` or `art/icons` (transparent
  background, one pixel per art pixel) and run `python3 tools/make_user_sprites.py`.
- **Save data in Studio:** Game Settings → Security → *Enable Studio Access to API
  Services*. Without it the game runs with in-memory saves and says so in Output.
- **Pixel art map:** the map and sprites are painted into `EditableImage`s. If your experience
  can't use EditableImage (Game Settings → Security → allow Mesh / Image APIs; Roblox
  may also require an ID-verified owner), the game falls back to plain coloured
  tiles and prints a warning.

To build a place file instead: `rojo build -o ArcaneClanfolk.rbxl`.

## Controls

| Key | Action |
| --- | --- |
| Mouse wheel / `+` `-` | Zoom |
| Right-drag, or WASD / arrows | Pan the camera |
| `1` Select | Click a villager to select it, drag the map to pan |
| `2` Chop, `3` Mine, `4` Forage | Drag a box to mark trees / rocks / bushes |
| `5` Store | Drag a box to make a stockpile |
| `6` Cancel | Drag to clear zones and unbuilt blueprints |
| `B` Build | Pick a building, click (or drag) to place blueprints |
| `P` | Clan panel: job priorities, needs, Play buttons |
| `I` | Ideas panel |
| **Play as …** | Button above the selected villager (or in the Clan panel) |
| In Play mode: WASD / arrows, `E`, `Q` | Move, gather or pick up, stop playing |

Mobile: tap a villager, tap **Play as …**, then use the on-screen arrows and `E`.

## How it fits together

```
src/shared   Config (game tuning, items, ideas, buildings), Types, GridMath (A*),
             MapGen (seeded island), Net (remotes), Signal
src/server   Main.server.luau runs a 4 Hz sim tick
             DataService       DataStore with session locking + Studio fallback
             ColonyService     owns colony state, validates requests, sends deltas
             ColonistAIService needs -> job priority matrix -> A* paths -> work
             PossessionService Play mode: validated client-predicted movement
src/client   Main.client.luau hides the 3D world and boots the controllers
             ClientColonyState snapshot + delta mirror
             PixelArt          procedural 16x16 tiles, trees, rocks, buildings
             UserArt           decodes the user's drawings (UserSprites) for map + UI
             PixelMapRenderer  2x2 grid of 800px EditableImages + villagers
             ZoneAndBuildController, ColonistUIController, PossessionController,
             HUDController, UITheme
```

The server never trusts the client: every request is type-checked, bounds-checked
and rate-limited, and Play-mode movement is speed- and walkability-checked.

## Status

Milestones 1 and 2 from the PRD, plus Play mode:

- 100×100 home island: rivers with sandy fords, gravel, dry meadows, pine forests,
  plateaus with cliffs and mana crystals, a starting camp (tents, campfire, chest,
  stockpile) and five founders (lumberjacks, a miner, farmers)
- drag-select Chop / Mine / Forage / Stockpile zones, Cancel
- villagers with skills, needs (hunger, sleep), traits, job priority matrix
- autonomous gathering, hauling to stockpiles, building blueprints, eating, sleeping
- Idea unlocks from lifetime gathered totals (Workbench, Hearth, Masonry, Altar, ...)
- Play mode with client prediction and server validation
- DataStore saves (autosave every 2 min, on leave, on shutdown)

Not yet: Craft / Farm / Guard work orders, seasons & temperature, mages, clans,
mines, events, relationships, equipment (see PRD milestones 3 to 7).
