--!strict
-- HUD laid out after the user's UI mockup: top bar (clan name + key resource counters
-- with the user's icons), bottom hotbar of stockpiled items, "New Idea" cards in the
-- top-right corner, and the Ideas panel. Season/day and temperature join the top bar
-- when seasons arrive (Milestone 3).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)
local ColonistUIController = require(script.Parent.ColonistUIController)

local HUDController = {}

local hotbar: Frame
local ideasPanel: Frame
local ideasList: ScrollingFrame
local toastHolder: Frame

-- Counters always shown in the top bar, in this order (mockup: wood, stone, clay,
-- berries, mana crystal).
local TOP_COUNTERS = { "Wood", "Stone", "Clay", "Berries", "ManaCrystal" }
local HOTBAR_SLOTS = 8

local function sortedItems(): { string }
	local ids = {}
	for id in ItemsConfig.Items do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return ItemsConfig.Items[a].Order < ItemsConfig.Items[b].Order
	end)
	return ids
end

local function itemIcon(id: string, size: UDim2, parent: Instance): GuiObject
	local def = ItemsConfig.Items[id]
	local icon = UserArt.iconLabel(if def and def.Icon then def.Icon else "", size, if def then def.Color else nil)
	icon.Parent = parent
	return icon
end

local counterLabels: { [string]: TextLabel } = {}

local function refreshResources()
	for _, id in TOP_COUNTERS do
		local label = counterLabels[id]
		if label then
			label.Text = tostring(State.Stockpile[id] or 0)
		end
	end
	-- hotbar: everything in the stockpile, by item order
	for _, child in hotbar:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local shown = 0
	local items = sortedItems()
	for _, id in items do
		local count = State.Stockpile[id] or 0
		if count > 0 and shown < HOTBAR_SLOTS then
			shown += 1
			local slot = Instance.new("Frame")
			slot.Name = id
			slot.LayoutOrder = shown
			slot.Size = UDim2.fromOffset(60, 60)
			slot.BackgroundColor3 = UITheme.Parchment
			slot.BorderSizePixel = 0
			slot.Parent = hotbar
			UITheme.corner(slot, 6)
			UITheme.stroke(slot, UITheme.WoodDark, 2)
			local icon = itemIcon(id, UDim2.fromScale(0.78, 0.78), slot)
			icon.AnchorPoint = Vector2.new(0.5, 0.5)
			icon.Position = UDim2.fromScale(0.5, 0.45)
			local n = UITheme.label(tostring(count), 14, slot, UITheme.Font)
			n.AnchorPoint = Vector2.new(1, 1)
			n.Position = UDim2.new(1, -3, 1, -2)
			n.Size = UDim2.fromOffset(50, 14)
			n.TextXAlignment = Enum.TextXAlignment.Right
			n.TextColor3 = UITheme.Parchment
			n.TextStrokeTransparency = 0.2
			n.ZIndex = 3
		end
	end
	-- empty slots keep the bar's shape
	for i = shown + 1, HOTBAR_SLOTS do
		local slot = Instance.new("Frame")
		slot.Name = "Empty"
		slot.LayoutOrder = i
		slot.Size = UDim2.fromOffset(60, 60)
		slot.BackgroundColor3 = UITheme.ParchmentDark
		slot.BorderSizePixel = 0
		slot.Parent = hotbar
		UITheme.corner(slot, 6)
		UITheme.stroke(slot, UITheme.WoodDark, 2)
	end
end

