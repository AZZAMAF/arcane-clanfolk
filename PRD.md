# Product Requirements Document (PRD): ADVENTURE CLAN

**Genre:** 2D Pixel-Art Colony Survival Sim, Magic Automation & Clan Diplomacy
**Platform:** Roblox (Luau / Rojo Compatible)
**Inspiration:** Colony-sim genre (Job Priorities, Needs, Seasons, Idea Unlocks) + RimWorld-style magic (Elemental Mages, Spell Defense, Trade Pacts)
**Art direction:** Cozy, warm, detailed top-down pixel art in the spirit of classic farming sims (layered terrain, lush trees, shorelines, villagers walking around). All art is original and generated for this game; no names, art or assets from other games.

---

## 1. Core Concept & Gameplay Loop

**ADVENTURE CLAN** (working title until 2026-12-02: Arcane Clanfolk) is a top-down pixel-art colony survival and management game on Roblox. Players lead a small clan on a tile-based island, assigning job priorities so autonomous AI clan members gather resources, farm, craft, and survive changing seasons. Players can also take direct control of any clan member ("Play" mode) to walk around, gather, and explore by hand. On top of the colony-sim base, players can awaken **Elemental Mages** who use magic both to automate colony labor and defend against seasonal monster raids or rival player clans.

### Core Gameplay Loop

1. **Survive & Gather:** Designate work zones (chop wood, mine stone/mana crystals, forage, farm) and set **Job Priorities** (`1–5` or `Disabled`) for AI colonist execution.
2. **Play as a Clan Member:** Select any colonist and press **Play** to control them manually (WASD / thumbstick). Press **E** to gather or pick up what is in front of you. Press **Release** to hand them back to the AI.
3. **Unlock Ideas & Build:** Gathering new raw materials automatically unlocks crafting "Ideas" (workbenches, stone hearths, walls, Arcane Altars, Trade Posts).
4. **Awaken Mages & Magic:** Train colonists at an Arcane Altar to unlock elemental affinities (Pyro, Cryo, Geo, Bio) for utility spells and base defense.
5. **Weather the Seasons:** Prepare food storage, indoor heating, and magical defenses before **Winter** freezes water sources and triggers hostile raids.
6. **Descend the Mines:** Iron and other deep ores only exist in the multi-floor mines. Each floor is its own server (place) reached by teleport.
7. **Trade & Clan Diplomacy:** Up to 12 players form one clan that shares one island. Clan members trade goods with each other, build a **Clan Inn / Trade Post** to trade with other clans, and form **Alliance Pacts** enforced by betrayal fines or truce locks.
8. **Explore the Seas:** Build ships at a Dock, sail to themed islands, recruit villagers peacefully or by conquest, and dodge storms, reefs and pirates.
9. **Seasonal Events:** Limited-time event islands (for example a giant snow island in December) with PvP, monster gauntlets and rare loot.

---

## 2. Technical Architecture & Rojo Structure

