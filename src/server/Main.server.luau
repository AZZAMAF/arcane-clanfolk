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

-- The game is a 2D view; no 3D avatars are needed.
Players.CharacterAutoLoads = false

Net.setupServer()
DataService.init()
ColonyService.init()
PossessionService.init()

local STEP = 1 / GameConfig.TickRate
local accumulator = 0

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
