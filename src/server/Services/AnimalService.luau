--!strict
-- Wild animals (docs/REVISIONS.md #13): cows, sheep and deer roam the grass away from camp.
-- They graze, rest and wander, and run from villagers and wolves that come close; deer are
-- the shyest, cows the calmest. In Play mode an E swing hits one, and a dead animal drops
-- raw meat on the ground. A herd tops itself back up after a while. Animals live only in
-- memory, like wolves, and are never saved.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Colony = ColonyService.Colony
type Animal = ColonyService.Animal

local A = GameConfig.Animals
local N = GameConfig.GridSize
local MAX_EXPANDED = 1200

local AnimalService = {}

local nextAnimal = 0

local function tileOf(a: Animal): number
	return GridMath.toIndex(math.clamp(math.round(a.X), 0, N - 1), math.clamp(math.round(a.Y), 0, N - 1))
end

local function grassFarFromCamp(colony: Colony, index: number): boolean
	local terrain = colony.Terrain[index]
	return (terrain == "G" or terrain == "Y") and ColonyService.isWalkable(colony, index)
		and GridMath.manhattan(ColonyService.campCenter(colony), index) >= A.MinCampDistance
end

local function insertAnimal(colony: Colony, kind: string, x: number, y: number, tamed: boolean)
	nextAnimal += 1
	table.insert(colony.Animals, {
		Id = "animal" .. nextAnimal,
		Kind = kind,
		X = x,
		Y = y,
		State = "Graze",
		Health = A.Kinds[kind].Health,
		Path = nil,
		PathPos = 1,
		StateLeft = 2 + math.random() * 4,
		ThreatCheck = 0,
		Tamed = if tamed then true else nil,
	})
end

-- A villager in Play mode carrying this animal's lure food, close enough to draw it along.
local function lurer(colony: Colony, a: Animal): ColonyService.ColonistRuntime?
	local want = A.Kinds[a.Kind].LureItem
	local best, bestD = nil, A.LureRadius * A.LureRadius
	for _, c in colony.Colonists do
		local carry = c.Carrying
		if c.PossessedBy ~= nil and carry and carry.Item == want then
			local d = (c.X - a.X) ^ 2 + (c.Y - a.Y) ^ 2
			if d < bestD then
				best, bestD = c, d
			end
		end
	end
	return best
end

local function spawn(colony: Colony, kind: string): boolean
	local rng = Random.new()
	-- herds keep together: start next to an animal of the same kind when there is one
	local near: Animal? = nil
	for _, a in colony.Animals do
		if a.Kind == kind then
			near = a
			break
		end
	end
	for _ = 1, 60 do
		local x, y
		if near then
			x = math.clamp(math.round(near.X) + rng:NextInteger(-4, 4), 0, N - 1)
			y = math.clamp(math.round(near.Y) + rng:NextInteger(-4, 4), 0, N - 1)
		else
			x, y = rng:NextInteger(0, N - 1), rng:NextInteger(0, N - 1)
		end
		local index = GridMath.toIndex(x, y)
		if grassFarFromCamp(colony, index) then
			insertAnimal(colony, kind, x, y, false)
			return true
		end
	end
	return false
end

local function planPath(colony: Colony, a: Animal, target: number): boolean
	local path = GridMath.findPath(tileOf(a), {
		isWalkable = function(i: number): boolean
			return ColonyService.isWalkable(colony, i)
		end,
		isGoal = function(i: number): boolean
			return i == target
		end,
		heuristicTarget = target,
		maxExpanded = MAX_EXPANDED,
	})
	a.Path = path
	a.PathPos = 1
	return path ~= nil and #path > 0
end

local function walk(a: Animal, speed: number, dt: number)
	local path = a.Path
	if not path then
		return
	end
	local budget = speed * dt
	while budget > 0 do
		local nextIndex = path[a.PathPos]
		if nextIndex == nil then
			a.Path = nil
			return
		end
		local nx, ny = GridMath.fromIndex(nextIndex)
		local dx, dy = nx - a.X, ny - a.Y
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist <= budget then
			a.X, a.Y = nx, ny
			budget -= dist
			a.PathPos += 1
		else
			a.X += dx / dist * budget
			a.Y += dy / dist * budget
			budget = 0
		end
	end
end

-- Nearest villager or wolf inside this animal's fear radius, as a position.
local function threatNear(colony: Colony, a: Animal): (number?, number?)
	local r = A.Kinds[a.Kind].FearRadius
	local bx, by, bd = nil, nil, r * r
	for _, c in colony.Colonists do
		-- tamed animals trust villagers and only run from wolves
		if c.State ~= "Downed" and not a.Tamed then
			local d = (c.X - a.X) ^ 2 + (c.Y - a.Y) ^ 2
			if d < bd then
				bx, by, bd = c.X, c.Y, d
			end
		end
	end
	for _, w in colony.Wolves do
		if w.State ~= "Leave" then
			local d = (w.X - a.X) ^ 2 + (w.Y - a.Y) ^ 2
			if d < bd then
				bx, by, bd = w.X, w.Y, d
			end
		end
	end
	return bx, by
end

-- Run directly away from (tx, ty), to the farthest reachable walkable tile on that line.
local function flee(colony: Colony, a: Animal, tx: number, ty: number)
	local dx, dy = a.X - tx, a.Y - ty
	local len = math.max(0.001, math.sqrt(dx * dx + dy * dy))
	dx, dy = dx / len, dy / len
	for dist = A.FleeDistance, 2, -2 do
		local x = math.clamp(math.round(a.X + dx * dist), 0, N - 1)
		local y = math.clamp(math.round(a.Y + dy * dist), 0, N - 1)
		local target = GridMath.toIndex(x, y)
		if ColonyService.isWalkable(colony, target) and planPath(colony, a, target) then
			a.State = "Run"
			a.StateLeft = A.Kinds[a.Kind].PanicSeconds
			return
		end
	end
end

local function idleNext(colony: Colony, a: Animal)
	local kind = A.Kinds[a.Kind]
	local roll = math.random()
	if roll < 0.45 then
		a.State = "Graze"
		a.StateLeft = 3 + math.random() * 5
	elseif roll < 0.7 then
		-- a short stroll to a nearby grass tile
		local x = math.clamp(math.round(a.X) + math.random(-5, 5), 0, N - 1)
		local y = math.clamp(math.round(a.Y) + math.random(-5, 5), 0, N - 1)
		local target = GridMath.toIndex(x, y)
		local ok = if a.Tamed
			then ColonyService.isWalkable(colony, target) and GridMath.manhattan(ColonyService.campCenter(colony), target) <= A.TamedRoam
			else grassFarFromCamp(colony, target)
		if ok and planPath(colony, a, target) then
			a.State = "Walk"
			a.StateLeft = 12
		else
			a.State = "Idle"
			a.StateLeft = 2
		end
	elseif roll < 0.7 + kind.RestChance then
		a.State = "Rest"
		a.StateLeft = 6 + math.random() * 8
	else
		a.State = "Idle"
		a.StateLeft = 2 + math.random() * 3
	end
end

local function stepAnimal(colony: Colony, a: Animal, dt: number)
	local kind = A.Kinds[a.Kind]
	a.StateLeft -= dt
	a.ThreatCheck -= dt
	if a.ThreatCheck <= 0 then
		a.ThreatCheck = 0.4
		-- food beats fear: follow a villager carrying the lure item (Minecraft style)
		local lead = lurer(colony, a)
		if lead then
			local target = GridMath.toIndex(math.clamp(math.round(lead.X), 0, N - 1), math.clamp(math.round(lead.Y), 0, N - 1))
			if GridMath.manhattan(tileOf(a), target) > 1 and planPath(colony, a, target) then
				a.Path = if a.Path and #a.Path > 1 then { table.unpack(a.Path, 1, #a.Path - 1) } else nil -- stop beside them
				a.State = "Walk"
				a.StateLeft = 1
			else
				a.Path = nil
				a.State = "Idle"
				a.StateLeft = 1
			end
			return
		end
		local tx, ty = threatNear(colony, a)
		if tx and ty then
			if a.State ~= "Run" then
				if kind.AlertFirst and a.State ~= "Alert" then
					-- deer freeze and look up for a moment before bolting
					a.State = "Alert"
					a.StateLeft = 0.6
					a.Path = nil
				else
					flee(colony, a, tx, ty)
				end
			end
		end
	end
	if a.State == "Alert" and a.StateLeft <= 0 then
		local tx, ty = threatNear(colony, a)
		if tx and ty then
			flee(colony, a, tx, ty)
		else
			idleNext(colony, a)
		end
	end
	if a.State == "Run" then
		walk(a, kind.RunSpeed, dt)
		if not a.Path or a.StateLeft <= 0 then
			a.Path = nil
			idleNext(colony, a)
		end
	elseif a.State == "Walk" then
		walk(a, kind.WalkSpeed, dt)
		if not a.Path or a.StateLeft <= 0 then
			a.Path = nil
			idleNext(colony, a)
		end
	elseif a.StateLeft <= 0 then
		idleNext(colony, a)
	end
end

-- Play mode: E while carrying an animal's lure food next to it tames it (one food is eaten).
-- Returns true when an animal was fed.
function AnimalService.tryFeed(colony: Colony, c: ColonyService.ColonistRuntime): boolean
	local carry = c.Carrying
	if not carry then
		return false
	end
	local best: Animal? = nil
	local bestDist = 1.8
	for _, a in colony.Animals do
		local d = math.sqrt((a.X - c.X) ^ 2 + (a.Y - c.Y) ^ 2)
		if d < bestDist and not a.Tamed and A.Kinds[a.Kind].LureItem == carry.Item then
			best, bestDist = a, d
		end
	end
	if not best then
		return false
	end
	carry.Count -= 1
	if carry.Count <= 0 then
		c.Carrying = nil
	end
	best.Tamed = true
	best.State = "Graze"
	best.Path = nil
	ColonyService.notice(colony, string.format("The %s is tame now and will stay near camp.", A.Kinds[best.Kind].DisplayName))
	return true
end

-- Play mode: an E swing at an animal within reach of (x, y). Returns true if one was hit.
function AnimalService.hitNear(colony: Colony, x: number, y: number, damage: number, reach: number?, aimX: number?, aimY: number?): boolean
	-- Melee and bare hands hit the closest one within reach of the swing (x, y). A ranged
	-- weapon (reach above 2) hits the one closest to where the player clicked (aimX, aimY),
	-- if it is within 1.5 tiles of the click and within reach (research-crafting design).
	local r = reach or 1.8
	local ranged = r > 2 and aimX ~= nil and aimY ~= nil
	local best: Animal? = nil
	local bestDist = if ranged then 1.5 else r
	for _, a in colony.Animals do
		local fromSwing = math.sqrt((a.X - x) ^ 2 + (a.Y - y) ^ 2)
		local d = if ranged then math.sqrt((a.X - (aimX :: number)) ^ 2 + (a.Y - (aimY :: number)) ^ 2) else fromSwing
		if d < bestDist and fromSwing <= r then
			best, bestDist = a, d
		end
	end
	if not best then
		return false
	end
	local kind = A.Kinds[best.Kind]
	best.Health -= damage
	if best.Health <= 0 then
		local i = table.find(colony.Animals, best)
		if i then
			table.remove(colony.Animals, i)
		end
		colony.AnimalsDirty = true
		ColonyService.dropGround(colony, tileOf(best), "RawMeat", kind.Meat)
		ColonyService.notice(colony, string.format("A %s was hunted: %d raw meat dropped.", kind.DisplayName, kind.Meat))
	else
		flee(colony, best, x, y)
	end
	return true
end

function AnimalService.step(colony: Colony, dt: number)
	local rc = colony :: any
	rc.AnimalRespawnIn = (rc.AnimalRespawnIn or 0) - dt
	if rc.AnimalRespawnIn <= 0 then
		rc.AnimalRespawnIn = A.RespawnSeconds
		-- fill each herd up to its target, at most one animal per kind per round after the start
		local first = not rc.AnimalsSeeded
		rc.AnimalsSeeded = true
		if first then
			-- tamed animals saved last session come back where they were
			for _, t in colony.Save.TamedAnimals or {} do
				if A.Kinds[t.Kind] then
					insertAnimal(colony, t.Kind, t.X, t.Y, true)
				end
			end
		end
		for kindName, kind in A.Kinds do
			local have = 0
			for _, a in colony.Animals do
				if a.Kind == kindName and not a.Tamed then -- tamed ones don't count toward the wild herd
					have += 1
				end
			end
			local add = if first then kind.Count - have else math.min(1, kind.Count - have)
			for _ = 1, add do
				spawn(colony, kindName)
			end
		end
	end
	for _, a in colony.Animals do
		stepAnimal(colony, a, dt)
	end
end

return AnimalService
