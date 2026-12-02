--!strict
-- ColonyService owns each player's live colony: the island map, zones, buildings,
-- ground items, stockpile and colonists. It is the only module that mutates colony
-- state, validates every client request, and streams batched deltas to the owner once
-- per simulation tick.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local Types = require(Shared:WaitForChild("Types"))
local GridMath = require(Shared:WaitForChild("GridMath"))
local MapGen = require(Shared:WaitForChild("MapGen"))
local Net = require(Shared:WaitForChild("Net"))
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local ResearchConfig = require(ConfigFolder:WaitForChild("ResearchConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local DataService = require(script.Parent.DataService)

local N = GameConfig.GridSize
local NN = N * N
local EMPTY = GameConfig.Empty

export type Carry = { Item: string, Count: number }

export type Job = {
	Kind: string, -- Gather | Haul | Build | Research | Craft | Eat | Drink | Sleep | Warm | Flee | Wander
	Phase: string,
	Key: string?, -- reservation key held while doing the job
	Target: number, -- tile index the colonist is heading to / working on
	BuildingId: string?,
	Item: string?, -- Haul: item; Craft: recipe whose materials the colonist holds
}

export type ColonistRuntime = {
	Data: Types.ColonistData,
	X: number,
	Y: number,
	State: string, -- Idle | Moving | Working | Sleeping | Possessed
	Activity: string,
	Path: { number }?,
	PathPos: number,
	PathTarget: number,
	PathAdjacent: boolean,
	Job: Job?,
	Carrying: Carry?,
	WorkLeft: number,
	WorkTotal: number,
	ThinkCooldown: number,
	PossessedBy: number?,
	LastInteract: number,
	LastMoveTime: number,
}

export type GroundStack = { Item: string, Count: number }

export type Wolf = {
	Id: string,
	X: number,
	Y: number,
	State: string, -- Hunt | Bite | Flee | Leave
	Health: number,
	TargetId: string?,
	Path: { number }?,
	PathPos: number,
	RepathIn: number,
	BiteIn: number,
	FleeUntil: number,
	HomeIndex: number, -- shore tile it came from and runs back to
}

-- A crop growing on a field tile (FarmingService). Stage 1..GameConfig.CropStages, Grow is
-- seconds into the current stage.
export type Crop = { Kind: string, Stage: number, Grow: number }

-- A wild animal (AnimalService). Lives in memory only, like wolves.
export type Animal = {
	Id: string,
	Kind: string, -- GameConfig.Animals.Kinds key: cow | sheep | deer
	X: number,
	Y: number,
	State: string, -- Idle | Graze | Rest | Walk | Run | Alert
	Health: number,
	Path: { number }?,
	PathPos: number,
	StateLeft: number, -- seconds until the animal picks its next idle behaviour
	ThreatCheck: number, -- seconds until it looks around for villagers and wolves again
	Tamed: boolean?, -- fed its lure food by a villager: stays near camp, saved
}

type Pending = {
	Resources: { Types.TileChange },
	Zones: { Types.TileChange },
	Buildings: { Types.BuildingChange },
	Ground: { [number]: boolean },
	StockpileDirty: boolean,
	Unlocks: { string }, -- building and recipe ids unlocked this tick
	ResearchDirty: boolean,
	CraftDirty: boolean,
	Crops: { number }, -- tile indices whose crop changed this tick
	Notices: { string },
}

export type Colony = {
	Player: Player,
	UserId: number,
	Save: Types.ColonySaveData,
	Terrain: { string },
	Resources: { string },
	Zones: { string },
	Buildings: { [string]: Types.TileObjectData },
	BuildingAt: { [number]: Types.TileObjectData },
	Ground: { [number]: GroundStack },
	Colonists: { ColonistRuntime },
	Reservations: { [string]: string },
	Unreachable: { [string]: number },
	Pending: Pending,
	StockpileCache: { number }?,
	Wolves: { Wolf },
	WolvesDirty: boolean, -- send the wolf list once more after the last one leaves
	Animals: { Animal },
	Crops: { [number]: Crop }, -- tile index -> growing crop (FarmingService)
	AnimalsDirty: boolean, -- send the animal list once more after the last one is gone
	ClientReady: boolean,
	RequestTokens: number,
	TokenTime: number,
}

local ColonyService = {}

local colonies: { [Player]: Colony } = {}
local loading: { [Player]: boolean } = {}

-- Starting data -------------------------------------------------------------------

local NAMES = {
	"Bram", "Isla", "Torvin", "Mira", "Edda", "Corin", "Wren", "Hale", "Senna", "Odo",
	"Lark", "Tamsin", "Rook", "Ylva", "Fenn", "Maren", "Pell", "Juno", "Asha", "Kestrel",
}
local TRAITS = { "Hardy", "Nimble", "Glutton", "Sleepyhead", "Diligent", "Lazy" }
local STARTING_STOCKPILE = { Berries = 16, Wood = 6 }

local function makeColonist(id: string, rng: Random, x: number, y: number, used: { [string]: boolean }, outfit: string): Types.ColonistData
	local name = NAMES[rng:NextInteger(1, #NAMES)]
	local guard = 0
	while used[name] and guard < 50 do
		name = NAMES[rng:NextInteger(1, #NAMES)]
		guard += 1
	end
	used[name] = true

	local priorities: { [string]: number } = {}
	for _, job in GameConfig.JobTypes do
		priorities[job] = GameConfig.DefaultPriority
	end
	return {
		Id = id,
		Name = name,
		MageClass = "None",
		Skills = {
			Gather = rng:NextInteger(2, 8),
			Craft = rng:NextInteger(1, 7),
			Farm = rng:NextInteger(1, 7),
			Build = rng:NextInteger(2, 8),
			Arcana = rng:NextInteger(0, 3),
		},
		Priorities = priorities,
		Needs = { Hunger = rng:NextInteger(70, 95), Warmth = 100, Sleep = rng:NextInteger(65, 95), Mana = 0, Thirst = rng:NextInteger(75, 95), Health = 100 },
		Traits = { TRAITS[rng:NextInteger(1, #TRAITS)] },
		Age = rng:NextInteger(15, 42), -- under 18 is a teen (CosmeticsConfig.TeenBelow)
		Outfit = outfit,
		Origin = "Founder",
		Equipment = {},
		EquipmentLocked = {},
		Relationships = {},
		GridX = x,
		GridY = y,
	}
end

function ColonyService.makeDefaultSave(userId: number, displayName: string): Types.ColonySaveData
	local seed = Random.new():NextInteger(1, 2 ^ 30)
	local terrain, resources = MapGen.generate(seed)
	local rng = Random.new(seed + 1)
	local center = N // 2
	local colonists = {}
	local used = {}
	-- founders stand around the campfire
	local spots = { { -1, 1 }, { 1, 1 }, { -1, -1 }, { 2, -1 }, { 0, 2 } }
	for i = 1, GameConfig.StartingColonists do
		local spot = spots[(i - 1) % #spots + 1]
		local outfit = GameConfig.FounderOutfits[(i - 1) % #GameConfig.FounderOutfits + 1]
		colonists[i] = makeColonist("c" .. i, rng, center + spot[1], center + spot[2], used, outfit)
	end
	-- the starting camp: two tents, a campfire, the supply chest and a stockpile
	local buildings: { Types.TileObjectData } = {}
	local function camp(kind: string, dx: number, dy: number)
		local def = BuildingsConfig[kind]
		table.insert(buildings, {
			Id = "b" .. tostring(#buildings + 1),
			Type = kind,
			GridX = center + dx,
			GridY = center + dy,
			Health = def.MaxHealth,
			Metadata = nil,
		})
	end
	camp("Tent", -2, -2)
	camp("Tent", 1, -2)
	camp("Campfire", 0, 0)
	camp("Chest", 2, 0)
	local zones = table.create(NN, EMPTY)
	for zx = -3, -1 do
		for zy = 2, 3 do
			zones[GridMath.toIndex(center + zx, center + zy)] = "S"
		end
	end
	local unlocked: { [string]: boolean } = {}
	for _, id in ResearchConfig.StartingUnlocks do
		unlocked[id] = true
	end
	return {
		Version = GameConfig.SaveVersion,
		UserId = userId,
		ColonyName = displayName .. "'s Clan",
		Gold = 0,
		Gems = 0,
		Unlocked = unlocked,
		Research = { Completed = {} },
		CraftQueue = {},
		Colonists = colonists,
		Buildings = buildings,
		Stockpile = table.clone(STARTING_STOCKPILE),
		ClanId = nil,
		Map = { Seed = seed, Terrain = terrain, Resources = resources },
		Zones = table.concat(zones),
		GroundItems = {},
		GatheredTotals = {},
		NextId = GameConfig.StartingColonists + #buildings + 1,
		Day = 1,
		Clock = GameConfig.DayNight.StartClock,
	}
end

-- Where the camp is: the first campfire, else the map centre.
function ColonyService.campCenter(colony: any): number
	for _, b in colony.Buildings do
		if b.Type == "Campfire" then
			return GridMath.toIndex(b.GridX, b.GridY)
		end
	end
	return GridMath.toIndex(N // 2, N // 2)
end

-- Starter work (GameConfig.AutoZones): when fewer than RefillBelow nodes of a kind are
-- marked, mark the nearest ones around the camp so villagers always have something to do.
function ColonyService.ensureStarterZones(colony: any)
	local cfg = GameConfig.AutoZones
	if not cfg.Enabled then
		return
	end
	local marked: { [string]: number } = {}
	local free: { [string]: { number } } = {}
	local center = ColonyService.campCenter(colony)
	for i = 1, NN do
		local node = ItemsConfig.ResourceNodes[colony.Resources[i]]
		if node and cfg.Targets[node.Zone] then
			if colony.Zones[i] == GameConfig.ZoneKinds[node.Zone].Code then
				marked[node.Zone] = (marked[node.Zone] or 0) + 1
			elseif colony.Zones[i] == EMPTY and GridMath.manhattan(center, i) <= cfg.Radius then
				free[node.Zone] = free[node.Zone] or {}
				table.insert(free[node.Zone], i)
			end
		end
	end
	for kind, target in cfg.Targets do
		local have = marked[kind] or 0
		local list = free[kind]
		if have < cfg.RefillBelow and list then
			table.sort(list, function(a, b)
				return GridMath.manhattan(center, a) < GridMath.manhattan(center, b)
			end)
			for k = 1, math.min(target - have, #list) do
				ColonyService.setZone(colony, list[k], GameConfig.ZoneKinds[kind].Code)
			end
		end
	end
end

-- Helpers -------------------------------------------------------------------------

local function splitChars(s: string, fill: string): { string }
	local out = table.create(NN, fill)
	for i = 1, math.min(#s, NN) do
		out[i] = string.sub(s, i, i)
	end
	return out
end

local function newPending(): Pending
	return {
		Resources = {},
		Zones = {},
		Buildings = {},
		Ground = {},
		StockpileDirty = false,
		Unlocks = {},
		ResearchDirty = false,
		CraftDirty = false,
		Crops = {},
		Notices = {},
	}
end

function ColonyService.nextId(colony: Colony, prefix: string): string
	local id = colony.Save.NextId
	colony.Save.NextId = id + 1
	return prefix .. tostring(id)
end

function ColonyService.notice(colony: Colony, text: string)
	if #colony.Pending.Notices < 5 then
		table.insert(colony.Pending.Notices, text)
	end
end

function ColonyService.isBlueprint(building: Types.TileObjectData): boolean
	local meta = building.Metadata
	return meta ~= nil and meta.Blueprint == true
end

function ColonyService.isWalkable(colony: Colony, index: number): boolean
	local terrainDef = GameConfig.Terrain[colony.Terrain[index]]
	if not terrainDef or not terrainDef.Walkable then
		return false
	end
	local resource = colony.Resources[index]
	if resource ~= EMPTY then
		local node = ItemsConfig.ResourceNodes[resource]
		if node and not node.Walkable then
			return false
		end
	end
	local building = colony.BuildingAt[index]
	if building and not ColonyService.isBlueprint(building) then
		local def = BuildingsConfig[building.Type]
		if def and not def.Walkable then
			return false
		end
	end
	return true
end

-- Reservations stop two colonists from taking the same work order.
function ColonyService.reserve(colony: Colony, key: string, colonistId: string): boolean
	local holder = colony.Reservations[key]
	if holder and holder ~= colonistId then
		return false
	end
	colony.Reservations[key] = colonistId
	return true
end

function ColonyService.release(colony: Colony, key: string?)
	if key then
		colony.Reservations[key] = nil
	end
end

function ColonyService.isReserved(colony: Colony, key: string): boolean
	return colony.Reservations[key] ~= nil
end

-- Zones & resources -----------------------------------------------------------------

function ColonyService.setZone(colony: Colony, index: number, code: string)
	if colony.Zones[index] == code then
		return
	end
	local wasStockpile = colony.Zones[index] == "S"
	colony.Zones[index] = code
	table.insert(colony.Pending.Zones, { Index = index, Code = code })
	if wasStockpile or code == "S" then
		colony.StockpileCache = nil
	end
end

function ColonyService.setResource(colony: Colony, index: number, code: string)
	if colony.Resources[index] == code then
		return
	end
	colony.Resources[index] = code
	table.insert(colony.Pending.Resources, { Index = index, Code = code })
end

function ColonyService.stockpileTiles(colony: Colony): { number }
	local cached = colony.StockpileCache
	if cached then
		return cached
	end
	local list = {}
	for i = 1, NN do
		if colony.Zones[i] == "S" then
			table.insert(list, i)
		end
	end
	colony.StockpileCache = list
	return list
end

function ColonyService.isStockpileTile(colony: Colony, index: number): boolean
	return colony.Zones[index] == "S"
end

-- Can this tile carry the given designation?
function ColonyService.canZone(colony: Colony, index: number, kind: string): boolean
	if kind == "Stockpile" or GameConfig.ZoneKinds[kind] and string.sub(kind, 1, 5) == "Field" then
		local t = colony.Terrain[index]
		if string.sub(kind, 1, 5) == "Field" and t ~= "G" and t ~= "Y" and t ~= "D" then
			return false -- crops need soil: grass, dry grass or dirt
		end
		local terrainDef = GameConfig.Terrain[colony.Terrain[index]]
		return terrainDef ~= nil
			and terrainDef.Walkable
			and colony.Resources[index] == EMPTY
			and colony.BuildingAt[index] == nil
	end
	local node = ItemsConfig.ResourceNodes[colony.Resources[index]]
	return node ~= nil and node.Zone == kind
end

-- Stockpile & ideas -----------------------------------------------------------------

-- Makes buildings or recipes available (a finished research topic) and tells the client.
function ColonyService.unlock(colony: Colony, ids: { string })
	local save = colony.Save
	for _, id in ids do
		if not save.Unlocked[id] then
			save.Unlocked[id] = true
			table.insert(colony.Pending.Unlocks, id)
		end
	end
end

function ColonyService.deposit(colony: Colony, item: string, count: number)
	if count <= 0 then
		return
	end
	local save = colony.Save
	save.Stockpile[item] = (save.Stockpile[item] or 0) + count
	save.GatheredTotals[item] = (save.GatheredTotals[item] or 0) + count
	colony.Pending.StockpileDirty = true
end

-- Takes up to `count` from the stockpile and returns how many were taken. Does not
-- touch GatheredTotals (those only ever grow).
function ColonyService.withdraw(colony: Colony, item: string, count: number): number
	local have = colony.Save.Stockpile[item] or 0
	local taken = math.min(have, count)
	if taken > 0 then
		colony.Save.Stockpile[item] = have - taken
		colony.Pending.StockpileDirty = true
	end
	return taken
end

-- Returns materials to the stockpile without counting them as newly gathered.
function ColonyService.refund(colony: Colony, item: string, count: number)
	if count > 0 then
		colony.Save.Stockpile[item] = (colony.Save.Stockpile[item] or 0) + count
		colony.Pending.StockpileDirty = true
	end
end

-- Ground items --------------------------------------------------------------------

local function groundTileFree(colony: Colony, index: number, item: string): boolean
	local stack = colony.Ground[index]
	if stack and stack.Item ~= item then
		return false
	end
	local terrainDef = GameConfig.Terrain[colony.Terrain[index]]
	if not terrainDef or not terrainDef.Walkable then
		return false
	end
	return ColonyService.isWalkable(colony, index)
end

-- Drops items on (or near) a tile. Items dropped on a stockpile go straight into it.
function ColonyService.dropGround(colony: Colony, index: number, item: string, count: number)
	if count <= 0 then
		return
	end
	local target: number? = nil
	if groundTileFree(colony, index, item) then
		target = index
	else
		local cx, cy = GridMath.fromIndex(index)
		for radius = 1, 4 do
			for dy = -radius, radius do
				for dx = -radius, radius do
					if target == nil and math.max(math.abs(dx), math.abs(dy)) == radius then
						local x, y = cx + dx, cy + dy
						if GridMath.inBounds(x, y) then
							local i = GridMath.toIndex(x, y)
							if groundTileFree(colony, i, item) then
								target = i
							end
						end
					end
				end
			end
			if target then
				break
			end
		end
	end

	if target == nil then
		-- Nowhere sensible to put it: keep it rather than lose it.
		ColonyService.refund(colony, item, count)
		return
	end
	local tile = target :: number
	if ColonyService.isStockpileTile(colony, tile) then
		ColonyService.deposit(colony, item, count)
		return
	end
	local stack = colony.Ground[tile]
	if stack then
		stack.Count += count
	else
		colony.Ground[tile] = { Item = item, Count = count }
	end
	colony.Pending.Ground[tile] = true
end

function ColonyService.takeGround(colony: Colony, index: number, max: number): (string?, number)
	local stack = colony.Ground[index]
	if not stack then
		return nil, 0
	end
	local taken = math.min(stack.Count, max)
	stack.Count -= taken
	if stack.Count <= 0 then
		colony.Ground[index] = nil
	end
	colony.Pending.Ground[index] = true
	return stack.Item, taken
end

-- Harvesting ----------------------------------------------------------------------

-- Removes the resource node at a tile and drops its yield. Returns the item and count.
function ColonyService.harvest(colony: Colony, index: number): (string?, number)
	local node = ItemsConfig.ResourceNodes[colony.Resources[index]]
	if not node then
		return nil, 0
	end
	ColonyService.setResource(colony, index, EMPTY)
	if colony.Zones[index] ~= "S" then
		ColonyService.setZone(colony, index, EMPTY)
	end
	ColonyService.release(colony, "G:" .. index)
	ColonyService.dropGround(colony, index, node.Item, node.Yield)
	local bonus = node.Bonus
	if bonus then
		ColonyService.dropGround(colony, index, bonus.Item, bonus.Count)
	end
	return node.Item, node.Yield
end

-- Buildings -----------------------------------------------------------------------

function ColonyService.addBuilding(colony: Colony, building: Types.TileObjectData)
	colony.Buildings[building.Id] = building
	colony.BuildingAt[GridMath.toIndex(building.GridX, building.GridY)] = building
	table.insert(colony.Pending.Buildings, { Id = building.Id, Building = building })
end

function ColonyService.buildingChanged(colony: Colony, building: Types.TileObjectData)
	table.insert(colony.Pending.Buildings, { Id = building.Id, Building = building })
end

function ColonyService.removeBuilding(colony: Colony, building: Types.TileObjectData)
	colony.Buildings[building.Id] = nil
	local index = GridMath.toIndex(building.GridX, building.GridY)
	if colony.BuildingAt[index] == building then
		colony.BuildingAt[index] = nil
	end
	ColonyService.release(colony, "B:" .. building.Id)
	table.insert(colony.Pending.Buildings, { Id = building.Id, Building = nil })
end

-- Materials still missing from a blueprint, as item -> count.
function ColonyService.missingMaterials(building: Types.TileObjectData): { [string]: number }
	local def = BuildingsConfig[building.Type]
	local meta = building.Metadata or {}
	local delivered: { [string]: number } = meta.Delivered or {}
	local missing: { [string]: number } = {}
	if def then
		for item, need in def.Cost do
			local left = need - (delivered[item] or 0)
			if left > 0 then
				missing[item] = left
			end
		end
	end
	return missing
end

function ColonyService.completeBuilding(colony: Colony, building: Types.TileObjectData)
	local def = BuildingsConfig[building.Type]
	building.Metadata = {}
	building.Health = if def then def.MaxHealth else 100
	ColonyService.release(colony, "B:" .. building.Id)
	ColonyService.buildingChanged(colony, building)
	if def then
		ColonyService.notice(colony, def.DisplayName .. " built!")
	end
end

-- Colonists -----------------------------------------------------------------------

local function newRuntime(data: Types.ColonistData): ColonistRuntime
	return {
		Data = data,
		X = data.GridX,
		Y = data.GridY,
		State = "Idle",
		Activity = "Idle",
		Path = nil,
		PathPos = 1,
		PathTarget = GridMath.toIndex(data.GridX, data.GridY),
		PathAdjacent = false,
		Job = nil,
		Carrying = nil,
		WorkLeft = 0,
		WorkTotal = 0,
		ThinkCooldown = math.random() * 0.5,
		PossessedBy = nil,
		LastInteract = 0,
		LastMoveTime = 0,
	}
end

function ColonyService.findColonist(colony: Colony, id: string): ColonistRuntime?
	for _, c in colony.Colonists do
		if c.Data.Id == id then
			return c
		end
	end
	return nil
end

local function colonistView(c: ColonistRuntime): Types.ColonistView
	local data = c.Data
	local progress = 0
	if c.State == "Working" and c.WorkTotal > 0 then
		progress = math.clamp(1 - c.WorkLeft / c.WorkTotal, 0, 1)
	end
	return {
		Id = data.Id,
		Name = data.Name,
		X = c.X,
		Y = c.Y,
		State = c.State,
		Activity = c.Activity,
		CarryItem = if c.Carrying then c.Carrying.Item else nil,
		CarryCount = if c.Carrying then c.Carrying.Count else 0,
		Needs = data.Needs,
		Priorities = data.Priorities,
		Skills = data.Skills,
		Traits = data.Traits,
		MageClass = data.MageClass,
		Outfit = data.Outfit or "Lumberjack",
		Job = data.Job,
		Level = data.Level or 1,
		Origin = data.Origin or "Founder",
		Equipment = data.Equipment or {},
		EquipmentLocked = data.EquipmentLocked or {},
		Cosmetics = data.Cosmetics or {},
		Age = data.Age or 20,
		PossessedBy = c.PossessedBy,
		Progress = progress,
	}
end

-- Snapshot / delta / save -----------------------------------------------------------

local function groundList(colony: Colony, includeCarried: boolean): { Types.GroundItemData }
	local list = {}
	for index, stack in colony.Ground do
		table.insert(list, { Index = index, Item = stack.Item, Count = stack.Count })
	end
	if includeCarried then
		for _, c in colony.Colonists do
			if c.Carrying then
				local index = GridMath.toIndex(math.round(c.X), math.round(c.Y))
				table.insert(list, { Index = index, Item = c.Carrying.Item, Count = c.Carrying.Count })
			end
		end
	end
	return list
end

function ColonyService.wolfViews(colony: Colony): { Types.WolfView }
	local list = {}
	for _, w in colony.Wolves do
		table.insert(list, { Id = w.Id, X = w.X, Y = w.Y, State = w.State, Health = w.Health, MaxHealth = GameConfig.Wolves.Health })
	end
	return list
end

-- Crop views for the client: all crops (indices nil) or just the listed tiles (Kind nil =
-- the crop is gone).
function ColonyService.cropViews(colony: Colony, indices: { number }?): { Types.CropView }
	local list = {}
	if indices then
		for _, i in indices do
			local c = colony.Crops[i]
			table.insert(list, { Index = i, Kind = if c then c.Kind else nil, Stage = if c then c.Stage else 0 })
		end
	else
		for i, c in colony.Crops do
			table.insert(list, { Index = i, Kind = c.Kind, Stage = c.Stage })
		end
	end
	return list
end

function ColonyService.animalViews(colony: Colony): { Types.AnimalView }
	local list = {}
	for _, a in colony.Animals do
		table.insert(list, { Id = a.Id, Kind = a.Kind, X = a.X, Y = a.Y, State = a.State, Tamed = a.Tamed == true, Health = a.Health, MaxHealth = GameConfig.Animals.Kinds[a.Kind].Health })
	end
	return list
end

local function buildingList(colony: Colony): { Types.TileObjectData }
	local list = {}
	for _, b in colony.Buildings do
		table.insert(list, b)
	end
	table.sort(list, function(a, b)
		return a.Id < b.Id
	end)
	return list
end

function ColonyService.getSnapshot(colony: Colony): Types.ColonySnapshot
	local views = {}
	for _, c in colony.Colonists do
		table.insert(views, colonistView(c))
	end
	local save = colony.Save
	return {
		ColonyName = save.ColonyName,
		Gold = save.Gold,
		Terrain = table.concat(colony.Terrain),
		Resources = table.concat(colony.Resources),
		Zones = table.concat(colony.Zones),
		Buildings = buildingList(colony),
		GroundItems = groundList(colony, false),
		Stockpile = save.Stockpile,
		GatheredTotals = save.GatheredTotals,
		Unlocked = save.Unlocked,
		Research = save.Research,
		CraftQueue = save.CraftQueue,
		Colonists = views,
		Wolves = ColonyService.wolfViews(colony),
		Animals = ColonyService.animalViews(colony),
		Crops = ColonyService.cropViews(colony, nil),
		Day = save.Day or 1,
		Clock = save.Clock or 0,
	}
end

function ColonyService.flush(colony: Colony)
	local pending = colony.Pending
	colony.Pending = newPending()
	if not colony.ClientReady then
		return
	end

	local views = {}
	for _, c in colony.Colonists do
		table.insert(views, colonistView(c))
	end
	local delta: Types.ColonyDelta = { Colonists = views, Day = colony.Save.Day, Clock = colony.Save.Clock }
	if #pending.Resources > 0 then
		delta.Resources = pending.Resources
	end
	if #pending.Zones > 0 then
		delta.Zones = pending.Zones
	end
	if #pending.Buildings > 0 then
		delta.Buildings = pending.Buildings
	end
	if next(pending.Ground) ~= nil then
		local ground = {}
		for index in pending.Ground do
			local stack = colony.Ground[index]
			table.insert(ground, {
				Index = index,
				Item = if stack then stack.Item else "",
				Count = if stack then stack.Count else 0,
			})
		end
		delta.GroundItems = ground
	end
	if pending.StockpileDirty then
		delta.Stockpile = colony.Save.Stockpile
		delta.GatheredTotals = colony.Save.GatheredTotals
	end
	if pending.ResearchDirty then
		delta.Research = colony.Save.Research
	end
	if pending.CraftDirty then
		delta.CraftQueue = colony.Save.CraftQueue
	end
	if #pending.Unlocks > 0 then
		delta.Unlocks = pending.Unlocks
	end
	if #pending.Notices > 0 then
		delta.Notices = pending.Notices
	end
	if #colony.Wolves > 0 or colony.WolvesDirty then
		delta.Wolves = ColonyService.wolfViews(colony)
		colony.WolvesDirty = false
	end
	if #pending.Crops > 0 then
		delta.Crops = ColonyService.cropViews(colony, pending.Crops)
	end
	if #colony.Animals > 0 or colony.AnimalsDirty then
		delta.Animals = ColonyService.animalViews(colony)
		colony.AnimalsDirty = false
	end
	Net.event("ColonyDelta"):FireClient(colony.Player, delta)
end

function ColonyService.serialize(colony: Colony): Types.ColonySaveData
	local save = colony.Save
	save.Map.Resources = table.concat(colony.Resources)
	local tamed = {}
	for _, a in colony.Animals do
		if a.Tamed then
			table.insert(tamed, { Kind = a.Kind, X = math.round(a.X), Y = math.round(a.Y) })
		end
	end
	save.TamedAnimals = tamed
	local crops = {}
	for i, c in colony.Crops do
		table.insert(crops, { Index = i, Kind = c.Kind, Stage = c.Stage, Grow = c.Grow })
	end
	save.Crops = crops
	save.Zones = table.concat(colony.Zones)
	save.Buildings = buildingList(colony)
	save.GroundItems = groundList(colony, true)
	local colonists = {}
	for _, c in colony.Colonists do
		c.Data.GridX = math.clamp(math.round(c.X), 0, N - 1)
		c.Data.GridY = math.clamp(math.round(c.Y), 0, N - 1)
		table.insert(colonists, c.Data)
	end
	save.Colonists = colonists
	return save
end

local function buildColony(player: Player, save: Types.ColonySaveData): Colony
	local colony: Colony = {
		Player = player,
		UserId = player.UserId,
		Save = save,
		Terrain = splitChars(save.Map.Terrain, "G"),
		Resources = splitChars(save.Map.Resources, EMPTY),
		Zones = splitChars(save.Zones, EMPTY),
		Buildings = {},
		BuildingAt = {},
		Ground = {},
		Colonists = {},
		Reservations = {},
		Unreachable = {},
		Pending = newPending(),
		StockpileCache = nil,
		Wolves = {},
		WolvesDirty = false,
		Animals = {},
		AnimalsDirty = false,
		Crops = {},
		ClientReady = false,
		RequestTokens = 40,
		TokenTime = os.clock(),
	}
	for _, b in save.Buildings do
		if BuildingsConfig[b.Type] then
			colony.Buildings[b.Id] = b
			colony.BuildingAt[GridMath.toIndex(b.GridX, b.GridY)] = b
		end
	end
	for _, g in save.GroundItems do
		if ItemsConfig.Items[g.Item] and g.Count > 0 and g.Index >= 1 and g.Index <= NN then
			ColonyService.dropGround(colony, g.Index, g.Item, g.Count)
		end
	end
	for _, data in save.Colonists do
		table.insert(colony.Colonists, newRuntime(data))
	end
	colony.Pending = newPending()
	save.Day = save.Day or 1
	save.Clock = save.Clock or GameConfig.DayNight.StartClock
	ColonyService.ensureStarterZones(colony)
	-- saves from before wild crops existed get their wheat and carrots once (REVISIONS #14)
	for _, c in save.Crops or {} do
		if GameConfig.Crops[c.Kind] then
			colony.Crops[c.Index] = { Kind = c.Kind, Stage = c.Stage, Grow = c.Grow }
		end
	end
	if not table.find(colony.Resources, "w") and not table.find(colony.Resources, "k") then
		MapGen.addWildCrops(colony.Terrain, colony.Resources, save.Map.Seed)
	end
	return colony
end

-- Request validation ----------------------------------------------------------------

-- Token bucket: 20 requests per second with bursts up to 40.
local function allowRequest(colony: Colony): boolean
	local now = os.clock()
	colony.RequestTokens = math.min(40, colony.RequestTokens + (now - colony.TokenTime) * 20)
	colony.TokenTime = now
	if colony.RequestTokens < 1 then
		return false
	end
	colony.RequestTokens -= 1
	return true
end

function ColonyService.get(player: Player): Colony?
	return colonies[player]
end

function ColonyService.getForRequest(player: Player): Colony?
	local colony = colonies[player]
	if colony and allowRequest(colony) then
		return colony
	end
	return nil
end

function ColonyService.all(): { Colony }
	local list = {}
	for _, colony in colonies do
		table.insert(list, colony)
	end
	return list
end

local function onDesignateZone(player: Player, kind: any, x1: any, y1: any, x2: any, y2: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(kind) ~= "string" then
		return
	end
	local zoneDef = GameConfig.ZoneKinds[kind]
	if not zoneDef then
		return
	end
	local ax, ay, bx, by = GridMath.clampRect(x1, y1, x2, y2)
	if ax == nil or ay == nil or bx == nil or by == nil then
		return
	end
	local count = 0
	for y = ay, by do
		for x = ax, bx do
			local index = GridMath.toIndex(x, y)
			if colony.Zones[index] ~= zoneDef.Code and ColonyService.canZone(colony, index, kind) then
				ColonyService.setZone(colony, index, zoneDef.Code)
				count += 1
				-- loose items under a new stockpile are stored right away
				local stack = colony.Ground[index]
				if kind == "Stockpile" and stack then
					colony.Ground[index] = nil
					colony.Pending.Ground[index] = true
					ColonyService.deposit(colony, stack.Item, stack.Count)
				end
			end
		end
	end
	if count == 0 then
		local hint = if kind == "Stockpile" then "Stockpiles need open ground." else "Nothing to " .. string.lower(zoneDef.DisplayName) .. " there."
		ColonyService.notice(colony, hint)
	end
end

local function onCancelArea(player: Player, x1: any, y1: any, x2: any, y2: any)
	local colony = ColonyService.getForRequest(player)
	if not colony then
		return
	end
	local ax, ay, bx, by = GridMath.clampRect(x1, y1, x2, y2)
	if ax == nil or ay == nil or bx == nil or by == nil then
		return
	end
	for y = ay, by do
		for x = ax, bx do
			local index = GridMath.toIndex(x, y)
			ColonyService.setZone(colony, index, EMPTY)
			local building = colony.BuildingAt[index]
			if building and ColonyService.isBlueprint(building) then
				local meta = building.Metadata or {}
				for item, count in (meta.Delivered or {}) :: { [string]: number } do
					ColonyService.refund(colony, item, count)
				end
				ColonyService.removeBuilding(colony, building)
			end
		end
	end
end

-- Returns nil when the blueprint can be placed, otherwise a reason.
function ColonyService.placementProblem(colony: Colony, buildingType: string, index: number): string?
	local def = BuildingsConfig[buildingType]
	if not def or def.StarterOnly then
		return "Unknown building."
	end
	if not colony.Save.Unlocked[buildingType] then
		local topic = ResearchConfig.topicFor(buildingType)
		local name = if topic then ResearchConfig.Topics[topic].DisplayName else "research"
		return "Needs research: " .. name .. "."
	end
	local terrainDef = GameConfig.Terrain[colony.Terrain[index]]
	if not terrainDef or not terrainDef.Walkable then
		return "Can't build on water."
	end
	if colony.Resources[index] ~= EMPTY then
		return "Clear the tile first."
	end
	if colony.BuildingAt[index] then
		return "Something is already there."
	end
	return nil
end

local function onPlaceBlueprint(player: Player, buildingType: any, x: any, y: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(buildingType) ~= "string" then
		return
	end
	if not (GridMath.isFiniteNumber(x) and GridMath.isFiniteNumber(y)) then
		return
	end
	local tx, ty = math.floor(x), math.floor(y)
	if not GridMath.inBounds(tx, ty) then
		return
	end
	local count = 0
	for _ in colony.Buildings do
		count += 1
	end
	if count >= GameConfig.MaxBuildings then
		ColonyService.notice(colony, "Building limit reached.")
		return
	end
	local index = GridMath.toIndex(tx, ty)
	local problem = ColonyService.placementProblem(colony, buildingType, index)
	if problem then
		ColonyService.notice(colony, problem)
		return
	end
	ColonyService.setZone(colony, index, EMPTY)
	ColonyService.addBuilding(colony, {
		Id = ColonyService.nextId(colony, "b"),
		Type = buildingType,
		GridX = tx,
		GridY = ty,
		Health = 1,
		Metadata = { Blueprint = true, Delivered = {}, Progress = 0 },
	})
end

local function onSetPriority(player: Player, colonistId: any, job: any, value: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" or typeof(job) ~= "string" or typeof(value) ~= "number" then
		return
	end
	if not table.find(GameConfig.JobTypes, job) then
		return
	end
	local v = math.floor(value)
	if v ~= value or v < 0 or v > GameConfig.MaxPriority then
		return
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if c then
		c.Data.Priorities[job] = v
	end
end

-- The player picks one job for a villager (REVISIONS #9): that job goes first, everyone
-- still helps haul, the rest is switched off. nil ("Any") puts every job back to default.
local function onSetJob(player: Player, colonistId: any, job: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" then
		return
	end
	if job ~= nil and (typeof(job) ~= "string" or not table.find(GameConfig.JobTypes, job)) then
		return
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if not c then
		return
	end
	c.Data.Job = job
	for _, j in GameConfig.JobTypes do
		c.Data.Priorities[j] = if job == nil then GameConfig.DefaultPriority
			elseif j == job then 1
			elseif j == "Haul" then 3
			else 0
	end
end

-- Lifecycle -----------------------------------------------------------------------

local function saveColony(colony: Colony, release: boolean)
	DataService.save(colony.UserId, ColonyService.serialize(colony), release)
end

local function onPlayerAdded(player: Player)
	if colonies[player] or loading[player] then
		return
	end
	loading[player] = true
	local save, err = DataService.load(player.UserId, function()
		return ColonyService.makeDefaultSave(player.UserId, player.DisplayName)
	end)
	loading[player] = nil

	if player.Parent ~= Players then
		if save then
			DataService.releaseLock(player.UserId)
		end
		return
	end
	if not save then
		player:Kick(err or "Could not load your colony.")
		return
	end
	colonies[player] = buildColony(player, save)
end

local function onPlayerRemoving(player: Player)
	local colony = colonies[player]
	if not colony then
		return
	end
	colonies[player] = nil
	for _, c in colony.Colonists do
		c.PossessedBy = nil
	end
	saveColony(colony, true)
end

function ColonyService.init()
	Net.event("DesignateZone").OnServerEvent:Connect(onDesignateZone)
	Net.event("CancelArea").OnServerEvent:Connect(onCancelArea)
	Net.event("PlaceBlueprint").OnServerEvent:Connect(onPlaceBlueprint)
	Net.event("SetPriority").OnServerEvent:Connect(onSetPriority)
	Net.event("SetJob").OnServerEvent:Connect(onSetJob)
	Net.func("GetColonySnapshot").OnServerInvoke = function(player: Player): any
		local colony = colonies[player]
		if not colony then
			return nil -- still loading; the client retries
		end
		colony.ClientReady = true
		colony.Pending = newPending()
		return ColonyService.getSnapshot(colony)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	task.spawn(function()
		while true do
			task.wait(GameConfig.AutosaveSeconds)
			for _, colony in ColonyService.all() do
				task.spawn(saveColony, colony, false)
			end
		end
	end)

	game:BindToClose(function()
		local remaining = 0
		for player, colony in colonies do
			remaining += 1
			task.spawn(function()
				saveColony(colony, true)
				remaining -= 1
			end)
		end
		local deadline = os.clock() + 25
		while remaining > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return ColonyService
