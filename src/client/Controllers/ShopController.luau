--!strict
-- Cosmetic shop (key M): premium Mana balance, Robux mana packs and every cosmetic with
-- its price. Cosmetics are looks only; they are put on villagers from the villager card.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CosmeticsConfig = require(Shared:WaitForChild("Config"):WaitForChild("CosmeticsConfig"))
local Net = require(Shared:WaitForChild("Net"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local GameArt = require(script.Parent.GameArt)

local ShopController = {}

local panel: Frame
local list: ScrollingFrame
local manaLabel: TextLabel

ShopController.onOpen = nil :: (() -> ())?

local SLOT_TITLES = { Hair = "Hair", Outfit = "Outfits", Hat = "Hats", Accessory = "Accessories" }

local function refresh()
	if not panel or not panel.Visible then
		return
	end
	manaLabel.Text = string.format("Mana: %d", State.Mana)
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local order = 0
	local function row(height: number): Frame
		order += 1
		local f = Instance.new("Frame")
		f.LayoutOrder = order
		f.Size = UDim2.new(1, -8, 0, height)
		f.BackgroundColor3 = UITheme.ParchmentDark
		f.BorderSizePixel = 0
		f.Parent = list
		UITheme.corner(f, 5)
		UITheme.padding(f, 6)
		return f
	end
	local function button(text: string, parent: Instance, onClick: () -> ()): TextButton
		local b = UITheme.button(text, parent)
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.new(1, 0, 0.5, 0)
		b.Size = UDim2.fromOffset(110, 26)
		b.TextSize = 13
		b.MouseButton1Click:Connect(onClick)
		return b
	end
	local packs = false
	for i, pack in CosmeticsConfig.ManaPacks do
		if pack.ProductId ~= 0 then
			packs = true
			local f = row(36)
			UITheme.label(pack.Label, 15, f).Size = UDim2.new(1, -120, 1, 0)
			button("Buy (Robux)", f, function()
				Net.event("BuyMana"):FireServer(i)
			end)
		end
	end
	if not packs then
		local f = row(36)
		f.BackgroundTransparency = 1
		local l = UITheme.label("Mana packs open when the game is published.", 13, f)
		l.TextColor3 = UITheme.InkSoft
		l.TextWrapped = true
	end
	for _, slot in CosmeticsConfig.Slots do
		local ids = {}
		for id, def in CosmeticsConfig.Items do
			if def.Slot == slot then
				table.insert(ids, id)
			end
		end
		if #ids > 0 then
			table.sort(ids, function(a, b)
				return CosmeticsConfig.Items[a].Order < CosmeticsConfig.Items[b].Order
			end)
			local title = row(24)
			title.BackgroundTransparency = 1
			UITheme.label(SLOT_TITLES[slot] or slot, 15, title)
			for _, id in ids do
				local def = CosmeticsConfig.Items[id]
				local f = row(36)
				local owned = def.Price == 0 or State.Owned[id] == true
				local l = UITheme.label(def.DisplayName .. (if def.Price == 0 then "  (free)" else ""), 15, f)
				l.Size = UDim2.new(1, -120, 1, 0)
				if not GameArt.cosmeticReady(id) then
					-- no drawing on the villager canvas yet (docs/ASSET_LIST.md section A)
					local tag = UITheme.label("Coming soon", 13, f)
					tag.AnchorPoint = Vector2.new(1, 0)
					tag.Position = UDim2.new(1, 0, 0, 0)
					tag.Size = UDim2.new(0, 110, 1, 0)
					tag.TextXAlignment = Enum.TextXAlignment.Center
					tag.TextColor3 = UITheme.InkSoft
				elseif owned then
					local tag = UITheme.label("Owned", 13, f)
					tag.AnchorPoint = Vector2.new(1, 0)
					tag.Position = UDim2.new(1, 0, 0, 0)
					tag.Size = UDim2.new(0, 110, 1, 0)
					tag.TextXAlignment = Enum.TextXAlignment.Center
					tag.TextColor3 = UITheme.InkSoft
				else
					local b = button(string.format("%d Mana", def.Price), f, function()
						Net.event("BuyCosmetic"):FireServer(id)
					end)
					if State.Mana < def.Price then
						b.TextTransparency = 0.5
					end
				end
			end
		end
	end
end

function ShopController.toggle(force: boolean?)
	panel.Visible = if force ~= nil then force else not panel.Visible
	if panel.Visible and ShopController.onOpen then
		ShopController.onOpen()
	end
	refresh()
end

function ShopController.isOpen(): boolean
	return panel ~= nil and panel.Visible
end

function ShopController.init(gui: Instance)
	local outer, inner = UITheme.panel("Shop", gui)
	outer.Position = UDim2.fromOffset(92, 66)
	outer.Size = UDim2.fromOffset(380, 460)
	outer.Visible = false
	panel = outer
	local title = UITheme.label("Shop", 14, inner, UITheme.Font)
	title.Position = UDim2.fromOffset(10, 8)
	manaLabel = UITheme.label("Mana: 0", 14, inner, UITheme.Font)
	manaLabel.AnchorPoint = Vector2.new(1, 0)
	manaLabel.Position = UDim2.new(1, -10, 0, 8)
	manaLabel.Size = UDim2.fromOffset(160, 20)
	manaLabel.TextXAlignment = Enum.TextXAlignment.Right
	local hint = UITheme.label("Looks only. Dress villagers from their card (Clan P).", 13, inner)
	hint.Position = UDim2.fromOffset(10, 28)
	hint.TextColor3 = UITheme.InkSoft
	local l = Instance.new("ScrollingFrame")
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Position = UDim2.fromOffset(6, 50)
	l.Size = UDim2.new(1, -12, 1, -56)
	l.AutomaticCanvasSize = Enum.AutomaticSize.Y
	l.CanvasSize = UDim2.new()
	l.ScrollBarThickness = 6
	l.Parent = inner
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = l
	list = l

	State.ProfileChanged:Connect(refresh)
	Net.event("ProfileUpdated").OnClientEvent:Connect(State.applyProfile)
	task.spawn(function()
		local ok, p = pcall(function()
			return Net.func("GetProfile"):InvokeServer()
		end)
		if ok and p then
			State.applyProfile(p)
		end
	end)
end

return ShopController
