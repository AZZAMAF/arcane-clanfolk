--!strict
-- Clan panel: the Job Priority Matrix (click a cell to cycle 1..5 / off, right-click
-- to cycle back), each colonist's needs and current activity, and a Play button that
-- hands that colonist to the player.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))

local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)
local PixelArt = require(script.Parent.PixelArt)

local ColonistUIController = {}

local player = Players.LocalPlayer

local panel: Frame
local list: ScrollingFrame
local possessHandler: ((string?) -> ())? = nil

local NAME_W, CELL_W, BAR_W, PLAY_W = 168, 46, 66, 64
local PANEL_W = NAME_W + CELL_W * #GameConfig.JobTypes + BAR_W * 2 + PLAY_W + 44

local PRIORITY_COLORS = {
	[1] = Color3.fromRGB(226, 92, 64),
	[2] = Color3.fromRGB(232, 146, 64),
	[3] = Color3.fromRGB(214, 190, 84),
	[4] = Color3.fromRGB(150, 178, 104),
	[5] = Color3.fromRGB(128, 150, 160),
}

type Row = {
	Frame: Frame,
	Name: TextLabel,
	Activity: TextLabel,
	Cells: { [string]: TextButton },
	SetHunger: (number) -> (),
	SetSleep: (number) -> (),
	Play: TextButton,
}

local rows: { [string]: Row } = {}

function ColonistUIController.onPossessRequest(handler: (string?) -> ())
	possessHandler = handler
end

local function styleCell(cell: TextButton, value: number, active: boolean)
	if value <= 0 then
		cell.Text = "-"
		cell.BackgroundColor3 = UITheme.ParchmentDark
		cell.TextColor3 = UITheme.InkSoft
	else
		cell.Text = tostring(value)
		cell.BackgroundColor3 = PRIORITY_COLORS[value] or UITheme.WoodLight
		cell.TextColor3 = UITheme.Ink
	end
	cell.BackgroundTransparency = if active then 0 else 0.45
end

local function cycle(value: number, dir: number): number
	-- order: 1, 2, 3, 4, 5, off, 1 ...
	local order = { 1, 2, 3, 4, 5, 0 }
	local i = table.find(order, value) or 3
	i = ((i - 1 + dir) % #order) + 1
	return order[i]
end

local function makeRow(id: string, order: number): Row
	local view = State.Colonists[id]
	local frame = Instance.new("Frame")
	frame.Name = id
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -8, 0, 44)
	frame.BackgroundColor3 = UITheme.ParchmentDark
	frame.BackgroundTransparency = 0.6
	frame.BorderSizePixel = 0
	frame.Parent = list
	UITheme.corner(frame, 4)

	-- little colour swatch matching the villager's tunic
	local palette = PixelArt.paletteFor(id)
	local swatch = Instance.new("Frame")
	swatch.Size = UDim2.fromOffset(8, 32)
	swatch.Position = UDim2.fromOffset(4, 6)
	swatch.BackgroundColor3 = Color3.fromRGB(palette.Tunic[1], palette.Tunic[2], palette.Tunic[3])
	swatch.BorderSizePixel = 0
	swatch.Parent = frame
	UITheme.corner(swatch, 3)

	local nameButton = Instance.new("TextButton")
	nameButton.BackgroundTransparency = 1
	nameButton.Position = UDim2.fromOffset(16, 2)
	nameButton.Size = UDim2.fromOffset(NAME_W - 16, 22)
	nameButton.FontFace = UITheme.BodyFont
	nameButton.TextSize = 18
	nameButton.TextColor3 = UITheme.Ink
	nameButton.TextXAlignment = Enum.TextXAlignment.Left
	nameButton.Text = view.Name
	nameButton.Parent = frame
	nameButton.MouseButton1Click:Connect(function()
		State.select(id)
	end)

	local activity = UITheme.label("", 12, frame)
	activity.Position = UDim2.fromOffset(16, 24)
	activity.Size = UDim2.fromOffset(NAME_W - 16, 16)
	activity.TextColor3 = UITheme.InkSoft
	activity.TextTruncate = Enum.TextTruncate.AtEnd

	local cells: { [string]: TextButton } = {}
	for i, job in GameConfig.JobTypes do
		local cell = Instance.new("TextButton")
		cell.Name = job
		cell.AutoButtonColor = true
		cell.Position = UDim2.fromOffset(NAME_W + (i - 1) * CELL_W + 4, 6)
		cell.Size = UDim2.fromOffset(CELL_W - 8, 32)
		cell.FontFace = UITheme.Font
		cell.TextSize = 14
		cell.BorderSizePixel = 0
		cell.Parent = frame
		UITheme.corner(cell, 4)
		UITheme.stroke(cell, UITheme.WoodDark, 1)
		local function change(dir: number)
			local v = State.Colonists[id]
			if not v then
				return
			end
			local value = cycle(v.Priorities[job] or GameConfig.DefaultPriority, dir)
			State.setPriorityLocal(id, job, value)
			styleCell(cell, value, GameConfig.ActiveJobs[job] == true)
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

	local barX = NAME_W + #GameConfig.JobTypes * CELL_W + 8
	local hungerBar, setHunger = UITheme.bar(frame, Color3.fromRGB(230, 150, 70))
	hungerBar.Position = UDim2.fromOffset(barX, 17)
	local sleepBar, setSleep = UITheme.bar(frame, Color3.fromRGB(110, 150, 220))
	sleepBar.Position = UDim2.fromOffset(barX + BAR_W, 17)

	local play = UITheme.button("Play", frame)
	play.Position = UDim2.fromOffset(barX + BAR_W * 2 + 2, 7)
	play.Size = UDim2.fromOffset(PLAY_W - 6, 30)
	play.TextSize = 14
	play.MouseButton1Click:Connect(function()
		local v = State.Colonists[id]
		if possessHandler then
			if v and v.PossessedBy == player.UserId then
				possessHandler(nil)
			else
				possessHandler(id)
			end
		end
	end)

	return {
		Frame = frame,
		Name = nameButton :: any,
		Activity = activity,
		Cells = cells,
		SetHunger = setHunger,
		SetSleep = setSleep,
		Play = play,
	}