```text
src/
├── shared/
│   ├── Config/
│   │   ├── GameConfig.luau          -- Grid size, tick rate, needs tuning, terrain & zone kinds
│   │   ├── ItemsAndIdeasConfig.luau -- Raw materials, crafted goods, resource nodes & Idea unlock triggers
│   │   ├── BuildingsConfig.luau     -- Workstations, walls, heaters, altars, trade posts
│   │   ├── MagicConfig.luau         -- (M3) Mage classes, utility spells, combat spells, mana costs
│   │   └── ClanConfig.luau          -- (M4) Clan levels (1-10), caravan rewards, betrayal fine tiers
│   ├── Types.luau                   -- Strict Luau types (--!strict)
│   ├── GridMath.luau                -- Tile grid coordinate math & A* pathfinding helpers
│   ├── MapGen.luau                  -- Deterministic island generation from a seed
│   ├── Net.luau                     -- RemoteEvent / RemoteFunction registry
│   └── Signal.luau                  -- Tiny signal helper
├── server/
│   ├── Services/
│   │   ├── DataService.luau         -- DataStore persistence (session-locked) for colony tiles, colonists & inventory
│   │   ├── ColonyService.luau       -- Owns live colony state, validates client requests, streams deltas
│   │   ├── ColonistAIService.luau   -- Autonomous task scheduler (Job Priority + Needs + A* pathfinding)
│   │   ├── PossessionService.luau   -- "Play" mode: manual control of one colonist, validated movement & actions
│   │   ├── WorldSimService.luau     -- (M3) Season/weather cycle, temperature grid, resource regrowth
│   │   ├── MagicAndCombatService.luau -- (M3) Spell casting, mana regeneration, seasonal raid waves
│   │   ├── ClanDiplomacyService.luau -- (M4) Clan membership (12 max), shared island, trade, betrayal voting/fines
│   │   ├── MineService.luau         -- (M5) Mine floors as separate places, TeleportService hand-off
│   │   ├── EventService.luau        -- (M6) Seasonal event islands, PvP zones, boss gauntlets
│   │   ├── ExpeditionService.luau   -- (Phase 2-3) Docks, ships, voyages, island archetypes, recruiting, pirates
│   │   └── MonetizationService.luau -- (M4) MarketplaceService receipts (Cosmetics, VIP, Fast-Forward)
│   └── Main.server.luau
└── client/
    ├── Controllers/
    │   ├── ClientColonyState.luau   -- Client mirror of colony state (snapshot + deltas)
    │   ├── PixelArt.luau            -- Procedural 16x16 pixel-art generator (terrain, objects, villagers)
    │   ├── PixelMapRenderer.luau    -- Renders the 64x64 tile island, buildings & animated colonists
    │   ├── ZoneAndBuildController.luau -- Drag-select work zones (Chop/Mine/Forage/Stockpile) & blueprint placement
    │   ├── ColonistUIController.luau -- Job Priority matrix table, colonist needs, Play button
    │   ├── PossessionController.luau -- Client-predicted manual movement while in Play mode
    │   ├── HUDController.luau       -- Resources bar, Idea unlock toasts, Ideas panel (later: season/temp, trade & vote modals)
    │   └── UITheme.luau             -- Cozy wood-and-parchment UI helpers
    └── Main.client.luau
```

(Rojo note: entry scripts are named `Main.server.luau` / `Main.client.luau` rather than `Init.*` so the folders stay plain Folders.)

### Technical Constraints

- **Crisp Pixel Art:** All `ImageLabel` and `ImageButton` instances MUST set `ResampleMode = Enum.ResamplerMode.Pixelated`.
- **Performance-First AI:** Colonist AI runs on a server tick (`2–4 Hz` for decision making, interpolated smoothly on client) using grid-based A* pathfinding. Never Roblox `Humanoid:MoveTo()` physics on large crowds.
- **Server authority:** The server owns every colony mutation. Possessed movement is client-predicted but validated by the server (speed and walkability checks).

---

## 3. Core Systems Specification

### 3.1 Colonist AI, Needs & Job Priority Matrix (`ColonistAIService`)

- Each colonist has **Skills** (Gathering, Crafting, Farming, Building, Arcana), **Needs** (Hunger, Warmth, Sleep, Mana), and **Traits**.
- **Autonomous Task Loop:**
  1. Check critical needs first (e.g., if `Hunger < 25%` or `Warmth < 20%`, pause work to eat or stand near a hearth).
  2. Otherwise, scan open Work Orders (designated harvest zones, blueprint construction, crafting queues, hauling items to stockpiles) sorted by the player's Job Priority Matrix.
- **Generations & Hiring:** Colonists age and can marry/have children over long playtimes, or players can hire temporary/permanent workers and mages via the Clan Inn.

### 3.1a Equipment & Attributes (`EquipmentService`, later milestone)

- Every colonist has equipment slots: **Head**, **Body**, **Tool**, **Weapon**, **Accessory**.
- Gear is crafted at the Workbench / Kiln / Arcane Altar or found in the mines and on event islands.
- Each piece changes attributes, for example:
  - Tools: Stone Axe (+25% chopping speed), Copper Pickaxe (+30% mining, can break iron veins), Fishing Rod (enables fishing).
  - Clothing: Fur Coat (+Warmth in winter), Straw Hat (+mood in summer), Leather Boots (+move speed).
  - Weapons: Spear, Bow, Mage Staff (boosts spell power for awakened Mages).
  - Accessories: Lucky Charm, Mana Pendant (+Mana regen).
