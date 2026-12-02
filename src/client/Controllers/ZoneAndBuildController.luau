--!strict
-- Toolbar + map input for designating work zones (drag a rectangle), cancelling, and
-- placing building blueprints (click, or hold and drag to paint walls).

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local Net = require(Shared:WaitForChild("Net"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))
local ResearchConfig = require(ConfigFolder:WaitForChild("ResearchConfig"))
local BuildingsConfig = require(ConfigFolder:WaitForChild("BuildingsConfig"))

local State = require(script.Parent.ClientColonyState)
local PixelMapRenderer = require(script.Parent.PixelMapRenderer)
local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)
local PixelArt = require(script.Parent.PixelArt)
local Tooltip = require(script.Parent.Tooltip)
local CreatureInfo = require(script.Parent.CreatureInfo)

local N = GameConfig.GridSize
local EMPTY = GameConfig.Empty

type Tool = { Kind: string, Zone: string?, Building: string? } -- Kind: Select | Zone | Cancel | Build
-- Toolbar button: Icon = the user's item icon, Sprite = a map sprite, Glyph = text fallback
-- Tip is the tooltip title, Help the one-line explanation under it. Gap = space above it.
type ToolDef = {
	Key: string,
	Hotkey: string,
	Icon: string?,
	Sprite: string?,
	Glyph: string?,
	Tip: string,
	Help: string,
	Gap: boolean?,
}

local ZoneAndBuildController = {}

local current: Tool = { Kind = "Select" }
local toolButtons: { [string]: TextButton } = {}
local buildMenu: Frame
local buildList: Frame
local selectionBox: Frame
local ghost: Frame
local dragStartX: number?, dragStartY: number? = nil, nil
local painting = false
local lastPainted: number? = nil
local panDragging = false
local lastPanPos = Vector2.zero

ZoneAndBuildController.Enabled = true
-- In Play mode the camera follows the played villager: dragging the map doesn't pan,
-- but every tool still works so the rest of the clan can be managed.
ZoneAndBuildController.PlayMode = false

-- Short summary of a villager for the map hover tooltip.
local NEED_WORDS = {
	{ Key = "Hunger", Low = "hungry", Threshold = GameConfig.Needs.HungerThreshold },
	{ Key = "Thirst", Low = "thirsty", Threshold = GameConfig.Needs.ThirstThreshold },
	{ Key = "Sleep", Low = "tired", Threshold = GameConfig.Needs.SleepThreshold },
	{ Key = "Warmth", Low = "cold", Threshold = GameConfig.Needs.WarmthThreshold },
	{ Key = "Health", Low = "hurt", Threshold = 50 },
}
local function villagerTip(id: string): (string, string)
	local view = State.Colonists[id]
	if not view then
		return "", ""
	end
	local lows = {}
	for _, n in NEED_WORDS do
		local v = (view.Needs :: any)[n.Key]
		if typeof(v) == "number" and v < n.Threshold then
			table.insert(lows, n.Low)
		end
	end
	local feel = if #lows > 0
		then '<font color="#c8463c">' .. table.concat(lows, ", ") .. "</font>"
		else '<font color="#5a8c3c">fine</font>'
	local body = view.Activity .. "\nFeeling: " .. feel .. "\n<i>Click for details</i>"
	return view.Name, body
end