local function refreshIdeas()
	if not ideasPanel.Visible then
		return
	end
	for _, child in ideasList:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local ids = {}
	for id in ItemsConfig.Ideas do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return ItemsConfig.Ideas[a].Order < ItemsConfig.Ideas[b].Order
	end)
	for i, id in ids do
		local idea = ItemsConfig.Ideas[id]
		local unlocked = State.UnlockedIdeas[id] == true
		local card = Instance.new("Frame")
		card.LayoutOrder = i
		card.Size = UDim2.new(1, -8, 0, 74)
		card.BackgroundColor3 = if unlocked then Color3.fromRGB(214, 232, 176) else UITheme.ParchmentDark
		card.BorderSizePixel = 0
		card.Parent = ideasList
		UITheme.corner(card, 5)
		UITheme.padding(card, 6)
		local title = UITheme.label((if unlocked then "* " else "") .. idea.DisplayName, 18, card)
		title.Size = UDim2.new(1, 0, 0, 20)
		local unlockNames = {}
		for _, b in idea.Unlocks do
			local def = BuildingsConfig[b]
			table.insert(unlockNames, if def then def.DisplayName else b)
		end
		local desc = UITheme.label(idea.Description .. "  Unlocks: " .. table.concat(unlockNames, ", "), 13, card)
		desc.Position = UDim2.fromOffset(0, 22)
		desc.Size = UDim2.new(1, 0, 0, 28)
		desc.TextWrapped = true
		desc.TextColor3 = UITheme.InkSoft
		local reqs = {}
		for item, need in idea.Requirements do
			local have = math.min(State.GatheredTotals[item] or 0, need)
			local def = ItemsConfig.Items[item]
			table.insert(reqs, string.format("%s %d/%d", if def then def.DisplayName else item, have, need))
		end
		table.sort(reqs)
		local progress = UITheme.label(if unlocked then "Unlocked" elseif #reqs == 0 then "Known" else "Gather: " .. table.concat(reqs, "   "), 13, card)
		progress.Position = UDim2.fromOffset(0, 50)
		progress.TextColor3 = if unlocked then UITheme.Good else UITheme.Ink
	end
end

function HUDController.toast(text: string, highlight: boolean?, iconItem: string?)
	local outer, inner = UITheme.panel("Toast", toastHolder)
	outer.Size = UDim2.fromOffset(300, 64)
	outer.BackgroundColor3 = if highlight then UITheme.Accent else UITheme.Wood
	local textX = 8
	if iconItem then
		local icon = itemIcon(iconItem, UDim2.fromOffset(40, 40), inner)
		icon.Position = UDim2.fromOffset(6, 6)
		textX = 52
	end
	local label = UITheme.label(text, 16, inner)
	label.Position = UDim2.fromOffset(textX, 0)
	label.Size = UDim2.new(1, -textX - 6, 1, 0)
	label.TextWrapped = true
	label.TextScaled = true
	task.delay(if highlight then 6 else 3.5, function()
		local tween = TweenService:Create(outer, TweenInfo.new(0.4), { BackgroundTransparency = 1 })
		tween:Play()
		inner.Visible = false
		tween.Completed:Wait()
		outer:Destroy()
	end)
end

local function toggleIdeas(force: boolean?)
	ideasPanel.Visible = if force ~= nil then force else not ideasPanel.Visible
	refreshIdeas()
end

function HUDController.init(parent: Instance)
	local gui = UITheme.screenGui("HUD", 6)
	gui.Parent = parent

	-- top bar: a strip of chips, like the mockup
	local top = Instance.new("Frame")
	top.Name = "TopBar"
	top.BackgroundTransparency = 1
	top.Position = UDim2.fromOffset(10, 8)
	top.Size = UDim2.new(1, -340, 0, 48)
	top.Parent = gui
	local topLayout = Instance.new("UIListLayout")
	topLayout.FillDirection = Enum.FillDirection.Horizontal
	topLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	topLayout.Padding = UDim.new(0, 6)
	topLayout.SortOrder = Enum.SortOrder.LayoutOrder
	topLayout.Parent = top

	local function chip(order: number, width: number): Frame
		local outer, inner = UITheme.panel("Chip", top)
		outer.LayoutOrder = order
		outer.Size = UDim2.fromOffset(width, 46)
		inner.BackgroundColor3 = UITheme.WoodDark
		return inner
	end
	local nameChip = chip(1, 230)
	local name = UITheme.label(State.ColonyName, 10, nameChip, UITheme.Font)
	name.Position = UDim2.fromOffset(8, 4)
	name.Size = UDim2.new(1, -16, 0.5, -2)
	name.TextColor3 = UITheme.ParchmentDark
	name.TextTruncate = Enum.TextTruncate.AtEnd
	-- day counter + time of day; turns blue at night
	local dayLabel = UITheme.label("Day 1 - Morning", 12, nameChip, UITheme.Font)
	dayLabel.Position = UDim2.new(0, 8, 0.5, 0)
	dayLabel.Size = UDim2.new(1, -16, 0.5, -4)
	dayLabel.TextColor3 = UITheme.Accent
	task.spawn(function()
		local dn = GameConfig.DayNight
		while dayLabel.Parent do
			local t = (State.Clock + (os.clock() - State.ClockAt) / dn.DayLength) % 1
			local part = if t >= dn.NightStart then "Night"
				elseif t >= dn.NightStart - 0.1 then "Evening"
				elseif t >= 0.35 then "Afternoon"
				else "Morning"
			dayLabel.Text = "Day " .. tostring(State.Day) .. " - " .. part
			dayLabel.TextColor3 = if part == "Night" then Color3.fromRGB(150, 170, 255) else UITheme.Accent
			task.wait(1)
		end
	end)

	local counters = chip(2, 86 * #TOP_COUNTERS)
	local counterLayout = Instance.new("UIListLayout")
	counterLayout.FillDirection = Enum.FillDirection.Horizontal
	counterLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	counterLayout.SortOrder = Enum.SortOrder.LayoutOrder
	counterLayout.Parent = counters
	for i, id in TOP_COUNTERS do
		local cell = Instance.new("Frame")
		cell.Name = id
		cell.LayoutOrder = i
		cell.BackgroundTransparency = 1
		cell.Size = UDim2.new(0, 86, 1, 0)
		cell.Parent = counters
		local icon = itemIcon(id, UDim2.fromOffset(28, 28), cell)
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.new(0, 6, 0.5, 0)
		local n = UITheme.label("0", 14, cell, UITheme.Font)
		n.Position = UDim2.fromOffset(38, 0)
		n.Size = UDim2.new(1, -40, 1, 0)
		n.TextColor3 = UITheme.Parchment
		counterLabels[id] = n
	end

	local buttons = chip(3, 220)
	local ideasButton = UITheme.button("Ideas (I)", buttons)
	ideasButton.Position = UDim2.fromOffset(2, 2)
	ideasButton.Size = UDim2.new(0.5, -4, 1, -4)
	ideasButton.MouseButton1Click:Connect(function()
		toggleIdeas()
	end)
	local clanButton = UITheme.button("Clan (P)", buttons)
	clanButton.Position = UDim2.new(0.5, 2, 0, 2)
	clanButton.Size = UDim2.new(0.5, -4, 1, -4)
	clanButton.MouseButton1Click:Connect(function()
		ColonistUIController.toggle()
	end)

	local topScale = Instance.new("UIScale")
	topScale.Parent = top
	local function fitTop()
		local cam = workspace.CurrentCamera
		local width = if cam then cam.ViewportSize.X else 1200
		local needed = 230 + 86 * #TOP_COUNTERS + 220 + 12 + 330
		topScale.Scale = math.min(1, width / needed)
	end
	fitTop()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitTop)
	end

	-- bottom hotbar: what's in the stockpile
	local barOuter, barInner = UITheme.panel("Hotbar", gui)
	barOuter.AnchorPoint = Vector2.new(0.5, 1)
	barOuter.Position = UDim2.new(0.5, 0, 1, -8)
	barOuter.Size = UDim2.fromOffset(HOTBAR_SLOTS * 66 + 18, 80)
	local hotLayout = Instance.new("UIListLayout")
	hotLayout.FillDirection = Enum.FillDirection.Horizontal
	hotLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	hotLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	hotLayout.Padding = UDim.new(0, 6)
	hotLayout.SortOrder = Enum.SortOrder.LayoutOrder
	hotLayout.Parent = barInner
	hotbar = barInner
	local hotScale = Instance.new("UIScale")
	hotScale.Parent = barOuter
	local function fitHot()
		local cam = workspace.CurrentCamera
		local width = if cam then cam.ViewportSize.X else 1200
		hotScale.Scale = math.min(1, (width - 20) / (HOTBAR_SLOTS * 66 + 18))
	end
	fitHot()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitHot)
	end

	-- ideas panel
	local panel, panelInner = UITheme.panel("Ideas", gui)
	panel.Position = UDim2.fromOffset(92, 66)
	panel.Size = UDim2.fromOffset(380, 460)
	panel.Visible = false
	ideasPanel = panel
	local title = UITheme.label("Ideas", 14, panelInner, UITheme.Font)
	title.Position = UDim2.fromOffset(10, 8)
	local hint = UITheme.label("Gather new materials to have new Ideas.", 13, panelInner)
	hint.Position = UDim2.fromOffset(10, 28)
	hint.TextColor3 = UITheme.InkSoft
	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromOffset(6, 50)
	list.Size = UDim2.new(1, -12, 1, -56)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.ScrollBarThickness = 6
	list.Parent = panelInner
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 6)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list
	ideasList = list

	-- toasts
	local holder = Instance.new("Frame")
	holder.Name = "Toasts"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(1, 0)
	holder.Position = UDim2.new(1, -10, 0, 8)
	holder.Size = UDim2.fromOffset(300, 400)
	holder.Parent = gui
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.Padding = UDim.new(0, 6)
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	toastLayout.Parent = holder
	toastHolder = holder

	refreshResources()
	State.StockpileChanged:Connect(function()
		refreshResources()
		refreshIdeas()
	end)
	State.IdeasUnlocked:Connect(function(ids: { string })
		for _, id in ids do
			local idea = ItemsConfig.Ideas[id]
			if idea then
				local names = {}
				for _, b in idea.Unlocks do
					local def = BuildingsConfig[b]
					table.insert(names, if def then def.DisplayName else b)
				end
				HUDController.toast("New Idea: " .. idea.DisplayName .. "\nUnlocked " .. table.concat(names, ", "), true)
			end
		end
		refreshIdeas()
	end)
	State.Notice:Connect(function(text: string)
		HUDController.toast(text, false)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.I then
			toggleIdeas()
		end
	end)

	HUDController.toast("Welcome! Mark trees with 2 Chop. Your clan hauls to the stockpile by the camp.", true, "axe")
end

return HUDController
