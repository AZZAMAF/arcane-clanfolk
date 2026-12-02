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
local PixelMapRenderer = require(script.Parent.PixelMapRenderer)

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

-- Volume factor for a sound at tile (x, y): full inside the screen's middle, fading to
-- nothing at about two screen-widths away. The screen size in tiles follows the zoom, so
-- zoomed out you hear more of the island.
local function distanceFactor(x: number, y: number): number
	local cx, cy, tilePx = PixelMapRenderer.cameraCenter()
	local cam = workspace.CurrentCamera
	local halfW = (if cam then cam.ViewportSize.X else 1200) / 2 / tilePx
	local d = math.sqrt((x + 0.5 - cx) ^ 2 + (y + 0.5 - cy) ^ 2)
	local near, far = halfW * 0.6, halfW * 2
	if d <= near then
		return 1
	end
	return math.clamp(1 - (d - near) / (far - near), 0, 1)
end

-- Plays a one-shot sound; repeats closer than `gap` seconds are skipped so a busy clan
-- doesn't turn into noise. With a tile position the volume drops with distance from the
-- camera; without one (alerts, music cues) it plays at full volume.
local lastPlayed: { [string]: number } = {}
function SoundController.play(name: string, gap: number?, x: number?, y: number?)
	local s = sounds[name]
	if not s then
		return
	end
	local factor = if x and y then distanceFactor(x, y) else 1
	if factor <= 0.02 then
		return -- too far away to hear
	end
	s.Volume = GameConfig.Sounds[name].Volume * factor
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
		make(name, name == "MusicDay" or name == "MusicNight" or name == "Ocean")
	end

	State.ResourceGone:Connect(function(index: number, oldCode: string)
		local node = ItemsConfig.ResourceNodes[oldCode]
		if node then
			local N = GameConfig.GridSize
			SoundController.play(node.Zone, 0.25, (index - 1) % N, (index - 1) // N) -- Chop | Mine | Forage
		end
	end)
	State.BuildingDone:Connect(function(_type: string, x: number, y: number)
		SoundController.play("Build", nil, x, y)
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
				SoundController.play("WolfBite", 0.3, w.X, w.Y)
			end
			biting[w.Id] = now
		end
	end)

	-- beach ambience: share of sea and sand tiles around the camera centre (radius shrinks as
	-- you zoom in) sets the ocean loop's volume; it fades in and out instead of jumping
	local ocean = sounds.Ocean
	if ocean then
		ocean.Volume = 0
		ocean:Play()
		local full = GameConfig.Sounds.Ocean.Volume
		local N = GameConfig.GridSize
		task.spawn(function()
			while true do
				local cx, cy, tilePx = PixelMapRenderer.cameraCenter()
				local r = math.clamp(math.floor(600 / tilePx), 4, 14)
				local coast, total = 0, 0
				for y = math.floor(cy) - r, math.floor(cy) + r, 2 do
					for x = math.floor(cx) - r, math.floor(cx) + r, 2 do
						total += 1
						if x < 0 or y < 0 or x >= N or y >= N then
							coast += 1 -- off the island is open sea
						else
							local t = State.Terrain[y * N + x + 1]
							if t == "W" or t == "S" then
								coast += 1
							end
						end
					end
				end
				local target = full * math.clamp(coast / math.max(1, total) * 1.6, 0, 1)
				ocean.Volume += (target - ocean.Volume) * 0.25
				task.wait(0.25)
			end
		end)
	end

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
