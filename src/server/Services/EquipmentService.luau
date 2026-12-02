--!strict
-- Gear on villagers (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
-- Equipping takes the item out of the stockpile and unequipping puts it back. A slot the
-- player set by hand is locked: auto-equip leaves it alone until the lock is cleared.
-- Auto-equip: a villager starting a harvest swaps in the stockpile tool with the best
-- WorkBonus for that zone; villagers whose top priority is Guard pick up the best weapon.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local ConfigFolder = Shared:WaitForChild("Config")
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Colony = ColonyService.Colony
type ColonistRuntime = ColonyService.ColonistRuntime

local EquipmentService = {}

local SLOTS = { Head = true, Body = true, Tool = true, Weapon = true, Accessory = true }

local function equipment(c: ColonistRuntime): { [string]: string }
	local e = c.Data.Equipment
	if not e then
		e = {}
		c.Data.Equipment = e
	end
	return e :: { [string]: string }
end

local function locks(c: ColonistRuntime): { [string]: boolean }
	local l = c.Data.EquipmentLocked
	if not l then
		l = {}
		c.Data.EquipmentLocked = l
	end
	return l :: { [string]: boolean }
end

-- Puts `item` (or nothing) in `slot`, moving items between the villager and the stockpile.
function EquipmentService.set(colony: Colony, c: ColonistRuntime, slot: string, item: string?): boolean
	local e = equipment(c)
	if item then
		local def = ItemsConfig.Items[item]
		if not def or def.Slot ~= slot or (colony.Save.Stockpile[item] or 0) < 1 then
			return false
		end
		ColonyService.withdraw(colony, item, 1)
	end
	local old = e[slot]
	if old then
		ColonyService.refund(colony, old, 1)
	end
	e[slot] = item
	return true
end

-- Item in a slot, or nil.
function EquipmentService.get(c: ColonistRuntime, slot: string): string?
	local e = c.Data.Equipment
	return if e then e[slot] else nil
end

function EquipmentService.toolBonus(c: ColonistRuntime, zone: string?): number
	if not zone then
		return 1
	end
	local tool = EquipmentService.get(c, "Tool")
	local def = if tool then ItemsConfig.Items[tool] else nil
	local bonus = if def and def.WorkBonus then def.WorkBonus[zone] else nil
	return bonus or 1
end

local function bestInStock(colony: Colony, slot: string, score: (ItemsConfig.ItemDef) -> number): (string?, number)
	local best, bestScore = nil, 0
	for item, n in colony.Save.Stockpile do
		local def = ItemsConfig.Items[item]
		if n > 0 and def and def.Slot == slot then
			local sc = score(def)
			if sc > bestScore then
				best, bestScore = item, sc
			end
		end
	end
	return best, bestScore
end

function EquipmentService.autoTool(colony: Colony, c: ColonistRuntime, zone: string)
	if locks(c).Tool then
		return
	end
	local current = EquipmentService.toolBonus(c, zone)
	local best, score = bestInStock(colony, "Tool", function(def)
		return if def.WorkBonus then def.WorkBonus[zone] or 0 else 0
	end)
	if best and score > current then
		EquipmentService.set(colony, c, "Tool", best)
	end
end

local function guardIsTop(c: ColonistRuntime): boolean
	local p = c.Data.Priorities
	local guard = p.Guard or 0
	if guard <= 0 then
		return false
	end
	for job, v in p do
		if job ~= "Guard" and v > 0 and v <= guard then
			return false
		end
	end
	return true
end

function EquipmentService.autoWeapon(colony: Colony, c: ColonistRuntime)
	if locks(c).Weapon or not guardIsTop(c) then
		return
	end
	local w = EquipmentService.get(c, "Weapon")
	local currentDamage = if w and ItemsConfig.Items[w] then ItemsConfig.Items[w].Damage or 0 else 0
	local best, damage = bestInStock(colony, "Weapon", function(def)
		return def.Damage or 0
	end)
	if best and damage > currentDamage then
		EquipmentService.set(colony, c, "Weapon", best)
	end
end

local function onEquip(player: Player, colonistId: any, slot: any, item: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" or typeof(slot) ~= "string" or not SLOTS[slot] then
		return
	end
	if item ~= nil and typeof(item) ~= "string" then
		return
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if not c then
		return
	end
	if EquipmentService.set(colony, c, slot, item) then
		locks(c)[slot] = true -- set by hand: auto-equip keeps away
	else
		ColonyService.notice(colony, "That item isn't in the stockpile.")
	end
end

local function onLock(player: Player, colonistId: any, slot: any, locked: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" or typeof(slot) ~= "string" or not SLOTS[slot] or typeof(locked) ~= "boolean" then
		return
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if c then
		locks(c)[slot] = if locked then true else nil
	end
end

function EquipmentService.init()
	Net.event("Equip").OnServerEvent:Connect(onEquip)
	Net.event("SetSlotLock").OnServerEvent:Connect(onLock)
end

return EquipmentService
