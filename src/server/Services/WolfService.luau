--!strict
-- Night wolves (docs/REVISIONS.md #3).
--
-- At dusk a pack comes ashore far from camp: GameConfig.Wolves.BaseCount wolves, plus
-- ExtraCount more once the clan has more than BigClanSize villagers. Each wolf hunts the
-- nearest villager who is up and about, bites when it gets close, and will not step
-- into the light of a fire. A wolf that is hit backs off for a moment. At dawn the pack
-- runs back to the shore and is gone. Wolves live only in memory and are never saved.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))

local ColonyService = require(script.Parent.ColonyService)
local ColonistAIService = require(script.Parent.ColonistAIService)
local ResearchService = require(script.Parent.ResearchService)

type Colony = ColonyService.Colony
type ColonistRuntime = ColonyService.ColonistRuntime
type Wolf = ColonyService.Wolf

local W = GameConfig.Wolves
local N = GameConfig.GridSize
local MAX_EXPANDED = 2500 -- keeps a wolf's path search cheap; it re-plans every second anyway

local WolfService = {}

local nextWolf = 0
-- fire tiles for the colony being stepped, worked out once per tick
local fires: { number } = {}

local function packSize(colony: Colony): number
	return W.BaseCount + (if #colony.Colonists > W.BigClanSize then W.ExtraCount else 0)
end

local function inFireLight(index: number): boolean
	for _, f in fires do
		if GridMath.manhattan(f, index) <= W.FireFearRadius then
			return true
		end
	end
	return false
end

local function tileOfWolf(w: Wolf): number
	return GridMath.toIndex(math.clamp(math.round(w.X), 0, N - 1), math.clamp(math.round(w.Y), 0, N - 1))
end

-- Walkable shore tiles far from camp, spread around the island.
local function spawnTiles(colony: Colony, count: number): { number }
	local camp = ColonyService.campCenter(colony)
	local candidates = {}
	for i = 1, N * N do
		if colony.Terrain[i] == "S" and ColonyService.isWalkable(colony, i) and GridMath.manhattan(camp, i) >= W.SpawnMinDistance then
			table.insert(candidates, i)
		end
	end
	local picked = {}
	if #candidates == 0 then
		return picked
	end
	-- one pick from each of `count` equal slices of the list, so the pack comes from all sides
	local rng = Random.new()
	local slice = math.max(1, math.floor(#candidates / count))
	for k = 1, count do
		local i = math.clamp((k - 1) * slice + rng:NextInteger(1, slice), 1, #candidates)
		table.insert(picked, candidates[i])
	end
	return picked
end

local function spawnPack(colony: Colony)
	local tiles = spawnTiles(colony, packSize(colony))
	for _, index in tiles do
		local x, y = GridMath.fromIndex(index)
		nextWolf += 1
		table.insert(colony.Wolves, {
			Id = "wolf" .. nextWolf,
			X = x,
			Y = y,
			State = "Hunt",
			Health = W.Health,
			TargetId = nil,
			Path = nil,
			PathPos = 1,
			RepathIn = 0,
			BiteIn = 0,
			FleeUntil = 0,
			HomeIndex = index,
		})
	end
	if #tiles > 0 then
		ColonyService.notice(colony, string.format("Wolves howl on the shore! %d are coming. Stay near the fire.", #tiles))
	end
end

-- The nearest villager who is up and not standing in fire light.
local function preyFor(colony: Colony, w: Wolf): ColonistRuntime?
	local best: ColonistRuntime? = nil
	local bestDist = math.huge
	for _, c in colony.Colonists do
		if c.State ~= "Downed" and not inFireLight(ColonistAIService.tileOf(c)) then
			local d = math.abs(c.X - w.X) + math.abs(c.Y - w.Y)
			if d < bestDist then
				best, bestDist = c, d
			end
		end
	end
	return best
end

local function planPath(colony: Colony, w: Wolf, target: number, adjacent: boolean, avoidFire: boolean): boolean
	local path = GridMath.findPath(tileOfWolf(w), {
		isWalkable = function(i: number): boolean
			return ColonyService.isWalkable(colony, i) and not (avoidFire and inFireLight(i))
		end,
		isGoal = function(i: number): boolean
			if adjacent then
				return GridMath.manhattan(i, target) <= 1
			end
			return i == target
		end,
		heuristicTarget = target,
		maxExpanded = MAX_EXPANDED,
	})
	w.Path = path
	w.PathPos = 1
	return path ~= nil
end

local function walk(w: Wolf, dt: number)
	local path = w.Path
	if not path then
		return
	end
	local budget = W.Speed * dt
	while budget > 0 do
		local nextIndex = path[w.PathPos]
		if nextIndex == nil then
			w.Path = nil
			return
		end
		if w.State == "Hunt" and inFireLight(nextIndex) then
			w.Path = nil -- a fire was lit on the way
			return
		end
		local nx, ny = GridMath.fromIndex(nextIndex)
		local dx, dy = nx - w.X, ny - w.Y
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist <= budget then
			w.X, w.Y = nx, ny
			budget -= dist
			w.PathPos += 1
		else
			w.X += dx / dist * budget
			w.Y += dy / dist * budget
			budget = 0
		end
	end
end

local function bite(colony: Colony, w: Wolf, c: ColonistRuntime)
	local needs = c.Data.Needs
	needs.Health = math.max(0, needs.Health - W.BiteDamage)
	w.BiteIn = W.BiteCooldown
	w.State = "Bite"
	if needs.Health <= 0 and c.State ~= "Downed" then
		ColonistAIService.knockDown(colony, c)
	elseif c.State == "Sleeping" then
		-- a bite wakes a sleeper; on their next think they see the wolf and run for the fire
		ColonistAIService.abortJob(colony, c)
		ColonyService.notice(colony, c.Data.Name .. " wakes up to a wolf bite!")
	end
end

-- Play mode: the player swings at a wolf next to (x, y). Returns true if one was hit.
function WolfService.hitNear(colony: Colony, x: number, y: number, damage: number, reach: number?, aimX: number?, aimY: number?): boolean
	-- Melee and bare hands hit the closest one within reach of the swing (x, y). A ranged
	-- weapon (reach above 2) hits the one closest to where the player clicked (aimX, aimY),
	-- if it is within 1.5 tiles of the click and within reach (research-crafting design).
	local r = reach or 1.8
	local ranged = r > 2 and aimX ~= nil and aimY ~= nil
	local best: Wolf? = nil
	local bestDist = if ranged then 1.5 else r
	for _, w in colony.Wolves do
		local fromSwing = math.sqrt((w.X - x) ^ 2 + (w.Y - y) ^ 2)
		local d = if ranged then math.sqrt((w.X - (aimX :: number)) ^ 2 + (w.Y - (aimY :: number)) ^ 2) else fromSwing
		if d < bestDist and fromSwing <= r and w.State ~= "Leave" then
			best, bestDist = w, d
		end
	end
	if not best then
		return false
	end
	best.Health -= damage
	ResearchService.record(colony, "WolfHit", nil)
	best.FleeUntil = os.clock() + W.FleeAfterHurt
	best.State = "Flee"
	best.Path = nil
	if best.Health <= 0 then
		local i = table.find(colony.Wolves, best)
		if i then
			table.remove(colony.Wolves, i)
		end
		colony.WolvesDirty = true
		ColonyService.notice(colony, "A wolf was driven off for good!")
		ResearchService.record(colony, "WolfKill", nil)
	end
	return true
end

-- Returns false when the wolf is gone (back home at dawn, or no way back).
local function stepWolf(colony: Colony, w: Wolf, dt: number, night: boolean): boolean
	w.BiteIn = math.max(0, w.BiteIn - dt)
	w.RepathIn -= dt

	if not night and w.State ~= "Leave" then
		w.State = "Leave"
		w.Path = nil
	end

	if w.State == "Leave" then
		if not w.Path then
			if tileOfWolf(w) == w.HomeIndex or not planPath(colony, w, w.HomeIndex, false, false) then
				return false
			end
		end
		walk(w, dt)
		return w.Path ~= nil
	end

	if w.State == "Flee" then
		if os.clock() >= w.FleeUntil then
			w.State = "Hunt"
			w.Path = nil
		elseif not w.Path then
			planPath(colony, w, w.HomeIndex, false, false)
		end
		walk(w, dt)
		return true
	end

	-- Hunt / Bite
	local prey = preyFor(colony, w)
	if not prey then
		w.State = "Hunt"
		w.TargetId = nil
		w.Path = nil
		return true -- everyone is safe by the fire: wait in the dark
	end
	local dist = math.sqrt((prey.X - w.X) ^ 2 + (prey.Y - w.Y) ^ 2)
	if dist <= W.BiteRange then
		if w.BiteIn <= 0 then
			bite(colony, w, prey)
		end
		return true
	end
	w.State = "Hunt"
	if prey.Data.Id ~= w.TargetId or w.RepathIn <= 0 or not w.Path then
		w.TargetId = prey.Data.Id
		w.RepathIn = W.RepathSeconds
		planPath(colony, w, ColonistAIService.tileOf(prey), true, true)
	end
	walk(w, dt)
	return true
end

function WolfService.step(colony: Colony, dt: number)
	local night = ColonistAIService.isNight(colony)
	local rc = colony :: any
	-- one pack per night, sent at dusk
	if night and not rc.PackSentTonight then
		rc.PackSentTonight = true
		fires = ColonistAIService.heatTiles(colony)
		spawnPack(colony)
	elseif not night then
		rc.PackSentTonight = nil
	end
	if #colony.Wolves == 0 then
		return
	end
	fires = ColonistAIService.heatTiles(colony)
	local keep = {}
	for _, w in colony.Wolves do
		if stepWolf(colony, w, dt, night) then
			table.insert(keep, w)
		end
	end
	if #keep ~= #colony.Wolves then
		colony.Wolves = keep
		colony.WolvesDirty = true
		if #keep == 0 and not night then
			ColonyService.notice(colony, "The wolves slink back into the dark.")
		end
	end
end

return WolfService
