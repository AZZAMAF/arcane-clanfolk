--!strict
-- Loading screen: a small animated pixel-art night scene (stars, moon, pine forest,
-- a flickering campfire and a villager walking past) drawn into one EditableImage,
-- with the title, a wooden progress bar and rotating tips on top.
-- Main.client shows it first; PixelMapRenderer reports painting progress; Main
-- fades it out once the HUD is up.

local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(script.Parent.UITheme)
local UserArt = require(script.Parent.UserArt)

local LoadingScreen = {}

local W, H = 192, 108 -- scene pixels, scaled up to fill the screen
local GROUND = 84 -- first ground row
local FIRE_X, FIRE_Y = 104, 90 -- base of the flames

local TIPS = {
	"Drag a box with the axe tool to mark trees for chopping.",
	"Nights are cold. Villagers warm up next to the campfire.",
	"Hungry villagers eat from the stockpile. Keep berries coming.",
	"Press P for the Clan panel, I for Research, C to craft.",
	"Click a villager and press Play to walk around yourself.",
	"Build a Research Table and pick a topic to unlock new tools.",
}

local gui: ScreenGui? = nil
local barFill: Frame? = nil
local statusLabel: TextLabel? = nil
local tipLabel: TextLabel? = nil
local renderConn: RBXScriptConnection? = nil

-- Pixel helpers ---------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): { number }
	return { r, g, b }
end

local function setPx(buf: buffer, x: number, y: number, c: { number })
	if x < 0 or y < 0 or x >= W or y >= H then
		return
	end
	local o = (y * W + x) * 4
	buffer.writeu8(buf, o, c[1])
	buffer.writeu8(buf, o + 1, c[2])
	buffer.writeu8(buf, o + 2, c[3])
	buffer.writeu8(buf, o + 3, 255)
end

local function hash(x: number, y: number): number
	local n = math.sin(x * 127.1 + y * 311.7) * 43758.5453
	return n - math.floor(n)
end

local function checker(x: number, y: number): boolean
	return (x + y) % 2 == 0
end

-- Static background -----------------------------------------------------------------

-- night sky ramp, top to horizon (hue shifts from deep blue to dusky violet)
local SKY = { rgb(14, 16, 38), rgb(20, 24, 54), rgb(30, 32, 70), rgb(46, 40, 84), rgb(66, 50, 92) }
local FAR_HILL = rgb(30, 38, 62)
local FAR_PINE = rgb(22, 34, 48)
local NEAR_PINE = rgb(12, 24, 30)
local GROUND_COLS = { rgb(20, 34, 30), rgb(28, 46, 34), rgb(46, 58, 36), rgb(78, 66, 40) } -- dark .. firelit
local MOON = { rgb(232, 226, 196), rgb(196, 190, 170), rgb(150, 146, 140) }

local function pine(buf: buffer, cx: number, baseY: number, height: number, col: { number })
	local width = height * 0.42
	for y = 0, height - 1 do
		-- three stacked tiers give the jagged pine outline
		local t = y / height
		local tier = (t * 3) % 1
		local half = math.floor(width * (0.25 + 0.75 * t) * (0.55 + 0.45 * tier) + 0.5)
		for x = -half, half do
			setPx(buf, cx + x, baseY - height + y, col)
		end
	end
	setPx(buf, cx, baseY, col)
end

