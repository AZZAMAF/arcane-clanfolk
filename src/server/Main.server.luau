--!strict
-- Server entry point: creates remotes, starts services and runs the fixed-rate
-- colony simulation tick.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))

local Services = script.Parent:WaitForChild("Services")
local DataService = require(Services:WaitForChild("DataService"))
local ColonyService = require(Services:WaitForChild("ColonyService"))
local ColonistAIService = require(Services:WaitForChild("ColonistAIService"))
local PossessionService = require(Services:WaitForChild("PossessionService"))
local WolfService = require(Services:WaitForChild("WolfService"))
local AnimalService = require(Services:WaitForChild("AnimalService"))
local ResearchService = require(Services:WaitForChild("ResearchService"))
local CraftingService = require(Services:WaitForChild("CraftingService"))
local EquipmentService = require(Services:WaitForChild("EquipmentService"))
local FarmingService = require(Services:WaitForChild("FarmingService"))
local CombatService = require(Services:WaitForChild("CombatService"))
local CosmeticService = require(Services:WaitForChild("CosmeticService"))

-- The game is a 2D view; no 3D avatars are needed.
Players.CharacterAutoLoads = false

-- Every weapon must beat the bare-hand swing (research-crafting design anti-goal).
do
	local Items = require(Shared:WaitForChild("Config"):WaitForChild("ItemsAndIdeasConfig")).Items
	for id, def in Items do
		assert(def.Damage == nil or def.Damage > GameConfig.Possession.WolfDamage, id .. " is weaker than bare hands")
	end
end

Net.setupServer()
DataService.init()
ColonyService.init()
PossessionService.init()
ResearchService.init()
CraftingService.init()
EquipmentService.init()
CombatService.init()
CosmeticService.init()

local STEP = 1 / GameConfig.TickRate
local accumulator = 0

-- Studio only: set workspace attribute DebugClock (0-1) to jump every colony to that time
if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("DebugClock"):Connect(function()
		local value = workspace:GetAttribute("DebugClock")
		if typeof(value) == "number" then
			for _, colony in ColonyService.all() do
				colony.Save.Clock = math.clamp(value, 0, 0.999)
			end
		end
	end)
end

-- keep starter work topped up (GameConfig.AutoZones)
task.spawn(function()
	while true do
		task.wait(GameConfig.AutoZones.CheckSeconds)
		for _, colony in ColonyService.all() do
			pcall(ColonyService.ensureStarterZones, colony)
		end
	end
end)

RunService.Heartbeat:Connect(function(dt: number)
	accumulator += dt
	local steps = 0
	while accumulator >= STEP and steps < 4 do
		accumulator -= STEP
		steps += 1
		for _, colony in ColonyService.all() do
			local ok, err = pcall(function()
				PossessionService.step(colony, STEP)
				ColonistAIService.step(colony, STEP)
				WolfService.step(colony, STEP)
				AnimalService.step(colony, STEP)
				FarmingService.step(colony, STEP)
				CombatService.step(colony, STEP)
			end)
			if not ok then
				warn("[Sim] colony tick failed for " .. colony.Player.Name .. ": " .. tostring(err))
			end
			ColonyService.flush(colony)
		end
	end
	if accumulator > STEP * 4 then
		accumulator = 0 -- server hitch; don't try to catch up forever
	end
end)
