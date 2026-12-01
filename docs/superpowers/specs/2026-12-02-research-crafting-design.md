# Research Table, Crafting and Gear Effects — Design

Date: 2026-12-02
Status: draft, waiting for the owner's approval
Scope: project 1 of 4 (see "Later projects")
Supersedes: the Ideas parts of `PRD.md` (section 2 step 3) and details `PRD.md` §3.1a.

## Intent

The owner drew icons for tools, weapons and gear, but the items do nothing yet. They want
those items to matter, and they want progression to be earned: at the start the clan can
only make basic wooden things, and better items open up through a **Research Table** by
paying resources and finishing light missions. Rare items will come from a separate path
later (mines, events, drops), not from research.

The current **Ideas** system (automatic unlocks when lifetime gathered totals reach a
target) is removed. The owner chose the Research Table as the only unlock path.

## Goals

1. A Research Table where the player picks a topic, pays its cost, finishes its mission,
   and a villager works at the table until the topic is done.
2. Topics form a tree: every topic is visible from the start, and topics with unfinished
   prerequisites are shown locked.
3. Missions are counted automatically from what villagers do, whether AI-driven or
   controlled in Play mode, and are tied to the topic (a weapons topic asks you to fight
   a wolf, a tools topic asks you to mine).
4. Workbench crafting: the player queues recipes, villagers with Craft priority make
   them, and the result goes into the stockpile.
5. Gear has real effects: tools speed up work, weapons change damage and reach in Play
   mode, and they show on the villager card.
6. Villagers auto-equip the best tool for their job from the stockpile. The player can
   equip or unequip by hand from the villager card, which locks that slot.
7. Saves made before this change keep everything they already unlocked.

## Non-goals (this project)

- Gear drawn on the villager sprite (project 2).
- Animals, leather, and leather gear: Leather Armor, Backpack, Waterskin (project 3).
- Slow hand-drinking and Waterskin drinking (project 4).
- Farming and fishing, so Hoe, Watering Can and Fishing Rod stay without effect and
  without recipes for now.
- Durability, repair, item quality.
- AI villagers fighting wolves. The Guard job has no work orders yet, so weapons only
  matter in Play mode.
- Rare items.

## Anti-goals

- Two unlock systems that both read "gather X to unlock Y". Ideas is removed, not kept
  next to research.
- Missions that feel like random chores. Each mission practices the thing its topic
  unlocks.
- A wooden weapon that is weaker than bare hands. The bare-hand Play-mode swing does 25
  damage (`GameConfig.Possession.WolfDamage`), so every weapon must beat that.
- Losing progress on existing saves.

## How it works today (relevant parts)

- `ItemsAndIdeasConfig.luau` holds items, resource nodes, and `Config.Ideas`. Gear items
  already have `Icon` and `Slot`.
- `ColonyService.deposit` adds to `GatheredTotals` and calls `checkIdeas`, which writes
  `Save.UnlockedIdeas` and pushes ids to `Pending.Ideas`.
- `BuildingsConfig` gives each building an `Idea` field. `ZoneAndBuildController` greys
  out buildings whose idea is not unlocked. `HUDController` has the Ideas panel (key `I`)
  and "New Idea" toasts.
- `ColonistAIService.decide` handles needs first, then walks job priorities through
  `FINDERS`. Only Gather, Haul and Build have finders; Craft, Farm and Guard are empty.
- `ColonistAIService.workSpeed(c, skill)` computes work speed from skill, traits and needs.
- Play mode: `PossessionService.onInteract` hits a wolf within 1.8 tiles for
  `WolfDamage`, otherwise drinks, picks up, or gathers.
- `WolfService.hitNear` deals damage; a wolf at 0 health is removed. Wolves have 60
  health, bite for 12; villagers have 100 health.
- `ColonistData.Equipment` (slot to item id) exists and is saved; the villager card
  already draws the five slots.
- `GameConfig.SaveVersion = 2`; `DataService.reconcile` fills in missing fields.

## Approaches considered

- **A. Rework the Ideas code in place.** Rename `Config.Ideas` to research topics, add
  cost, mission, prerequisites and work time, and turn `checkIdeas` into research logic
  inside `ColonyService`. Fewest new files, but `ColonyService` (about 1,100 lines) grows
  further and mission counting spreads across the AI and Play-mode code.
- **B. New `ResearchService` and `CraftingService`, Ideas code removed.** Missions are
  counted through one call, `ResearchService.record(colony, kind, amount)`, placed where
  work finishes in both AI and Play mode. Research and crafting are ordinary villager jobs
  under the Craft priority. More files, but each system stands alone, and projects 3 and 4
  only add topics and recipes to config.
- **C. Instant research with no villager work.** Dropped: the owner wants a villager to
  work at the table.

**Chosen: B**, by the owner. This system will keep growing (animals, leather, rare items),
so it should be separate from `ColonyService` from the start.

