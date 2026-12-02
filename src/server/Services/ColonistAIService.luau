--!strict
-- Autonomous colonist brain. Runs on the server sim tick (GameConfig.TickRate Hz):
--   1. needs decay
--   2. the current action advances (walk along an A* path, work, sleep)
--   3. idle colonists decide what to do next:
--        critical needs first (eat, sleep), then open work orders ordered by the
--        player's Job Priority Matrix (1 = first, 5 = last, 0 = never).
-- Colonists in Play mode (PossessedBy set) are skipped here; PossessionService drives them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local GridMath = require(Shared:WaitForChild("GridMath"))
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local Appearance = require(Shared:WaitForChild("Appearance"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local ColonyService = require(script.Parent.ColonyService)
local ResearchService = require(script.Parent.ResearchService)
local CraftingService = require(script.Parent.CraftingService)
local EquipmentService = require(script.Parent.EquipmentService)
local FarmingService = require(script.Parent.FarmingService)

-- Seconds of research (at work speed 1) added per stint at a Research Table.
local RESEARCH_CHUNK = 5

type Colony = ColonyService.Colony
type ColonistRuntime = ColonyService.ColonistRuntime
type Job = ColonyService.Job

local N = GameConfig.GridSize
local NN = N * N
local NEEDS = GameConfig.Needs
local DN = GameConfig.DayNight
local CANDIDATES_TO_TRY = 4
local WARN_SECONDS = 30 -- how often one villager may say they're freezing / starving
local UNREACHABLE_SECONDS = 12
local FOOD_ITEMS = ItemsConfig.foodItems()

local ColonistAIService = {}

-- Small helpers -------------------------------------------------------------------

local function hasTrait(c: ColonistRuntime, trait: string): boolean
	return table.find(c.Data.Traits, trait) ~= nil
end

function ColonistAIService.tileOf(c: ColonistRuntime): number
	local x = math.clamp(math.round(c.X), 0, N - 1)
	local y = math.clamp(math.round(c.Y), 0, N - 1)
	return GridMath.toIndex(x, y)
end
local tileOf = ColonistAIService.tileOf

function ColonistAIService.moveSpeed(c: ColonistRuntime): number
	local speed = GameConfig.ColonistSpeed
	if hasTrait(c, "Nimble") then
		speed *= 1.15
	end
	if c.Data.Needs.Hunger <= 0 then
		speed *= 0.7
	end
	if c.Data.Needs.Warmth <= 0 then
		speed *= 0.7
	end
	if c.Data.Needs.Thirst <= 0 then
		speed *= 0.75
	end
	return speed
end

-- Day & night -------------------------------------------------------------------------

function ColonistAIService.isNight(colony: Colony): boolean
	return (colony.Save.Clock or 0) >= DN.NightStart
end
local isNight = ColonistAIService.isNight

-- Heat sources (campfire, hearth) that are built, as tile indices.
local function heatTiles(colony: Colony): { number }
	local list = {}
	for _, b in colony.Buildings do
		if DN.HeatSources[b.Type] and not ColonyService.isBlueprint(b) then
			table.insert(list, GridMath.toIndex(b.GridX, b.GridY))
		end
	end
	return list
end

function ColonistAIService.heatTiles(colony: Colony): { number }
	return heatTiles(colony)
end

local function nearHeat(colony: Colony, index: number, radius: number?): boolean
	for _, h in heatTiles(colony) do
		if GridMath.manhattan(h, index) <= (radius or DN.HeatRadius) then
			return true
		end
	end
	return false
end
ColonistAIService.nearHeat = nearHeat

-- The nearest wolf within ThreatRadius, if the villager isn't already safe by a fire.
local function threatOf(colony: Colony, c: ColonistRuntime): boolean
	-- "safe" means inside the wolves' fear radius, not merely warm (HeatRadius is wider)
	if #colony.Wolves == 0 or nearHeat(colony, tileOf(c), GameConfig.Wolves.FireFearRadius) then
		return false
	end
	-- asleep in bed or tent: they don't notice wolves until one bites (WolfService.bite wakes them)
	local job = c.Job
	if c.State == "Sleeping" and not (job and job.Phase == "ToBed") then
		return false
	end
	local r = GameConfig.Wolves.ThreatRadius
	for _, w in colony.Wolves do
		if w.State ~= "Leave" and math.abs(w.X - c.X) + math.abs(w.Y - c.Y) <= r then
			return true
		end
	end
	return false
end

-- `zone` (Chop | Mine | Forage) adds the equipped tool's WorkBonus for that kind of work.
function ColonistAIService.workSpeed(c: ColonistRuntime, skill: string, zone: string?): number
	local level = c.Data.Skills[skill] or 0
	local speed = (0.5 + level * 0.1) * EquipmentService.toolBonus(c, zone)
	-- class bonuses (REVISIONS #10)
	local class = c.Data.MageClass
	if (class == "Biomancer" and (zone == "Farm" or zone == "Forage"))
		or (class == "Geomancer" and zone == "Mine")
		or (class == "Cryomancer" and skill == "Craft") then
		speed *= 1.3
	end
	if hasTrait(c, "Diligent") then
		speed *= 1.15
	elseif hasTrait(c, "Lazy") then
		speed *= 0.85
	end
	if c.Data.Needs.Hunger <= 0 then
		speed *= 0.6
	end
	if c.Data.Needs.Sleep <= 0 then
		speed *= 0.7
	end
	if c.Data.Needs.Warmth <= 0 then
		speed *= 0.6
	end
	if c.Data.Needs.Thirst <= 0 then
		speed *= 0.6
	end
	return speed
end

local stepColony: Colony? = nil -- the colony being stepped, for level-up notices

-- Skill gain also gives XP; levelling past GameConfig.Levels.ClassLevel without a class
-- gives the class of the villager's best skill (REVISIONS #10).
local function gainSkill(c: ColonistRuntime, skill: string, amount: number)
	local skills = c.Data.Skills
	skills[skill] = math.min(10, (skills[skill] or 0) + amount)
	local L = GameConfig.Levels
	local data = c.Data
	data.Level = data.Level or 1
	data.XP = (data.XP or 0) + amount * L.XpPerSkill
	while (data.Level :: number) < L.Max and (data.XP :: number) >= L.XpBase + (data.Level :: number) * L.XpStep do
		data.XP = (data.XP :: number) - (L.XpBase + (data.Level :: number) * L.XpStep)
		data.Level = (data.Level :: number) + 1
		local colony = stepColony
		if colony then
			ColonyService.notice(colony, string.format("%s reached level %d.", data.Name, data.Level :: number))
		end
		if (data.Level :: number) >= L.ClassLevel and data.MageClass == "None" then
			local best, bestV = "Build", -1
			for name, v in skills do
				if v > bestV then
					best, bestV = name, v
				end
			end
			data.MageClass = (GameConfig.ClassBySkill[best] or "Pyromancer") :: any
			if colony then
				ColonyService.notice(colony, string.format("%s became a %s!", data.Name, data.MageClass))
			end
		end
	end
end

local function isUnreachable(colony: Colony, key: string): boolean
	local untilTime = colony.Unreachable[key]
	return untilTime ~= nil and untilTime > os.clock()
end

local function markUnreachable(colony: Colony, key: string)
	colony.Unreachable[key] = os.clock() + UNREACHABLE_SECONDS
end

-- Job lifecycle -------------------------------------------------------------------

local function setIdle(c: ColonistRuntime, cooldown: number)
	c.Job = nil
	c.Path = nil
	c.State = "Idle"
	c.Activity = "Idle"
	c.WorkLeft = 0
	c.WorkTotal = 0
	c.ThinkCooldown = cooldown
end

function ColonistAIService.finishJob(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	if job then
		ColonyService.release(colony, job.Key)
	end
	setIdle(c, 0)
end

-- Stops whatever the colonist is doing. Anything carried is dropped where they stand so
-- a hauler can bring it back.
function ColonistAIService.abortJob(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	if job then
		ColonyService.release(colony, job.Key)
		if job.Kind == "Craft" and job.Item then
			CraftingService.refund(colony, job.Item) -- materials go back if the craft is cut short
			job.Item = nil
		end
	end
	local carry = c.Carrying
	if carry then
		if job and job.Kind == "Build" then
			-- materials came out of the stockpile: put them straight back
			ColonyService.refund(colony, carry.Item, carry.Count)
		else
			ColonyService.dropGround(colony, tileOf(c), carry.Item, carry.Count)
		end
		c.Carrying = nil
	end
	setIdle(c, 0.5)
end

local function isAdjacentOrOn(a: number, b: number): boolean
	return GridMath.manhattan(a, b) <= 1
end

-- Plans an A* path. adjacent = true means "stand on or next to the target" (used for
-- trees, blueprints and other things you work on from the side).
local function startPath(colony: Colony, c: ColonistRuntime, target: number, adjacent: boolean): boolean
	local path = GridMath.findPath(tileOf(c), {
		isWalkable = function(i: number): boolean
			return ColonyService.isWalkable(colony, i)
		end,
		isGoal = function(i: number): boolean
			if adjacent then
				return isAdjacentOrOn(i, target)
			end
			return i == target
		end,
		heuristicTarget = target,
	})
	if not path then
		return false
	end
	c.Path = path
	c.PathPos = 1
	c.PathTarget = target
	c.PathAdjacent = adjacent
	c.State = "Moving"
	return true
end

-- Picks the nearest few candidates by straight distance and returns after the first
-- one that has a path. `onFound` sets up the job.
local function tryNearest(
	colony: Colony,
	c: ColonistRuntime,
	candidates: { { Index: number, Key: string } },
	adjacent: boolean,
	onFound: (candidate: { Index: number, Key: string }) -> ()
): boolean
	if #candidates == 0 then
		return false
	end
	local here = tileOf(c)
	table.sort(candidates, function(a, b)
		return GridMath.manhattan(here, a.Index) < GridMath.manhattan(here, b.Index)
	end)
	for i = 1, math.min(CANDIDATES_TO_TRY, #candidates) do
		local candidate = candidates[i]
		if ColonyService.reserve(colony, candidate.Key, c.Data.Id) then
			if startPath(colony, c, candidate.Index, adjacent) then
				onFound(candidate)
				return true
			end
			ColonyService.release(colony, candidate.Key)
			markUnreachable(colony, candidate.Key)
		end
	end
	return false
end

local function nearestStockpilePath(colony: Colony, c: ColonistRuntime): boolean
	local tiles = ColonyService.stockpileTiles(colony)
	if #tiles == 0 then
		return false
	end
	local here = tileOf(c)
	local sorted = table.clone(tiles)
	table.sort(sorted, function(a, b)
		return GridMath.manhattan(here, a) < GridMath.manhattan(here, b)
	end)
	for i = 1, math.min(3, #sorted) do
		if startPath(colony, c, sorted[i], false) then
			return true
		end
	end
	return false
end

local function anyFoodInStockpile(colony: Colony): boolean
	for _, item in FOOD_ITEMS do
		if (colony.Save.Stockpile[item] or 0) > 0 then
			return true
		end
	end
	return false
end

-- Needs -----------------------------------------------------------------------------

local function tryEat(colony: Colony, c: ColonistRuntime): boolean
	if not anyFoodInStockpile(colony) then
		return false
	end
	if not nearestStockpilePath(colony, c) then
		return false
	end
	c.Job = { Kind = "Eat", Phase = "ToFood", Target = c.PathTarget }
	c.Activity = "Going to eat"
	return true
end

local function trySleep(colony: Colony, c: ColonistRuntime): boolean
	local candidates = {}
	for id, b in colony.Buildings do
		local def = BuildingsConfig[b.Type]
		local sleeps = if def then def.Sleeps or 0 else 0
		if sleeps > 0 and not ColonyService.isBlueprint(b) then
			-- one reservation per sleeping spot (a tent holds several colonists)
			for slot = 1, sleeps do
				local key = "Bed:" .. id .. ":" .. slot
				if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
					table.insert(candidates, { Index = GridMath.toIndex(b.GridX, b.GridY), Key = key })
					break
				end
			end
		end
	end
	local found = tryNearest(colony, c, candidates, false, function(candidate)
		c.Job = { Kind = "Sleep", Phase = "ToBed", Key = candidate.Key, Target = candidate.Index }
		c.Activity = "Going to bed"
	end)
	if found then
		return true
	end
	-- No free bed: curl up on the ground.
	c.Job = { Kind = "Sleep", Phase = "Ground", Target = tileOf(c) }
	c.State = "Sleeping"
	c.Activity = "Sleeping on the ground"
	return true
end

-- Shore tiles: water with a walkable neighbour, where a villager can kneel and drink.
-- Terrain doesn't change during play, so this is worked out once per colony.
local function shoreTiles(colony: Colony): { number }
	local rc = colony :: any
	if rc.ShoreCache then
		return rc.ShoreCache
	end
	local list = {}
	for i = 1, NN do
		if colony.Terrain[i] == "W" then
			local x, y = GridMath.fromIndex(i)
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local nx, ny = x + d[1], y + d[2]
				if GridMath.inBounds(nx, ny) then
					local t = GameConfig.Terrain[colony.Terrain[GridMath.toIndex(nx, ny)]]
					if t and t.Walkable then
						table.insert(list, i)
						break
					end
				end
			end
		end
	end
	rc.ShoreCache = list
	return list
end

-- Walk to the nearest well or shore and drink.
local function tryDrink(colony: Colony, c: ColonistRuntime): boolean
	local here = tileOf(c)
	local spots: { { Index: number, Label: string } } = {}
	for _, b in colony.Buildings do
		local def = BuildingsConfig[b.Type]
		if def and def.Drinks and not ColonyService.isBlueprint(b) then
			table.insert(spots, { Index = GridMath.toIndex(b.GridX, b.GridY), Label = "the well" })
		end
	end
	-- only the few closest shore tiles are worth trying
	local shore = shoreTiles(colony)
	local best: { number } = {}
	for _, i in shore do
		local d = GridMath.manhattan(here, i)
		if #best < 3 or d < GridMath.manhattan(here, best[#best]) then
			table.insert(best, i)
			table.sort(best, function(a, b)
				return GridMath.manhattan(here, a) < GridMath.manhattan(here, b)
			end)
			if #best > 3 then
				table.remove(best)
			end
		end
	end
	for _, i in best do
		table.insert(spots, { Index = i, Label = "the water" })
	end
	table.sort(spots, function(a, b)
		return GridMath.manhattan(here, a.Index) < GridMath.manhattan(here, b.Index)
	end)
	for k = 1, math.min(4, #spots) do
		local spot = spots[k]
		if startPath(colony, c, spot.Index, true) then
			c.Job = { Kind = "Drink", Phase = "ToWater", Target = spot.Index }
			c.Activity = "Going to drink at " .. spot.Label
			return true
		end
	end
	return false
end

-- Walk to the nearest fire and stand next to it until warm.
-- `radius` defaults to HeatRadius; fleeing passes the smaller wolf fear radius so a villager
-- standing warm but outside it still walks right up to the fire.
local function tryWarm(colony: Colony, c: ColonistRuntime, radius: number?): boolean
	local here = tileOf(c)
	if nearHeat(colony, here, radius) then
		c.Job = { Kind = "Warm", Phase = "AtFire", Target = here }
		c.State = "Working"
		c.WorkTotal = 6
		c.WorkLeft = 6
		c.Activity = "Warming up by the fire"
		return true
	end
	local fires = heatTiles(colony)
	table.sort(fires, function(a, b)
		return GridMath.manhattan(here, a) < GridMath.manhattan(here, b)
	end)
	for i = 1, math.min(3, #fires) do
		if startPath(colony, c, fires[i], true) then
			c.Job = { Kind = "Warm", Phase = "ToFire", Target = fires[i] }
			c.Activity = "Heading to the fire"
			return true
		end
	end
	return false
end

local function eatNow(colony: Colony, c: ColonistRuntime)
	local needs = c.Data.Needs
	for _ = 1, 4 do
		if needs.Hunger >= 90 then
			break
		end
		local ate = false
		for _, item in FOOD_ITEMS do
			if ColonyService.withdraw(colony, item, 1) > 0 then
				needs.Hunger = math.min(100, needs.Hunger + (ItemsConfig.Items[item].FoodValue or 0))
				ate = true
				break
			end
		end
		if not ate then
			break
		end
	end
end

-- Work orders -------------------------------------------------------------------------

local function tryGather(colony: Colony, c: ColonistRuntime): boolean
	local candidates = {}
	for i = 1, NN do
		local zone = colony.Zones[i]
		if zone ~= "." and zone ~= "S" then
			local node = ItemsConfig.ResourceNodes[colony.Resources[i]]
			if node and GameConfig.ZoneKinds[node.Zone].Code == zone then
				local key = "G:" .. i
				if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
					table.insert(candidates, { Index = i, Key = key })
				end
			end
		end
	end
	return tryNearest(colony, c, candidates, true, function(candidate)
		local node = ItemsConfig.ResourceNodes[colony.Resources[candidate.Index]]
		EquipmentService.autoTool(colony, c, node.Zone)
		c.Job = { Kind = "Gather", Phase = "ToTarget", Key = candidate.Key, Target = candidate.Index }
		c.Activity = "Heading to " .. string.lower(node.DisplayName)
	end)
end

local function tryHaul(colony: Colony, c: ColonistRuntime): boolean
	if #ColonyService.stockpileTiles(colony) == 0 then
		return false
	end
	local candidates = {}
	for index in colony.Ground do
		if not ColonyService.isStockpileTile(colony, index) then
			local key = "H:" .. index
			if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
				table.insert(candidates, { Index = index, Key = key })
			end
		end
	end
	return tryNearest(colony, c, candidates, true, function(candidate)
		local stack = colony.Ground[candidate.Index]
		c.Job = { Kind = "Haul", Phase = "ToItem", Key = candidate.Key, Target = candidate.Index }
		c.Activity = "Fetching " .. string.lower(ItemsConfig.Items[stack.Item].DisplayName)
	end)
end

local function tryBuild(colony: Colony, c: ColonistRuntime): boolean
	local candidates = {}
	local needsMaterial: { [string]: string } = {} -- key -> item to fetch
	for id, b in colony.Buildings do
		if ColonyService.isBlueprint(b) then
			local key = "B:" .. id
			if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
				local missing = ColonyService.missingMaterials(b)
				local fetch: string? = nil
				local blocked = false
				if next(missing) ~= nil then
					blocked = true
					for item in missing do
						if (colony.Save.Stockpile[item] or 0) > 0 then
							fetch = item
							blocked = false
							break
						end
					end
				end
				if not blocked then
					table.insert(candidates, { Index = GridMath.toIndex(b.GridX, b.GridY), Key = key })
					if fetch then
						needsMaterial[key] = fetch
					end
				end
			end
		end
	end
	if #candidates == 0 then
		return false
	end

	-- Sort by distance to the colonist and take the closest blueprint.
	local here = tileOf(c)
	table.sort(candidates, function(a, b)
		return GridMath.manhattan(here, a.Index) < GridMath.manhattan(here, b.Index)
	end)
	for i = 1, math.min(CANDIDATES_TO_TRY, #candidates) do
		local candidate = candidates[i]
		local building = colony.BuildingAt[candidate.Index]
		if building and ColonyService.reserve(colony, candidate.Key, c.Data.Id) then
			local fetch = needsMaterial[candidate.Key]
			local def = BuildingsConfig[building.Type]
			if fetch then
				if nearestStockpilePath(colony, c) then
					c.Job = {
						Kind = "Build",
						Phase = "ToStockpile",
						Key = candidate.Key,
						Target = candidate.Index,
						BuildingId = building.Id,
						Item = fetch,
					}
					c.Activity = "Fetching " .. string.lower(ItemsConfig.Items[fetch].DisplayName) .. " for " .. def.DisplayName
					return true
				end
			elseif startPath(colony, c, candidate.Index, true) then
				EquipmentService.autoTool(colony, c, "Build")
				c.Job = { Kind = "Build", Phase = "ToSite", Key = candidate.Key, Target = candidate.Index, BuildingId = building.Id }
				c.Activity = "Going to build " .. def.DisplayName
				return true
			end
			ColonyService.release(colony, candidate.Key)
			markUnreachable(colony, candidate.Key)
		end
	end
	return false
end

-- Finished stations of a type that nobody is using, as tryNearest candidates.
local function freeStations(colony: Colony, buildingType: string): { { Index: number, Key: string } }
	local list = {}
	for id, b in colony.Buildings do
		if b.Type == buildingType and not ColonyService.isBlueprint(b) then
			local key = "S:" .. id
			if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
				table.insert(list, { Index = GridMath.toIndex(b.GridX, b.GridY), Key = key })
			end
		end
	end
	return list
end

-- Craft priority: research comes first while a Research Table is free, then the Workbench
-- queue (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
local function tryCraft(colony: Colony, c: ColonistRuntime): boolean
	if ResearchService.needsWork(colony) then
		local found = tryNearest(colony, c, freeStations(colony, "ResearchTable"), true, function(candidate)
			c.Job = { Kind = "Research", Phase = "ToTarget", Key = candidate.Key, Target = candidate.Index }
			c.Activity = "Heading to the research table"
		end)
		if found then
			return true
		end
	end
	for _, station in { "Workbench", "StoneHearth" } do
		if CraftingService.hasWork(colony, station) then
			local found = tryNearest(colony, c, freeStations(colony, station), true, function(candidate)
				if station == "StoneHearth" then
					EquipmentService.autoTool(colony, c, "Cook")
				end
				c.Job = { Kind = "Craft", Phase = "ToTarget", Key = candidate.Key, Target = candidate.Index, BuildingId = station }
				c.Activity = if station == "StoneHearth" then "Heading to the hearth to cook" else "Heading to the workbench"
			end)
			if found then
				return true
			end
		end
	end
	return false
end

-- Farm priority: reap ripe crops first, then sow empty field tiles while seeds last.
local function tryFarm(colony: Colony, c: ColonistRuntime): boolean
	local reap, sow = {}, {}
	local seeds: { [string]: boolean } = {}
	for kind, def in GameConfig.Crops do
		if (colony.Save.Stockpile[def.Seed] or 0) > 0 then
			seeds[kind] = true
		end
	end
	-- ripe crops come from the crop table; empty field tiles from the zone string. Keys are
	-- only built for real candidates (building one per tile every think was costly).
	for i, crop in colony.Crops do
		if crop.Stage >= GameConfig.CropStages then
			local key = "F:" .. i
			if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
				table.insert(reap, { Index = i, Key = key })
			end
		end
	end
	if next(seeds) ~= nil then
		for i = 1, NN do
			local kind = FarmingService.fieldCrop(colony, i)
			if kind and seeds[kind] and colony.Crops[i] == nil and colony.BuildingAt[i] == nil then
				local key = "F:" .. i
				if not ColonyService.isReserved(colony, key) and not isUnreachable(colony, key) then
					table.insert(sow, { Index = i, Key = key })
				end
			end
		end
	end
	if tryNearest(colony, c, reap, false, function(candidate)
		c.Job = { Kind = "Reap", Phase = "ToTarget", Key = candidate.Key, Target = candidate.Index }
		c.Activity = "Heading to a ripe crop"
	end) then
		EquipmentService.autoTool(colony, c, "Farm")
		return true
	end
	if tryNearest(colony, c, sow, false, function(candidate)
		c.Job = { Kind = "Sow", Phase = "ToTarget", Key = candidate.Key, Target = candidate.Index }
		c.Activity = "Heading to the field"
	end) then
		EquipmentService.autoTool(colony, c, "Farm")
		return true
	end
	return false
end

-- Guard priority: go after the wolf closest to camp (within 15 tiles); CombatService then
-- runs the fight like an ordered attack.
local GUARD_RADIUS = 15
local function tryGuard(colony: Colony, c: ColonistRuntime): boolean
	local cx, cy = GridMath.fromIndex(ColonyService.campCenter(colony))
	local best, bestD = nil, GUARD_RADIUS * GUARD_RADIUS
	for _, w in colony.Wolves do
		if w.State ~= "Leave" then
			local d = (w.X - cx) ^ 2 + (w.Y - cy) ^ 2
			if d < bestD then
				best, bestD = w, d
			end
		end
	end
	if not best then
		return false
	end
	c.Job = { Kind = "Attack", Phase = "Chase", Target = 0, Item = best.Id }
	c.State = "Fighting"
	c.Activity = "Guarding the camp"
	return true
end

local FINDERS: { [string]: (Colony, ColonistRuntime) -> boolean } = {
	Gather = tryGather,
	Haul = tryHaul,
	Build = tryBuild,
	Craft = tryCraft,
	Farm = tryFarm,
	Guard = tryGuard,
}

local function tryWander(colony: Colony, c: ColonistRuntime): boolean
	EquipmentService.autoWeapon(colony, c) -- guards arm themselves when there is nothing else to do
	if math.random() > 0.35 then
		return false
	end
	local x, y = math.round(c.X), math.round(c.Y)
	for _ = 1, 6 do
		local tx, ty = x + math.random(-3, 3), y + math.random(-3, 3)
		if GridMath.inBounds(tx, ty) then
			local target = GridMath.toIndex(tx, ty)
			if ColonyService.isWalkable(colony, target) and startPath(colony, c, target, false) then
				c.Job = { Kind = "Wander", Phase = "Walk", Target = target }
				c.Activity = "Strolling"
				return true
			end
		end
	end
	return false
end

-- Run for the fire when a wolf is close.
local function tryFlee(colony: Colony, c: ColonistRuntime): boolean
	if tryWarm(colony, c, GameConfig.Wolves.FireFearRadius) then
		c.Activity = if c.State == "Moving" then "Running from wolves!" else "Hiding by the fire"
		return true
	end
	return false
end

local function decide(colony: Colony, c: ColonistRuntime): boolean
	local needs = c.Data.Needs
	-- guards (Guard priority 1) stand and fight instead of running to the fire
	if threatOf(colony, c) and c.Data.Priorities.Guard ~= 1 and tryFlee(colony, c) then
		return true
	end
	if needs.Hunger < NEEDS.HungerThreshold and tryEat(colony, c) then
		return true
	end
	if needs.Thirst < NEEDS.ThirstThreshold and tryDrink(colony, c) then
		return true
	end
	if needs.Sleep < NEEDS.SleepThreshold and trySleep(colony, c) then
		return true
	end
	local night = isNight(colony)
	if needs.Warmth < NEEDS.WarmthThreshold or (night and needs.Warmth < DN.SeekWarmthAtNight) then
		if tryWarm(colony, c) then
			return true
		end
	end
	-- at night the clan turns in once they're a bit tired
	if night and needs.Sleep < DN.NightSleepBelow and trySleep(colony, c) then
		return true
	end

	local priorities = c.Data.Priorities
	if not Appearance.canWork(c.Data.Id, c.Data.Age) then
		return tryWander(colony, c) -- babies and children play instead of working
	end
	for level = 1, GameConfig.MaxPriority do
		for _, job in GameConfig.JobTypes do
			if priorities[job] == level then
				local finder = FINDERS[job]
				if finder and finder(colony, c) then
					return true
				end
			end
		end
	end
	return tryWander(colony, c)
end

-- Arrival & completion ------------------------------------------------------------------

local function onArrive(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	c.Path = nil
	if not job then
		setIdle(c, 0)
		return
	end

	if job.Kind == "Gather" then
		local node = ItemsConfig.ResourceNodes[colony.Resources[job.Target]]
		if not node or colony.Zones[job.Target] ~= GameConfig.ZoneKinds[node.Zone].Code then
			ColonistAIService.abortJob(colony, c)
			return
		end
		c.State = "Working"
		c.WorkTotal = node.WorkSeconds
		c.WorkLeft = node.WorkSeconds
		c.Activity = node.Verb .. " " .. string.lower(node.DisplayName)
	elseif job.Kind == "Sow" or job.Kind == "Reap" then
		local kind = FarmingService.fieldCrop(colony, job.Target)
		local ok = if job.Kind == "Reap" then FarmingService.isRipe(colony, job.Target)
			else kind ~= nil and colony.Crops[job.Target] == nil
		if not ok then
			ColonistAIService.finishJob(colony, c)
			return
		end
		local crop = colony.Crops[job.Target]
		local def = GameConfig.Crops[if job.Kind == "Reap" and crop then crop.Kind else kind :: string]
		c.State = "Working"
		c.WorkTotal = if job.Kind == "Reap" then def.ReapSeconds else def.SowSeconds
		c.WorkLeft = c.WorkTotal
		c.Activity = if job.Kind == "Reap" then "Harvesting" else "Sowing"
	elseif job.Kind == "Research" then
		if not ResearchService.needsWork(colony) then
			ColonistAIService.finishJob(colony, c)
			return
		end
		c.State = "Working"
		c.WorkTotal = RESEARCH_CHUNK
		c.WorkLeft = RESEARCH_CHUNK
		c.Activity = "Researching"
	elseif job.Kind == "Craft" then
		local recipe = CraftingService.takeJob(colony, job.BuildingId or "Workbench") -- BuildingId holds the station type
		if not recipe then
			ColonistAIService.finishJob(colony, c)
			return
		end
		job.Item = recipe -- held materials: refunded by abortJob if the craft is cut short
		local seconds = CraftingService.workSeconds(recipe)
		c.State = "Working"
		c.WorkTotal = seconds
		c.WorkLeft = seconds
		c.Activity = "Crafting " .. string.lower(ItemsConfig.Items[recipe].DisplayName)
	elseif job.Kind == "Haul" then
		if job.Phase == "ToItem" then
			local item, count = ColonyService.takeGround(colony, job.Target, GameConfig.CarryCapacity)
			ColonyService.release(colony, job.Key)
			job.Key = nil
			if not item or count == 0 then
				setIdle(c, 0)
				return
			end
			c.Carrying = { Item = item, Count = count }
			if not nearestStockpilePath(colony, c) then
				ColonistAIService.abortJob(colony, c)
				return
			end
			job.Phase = "ToStockpile"
			c.Activity = "Hauling " .. string.lower(ItemsConfig.Items[item].DisplayName)
		else
			local carry = c.Carrying
			if carry and ColonyService.isStockpileTile(colony, tileOf(c)) then
				ColonyService.deposit(colony, carry.Item, carry.Count)
				c.Carrying = nil
				ColonistAIService.finishJob(colony, c)
			else
				ColonistAIService.abortJob(colony, c)
			end
		end
	elseif job.Kind == "Build" then
		local building = if job.BuildingId then colony.Buildings[job.BuildingId] else nil
		if not building or not ColonyService.isBlueprint(building) then
			ColonistAIService.abortJob(colony, c)
			return
		end
		local def = BuildingsConfig[building.Type]
		local meta = building.Metadata :: { [string]: any }
		if job.Phase == "ToStockpile" then
			local item = job.Item :: string
			local missing = ColonyService.missingMaterials(building)[item] or 0
			local taken = ColonyService.withdraw(colony, item, math.min(missing, GameConfig.CarryCapacity))
			if taken == 0 then
				ColonistAIService.abortJob(colony, c)
				return
			end
			c.Carrying = { Item = item, Count = taken }
			if not startPath(colony, c, job.Target, true) then
				ColonistAIService.abortJob(colony, c)
				return
			end
			job.Phase = "ToSite"
			c.Activity = "Carrying " .. string.lower(ItemsConfig.Items[item].DisplayName) .. " to " .. def.DisplayName
		elseif job.Phase == "ToSite" then
			local carry = c.Carrying
			if carry then
				local delivered: { [string]: number } = meta.Delivered or {}
				delivered[carry.Item] = (delivered[carry.Item] or 0) + carry.Count
				meta.Delivered = delivered
				c.Carrying = nil
				ColonyService.buildingChanged(colony, building)
			end
			if next(ColonyService.missingMaterials(building)) ~= nil then
				ColonistAIService.finishJob(colony, c) -- more trips needed; re-plan next tick
				return
			end
			local done = meta.Progress or 0
			c.State = "Working"
			c.WorkTotal = def.BuildSeconds
			c.WorkLeft = math.max(0.1, def.BuildSeconds - done)
			job.Phase = "Working"
			c.Activity = "Building " .. def.DisplayName
		end
	elseif job.Kind == "Eat" then
		if not ColonyService.isStockpileTile(colony, tileOf(c)) then
			ColonistAIService.abortJob(colony, c)
			return
		end
		c.State = "Working"
		c.WorkTotal = NEEDS.EatSeconds
		c.WorkLeft = NEEDS.EatSeconds
		c.Activity = "Eating"
	elseif job.Kind == "Drink" then
		c.State = "Working"
		c.WorkTotal = NEEDS.DrinkSeconds
		c.WorkLeft = NEEDS.DrinkSeconds
		c.Activity = "Drinking"
	elseif job.Kind == "Sleep" then
		c.State = "Sleeping"
		c.Activity = "Sleeping in bed"
	elseif job.Kind == "Warm" then
		job.Phase = "AtFire"
		c.State = "Working"
		c.WorkTotal = 6
		c.WorkLeft = 6
		c.Activity = "Warming up by the fire"
	else
		ColonistAIService.finishJob(colony, c)
	end
end

local function completeWork(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	if not job then
		setIdle(c, 0)
		return
	end
	if job.Kind == "Gather" then
		local node = ItemsConfig.ResourceNodes[colony.Resources[job.Target]]
		ColonyService.harvest(colony, job.Target)
		gainSkill(c, "Gather", 0.05)
		if node then
			ResearchService.record(colony, node.Zone, node.Item)
		end
	elseif job.Kind == "Sow" then
		local kind = FarmingService.fieldCrop(colony, job.Target)
		if kind and FarmingService.sow(colony, job.Target, kind) then
			gainSkill(c, "Farm", 0.04)
		end
	elseif job.Kind == "Reap" then
		if FarmingService.reap(colony, job.Target) then
			gainSkill(c, "Farm", 0.06)
		end
	elseif job.Kind == "Research" then
		ResearchService.addWork(colony, RESEARCH_CHUNK)
		gainSkill(c, "Craft", 0.05)
		if ResearchService.needsWork(colony) then
			c.WorkLeft = c.WorkTotal -- keep studying while there is work left
			return
		end
	elseif job.Kind == "Craft" then
		if job.Item then
			CraftingService.finish(colony, job.Item)
			job.Item = nil
		end
		gainSkill(c, "Craft", 0.08)
	elseif job.Kind == "Build" then
		local building = if job.BuildingId then colony.Buildings[job.BuildingId] else nil
		if building and ColonyService.isBlueprint(building) then
			ColonyService.completeBuilding(colony, building)
			gainSkill(c, "Build", 0.08)
			ResearchService.record(colony, "Build", building.Type)
		end
	elseif job.Kind == "Eat" then
		eatNow(colony, c)
	elseif job.Kind == "Drink" then
		c.Data.Needs.Thirst = 100
	elseif job.Kind == "Warm" then
		-- keep warming while it's cold out and they aren't toasty yet
		local wolvesNear = false
		for _, w in colony.Wolves do
			if w.State ~= "Leave" and math.abs(w.X - c.X) + math.abs(w.Y - c.Y) <= GameConfig.Wolves.ThreatRadius + 2 then
				wolvesNear = true
				break
			end
		end
		if wolvesNear or (c.Data.Needs.Warmth < 95 and isNight(colony) and c.Data.Needs.Sleep >= DN.NightSleepBelow) then
			c.WorkLeft = c.WorkTotal
			return
		end
	end
	ColonistAIService.finishJob(colony, c)
end

-- Per-tick updates --------------------------------------------------------------------

local function sayWarning(colony: Colony, c: ColonistRuntime, kind: string, text: string)
	local rc = c :: any
	rc.WarnAt = rc.WarnAt or {}
	local now = os.clock()
	if (rc.WarnAt[kind] or 0) <= now then
		rc.WarnAt[kind] = now + WARN_SECONDS
		ColonyService.notice(colony, text)
	end
end

local function updateWarmth(colony: Colony, c: ColonistRuntime, dt: number)
	local needs = c.Data.Needs
	local job = c.Job
	local rate
	if nearHeat(colony, tileOf(c)) then
		rate = DN.WarmthFireRecover
	elseif c.State == "Sleeping" and job ~= nil and job.Phase == "ToBed" then
		rate = DN.WarmthShelterRecover -- tucked into a tent or bed
	elseif isNight(colony) then
		rate = -DN.WarmthNightDecay * (if hasTrait(c, "Hardy") then 0.7 else 1)
	else
		rate = DN.WarmthDayRecover
	end
	needs.Warmth = math.clamp(needs.Warmth + rate * dt, 0, 100)
	if needs.Warmth <= 0 then
		sayWarning(colony, c, "cold", c.Data.Name .. " is freezing! Get to the fire.")
	end
	if needs.Hunger <= 0 then
		sayWarning(colony, c, "food", c.Data.Name .. " is starving! Forage more berries.")
	end
	if needs.Thirst <= 0 then
		sayWarning(colony, c, "water", c.Data.Name .. " is parched! Build a Well near camp.")
	end
end

local function updateNeeds(c: ColonistRuntime, dt: number)
	local needs = c.Data.Needs
	local hungerRate = NEEDS.HungerDecayPerSecond * (if hasTrait(c, "Glutton") then 1.3 else 1)
	if c.State == "Sleeping" then
		hungerRate *= 0.5
	end
	needs.Hunger = math.max(0, needs.Hunger - hungerRate * dt)
	local thirstRate = NEEDS.ThirstDecayPerSecond * (if c.State == "Sleeping" then 0.5 else 1)
	needs.Thirst = math.max(0, needs.Thirst - thirstRate * dt)
	if c.State == "Downed" then
		needs.Health = math.min(100, needs.Health + NEEDS.HealthRegenDownedPerSecond * dt)
	elseif needs.Health < 100 and needs.Hunger > 0 and needs.Thirst > 0 then
		needs.Health = math.min(100, needs.Health + NEEDS.HealthRegenPerSecond * dt)
	end
	if c.State ~= "Sleeping" then
		local sleepRate = NEEDS.SleepDecayPerSecond * (if hasTrait(c, "Sleepyhead") then 1.3 else 1)
		needs.Sleep = math.max(0, needs.Sleep - sleepRate * dt)
	end
end

local function advanceMove(colony: Colony, c: ColonistRuntime, dt: number)
	local path = c.Path
	if not path then
		onArrive(colony, c)
		return
	end
	local budget = ColonistAIService.moveSpeed(c) * dt
	while budget > 0 do
		local nextIndex = path[c.PathPos]
		if nextIndex == nil then
			break
		end
		if not ColonyService.isWalkable(colony, nextIndex) then
			-- Something was built in the way: re-plan once, otherwise give up.
			if not startPath(colony, c, c.PathTarget, c.PathAdjacent) then
				ColonistAIService.abortJob(colony, c)
			end
			return
		end
		local nx, ny = GridMath.fromIndex(nextIndex)
		local dx, dy = nx - c.X, ny - c.Y
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist <= budget then
			c.X, c.Y = nx, ny
			budget -= dist
			c.PathPos += 1
		else
			c.X += dx / dist * budget
			c.Y += dy / dist * budget
			budget = 0
		end
	end
	if c.PathPos > #path then
		onArrive(colony, c)
	end
end

local function advanceWork(colony: Colony, c: ColonistRuntime, dt: number)
	local job = c.Job
	if not job then
		setIdle(c, 0)
		return
	end
	local skill = if job.Kind == "Build" then "Build"
		elseif job.Kind == "Gather" then "Gather"
		elseif job.Kind == "Research" or job.Kind == "Craft" then "Craft"
		elseif job.Kind == "Sow" or job.Kind == "Reap" then "Farm"
		else nil
	local zone: string? = nil
	if job.Kind == "Gather" then
		local node = ItemsConfig.ResourceNodes[colony.Resources[job.Target]]
		zone = if node then node.Zone else nil
	elseif job.Kind == "Sow" or job.Kind == "Reap" then
		zone = "Farm" -- the hoe's WorkBonus
	elseif job.Kind == "Build" then
		zone = "Build" -- the hammer's WorkBonus
	elseif job.Kind == "Craft" and job.BuildingId == "StoneHearth" then
		zone = "Cook" -- the frying pan's WorkBonus
	end
	local speed = if skill then ColonistAIService.workSpeed(c, skill, zone) else 1
	c.WorkLeft -= dt * speed
	if job.Kind == "Build" and job.BuildingId then
		local building = colony.Buildings[job.BuildingId]
		if building and building.Metadata then
			building.Metadata.Progress = math.max(0, c.WorkTotal - c.WorkLeft)
		end
	end
	if c.WorkLeft <= 0 then
		completeWork(colony, c)
	end
end

local function advanceSleep(colony: Colony, c: ColonistRuntime, dt: number)
	local job = c.Job
	local inBed = job ~= nil and job.Phase == "ToBed"
	local rate = if inBed then NEEDS.SleepRecoverBed else NEEDS.SleepRecoverGround
	local needs = c.Data.Needs
	needs.Sleep = math.min(100, needs.Sleep + rate * dt)
	if needs.Sleep >= 100 or needs.Hunger < NEEDS.HungerCritical and anyFoodInStockpile(colony) then
		ColonistAIService.finishJob(colony, c)
	end
end

-- Interrupt normal work when a need becomes critical.
local function checkInterrupt(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	if not job then
		return
	end
	-- a wolf nearby beats everything except already heading for the fire. Warming in place
	-- outside the wolves' fear radius is interrupted too, so they move in closer.
	local headingToFire = job.Kind == "Warm" and job.Phase == "ToFire"
	-- a villager ordered to attack stands their ground (CombatService)
	if not headingToFire and job.Kind ~= "Attack" and threatOf(colony, c) and #heatTiles(colony) > 0 then
		ColonistAIService.abortJob(colony, c)
		c.ThinkCooldown = 0
		return
	end
	if job.Kind == "Eat" or job.Kind == "Sleep" or job.Kind == "Drink" then
		return
	end
	local needs = c.Data.Needs
	local freezing = needs.Warmth < NEEDS.WarmthThreshold / 2 and job.Kind ~= "Warm"
	local parched = needs.Thirst < NEEDS.ThirstCritical
	if (needs.Hunger < NEEDS.HungerCritical and anyFoodInStockpile(colony)) or needs.Sleep < NEEDS.SleepCritical or freezing or parched then
		ColonistAIService.abortJob(colony, c)
		c.ThinkCooldown = 0
	end
end

-- Health hit 0: drop what they're doing and lie still until they recover.
function ColonistAIService.knockDown(colony: Colony, c: ColonistRuntime)
	ColonistAIService.abortJob(colony, c)
	c.State = "Downed"
	c.Activity = "Downed - recovering"
	ColonyService.notice(colony, c.Data.Name .. " was mauled and is down! Keep the wolves away.")
end

-- Advance the day clock and announce dusk and dawn.
local function advanceClock(colony: Colony, dt: number)
	local save = colony.Save
	local before = save.Clock or DN.StartClock
	local after = before + dt / DN.DayLength
	if after >= 1 then
		after -= 1
		save.Day = (save.Day or 1) + 1
		ColonyService.notice(colony, "Day " .. tostring(save.Day) .. " dawns. The clan survived the night!")
	elseif before < DN.NightStart and after >= DN.NightStart then
		ColonyService.notice(colony, "Night falls. It's getting cold - villagers gather at the fire.")
	end
	save.Clock = after
end

function ColonistAIService.step(colony: Colony, dt: number)
	stepColony = colony
	advanceClock(colony, dt)
	for _, c in colony.Colonists do
		updateNeeds(c, dt)
		updateWarmth(colony, c, dt)
		if c.State == "Downed" then
			if c.Data.Needs.Health >= NEEDS.DownedRecoverTo then
				setIdle(c, 0.5)
				if c.PossessedBy ~= nil then
					c.State = "Possessed"
					c.Activity = "Back on their feet"
				end
				ColonyService.notice(colony, c.Data.Name .. " is back on their feet.")
			end
			continue
		end
		if c.Data.Needs.Health <= 0 then
			ColonistAIService.knockDown(colony, c)
			continue
		end
		if c.PossessedBy ~= nil then
			continue -- PossessionService handles Play mode
		end
		if c.State == "Moving" then
			advanceMove(colony, c, dt)
		elseif c.State == "Working" then
			advanceWork(colony, c, dt)
		elseif c.State == "Sleeping" then
			advanceSleep(colony, c, dt)
		end
		checkInterrupt(colony, c)
		if c.State == "Idle" then
			c.ThinkCooldown -= dt
			if c.ThinkCooldown <= 0 then
				if not decide(colony, c) then
					c.ThinkCooldown = 1
				end
			end
		end
	end
end

return ColonistAIService
