--!strict
-- Player profiles for cosmetics: premium Mana balance, owned cosmetics and processed
-- Robux receipts. Kept in their own DataStore so colony saves are never touched.
-- Cosmetics are looks only; nothing here changes how a villager works or fights.
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local CosmeticsConfig = require(Shared:WaitForChild("Config"):WaitForChild("CosmeticsConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Profile = { Mana: number, Owned: { [string]: boolean }, Receipts: { string } }

local STORE_NAME = "Clanquest_Profiles_v1"
local AUTOSAVE = 120
local MAX_RECEIPTS = 50

local CosmeticService = {}

local store: DataStore? = nil
local memory: { [string]: Profile } = {}
local profiles: { [Player]: Profile } = {}

local function keyFor(userId: number): string
	return "profile_" .. tostring(userId)
end

local function fresh(): Profile
	return { Mana = if RunService:IsStudio() then CosmeticsConfig.StudioStartMana else 0, Owned = {}, Receipts = {} }
end

local function fill(p: any): Profile
	if typeof(p) ~= "table" then
		return fresh()
	end
	p.Mana = if typeof(p.Mana) == "number" then p.Mana else 0
	p.Owned = if typeof(p.Owned) == "table" then p.Owned else {}
	p.Receipts = if typeof(p.Receipts) == "table" then p.Receipts else {}
	return p :: Profile
end

local function loadProfile(userId: number): Profile
	local key = keyFor(userId)
	if store then
		local ok, result = pcall(function()
			return (store :: DataStore):GetAsync(key)
		end)
		if ok then
			return if result == nil then fresh() else fill(result)
		end
		warn("[CosmeticService] load failed, using a temporary profile: " .. tostring(result))
		store = nil
	end
	local p = memory[key] or fresh()
	memory[key] = p
	return p
end

local function save(userId: number, p: Profile): boolean
	local key = keyFor(userId)
	if not store then
		memory[key] = p
		return true
	end
	local ok, err = pcall(function()
		(store :: DataStore):SetAsync(key, p)
	end)
	if not ok then
		warn("[CosmeticService] save failed: " .. tostring(err))
	end
	return ok
end

local function view(p: Profile)
	local owned = {}
	for id in p.Owned do
		table.insert(owned, id)
	end
	return { Mana = p.Mana, Owned = owned }
end

local function push(player: Player)
	local p = profiles[player]
	if p then
		Net.event("ProfileUpdated"):FireClient(player, view(p))
	end
end

function CosmeticService.owns(player: Player, id: string): boolean
	local def = CosmeticsConfig.Items[id]
	if not def then
		return false
	end
	if def.Price == 0 then
		return true
	end
	local p = profiles[player]
	return p ~= nil and p.Owned[id] == true
end

local function onBuy(player: Player, id: any)
	local p = profiles[player]
	if not p or typeof(id) ~= "string" then
		return
	end
	local def = CosmeticsConfig.Items[id]
	if not def or p.Owned[id] or def.Price == 0 then
		return
	end
	local colony = ColonyService.get(player)
	if p.Mana < def.Price then
		if colony then
			ColonyService.notice(colony, "Not enough Mana for " .. def.DisplayName .. ".")
		end
		return
	end
	p.Mana -= def.Price
	p.Owned[id] = true
	save(player.UserId, p)
	push(player)
	if colony then
		ColonyService.notice(colony, "Bought " .. def.DisplayName .. "!")
	end
end

local function onSet(player: Player, colonistId: any, slot: any, id: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(colonistId) ~= "string" or typeof(slot) ~= "string" then
		return
	end
	if not CosmeticsConfig.Folder[slot] then
		return
	end
	if id ~= nil and id ~= "None" then
		if typeof(id) ~= "string" then
			return
		end
		local def = CosmeticsConfig.Items[id]
		if not def or def.Slot ~= slot or not CosmeticService.owns(player, id) then
			return
		end
	end
	local c = ColonyService.findColonist(colony, colonistId)
	if not c then
		return
	end
	local chosen = c.Data.Cosmetics
	if not chosen then
		chosen = {}
		c.Data.Cosmetics = chosen
	end
	(chosen :: { [string]: string })[slot] = id
end

local function onBuyMana(player: Player, pack: any)
	if typeof(pack) ~= "number" then
		return
	end
	local def = CosmeticsConfig.ManaPacks[pack]
	if def and def.ProductId ~= 0 then
		MarketplaceService:PromptProductPurchase(player, def.ProductId)
	end
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local p = if player then profiles[player] else nil
	if not player or not p then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local receipt = tostring(info.PurchaseId)
	if table.find(p.Receipts, receipt) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local mana = 0
	for _, pack in CosmeticsConfig.ManaPacks do
		if pack.ProductId ~= 0 and pack.ProductId == info.ProductId then
			mana = pack.Mana
		end
	end
	if mana == 0 then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	p.Mana += mana
	table.insert(p.Receipts, receipt)
	while #p.Receipts > MAX_RECEIPTS do
		table.remove(p.Receipts, 1)
	end
	if not save(player.UserId, p) then
		-- roll back so Roblox retries the receipt later instead of losing it
		p.Mana -= mana
		table.remove(p.Receipts, table.find(p.Receipts, receipt))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	push(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function onJoin(player: Player)
	local p = loadProfile(player.UserId)
	if player.Parent then
		profiles[player] = p
		push(player)
	end
end

function CosmeticService.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	store = if ok then result else nil
	Net.event("BuyCosmetic").OnServerEvent:Connect(onBuy)
	Net.event("SetCosmetic").OnServerEvent:Connect(onSet)
	Net.event("BuyMana").OnServerEvent:Connect(onBuyMana)
	Net.func("GetProfile").OnServerInvoke = function(player: Player)
		local p = profiles[player]
		return if p then view(p) else nil
	end
	MarketplaceService.ProcessReceipt = processReceipt
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local p = profiles[player]
		if p then
			save(player.UserId, p)
			profiles[player] = nil
		end
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player, p in profiles do
				save(player.UserId, p)
			end
		end
	end)
	game:BindToClose(function()
		for player, p in profiles do
			save(player.UserId, p)
		end
	end)
end

return CosmeticService
