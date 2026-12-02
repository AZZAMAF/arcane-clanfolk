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
GameConfig.SaveVersion = 3 -- 3: Research Table replaced Ideas (DataService migrates)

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
	ThirstDecayPerSecond = 100 / 360, -- full -> empty in 6 minutes
	ThirstThreshold = 30, -- below this the colonist goes to drink
	ThirstCritical = 10, -- below this current work is interrupted
	DrinkSeconds = 2,
	-- Health: lost to wolf bites, regained slowly. At 0 a villager is downed (not dead):
	-- they lie still until Health is back to DownedRecoverTo.
	HealthRegenPerSecond = 100 / 240,
	HealthRegenDownedPerSecond = 100 / 90,
	DownedRecoverTo = 35,
}

-- Night wolves (docs/REVISIONS.md #3). They come in at dusk from the shore, hunt villagers
-- who are away from a fire, and run back off at dawn.
GameConfig.Wolves = {
	BaseCount = 3,
	ExtraCount = 5, -- added when the clan has more than BigClanSize villagers
	BigClanSize = 10,
	Speed = 3.6, -- tiles per second (villagers walk 3.2)
	SpawnMinDistance = 26, -- tiles from the campfire
	-- Tiles (manhattan) around a lit fire that wolves won't step into or hunt in. Kept small
	-- so only villagers sitting right at the fire are safe; the starter tents (3-4 tiles out)
	-- are not, so sleepers can be bitten (docs/REVISIONS.md #7).
	FireFearRadius = 2,
	BiteRange = 1.1,
	BiteDamage = 12,
	BiteCooldown = 1.6,
	RepathSeconds = 1,
	Health = 60,
	ThreatRadius = 6, -- villagers within this many tiles of a wolf run to the fire
	FleeAfterHurt = 3, -- seconds a hit wolf backs off
}

-- Wild animals (docs/REVISIONS.md #13). They roam grass at least MinCampDistance tiles from
-- the campfire, run from villagers and wolves inside FearRadius, and drop Meat raw meat
-- when hunted in Play mode (bare-hand swing does Possession.WolfDamage). Speeds are tiles
-- per second (villagers walk 3.2). Herds refill one animal per kind every RespawnSeconds.
GameConfig.Animals = {
	MinCampDistance = 12,
	FleeDistance = 10, -- tiles a scared animal tries to put between itself and the threat
	RespawnSeconds = 90,
	-- Minecraft-style luring (REVISIONS #14): the villager you play, carrying a Kind's
	-- LureItem, draws animals within LureRadius after them; E with it tames the animal.
	LureRadius = 8,
	TamedRoam = 10, -- tamed animals stroll within this many tiles of the campfire
	Kinds = {
		cow = { DisplayName = "cow", Count = 4, Health = 75, Meat = 6, WalkSpeed = 1.2, RunSpeed = 3.0, FearRadius = 3, PanicSeconds = 3, RestChance = 0.2, AlertFirst = false, LureItem = "Wheat" },
		sheep = { DisplayName = "sheep", Count = 5, Health = 40, Meat = 3, WalkSpeed = 1.3, RunSpeed = 3.3, FearRadius = 4, PanicSeconds = 3, RestChance = 0, AlertFirst = false, LureItem = "Wheat" },
		deer = { DisplayName = "deer", Count = 4, Health = 45, Meat = 4, WalkSpeed = 1.6, RunSpeed = 4.4, FearRadius = 7, PanicSeconds = 4, RestChance = 0, AlertFirst = true, LureItem = "Carrot" },
	} :: { [string]: { DisplayName: string, Count: number, Health: number, Meat: number, WalkSpeed: number, RunSpeed: number, FearRadius: number, PanicSeconds: number, RestChance: number, AlertFirst: boolean, LureItem: string } },
}

-- Day & night (MVP survival loop). Clock runs 0 -> 1 per day: 0 is dawn, night starts at
-- NightStart and lasts to the end of the day.
GameConfig.DayNight = {
	DayLength = 300, -- real seconds per in-game day (night is the last 35%: ~105 s)
	NightStart = 0.65,
	StartClock = 0.05, -- new colonies start just after dawn
	WarmthNightDecay = 100 / 140, -- warmth lost per second outside at night
	WarmthDayRecover = 100 / 90, -- warmth regained per second in daylight
	WarmthFireRecover = 100 / 10, -- warmth regained per second next to a heat source
	WarmthShelterRecover = 100 / 60, -- warmth regained per second sleeping in a tent or bed
	HeatRadius = 3, -- tiles (manhattan) around a heat source that count as "by the fire"
	NightSleepBelow = 70, -- at night villagers turn in once Sleep is below this
	SeekWarmthAtNight = 45, -- at night villagers go to the fire below this warmth
	HeatSources = { Campfire = true, StoneHearth = true } :: { [string]: boolean },
}

-- Starter work: when almost nothing is marked, the camp marks the nearest trees, bushes
-- and rocks itself so a new clan gets going without the player knowing the tools yet.
GameConfig.AutoZones = {
	Enabled = true,
	CheckSeconds = 15,
	RefillBelow = 2, -- only refill a kind when fewer than this many of its nodes are marked
	Targets = { Chop = 6, Forage = 4, Mine = 3 } :: { [string]: number },
	Radius = 18, -- tiles from the campfire
}

-- Columns of the Job Priority Matrix, left to right. When two jobs share the same
-- priority number the one further left wins.
GameConfig.JobTypes = { "Gather", "Craft", "Farm", "Build", "Haul", "Guard" } -- order from the user's UI mockup
-- Jobs with live work orders in this build. The rest are stored and shown, and get
-- work orders in later milestones.
GameConfig.ActiveJobs = { Build = true, Gather = true, Haul = true } :: { [string]: boolean }
GameConfig.DefaultPriority = 3
GameConfig.MaxPriority = 5
-- Villager level (REVISIONS #10): every skill gain also gives XpPerSkill * gain XP; level n
-- needs XpBase + n * XpStep XP. At ClassLevel a villager takes the class of their best skill.
GameConfig.Levels = { Max = 20, XpPerSkill = 100, XpBase = 40, XpStep = 20, ClassLevel = 10 }
GameConfig.ClassBySkill = { Farm = "Biomancer", Gather = "Geomancer", Craft = "Cryomancer", Build = "Pyromancer", Arcana = "Pyromancer" } :: { [string]: string }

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
	-- fields (REVISIONS #15): villagers with Farm priority sow seeds here and reap ripe crops
	FieldWheat = { Code = "W", DisplayName = "Wheat field", Color = Color3.fromRGB(226, 196, 90), Order = 5 },
	FieldCarrot = { Code = "R", DisplayName = "Carrot field", Color = Color3.fromRGB(236, 128, 52), Order = 6 },
} :: { [string]: ZoneKindDef }

GameConfig.ZoneCodeToKind = { C = "Chop", M = "Mine", F = "Forage", S = "Stockpile", W = "FieldWheat", R = "FieldCarrot" } :: { [string]: string }

-- Crops grown on fields: sowing takes one Seed from the stockpile; the crop grows through
-- Stages (1..4) every StageSeconds; reaping a ripe crop drops Yield items plus SeedBack seeds.
GameConfig.Crops = {
	wheat = { Field = "FieldWheat", Seed = "WheatSeeds", Item = "Wheat", Yield = 3, SeedBack = 1, StageSeconds = 55, SowSeconds = 2.5, ReapSeconds = 3 },
	carrot = { Field = "FieldCarrot", Seed = "CarrotSeeds", Item = "Carrot", Yield = 3, SeedBack = 1, StageSeconds = 45, SowSeconds = 2.5, ReapSeconds = 3 },
} :: { [string]: { Field: string, Seed: string, Item: string, Yield: number, SeedBack: number, StageSeconds: number, SowSeconds: number, ReapSeconds: number } }
GameConfig.CropStages = 4

GameConfig.Empty = "." -- "no resource" / "no zone" marker in the per-tile strings

-- Sounds from the Roblox audio library (SoundController). Id 0 = silent until filled in.
-- To fill one: Studio > Toolbox > Marketplace > Audio, search, right-click a sound by the
-- "Roblox" creator (always public) > Copy Asset ID, paste the number below.
GameConfig.Sounds = {
	Chop = { Id = 1911987235, Volume = 0.5 }, -- Chopping wood Sound effect
	Mine = { Id = 3417831369, Volume = 0.5 }, -- Hammer hit
	Forage = { Id = 5108956689, Volume = 0.4 }, -- Leaves Rustling
	Build = { Id = 9125672726, Volume = 0.5 }, -- Sledge hammer hits
	WolfHowl = { Id = 89079094196786, Volume = 0.6 }, -- Wolf howl
	WolfBite = { Id = 136719425708947, Volume = 0.6 }, -- Wolf_Bite
	Notice = { Id = 98967994281548, Volume = 0.3 }, -- Pop-Up
	Unlock = { Id = 136993031050456, Volume = 0.6 }, -- SuccessSfx
	MusicDay = { Id = 9112831284, Volume = 0.25 }, -- Morning Birds 1
	MusicNight = { Id = 179507208, Volume = 0.25 }, -- Night Ambience
	Ocean = { Id = 137826155053556, Volume = 0.5 }, -- Ocean waves on the beach; louder the more sea and sand is on screen
} :: { [string]: { Id: number, Volume: number } }

-- Play mode (manual control of one colonist)
GameConfig.Possession = {
	SendRate = 10, -- client position updates per second
	SpeedTolerance = 1.35, -- server accepts up to this multiple of the normal speed
	InteractSeconds = 0.6, -- E press cooldown
	WolfDamage = 25, -- an E swing at a wolf next to you
}

return GameConfig
