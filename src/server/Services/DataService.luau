--!strict
-- DataStore persistence for colonies with a simple session lock so two servers never
-- write the same colony at once. In Studio without "Enable Studio Access to API
-- Services" it falls back to an in-memory store and says so in the output.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local ResearchConfig = require(Shared:WaitForChild("Config"):WaitForChild("ResearchConfig"))

type ColonySaveData = Types.ColonySaveData
type Wrapped = { Data: ColonySaveData?, LockJobId: string?, LockTime: number? }

-- v2: 100x100 home island with a starting camp (v1 saves were 64x64 and are not migrated)
-- Keeps the old game name on purpose: a new store name would start every player from zero.
local STORE_NAME = "ArcaneClanfolk_Colonies_v2"
local LOCK_TIMEOUT = 300 -- seconds before a lock from a crashed server is considered stale
local LOAD_ATTEMPTS = 6

local DataService = {}

local store: DataStore? = nil
local memoryMode = false
local memoryStore: { [string]: ColonySaveData } = {}

local function keyFor(userId: number): string
	return "colony_" .. tostring(userId)
end

local function useMemory(reason: string)
	if not memoryMode then
		memoryMode = true
		warn("[DataService] Using in-memory saves (progress is NOT persisted): " .. reason)
	end
end

function DataService.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		useMemory(tostring(result))
	end
end

function DataService.isMemoryMode(): boolean
	return memoryMode
end

local function isStudioApiError(err: string): boolean
	return RunService:IsStudio()
		and (string.find(err, "StudioAccessToApisNotAllowed", 1, true) ~= nil or string.find(err, "403", 1, true) ~= nil)
end

-- Fills in fields added after a save was written, so old saves keep loading.
-- Save version 2 and older unlocked buildings through Ideas. The Ideas are gone (Research
-- Table, save version 3); this keeps every building an old save had already unlocked.
local LEGACY_IDEA_UNLOCKS: { [string]: { string } } = {
	SurvivalBasics = { "Bed", "Well", "WoodWall" },
	Woodworking = { "Workbench" },
	Hearthcraft = { "StoneHearth" },
	Masonry = { "StoneWall" },
	FoodPreservation = { "DryingRack" },
	Pottery = { "Kiln" },
	ArcaneInsight = { "ArcaneAltar" },
	Bartering = { "TradePost" },
}

local function reconcile(data: ColonySaveData, makeDefault: () -> ColonySaveData): ColonySaveData
	local default: ColonySaveData? = nil
	local function getDefault(): ColonySaveData
		if not default then
			default = makeDefault()
		end
		return default :: ColonySaveData
	end

	local raw = data :: any
	if typeof(raw.Map) ~= "table" or typeof(raw.Map.Terrain) ~= "string" or #raw.Map.Terrain ~= GameConfig.GridSize ^ 2 then
		raw.Map = getDefault().Map
	end
	if typeof(raw.Zones) ~= "string" or #raw.Zones ~= GameConfig.GridSize ^ 2 then
		raw.Zones = string.rep(GameConfig.Empty, GameConfig.GridSize ^ 2)
	end
	raw.Version = GameConfig.SaveVersion
	raw.Gold = raw.Gold or 0
	raw.Gems = raw.Gems or 0
	if typeof(raw.Unlocked) ~= "table" then
		raw.Unlocked = {}
		if typeof(raw.UnlockedIdeas) == "table" then
			for idea, on in raw.UnlockedIdeas do
				local list = LEGACY_IDEA_UNLOCKS[idea]
				if on and list then
					for _, id in list do
						raw.Unlocked[id] = true
					end
				end
			end
		end
	end
	for _, id in ResearchConfig.StartingUnlocks do
		raw.Unlocked[id] = true
	end
	raw.UnlockedIdeas = nil
	if typeof(raw.Research) ~= "table" then
		raw.Research = { Completed = {} }
	end
	raw.Research.Completed = raw.Research.Completed or {}
	raw.CraftQueue = raw.CraftQueue or {}
	raw.TamedAnimals = raw.TamedAnimals or {}
	raw.Crops = raw.Crops or {}
	raw.Buildings = raw.Buildings or {}
	raw.Stockpile = raw.Stockpile or {}
	raw.GroundItems = raw.GroundItems or {}
	raw.GatheredTotals = raw.GatheredTotals or {}
	raw.NextId = raw.NextId or 1000
	if typeof(raw.Colonists) ~= "table" or #raw.Colonists == 0 then
		raw.Colonists = getDefault().Colonists
	end
	for _, colonist in raw.Colonists do
		colonist.Priorities = colonist.Priorities or {}
		for _, job in GameConfig.JobTypes do
			if typeof(colonist.Priorities[job]) ~= "number" then
				colonist.Priorities[job] = GameConfig.DefaultPriority
			end
		end
		colonist.Skills = colonist.Skills or {}
		for _, skill in GameConfig.SkillNames do
			colonist.Skills[skill] = colonist.Skills[skill] or 1
		end
		colonist.Needs = colonist.Needs or { Hunger = 80, Warmth = 100, Sleep = 80, Mana = 0, Thirst = 90, Health = 100 }
		colonist.Needs.Thirst = colonist.Needs.Thirst or 90 -- saves from before Thirst existed
		colonist.Needs.Health = colonist.Needs.Health or 100
		colonist.Traits = colonist.Traits or {}
		colonist.Age = colonist.Age or 20
		colonist.MageClass = colonist.MageClass or "None"
		colonist.Outfit = colonist.Outfit or "Lumberjack"
		colonist.Origin = colonist.Origin or "Founder"
		colonist.Relationships = colonist.Relationships or {}
		colonist.Equipment = colonist.Equipment or {}
		colonist.EquipmentLocked = colonist.EquipmentLocked or {}
	end
	return data