- Equipped gear is visible on the colonist's pixel sprite (hats, coats, tools in hand).
- AI colonists auto-equip the best tool for their current job when one is in the stockpile; the player can lock gear per colonist from the Clan panel.

### 3.1b Relationships, Marriage & Divorce (`RelationshipService`, later milestone)

- Every pair of colonists tracks **Familiarity**: in-game days they have known each other, plus an **Affinity** score that rises from working, eating and sleeping near each other.
- Two colonists can only **marry** after knowing each other for at least **7 in-game weeks** (49 days) and with high enough Affinity.
- Married couples can have children over time (Generations).
- Couples can **divorce** (low Affinity, bad traits, arguments). A divorced couple can no longer have children together, so the family line stops there unless someone remarries.
- More rules (jealousy, remarriage cooldowns, inheritance of traits) will be designed later.

### 3.1c Refugees, Loyalty & Betrayal (`RefugeeService`)

- **Random arrivals:** survivors and refugees show up at the island at random times asking to join. Once per in-game day the game rolls a base chance (~5–8%), raised by food surplus, free beds, colony mood and reputation, and lowered in winter. A pity timer guarantees someone shows up at least every ~2 seasons.
- **Accept or turn away:** an arrival card shows the newcomer's name, visible skills and traits. The player accepts or rejects.
- **Founders are loyal:** the 5 starting villagers can never betray the clan.
- **Refugees can:** each refugee has a hidden **Loyalty** (0–100) and a hidden trait. Most are honest; a few are Thief, Spy or Saboteur. Hidden traits are revealed gradually over time and faster with high Arcana in the colony.
- **Loyalty goes up** when they are fed, housed, rested, make friends or marry; **goes down** with hunger, overwork, cold and being ignored.
- **Betrayal:** low Loyalty plus a bad hidden trait can lead to stealing from the stockpile and running away, sabotaging buildings, or opening the gates during a raid.
- **Probation:** new refugees can't be put on Guard or awakened as Mages until they are trusted (Loyalty above a threshold or a set number of days).

### 3.2 Play Mode / Manual Control (`PossessionService`)

- Select a colonist in the Clan panel (or click them on the map) and press **Play**.
- The colonist leaves the AI loop and follows the player's input (WASD / arrow keys / mobile thumbstick). The camera follows them.
- **E** gathers the resource node in front of the colonist (no zone designation needed) or picks up a ground item. Carried items are deposited automatically when walking onto a stockpile tile.
- **Release** (or pressing Play on another colonist) returns the colonist to the AI.
- Needs keep ticking while possessed; the player is warned when hunger or sleep is low.
- Later: in mines and event islands, the possessed colonist is the player's avatar.

### 3.3 Resource Chains & "Idea" Unlock Progression

- **Progression Mechanic:** Instead of a static tech tree, collecting a threshold of a resource unlocks new recipes ("Ideas"), e.g. gathering `20 Stone + 10 Wood` unlocks Stone Hearth and Simple Bow; mining `15 Mana Crystals` unlocks Arcane Altar.
- **Resource Tiers:**
  - **Basic (island surface):** Wood, Stone, Berries, Fish, Reeds, Clay.
  - **Deep (mines only):** Iron Ore, Copper, Gold Ore, Gems.
  - **Refined:** Iron Ingots, Charcoal, Cut Stone, Preserved Food (Dried Mushrooms/Meat for Winter).
  - **Arcane:** Mana Crystals, Enchanted Runes, Spell Tomes.

### 3.4 The Twist: Elemental Mages & Magic System (`MagicAndCombatService`)

Players awaken colonists at an Arcane Altar into specialized Mages. Mages bridge colony survival and combat:

- **Pyromancer (Fire):**
  - *Colony Utility:* Radiates passive heat (keeps nearby rooms warm in Winter without burning wood) and speeds up smelting at forges.
  - *Combat Spell:* Fireball / Flame Wall to incinerate raiding monsters or enemy siege units.