local function inputScreenPos(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		local inset = GuiService:GetGuiInset()
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end
	return UserInputService:GetMouseLocation()
end

local function toolKey(tool: Tool): string
	if tool.Kind == "Zone" then
		return tool.Zone or ""
	elseif tool.Kind == "Build" then
		return "Build"
	end
	return tool.Kind
end

local function setTool(tool: Tool)
	current = tool
	for key, button in toolButtons do
		UITheme.setActive(button, key == toolKey(tool))
	end
	buildMenu.Visible = tool.Kind == "Build" and tool.Building == nil
	selectionBox.Visible = false
	ghost.Visible = false
	dragStartX, dragStartY = nil, nil
end

-- Pressing the active tool again (button or hotkey) switches back to Select, so villagers
-- can be clicked again without hunting for the Select button.
local function toggleTool(kind: string)
	if kind == "Build" then
		setTool(if current.Kind == "Build" then { Kind = "Select" } else { Kind = "Build" })
	elseif kind ~= "Select" and toolKey(current) == kind then
		setTool({ Kind = "Select" })
	else
		ZoneAndBuildController.setTool(kind)
	end
end

function ZoneAndBuildController.setTool(kind: string)
	if kind == "Select" or kind == "Cancel" then
		setTool({ Kind = kind })
	elseif GameConfig.ZoneKinds[kind] then
		setTool({ Kind = "Zone", Zone = kind })
	end
end

local function toolColor(): Color3
	if current.Kind == "Zone" and current.Zone then
		return GameConfig.ZoneKinds[current.Zone].Color
	elseif current.Kind == "Cancel" then
		return UITheme.Bad
	end
	return UITheme.Accent
end

local function showRect(x1: number, y1: number, x2: number, y2: number)
	local ax, bx = math.min(x1, x2), math.max(x1, x2)
	local ay, by = math.min(y1, y2), math.max(y1, y2)
	selectionBox.Position = UDim2.fromScale(ax / N, ay / N)
	selectionBox.Size = UDim2.fromScale((bx - ax + 1) / N, (by - ay + 1) / N)
	selectionBox.BackgroundColor3 = toolColor()
	local stroke = selectionBox:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = toolColor()
	end
	selectionBox.Visible = true
end

local function canPlaceLocally(building: string, x: number, y: number): boolean
	local def = BuildingsConfig[building]
	if not def or not State.Unlocked[building] then
		return false
	end
	local index = GridMath.toIndex(x, y)
	local terrainDef = GameConfig.Terrain[State.Terrain[index]]
	return terrainDef ~= nil and terrainDef.Walkable and State.Resources[index] == EMPTY and State.BuildingAt[index] == nil
end

local function placeAt(x: number, y: number)
	local building = current.Building
	if not building then
		return
	end
	local index = GridMath.toIndex(x, y)
	if index == lastPainted then
		return
	end
	lastPainted = index
	if canPlaceLocally(building, x, y) then
		Net.event("PlaceBlueprint"):FireServer(building, x, y)
	end
end

local function updateHover(pos: Vector2)
	if current.Kind ~= "Build" or not current.Building then
		ghost.Visible = false
		return
	end
	local tx, ty = PixelMapRenderer.screenToTile(pos)
	if tx == nil or ty == nil then
		ghost.Visible = false
		return
	end
	ghost.Visible = true
	ghost.Position = UDim2.fromScale(tx / N, ty / N)
	ghost.BackgroundColor3 = if canPlaceLocally(current.Building, tx, ty) then UITheme.Good else UITheme.Bad
end

-- Build menu --------------------------------------------------------------------------

local function costText(cost: { [string]: number }): string
	local parts = {}
	for item, count in cost do
		local def = ItemsConfig.Items[item]
		table.insert(parts, string.format("%d %s", count, if def then def.DisplayName else item))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function rebuildBuildMenu()
	for _, child in buildList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local ids = {}
	for id, def in BuildingsConfig do
		if not def.StarterOnly then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return BuildingsConfig[a].Order < BuildingsConfig[b].Order
	end)
	for i, id in ids do
		local def = BuildingsConfig[id]
		local unlocked = State.Unlocked[id] == true
		local row = UITheme.button("", buildList)
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 40)
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.AutoButtonColor = unlocked
		row.BackgroundColor3 = if unlocked then UITheme.WoodLight else UITheme.ParchmentDark
		row.RichText = true
		row.TextSize = 14
		row.TextColor3 = if unlocked then UITheme.Parchment else UITheme.InkSoft
		local topicId = ResearchConfig.topicFor(id)
		local topicName = if topicId then ResearchConfig.Topics[topicId].DisplayName else "research"
		row.Text = if unlocked
			then string.format("  <b>%s</b>\n  %s", def.DisplayName, costText(def.Cost))
			else string.format("  %s (locked)\n  Needs research: %s", def.DisplayName, topicName)
		row.MouseButton1Click:Connect(function()
			if unlocked then
				setTool({ Kind = "Build", Building = id })
				buildMenu.Visible = false
			end
		end)
	end
end

-- Setup -------------------------------------------------------------------------------

