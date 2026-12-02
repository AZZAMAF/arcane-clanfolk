--!strict
-- Clan panel and villager card, laid out after the user's UI mockup (PRD 3.13).
--
-- Clan panel (centre, "CLAN" tab): one row per villager with portrait, name and current
-- task, plus the Job Priority Matrix (click a cell to cycle 1..5 / off, right-click to
-- go back). Founders wear a crown pin; refugees on probation get a grey row, a
-- PROBATION tag, a loyalty heart and a locked Guard cell.
--
-- Villager card (right): portrait, need bars, the five skills, traits, equipment slots,
-- and the PLAY / RELEASE buttons for Play mode.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Types = require(Shared:WaitForChild("Types"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local CosmeticsConfig = require(ConfigFolder:WaitForChild("CosmeticsConfig"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)
local GameArt = require(script.Parent.GameArt)
local PixelArt = require(script.Parent.PixelArt)

local ColonistUIController = {}

local player = Players.LocalPlayer

local panel: Frame
local list: ScrollingFrame
local card: Frame
local possessHandler: ((string?) -> ())? = nil

local ROW_H, NAME_W, CELL_W = 58, 250, 58
local PANEL_W = NAME_W + CELL_W * #GameConfig.JobTypes + 40
local CARD_W = 330

-- Column header icons (the user's item icons)
local JOB_ICONS: { [string]: string } = {
	Gather = "berries",
	Craft = "hoe",
	Farm = "sickle",
	Build = "wood",
	Haul = "backpack",
	Guard = "wooden_sword",
}

local SLOTS = { "Head", "Body", "Tool", "Weapon", "Accessory" }

local CELL_BG = Color3.fromRGB(236, 222, 186)
local CELL_DIM = Color3.fromRGB(214, 198, 160)
local REFUGEE_BG = Color3.fromRGB(150, 146, 138)

type Row = {
	Frame: Frame,
	Name: TextLabel,
	Activity: TextLabel,
	Cells: { [string]: TextButton },
	Crown: TextLabel,
	Probation: Frame,
}

local rows: { [string]: Row } = {}

-- card widgets
local cardPortrait: ImageLabel
local cardName: TextLabel
local cardActivity: TextLabel
local cardBars: { [string]: (number) -> () } = {}
local cardSkills: { [string]: TextLabel } = {}
local cardTraits: Frame
local cardSlots: { [string]: Frame } = {}
local slotMenu: Frame? = nil -- equip picker opened from a card slot
local cardJobButton: TextButton? = nil
local cardWardrobe: { [string]: TextButton } = {} -- cosmetic slot -> cycle button

local function closeSlotMenu()
	if slotMenu then
		slotMenu:Destroy()
		slotMenu = nil
	end
end

-- Equip picker for one card slot: stockpile items that fit the slot, Unequip, and Auto
-- (clears the hand-set lock so auto-equip may change it again).
local function openSlotMenu(slot: string, box: Frame)
	closeSlotMenu()
	local id = State.SelectedColonist
	local view = if id then State.Colonists[id] else nil
	if not id or not view then
		return
	end
	local options: { { Text: string, Run: () -> () } } = {}
	local items = {}
	for item, n in State.Stockpile do
		local def = ItemsConfig.Items[item]
		if n > 0 and def and def.Slot == slot then
			table.insert(items, item)
		end
	end
	table.sort(items)
	for _, item in items do
		table.insert(options, { Text = string.format("%s (%d)", ItemsConfig.Items[item].DisplayName, State.Stockpile[item]), Run = function()
			Net.event("Equip"):FireServer(id, slot, item)
		end })
	end
	if view.Equipment[slot] then
		table.insert(options, { Text = "Unequip", Run = function()
			Net.event("Equip"):FireServer(id, slot, nil)
		end })
	end
	if view.EquipmentLocked and view.EquipmentLocked[slot] then
		table.insert(options, { Text = "Auto (unlock)", Run = function()
			Net.event("SetSlotLock"):FireServer(id, slot, false)
		end })
	end
	if #options == 0 then
		table.insert(options, { Text = "Nothing for this slot", Run = function() end })
	end
	local menu = Instance.new("Frame")
	menu.Name = "SlotMenu"
	menu.BackgroundColor3 = UITheme.Wood
	menu.BorderSizePixel = 0
	menu.ZIndex = 20
	menu.Size = UDim2.fromOffset(170, #options * 28 + 8)
	menu.Position = UDim2.fromOffset(math.max(0, box.Position.X.Offset - 40), box.Position.Y.Offset - (#options * 28 + 12))
	menu.Parent = box.Parent
	UITheme.corner(menu, 5)
	UITheme.stroke(menu, UITheme.WoodDark, 2)
	for i, option in options do
		local b = UITheme.button(option.Text, menu)
		b.ZIndex = 21
		b.TextSize = 13
		b.Position = UDim2.fromOffset(4, 4 + (i - 1) * 28)
		b.Size = UDim2.new(1, -8, 0, 26)
		b.MouseButton1Click:Connect(function()
			option.Run()
			closeSlotMenu()
		end)
	end
	slotMenu = menu
end
local playButton: TextButton
local releaseButton: TextButton

function ColonistUIController.onPossessRequest(handler: (string?) -> ())
	possessHandler = handler
end

local function isProbation(view: Types.ColonistView): boolean
	return view.Origin == "Refugee"
end

-- Shows a villager's character art in an ImageLabel; headOnly crops to the face.
local function showPortrait(label: ImageLabel, view: Types.ColonistView, headOnly: boolean)
	-- same 32 px drawing the map shows (GameArt), so card and map match
	local art = GameArt.villager(GameArt.villagerNameFor(view.MageClass, view.Job, view.Id, view.Cosmetics, view.Age), false)
	if art and UserArt.apply(label, art) then
		if headOnly then
			-- the head is about the top 45% of these chibi drawings
			label.ImageRectOffset = Vector2.zero
			label.ImageRectSize = Vector2.new(art.W, math.min(art.H, math.floor(art.H * 0.45)))
		else
			label.ImageRectOffset = Vector2.zero
			label.ImageRectSize = Vector2.zero
		end
		label.BackgroundTransparency = 1
	else
		local palette = PixelArt.paletteFor(view.Id)
		label.BackgroundTransparency = 0
		label.BackgroundColor3 = Color3.fromRGB(palette.Tunic[1], palette.Tunic[2], palette.Tunic[3])
	end
end

local function styleCell(cell: TextButton, value: number, active: boolean, selected: boolean, locked: boolean)
	if locked then
		cell.Text = "LOCK"
		cell.TextSize = 9
		cell.BackgroundColor3 = UITheme.WoodDark
		cell.TextColor3 = UITheme.Accent
		cell.AutoButtonColor = false
		return
	end
	cell.TextSize = 18
	cell.AutoButtonColor = true
	cell.Text = if value <= 0 then "-" else tostring(value)
	cell.BackgroundColor3 = if active then CELL_BG else CELL_DIM
	cell.TextColor3 = if selected then UITheme.Ink else UITheme.InkSoft
	cell.TextTransparency = if selected then 0 else 0.25
end

local function cycle(value: number, dir: number): number
	-- order: 1, 2, 3, 4, 5, off, 1 ...
	local order = { 1, 2, 3, 4, 5, 0 }
	local i = table.find(order, value) or 3
	i = ((i - 1 + dir) % #order) + 1
	return order[i]
end

local function iconInto(parent: Instance, iconName: string, size: UDim2, position: UDim2, fallback: Color3?): GuiObject
	local icon = UserArt.iconLabel(iconName, size, fallback)
	icon.Position = position
	icon.Parent = parent
	return icon
end

local function makeRow(id: string, order: number): Row
	local view = State.Colonists[id]
	local frame = Instance.new("Frame")
	frame.Name = id
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -8, 0, ROW_H)
	frame.BackgroundTransparency = 1
	frame.Parent = list

	-- name plate
	local plate = Instance.new("TextButton")
	plate.Name = "Plate"
	plate.AutoButtonColor = true
	plate.Text = ""
	plate.BackgroundColor3 = UITheme.ParchmentDark
	plate.BorderSizePixel = 0
	plate.Size = UDim2.new(0, NAME_W - 8, 1, -4)
	plate.Parent = frame
	UITheme.corner(plate, 5)
	UITheme.stroke(plate, UITheme.WoodDark, 2)
	plate.MouseButton1Click:Connect(function()
		State.select(id)
	end)

	local portrait = Instance.new("ImageLabel")
	portrait.Name = "Portrait"
	portrait.BackgroundColor3 = UITheme.Parchment
	portrait.BorderSizePixel = 0
	portrait.Position = UDim2.fromOffset(6, 5)
	portrait.Size = UDim2.fromOffset(44, 44)
	portrait.ScaleType = Enum.ScaleType.Fit
	portrait.Parent = plate
	UITheme.corner(portrait, 22)
	showPortrait(portrait, view, true)

	local name = UITheme.label(view.Name, 20, plate)
	name.Position = UDim2.fromOffset(58, 4)
	name.Size = UDim2.new(1, -96, 0, 22)

	local activity = UITheme.label(view.Activity, 14, plate)
	activity.Position = UDim2.fromOffset(58, 28)
	activity.Size = UDim2.new(1, -64, 0, 18)
	activity.TextColor3 = UITheme.InkSoft
	activity.TextTruncate = Enum.TextTruncate.AtEnd

	-- founder crown pin (top right of the plate)
	local crown = UITheme.label("W", 14, plate, UITheme.Font)
	crown.Name = "Crown"
	crown.AnchorPoint = Vector2.new(1, 0)
	crown.Position = UDim2.new(1, -6, 0, 4)
	crown.Size = UDim2.fromOffset(20, 16)
	crown.TextXAlignment = Enum.TextXAlignment.Right
	crown.TextColor3 = UITheme.Accent
	crown.TextStrokeColor3 = UITheme.WoodDark
	crown.TextStrokeTransparency = 0.2

	-- refugee on probation: tag + loyalty heart
	local probation = Instance.new("Frame")
	probation.Name = "Probation"
	probation.BackgroundTransparency = 1
	probation.Size = UDim2.fromScale(1, 1)
	probation.Visible = false
	probation.Parent = plate
	local tag = UITheme.label("PROBATION", 9, probation, UITheme.Font)
	tag.AnchorPoint = Vector2.new(1, 0)
	tag.Position = UDim2.new(1, -6, 0, 5)
	tag.Size = UDim2.fromOffset(92, 14)
	tag.TextXAlignment = Enum.TextXAlignment.Center
	tag.BackgroundTransparency = 0
	tag.BackgroundColor3 = UITheme.WoodDark
	tag.TextColor3 = UITheme.Parchment
	UITheme.corner(tag, 3)
	local heart = UITheme.label("<3", 12, probation, UITheme.Font)
	heart.AnchorPoint = Vector2.new(1, 1)
	heart.Position = UDim2.new(1, -6, 1, -4)
	heart.Size = UDim2.fromOffset(30, 14)
	heart.TextXAlignment = Enum.TextXAlignment.Right
	heart.TextColor3 = UITheme.Bad

	local cells: { [string]: TextButton } = {}
	for i, job in GameConfig.JobTypes do
		local cell = Instance.new("TextButton")
		cell.Name = job
		cell.AutoButtonColor = true
		cell.Position = UDim2.fromOffset(NAME_W + (i - 1) * CELL_W + 3, 4)
		cell.Size = UDim2.fromOffset(CELL_W - 6, ROW_H - 8)
		cell.FontFace = UITheme.Font
		cell.TextSize = 18
		cell.BorderSizePixel = 0
		cell.Parent = frame
		UITheme.corner(cell, 4)
		UITheme.stroke(cell, UITheme.WoodDark, 2)
		local function change(dir: number)
			local v = State.Colonists[id]
			if not v then
				return
			end
			if job == "Guard" and isProbation(v) then
				return -- refugees on probation can't stand guard
			end
			local value = cycle(v.Priorities[job] or GameConfig.DefaultPriority, dir)
			State.setPriorityLocal(id, job, value)
			styleCell(cell, value, GameConfig.ActiveJobs[job] == true, State.SelectedColonist == id, false)
			Net.event("SetPriority"):FireServer(id, job, value)
		end
		cell.MouseButton1Click:Connect(function()
			change(1)
		end)
		cell.MouseButton2Click:Connect(function()
			change(-1)
		end)
		cells[job] = cell
	end

	return {
		Frame = frame,
		Name = name,
		Activity = activity,
		Cells = cells,
		Crown = crown,
		Probation = probation,
	}
end

local function refreshCard()
	local id = State.SelectedColonist
	local view = if id then State.Colonists[id] else nil
	card.Visible = view ~= nil
	if not view then
		return
	end
	cardName.Text = string.format("%s  Lv %d", view.Name, view.Level or 1)
	cardActivity.Text = if view.State == "Downed" then '<font color="#c8463c">Downed - recovering</font>' else view.Activity
	showPortrait(cardPortrait, view, false)
	cardBars.Hunger(view.Needs.Hunger)
	cardBars.Warmth(view.Needs.Warmth)
	cardBars.Sleep(view.Needs.Sleep)
	cardBars.Mana(view.Needs.Mana)
	cardBars.Thirst(view.Needs.Thirst or 100)
	cardBars.Health(view.Needs.Health or 100)
	for skill, label in cardSkills do
		label.Text = tostring(math.floor(view.Skills[skill] or 0))
	end
	for _, child in cardTraits:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	for i, trait in view.Traits do
		local t = UITheme.label(trait, 14, cardTraits)
		t.LayoutOrder = i
		t.AutomaticSize = Enum.AutomaticSize.X
		t.Size = UDim2.fromOffset(0, 24)
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.BackgroundTransparency = 0
		t.BackgroundColor3 = if i % 2 == 1 then Color3.fromRGB(150, 196, 110) else Color3.fromRGB(120, 170, 220)
		UITheme.corner(t, 5)
		UITheme.stroke(t, UITheme.WoodDark, 2)
		UITheme.padding(t, 4)
	end
	for slot, frame in cardSlots do
		for _, child in frame:GetChildren() do
			if child:IsA("GuiObject") and child.Name == "Item" then
				child:Destroy()
			end
		end
		local itemId = view.Equipment[slot]
		local def = if itemId then ItemsConfig.Items[itemId] else nil
		if def and def.Icon then
			local icon = iconInto(frame, def.Icon, UDim2.fromScale(0.8, 0.8), UDim2.fromScale(0.1, 0.1), def.Color)
			icon.Name = "Item"
		end
		if view.EquipmentLocked and view.EquipmentLocked[slot] then
			-- set by hand: auto-equip won't change it
			local lock = UITheme.label("L", 11, frame)
			lock.Name = "Item"
			lock.Position = UDim2.new(1, -12, 0, 0)
			lock.Size = UDim2.fromOffset(12, 12)
			lock.TextColor3 = UITheme.Accent
		end
	end
	if cardJobButton then
		cardJobButton.Text = "Job: " .. (view.Job or "Any")
	end
	for slot, b in cardWardrobe do
		local pick = view.Cosmetics and view.Cosmetics[slot]
		local def = if pick then CosmeticsConfig.Items[pick] else nil
		b.Text = slot .. "\n" .. (if pick == "None" then "None" elseif def then def.DisplayName else "Auto")
	end
	local mine = view.PossessedBy == player.UserId
	UITheme.setActive(playButton, mine)
	playButton.Text = if mine then "PLAYING" else "PLAY"
	releaseButton.Visible = mine
end

local function refresh()
	refreshCard()
	if not panel.Visible then
		return
	end
	for i, id in State.ColonistOrder do
		local view = State.Colonists[id]
		local row = rows[id]
		if not row then
			row = makeRow(id, i)
			rows[id] = row
		end
		local selected = State.SelectedColonist == id
		local probation = isProbation(view)
		row.Frame.LayoutOrder = i
		row.Name.Text = view.Name
		row.Activity.Text = view.Activity
		row.Name.FontFace = if selected then UITheme.Font else UITheme.BodyFont
		row.Name.TextSize = if selected then 14 else 20
		row.Crown.Visible = view.Origin == "Founder"
		row.Probation.Visible = probation
		local plate = row.Frame:FindFirstChild("Plate") :: TextButton?
		if plate then
			plate.BackgroundColor3 = if probation then REFUGEE_BG elseif selected then UITheme.Parchment else UITheme.ParchmentDark
		end
		for job, cell in row.Cells do
			styleCell(cell, view.Priorities[job] or 0, GameConfig.ActiveJobs[job] == true, selected, job == "Guard" and probation)
		end
	end
	for id, row in rows do
		if not State.Colonists[id] then
			row.Frame:Destroy()
			rows[id] = nil
		end
	end
end

-- Called when the Clan panel opens, so the HUD can close its other panels (one panel at a time).
ColonistUIController.onOpen = nil :: (() -> ())?

function ColonistUIController.toggle(force: boolean?)
	panel.Visible = if force ~= nil then force else not panel.Visible
	if panel.Visible and ColonistUIController.onOpen then
		(ColonistUIController.onOpen :: () -> ())()
	end
	refresh()
end

function ColonistUIController.isOpen(): boolean
	return panel.Visible
end

local function fitScale(frame: GuiObject, width: number, height: number)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local cam = workspace.CurrentCamera
		local size = if cam then cam.ViewportSize else Vector2.new(1200, 800)
		scale.Scale = math.min(1, (size.X - 24) / width, (size.Y - 150) / height)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end
end

local function buildPanel(gui: ScreenGui)
	local outer, inner = UITheme.panel("Clan", gui)
	outer.AnchorPoint = Vector2.new(0.5, 0.5)
	outer.Position = UDim2.new(0.5, -CARD_W // 2 + 20, 0.5, 0)
	outer.Size = UDim2.fromOffset(PANEL_W, 470)
	outer.Visible = false
	panel = outer
	fitScale(outer, PANEL_W + CARD_W + 30, 520)

	-- "CLAN" title tab sitting on the top edge
	local tab, tabInner = UITheme.panel("Tab", outer)
	tab.AnchorPoint = Vector2.new(0.5, 1)
	tab.Position = UDim2.new(0.5, 0, 0, 10)
	tab.Size = UDim2.fromOffset(180, 46)
	tabInner.BackgroundColor3 = UITheme.WoodDark
	local title = UITheme.label("CLAN", 16, tabInner, UITheme.Font)
	title.Size = UDim2.fromScale(1, 1)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextColor3 = UITheme.Parchment

	inner.BackgroundColor3 = UITheme.WoodDark

	local close = UITheme.button("X", inner)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 4)
	close.Size = UDim2.fromOffset(28, 26)
	close.MouseButton1Click:Connect(function()
		ColonistUIController.toggle(false)
	end)

	-- column headers: icon + job name
	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(4, 10)
	header.Size = UDim2.new(1, -8, 0, 56)
	header.Parent = inner
	for i, job in GameConfig.JobTypes do
		local x = NAME_W + (i - 1) * CELL_W
		iconInto(header, JOB_ICONS[job] or "", UDim2.fromOffset(30, 30), UDim2.fromOffset(x + (CELL_W - 30) // 2, 0), nil)
		local h = UITheme.label(job, 14, header)
		h.Position = UDim2.fromOffset(x, 34)
		h.Size = UDim2.fromOffset(CELL_W, 18)
		h.TextXAlignment = Enum.TextXAlignment.Center
		h.TextColor3 = if GameConfig.ActiveJobs[job] then UITheme.Parchment else UITheme.ParchmentDark
		if not GameConfig.ActiveJobs[job] then
			h.Text = job .. "*"
		end
	end

	local scroller = Instance.new("ScrollingFrame")
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Position = UDim2.fromOffset(4, 70)
	scroller.Size = UDim2.new(1, -8, 1, -94)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = 6
	scroller.Parent = inner
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroller
	list = scroller

	local foot = UITheme.label("1 = first, 5 = last, - = never. Right-click to go back. *coming later", 12, inner)
	foot.AnchorPoint = Vector2.new(0, 1)
	foot.Position = UDim2.new(0, 10, 1, -4)
	foot.Size = UDim2.new(1, -20, 0, 16)
	foot.TextColor3 = UITheme.ParchmentDark
end

local function buildCard(gui: ScreenGui)
	local outer, inner = UITheme.panel("Villager", gui)
	outer.AnchorPoint = Vector2.new(1, 0.5)
	outer.Position = UDim2.new(1, -10, 0.5, -20)
	outer.Size = UDim2.fromOffset(CARD_W, 562)
	outer.Visible = false
	card = outer
	fitScale(outer, CARD_W + 20, 602)

	local portraitFrame = Instance.new("Frame")
	portraitFrame.BackgroundColor3 = UITheme.ParchmentDark
	portraitFrame.BorderSizePixel = 0
	portraitFrame.Position = UDim2.fromOffset(8, 8)
	portraitFrame.Size = UDim2.fromOffset(120, 140)
	portraitFrame.Parent = inner
	UITheme.corner(portraitFrame, 4)
	UITheme.stroke(portraitFrame, UITheme.WoodDark, 2)
	local portrait = Instance.new("ImageLabel")
	portrait.BackgroundTransparency = 1
	portrait.Position = UDim2.fromOffset(6, 6)
	portrait.Size = UDim2.new(1, -12, 1, -12)
	portrait.ScaleType = Enum.ScaleType.Fit
	portrait.Parent = portraitFrame
	cardPortrait = portrait

	cardName = UITheme.label("", 22, inner)
	cardName.Position = UDim2.fromOffset(138, 8)
	cardName.Size = UDim2.new(1, -180, 0, 26)

	-- what they're doing right now (docs/REVISIONS.md #4)
	cardActivity = UITheme.label("", 16, inner)
	cardActivity.Position = UDim2.fromOffset(138, 32)
	cardActivity.Size = UDim2.new(1, -146, 0, 18)
	cardActivity.TextColor3 = UITheme.InkSoft
	cardActivity.TextTruncate = Enum.TextTruncate.AtEnd
	cardActivity.RichText = true

	-- closing the card only deselects; a villager being played keeps playing
	local close = UITheme.button("X", inner)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 4)
	close.Size = UDim2.fromOffset(28, 26)
	close.ZIndex = 5
	close.MouseButton1Click:Connect(function()
		State.select(nil)
	end)

	-- needs: icon + bar. Health first, then what a villager looks after themselves.
	local needs = {
		{ Key = "Health", NeedIcon = "Health", Color = Color3.fromRGB(214, 60, 70) },
		{ Key = "Hunger", Icon = "raw_meat", Color = Color3.fromRGB(232, 140, 60) },
		{ Key = "Thirst", NeedIcon = "Thirst", Color = Color3.fromRGB(70, 140, 220) },
		{ Key = "Sleep", Glyph = "z", Color = Color3.fromRGB(120, 100, 200) },
		{ Key = "Warmth", Sprite = "Campfire", Color = Color3.fromRGB(226, 90, 60) },
		{ Key = "Mana", Icon = "mana_crystal", Color = Color3.fromRGB(80, 200, 230) },
	} :: { { Key: string, Icon: string?, Sprite: string?, NeedIcon: string?, Glyph: string?, Color: Color3 } }
	for i, need in needs do
		local y = 54 + (i - 1) * 17
		if need.Icon then
			iconInto(inner, need.Icon, UDim2.fromOffset(16, 16), UDim2.fromOffset(140, y), need.Color)
		elseif need.Sprite or need.NeedIcon then
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.Position = UDim2.fromOffset(140, y)
			img.Size = UDim2.fromOffset(16, 16)
			img.ScaleType = Enum.ScaleType.Fit
			img.Parent = inner
			local sprite = if need.NeedIcon then PixelArt.needIcon(need.NeedIcon) else PixelArt.buildingSprite(need.Sprite :: string)
			if not (sprite and UserArt.apply(img, sprite :: any)) then
				img.BackgroundTransparency = 0
				img.BackgroundColor3 = need.Color
			end
		else
			local g = UITheme.label(need.Glyph or "", 16, inner, UITheme.Font)
			g.Position = UDim2.fromOffset(140, y - 2)
			g.Size = UDim2.fromOffset(16, 18)
			g.TextColor3 = need.Color
		end
		local bar, set = UITheme.bar(inner, need.Color)
		bar.Position = UDim2.fromOffset(162, y + 3)
		bar.Size = UDim2.new(1, -172, 0, 10)
		cardBars[need.Key] = set
	end

	-- skills: exactly the five from the PRD, two columns
	local skillsBox = Instance.new("Frame")
	skillsBox.BackgroundTransparency = 1
	skillsBox.Position = UDim2.fromOffset(8, 158)
	skillsBox.Size = UDim2.new(1, -16, 0, 96)
	skillsBox.Parent = inner
	for i, skill in GameConfig.SkillNames do
		local col = if i <= 3 then 0 else 1
		local rowIndex = if i <= 3 then i - 1 else i - 4
		local l = UITheme.label(skill, 18, skillsBox)
		l.Position = UDim2.new(col * 0.5, 4, 0, rowIndex * 30)
		l.Size = UDim2.new(0.5, -50, 0, 26)
		local v = UITheme.label("0", 14, skillsBox, UITheme.Font)
		v.Position = UDim2.new(col * 0.5 + 0.5, -42, 0, rowIndex * 30 + 2)
		v.Size = UDim2.fromOffset(32, 22)
		v.TextXAlignment = Enum.TextXAlignment.Center
		v.BackgroundTransparency = 0
		v.BackgroundColor3 = UITheme.WoodDark
		v.TextColor3 = UITheme.Parchment
		UITheme.corner(v, 3)
		cardSkills[skill] = v
	end

	local traits = Instance.new("Frame")
	traits.BackgroundTransparency = 1
	traits.Position = UDim2.fromOffset(8, 258)
	traits.Size = UDim2.new(1, -16, 0, 30)
	traits.Parent = inner
	local traitLayout = Instance.new("UIListLayout")
	traitLayout.FillDirection = Enum.FillDirection.Horizontal
	traitLayout.Padding = UDim.new(0, 6)
	traitLayout.SortOrder = Enum.SortOrder.LayoutOrder
	traitLayout.Parent = traits
	cardTraits = traits

	-- equipment slots
	local slotW = (CARD_W - 28) / #SLOTS
	for i, slot in SLOTS do
		local x = 8 + (i - 1) * slotW
		local l = UITheme.label(slot, if slot == "Accessory" then 11 else 14, inner)
		l.Position = UDim2.fromOffset(x, 296)
		l.Size = UDim2.fromOffset(slotW, 16)
		l.TextXAlignment = Enum.TextXAlignment.Center
		local box = Instance.new("Frame")
		box.Name = slot
		box.BackgroundColor3 = UITheme.ParchmentDark
		box.BorderSizePixel = 0
		box.Position = UDim2.fromOffset(x + 3, 314)
		box.Size = UDim2.fromOffset(slotW - 6, slotW - 6)
		box.Parent = inner
		UITheme.corner(box, 4)
		UITheme.stroke(box, UITheme.WoodDark, 2)
		cardSlots[slot] = box
		local pick = Instance.new("TextButton")
		pick.Name = "Pick"
		pick.BackgroundTransparency = 1
		pick.Text = ""
		pick.Size = UDim2.fromScale(1, 1)
		pick.ZIndex = 3
		pick.Parent = box
		pick.MouseButton1Click:Connect(function()
			if slotMenu then
				closeSlotMenu()
			else
				openSlotMenu(slot, box)
			end
		end)
	end

	-- JOB: click cycles Any -> each job type; the server sets the priorities to match
	local jobButton = UITheme.button("Job: Any", inner)
	jobButton.Position = UDim2.fromOffset(8, 374)
	jobButton.Size = UDim2.new(1, -16, 0, 30)
	jobButton.TextSize = 15
	local JOB_CYCLE: { string } = { "Any" } -- "Any" stands for no job (nil on the server)
	for _, j in GameConfig.JobTypes do
		table.insert(JOB_CYCLE, j)
	end
	jobButton.MouseButton1Click:Connect(function()
		local id = State.SelectedColonist
		local view = if id then State.Colonists[id] else nil
		if not id or not view then
			return
		end
		local current = table.find(JOB_CYCLE, view.Job or "Any") or 1
		local nextJob = JOB_CYCLE[current % #JOB_CYCLE + 1]
		Net.event("SetJob"):FireServer(id, if nextJob == "Any" then nil else nextJob)
		jobButton.Text = "Job: " .. nextJob
	end)
	cardJobButton = jobButton

	-- WARDROBE: each button cycles Auto (free starter) -> None -> owned cosmetics for that
	-- slot. Cosmetics are bought in the Shop (M); they only change looks.
	local wardW = (CARD_W - 16) / #CosmeticsConfig.Slots
	for i, slot in CosmeticsConfig.Slots do
		local b = UITheme.button(slot .. "\nAuto", inner)
		b.Position = UDim2.fromOffset(8 + (i - 1) * wardW + 1, 410)
		b.Size = UDim2.fromOffset(wardW - 2, 36)
		b.TextSize = 11
		b.TextWrapped = true
		b.MouseButton1Click:Connect(function()
			local id = State.SelectedColonist
			local view = if id then State.Colonists[id] else nil
			if not id or not view then
				return
			end
			local options: { string } = { "Auto", "None" }
			local owned = {}
			for cid, def in CosmeticsConfig.Items do
				if def.Slot == slot and (def.Price == 0 or State.Owned[cid]) then
					table.insert(owned, cid)
				end
			end
			table.sort(owned, function(a, c)
				return CosmeticsConfig.Items[a].Order < CosmeticsConfig.Items[c].Order
			end)
			for _, cid in owned do
				table.insert(options, cid)
			end
			local current = (view.Cosmetics and view.Cosmetics[slot]) or "Auto"
			local nextPick = options[(table.find(options, current) or 1) % #options + 1]
			Net.event("SetCosmetic"):FireServer(id, slot, if nextPick == "Auto" then nil else nextPick)
		end)
		cardWardrobe[slot] = b
	end

	-- PLAY / RELEASE
	local play = UITheme.button("PLAY", inner)
	play.Position = UDim2.new(0, 8, 1, -112)
	play.Size = UDim2.new(1, -16, 0, 56)
	play.FontFace = UITheme.Font
	play.TextSize = 24
	play.BackgroundColor3 = Color3.fromRGB(92, 168, 76)
	play.MouseButton1Click:Connect(function()
		local id = State.SelectedColonist
		if id and possessHandler then
			possessHandler(id)
		end
	end)
	playButton = play
	local release = UITheme.button("RELEASE", inner)
	release.AnchorPoint = Vector2.new(0.5, 0)
	release.Position = UDim2.new(0.5, 0, 1, -50)
	release.Size = UDim2.fromOffset(160, 40)
	release.FontFace = UITheme.Font
	release.TextSize = 14
	release.Visible = false
	release.MouseButton1Click:Connect(function()
		if possessHandler then
			possessHandler(nil)
		end
	end)
	releaseButton = release
end

function ColonistUIController.init(parent: Instance)
	local gui = UITheme.screenGui("ClanPanel", 10)
	gui.Parent = parent

	buildPanel(gui)
	buildCard(gui)

	State.ColonistsUpdated:Connect(refresh)
	State.SelectionChanged:Connect(refresh)
	refresh()

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.P then
			ColonistUIController.toggle()
		end
	end)
end

return ColonistUIController