- **Cryomancer (Ice):**
  - *Colony Utility:* Freezes water jugs on demand to create Cold Storage / Freezer Rooms so food never spoils in Summer.
  - *Combat Spell:* Frost Nova to slow and freeze invading raiders.
- **Geomancer (Earth):**
  - *Colony Utility:* Doubles stone/iron mining yield and repairs damaged stone walls automatically.
  - *Combat Spell:* Stone Spike / Earth Barricade to block choke points during raids.
- **Biomancer (Nature/Healing):**
  - *Colony Utility:* Accelerates crop growth rates and harvests medicinal herbs.
  - *Combat Spell:* Rejuvenation Aura to heal wounded colonists and tame guardian beasts.

### 3.5 Seasons, Temperature & Raid Threats (`WorldSimService`)

- **4-Season Cycle** (each season lasts `10 in-game days`, ~15–20 real minutes per full year):
  - **Spring & Summer:** Ideal for farming, expanding buildings, and dispatching trade caravans.
  - **Autumn:** Harvest rush; leaves fall and temperatures begin dropping.
  - **Winter:** Crops stop growing, outdoor water freezes into ice, colonists require warm clothing and indoor hearths, and Corrupted Mana Beasts / Bandit Clans raid the colony.

### 3.6 Clans, Shared Islands, Trade & Betrayal Diplomacy (`ClanDiplomacyService`)

- **Clan size:** up to **12 players** per clan for the prototype.
- **Shared island:** once players join one clan, their colonies merge onto one shared island (one island save keyed by `ClanId`). Each member keeps their own colonists; stockpiles can be personal or clan-shared.
- **Member trading:** clan members trade items directly (trade window with both sides confirming).
- **Trade Caravans:** Building a Clan Inn / Trade Post lets clans send automated or escorted pixel caravans to allied clans to trade surplus food, weapons, or Mana Crystals.
- **Clan Leveling (Lv. 1 – Lv. 10) & Betrayal Penalty:**
  - Completing cross-clan trades increases Alliance Affinity / Clan Level.
  - If a Clan Leader breaks an active Alliance Pact early:
    - Clans with more than 3 officers trigger a 60-second Council Vote in UI/Chat (80% equal officer weight, 20% leader/colony power weight).
    - Upon breaking the pact, the betraying clan chooses either:
      1. **Pay Betrayal Fine** (scales up to 100,000,000 Gold at Level 10; if balance drops below `0`, colonists suffer a -40% Work Speed & Combat Morale Debt Debuff until repaid).
      2. **Enforced Truce Lock** (`0` Gold fine, but both clans are locked from raiding or sabotaging each other for a long truce timer).

### 3.7 Mines with Floors (`MineService`)

- Each island has a **Mine Entrance**. The mine is a stack of floors, like classic farm-sim mines.
- Every floor is its own Roblox place; moving to the next floor teleports the party (TeleportService, reserved servers per clan/party).
- Iron, copper, gold ore and gems only spawn in the mines; deeper floors have rarer ores and tougher monsters.
- Items carried out of the mine return to the island stockpile through the teleport data / DataStore hand-off.

### 3.8 Seasonal Events (`EventService`)

- Events run once a month or on themed dates (for example a Winter Festival in December).
- During an event a **huge event island** opens (for example a snow island). Players enter with a possessed colonist.
- PvP is allowed between clans and players on the event island.
- A monster gauntlet leads to the summit, where rare loot waits (for example a **Dragon Egg** that can later hatch into a dragon companion).
- Players are free to gather event resources or explore the island's caves instead of climbing.

### 3.9 Sea Expeditions, Ships & Pirates (`ExpeditionService`)

- **Dock & ships:** once the clan has a Dock and enough wood/iron, players build a small boat to explore nearby islands, then upgrade to sturdier ships for longer routes (more cargo, more crew, more hull HP).
- **Sea hazards:** routes between islands can hit storms and reefs (cargo loss, hull damage, delays).
- **Pirates (later phase):** pirate ships can intercept a voyage and loot cargo. Players can strike back at pirate fleets and pirate lairs for rare loot and magic blueprints.