## Design

### Config

New `src/shared/Config/ResearchConfig.luau`:

```lua
export type MissionDef = {
	Kind: string,      -- Chop | Mine | Forage | Build | WolfHit | WolfKill
	Detail: string?,   -- optional filter: item id for harvests, building type for Build
	Count: number,
	Text: string,
}
export type TopicDef = {
	DisplayName: string,
	Description: string,
	Requires: { string },          -- topic ids that must be finished first
	Cost: { [string]: number },    -- paid from the stockpile when the topic starts
	Mission: MissionDef,
	WorkSeconds: number,           -- at Craft work speed 1.0
	Unlocks: { string },           -- building ids and item ids (recipes)
	Order: number,
}
```

New `src/shared/Config/RecipesConfig.luau`: item id to `{ Station = "Workbench",
Cost = {...}, WorkSeconds = n, Output = 1 }`.

Gear stats go on `ItemDef` in `ItemsAndIdeasConfig.luau` (file rename to `ItemsConfig` is
left to the builder):

```lua
WorkBonus: { [string]: number }?, -- zone kind -> multiplier, e.g. { Chop = 1.25 }
Damage: number?,                  -- Play-mode swing damage
Reach: number?,                   -- tiles, default 1.8 (current bare-hand reach)
```

`Config.Ideas` and every building's `Idea` field are removed.

### Starting unlocks

Available from the first day without research: Tent, Campfire, Chest, Bed, Well,
WoodWall, **Research Table** (new building, 8 Wood) and **Workbench**, plus the recipe for
**Wooden Sword**.

### Topics

All numbers are first-pass and live in config.

| Topic | Requires | Cost | Mission | Work | Unlocks |
|---|---|---|---|---|---|
| Stoneworking | none | 10 Stone, 5 Wood | Mine 10 times | 60 s | Axe, Pickaxe, Sickle, Stone Hearth |
| Weaponcraft | Stoneworking | 8 Stone, 8 Wood, 4 Fiber | Hit wolves 2 times | 60 s | Stone Sword, Spear |
| Fletching | Weaponcraft | 10 Wood, 10 Fiber | Drive off 1 wolf (to 0 health) | 90 s | Bow |
| Masonry | Stoneworking | 30 Stone | Build 5 Wood Walls | 60 s | Stone Wall |
| Food Preservation | none | 20 Berries, 10 Fiber | Forage 20 times | 60 s | Drying Rack |
| Pottery | Stoneworking | 12 Clay, 15 Stone | Dig clay 6 times | 60 s | Kiln |
| Arcane Insight | Pottery | 15 Mana Crystal | Mine crystal 5 times | 120 s | Arcane Altar |
| Bartering | Masonry | 60 Wood, 40 Stone, 30 Berries | Build 1 Stone Wall | 120 s | Trade Post |

Mission kinds for this project: `Chop`, `Mine`, `Forage` (counted per finished harvest of
a node in that zone kind; clay and crystal count as `Mine` with an item detail), `Build`
(with building type), `WolfHit`, `WolfKill`.

### Research flow

1. The player opens the Research panel and picks an available topic. The server checks
   prerequisites and stock, withdraws the cost, and sets it as the active topic. One
   active topic per colony.
2. From that moment the mission counter counts up. Work done before the topic started
   does not count.
3. A villager with Craft priority walks to a finished Research Table and works. One
   villager per table at a time (reservation key per table); building more tables lets
   more villagers research the active topic in parallel. Progress is stored in seconds on
   the topic, so villagers taking turns and play across sessions add up.
   Speed uses `workSpeed(c, "Craft")`, and research gives Craft skill XP.
4. The topic finishes when the mission is complete **and** the work is done (they run in
   parallel). Its unlocks are added, a toast shows, and the panel updates.
5. Cancelling refunds the full cost and throws away mission and work progress.

### Crafting flow

1. Clicking a finished Workbench opens its panel: unlocked recipes with cost, and the
   queue.
2. The player queues a recipe with a count. The queue is per colony, up to 10 entries.
3. A villager with Craft priority takes the first entry whose materials are all in the
   stockpile, withdraws them at the job start, walks to the Workbench, and works. When
   done, one item goes to the stockpile. If the job is aborted, materials are refunded.
4. In the AI, `tryCraft` fills the empty Craft finder slot. When both a craft entry and an
   active research topic are open, research comes first, but only while a Research Table
   is free; once every table is taken, the next Craft villager goes to the Workbench.

### Gear effects

