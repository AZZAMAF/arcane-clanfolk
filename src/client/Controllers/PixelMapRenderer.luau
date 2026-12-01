--!strict
-- Draws the island: a 64x64 tile map painted into one 1024x1024 EditableImage (16px
-- pixel-art tiles), plus animated colonist sprites on top. Every ImageLabel uses
-- ResampleMode = Pixelated so zooming stays crisp.
--
-- If EditableImage isn't available (e.g. the experience hasn't enabled it), it falls
-- back to one coloured Frame per tile so the game still runs.

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))

local State = require(script.Parent.ClientColonyState)
local PixelArt = require(script.Parent.PixelArt)
local UITheme = require(script.Parent.UITheme)

local N = GameConfig.GridSize
local T = GameConfig.TilePixels
local IMG = N * T
local ZOOMS = { 16, 32, 48, 64 } -- on-screen pixels per tile (1x .. 4x pixel scale)
local TICK = 1 / GameConfig.TickRate

local PixelMapRenderer = {}

local player = Players.LocalPlayer

local gui: ScreenGui
local viewport: Frame
local world: Frame
local overlay: Frame
local colonistLayer: Frame
local editable: any = nil -- EditableImage
local fallbackTiles: { Frame }? = nil
local zoomIndex = 3
local camX, camY = N / 2, N / 2 -- tile coordinate at the centre of the screen
local followFn: (() -> (number, number))? = nil
local dirtyTiles: { [number]: boolean } = {}

PixelMapRenderer.PanKeysEnabled = true
-- Colonist id -> locally predicted position (used by Play mode).
PixelMapRenderer.LocalPositions = {} :: { [string]: Vector2 }

-- Map painting ------------------------------------------------------------------------

local function tryCreateEditable(size: Vector2): any
	local ok, result = pcall(function()
		return (AssetService :: any):CreateEditableImage({ Size = size })
	end)
	if ok and result then
		return result
	end
	warn("[PixelMapRenderer] EditableImage unavailable, using simple tiles: " .. tostring(result))
	return nil
end

local function imageLabelFor(img: any, parent: Instance): ImageLabel
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.BorderSizePixel = 0
	pcall(function()
		(label :: any).ImageContent = (Content :: any).fromObject(img)
	end)
	label.Parent = parent
	return label
end

local function writeTile(index: number)
	local x, y = GridMath.fromIndex(index)
	local pixels = PixelArt.composeTile(State, x, y)
	if editable then
		editable:WritePixelsBuffer(Vector2.new(x * T, y * T), Vector2.new(T, T), pixels)
	elseif fallbackTiles then
		fallbackTiles[index].BackgroundColor3 = PixelArt.averageColor(pixels)
	end
end

local function paintAll(status: TextLabel)
	if editable then
		local full = buffer.create(IMG * IMG * 4)
		for y = 0, N - 1 do
			for x = 0, N - 1 do
				local pixels = PixelArt.composeTile(State, x, y)
				for row = 0, T - 1 do
					buffer.copy(full, ((y * T + row) * IMG + x * T) * 4, pixels, row * T * 4, T * 4)
				end
			end
			if y % 4 == 3 then
				status.Text = string.format("Painting the island... %d%%", math.floor((y + 1) / N * 100))
				task.wait()
			end
		end
		editable:WritePixelsBuffer(Vector2.zero, Vector2.new(IMG, IMG), full)
	else
		for i = 1, N * N do
			writeTile(i)
			if i % 256 == 0 then
				task.wait()
			end
		end
	end
end

local function markDirty(index: number)
	local x, y = GridMath.fromIndex(index)
	-- the tile, the tile above (tall sprites reach up) and neighbours (zone borders, soft edges)
	for dy = -1, 1 do
		for dx = -1, 1 do
			if GridMath.inBounds(x + dx, y + dy) then
				dirtyTiles[GridMath.toIndex(x + dx, y + dy)] = true
			end
		end
	end
	if y - 2 >= 0 then
		dirtyTiles[GridMath.toIndex(x, y - 2)] = true
	end
end

-- Camera ------------------------------------------------------------------------------

function PixelMapRenderer.tilePx(): number
	return ZOOMS[zoomIndex]
end

local function applyCamera()
	local size = viewport.AbsoluteSize
	local px = ZOOMS[zoomIndex]
	world.Size = UDim2.fromOffset(N * px, N * px)
	world.Position = UDim2.fromOffset(math.floor(size.X / 2 - camX * px), math.floor(size.Y / 2 - camY * px))
