--!strict
-- Client entry point: hides the 3D world, loads the colony snapshot and starts the
-- controllers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))

local Controllers = script.Parent:WaitForChild("Controllers")
local State = require(Controllers:WaitForChild("ClientColonyState"))
local PixelMapRenderer = require(Controllers:WaitForChild("PixelMapRenderer"))
local ZoneAndBuildController = require(Controllers:WaitForChild("ZoneAndBuildController"))
local ColonistUIController = require(Controllers:WaitForChild("ColonistUIController"))
local PossessionController = require(Controllers:WaitForChild("PossessionController"))
local HUDController = require(Controllers:WaitForChild("HUDController"))
local LoadingScreen = require(Controllers:WaitForChild("LoadingScreen"))
local Tooltip = require(Controllers:WaitForChild("Tooltip"))
local SoundController = require(Controllers:WaitForChild("SoundController"))
local CreatureInfo = require(Controllers:WaitForChild("CreatureInfo"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

LoadingScreen.show(playerGui)
LoadingScreen.setProgress(0.03, "Waking the clan...")

for _, coreGui in { Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu } do
	pcall(function()
		StarterGui:SetCoreGuiEnabled(coreGui, false)
	end)
end

local camera = workspace.CurrentCamera
if camera then
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.new(0, 10000, 0)
end

Net.event("ColonyDelta").OnClientEvent:Connect(State.applyDelta)

local snapshot: any = nil
while snapshot == nil do
	local ok, result = pcall(function()
		return Net.func("GetColonySnapshot"):InvokeServer()
	end)
	if ok and result then
		snapshot = result
	else
		task.wait(1)
	end
end
State.applySnapshot(snapshot)
LoadingScreen.setProgress(0.1, "Unrolling the map...")

Tooltip.init(playerGui)
PixelMapRenderer.init(playerGui)
ZoneAndBuildController.init(playerGui)
ColonistUIController.init(playerGui)
PossessionController.init(playerGui)
HUDController.init(playerGui)
SoundController.init()
CreatureInfo.init(playerGui)
task.spawn(LoadingScreen.finish)

ColonistUIController.onPossessRequest(PossessionController.possess)
