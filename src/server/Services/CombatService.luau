--!strict
-- Ordered attacks (docs/REVISIONS.md #16): the player selects a villager, then clicks a wolf
-- or a wild animal; the villager walks straight at it and swings with their weapon (damage,
-- reach and swing time from the equipped weapon, bare hands otherwise) until the target is
-- gone, leaves at dawn, or the villager is downed or interrupted by a critical need.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local Net = require(Shared:WaitForChild("Net"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local ColonyService = require(script.Parent.ColonyService)
local ColonistAIService = require(script.Parent.ColonistAIService)
local WolfService = require(script.Parent.WolfService)
local AnimalService = require(script.Parent.AnimalService)
local EquipmentService = require(script.Parent.EquipmentService)

type Colony = ColonyService.Colony
type ColonistRuntime = ColonyService.ColonistRuntime

local CombatService = {}

local N = GameConfig.GridSize

-- Position of a wolf or animal by id, and whether it is a wolf. Leaving wolves don't count.
local function target(colony: Colony, id: string): (number?, number?, boolean)
	for _, w in colony.Wolves do
		if w.Id == id and w.State ~= "Leave" then
			return w.X, w.Y, true
		end
	end
	for _, a in colony.Animals do
		if a.Id == id then
			return a.X, a.Y, false
		end
	end
	return nil, nil, false
end

local function walkable(colony: Colony, x: number, y: number): boolean
	local gx, gy = math.round(x), math.round(y)
	return gx >= 0 and gy >= 0 and gx < N and gy < N and ColonyService.isWalkable(colony, GridMath.toIndex(gx, gy))
end

function CombatService.step(colony: Colony, dt: number)
	local now = os.clock()
	for _, c in colony.Colonists do
		local job = c.Job
		if not job or job.Kind ~= "Attack" or c.PossessedBy ~= nil or c.State == "Downed" then
			continue
		end
		local tx, ty, isWolf = target(colony, job.Item or "")
		if not tx or not ty then
			ColonistAIService.finishJob(colony, c)
			continue
		end
		local weapon = EquipmentService.get(c, "Weapon")
		local def = if weapon then ItemsConfig.Items[weapon] else nil
		local reach = if def and def.Reach then def.Reach else 1.8
		local damage = (if def and def.Damage then def.Damage else GameConfig.Possession.WolfDamage)
			* (if c.Data.MageClass == "Pyromancer" then 1.5 else 1) -- class bonus
		local cooldown = if def and def.Cooldown then def.Cooldown else GameConfig.Possession.InteractSeconds
		local dx, dy = tx - c.X, ty - c.Y
		local dist = math.sqrt(dx * dx + dy * dy)
		c.State = "Fighting"
		if dist > reach * 0.85 then
			-- close in, straight line; slide along one axis when the direct step is blocked
			local stepLen = math.min(dist - reach * 0.7, ColonistAIService.moveSpeed(c) * dt)
			local nx, ny = c.X + dx / dist * stepLen, c.Y + dy / dist * stepLen
			if walkable(colony, nx, ny) then
				c.X, c.Y = nx, ny
			elseif walkable(colony, nx, c.Y) then
				c.X = nx
			elseif walkable(colony, c.X, ny) then
				c.Y = ny
			end
			c.Activity = if isWolf then "Charging the wolf" else "Chasing prey"
		elseif now - c.LastInteract >= cooldown then
			c.LastInteract = now
			if isWolf then
				WolfService.hitNear(colony, c.X, c.Y, damage, reach, tx, ty)
			else
				AnimalService.hitNear(colony, c.X, c.Y, damage, reach, tx, ty)
			end
			c.Activity = if isWolf then "Fighting a wolf" else "Hunting"
		end
	end
end

local function onCommand(player: Player, colonistId: any, targetId: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" or typeof(targetId) ~= "string" then
		return
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if not c or c.PossessedBy ~= nil or c.State == "Downed" then
		return
	end
	local tx = target(colony, targetId)
	if not tx then
		return
	end
	ColonistAIService.abortJob(colony, c)
	c.Job = { Kind = "Attack", Phase = "Chase", Target = 0, Item = targetId }
	c.State = "Fighting"
	c.Activity = "Attacking"
	ColonyService.notice(colony, c.Data.Name .. " goes on the attack!")
end

function CombatService.init()
	Net.event("CommandAttack").OnServerEvent:Connect(onCommand)
end

return CombatService