| Item | Slot | Effect | Recipe |
|---|---|---|---|
| Wooden Sword | Weapon | 30 damage (wolf down in 2 hits; bare hands take 3) | 4 Wood |
| Stone Sword | Weapon | 45 damage | 2 Wood, 4 Stone |
| Spear | Weapon | 35 damage, reach 2.6 tiles | 3 Wood, 2 Stone, 1 Fiber |
| Bow | Weapon | 30 damage, reach 6 tiles, 1.2 s between shots | 4 Wood, 4 Fiber |
| Axe | Tool | Chop work ×1.25 | 3 Wood, 2 Stone |
| Pickaxe | Tool | Mine work ×1.25 | 3 Wood, 3 Stone |
| Sickle | Tool | Forage work ×1.25 | 2 Wood, 2 Stone |

- Tool bonus applies in `workSpeed` when the job's zone kind matches, for AI and Play mode.
- Weapon stats on `ItemDef` also get `Cooldown: number?` (seconds between swings; default
  `GameConfig.Possession.InteractSeconds`). No ammo for the Bow.
- Targeting (builder's call, approved with this doc): `WolfService.hitNear` takes the
  clicked point. It hits the wolf nearest the clicked point, provided that wolf is within
  the weapon's reach of the villager **and** within 1.5 tiles of the click. If no wolf
  matches, the click falls through to drink / pick up / gather as today. For bare hands
  and melee weapons, the current rule stays: a wolf within 1.8 tiles of the villager is
  hit first, wherever the click is. So a bow carrier can still drink and gather at night.
- Config check: every item with `Damage` must have `Damage > GameConfig.Possession.WolfDamage`.
  The builder adds a startup assert for this.

### Equipping

- Manual: clicking a slot on the villager card lists stockpile items for that slot plus
  "Unequip". Equipping takes the item from the stockpile; unequipping or swapping puts the
  old item back. A manual change locks that slot; a lock toggle on the slot clears it.
- Auto: when an AI villager starts a Gather job, if its Tool slot is unlocked and the
  stockpile has a tool with a higher `WorkBonus` for that zone kind, the villager swaps it
  in at once (old tool back to the stockpile). Only villagers whose Guard priority is their
  highest priority (no other job has a smaller non-zero number) equip the best weapon the
  same way when idle. With default priorities (all 3) nobody auto-equips weapons, so they
  stay in the stockpile for the player to hand out.
- New saved field: `ColonistData.EquipmentLocked: { [string]: boolean }?`.

### Save data and migration

`SaveVersion` goes to 3. New fields on `ColonySaveData`:

```lua
Unlocked: { [string]: boolean },     -- building and item ids
Research: {
	Completed: { [string]: boolean },
	Active: { Id: string, Paid: { [string]: number }, Mission: number, Work: number }?,
},
CraftQueue: { { Recipe: string, Count: number } },
```

`DataService.reconcile` sets `Version` right away today, with no version-gated step. The
migration must read the old version before that line and run only for version 2 saves.

Migration from version 2: for each id in `UnlockedIdeas`, add the old idea's building
unlocks to `Unlocked`; add the starting unlocks. `UnlockedIdeas` and `GatheredTotals` are
then dropped from the save. Topics are not marked finished by migration, so an old save
can still research a topic to get the items it did not have.

### Network

New events in `Net.Events`: `StartResearch(topicId)`, `CancelResearch()`,
`QueueCraft(recipeId, count)`, `CancelCraft(index)`, `Equip(colonistId, slot, itemId?)`,
`SetSlotLock(colonistId, slot, locked)`. All are validated server-side and go through the
existing request token bucket. `PlaceBlueprint` has no server-side unlock check today;
it gains one against `Save.Unlocked`.

`ColonySnapshot` and `ColonyDelta`: replace `UnlockedIdeas`, `GatheredTotals` and `Ideas`
with `Unlocked`, `Research` and `CraftQueue`. `ColonistView` gains `EquipmentLocked`.

### UI

- Research panel replaces the Ideas panel: same top-bar button and `I` key, renamed
  "Research (I)". It shows the topic tree (locked, available, active, done), cost,
  mission progress (for example "Mine 4/10"), work progress, and Start / Cancel.
- Workbench panel opens on clicking a finished Workbench.
- Villager card slots become clickable for equipping, with a small lock icon.
- Build menu: locked buildings say "Needs research: <topic>" instead of "Needs Idea".
- Loading screen tips that mention Ideas are rewritten.

## Constraints

- Server is authoritative; the client only sends requests.
- Luau `--!strict` like the rest of the code.
- Must run on the existing Rojo project and `ArcaneClanfolk.rbxl` workflow.

## Left to the builder

- Exact layout and art of the Research and Workbench panels, following `UITheme`.
- Research Table pixel art (reuse the Workbench look with a book until the owner draws one).
- Whether to rename `ItemsAndIdeasConfig.luau`.
- How the topic tree is laid out on screen (rows by prerequisite depth is fine).

## Later projects

2. Gear visible on the villager sprite.
3. Animals (cows, goats), leather, Leather Armor, Backpack, Waterskin recipes.
4. Slow hand-drinking at water; Waterskin lets villagers drink anywhere.