function ZoneAndBuildController.init(parent: Instance)
	local gui = UITheme.screenGui("Tools", 5)
	gui.Parent = parent

	-- tool column on the left edge (layout from the user's UI mockup)
	local bar = Instance.new("Frame")
	bar.Name = "ToolColumn"
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0, 0.5)
	bar.Position = UDim2.new(0, 10, 0.5, 0)
	bar.Size = UDim2.fromOffset(72, 7 * 76 + 2 * 14)
	bar.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = bar
	local function fit()
		local cam = workspace.CurrentCamera
		local height = if cam then cam.ViewportSize.Y else 700
		scale.Scale = math.min(1, (height - 150) / (7 * 76 + 2 * 14))
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = bar

	-- Icon: an item icon name from the user's art, or a map sprite, or a text glyph.
	-- Order (docs/REVISIONS.md #6): look and build first, then the work zones, then the
	-- eraser on its own at the bottom so it isn't hit by accident.
	local tools: { ToolDef } = {
		{ Key = "Select", Hotkey = "1", Glyph = "?", Tip = "Select", Help = "Click a villager to see what they're doing. Drag to move the map." },
		{ Key = "Build", Hotkey = "2", Sprite = "Tent", Tip = "Build", Help = "Open the build menu: beds, a well, walls and more. Villagers haul the materials." },
		{ Key = "Chop", Hotkey = "3", Icon = "axe", Tip = "Chop trees", Help = "Drag over trees. Villagers with Gather work cut them for wood.", Gap = true },
		{ Key = "Mine", Hotkey = "4", Icon = "pickaxe", Tip = "Mine rocks", Help = "Drag over rocks and crystals. Villagers break them for stone and mana." },
		{ Key = "Forage", Hotkey = "5", Icon = "berries", Tip = "Forage", Help = "Drag over bushes and reeds. Villagers pick berries (food) and reeds." },
		{ Key = "Stockpile", Hotkey = "6", Sprite = "Chest", Tip = "Stockpile", Help = "Drag over open ground. Haulers store everything here, and villagers eat from it." },
		{ Key = "FieldWheat", Hotkey = "7", Icon = "wheat", Tip = "Wheat field", Help = "Drag over grass or dirt. Villagers with Farm work sow wheat seeds and harvest when ripe." },
		{ Key = "FieldCarrot", Hotkey = "8", Icon = "carrot", Tip = "Carrot field", Help = "Drag over grass or dirt. Villagers with Farm work sow carrot seeds and harvest when ripe." },
		{ Key = "Cancel", Hotkey = "X", Glyph = "X", Tip = "Cancel", Help = "Drag to clear zones and remove blueprints that aren't built yet.", Gap = true },
	}
	for i, t in tools do
		if t.Gap then
			local gap = Instance.new("Frame")
			gap.Name = "Gap" .. i
			gap.LayoutOrder = i * 2 - 1
			gap.Size = UDim2.fromOffset(68, 6)
			gap.BackgroundColor3 = UITheme.WoodDark
			gap.BackgroundTransparency = 0.3
			gap.BorderSizePixel = 0
			gap.Parent = bar
			UITheme.corner(gap, 3)
		end
		local b = UITheme.button("", bar)
		b.Name = t.Key
		b.LayoutOrder = i * 2
		b.Size = UDim2.fromOffset(68, 68)
		toolButtons[t.Key] = b
		local icon = Instance.new("ImageLabel")
		icon.BackgroundTransparency = 1
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		icon.Size = UDim2.fromScale(0.72, 0.72)
		icon.ScaleType = Enum.ScaleType.Fit
		icon.Parent = b
		local sprite = if t.Icon then UserArt.icon(t.Icon) elseif t.Sprite then PixelArt.buildingSprite(t.Sprite) else nil
		if not (sprite and UserArt.apply(icon, sprite :: any)) then
			icon:Destroy()
			b.Text = t.Glyph or t.Tip
			b.FontFace = UITheme.Font
			b.TextSize = if t.Glyph == "X" then 26 else 14
		end
		if t.Glyph == "X" then
			b.TextColor3 = UITheme.Bad
		end
		local key = UITheme.label(t.Hotkey, 12, b, UITheme.Font)
		key.Position = UDim2.fromOffset(4, 2)
		key.Size = UDim2.fromOffset(16, 14)
		key.TextColor3 = UITheme.Parchment
		key.TextStrokeTransparency = 0.4
		Tooltip.attach(b, function()
			return t.Tip .. "  [" .. t.Hotkey .. "]", t.Help
		end)
		b.MouseButton1Click:Connect(function()
			toggleTool(t.Key)
		end)
	end

	-- build menu above the toolbar
	local menu, menuInner = UITheme.panel("BuildMenu", gui)
	menu.AnchorPoint = Vector2.new(0, 0.5)
	menu.Position = UDim2.new(0, 92, 0.5, 0)
	menu.Size = UDim2.fromOffset(320, 420)
	menu.Visible = false
	buildMenu = menu
	local title = UITheme.label("Build", 16, menuInner, UITheme.Font)
	title.Position = UDim2.fromOffset(8, 6)
	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = UDim2.fromOffset(6, 32)
	list.Size = UDim2.new(1, -12, 1, -38)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.ScrollBarThickness = 6
	list.Parent = menuInner
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 4)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list
	buildList = list :: any
	rebuildBuildMenu()
	State.UnlocksAdded:Connect(rebuildBuildMenu)

	-- selection box & build ghost live in the map overlay (scale = tiles)
	local overlay = PixelMapRenderer.getOverlay()
	selectionBox = Instance.new("Frame")
	selectionBox.Name = "Selection"
	selectionBox.BackgroundTransparency = 0.7
	selectionBox.BorderSizePixel = 0
	selectionBox.Visible = false
	selectionBox.ZIndex = 6
	selectionBox.Parent = overlay
	UITheme.stroke(selectionBox, UITheme.Accent, 2)

	ghost = Instance.new("Frame")
	ghost.Name = "Ghost"
	ghost.BackgroundTransparency = 0.55
	ghost.BorderSizePixel = 0
	ghost.Size = UDim2.fromScale(1 / N, 1 / N)
	ghost.Visible = false
	ghost.ZIndex = 6
	ghost.Parent = overlay

	setTool({ Kind = "Select" })

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not ZoneAndBuildController.Enabled then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.One then
			ZoneAndBuildController.setTool("Select")
		elseif key == Enum.KeyCode.Two or key == Enum.KeyCode.B then
			toggleTool("Build")
		elseif key == Enum.KeyCode.Three then
			toggleTool("Chop")
		elseif key == Enum.KeyCode.Four then
			toggleTool("Mine")
		elseif key == Enum.KeyCode.Five then
			toggleTool("Forage")
		elseif key == Enum.KeyCode.Six then
			toggleTool("Stockpile")
		elseif key == Enum.KeyCode.Seven then
			toggleTool("FieldWheat")
		elseif key == Enum.KeyCode.Eight then
			toggleTool("FieldCarrot")
		elseif key == Enum.KeyCode.X then
			toggleTool("Cancel")
		elseif key == Enum.KeyCode.Escape then
			setTool({ Kind = "Select" })
			State.select(nil)
		end

		local isPress = input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
		if not isPress then
			return
		end
		local pos = inputScreenPos(input)
		local tx, ty = PixelMapRenderer.screenToTile(pos)
		if current.Kind == "Select" then
			-- a wolf or animal: show its card; with a villager selected, send them after it
			local creatureKind, creatureId = PixelMapRenderer.creatureAt(pos)
			if creatureKind and creatureId and not ZoneAndBuildController.PlayMode then
				CreatureInfo.show(creatureKind, creatureId)
				local selected = State.SelectedColonist
				if selected then
					Net.event("CommandAttack"):FireServer(selected, creatureId)
				end
				return
			end
			local id = PixelMapRenderer.colonistAt(pos)
			if id then
				State.select(id)
				Tooltip.hide("villager")
			elseif not ZoneAndBuildController.PlayMode then
				panDragging = true
				lastPanPos = pos
			end
		elseif tx ~= nil and ty ~= nil then
			if current.Kind == "Build" then
				painting = true
				lastPainted = nil
				placeAt(tx, ty)
			else
				dragStartX, dragStartY = tx, ty
				showRect(tx, ty, tx, ty)
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local pos = inputScreenPos(input)
		if panDragging then
			local delta = pos - lastPanPos
			lastPanPos = pos
			PixelMapRenderer.panBy(delta.X, delta.Y)
			return
		end
		updateHover(pos)
		-- hovering a villager shows a short summary
		if input.UserInputType == Enum.UserInputType.MouseMovement and dragStartX == nil and not painting then
			local id = PixelMapRenderer.colonistAt(pos)
			if id then
				local title, body = villagerTip(id)
				Tooltip.showAt(pos, title, body, "villager")
			else
				Tooltip.hide("villager")
			end
		end
		local tx, ty = PixelMapRenderer.screenToTile(pos)
		if tx == nil or ty == nil then
			return
		end
		if painting then
			placeAt(tx, ty)
		elseif dragStartX ~= nil and dragStartY ~= nil then
			showRect(dragStartX, dragStartY, tx, ty)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		panDragging = false
		painting = false
		if dragStartX == nil or dragStartY == nil then
			return
		end
		local pos = inputScreenPos(input)
		local wx, wy = PixelMapRenderer.screenToWorld(pos)
		local endX = math.clamp(math.floor(wx), 0, N - 1)
		local endY = math.clamp(math.floor(wy), 0, N - 1)
		if current.Kind == "Zone" and current.Zone then
			Net.event("DesignateZone"):FireServer(current.Zone, dragStartX, dragStartY, endX, endY)
		elseif current.Kind == "Cancel" then
			Net.event("CancelArea"):FireServer(dragStartX, dragStartY, endX, endY)
		end
		dragStartX, dragStartY = nil, nil
		selectionBox.Visible = false
	end)
end

return ZoneAndBuildController
