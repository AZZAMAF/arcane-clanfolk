--!strict
-- How a villager looks, decided from its id and age so it never changes between servers
-- and needs nothing in the save: man or woman, skin tone, body type, starter hair.
local CosmeticsConfig = require(script.Parent:WaitForChild("Config"):WaitForChild("CosmeticsConfig"))

local Appearance = {}

Appearance.Skins = { "light", "tan", "brown", "dark" }

local starterCache: { [string]: { string } } = {}

local function hash(id: string, salt: number): number
	local h = salt
	for i = 1, #id do
		h = (h * 31 + string.byte(id, i)) % 1000003
	end
	return h
end

-- About half the clan are women (same formula the client used before, so nobody changes).
function Appearance.isWoman(id: string): boolean
	return hash(id, 0) % 2 == 1
end

function Appearance.skin(id: string): string
	return Appearance.Skins[hash(id, 7) % #Appearance.Skins + 1]
end

function Appearance.body(id: string, age: number?): string
	local a = age or 20
	if a < CosmeticsConfig.BabyBelow then
		return "baby"
	elseif a < CosmeticsConfig.ChildBelow then
		return "child"
	elseif a < CosmeticsConfig.TeenBelow then
		return "teen"
	end
	return if Appearance.isWoman(id) then "female" else "male"
end

function Appearance.canWork(id: string, age: number?): boolean
	return CosmeticsConfig.WorkingBodies[Appearance.body(id, age)] == true
end

-- The cosmetic shown in a slot: the one the player chose ("None" = bare), else a free starter (hair and
-- outfit only) picked from the id.
function Appearance.worn(id: string, chosen: { [string]: string }?, slot: string): string?
	local pick = if chosen then chosen[slot] else nil
	if pick == "None" then
		return nil -- taken off on purpose
	end
	if pick and CosmeticsConfig.Items[pick] then
		return pick
	end
	if slot == "Hair" or slot == "Outfit" then
		local starters = starterCache[slot]
		if not starters then
			starters = CosmeticsConfig.starters(slot)
			starterCache[slot] = starters
		end
		if #starters > 0 then
			return starters[hash(id, 13) % #starters + 1]
		end
	end
	return nil
end

return Appearance
