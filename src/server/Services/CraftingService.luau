--!strict
-- Workbench crafting (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
-- The player queues unlocked recipes from the Craft panel (up to RecipesConfig.MaxQueue
-- entries). A villager with Craft priority takes the first entry whose materials are all
-- in the stockpile: the materials leave the stockpile when the job starts (takeJob), the
-- item goes back in when it is done (finish), and an aborted job refunds them (refund).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local ConfigFolder = Shared:WaitForChild("Config")
local RecipesConfig = require(ConfigFolder:WaitForChild("RecipesConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Colony = ColonyService.Colony

local CraftingService = {}

local function dirty(colony: Colony)
	colony.Pending.CraftDirty = true
end

local function affordable(colony: Colony, recipe: RecipesConfig.RecipeDef): boolean
	for item, n in recipe.Cost do
		if (colony.Save.Stockpile[item] or 0) < n then
			return false
		end
	end
	return true
end

-- First AutoCook recipe for this station whose ingredients are in the stockpile.
local function autoRecipe(colony: Colony, station: string): string?
	local best, bestOrder = nil, math.huge
	for id, recipe in RecipesConfig.Recipes do
		if recipe.AutoCook and recipe.Station == station and colony.Save.Unlocked[id] and affordable(colony, recipe) and recipe.Order < bestOrder then
			best, bestOrder = id, recipe.Order
		end
	end
	return best
end

-- True when some queued recipe for this station could start right now (or, at a hearth,
-- there is raw food to cook on its own).
function CraftingService.hasWork(colony: Colony, station: string): boolean
	for _, entry in colony.Save.CraftQueue do
		local recipe = RecipesConfig.Recipes[entry.Recipe]
		if recipe and recipe.Station == station and affordable(colony, recipe) then
			return true
		end
	end
	return autoRecipe(colony, station) ~= nil
end

-- Takes the materials of the first startable entry and returns its recipe id.
function CraftingService.takeJob(colony: Colony, station: string): string?
	local queue = colony.Save.CraftQueue
	for i, entry in queue do
		local recipe = RecipesConfig.Recipes[entry.Recipe]
		if recipe and recipe.Station == station and affordable(colony, recipe) then
			for item, n in recipe.Cost do
				ColonyService.withdraw(colony, item, n)
			end
			entry.Count -= 1
			if entry.Count <= 0 then
				table.remove(queue, i)
			end
			dirty(colony)
			return entry.Recipe
		end
	end
	local auto = autoRecipe(colony, station)
	if auto then
		for item, n in RecipesConfig.Recipes[auto].Cost do
			ColonyService.withdraw(colony, item, n)
		end
	end
	return auto
end

function CraftingService.workSeconds(recipeId: string): number
	local recipe = RecipesConfig.Recipes[recipeId]
	return if recipe then recipe.WorkSeconds else 10
end

function CraftingService.finish(colony: Colony, recipeId: string)
	local recipe = RecipesConfig.Recipes[recipeId]
	if not recipe then
		return
	end
	ColonyService.deposit(colony, recipeId, recipe.Output)
	ColonyService.notice(colony, "Crafted: " .. ItemsConfig.Items[recipeId].DisplayName .. ".")
end

function CraftingService.refund(colony: Colony, recipeId: string)
	local recipe = RecipesConfig.Recipes[recipeId]
	if not recipe then
		return
	end
	for item, n in recipe.Cost do
		ColonyService.refund(colony, item, n)
	end
end

local function onQueue(player: Player, recipeId: any, count: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(recipeId) ~= "string" or typeof(count) ~= "number" then
		return
	end
	local recipe = RecipesConfig.Recipes[recipeId]
	if not recipe or not colony.Save.Unlocked[recipeId] then
		ColonyService.notice(colony, "That recipe needs research first.")
		return
	end
	local n = math.clamp(math.floor(count), 1, 20)
	local queue = colony.Save.CraftQueue
	local last = queue[#queue]
	if last and last.Recipe == recipeId then
		last.Count = math.min(99, last.Count + n)
	elseif #queue >= RecipesConfig.MaxQueue then
		ColonyService.notice(colony, "The craft queue is full.")
		return
	else
		table.insert(queue, { Recipe = recipeId, Count = n })
	end
	dirty(colony)
end

local function onCancel(player: Player, index: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(index) ~= "number" then
		return
	end
	local queue = colony.Save.CraftQueue
	local i = math.floor(index)
	if queue[i] then
		table.remove(queue, i)
		dirty(colony)
	end
end

function CraftingService.init()
	Net.event("QueueCraft").OnServerEvent:Connect(onQueue)
	Net.event("CancelCraft").OnServerEvent:Connect(onCancel)
end

return CraftingService
