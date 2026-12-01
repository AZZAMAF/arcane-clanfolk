--!strict
-- Global tuning values shared by server and client.

local GameConfig = {}

GameConfig.GridSize = 100 -- the home island is GridSize x GridSize tiles
GameConfig.TilePixels = 16 -- every tile is drawn as a 16x16 pixel-art sprite
GameConfig.TickRate = 4 -- server AI decisions per second (PRD: 2-4 Hz)
GameConfig.ColonistSpeed = 3.2 -- tiles per second
GameConfig.CarryCapacity = 10
GameConfig.StartingColonists = 5 -- the founders (never betray, PRD 3.1c)
-- Founders' trade outfits, in order. Outfit picks the character art until a mage class takes over.
GameConfig.FounderOutfits = { "Lumberjack", "Miner", "Farmer", "Lumberjack", "Farmer" }
GameConfig.AutosaveSeconds = 120
GameConfig.MaxBuildings = 400
GameConfig.SaveVersion = 2

GameConfig.Needs = {
	HungerDecayPerSecond = 100 / 420, -- full -> empty in 7 minutes
	SleepDecayPerSecond = 100 / 600, -- full -> empty in 10 minutes
	HungerThreshold = 25, -- below this the colonist goes to eat (PRD 3.1)
	SleepThreshold = 20,
	WarmthThreshold = 20, -- used from Milestone 3 (WorldSimService)
	HungerCritical = 10, -- below this current work is interrupted
	SleepCritical = 6,
	SleepRecoverBed = 100 / 45,
	SleepRecoverGround = 100 / 80,
	EatSeconds = 1.5,
}

-- Columns of the Job Priority Matrix, left to right. When two jobs share the same
-- priority number the one further left wins.
GameConfig.JobTypes = { "Gather", "Craft", "Farm", "Build", "Haul", "Guard" } -- order from the user's UI mockup
-- Jobs with live work orders in this build. The rest are stored and shown, and get
-- work orders in later milestones.
GameConfig.ActiveJobs = { Build = true, Gather = true, Haul = true } :: { [string]: boolean }
GameConfig.DefaultPriority = 3
GameConfig.MaxPriority = 5
GameConfig.SkillNames = { "Gather", "Craft", "Farm", "Build", "Arcana" }

export type TerrainDef = { Name: string, Walkable: boolean, Layer: number }
-- Layer decides which terrain "overhangs" its neighbour when drawing soft edges.
GameConfig.Terrain = {
	W = { Name = "Water", Walkable = false, Layer = 0 },
	S = { Name = "Sand", Walkable = true, Layer = 1 },
	R = { Name = "Camp Dirt", Walkable = true, Layer = 2 },
	D = { Name = "Gravel", Walkable = true, Layer = 3 },
	Y = { Name = "Dry Grass", Walkable = true, Layer = 4 },
	G = { Name = "Grass", Walkable = true, Layer = 5 },
	K = { Name = "Cliff", Walkable = false, Layer = 5 },
} :: { [string]: TerrainDef }

export type ZoneKindDef = { Code: string, DisplayName: string, Color: Color3, Order: number }
GameConfig.ZoneKinds = {
	Chop = { Code = "C", DisplayName = "Chop", Color = Color3.fromRGB(232, 150, 64), Order = 1 },
	Mine = { Code = "M", DisplayName = "Mine", Color = Color3.fromRGB(120, 170, 230), Order = 2 },
	Forage = { Code = "F", DisplayName = "Forage", Color = Color3.fromRGB(240, 110, 150), Order = 3 },
	Stockpile = { Code = "S", DisplayName = "Stockpile", Color = Color3.fromRGB(250, 214, 92), Order = 4 },
} :: { [string]: ZoneKindDef }

GameConfig.ZoneCodeToKind = { C = "Chop", M = "Mine", F = "Forage", S = "Stockpile" } :: { [string]: string }

GameConfig.Empty = "." -- "no resource" / "no zone" marker in the per-tile strings

-- Play mode (manual control of one colonist)
GameConfig.Possession = {
	SendRate = 10, -- client position updates per second
	SpeedTolerance = 1.35, -- server accepts up to this multiple of the normal speed
	InteractSeconds = 0.6, -- E press cooldown
}

return GameConfig
