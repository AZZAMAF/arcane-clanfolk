--!strict
-- Shared data shapes. Save data (DataStore) and network payloads both live here so the
-- server and client agree on them.

export type MageClass = "None" | "Pyromancer" | "Cryomancer" | "Geomancer" | "Biomancer"

export type Relationship = { Familiarity: number, Affinity: number, Status: string }

export type Needs = { Hunger: number, Warmth: number, Sleep: number, Mana: number, Thirst: number, Health: number }

export type ColonistData = {
	Id: string,
	Name: string,
	MageClass: MageClass,
	Skills: { [string]: number }, -- Gather, Craft, Farm, Build, Arcana (0-10, fractional = progress)
	Priorities: { [string]: number }, -- Gather, Craft, Farm, Build, Haul, Guard. 1 = highest, 5 = lowest, 0 = disabled
	Needs: Needs, -- 0-100
	Traits: { string },
	Age: number,
	Outfit: string?, -- legacy starting outfit; no longer picks the art (Job does, REVISIONS #9)
	Job: string?, -- player-chosen job (GameConfig.JobTypes) or nil for "Any"
	Level: number?, -- 1..GameConfig.Levels.Max
	XP: number?, -- toward the next level
	Origin: string?, -- Founder | Refugee | Recruit (PRD 3.1c). Founders never betray.
	-- Milestone 7: slot (Head | Body | Tool | Weapon | Accessory) -> item id. Gear modifies skills/needs.
	Equipment: { [string]: string }?,
	-- slot -> true when the player equipped it by hand; auto-equip leaves locked slots alone
	EquipmentLocked: { [string]: boolean }?,
	Cosmetics: { [string]: string }?, -- slot -> cosmetic id or "None" (CosmeticsConfig)
	-- Milestone 7: other colonist id -> bond. Status: Stranger | Friend | Partner | Spouse | Divorced.
	-- Marriage needs Familiarity >= 49 in-game days (7 weeks); divorced pairs can't have children.
	Relationships: { [string]: Relationship }?,
	GridX: number,
	GridY: number,
}

export type TileObjectData = {
	Id: string,
	Type: string, -- BuildingsConfig key
	GridX: number,
	GridY: number,
	Health: number,
	-- Blueprint: boolean, Delivered: {[item]: number}, Progress: number (seconds of work done)
	Metadata: { [string]: any }?,
}

export type GroundItemData = { Index: number, Item: string, Count: number }

export type MapData = {
	Seed: number,
	Terrain: string, -- one GameConfig.Terrain code per tile
	Resources: string, -- one ResourceNodes code per tile ("." = none)
}

-- Research Table state (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
export type ResearchActive = { Id: string, Paid: { [string]: number }, Mission: number, Work: number }
export type ResearchState = { Completed: { [string]: boolean }, Active: ResearchActive? }
export type CraftEntry = { Recipe: string, Count: number }

export type ColonySaveData = {
	Version: number,
	UserId: number,
	ColonyName: string,
	Gold: number,
	Gems: number, -- premium currency
	Unlocked: { [string]: boolean }, -- building and recipe ids available (ResearchConfig)
	Research: ResearchState,
	CraftQueue: { CraftEntry },
	TamedAnimals: { TamedAnimalData }?, -- wild animals the clan tamed (AnimalService)
	Crops: { CropData }?, -- crops growing on fields (FarmingService)
	Colonists: { ColonistData },
	Buildings: { TileObjectData },
	Stockpile: { [string]: number },
	ClanId: string?, -- Milestone 4: a clan of up to 12 players shares one island
	Map: MapData,
	Zones: string, -- one zone code per tile ("." = none)
	GroundItems: { GroundItemData },
	GatheredTotals: { [string]: number }, -- lifetime gathered totals (statistics)
	NextId: number,
	Day: number?, -- in-game day, starts at 1
	Clock: number?, -- time of day, 0 (dawn) to 1
}

-- Network payloads ---------------------------------------------------------------

export type ColonistView = {
	Id: string,
	Name: string,
	X: number,
	Y: number,
	State: string, -- Idle | Moving | Working | Sleeping | Downed | Possessed
	Activity: string,
	CarryItem: string?,
	CarryCount: number,
	Needs: Needs,
	Priorities: { [string]: number },
	Skills: { [string]: number },
	Traits: { string },
	MageClass: string,
	Outfit: string,
	Job: string?,
	Level: number,
	Origin: string,
	Equipment: { [string]: string }, -- slot -> item id
	EquipmentLocked: { [string]: boolean },
	Cosmetics: { [string]: string },
	Age: number,
	PossessedBy: number?, -- UserId while in Play mode
	Progress: number, -- 0..1 progress of the current work, for the little work bar
}

export type WolfView = { Id: string, X: number, Y: number, State: string, Health: number?, MaxHealth: number? } -- State: Hunt | Bite | Flee | Leave

-- Kind: cow | sheep | deer. State: Idle | Graze | Rest | Walk | Run | Alert
export type AnimalView = { Id: string, Kind: string, X: number, Y: number, State: string, Tamed: boolean?, Health: number?, MaxHealth: number? }
export type TamedAnimalData = { Kind: string, X: number, Y: number }
-- a field crop; Kind nil in a delta means the crop on that tile is gone
export type CropView = { Index: number, Kind: string?, Stage: number }
export type CropData = { Index: number, Kind: string, Stage: number, Grow: number }

export type TileChange = { Index: number, Code: string }

export type BuildingChange = { Id: string, Building: TileObjectData? } -- Building nil = removed

export type ColonySnapshot = {
	ColonyName: string,
	Gold: number,
	Terrain: string,
	Resources: string,
	Zones: string,
	Buildings: { TileObjectData },
	GroundItems: { GroundItemData },
	Stockpile: { [string]: number },
	GatheredTotals: { [string]: number },
	Unlocked: { [string]: boolean },
	Research: ResearchState,
	CraftQueue: { CraftEntry },
	Colonists: { ColonistView },
	Wolves: { WolfView },
	Animals: { AnimalView }?,
	Crops: { CropView }?,
	Day: number,
	Clock: number,
}

export type ColonyDelta = {
	Colonists: { ColonistView }?,
	Resources: { TileChange }?,
	Zones: { TileChange }?,
	Buildings: { BuildingChange }?,
	GroundItems: { GroundItemData }?, -- Count 0 = removed
	Stockpile: { [string]: number }?,
	GatheredTotals: { [string]: number }?,
	Unlocks: { string }?, -- building and recipe ids unlocked this tick
	Research: ResearchState?, -- sent whenever research state changes
	CraftQueue: { CraftEntry }?, -- sent whenever the craft queue changes
	Notices: { string }?,
	Wolves: { WolfView }?, -- sent every tick while wolves are out, and once empty when they leave
	Animals: { AnimalView }?, -- sent every tick while any wild animal is alive
	Crops: { CropView }?, -- crops that changed this tick
	Day: number?,
	Clock: number?,
}

return {}
