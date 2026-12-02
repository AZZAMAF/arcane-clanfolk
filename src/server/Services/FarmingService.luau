--!strict
-- Fields and crops (docs/REVISIONS.md #15). The player marks wheat and carrot fields; a
-- villager with Farm priority sows a seed from the stockpile on an empty field tile, the
-- crop grows through GameConfig.CropStages on its own, and a villager reaps it when ripe:
-- the harvest and a seed drop on the ground for haulers. Crops are saved.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Colony = ColonyService.Colony

local FarmingService = {}

local FIELD_CROP: { [string]: string } = {} -- zone code -> crop kind
for kind, def in GameConfig.Crops do
	FIELD_CROP[GameConfig.ZoneKinds[def.Field].Code] = kind
end

local function changed(colony: Colony, index: number)
	table.insert(colony.Pending.Crops, index)
end

-- Crop kind a field tile is for, or nil when the tile isn't a field.
function FarmingService.fieldCrop(colony: Colony, index: number): string?
	return FIELD_CROP[colony.Zones[index]]
end

function FarmingService.isRipe(colony: Colony, index: number): boolean
	local c = colony.Crops[index]
	return c ~= nil and c.Stage >= GameConfig.CropStages
end

-- Sows `kind` on the tile if a seed is in the stockpile. Returns true when sown.
function FarmingService.sow(colony: Colony, index: number, kind: string): boolean
	local def = GameConfig.Crops[kind]
	if not def or colony.Crops[index] or ColonyService.withdraw(colony, def.Seed, 1) < 1 then
		return false
	end
	colony.Crops[index] = { Kind = kind, Stage = 1, Grow = 0 }
	changed(colony, index)
	return true
end

-- Reaps a ripe crop: drops the harvest and seeds on the tile. Returns true when reaped.
function FarmingService.reap(colony: Colony, index: number): boolean
	local c = colony.Crops[index]
	if not c or c.Stage < GameConfig.CropStages then
		return false
	end
	local def = GameConfig.Crops[c.Kind]
	colony.Crops[index] = nil
	changed(colony, index)
	ColonyService.dropGround(colony, index, def.Item, def.Yield)
	ColonyService.dropGround(colony, index, def.Seed, def.SeedBack)
	return true
end

function FarmingService.step(colony: Colony, dt: number)
	for index, c in colony.Crops do
		if c.Stage < GameConfig.CropStages then
			c.Grow += dt
			local def = GameConfig.Crops[c.Kind]
			if c.Grow >= def.StageSeconds then
				c.Grow = 0
				c.Stage += 1
				changed(colony, index)
			end
		end
	end
end

return FarmingService