end

local function refresh()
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
		row.Frame.LayoutOrder = i
		row.Activity.Text = view.Activity
		for job, cell in row.Cells do
			styleCell(cell, view.Priorities[job] or 0, GameConfig.ActiveJobs[job] == true)
		end
		row.SetHunger(view.Needs.Hunger)
		row.SetSleep(view.Needs.Sleep)
		local mine = view.PossessedBy == player.UserId
		row.Play.Text = if mine then "Stop" else "Play"
		UITheme.setActive(row.Play, mine)
		row.Frame.BackgroundTransparency = if State.SelectedColonist == id then 0.1 else 0.6
	end
	for id, row in rows do
		if not State.Colonists[id] then
			row.Frame:Destroy()
			rows[id] = nil
		end
	end
end

function ColonistUIController.toggle(force: boolean?)
	panel.Visible = if force ~= nil then force else not panel.Visible
	refresh()
end

function ColonistUIController.isOpen(): boolean
	return panel.Visible
end

function ColonistUIController.init(parent: Instance)
	local gui = UITheme.screenGui("ClanPanel", 10)
	gui.Parent = parent

	local outer, inner = UITheme.panel("Clan", gui)
	outer.AnchorPoint = Vector2.new(1, 0)
	outer.Position = UDim2.new(1, -12, 0, 64)
	outer.Size = UDim2.fromOffset(PANEL_W, 330)
	outer.Visible = true
	panel = outer
	local scale = Instance.new("UIScale")
	scale.Parent = outer
	local function fit()
		local cam = workspace.CurrentCamera
		local width = if cam then cam.ViewportSize.X else 1000
		scale.Scale = math.min(1, (width - 24) / PANEL_W)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	local title = UITheme.label("Your Clan", 14, inner, UITheme.Font)
	title.Position = UDim2.fromOffset(10, 8)
	title.Size = UDim2.fromOffset(200, 18)

	local close = UITheme.button("X", inner)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 4)
	close.Size = UDim2.fromOffset(28, 26)
	close.MouseButton1Click:Connect(function()
		ColonistUIController.toggle(false)
	end)

	-- column headers
	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(4, 32)
	header.Size = UDim2.new(1, -8, 0, 20)
	header.Parent = inner
	for i, job in GameConfig.JobTypes do
		local h = UITheme.label(job, 13, header)
		h.Position = UDim2.fromOffset(NAME_W + (i - 1) * CELL_W, 0)
		h.Size = UDim2.fromOffset(CELL_W, 18)
		h.TextXAlignment = Enum.TextXAlignment.Center
		h.TextColor3 = if GameConfig.ActiveJobs[job] then UITheme.Ink else UITheme.InkSoft
		if not GameConfig.ActiveJobs[job] then
			h.Text = job .. "*"
		end
	end
	local barX = NAME_W + #GameConfig.JobTypes * CELL_W + 8
	local hh = UITheme.label("Hunger", 13, header)
	hh.Position = UDim2.fromOffset(barX, 0)
	hh.Size = UDim2.fromOffset(BAR_W, 18)
	local sh = UITheme.label("Sleep", 13, header)
	sh.Position = UDim2.fromOffset(barX + BAR_W, 0)
	sh.Size = UDim2.fromOffset(BAR_W, 18)

	local scroller = Instance.new("ScrollingFrame")
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.Position = UDim2.fromOffset(4, 54)
	scroller.Size = UDim2.new(1, -8, 1, -78)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = 6
	scroller.Parent = inner
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroller
	list = scroller

	local foot = UITheme.label("1 = first, 5 = last, - = never. Right-click to go back. *coming in later updates", 12, inner)
	foot.AnchorPoint = Vector2.new(0, 1)
	foot.Position = UDim2.new(0, 10, 1, -4)
	foot.Size = UDim2.new(1, -20, 0, 16)
	foot.TextColor3 = UITheme.InkSoft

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
