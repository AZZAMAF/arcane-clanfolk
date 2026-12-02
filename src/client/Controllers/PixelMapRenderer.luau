--!strict
-- Draws the island: a 100x100 tile map of 16px pixel-art tiles, painted into a 2x2 grid
-- of 800x800 EditableImages (one image may be at most 1024x1024), plus the villagers on
-- top using the user's own character art. Every ImageLabel uses ResampleMode =
-- Pixelated so zooming stays crisp.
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
local Types = require(Shared:WaitForChild("Types"))
local PixelArt = require(script.Parent.PixelArt)
local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)
local GameArt = require(script.Parent.GameArt)
local LoadingScreen = require(script.Parent.LoadingScreen)

local N = GameConfig.GridSize
local T = GameConfig.TilePixels
-- art pixels per tile for the 32 px-scale sprites (villagers, wolves, props); the ground
-- texture itself stays T (16) px per tile
local ART = GameArt.ArtPixelsPerTile
local CHUNK = 50 -- tiles per map image side
local CHUNKS = math.ceil(N / CHUNK)
local ZOOMS = { 16, 32, 48, 64, 80, 96 } -- on-screen pixels per tile (1x .. 6x pixel scale)
local TICK = 1 / GameConfig.TickRate

local PixelMapRenderer = {}

local player = Players.LocalPlayer

local gui: ScreenGui
local viewport: Frame
local world: Frame
local overlay: Frame
local colonistLayer: Frame
local chunkImages: { any }? = nil -- EditableImages, index cy * CHUNKS + cx + 1
local fallbackTiles: { Frame }? = nil
local zoomIndex = 4 -- 64px per tile: villagers are drawn big, like the art they come from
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

local function chunkOf(x: number, y: number): (any, number, number)
	local cx, cy = x // CHUNK, y // CHUNK
	local images = chunkImages :: { any }
	return images[cy * CHUNKS + cx + 1], (x - cx * CHUNK) * T, (y - cy * CHUNK) * T
end

local function writeTile(index: number)
	local x, y = GridMath.fromIndex(index)
	local pixels = PixelArt.composeTile(State, x, y)
	if chunkImages then
		local img, px, py = chunkOf(x, y)
		img:WritePixelsBuffer(Vector2.new(px, py), Vector2.new(T, T), pixels)
	elseif fallbackTiles then
		fallbackTiles[index].BackgroundColor3 = PixelArt.averageColor(pixels)
	end
end

local PAINT_STEPS = { "Planting the pines", "Filling the rivers", "Scattering the stones", "Lighting the campfire" }