end

function PixelMapRenderer.centerOn(x: number, y: number)
	camX = math.clamp(x + 0.5, 0, N)
	camY = math.clamp(y + 0.5, 0, N)
end

function PixelMapRenderer.panBy(dxPixels: number, dyPixels: number)
	local px = ZOOMS[zoomIndex]
	camX = math.clamp(camX - dxPixels / px, 0, N)
	camY = math.clamp(camY - dyPixels / px, 0, N)
end

function PixelMapRenderer.setFollow(fn: (() -> (number, number))?)
	followFn = fn
end

local function zoom(direction: number, anchor: Vector2?)
	local newIndex = math.clamp(zoomIndex + direction, 1, #ZOOMS)
	if newIndex == zoomIndex then
		return
	end
	local size = viewport.AbsoluteSize
	local focus = anchor or Vector2.new(size.X / 2, size.Y / 2)
	local oldPx = ZOOMS[zoomIndex]
	local worldX = camX + (focus.X - size.X / 2) / oldPx
	local worldY = camY + (focus.Y - size.Y / 2) / oldPx
	zoomIndex = newIndex
	local newPx = ZOOMS[zoomIndex]
	camX = math.clamp(worldX - (focus.X - size.X / 2) / newPx, 0, N)
	camY = math.clamp(worldY - (focus.Y - size.Y / 2) / newPx, 0, N)
end

-- Screen position (from UserInputService:GetMouseLocation) -> fractional tile coords.
function PixelMapRenderer.screenToWorld(pos: Vector2): (number, number)
	local px = ZOOMS[zoomIndex]
	local rel = pos - world.AbsolutePosition
	return rel.X / px, rel.Y / px
end

function PixelMapRenderer.screenToTile(pos: Vector2): (number?, number?)
	local wx, wy = PixelMapRenderer.screenToWorld(pos)
	local tx, ty = math.floor(wx), math.floor(wy)
	if GridMath.inBounds(tx, ty) then
		return tx, ty
	end
	return nil, nil
end

-- Fractional tile coords -> screen position (same space as GetMouseLocation).
function PixelMapRenderer.worldToScreen(x: number, y: number): Vector2
	local px = ZOOMS[zoomIndex]
	return world.AbsolutePosition + Vector2.new(x * px, y * px)
end

function PixelMapRenderer.getOverlay(): Frame
	return overlay
end

function PixelMapRenderer.getGui(): ScreenGui
	return gui
end

-- Colonists ---------------------------------------------------------------------------

type ColonistSprite = {
	Root: Frame,
	Image: ImageLabel?,
	Body: Frame?,
	Name: TextLabel,
	Carry: Frame,
	Zzz: TextLabel,
	Ring: Frame,
	Work: Frame,
	WorkFill: Frame,
	Strip: any,
	StripMirrored: any,
	Mirrored: boolean,
	FromX: number,
	FromY: number,
	ToX: number,
	ToY: number,
	X: number,
	Y: number,
	T0: number,
	Dir: string,
	AnimTime: number,
}

local sprites: { [string]: ColonistSprite } = {}

local function makeColonistSprite(id: string): ColonistSprite
	local view = State.Colonists[id]
	local palette = PixelArt.paletteFor(id)

	local root = Instance.new("Frame")
	root.Name = "Colonist_" .. id
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1 / N, 1 / N)
	root.Parent = colonistLayer

	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.94)
	ring.Size = UDim2.fromScale(0.9, 0.32)
	ring.BackgroundColor3 = Color3.new(0, 0, 0)
	ring.BackgroundTransparency = 0.65
	ring.BorderSizePixel = 0
	ring.Parent = root
	UITheme.corner(ring, 999)

	local image: ImageLabel? = nil
	local body: Frame? = nil
	local strip, stripMirrored = nil, nil
	local stripSprite = PixelArt.colonistStrip(palette, false)
	local stripSize = Vector2.new(stripSprite.W, stripSprite.H)
	strip = tryCreateEditable(stripSize)
	if strip then
		strip:WritePixelsBuffer(Vector2.zero, stripSize, stripSprite.Buf)
		stripMirrored = tryCreateEditable(stripSize)
		if stripMirrored then
			stripMirrored:WritePixelsBuffer(Vector2.zero, stripSize, PixelArt.colonistStrip(palette, true).Buf)
		end
		local label = imageLabelFor(strip, root)
		label.Name = "Sprite"
		label.Size = UDim2.fromScale(1, 1)
		label.ImageRectSize = Vector2.new(T, T)
		label.ImageRectOffset = Vector2.zero
		label.ZIndex = 2
		image = label
	else
		local f = Instance.new("Frame")
		f.Name = "Body"
		f.AnchorPoint = Vector2.new(0.5, 1)
		f.Position = UDim2.fromScale(0.5, 0.95)
		f.Size = UDim2.fromScale(0.5, 0.8)
		f.BackgroundColor3 = Color3.fromRGB(palette.Tunic[1], palette.Tunic[2], palette.Tunic[3])
		f.BorderSizePixel = 0
		f.ZIndex = 2
		f.Parent = root
		UITheme.corner(f, 4)
		body = f
	end

	local name = Instance.new("TextLabel")
	name.Name = "NameTag"
	name.AnchorPoint = Vector2.new(0.5, 1)
	name.Position = UDim2.fromScale(0.5, -0.05)
	name.Size = UDim2.fromOffset(120, 14)
	name.BackgroundTransparency = 1
	name.FontFace = UITheme.BodyFont
	name.TextSize = 14
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextStrokeTransparency = 0.3
	name.Text = if view then view.Name else id
	name.ZIndex = 5
	name.Parent = root

	local carry = Instance.new("Frame")
	carry.Name = "Carry"
	carry.AnchorPoint = Vector2.new(0.5, 1)
	carry.Position = UDim2.fromScale(0.75, 0.25)
	carry.Size = UDim2.fromScale(0.32, 0.32)
	carry.BorderSizePixel = 0
	carry.Visible = false
	carry.ZIndex = 4
	carry.Parent = root
	UITheme.corner(carry, 3)
	UITheme.stroke(carry, Color3.fromRGB(40, 30, 20), 1)

	local zzz = Instance.new("TextLabel")
	zzz.Name = "Zzz"
	zzz.AnchorPoint = Vector2.new(0, 1)
	zzz.Position = UDim2.fromScale(0.7, 0.1)
	zzz.Size = UDim2.fromOffset(30, 16)
	zzz.BackgroundTransparency = 1
	zzz.FontFace = UITheme.Font
	zzz.TextSize = 10
	zzz.TextColor3 = Color3.fromRGB(230, 240, 255)
	zzz.TextStrokeTransparency = 0.4
	zzz.Text = "z Z"
	zzz.Visible = false
	zzz.ZIndex = 5
	zzz.Parent = root

	local work = Instance.new("Frame")
	work.Name = "WorkBar"
	work.AnchorPoint = Vector2.new(0.5, 0)
	work.Position = UDim2.fromScale(0.5, 1.02)
	work.Size = UDim2.fromScale(0.8, 0.09)
	work.BackgroundColor3 = Color3.fromRGB(40, 30, 20)
	work.BorderSizePixel = 0
	work.Visible = false
	work.ZIndex = 4
	work.Parent = root
	local workFill = Instance.new("Frame")
	workFill.BackgroundColor3 = UITheme.Accent
	workFill.BorderSizePixel = 0
	workFill.Size = UDim2.fromScale(0, 1)
	workFill.ZIndex = 5
	workFill.Parent = work

	local x = if view then view.X else 0
	local y = if view then view.Y else 0
	return {
		Root = root,
		Image = image,
		Body = body,
		Name = name,
		Carry = carry,
		Zzz = zzz,
		Ring = ring,
		Work = work,
		WorkFill = workFill,
		Strip = strip,
		StripMirrored = stripMirrored,
		Mirrored = false,
		FromX = x,
		FromY = y,
		ToX = x,
		ToY = y,
		X = x,
		Y = y,
		T0 = os.clock(),
		Dir = "Down",
		AnimTime = 0,
	}
