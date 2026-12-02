--!strict
-- Game sounds from the Roblox audio library (ids in GameConfig.Sounds; 0 = silent).
-- Harvest, build, wolf, notice and unlock sounds follow client state changes; music loops
-- switch between day and night.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local State = require(script.Parent.ClientColonyState)

local SoundController = {}

local sounds: { [string]: Sound } = {}

local function make(name: string, looped: boolean): Sound?
	local def = GameConfig.Sounds[name]
	if not def or def.Id == 0 then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = "SFX_" .. name
	s.SoundId = "rbxassetid://" .. tostring(def.Id)
	s.Volume = def.Volume
	s.Looped = looped
	s.Parent = SoundService
	sounds[name] = s
	return s
end

-- Plays a one-shot sound; repeats closer than `gap` seconds are skipped so a busy clan
-- doesn't turn into noise.
local lastPlayed: { [string]: number } = {}
function SoundController.play(name: string, gap: number?)
	local s = sounds[name]
	if not s then
		return
	end
	local now = os.clock()
	if now - (lastPlayed[name] or 0) < (gap or 0.15) then
		return
	end
	lastPlayed[name] = now
	s.TimePosition = 0
	s:Play()
end

local function isNight(): boolean
	local clock = (State.Clock + (os.clock() - State.ClockAt) / GameConfig.DayNight.DayLength) % 1
	return clock >= GameConfig.DayNight.NightStart
end

function SoundController.init()
	for name in GameConfig.Sounds do
		make(name, name == "MusicDay" or name == "MusicNight")
	end

	State.ResourceGone:Connect(function(_index: number, oldCode: string)
		local node = ItemsConfig.ResourceNodes[oldCode]
		if node then
			SoundController.play(node.Zone, 0.25) -- Chop | Mine | Forage
		end
	end)
	State.BuildingDone:Connect(function()
		SoundController.play("Build")
	end)
	State.Notice:Connect(function()
		SoundController.play("Notice", 0.5)
	end)
	State.UnlocksAdded:Connect(function()
		SoundController.play("Unlock")
	end)

	-- wolves: howl when the pack shows up, a bite sound when one starts biting
	local hadWolves = false
	local biting: { [string]: boolean } = {}
	State.ColonistsUpdated:Connect(function()
		local any = #State.Wolves > 0
		if any and not hadWolves then
			SoundController.play("WolfHowl", 5)
		end
		hadWolves = any
		for _, w in State.Wolves do
			local now = w.State == "Bite"
			if now and not biting[w.Id] then
				SoundController.play("WolfBite", 0.3)
			end
			biting[w.Id] = now
		end
	end)

	-- music: crossfade-free switch between the day and night loop
	task.spawn(function()
		local playing: string? = nil
		while true do
			local want = if isNight() then "MusicNight" else "MusicDay"
			if want ~= playing then
				if playing and sounds[playing] then
					sounds[playing]:Stop()
				end
				if sounds[want] then
					sounds[want]:Play()
				end
				playing = want
			end
			task.wait(2)
		end
	end)
end

return SoundController
