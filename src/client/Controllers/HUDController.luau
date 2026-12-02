--!strict
-- HUD laid out after the user's UI mockup: top bar (clan name + key resource counters
-- with the user's icons), bottom hotbar of stockpiled items, toasts in the
-- top-right corner, and the Research (I) and Craft (C) panels. Season/day and temperature join the top bar
-- when seasons arrive (Milestone 3).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))
local ResearchConfig = require(ConfigFolder:WaitForChild("ResearchConfig"))
local RecipesConfig = require(ConfigFolder:WaitForChild("RecipesConfig"))
local Net = require(Shared:WaitForChild("Net"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)
local ColonistUIController = require(script.Parent.ColonistUIController)
local ShopController = require(script.Parent.ShopController)

local HUDController = {}

local hotbar: Frame
local ideasPanel: Frame -- the Research panel (key I)
local ideasList: ScrollingFrame
local craftPanel: Frame -- the Craft panel (key C)
local craftList: ScrollingFrame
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

local function nameOf(id: string): string
	local b = BuildingsConfig[id]
	if b then
		return b.DisplayName
	end
	local item = ItemsConfig.Items[id]
	return if item then item.DisplayName else id
end

local function costLine(cost: { [string]: number }): string
	local parts = {}
	for item, n in cost do
		table.insert(parts, string.format("%d %s", n, nameOf(item)))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function smallButton(text: string, parent: Instance, x: UDim, width: number, onClick: () -> ()): TextButton
	local b = UITheme.button(text, parent)
	b.AnchorPoint = Vector2.new(1, 0)
	b.Position = UDim2.new(x, UDim.new(0, 0))
	b.Size = UDim2.fromOffset(width, 24)
	b.TextSize = 13
	b.MouseButton1Click:Connect(onClick)
	return b
end

-- Research panel: every topic, its state, cost, mission and table work
-- (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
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
	for id in ResearchConfig.Topics do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return ResearchConfig.Topics[a].Order < ResearchConfig.Topics[b].Order
	end)
	local research = State.Research
	local active = research.Active
	for i, id in ids do
		local topic = ResearchConfig.Topics[id]
		local done = research.Completed[id] == true
		local isActive = active ~= nil and active.Id == id
		local locked = false
		local missing = {}
		for _, need in topic.Requires do
			if not research.Completed[need] then
				locked = true
				table.insert(missing, ResearchConfig.Topics[need].DisplayName)
			end
		end
		local card = Instance.new("Frame")
		card.LayoutOrder = i
		card.Size = UDim2.new(1, -8, 0, 96)
		card.BackgroundColor3 = if done then Color3.fromRGB(214, 232, 176)
			elseif isActive then Color3.fromRGB(240, 220, 160)
			else UITheme.ParchmentDark
		card.BorderSizePixel = 0
		card.Parent = ideasList
		UITheme.corner(card, 5)
		UITheme.padding(card, 6)
		local title = UITheme.label((if done then "* " else "") .. topic.DisplayName, 18, card)
		title.Size = UDim2.new(1, -90, 0, 20)
		local unlockNames = {}
		for _, u in topic.Unlocks do
			table.insert(unlockNames, nameOf(u))
		end
		local desc = UITheme.label(topic.Description .. "  Unlocks: " .. table.concat(unlockNames, ", "), 13, card)
		desc.Position = UDim2.fromOffset(0, 22)
		desc.Size = UDim2.new(1, 0, 0, 28)
		desc.TextWrapped = true
		desc.TextColor3 = UITheme.InkSoft
		local line: string
		if done then
			line = "Researched"
		elseif isActive and active then
			line = string.format("%s: %d/%d   Table work: %d/%ds", topic.Mission.Text, active.Mission, topic.Mission.Count,
				math.floor(active.Work), topic.WorkSeconds)
		elseif locked then
			line = "Needs: " .. table.concat(missing, ", ")
		else
			line = "Cost: " .. costLine(topic.Cost) .. "\nMission: " .. topic.Mission.Text
		end
		local status = UITheme.label(line, 13, card)
		status.Position = UDim2.fromOffset(0, 52)
		status.Size = UDim2.new(1, 0, 0, 32)
		status.TextWrapped = true
		status.TextColor3 = if done then UITheme.Good else UITheme.Ink
		if isActive then
			smallButton("Cancel", card, UDim.new(1, 0), 80, function()
				Net.event("CancelResearch"):FireServer()
			end)
		elseif not done and not locked and active == nil then
			smallButton("Start", card, UDim.new(1, 0), 80, function()
				Net.event("StartResearch"):FireServer(id)
			end)
		end
	end
end

-- Craft panel: unlocked Workbench recipes and the queue.
local function refreshCraft()
	if not craftPanel.Visible then
		return
	end
	for _, child in craftList:GetChildren() do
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
		f.Parent = craftList
		UITheme.corner(f, 5)
		UITheme.padding(f, 6)
		return f
	end
	local queueTitle = row(24)
	queueTitle.BackgroundTransparency = 1
	UITheme.label(if #State.CraftQueue == 0 then "Queue: empty" else "Queue", 15, queueTitle)
	for i, entry in State.CraftQueue do
		local f = row(36)
		local l = UITheme.label(string.format("%d x %s", entry.Count, nameOf(entry.Recipe)), 15, f)
		l.Size = UDim2.new(1, -40, 1, 0)
		smallButton("X", f, UDim.new(1, 0), 30, function()
			Net.event("CancelCraft"):FireServer(i)
		end)
	end
	local recipesTitle = row(24)
	recipesTitle.BackgroundTransparency = 1
	UITheme.label("Recipes (a villager with Craft priority makes them at a Workbench)", 13, recipesTitle).TextWrapped = true
	local ids = {}
	for id in RecipesConfig.Recipes do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return RecipesConfig.Recipes[a].Order < RecipesConfig.Recipes[b].Order
	end)
	for _, id in ids do
		local recipe = RecipesConfig.Recipes[id]
		local unlocked = State.Unlocked[id] == true
		local f = row(48)
		local def = ItemsConfig.Items[id]
		local stat = ""
		if def then
			if def.Damage then
				stat = string.format("  (damage %d%s)", def.Damage, if def.Reach then string.format(", reach %.1f", def.Reach) else "")
			elseif def.WorkBonus then
				for zone, mult in def.WorkBonus do
					stat = string.format("  (%s +%d%%)", zone, math.floor((mult - 1) * 100 + 0.5))
				end
			end
		end
		local topicId = ResearchConfig.topicFor(id)
		local text = nameOf(id) .. stat .. "\n" .. (if unlocked then costLine(recipe.Cost)
			else "Needs research: " .. (if topicId then ResearchConfig.Topics[topicId].DisplayName else "?"))
		local l = UITheme.label(text, 13, f)
		l.Size = UDim2.new(1, -100, 1, 0)
		l.TextWrapped = true
		l.TextColor3 = if unlocked then UITheme.Ink else UITheme.InkSoft
		if unlocked then
			smallButton("+5", f, UDim.new(1, 0), 40, function()
				Net.event("QueueCraft"):FireServer(id, 5)
			end)
			smallButton("+1", f, UDim.new(1, -44), 40, function()
				Net.event("QueueCraft"):FireServer(id, 1)
			end)
		end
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

-- One panel at a time: opening Research, Craft, Clan or Shop closes the others.
local function toggleIdeas(force: boolean?)
	ideasPanel.Visible = if force ~= nil then force else not ideasPanel.Visible
	if ideasPanel.Visible then
		craftPanel.Visible = false
		ColonistUIController.toggle(false)
		ShopController.toggle(false)
	end
	refreshIdeas()
end

local function toggleCraft(force: boolean?)
	craftPanel.Visible = if force ~= nil then force else not craftPanel.Visible
	if craftPanel.Visible then
		ideasPanel.Visible = false
		ColonistUIController.toggle(false)
		ShopController.toggle(false)
	end
	refreshCraft()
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

	local buttons = chip(3, 440) -- four buttons: Research, Craft, Clan, Shop
	local ideasButton = UITheme.button("Research (I)", buttons)
	ideasButton.Position = UDim2.fromOffset(2, 2)
	ideasButton.Size = UDim2.new(1 / 4, -4, 1, -4)
	ideasButton.TextSize = 13
	ideasButton.MouseButton1Click:Connect(function()
		toggleIdeas()
	end)
	local craftButton = UITheme.button("Craft (C)", buttons)
	craftButton.Position = UDim2.new(1 / 4, 2, 0, 2)
	craftButton.Size = UDim2.new(1 / 4, -4, 1, -4)
	craftButton.TextSize = 13
	craftButton.MouseButton1Click:Connect(function()
		toggleCraft()
	end)
	local clanButton = UITheme.button("Clan (P)", buttons)
	clanButton.Position = UDim2.new(2 / 4, 2, 0, 2)
	clanButton.Size = UDim2.new(1 / 4, -4, 1, -4)
	clanButton.TextSize = 13
	clanButton.MouseButton1Click:Connect(function()
		ColonistUIController.toggle()
	end)
	local shopButton = UITheme.button("Shop (M)", buttons)
	shopButton.Position = UDim2.new(3 / 4, 2, 0, 2)
	shopButton.Size = UDim2.new(1 / 4, -4, 1, -4)
	shopButton.TextSize = 13
	shopButton.MouseButton1Click:Connect(function()
		ShopController.toggle()
	end)

	local topScale = Instance.new("UIScale")
	topScale.Parent = top
	local function fitTop()
		local cam = workspace.CurrentCamera
		local width = if cam then cam.ViewportSize.X else 1200
		local needed = 230 + 86 * #TOP_COUNTERS + 440 + 12 + 330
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
	local panel, panelInner = UITheme.panel("Research", gui)
	panel.Position = UDim2.fromOffset(92, 66)
	panel.Size = UDim2.fromOffset(380, 460)
	panel.Visible = false
	ideasPanel = panel
	local title = UITheme.label("Research", 14, panelInner, UITheme.Font)
	title.Position = UDim2.fromOffset(10, 8)
	local hint = UITheme.label("One topic at a time: pay, do the mission, work at a Research Table.", 13, panelInner)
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

	-- craft panel (same look, to the right of the research panel)
	local cPanel, cInner = UITheme.panel("Craft", gui)
	cPanel.Position = UDim2.fromOffset(482, 66)
	cPanel.Size = UDim2.fromOffset(380, 460)
	cPanel.Visible = false
	craftPanel = cPanel
	local cTitle = UITheme.label("Workbench", 14, cInner, UITheme.Font)
	cTitle.Position = UDim2.fromOffset(10, 8)
	local cHint = UITheme.label("Queue gear; build a Workbench first.", 13, cInner)
	cHint.Position = UDim2.fromOffset(10, 28)
	cHint.TextColor3 = UITheme.InkSoft
	local cList = Instance.new("ScrollingFrame")
	cList.BackgroundTransparency = 1
	cList.BorderSizePixel = 0
	cList.Position = UDim2.fromOffset(6, 50)
	cList.Size = UDim2.new(1, -12, 1, -56)
	cList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	cList.CanvasSize = UDim2.new()
	cList.ScrollBarThickness = 6
	cList.Parent = cInner
	local cLayout = Instance.new("UIListLayout")
	cLayout.Padding = UDim.new(0, 6)
	cLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cLayout.Parent = cList
	craftList = cList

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

	ShopController.init(gui)
	ColonistUIController.onOpen = function()
		toggleIdeas(false)
		toggleCraft(false)
		ShopController.toggle(false)
	end
	ShopController.onOpen = function()
		toggleIdeas(false)
		toggleCraft(false)
		ColonistUIController.toggle(false)
	end

	refreshResources()
	State.StockpileChanged:Connect(function()
		refreshResources()
		refreshIdeas()
		refreshCraft()
	end)
	State.UnlocksAdded:Connect(function(ids: { string })
		local names = {}
		for _, id in ids do
			table.insert(names, nameOf(id))
		end
		HUDController.toast("Unlocked: " .. table.concat(names, ", "), true)
		refreshIdeas()
		refreshCraft()
	end)
	State.ResearchChanged:Connect(refreshIdeas)
	State.CraftQueueChanged:Connect(refreshCraft)
	State.Notice:Connect(function(text: string)
		HUDController.toast(text, false)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.I then
			toggleIdeas()
		elseif input.KeyCode == Enum.KeyCode.C then
			toggleCraft()
		elseif input.KeyCode == Enum.KeyCode.M then
			ShopController.toggle()
		end
	end)

	HUDController.toast("Welcome! Mark trees with 2 Chop. Your clan hauls to the stockpile by the camp.", true, "axe")
end

return HUDController
