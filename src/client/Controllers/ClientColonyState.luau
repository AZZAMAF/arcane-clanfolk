--!strict
-- Client-side mirror of the player's colony. Filled from the snapshot, then kept in
-- sync with the server's per-tick deltas. Other controllers read from it and listen
-- to its signals; only the server decides what is true.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local GridMath = require(Shared:WaitForChild("GridMath"))
local Signal = require(Shared:WaitForChild("Signal"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local N = GameConfig.GridSize
local NN = N * N
local EMPTY = GameConfig.Empty

local State = {}

State.Loaded = false
State.ColonyName = ""
State.Terrain = table.create(NN, "G") :: { string }
State.Resources = table.create(NN, EMPTY) :: { string }
State.Zones = table.create(NN, EMPTY) :: { string }
State.Buildings = {} :: { [string]: Types.TileObjectData }
State.BuildingAt = {} :: { [number]: Types.TileObjectData }
State.Ground = {} :: { [number]: { Item: string, Count: number } }
State.Stockpile = {} :: { [string]: number }
State.GatheredTotals = {} :: { [string]: number }
State.Unlocked = {} :: { [string]: boolean } -- building and recipe ids (Research Table)
State.Research = { Completed = {} } :: Types.ResearchState
State.CraftQueue = {} :: { Types.CraftEntry }
State.Colonists = {} :: { [string]: Types.ColonistView }
State.ColonistOrder = {} :: { string }
State.SelectedColonist = nil :: string?
State.Wolves = {} :: { Types.WolfView }
State.Animals = {} :: { Types.AnimalView }
State.Crops = {} :: { [number]: Types.CropView } -- tile index -> field crop
State.Day = 1
State.Clock = 0 -- time of day from the server, 0 (dawn) to 1
State.ClockAt = 0 -- os.clock() when Clock arrived, for smooth interpolation

State.TilesChanged = Signal.new() -- ({ number }) tile indices to redraw
State.ColonistsUpdated = Signal.new() -- ()
State.StockpileChanged = Signal.new() -- ()
State.UnlocksAdded = Signal.new() -- ({ string }) building/recipe ids that just unlocked
State.ResourceGone = Signal.new() -- (index, oldCode) a resource node was harvested or removed
State.BuildingDone = Signal.new() -- (building type, x, y) a blueprint finished
State.ResearchChanged = Signal.new() -- ()
State.CraftQueueChanged = Signal.new() -- ()
State.Notice = Signal.new() -- (string)
State.SelectionChanged = Signal.new() -- (string?)

-- cosmetics profile (CosmeticService): premium Mana and owned cosmetic ids
State.Mana = 0
State.Owned = {} :: { [string]: boolean }
State.ProfileChanged = Signal.new() -- ()

function State.applyProfile(p: any)
	if typeof(p) ~= "table" then
		return
	end
	State.Mana = if typeof(p.Mana) == "number" then p.Mana else 0
	local owned = {}
	if typeof(p.Owned) == "table" then
		for _, id in p.Owned do
			owned[id] = true
		end
	end
	State.Owned = owned
	State.ProfileChanged:Fire()
end

-- Locally changed priorities are kept for a moment so an older server update
-- doesn't make the cell flicker back.
local priorityHold: { [string]: { Value: number, Until: number } } = {}

local function splitInto(target: { string }, s: string)
	for i = 1, math.min(#s, NN) do
		target[i] = string.sub(s, i, i)
	end
end

local function setBuilding(b: Types.TileObjectData)
	local old = State.Buildings[b.Id]
	if old then
		local oldIndex = GridMath.toIndex(old.GridX, old.GridY)
		if State.BuildingAt[oldIndex] == old then
			State.BuildingAt[oldIndex] = nil
		end
	end
	State.Buildings[b.Id] = b
	State.BuildingAt[GridMath.toIndex(b.GridX, b.GridY)] = b
end

local function applyColonists(views: { Types.ColonistView })
	local now = os.clock()
	local order = {}
	for _, view in views do
		for job, hold in priorityHold do
			local id, jobName = string.match(job, "^(.-)|(.+)$")
			if id == view.Id and jobName then
				if hold.Until > now then
					view.Priorities[jobName] = hold.Value
				else
					priorityHold[job] = nil
				end
			end
		end
		State.Colonists[view.Id] = view
		table.insert(order, view.Id)
	end
	State.ColonistOrder = order
	State.ColonistsUpdated:Fire()
end

function State.applySnapshot(snapshot: Types.ColonySnapshot)
	State.ColonyName = snapshot.ColonyName
	State.Day = snapshot.Day or 1
	State.Clock = snapshot.Clock or 0
	State.ClockAt = os.clock()
	splitInto(State.Terrain, snapshot.Terrain)
	splitInto(State.Resources, snapshot.Resources)
	splitInto(State.Zones, snapshot.Zones)
	State.Buildings = {}
	State.BuildingAt = {}
	for _, b in snapshot.Buildings do
		setBuilding(b)
	end
	State.Ground = {}
	for _, g in snapshot.GroundItems do
		State.Ground[g.Index] = { Item = g.Item, Count = g.Count }
	end
	State.Stockpile = snapshot.Stockpile
	State.GatheredTotals = snapshot.GatheredTotals
	State.Unlocked = snapshot.Unlocked or {}
	State.Research = snapshot.Research or { Completed = {} }
	State.CraftQueue = snapshot.CraftQueue or {}
	State.Colonists = {}
	applyColonists(snapshot.Colonists)
	State.Wolves = snapshot.Wolves or {}
	State.Animals = snapshot.Animals or {}
	State.Crops = {}
	for _, c in snapshot.Crops or {} do
		State.Crops[c.Index] = c
	end
	State.Loaded = true
end

function State.applyDelta(delta: Types.ColonyDelta)
	if delta.Clock then
		State.Clock = delta.Clock
		State.ClockAt = os.clock()
	end
	if delta.Day then
		State.Day = delta.Day
	end
	if not State.Loaded then
		return
	end
	local dirty: { number } = {}
	if delta.Resources then
		for _, change in delta.Resources do
			local old = State.Resources[change.Index]
			if old ~= EMPTY and change.Code == EMPTY then
				State.ResourceGone:Fire(change.Index, old)
			end
			State.Resources[change.Index] = change.Code
			table.insert(dirty, change.Index)
		end
	end
	if delta.Zones then
		for _, change in delta.Zones do
			State.Zones[change.Index] = change.Code
			table.insert(dirty, change.Index)
		end
	end
	if delta.Buildings then
		for _, change in delta.Buildings do
			local old = State.Buildings[change.Id]
			if old then
				table.insert(dirty, GridMath.toIndex(old.GridX, old.GridY))
			end
			local building = change.Building
			if building and old and old.Metadata and old.Metadata.Blueprint
				and not (building.Metadata and building.Metadata.Blueprint) then
				State.BuildingDone:Fire(building.Type, building.GridX, building.GridY)
			end
			if building then
				setBuilding(building)
				table.insert(dirty, GridMath.toIndex(building.GridX, building.GridY))
			elseif old then
				State.Buildings[change.Id] = nil
				local index = GridMath.toIndex(old.GridX, old.GridY)
				if State.BuildingAt[index] == old then
					State.BuildingAt[index] = nil
				end
			end
		end
	end
	if delta.GroundItems then
		for _, g in delta.GroundItems do
			if g.Count > 0 then
				State.Ground[g.Index] = { Item = g.Item, Count = g.Count }
			else
				State.Ground[g.Index] = nil
			end
			table.insert(dirty, g.Index)
		end
	end
	if #dirty > 0 then
		State.TilesChanged:Fire(dirty)
	end
	if delta.Stockpile then
		State.Stockpile = delta.Stockpile
		State.GatheredTotals = delta.GatheredTotals or State.GatheredTotals
		State.StockpileChanged:Fire()
	end
	if delta.Unlocks then
		for _, id in delta.Unlocks do
			State.Unlocked[id] = true
		end
		State.UnlocksAdded:Fire(delta.Unlocks)
	end
	if delta.Research then
		State.Research = delta.Research
		State.ResearchChanged:Fire()
	end
	if delta.CraftQueue then
		State.CraftQueue = delta.CraftQueue
		State.CraftQueueChanged:Fire()
	end
	if delta.Notices then
		for _, text in delta.Notices do
			State.Notice:Fire(text)
		end
	end
	if delta.Wolves then
		State.Wolves = delta.Wolves
	end
	if delta.Animals then
		State.Animals = delta.Animals
	end
	if delta.Crops then
		local changed = {}
		for _, c in delta.Crops do
			State.Crops[c.Index] = if c.Kind then c else nil
			table.insert(changed, c.Index)
		end
		State.TilesChanged:Fire(changed) -- the renderer re-checks props on these tiles
	end
	if delta.Colonists then
		applyColonists(delta.Colonists)
	end
end

function State.setPriorityLocal(colonistId: string, job: string, value: number)
	priorityHold[colonistId .. "|" .. job] = { Value = value, Until = os.clock() + 1.5 }
	local view = State.Colonists[colonistId]
	if view then
		view.Priorities[job] = value
	end
end

function State.select(colonistId: string?)
	State.SelectedColonist = colonistId
	State.SelectionChanged:Fire(colonistId)
end

-- Mirrors ColonyService.isWalkable so Play-mode movement can be predicted locally.
function State.isWalkable(index: number): boolean
	local terrainDef = GameConfig.Terrain[State.Terrain[index]]
	if not terrainDef or not terrainDef.Walkable then
		return false
	end
	local node = ItemsConfig.ResourceNodes[State.Resources[index]]
	if node and not node.Walkable then
		return false
	end
	local building = State.BuildingAt[index]
	if building then
		local meta = building.Metadata
		local isBlueprint = meta ~= nil and meta.Blueprint == true
		local def = BuildingsConfig[building.Type]
		if not isBlueprint and def and not def.Walkable then
			return false
		end
	end
	return true
end

return State