### 3.10 Recruiting New Villagers on Other Islands

Two routes, so play style depends on the clan and its mages:

- **Voluntary (diplomatic / cozy route):** some islands have locals, refugees or special NPCs. If the player's colony has surplus food, high mood, or good reputation / political power, some of them choose to move to the colony.
- **Conquest route:** send a squad plus a Hero/Mage to take the island. Conquered villagers start with low morale and need time to adapt; treated badly, they may run away or revolt.

### 3.11 Island Archetypes

Each destination island has a fixed **theme** with a randomized layout and loot inside it, so islands feel distinct but replayable:

- **Settler island:** villagers and refugees to recruit (voluntary or conquest).
- **Mana island:** rich in mana crystals and rare harvests; a PvP hotspot.
- **Pirate lair:** pirate base guarding rare loot and magic blueprints.
- **Resource islands:** forest, quarry, fishing or fertile farm islands.

### 3.12 Island PvP

- When a server holds several player colonies, special resource islands become contested hot spots.
- Tactics: race to build an outpost first, blockade sea lanes, and use mage spells in island clashes.

---

### 3.13 UI Layout (from the user's mockup, 2026-12-01)

Warm parchment panels with dark wood frames, pixel font, dark forest map behind.

- **Top bar (left):** season + day (sprout icon), temperature (thermometer), then one counter per key resource: Wood, Stone, Clay, Berries, Mana crystal (cyan). One counter per resource, no duplicates.
- **Top right toast:** "New Idea: <name>" with the idea's icon when an Idea unlocks.
- **Left tool column:** Chop (axe), Mine (pickaxe), Forage (berries), Stockpile (crate), Cancel (red X).
- **Clan panel (centre, title tab "CLAN"):** one row per villager: portrait, name, current task (no quotes). Founders show a crown pin. Refugees on probation show a grey row, a PROBATION tag and a loyalty heart. Priority matrix columns: Gather, Craft, Farm, Build, Haul, Guard (1 = highest, "-" = off). The selected villager's row is bold. A probation refugee's Guard cell is locked (padlock).
- **Villager card (right):** big portrait, name, four need bars: Hunger (meat), Warmth (flame), Sleep (moon), Mana (cyan crystal). Skills box with exactly 5 rows: Gather, Craft, Farm, Build, Arcana. Trait tags (e.g. Green Thumb, Early Riser). Equipment slots: Head, Body, Tool, Weapon, Accessory.
- **Buttons under the card:** big green PLAY (take control), smaller RELEASE (hand back to AI).
- **Bottom hotbar:** stockpile items with counts, using the user's item icons.

## 4. Data Schema (`DataStoreService`)

```lua
export type ColonistData = {
    Id: string,
    Name: string,
    MageClass: "None" | "Pyromancer" | "Cryomancer" | "Geomancer" | "Biomancer",
    Skills: { [string]: number },      -- Gather, Craft, Farm, Build, Arcana
    Priorities: { [string]: number },  -- Gather, Craft, Farm, Build, Haul, Guard (1 = highest, 5 = lowest, 0 = disabled)
    Needs: { Hunger: number, Warmth: number, Sleep: number, Mana: number },
    Traits: { string },
    Age: number,
    Equipment: { [string]: string }?,
    Origin: "Founder" | "Refugee",     -- founders never betray
    Loyalty: number?,                  -- refugees only, 0-100 (hidden)
    HiddenTrait: string?,              -- refugees only: Honest | Thief | Spy | Saboteur (revealed over time)
    JoinedDay: number?, -- slot (Head | Body | Tool | Weapon | Accessory) -> item id
    Relationships: { [string]: { Familiarity: number, Affinity: number, Status: string } }?, -- other colonist id -> bond; Status: Stranger | Friend | Partner | Spouse | Divorced
    GridX: number,
    GridY: number,
}

export type TileObjectData = {
    Id: string,
    Type: string, -- "WoodWall", "StoneHearth", "ArcaneAltar", "TradePost", "Bed", ...
    GridX: number,
    GridY: number,
    Health: number,
    Metadata: { [string]: any }?, -- e.g. Blueprint, Delivered, Progress, StoredItems, TargetTemperature
}

export type ColonySaveData = {
    Version: number,
    UserId: number,
    ColonyName: string,
    Gold: number,
    Gems: number, -- Premium currency
    UnlockedIdeas: { [string]: boolean },
    Colonists: { ColonistData },
    Buildings: { TileObjectData },
    Stockpile: { [string]: number }, -- ResourceName -> Quantity
    ClanId: string?,                 -- M4: clan membership; a clan shares one island
    Map: { Seed: number, Terrain: string, Resources: string }, -- one char per tile
    Zones: string,                   -- one char per tile (designations)
    GroundItems: { { Index: number, Item: string, Count: number } },
    GatheredTotals: { [string]: number }, -- lifetime totals that drive Idea unlocks
    NextId: number,
}
```

