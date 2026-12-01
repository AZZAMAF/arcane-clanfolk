--!strict
-- Top bar (clan name + stockpile counts), Ideas panel with unlock progress, and toast
-- messages for new Ideas and server notices. Season/temperature and trade/vote modals
-- join this bar in later milestones.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local ColonistUIController = require(script.Parent.ColonistUIController)

local HUDController = {}

local resourceRow: Frame
local ideasPanel: Frame
local ideasList: ScrollingFrame
local toastHolder: Frame

local ALWAYS_SHOWN = { Wood = true, Stone = true, Berries = true }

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

local function refreshResources()
	for _, child in resourceRow:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i, id in sortedItems() do
		local count = State.Stockpile[id] or 0
		if count > 0 or ALWAYS_SHOWN[id] then
			local def = ItemsConfig.Items[id]
			local chip = Instance.new("Frame")
			chip.Name = id
			chip.LayoutOrder = i
			chip.BackgroundColor3 = UITheme.Parchment
			chip.BorderSizePixel = 0
			chip.AutomaticSize = Enum.AutomaticSize.X
			chip.Size = UDim2.fromOffset(0, 30)
			chip.Parent = resourceRow
			UITheme.corner(chip, 6)
			UITheme.stroke(chip, UITheme.WoodDark, 2)
			UITheme.padding(chip, 4)
			local layout = Instance.new("UIListLayout")
			layout.FillDirection = Enum.FillDirection.Horizontal
			layout.VerticalAlignment = Enum.VerticalAlignment.Center
			layout.Padding = UDim.new(0, 6)
			layout.Parent = chip
			local icon = Instance.new("Frame")
			icon.Size = UDim2.fromOffset(14, 14)
			icon.BackgroundColor3 = def.Color
			icon.BorderSizePixel = 0
			icon.Parent = chip
			UITheme.corner(icon, 3)
			UITheme.stroke(icon, UITheme.WoodDark, 1)
			local label = UITheme.label(string.format("%s %d", def.DisplayName, count), 16, chip)
			label.AutomaticSize = Enum.AutomaticSize.X
			label.Size = UDim2.fromOffset(0, 20)
		end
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

function HUDController.toast(text: string, highlight: boolean?)
	local outer, inner = UITheme.panel("Toast", toastHolder)
	outer.Size = UDim2.fromOffset(420, 44)
	outer.BackgroundColor3 = if highlight then UITheme.Accent else UITheme.Wood
	local label = UITheme.label(text, 16, inner)
	label.Size = UDim2.fromScale(1, 1)
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextScaled = true
	task.delay(if highlight then 5 else 3, function()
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

	-- top bar
	local bar, inner = UITheme.panel("TopBar", gui)
	bar.Position = UDim2.fromOffset(10, 8)
	bar.Size = UDim2.new(1, -20, 0, 50)
	local name = UITheme.label(State.ColonyName, 14, inner, UITheme.Font)
	name.Position = UDim2.fromOffset(10, 0)
	name.Size = UDim2.new(0, 260, 1, 0)
	name.TextTruncate = Enum.TextTruncate.AtEnd

	local row = Instance.new("Frame")
	row.Name = "Resources"
	row.BackgroundTransparency = 1
	row.Position = UDim2.fromOffset(276, 4)
	row.Size = UDim2.new(1, -276 - 230, 1, -8)
	row.ClipsDescendants = true
	row.Parent = inner
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	resourceRow = row

	local ideasButton = UITheme.button("Ideas (I)", inner)
	ideasButton.AnchorPoint = Vector2.new(1, 0.5)
	ideasButton.Position = UDim2.new(1, -116, 0.5, 0)
	ideasButton.Size = UDim2.fromOffset(104, 30)
	ideasButton.MouseButton1Click:Connect(function()
		toggleIdeas()
	end)
	local clanButton = UITheme.button("Clan (P)", inner)
	clanButton.AnchorPoint = Vector2.new(1, 0.5)
	clanButton.Position = UDim2.new(1, -6, 0.5, 0)
	clanButton.Size = UDim2.fromOffset(104, 30)
	clanButton.MouseButton1Click:Connect(function()
		ColonistUIController.toggle()
	end)

	-- ideas panel
	local panel, panelInner = UITheme.panel("Ideas", gui)
	panel.Position = UDim2.fromOffset(12, 66)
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
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.new(0.5, 0, 0, 70)
	holder.Size = UDim2.fromOffset(420, 300)
	holder.Parent = gui
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.Padding = UDim.new(0, 6)
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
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
				HUDController.toast("New Idea: " .. idea.DisplayName .. "! Unlocked " .. table.concat(names, ", "), true)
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

	HUDController.toast("Welcome! Drag with 5 Store to make a stockpile, then 2 Chop some trees.", true)
end

return HUDController
