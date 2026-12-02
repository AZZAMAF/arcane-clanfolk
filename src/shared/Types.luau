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
	Outfit: string?, -- Lumberjack | Miner | Farmer: picks the character art (mage class overrides it)
	Origin: string?, -- Founder | Refugee | Recruit (PRD 3.1c). Founders never betray.
	-- Milestone 7: slot (Head | Body | Tool | Weapon | Accessory) -> item id. Gear modifies skills/needs.
	Equipment: { [string]: string }?,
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

export type ColonySaveData = {
	Version: number,
	UserId: number,
	ColonyName: string,
	Gold: number,
	Gems: number, -- premium currency
	UnlockedIdeas: { [string]: boolean },
	Colonists: { ColonistData },
	Buildings: { TileObjectData },
	Stockpile: { [string]: number },
	ClanId: string?, -- Milestone 4: a clan of up to 12 players shares one island
	Map: MapData,
	Zones: string, -- one zone code per tile ("." = none)
	GroundItems: { GroundItemData },
	GatheredTotals: { [string]: number }, -- lifetime totals that drive Idea unlocks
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
	Origin: string,
	Equipment: { [string]: string }, -- slot -> item id
	PossessedBy: number?, -- UserId while in Play mode
	Progress: number, -- 0..1 progress of the current work, for the little work bar
}

export type WolfView = { Id: string, X: number, Y: number, State: string } -- State: Hunt | Bite | Flee | Leave

-- Kind: cow | sheep | deer. State: Idle | Graze | Rest | Walk | Run | Alert
export type AnimalView = { Id: string, Kind: string, X: number, Y: number, State: string }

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
	UnlockedIdeas: { [string]: boolean },
	Colonists: { ColonistView },
	Wolves: { WolfView },
	Animals: { AnimalView }?,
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
	Ideas: { string }?, -- newly unlocked idea ids
	Notices: { string }?,
	Wolves: { WolfView }?, -- sent every tick while wolves are out, and once empty when they leave
	Animals: { AnimalView }?, -- sent every tick while any wild animal is alive
	Day: number?,
	Clock: number?,
}

return {}
