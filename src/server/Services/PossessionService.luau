--!strict
-- Play mode: the player takes direct control of one colonist. The client predicts
-- movement locally for responsiveness; the server checks every update against the
-- colonist's speed and the walkable tiles, and snaps the client back when it disagrees.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local GridMath = require(Shared:WaitForChild("GridMath"))
local Net = require(Shared:WaitForChild("Net"))
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))

local ColonyService = require(script.Parent.ColonyService)
local ColonistAIService = require(script.Parent.ColonistAIService)
local WolfService = require(script.Parent.WolfService)
local AnimalService = require(script.Parent.AnimalService)
local ResearchService = require(script.Parent.ResearchService)
local EquipmentService = require(script.Parent.EquipmentService)

type Colony = ColonyService.Colony
type ColonistRuntime = ColonyService.ColonistRuntime

local N = GameConfig.GridSize
local POSSESS = GameConfig.Possession

local PossessionService = {}

local function possessedBy(colony: Colony, userId: number): ColonistRuntime?
	for _, c in colony.Colonists do
		if c.PossessedBy == userId then
			return c
		end
	end
	return nil
end

local function release(colony: Colony, c: ColonistRuntime)
	local job = c.Job
	if job then
		ColonyService.release(colony, job.Key)
		c.Job = nil
	end
	c.PossessedBy = nil
	c.State = "Idle"
	c.Activity = "Idle"
	c.WorkLeft = 0
	c.WorkTotal = 0
	c.ThinkCooldown = 0.5
	-- Snap to the nearest walkable tile centre so the AI's grid paths line up again.
	c.X = math.clamp(math.round(c.X), 0, N - 1)
	c.Y = math.clamp(math.round(c.Y), 0, N - 1)
end

local function correct(colony: Colony, c: ColonistRuntime)
	Net.event("PossessCorrection"):FireClient(colony.Player, c.X, c.Y)
end

local function onPossess(player: Player, colonistId: any)
	local colony = ColonyService.getForRequest(player)
	if not colony then
		return
	end
	local current = possessedBy(colony, player.UserId)
	if current then
		release(colony, current)
	end
	if typeof(colonistId) ~= "string" then
		return -- nil means "release"
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if not c or (current and c == current) then
		return
	end
	ColonistAIService.abortJob(colony, c) -- drops anything they were hauling
	c.PossessedBy = player.UserId
	c.State = "Possessed"
	c.Activity = "Played by " .. player.DisplayName
	c.LastMoveTime = os.clock()
	c.X = math.clamp(math.round(c.X), 0, N - 1)
	c.Y = math.clamp(math.round(c.Y), 0, N - 1)
	correct(colony, c) -- tell the client the exact starting point
end

local function depositIfOnStockpile(colony: Colony, c: ColonistRuntime)
	local carry = c.Carrying
	if carry and ColonyService.isStockpileTile(colony, ColonistAIService.tileOf(c)) then
		ColonyService.deposit(colony, carry.Item, carry.Count)
		c.Carrying = nil
		ColonyService.notice(colony, string.format("Stored %d %s", carry.Count, ItemsConfig.Items[carry.Item].DisplayName))
	end
end

local function onMove(player: Player, x: any, y: any)
	local colony = ColonyService.get(player)
	if not colony or not (GridMath.isFiniteNumber(x) and GridMath.isFiniteNumber(y)) then
		return
	end
	local c = possessedBy(colony, player.UserId)
	if not c then
		return
	end
	if c.State == "Downed" then
		correct(colony, c) -- can't walk while down
		return
	end
	local now = os.clock()
	local dt = math.min(now - c.LastMoveTime, 0.6)
	if dt < 0.03 then
		return -- flooding; ignore
	end
	c.LastMoveTime = now

	local nx, ny = math.clamp(x, 0, N - 1), math.clamp(y, 0, N - 1)
	local dist = math.sqrt((nx - c.X) ^ 2 + (ny - c.Y) ^ 2)
	local allowed = ColonistAIService.moveSpeed(c) * dt * POSSESS.SpeedTolerance + 0.25
	local tile = GridMath.toIndex(math.round(nx), math.round(ny))
	if dist > allowed or not ColonyService.isWalkable(colony, tile) then
		correct(colony, c)
		return
	end

	local job = c.Job
	if dist > 0.05 and job and job.Kind == "ManualGather" then
		-- Walking away cancels the swing.
		ColonyService.release(colony, job.Key)
		c.Job = nil
		c.WorkLeft = 0
		c.WorkTotal = 0
		c.State = "Possessed"
		c.Activity = "Played by " .. player.DisplayName
	end
	c.X, c.Y = nx, ny
	depositIfOnStockpile(colony, c)
end