end

-- Loads (or creates) a colony and takes the session lock. Returns nil + reason when the
-- DataStore keeps failing, in which case the caller should kick the player rather than
-- risk overwriting their save with a fresh colony.
function DataService.load(userId: number, makeDefault: () -> ColonySaveData): (ColonySaveData?, string?)
	local key = keyFor(userId)
	if memoryMode or store == nil then
		local existing = memoryStore[key]
		return reconcile(existing or makeDefault(), makeDefault), nil
	end
	local dataStore = store :: DataStore

	for attempt = 1, LOAD_ATTEMPTS do
		local stealLock = attempt == LOAD_ATTEMPTS
		local lockedElsewhere = false
		local ok, result = pcall(function()
			return dataStore:UpdateAsync(key, function(old: any): any
				local wrapped: Wrapped = if typeof(old) == "table" then old else {}
				local lockFresh = wrapped.LockTime ~= nil and os.time() - (wrapped.LockTime :: number) < LOCK_TIMEOUT
				if wrapped.LockJobId and wrapped.LockJobId ~= game.JobId and lockFresh and not stealLock then
					lockedElsewhere = true
					return nil -- cancel the write
				end
				wrapped.LockJobId = game.JobId
				wrapped.LockTime = os.time()
				return wrapped
			end)
		end)

		if ok then
			if lockedElsewhere then
				task.wait(5)
				continue
			end
			local wrapped = result :: Wrapped?
			local data = if wrapped then wrapped.Data else nil
			return reconcile(data or makeDefault(), makeDefault), nil
		end

		local err = tostring(result)
		if isStudioApiError(err) then
			useMemory("Studio has no API access. Turn on Game Settings > Security > Enable Studio Access to API Services.")
			return reconcile(makeDefault(), makeDefault), nil
		end
		warn(string.format("[DataService] Load attempt %d for %d failed: %s", attempt, userId, err))
		task.wait(math.min(2 ^ attempt, 15))
	end

	return nil, "Could not load your colony. Please rejoin in a moment."
end

-- Saves a colony. With release = true the session lock is dropped (player left).
function DataService.save(userId: number, data: ColonySaveData, release: boolean): boolean
	local key = keyFor(userId)
	if memoryMode or store == nil then
		memoryStore[key] = data
		return true
	end
	local dataStore = store :: DataStore

	for attempt = 1, 3 do
		local lostLock = false
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any): any
				local wrapped: Wrapped = if typeof(old) == "table" then old else {}
				if wrapped.LockJobId and wrapped.LockJobId ~= game.JobId then
					lostLock = true -- another server took over; never overwrite its data
					return nil
				end
				wrapped.Data = data
				if release then
					wrapped.LockJobId = nil
					wrapped.LockTime = nil
				else
					wrapped.LockJobId = game.JobId
					wrapped.LockTime = os.time()
				end
				return wrapped
			end)
		end)
		if ok then
			if lostLock then
				warn("[DataService] Session lock for " .. key .. " was taken by another server; save skipped.")
				return false
			end
			return true
		end
		warn(string.format("[DataService] Save attempt %d for %d failed: %s", attempt, userId, tostring(err)))
		task.wait(attempt * 2)
	end
	return false
end

-- Drops the session lock without writing data (player left before loading finished).
function DataService.releaseLock(userId: number)
	if memoryMode or store == nil then
		return
	end
	local dataStore = store :: DataStore
	pcall(function()
		dataStore:UpdateAsync(keyFor(userId), function(old: any): any
			if typeof(old) == "table" and old.LockJobId == game.JobId then
				old.LockJobId = nil
				old.LockTime = nil
				return old
			end
			return nil
		end)
	end)
end

return DataService