local function drawBackground(): buffer
	local buf = buffer.create(W * H * 4)
	-- sky bands with a dithered strip where two bands meet
	local bandH = GROUND / #SKY
	for y = 0, GROUND - 1 do
		local f = y / bandH
		local i = math.floor(f)
		local frac = f - i
		for x = 0, W - 1 do
			local k = i
			if frac > 0.8 and i < #SKY - 1 and checker(x, y) then
				k = i + 1
			end
			setPx(buf, x, y, SKY[math.min(k, #SKY - 1) + 1])
		end
	end
	-- moon with a soft dark limb
	local mx, my, mr = 156, 18, 7
	for y = -mr, mr do
		for x = -mr, mr do
			if math.sqrt(x * x + y * y) <= mr then
				local shade = if x + y > mr * 0.6 then 3 elseif x + y > 0 then 2 else 1
				setPx(buf, mx + x, my + y, MOON[shade])
			end
		end
	end
	setPx(buf, mx - 2, my - 1, MOON[2])
	setPx(buf, mx + 1, my + 2, MOON[2])
	setPx(buf, mx - 3, my + 3, MOON[2])
	-- far hills
	for x = 0, W - 1 do
		local top = math.floor(62 + math.sin(x * 0.045) * 4 + math.sin(x * 0.11 + 1.3) * 2)
		for y = top, GROUND - 1 do
			setPx(buf, x, y, FAR_HILL)
		end
	end
	-- far pine line
	for i = 0, 30 do
		local cx = i * 7 + math.floor(hash(i, 3) * 5)
		pine(buf, cx, 76, 9 + math.floor(hash(i, 9) * 8), FAR_PINE)
	end
	-- ground: darker away from the fire, warmer close to it (flat bands, dithered edges)
	for y = GROUND, H - 1 do
		for x = 0, W - 1 do
			local dx, dy = x - FIRE_X, (y - FIRE_Y) * 2.4
			local d = math.sqrt(dx * dx + dy * dy)
			local v = math.clamp(1 - d / 70, 0, 1) * 3.2
			local k = math.floor(v)
			if v - k > 0.75 and checker(x, y) then
				k += 1
			end
			setPx(buf, x, y, GROUND_COLS[math.min(k, 3) + 1])
		end
	end
	-- near pines framing both sides
	for _, p in { { 6, 98, 46 }, { 22, 100, 36 }, { 182, 99, 48 }, { 166, 101, 34 }, { 38, 96, 26 } } do
		pine(buf, p[1], p[2], p[3], NEAR_PINE)
	end
	-- two tents at the back of the camp
	local tent = { rgb(150, 126, 96), rgb(110, 88, 66), rgb(40, 28, 22) }
	for _, tx in { 74, 132 } do
		for y = 0, 13 do
			local half = math.floor(y * 0.62)
			for x = -half, half do
				local c = if x < 0 then tent[1] else tent[2]
				if math.abs(x) <= 1 and y > 7 then
					c = tent[3]
				end
				setPx(buf, tx + x, 76 + y, c)
			end
		end
	end
	return buf
end

-- Animated layer ----------------------------------------------------------------------

local FLAME = { rgb(120, 34, 24), rgb(214, 80, 34), rgb(246, 156, 48), rgb(255, 228, 140) }
local LOG = rgb(84, 54, 34)
local STONE = rgb(96, 96, 104)
local STAR_BRIGHT = rgb(240, 236, 210)
local STAR_DIM = rgb(150, 150, 190)

local stars: { { number } } = {}
for i = 1, 46 do
	table.insert(stars, { math.floor(hash(i, 1) * W), math.floor(hash(i, 2) * 56), hash(i, 5) * 6.28, 1 + hash(i, 7) * 2 })
end

local embers: { { number } } = {}

local function drawFire(buf: buffer, t: number)
	-- stones and crossed logs
	for x = -5, 5 do
		setPx(buf, FIRE_X + x, FIRE_Y + 1, if math.abs(x) >= 4 then STONE else LOG)
	end
	for x = -3, 3 do
		setPx(buf, FIRE_X + x, FIRE_Y, LOG)
	end
	-- flame: shape (wide base, narrow top) plus moving noise, cut into flat colour bands
	for y = 0, 13 do
		for x = -5, 5 do
			local h = y / 13
			local width = (1 - h) ^ 0.8 * 4.6
			local sway = math.sin(t * 5 + h * 3) * h * 1.6
			local dist = math.abs(x - sway) / math.max(width, 0.01)
			local n = hash(x * 3 + math.floor(t * 10), y + math.floor(t * 14))
			local v = (1 - dist) * (1 - h * 0.85) + (n - 0.5) * 0.35 * (0.3 + h)
			if v > 0.12 then
				local k = if v > 0.62 then 4 elseif v > 0.42 then 3 elseif v > 0.25 then 2 else 1
				setPx(buf, FIRE_X + x, FIRE_Y - 1 - y, FLAME[k])
			end
		end
	end
	-- a few embers rise, drift and fade
	if math.random() < 0.35 then
		table.insert(embers, { FIRE_X + math.random(-2, 2), FIRE_Y - 8, t, math.random() * 2 - 1 })
	end
	for i = #embers, 1, -1 do
		local e = embers[i]
		local age = t - e[3]
		if age > 1.6 then
			table.remove(embers, i)
		else
			local ex = math.floor(e[1] + e[4] * age * 6 + math.sin(age * 6) * 1.2 + 0.5)
			local ey = math.floor(e[2] - age * 16 + 0.5)
			setPx(buf, ex, ey, if age < 0.8 then FLAME[3] else FLAME[2])
		end
	end
end

local function drawSprite(buf: buffer, sprite: UserArt.Sprite, left: number, bottom: number)
	local top = bottom - sprite.H + 1
	for y = 0, sprite.H - 1 do
		for x = 0, sprite.W - 1 do
			local o = (y * sprite.W + x) * 4
			if buffer.readu8(sprite.Buf, o + 3) > 0 then
				local px, py = left + x, top + y
				if px >= 0 and py >= 0 and px < W and py < H then
					buffer.writeu32(buf, (py * W + px) * 4, buffer.readu32(sprite.Buf, o))
				end
			end
		end
	end
end

local function makeLabel(text: string, size: number, parent: Instance, font: Font, color: Color3): TextLabel
	local label = UITheme.label(text, size, parent, font)
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextColor3 = color
	label.TextStrokeColor3 = Color3.fromRGB(30, 16, 10)
	label.TextStrokeTransparency = 0.1
	return label
end

-- Public ------------------------------------------------------------------------------

function LoadingScreen.show(parent: Instance)
	if gui then
		return
	end
	local screen = UITheme.screenGui("LoadingScreen", 100)
	screen.Parent = parent
	gui = screen

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(14, 16, 38)
	root.BorderSizePixel = 0
	root.Parent = screen

	local base = drawBackground()
	local frameBuf = buffer.create(W * H * 4)
	local okImg, img = pcall(function()
		return (AssetService :: any):CreateEditableImage({ Size = Vector2.new(W, H) })
	end)
	if okImg and img then
		local scene = Instance.new("ImageLabel")
		scene.Name = "Scene"
		scene.BackgroundTransparency = 1
		scene.Size = UDim2.fromScale(1, 1)
		scene.ScaleType = Enum.ScaleType.Crop
		scene.ResampleMode = Enum.ResamplerMode.Pixelated
		pcall(function()
			(scene :: any).ImageContent = (Content :: any).fromObject(img)
		end)
		scene.Parent = root

		local t0 = os.clock()
		local lastDraw = -1
		renderConn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - t0
			local step = math.floor(t * 12) -- redraw at 12 fps, the pixel-art frame rate
			if step == lastDraw then
				return
			end
			lastDraw = step
			buffer.copy(frameBuf, 0, base, 0, W * H * 4)
			for _, s in stars do
				local tw = math.sin(t * s[4] + s[3])
				if tw > -0.3 then
					setPx(frameBuf, s[1], s[2], if tw > 0.7 then STAR_BRIGHT else STAR_DIM)
				end
			end
			drawFire(frameBuf, t)
			-- the farmer stands by the fire; the lumberjack walks across the camp and loops
			local farmer = UserArt.character("farmer", false)
			if farmer then
				drawSprite(frameBuf, farmer, FIRE_X - 32, 99)
			end
			local walkX = math.floor((t * 14) % (W + 40)) - 24
			local walker = UserArt.walkFrame("lumberjack", true, step)
			if walker then
				drawSprite(frameBuf, walker, walkX, 104)
			end
			img:WritePixelsBuffer(Vector2.zero, Vector2.new(W, H), frameBuf)
		end)
	end

	local title = makeLabel("ARCANE CLANFOLK", 34, root, UITheme.Font, UITheme.Accent)
	title.AnchorPoint = Vector2.new(0.5, 0)
	title.Position = UDim2.new(0.5, 0, 0.1, 0)
	title.Size = UDim2.new(0.9, 0, 0, 44)
	title.TextScaled = true
	title.TextStrokeTransparency = 0
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 34
	limit.Parent = title
	local sub = makeLabel("a cozy colony on a wild island", 12, root, UITheme.Font, UITheme.Parchment)
	sub.AnchorPoint = Vector2.new(0.5, 0)
	sub.Position = UDim2.new(0.5, 0, 0.1, 54)
	sub.Size = UDim2.new(0.9, 0, 0, 16)

	-- wooden progress bar at the bottom
	local barOuter = Instance.new("Frame")
	barOuter.Name = "Bar"
	barOuter.AnchorPoint = Vector2.new(0.5, 1)
	barOuter.Position = UDim2.new(0.5, 0, 1, -70)
	barOuter.Size = UDim2.new(0.6, 0, 0, 24)
	barOuter.BackgroundColor3 = UITheme.WoodDark
	barOuter.BorderSizePixel = 0
	barOuter.Parent = root
	UITheme.corner(barOuter, 4)
	UITheme.stroke(barOuter, UITheme.WoodLight, 3)
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(520, 24)
	sizeLimit.Parent = barOuter
	local fill = Instance.new("Frame")
	fill.Position = UDim2.fromOffset(3, 3)
	fill.Size = UDim2.new(0, 0, 1, -6)
	fill.BackgroundColor3 = UITheme.Accent
	fill.BorderSizePixel = 0
	fill.Parent = barOuter
	UITheme.corner(fill, 2)
	barFill = fill

	local status = makeLabel("Waking the clan...", 12, root, UITheme.Font, UITheme.Parchment)
	status.AnchorPoint = Vector2.new(0.5, 1)
	status.Position = UDim2.new(0.5, 0, 1, -102)
	status.Size = UDim2.new(0.9, 0, 0, 16)
	statusLabel = status

	local tip = makeLabel("", 18, root, UITheme.BodyFont, UITheme.ParchmentDark)
	tip.AnchorPoint = Vector2.new(0.5, 1)
	tip.Position = UDim2.new(0.5, 0, 1, -32)
	tip.Size = UDim2.new(0.9, 0, 0, 22)
	tipLabel = tip

	task.spawn(function()
		local i = math.random(1, #TIPS)
		while gui == screen do
			local label = tipLabel
			if label then
				label.Text = "Tip: " .. TIPS[i]
			end
			i = i % #TIPS + 1
			task.wait(4)
		end
	end)
end

-- p from 0 to 1; text replaces the status line when given.
function LoadingScreen.setProgress(p: number, text: string?)
	local progress = math.clamp(p, 0, 1)
	local fill = barFill
	if fill then
		fill.Size = UDim2.new(progress, -6 * progress, 1, -6)
	end
	local status = statusLabel
	if status and text then
		status.Text = text
	end
end

function LoadingScreen.finish()
	local screen = gui
	if not screen then
		return
	end
	LoadingScreen.setProgress(1, "Ready!")
	task.wait(0.35)
	local root = screen:FindFirstChild("Root") :: Frame?
	if root then
		local info = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(root, info, { BackgroundTransparency = 1 }):Play()
		for _, d in root:GetDescendants() do
			if d:IsA("ImageLabel") then
				TweenService:Create(d, info, { ImageTransparency = 1 }):Play()
			elseif d:IsA("TextLabel") then
				TweenService:Create(d, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			elseif d:IsA("Frame") then
				TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, info, { Transparency = 1 }):Play()
			end
		end
		task.wait(0.65)
	end
	if renderConn then
		renderConn:Disconnect()
		renderConn = nil
	end
	gui = nil
	barFill, statusLabel, tipLabel = nil, nil, nil
	screen:Destroy()
end

return LoadingScreen