end

local function onColonistsUpdated()
	local now = os.clock()
	local seen: { [string]: boolean } = {}
	for _, id in State.ColonistOrder do
		local view = State.Colonists[id]
		seen[id] = true
		local s = sprites[id]
		if not s then
			s = makeColonistSprite(id)
			sprites[id] = s
		end
		s.FromX, s.FromY = s.X, s.Y
		s.ToX, s.ToY = view.X, view.Y
		s.T0 = now
		s.Name.Text = view.Name

		local carryItem = view.CarryItem
		if carryItem and ItemsConfig.Items[carryItem] then
			s.Carry.Visible = true
			s.Carry.BackgroundColor3 = ItemsConfig.Items[carryItem].Color
		else
			s.Carry.Visible = false
		end
		s.Zzz.Visible = view.State == "Sleeping"
		s.Work.Visible = view.State == "Working"
		s.WorkFill.Size = UDim2.fromScale(view.Progress, 1)
	end
	for id, s in sprites do
		if not seen[id] then
			s.Root:Destroy()
			sprites[id] = nil
		end
	end
end

local function updateColonist(id: string, s: ColonistSprite, dt: number)
	local view = State.Colonists[id]
	if not view then
		return
	end
	local localPos = PixelMapRenderer.LocalPositions[id]
	local x, y
	if localPos then
		x, y = localPos.X, localPos.Y
	else
		local a = math.clamp((os.clock() - s.T0) / TICK, 0, 1)
		x = s.FromX + (s.ToX - s.FromX) * a
		y = s.FromY + (s.ToY - s.FromY) * a
	end
	local dx, dy = x - s.X, y - s.Y
	local moving = math.abs(dx) + math.abs(dy) > 0.001
	s.X, s.Y = x, y
	s.Root.Position = UDim2.fromScale(x / N, y / N)
	-- draw lower sprites in front of higher ones
	s.Root.ZIndex = 10 + math.floor(y * 4)

	local selected = State.SelectedColonist == id or view.PossessedBy == player.UserId
	s.Ring.BackgroundColor3 = if selected then UITheme.Accent else Color3.new(0, 0, 0)
	s.Ring.BackgroundTransparency = if selected then 0.25 else 0.65
	s.Name.Visible = selected or ZOOMS[zoomIndex] >= 48

	if moving then
		if math.abs(dx) > math.abs(dy) then
			s.Dir = "Side"
			s.Mirrored = dx < 0
		else
			s.Dir = if dy < 0 then "Up" else "Down"
		end
		s.AnimTime += dt
	else
		s.AnimTime = 0
	end

	local image = s.Image
	if image then
		local dirIndex = if s.Dir == "Down" then 0 elseif s.Dir == "Up" then 1 else 2
		local step = if moving then 1 + (math.floor(s.AnimTime * 7) % 2) else 0
		if view.State == "Working" then
			step = math.floor(os.clock() * 5) % 2 -- little working bob
		end
		image.ImageRectOffset = Vector2.new((dirIndex * 3 + step) * T, 0)
		image.Rotation = if view.State == "Sleeping" then 90 else 0
		local want = if s.Dir == "Side" and s.Mirrored then s.StripMirrored else s.Strip
		local wantMirror = s.Dir == "Side" and s.Mirrored
		if want and wantMirror ~= (image:GetAttribute("Mirrored") == true) then
			image:SetAttribute("Mirrored", wantMirror)
			pcall(function()
				(image :: any).ImageContent = (Content :: any).fromObject(want)
			end)
		end
	end