local function paintAll()
	local images = chunkImages
	if images then
		local done = 0
		for cy = 0, CHUNKS - 1 do
			for cx = 0, CHUNKS - 1 do
				local w = math.min(CHUNK, N - cx * CHUNK)
				local h = math.min(CHUNK, N - cy * CHUNK)
				local rowBytes = w * T * 4
				local full = buffer.create(rowBytes * h * T)
				for ty = 0, h - 1 do
					for tx = 0, w - 1 do
						local pixels = PixelArt.composeTile(State, cx * CHUNK + tx, cy * CHUNK + ty)
						for row = 0, T - 1 do
							buffer.copy(full, (ty * T + row) * rowBytes + tx * T * 4, pixels, row * T * 4, T * 4)
						end
					end
					done += 1
					if done % 4 == 0 then
						local p = done / (CHUNKS * N)
						local stepName = PAINT_STEPS[math.min(#PAINT_STEPS, math.floor(p * #PAINT_STEPS) + 1)]
						LoadingScreen.setProgress(0.1 + p * 0.85, string.format("%s... %d%%", stepName, math.floor(p * 100)))
						task.wait()
					end
				end
				images[cy * CHUNKS + cx + 1]:WritePixelsBuffer(Vector2.zero, Vector2.new(w * T, h * T), full)
			end
		end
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

-- Tile coordinate at the centre of the screen and the on-screen size of a tile (SoundController
-- uses it for the beach ambience).
function PixelMapRenderer.cameraCenter(): (number, number, number)
	return camX, camY, ZOOMS[zoomIndex]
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
	Need: ImageLabel,
	NeedKind: string,
	Ring: Frame,
	Work: Frame,
	WorkFill: Frame,
	ArtName: string, -- which of the user's character drawings this villager uses
	Pose: string, -- art name currently shown (a farmer swaps to work poses)
	ShowMirrored: boolean,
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
	local artName = GameArt.villagerNameFor(if view then view.MageClass else nil, if view then view.Job else nil, id,
		if view then view.Cosmetics else nil, if view then view.Age else nil)
	local art = GameArt.villager(artName, false)
	if art then
		local label = Instance.new("ImageLabel")
		label.Name = "Sprite"
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		-- the 32 px-scale drawings are ~45 px tall: anchor the feet near the tile bottom
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.Position = UDim2.fromScale(0.5, 0.95)
		label.Size = UDim2.fromScale(art.W / ART, art.H / ART)
		label.ZIndex = 2
		label.Parent = root
		if UserArt.apply(label, art) then
			image = label
			-- equipped weapon (or tool) drawn in the villager's hand (updateColonist)
			local held = Instance.new("ImageLabel")
			held.Name = "Held"
			held.BackgroundTransparency = 1
			held.Visible = false
			held.ZIndex = 3
			held.Parent = label
		else
			label:Destroy()
		end
	end
	if not image then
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
	name.Position = UDim2.fromScale(0.5, -0.75)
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

	-- the most urgent low need floats over the head (docs/REVISIONS.md #2)
	local need = Instance.new("ImageLabel")
	need.Name = "Need"
	need.AnchorPoint = Vector2.new(0.5, 1)
	need.Position = UDim2.fromScale(0.5, -0.8)
	need.Size = UDim2.fromScale(11 / T, 11 / T)
	need.BackgroundColor3 = Color3.fromRGB(246, 230, 190)
	need.BackgroundTransparency = 0
	need.BorderSizePixel = 0
	need.Visible = false
	need.ZIndex = 6
	need.Parent = root
	UITheme.corner(need, 3)
	UITheme.stroke(need, Color3.fromRGB(70, 42, 26), 1)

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
		Need = need,
		NeedKind = "",
		Ring = ring,
		Work = work,
		WorkFill = workFill,
		ArtName = artName,
		Pose = artName,
		ShowMirrored = false,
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

-- Which need to show over a villager's head: the lowest one under its threshold,
-- checked in order of danger. "" = all fine.
local NEEDS = GameConfig.Needs
local URGENT = {
	{ Key = "Health", Below = 50 },
	{ Key = "Thirst", Below = NEEDS.ThirstThreshold },
	{ Key = "Hunger", Below = NEEDS.HungerThreshold },
	{ Key = "Warmth", Below = NEEDS.WarmthThreshold },
	{ Key = "Sleep", Below = NEEDS.SleepThreshold },
}
local function urgentNeed(view: Types.ColonistView): string
	local needs = view.Needs :: any
	for _, u in URGENT do
		local v = needs[u.Key]
		if typeof(v) == "number" and v < u.Below then
			return u.Key
		end
	end
	return ""
end

local syncWolves: () -> ()
local syncAnimals: () -> ()

local function onColonistsUpdated()
	syncWolves()
	syncAnimals()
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
		local kind = urgentNeed(view)
		if kind ~= s.NeedKind then
			s.NeedKind = kind
			local icon = if kind ~= "" then PixelArt.needIcon(kind) else nil
			s.Need.Visible = icon ~= nil and UserArt.apply(s.Need, icon :: any)
		end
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
		-- stretch each step a little past one tick so late packets don't cause a stop-start
		local a = math.clamp((os.clock() - s.T0) / (TICK * 1.25), 0, 1)
		x = s.FromX + (s.ToX - s.FromX) * a
		y = s.FromY + (s.ToY - s.FromY) * a
	end
	local dx, dy = x - s.X, y - s.Y
	-- keep walking between server ticks too, so the cycle doesn't stutter to the idle pose
	local moving = math.abs(dx) + math.abs(dy) > 0.001 or (localPos == nil and view.State == "Moving")
	s.X, s.Y = x, y
	s.Root.Position = UDim2.fromScale(x / N, y / N)
	-- draw lower sprites in front of higher ones
	s.Root.ZIndex = 10 + math.floor(y * 4)

	local selected = State.SelectedColonist == id or view.PossessedBy == player.UserId
	s.Ring.BackgroundColor3 = if selected then UITheme.Accent else Color3.new(0, 0, 0)
	s.Ring.BackgroundTransparency = if selected then 0.25 else 0.65
	s.Name.Visible = selected or ZOOMS[zoomIndex] >= 48
	-- sit above the name tag when it shows; blink when the need is critical
	s.Need.Position = UDim2.new(0.5, 0, -0.8, if s.Name.Visible then -15 else 0)
	if s.Need.Visible then
		local v = (view.Needs :: any)[s.NeedKind]
		local critical = typeof(v) == "number" and v < 12
		s.Need.ImageTransparency = if critical and math.floor(os.clock() * 3) % 2 == 0 then 0.6 else 0
	end

	if moving then
		if math.abs(dx) + math.abs(dy) <= 0.001 then
			-- paused between ticks: keep the last facing
		elseif math.abs(dx) > math.abs(dy) then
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
		-- the art changes with the villager's role: a new mage class swaps the drawing
		local artName = GameArt.villagerNameFor(view.MageClass, view.Job, id, view.Cosmetics, view.Age)
		if artName ~= s.ArtName then
			s.ArtName = artName
			s.Pose = ""
		end
		-- farmers show their work poses while working; everyone else bobs
		local pose = s.ArtName
		local working = view.State == "Working"
		local farmPose = false
		if working and s.ArtName == "farmer" then
			local activity = string.lower(view.Activity)
			if string.find(activity, "forag") or string.find(activity, "cutting") then
				pose, farmPose = "farmer_harvest", true
			elseif string.find(activity, "farm") or string.find(activity, "till") or string.find(activity, "sow") then
				local poses = { "farmer_hoe", "farmer_sow", "farmer_water", "farmer_harvest" }
				pose, farmPose = poses[1 + math.floor(os.clock() * 1.5) % #poses], true
			end
		end
		-- the drawings face the camera: walking left shows them mirrored
		local mirrored = s.Dir == "Side" and s.Mirrored
		-- walking plays the 8-frame cycle at 12 fps; the key tracks which frame is shown
		local walkFrame = if moving and not farmPose then math.floor(s.AnimTime * 12) % UserArt.WalkFrames else -1
		local poseKey = if walkFrame >= 0 then pose .. "#w" .. walkFrame else pose
		if poseKey ~= s.Pose or mirrored ~= s.ShowMirrored then
			local standing = GameArt.villager(pose, mirrored)
			local art = if walkFrame >= 0 and standing
				then UserArt.walkOf(pose .. (if mirrored then "|m" else ""), standing, walkFrame)
				else standing
			if art and UserArt.apply(image, art) then
				local grow = GameArt.villagerScale(pose)
				image.Size = UDim2.fromScale(art.W / ART * grow, art.H / ART * grow)
				-- held item: weapon first, else tool; bottom of the handle at the front hand
				local held = image:FindFirstChild("Held") :: ImageLabel?
				if held then
					local item = view.Equipment.Weapon or view.Equipment.Tool
					local hs = if item then GameArt.heldFor(item, mirrored) else nil
					if hs and UserArt.apply(held, hs) then
						held.Visible = true
						held.Size = UDim2.fromScale(hs.W / art.W, hs.H / art.H)
						held.AnchorPoint = Vector2.new(if mirrored then 1 else 0, 1)
						held.Position = UDim2.fromScale(if mirrored then 0.3 else 0.7, 0.72)
					else
						held.Visible = false
					end
				end
			end
			s.Pose = poseKey
			s.ShowMirrored = mirrored
		end
		local bob = 0
		if moving then
			bob = 0 -- the walk frames carry their own bob
		elseif working and not farmPose then
			bob = if math.floor(os.clock() * 5) % 2 == 0 then 0 else -1
		end
		image.Position = UDim2.fromScale(0.5, 0.95 + bob / ART)
		local lying = view.State == "Sleeping" or view.State == "Downed"
		image.Rotation = if lying then 90 else 0
		image.ImageTransparency = if view.State == "Downed" then 0.25 else 0
		image.ImageColor3 = if view.State == "Downed" then Color3.fromRGB(255, 170, 170) else Color3.new(1, 1, 1)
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

-- The villager under the cursor. The drawings stand about 1.7 tiles tall with their feet
-- on the tile, so the hit box covers the whole body, not just the tile. At far zoom the
-- box never gets smaller than MIN_HIT_PX on screen so villagers stay clickable.
local MIN_HIT_PX = 14
function PixelMapRenderer.colonistAt(screenPos: Vector2): string?
	local wx, wy = PixelMapRenderer.screenToWorld(screenPos)
	local minTiles = MIN_HIT_PX / PixelMapRenderer.tilePx()
	local halfW = math.max(0.55, minTiles)
	local best: string? = nil
	local bestDist = math.huge
	for id, s in sprites do
		local cx = s.X + 0.5
		local top, bottom = s.Y - 0.75, s.Y + 1
		if bottom - top < minTiles * 2 then
			local mid = (top + bottom) / 2
			top, bottom = mid - minTiles, mid + minTiles
		end
		if math.abs(wx - cx) <= halfW and wy >= top and wy <= bottom then
			-- several overlap: take the one whose body centre is closest
			local d = (wx - cx) ^ 2 + (wy - (s.Y + 0.1)) ^ 2
			if d < bestDist then
				best, bestDist = id, d
			end
		end
	end
	return best
end

-- Wolves --------------------------------------------------------------------------------

type WolfSprite = { Root: ImageLabel, Eyes: Frame, FromX: number, FromY: number, ToX: number, ToY: number, X: number, Y: number, T0: number, Left: boolean, State: string }
local wolfSprites: { [string]: WolfSprite } = {}

syncWolves = function()
	local now = os.clock()
	local seen: { [string]: boolean } = {}
	for _, w in State.Wolves do
		seen[w.Id] = true
		local ws = wolfSprites[w.Id]
		if not ws then
			local img = Instance.new("ImageLabel")
			img.Name = "Wolf_" .. w.Id
			img.BackgroundTransparency = 1
			img.AnchorPoint = Vector2.new(0.5, 1)
			img.ResampleMode = Enum.ResamplerMode.Pixelated
			img.Parent = colonistLayer
			-- eyes stay visible on top of the night darkness
			local eyes = Instance.new("Frame")
			eyes.Name = "WolfEyes"
			eyes.AnchorPoint = Vector2.new(0.5, 0.5)
			eyes.Size = UDim2.fromScale(2 / ART / N, 1 / ART / N)
			eyes.BackgroundColor3 = Color3.fromRGB(255, 214, 90)
			eyes.BorderSizePixel = 0
			eyes.ZIndex = 20
			eyes.Parent = world
			ws = { Root = img, Eyes = eyes, FromX = w.X, FromY = w.Y, ToX = w.X, ToY = w.Y, X = w.X, Y = w.Y, T0 = now, Left = false, State = w.State }
			wolfSprites[w.Id] = ws
		end
		local wsr = ws :: WolfSprite
		wsr.FromX, wsr.FromY = wsr.X, wsr.Y
		wsr.ToX, wsr.ToY = w.X, w.Y
		wsr.T0 = now
		wsr.State = w.State
	end
	for id, ws in wolfSprites do
		if not seen[id] then
			ws.Root:Destroy()
			ws.Eyes:Destroy()
			wolfSprites[id] = nil
		end
	end
end

local function updateWolves(night: number)
	for _, ws in wolfSprites do
		local a = math.clamp((os.clock() - ws.T0) / (TICK * 1.25), 0, 1)
		local x = ws.FromX + (ws.ToX - ws.FromX) * a
		local y = ws.FromY + (ws.ToY - ws.FromY) * a
		local dx = x - ws.X
		local moving = math.abs(dx) + math.abs(y - ws.Y) > 0.001
		if math.abs(dx) > 0.001 then
			ws.Left = dx < 0
		end
		ws.X, ws.Y = x, y
		-- Bite: lunge. Hunting or fleeing on the move: run. Leaving: walk. Standing: growl.
		local anim = if ws.State == "Bite" then "lunge"
			elseif not moving then "idle"
			elseif ws.State == "Leave" then "walk"
			else "run"
		local frame = math.floor(os.clock() / GameArt.wolfDelay(anim))
		local key = anim .. (frame % 6) .. (if ws.Left then "L" else "R")
		if ws.Root:GetAttribute("Pose") ~= key then
			ws.Root:SetAttribute("Pose", key)
			-- the sheets face right; mirror when heading left
			local sprite = GameArt.wolfFrame(anim, frame, ws.Left)
			if sprite then
				ws.Root.Size = UDim2.fromScale(sprite.W / ART / N, sprite.H / ART / N)
				UserArt.apply(ws.Root, sprite)
			end
		end
		ws.Root.Position = UDim2.fromScale((x + 0.5) / N, (y + 0.95) / N)
		ws.Root.ZIndex = 10 + math.floor(y * 4)
		-- eye glow sits on the head: about 0.6 tile ahead of centre, 0.66 tile above the paws
		local eyeX = x + 0.5 + (if ws.Left then -0.6 else 0.6)
		ws.Eyes.Position = UDim2.fromScale(eyeX / N, (y + 0.95 - 21 / ART) / N)
		ws.Eyes.BackgroundTransparency = 1 - night
	end
end

-- Wild animals ---------------------------------------------------------------------------
-- Cows, sheep and deer from AnimalService, drawn like wolves with the 32 px sheets.

type AnimalSprite = { Root: ImageLabel, Kind: string, FromX: number, FromY: number, ToX: number, ToY: number, X: number, Y: number, T0: number, Left: boolean, State: string }
local animalSprites: { [string]: AnimalSprite } = {}

-- server state -> animation, with fallbacks for kinds that lack one (sheep can't lie down)
local ANIMAL_ANIM: { [string]: { string } } = {
	Idle = { "idle" },
	Graze = { "graze", "idle" },
	Rest = { "rest", "graze", "idle" },
	Walk = { "walk" },
	Run = { "run" },
	Alert = { "alert", "idle" },
}

syncAnimals = function()
	local now = os.clock()
	local seen: { [string]: boolean } = {}
	for _, a in State.Animals do
		seen[a.Id] = true
		local s = animalSprites[a.Id]
		if not s then
			local img = Instance.new("ImageLabel")
			img.Name = "Animal_" .. a.Kind .. "_" .. a.Id
			img.BackgroundTransparency = 1
			img.AnchorPoint = Vector2.new(0.5, 1)
			img.ResampleMode = Enum.ResamplerMode.Pixelated
			img.Parent = colonistLayer
			-- small heart over tamed animals (shown in updateAnimals)
			local heartSprite = GameArt.prop("tamed_heart", false)
			if heartSprite then
				local heart = Instance.new("ImageLabel")
				heart.Name = "TamedHeart"
				heart.BackgroundTransparency = 1
				heart.AnchorPoint = Vector2.new(0.5, 1)
				heart.Position = UDim2.fromScale(0.5, -0.05)
				heart.Size = UDim2.fromOffset(0, 0)
				heart.Visible = false
				heart.Parent = img
				UserArt.apply(heart, heartSprite)
			end
			s = { Root = img, Kind = a.Kind, FromX = a.X, FromY = a.Y, ToX = a.X, ToY = a.Y, X = a.X, Y = a.Y, T0 = now, Left = false, State = a.State }
			animalSprites[a.Id] = s
		end
		local sr = s :: AnimalSprite
		sr.FromX, sr.FromY = sr.X, sr.Y
		sr.ToX, sr.ToY = a.X, a.Y
		sr.T0 = now
		sr.State = a.State
		local heart = sr.Root:FindFirstChild("TamedHeart") :: ImageLabel?
		if heart then
			heart.Visible = a.Tamed == true
		end
	end
	for id, s in animalSprites do
		if not seen[id] then
			s.Root:Destroy()
			animalSprites[id] = nil
		end
	end
end

local function updateAnimals()
	for _, s in animalSprites do
		local t = math.clamp((os.clock() - s.T0) / (TICK * 1.25), 0, 1)
		local x = s.FromX + (s.ToX - s.FromX) * t
		local y = s.FromY + (s.ToY - s.FromY) * t
		local dx = x - s.X
		if math.abs(dx) > 0.001 then
			s.Left = dx < 0
		end
		s.X, s.Y = x, y
		local anim = "idle"
		for _, option in ANIMAL_ANIM[s.State] or { "idle" } do
			if GameArt.creatureFrame(s.Kind, option, 0, false) then
				anim = option
				break
			end
		end
		local frame = math.floor(os.clock() / GameArt.creatureDelay(s.Kind, anim))
		local key = anim .. (frame % 6) .. (if s.Left then "L" else "R")
		if s.Root:GetAttribute("Pose") ~= key then
			s.Root:SetAttribute("Pose", key)
			-- the sheets face right; mirror when heading left
			local sprite = GameArt.creatureFrame(s.Kind, anim, frame, s.Left)
			if sprite then
				s.Root.Size = UDim2.fromScale(sprite.W / ART / N, sprite.H / ART / N)
				UserArt.apply(s.Root, sprite)
				local heart = s.Root:FindFirstChild("TamedHeart") :: ImageLabel?
				if heart then
					-- the heart is 10x9 art pixels, sized relative to the animal sprite
					heart.Size = UDim2.fromScale(10 / sprite.W, 9 / sprite.H)
				end
			end
		end
		s.Root.Position = UDim2.fromScale((x + 0.5) / N, (y + 0.95) / N)
		s.Root.ZIndex = 10 + math.floor(y * 4)
	end
end

-- The wolf or wild animal under a screen position: ("wolf" | "animal", id), or nil.
function PixelMapRenderer.creatureAt(screenPos: Vector2): (string?, string?)
	local wx, wy = PixelMapRenderer.screenToWorld(screenPos)
	local best, bestKind, bestDist = nil, nil, math.huge
	local function check(kind: string, id: string, x: number, y: number)
		local cx, cy = x + 0.5, y + 0.6
		if math.abs(wx - cx) <= 0.9 and wy >= y - 0.4 and wy <= y + 1.1 then
			local d = (wx - cx) ^ 2 + (wy - cy) ^ 2
			if d < bestDist then
				best, bestKind, bestDist = id, kind, d
			end
		end
	end
	for id, ws in wolfSprites do
		check("wolf", id, ws.X, ws.Y)
	end
	for id, s in animalSprites do
		check("animal", id, s.X, s.Y)
	end
	return bestKind, best
end

-- Props ---------------------------------------------------------------------------------
-- Trees, rocks, bushes and grass decoration drawn with the 32 px art as ImageLabels in the
-- colonist layer, so they sort by y with villagers and wolves. Only tiles near the screen
-- get a label (docs/superpowers/specs/2026-12-02-hybrid-renderer-design.md).

type PropLabel = { Label: ImageLabel, Shadow: Frame?, Key: string }
local props: { [number]: PropLabel } = {}
local propDirty: { [number]: boolean } = {}
local propRect = { X0 = 0, Y0 = 0, X1 = -1, Y1 = -1 }
local PROP_MARGIN = 3 -- tiles beyond the screen edge that keep their labels

local function wantedProp(index: number): (string?, boolean, boolean)
	local x, y = GridMath.fromIndex(index)
	local crop = State.Crops[index]
	if crop and crop.Kind then
		return "crop:" .. crop.Kind .. ":" .. crop.Stage, false, false
	end
	local building = State.BuildingAt[index]
	if building then
		local meta = building.Metadata
		local art = GameArt.BuildingProps[building.Type]
		if art and not (meta ~= nil and meta.Blueprint == true) then
			return art, false, false
		end
	end
	local code = State.Resources[index]
	local plain = code == GameConfig.Empty and State.Terrain[index] == "G" and State.BuildingAt[index] == nil
		and State.Ground[index] == nil and State.Zones[index] == GameConfig.Empty
	local name, mirrored = GameArt.propFor(x, y, code, plain)
	return name, mirrored, GameArt.ResourceCodes[code] == true
end

local function dropProp(index: number)
	local p = props[index]
	if p then
		p.Label:Destroy()
		if p.Shadow then
			p.Shadow:Destroy()
		end
		props[index] = nil
	end
end

local function placeProp(index: number)
	local name, mirrored, isResource = wantedProp(index)
	local key = if name then name .. (if mirrored then "|m" else "") else ""
	local current = props[index]
	if current and current.Key == key then
		return
	end
	dropProp(index)
	if not name then
		return
	end
	local tint = false
	local sprite
	local cropKind, cropStage = string.match(name, "^crop:(%a+):(%d+)$")
	if cropKind and cropStage then
		sprite, tint = GameArt.cropFor(cropKind, tonumber(cropStage) :: number)
	else
		sprite = GameArt.prop(name, mirrored)
	end
	if not sprite then
		return
	end
	local x, y = GridMath.fromIndex(index)
	local label = Instance.new("ImageLabel")
	label.Name = "Prop_" .. name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Size = UDim2.fromScale(sprite.W / ART / N, sprite.H / ART / N)
	label.Position = UDim2.fromScale((x + 0.5) / N, (y + 0.97) / N)
	-- just in front of anyone standing on this tile's row, behind the row below
	label.ZIndex = 10 + math.floor(y * 4) + 2
	label.Parent = colonistLayer
	if tint then
		label.ImageColor3 = Color3.fromRGB(255, 214, 110) -- ripe wheat placeholder: golden stage 3
	end
	if not UserArt.apply(label, sprite) then
		label:Destroy()
		return
	end
	local shadow: Frame? = nil
	if isResource then
		-- soft ground shadow so trees and rocks sit on the grass
		local f = Instance.new("Frame")
		f.Name = "PropShadow"
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale((x + 0.5) / N, (y + 0.9) / N)
		f.Size = UDim2.fromScale(math.min(1.3, sprite.W / ART * 0.8) / N, 0.32 / N)
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.BackgroundTransparency = 0.7
		f.BorderSizePixel = 0
		f.ZIndex = 10 + math.floor(y * 4) + 1
		f.Parent = colonistLayer
		UITheme.corner(f, 999)
		shadow = f
	end
	props[index] = { Label = label, Shadow = shadow, Key = key }
end

local function syncProps()
	local size = viewport.AbsoluteSize
	local px = ZOOMS[zoomIndex]
	local halfW, halfH = size.X / 2 / px, size.Y / 2 / px
	local x0 = math.max(0, math.floor(camX - halfW) - PROP_MARGIN)
	local x1 = math.min(N - 1, math.ceil(camX + halfW) + PROP_MARGIN)
	-- tall trees reach up from the rows below the screen
	local y0 = math.max(0, math.floor(camY - halfH) - PROP_MARGIN)
	local y1 = math.min(N - 1, math.ceil(camY + halfH) + PROP_MARGIN + 2)
	local r = propRect
	if x0 ~= r.X0 or y0 ~= r.Y0 or x1 ~= r.X1 or y1 ~= r.Y1 then
		r.X0, r.Y0, r.X1, r.Y1 = x0, y0, x1, y1
		for index in props do
			local x, y = GridMath.fromIndex(index)
			if x < x0 or x > x1 or y < y0 or y > y1 then
				dropProp(index)
			end
		end
		for y = y0, y1 do
			for x = x0, x1 do
				placeProp(GridMath.toIndex(x, y))
			end
		end
		table.clear(propDirty)
		return
	end
	for index in propDirty do
		propDirty[index] = nil
		local x, y = GridMath.fromIndex(index)
		if x >= x0 and x <= x1 and y >= y0 and y <= y1 then
			placeProp(index)
		end
	end
end

-- Setup -------------------------------------------------------------------------------

-- Night and sun ---------------------------------------------------------------------------
-- Day: a warm sun glow from the top-left of the screen, fading out at night.
-- Night: a low-res light map over the island (LIGHT_RES cells per tile): deep blue that
-- keeps some of the ground's colour, opened up around every fire in stepped, dithered
-- rings that warm toward the flame and flicker a little. The sea around the island gets
-- plain blue frames. Without EditableImage it falls back to a dark frame with soft rings.
-- Previewed and approved as art/preview/codixel/map/ (2026-12-02).

local LIGHT_RES = 3
local LIGHT_RADIUS = 6.5 -- tiles of firelight at full night
local NIGHT_COLOR = { 16, 22, 58 }
local FIRE_COLOR = { 255, 170, 80 }
local CORE_COLOR = { 255, 236, 170 }
local NIGHT_ALPHA = 0.62
local LIGHT_BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

local darkness: Frame? = nil
local lightImage: any = nil
local lightLabel: ImageLabel? = nil
local seaFrames: { Frame } = {}
local sunWarm: Frame? = nil
local sunCool: Frame? = nil
local lightBuf: buffer? = nil
local lightTimer = 0
local lastNight = -1
local glows: { [string]: { Frame } } = {}
local GLOW_RINGS = { { 5.5, 0.82 }, { 4, 0.72 }, { 2.5, 0.6 } } -- radius in tiles, opacity at full night
local glowCheck = 0

local function nightAmount(): number
	local dn = GameConfig.DayNight
	local t = (State.Clock + (os.clock() - State.ClockAt) / dn.DayLength) % 1
	local dusk = dn.NightStart
	if t < 0.04 then
		return 1 - t / 0.04 -- dawn
	elseif t < dusk - 0.06 then
		return 0
	elseif t < dusk + 0.02 then
		return (t - (dusk - 0.06)) / 0.08 -- dusk
	end
	return 1
end

local function refreshGlows()
	local seen: { [string]: boolean } = {}
	for id, b in State.Buildings do
		local isBlueprint = b.Metadata ~= nil and b.Metadata.Blueprint == true
		if GameConfig.DayNight.HeatSources[b.Type] and not isBlueprint then
			seen[id] = true
			if not glows[id] then
				local rings = {}
				for i, ring in GLOW_RINGS do
					local f = Instance.new("Frame")
					f.Name = "Glow"
					f.AnchorPoint = Vector2.new(0.5, 0.5)
					f.Position = UDim2.fromScale((b.GridX + 0.5) / N, (b.GridY + 0.5) / N)
					f.Size = UDim2.fromScale(ring[1] * 2 / N, ring[1] * 2 / N)
					f.BackgroundColor3 = Color3.fromRGB(255, 170, 70)
					f.BackgroundTransparency = 1
					f.BorderSizePixel = 0
					f.ZIndex = 16 + i
					f.Parent = world
					UITheme.corner(f, 999)
					rings[i] = f
				end
				glows[id] = rings
			end
		end
	end
	for id, rings in glows do
		if not seen[id] then
			for _, f in rings do
				f:Destroy()
			end
			glows[id] = nil
		end
	end
end

-- Fills the light map for the given night amount. `full` repaints every cell (dusk and
-- dawn move the darkness); otherwise only the boxes around fires are redone (flicker).
local lastFireBoxes: { { number } } = {}
local function paintLight(night: number, full: boolean)
	local img = lightImage
	local buf = lightBuf
	if not img or not buf then
		return
	end
	local fires = {}
	for _, b in State.Buildings do
		local isBlueprint = b.Metadata ~= nil and b.Metadata.Blueprint == true
		if GameConfig.DayNight.HeatSources[b.Type] and not isBlueprint then
			table.insert(fires, { b.GridX + 0.5, b.GridY + 0.5 })
		end
	end
	local size = N * LIGHT_RES
	local t = os.clock()
	local radius = LIGHT_RADIUS * (1 + 0.025 * math.sin(t * 9) + 0.015 * math.sin(t * 23))
	local baseA = NIGHT_ALPHA * night
	-- cell boxes to repaint: the whole map, or each fire's box plus last paint's boxes
	-- (so a fire that went out gets dark again)
	local boxes: { { number } } = {}
	local reach = math.ceil((radius + 0.3) * LIGHT_RES)
	for _, f in fires do
		local fx, fy = math.floor(f[1] * LIGHT_RES), math.floor(f[2] * LIGHT_RES)
		table.insert(boxes, { math.max(0, fx - reach), math.max(0, fy - reach), math.min(size - 1, fx + reach), math.min(size - 1, fy + reach) })
	end
	local todo = if full then { { 0, 0, size - 1, size - 1 } } else table.clone(boxes)
	if not full then
		for _, bx in lastFireBoxes do
			table.insert(todo, bx)
		end
	end
	lastFireBoxes = boxes
	for _, box in todo do
		for cy = box[2], box[4] do
			local wy = (cy + 0.5) / LIGHT_RES
			for cx = box[1], box[3] do
				local wx = (cx + 0.5) / LIGHT_RES
				local lit = 0
				for _, f in fires do
					local dx, dy = wx - f[1], wy - f[2]
					if math.abs(dx) < radius and math.abs(dy) < radius then
						local wobble = radius + math.sin(math.atan2(dy, dx) * 5) * 0.25
						local l = math.max(0, 1 - math.sqrt(dx * dx + dy * dy) / wobble)
						lit = math.max(lit, l * l * (3 - 2 * l))
					end
				end
				-- five light steps with a dither strip between them
				local s = lit * 5
				local i = math.floor(s)
				local fr = s - i
				if fr > 0.75 and (LIGHT_BAYER[(cy % 4) * 4 + (cx % 4) + 1] + 0.5) / 16 < (fr - 0.75) / 0.25 then
					i += 1
				end
				local step = math.min(1, i / 5)
				local r, g, b, a
				if step <= 0 then
					r, g, b, a = NIGHT_COLOR[1], NIGHT_COLOR[2], NIGHT_COLOR[3], baseA
				else
					local k = math.min(1, step * 1.3)
					local core = math.max(0, step - 0.7) / 0.3
					r = NIGHT_COLOR[1] + (FIRE_COLOR[1] - NIGHT_COLOR[1]) * k + (CORE_COLOR[1] - FIRE_COLOR[1]) * core
					g = NIGHT_COLOR[2] + (FIRE_COLOR[2] - NIGHT_COLOR[2]) * k + (CORE_COLOR[2] - FIRE_COLOR[2]) * core
					b = NIGHT_COLOR[3] + (FIRE_COLOR[3] - NIGHT_COLOR[3]) * k + (CORE_COLOR[3] - FIRE_COLOR[3]) * core
					a = baseA * (1 - k) + 0.2 * night * k
				end
				local o = (cy * size + cx) * 4
				buffer.writeu8(buf, o, math.clamp(math.floor(r), 0, 255))
				buffer.writeu8(buf, o + 1, math.clamp(math.floor(g), 0, 255))
				buffer.writeu8(buf, o + 2, math.clamp(math.floor(b), 0, 255))
				buffer.writeu8(buf, o + 3, math.clamp(math.floor(a * 255), 0, 255))
			end
		end
	end
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), buf)
end

local function updateNight(dt: number)
	local night = nightAmount()
	-- warm sun glow by day, gone at night
	if sunWarm then
		sunWarm.BackgroundTransparency = night
	end
	if sunCool then
		sunCool.BackgroundTransparency = night
	end
	if lightImage then
		for _, f in seaFrames do
			f.BackgroundTransparency = 1 - NIGHT_ALPHA * night
		end
		local label = lightLabel :: ImageLabel
		if night <= 0.001 then
			label.Visible = false
			lastNight = 0
			return
		end
		label.Visible = true
		-- repaint about 6 times a second (fire flicker), or at once when the dusk level moves
		lightTimer -= dt
		if math.abs(night - lastNight) > 0.02 then
			lightTimer = 1 / 6
			lastNight = night
			paintLight(night, true)
		elseif lightTimer <= 0 then
			lightTimer = 1 / 6
			paintLight(lastNight, false)
		end
		return
	end
	local d = darkness
	if not d then
		return
	end
	glowCheck -= dt
	if glowCheck <= 0 then
		glowCheck = 1
		refreshGlows()
	end
	d.BackgroundTransparency = 1 - 0.58 * night
	-- the fire flickers a little
	local flicker = 0.03 * math.sin(os.clock() * 9) + 0.02 * math.sin(os.clock() * 23)
	for _, rings in glows do
		for i, f in rings do
			local opacity = (1 - GLOW_RINGS[i][2]) * night
			f.BackgroundTransparency = math.clamp(1 - opacity - flicker * night, 0, 1)
		end
	end
end

local function onRender(dt: number)
	updateNight(dt)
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
	syncProps()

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
	updateWolves(nightAmount())
	updateAnimals()
end

function PixelMapRenderer.init(parent: Instance)
	gui = UITheme.screenGui("IslandMap", 0)
	gui.Parent = parent

	viewport = Instance.new("Frame")
	viewport.Name = "Viewport"
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundColor3 = Color3.fromRGB(44, 92, 176) -- open sea around the island
	viewport.BorderSizePixel = 0
	viewport.ClipsDescendants = true
	viewport.Parent = gui

	world = Instance.new("Frame")
	world.Name = "World"
	world.BackgroundTransparency = 1
	world.Parent = viewport

	local images: { any } = {}
	for cy = 0, CHUNKS - 1 do
		for cx = 0, CHUNKS - 1 do
			local w = math.min(CHUNK, N - cx * CHUNK)
			local h = math.min(CHUNK, N - cy * CHUNK)
			local img = tryCreateEditable(Vector2.new(w * T, h * T))
			if not img then
				images = {}
				break
			end
			images[cy * CHUNKS + cx + 1] = img
		end
		if #images == 0 then
			break
		end
	end
	if #images == CHUNKS * CHUNKS then
		chunkImages = images
		for cy = 0, CHUNKS - 1 do
			for cx = 0, CHUNKS - 1 do
				local w = math.min(CHUNK, N - cx * CHUNK)
				local h = math.min(CHUNK, N - cy * CHUNK)
				local map = imageLabelFor(images[cy * CHUNKS + cx + 1], world)
				map.Name = string.format("Map_%d_%d", cx, cy)
				map.Position = UDim2.fromScale(cx * CHUNK / N, cy * CHUNK / N)
				map.Size = UDim2.fromScale(w / N, h / N)
				map.ZIndex = 1
			end
		end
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

	-- sun glow: screen-space, above the map and below the HUD guis
	local warm = Instance.new("Frame")
	warm.Name = "SunGlow"
	warm.Size = UDim2.fromScale(1, 1)
	warm.BackgroundColor3 = Color3.fromRGB(255, 226, 150)
	warm.BorderSizePixel = 0
	warm.ZIndex = 2
	warm.Active = false
	local warmGrad = Instance.new("UIGradient")
	warmGrad.Rotation = 35
	warmGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.66),
		NumberSequenceKeypoint.new(0.45, 0.94),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	warmGrad.Parent = warm
	warm.Parent = viewport
	sunWarm = warm
	local cool = Instance.new("Frame")
	cool.Name = "SunFalloff"
	cool.Size = UDim2.fromScale(1, 1)
	cool.BackgroundColor3 = Color3.fromRGB(34, 30, 64)
	cool.BorderSizePixel = 0
	cool.ZIndex = 2
	cool.Active = false
	local coolGrad = Instance.new("UIGradient")
	coolGrad.Rotation = 35
	coolGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 0.84),
	})
	coolGrad.Parent = cool
	cool.Parent = viewport
	sunCool = cool

	-- night light map over the island, plain blue frames over the sea around it
	local lightSize = N * LIGHT_RES
	local limg = tryCreateEditable(Vector2.new(lightSize, lightSize))
	if limg then
		lightImage = limg
		lightBuf = buffer.create(lightSize * lightSize * 4)
		local label = imageLabelFor(limg, world)
		label.Name = "NightLight"
		label.Size = UDim2.fromScale(1, 1)
		label.ZIndex = 15
		label.Visible = false
		lightLabel = label
		-- top, bottom, left, right of the island, each reaching 1.5 islands out
		for _, r in { { -1.5, -1.5, 4, 1.5 }, { -1.5, 1, 4, 1.5 }, { -1.5, 0, 1.5, 1 }, { 1, 0, 1.5, 1 } } do
			local f = Instance.new("Frame")
			f.Name = "NightSea"
			f.Position = UDim2.fromScale(r[1], r[2])
			f.Size = UDim2.fromScale(r[3], r[4])
			f.BackgroundColor3 = Color3.fromRGB(NIGHT_COLOR[1], NIGHT_COLOR[2], NIGHT_COLOR[3])
			f.BackgroundTransparency = 1
			f.BorderSizePixel = 0
			f.ZIndex = 15
			f.Parent = world
			table.insert(seaFrames, f)
		end
	end

	-- fallback night layer (no EditableImage): covers the island and the sea around it
	local dark = Instance.new("Frame")
	dark.Name = "Night"
	dark.AnchorPoint = Vector2.new(0.5, 0.5)
	dark.Position = UDim2.fromScale(0.5, 0.5)
	dark.Size = UDim2.fromScale(4, 4)
	dark.BackgroundColor3 = Color3.fromRGB(14, 18, 52)
	dark.BackgroundTransparency = 1
	dark.BorderSizePixel = 0
	dark.ZIndex = 15
	dark.Parent = world
	darkness = dark

	-- start centred on the clan
	local first = State.ColonistOrder[1]
	if first then
		local v = State.Colonists[first]
		PixelMapRenderer.centerOn(v.X, v.Y)
	end
	applyCamera()

	paintAll()

	State.TilesChanged:Connect(function(indices: { number })
		for _, index in indices do
			markDirty(index)
			propDirty[index] = true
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