local function onInteract(player: Player, tx: any, ty: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or not (GridMath.isFiniteNumber(tx) and GridMath.isFiniteNumber(ty)) then
		return
	end
	local c = possessedBy(colony, player.UserId)
	if not c or c.State == "Downed" then
		return
	end
	-- the equipped weapon sets damage, reach and swing time; bare hands use the defaults
	local weapon = EquipmentService.get(c, "Weapon")
	local wdef = if weapon then ItemsConfig.Items[weapon] else nil
	local damage = if wdef and wdef.Damage then wdef.Damage else POSSESS.WolfDamage
	local reach = if wdef then wdef.Reach else nil
	local cooldown = if wdef and wdef.Cooldown then wdef.Cooldown else POSSESS.InteractSeconds
	local now = os.clock()
	if now - c.LastInteract < cooldown then
		return
	end
	c.LastInteract = now

	-- Carrying an animal's lure food next to it: feed and tame it instead of swinging.
	if AnimalService.tryFeed(colony, c) then
		return
	end
	-- A wolf comes first: swing at it.
	if WolfService.hitNear(colony, c.X, c.Y, damage, reach, tx, ty) then
		return
	end
	-- then a wild animal: hunting (raw meat drops when it falls)
	if AnimalService.hitNear(colony, c.X, c.Y, damage, reach, tx, ty) then
		return
	end

	local gx, gy = math.floor(tx), math.floor(ty)
	if not GridMath.inBounds(gx, gy) then
		return
	end
	-- Must be standing on or right next to the target tile.
	if math.max(math.abs(gx - c.X), math.abs(gy - c.Y)) > 1.6 then
		return
	end
	local index = GridMath.toIndex(gx, gy)

	-- Drink from the water or a well.
	local building = colony.BuildingAt[index]
	local isWell = building ~= nil and not ColonyService.isBlueprint(building) and building.Type == "Well"
	if colony.Terrain[index] == "W" or isWell then
		c.Data.Needs.Thirst = 100
		ColonyService.notice(colony, c.Data.Name .. " drinks deeply.")
		return
	end

	-- Pick up a ground stack first.
	local stack = colony.Ground[index]
	if stack then
		local carry = c.Carrying
		if carry and carry.Item ~= stack.Item then
			ColonyService.notice(colony, "Hands are full. Drop it at a stockpile first.")
			return
		end
		local room = GameConfig.CarryCapacity - (if carry then carry.Count else 0)
		if room <= 0 then
			ColonyService.notice(colony, "Can't carry more.")
			return
		end
		local item, count = ColonyService.takeGround(colony, index, room)
		if item and count > 0 then
			c.Carrying = { Item = item, Count = (if carry then carry.Count else 0) + count }
			depositIfOnStockpile(colony, c)
		end
		return
	end

	-- Otherwise gather the resource node (no zone needed in Play mode).
	local node = ItemsConfig.ResourceNodes[colony.Resources[index]]
	if node then
		if ColonyService.isReserved(colony, "G:" .. index) then
			ColonyService.notice(colony, "Someone is already working on that.")
			return
		end
		local current = c.Job
		if current then
			ColonyService.release(colony, current.Key)
		end
		local key = "G:" .. index
		local seconds = node.WorkSeconds / ColonistAIService.workSpeed(c, "Gather", node.Zone)
		ColonyService.reserve(colony, key, c.Data.Id)
		c.Job = { Kind = "ManualGather", Phase = "Working", Target = index, Key = key }
		c.State = "Working"
		c.WorkTotal = seconds
		c.WorkLeft = seconds
		c.Activity = node.Verb .. " " .. string.lower(node.DisplayName)
	end
end

-- Advances manual work for possessed colonists. Called every sim tick.
function PossessionService.step(colony: Colony, dt: number)
	for _, c in colony.Colonists do
		if c.PossessedBy == nil then
			continue
		end
		local job = c.Job
		if job and job.Kind == "ManualGather" then
			c.WorkLeft -= dt
			if c.WorkLeft <= 0 then
				local node = ItemsConfig.ResourceNodes[colony.Resources[job.Target]]
				local item, count = ColonyService.harvest(colony, job.Target)
				if node then
					ResearchService.record(colony, node.Zone, node.Item)
				end
				ColonyService.release(colony, job.Key)
				if item and count > 0 then
					local carry = c.Carrying
					if carry == nil or carry.Item == item then
						local have = if carry then carry.Count else 0
						local room = GameConfig.CarryCapacity - have
						local picked, n = ColonyService.takeGround(colony, job.Target, room)
						if picked and n > 0 then
							c.Carrying = { Item = picked, Count = have + n }
						end
					end
				end
				c.Data.Skills.Gather = math.min(10, (c.Data.Skills.Gather or 0) + 0.05)
				c.Job = nil
				c.WorkLeft = 0
				c.WorkTotal = 0
				c.State = "Possessed"
				c.Activity = "Played by " .. colony.Player.DisplayName
				depositIfOnStockpile(colony, c)
			end
		end
	end
end

function PossessionService.init()
	Net.event("Possess").OnServerEvent:Connect(onPossess)
	Net.event("PossessMove").OnServerEvent:Connect(onMove)
	Net.event("PossessInteract").OnServerEvent:Connect(onInteract)
end

return PossessionService