Later milestones add `IslandSaveData` keyed by `ClanId` (shared map + member list, max 12) and a `MineProgress` / `EventInventory` record per player.

---

## 5. Monetization Strategy (DevEx Friendly & Non-P2W)

1. **Colony Scenery & Biome Packs (GamePasses):** Unlock starting in unique pixel biomes (Mystic Redwood, Volcanic Highlands, Frozen Crystal Valley) with custom ambient music and tile sprites.
2. **Mage & Colonist Cosmetics (Crates / Shop):** Custom pixel robes, glowing staff/wand trails, familiar pets (pixel cats/owls that hunt rats and boost colonist mood), and custom Clan Banner emblems.
3. **Archmage Supporter Pass (Monthly Subscription / GamePass):**
   - Unlocks extra save slots for multiple colonies.
   - Custom colonist naming & appearance editor at game start.
   - +15% Clan Trade XP & priority caravan slots.
4. **Private Server Sandbox Tools:** Allows server owners to customize season length, raid difficulty, and host multiplayer Clan RP/Survival events.

---

## 6. Phased Milestones

The user's build order (revised 2026-12-01):

1. **Phase 1 — Home island:** `100x100` starting map, 5 starting villagers, gathering, basic building, job-priority AI, Play mode. (The first code drop used a 64x64 map and 4 villagers; both are single config values to change.)
2. **Phase 2 — Mages & exploration:** awakenable Mages and spells, Dock and exploration ships to small islands to find villagers and extra resources (voluntary recruiting first).
3. **Phase 3 — Conflict:** island PvP, conquest recruiting, storms/reefs and pirates (raids on cargo, attackable pirate lairs).

Later layers, in no fixed order yet: seasons & temperature, clans of 12 with shared islands and trade/betrayal, multi-floor mines, seasonal event islands, relationships & generations, equipment.

### Original milestone list (for reference)

1. **Milestone 1 (Core Grid & Colony Rendering):** `PixelMapRenderer.luau` (`64x64` tile island, cozy procedural pixel art, `ResampleMode = Pixelated`), `DataService.luau`, and drag-select work zones (`ZoneAndBuildController.luau`).
2. **Milestone 2 (Colony AI & Resource Chain):** `ColonistAIService.luau` with the Job Priority Matrix, hauling to stockpiles, hunger/sleep needs, blueprint construction, the automatic "Idea" unlock system, and **Play mode** (`PossessionService.luau`).
3. **Milestone 3 (Seasons, Temperature & Elemental Mages):** 4-season weather/temperature simulation (`WorldSimService.luau`) and awakenable Mages with utility and combat spells.
4. **Milestone 4 (Clans of 12, Shared Island, Trade & Betrayal):** `ClanDiplomacyService.luau` (clan membership, shared island, member trading, caravans, Clan Levels 1–10, Council Voting, Debt/Truce penalties) and `MonetizationService.luau`.
5. **Milestone 5 (Mines):** `MineService.luau` with multi-floor mines, one place per floor, deep ores.
6. **Milestone 6 (Seasonal Events):** `EventService.luau` with the event island, PvP, monster gauntlet and Dragon Egg loot.
7. **Milestone 7 (Relationships, Generations & Equipment):** `EquipmentService.luau` (gear slots, attribute modifiers, visible gear) and `RelationshipService.luau` with familiarity, 7-week marriage rule, divorce, children and ageing.