end

-- Where a colonist is currently drawn (tile coords of the sprite's top-left).
function PixelMapRenderer.colonistPosition(id: string): (number?, number?)
	local s = sprites[id]
	if s then
		return s.X, s.Y
	end
	return nil, nil
end

function PixelMapRenderer.colonistAt(screenPos: Vector2): string?
	local wx, wy = PixelMapRenderer.screenToWorld(screenPos)
	local best: string? = nil
	local bestDist = 0.75
	for id, s in sprites do
		local d = math.sqrt((s.X + 0.5 - wx) ^ 2 + (s.Y + 0.5 - wy) ^ 2)
		if d < bestDist then
			best = id
			bestDist = d
		end
	end
	return best
end

-- Setup -------------------------------------------------------------------------------

local function onRender(dt: number)
	-- camera keys
	if PixelMapRenderer.PanKeysEnabled and UserInputService:GetFocusedTextBox() == nil then
		local speed = 900 * dt
		local dx, dy = 0, 0
		if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
			dx += speed
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
			dx -= speed
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then
			dy += speed
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then
			dy -= speed
		end
		if dx ~= 0 or dy ~= 0 then
			PixelMapRenderer.panBy(dx, dy)
		end
	end
	local follow = followFn
	if follow then
		local fx, fy = follow()
		-- smooth follow
		camX += (fx + 0.5 - camX) * math.min(1, dt * 8)
		camY += (fy + 0.5 - camY) * math.min(1, dt * 8)
	end
	applyCamera()

	-- redraw changed tiles (bounded per frame)
	local budget = 48
	for index in dirtyTiles do
		dirtyTiles[index] = nil
		writeTile(index)
		budget -= 1
		if budget <= 0 then
			break
		end
	end

	for id, s in sprites do
		updateColonist(id, s, dt)
	end
end

function PixelMapRenderer.init(parent: Instance)
	gui = UITheme.screenGui("IslandMap", 0)
	gui.Parent = parent

	viewport = Instance.new("Frame")
	viewport.Name = "Viewport"
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundColor3 = Color3.fromRGB(52, 118, 190) -- open sea around the island
	viewport.BorderSizePixel = 0
	viewport.ClipsDescendants = true
	viewport.Parent = gui

	world = Instance.new("Frame")
	world.Name = "World"
	world.BackgroundTransparency = 1
	world.Parent = viewport

	local status = UITheme.label("Painting the island...", 18, viewport, UITheme.Font)
	status.AnchorPoint = Vector2.new(0.5, 0.5)
	status.Position = UDim2.fromScale(0.5, 0.5)
	status.Size = UDim2.fromOffset(600, 30)
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.TextColor3 = Color3.new(1, 1, 1)
	status.ZIndex = 50

	editable = tryCreateEditable(Vector2.new(IMG, IMG))
	if editable then
		local map = imageLabelFor(editable, world)
		map.Name = "Map"
		map.Size = UDim2.fromScale(1, 1)
		map.ZIndex = 1
	else
		local tiles = table.create(N * N) :: { Frame }
		for i = 1, N * N do
			local x, y = GridMath.fromIndex(i)
			local f = Instance.new("Frame")
			f.BorderSizePixel = 0
			f.Position = UDim2.fromScale(x / N, y / N)
			f.Size = UDim2.fromScale(1 / N, 1 / N)
			f.ZIndex = 1
			f.Parent = world
			tiles[i] = f
		end
		fallbackTiles = tiles
	end

	overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.BackgroundTransparency = 1
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.ZIndex = 5
	overlay.Parent = world

	colonistLayer = Instance.new("Frame")
	colonistLayer.Name = "Colonists"
	colonistLayer.BackgroundTransparency = 1
	colonistLayer.Size = UDim2.fromScale(1, 1)
	colonistLayer.ZIndex = 10
	colonistLayer.Parent = world

	-- start centred on the clan
	local first = State.ColonistOrder[1]
	if first then
		local v = State.Colonists[first]
		PixelMapRenderer.centerOn(v.X, v.Y)
	end
	applyCamera()

	paintAll(status)
	status:Destroy()

	State.TilesChanged:Connect(function(indices: { number })
		for _, index in indices do
			markDirty(index)
		end
	end)
	State.ColonistsUpdated:Connect(onColonistsUpdated)
	onColonistsUpdated()

	-- zoom & drag-pan
	local dragging = false
	local lastPos = Vector2.zero
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3 then
			dragging = true
			lastPos = UserInputService:GetMouseLocation()
		elseif input.KeyCode == Enum.KeyCode.Equals or input.KeyCode == Enum.KeyCode.KeypadPlus then
			zoom(1, nil)
		elseif input.KeyCode == Enum.KeyCode.Minus or input.KeyCode == Enum.KeyCode.KeypadMinus then
			zoom(-1, nil)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3 then
			dragging = false
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.MouseMovement and dragging then
			local pos = UserInputService:GetMouseLocation()
			local delta = pos - lastPos
			lastPos = pos
			PixelMapRenderer.panBy(delta.X, delta.Y)
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			zoom(if input.Position.Z > 0 then 1 else -1, UserInputService:GetMouseLocation())
		end
	end)
	local pinchStart = 1
	UserInputService.TouchPinch:Connect(function(_, scale: number, _, state: Enum.UserInputState, processed: boolean)
		if processed then
			return
		end
		if state == Enum.UserInputState.Begin then
			pinchStart = 1
		elseif scale / pinchStart > 1.35 then
			zoom(1, nil)
			pinchStart = scale
		elseif scale / pinchStart < 0.74 then
			zoom(-1, nil)
			pinchStart = scale
		end
	end)

	RunService.RenderStepped:Connect(onRender)
end

return PixelMapRenderer
