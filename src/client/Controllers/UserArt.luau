--!strict
-- Decodes the user's own drawings (UserSprites, generated from art/*.png) into RGBA
-- buffers, and turns them into pixel-crisp ImageLabels for the HUD and the map.

local AssetService = game:GetService("AssetService")

local UserSprites = require(script.Parent.UserSprites)

export type Sprite = { W: number, H: number, Buf: buffer, Shadow: { number }? }

local UserArt = {}

local lookup: { [string]: number } = {}
for i = 1, #UserSprites.Alphabet do
	lookup[string.sub(UserSprites.Alphabet, i, i)] = i
end

local function decode(data: UserSprites.SpriteData, mirrored: boolean): Sprite
	local w, h = data.W, data.H
	local buf = buffer.create(w * h * 4)
	for y = 1, h do
		local row = data.Rows[y]
		for x = 1, w do
			local k = lookup[string.sub(row, x, x)]
			if k then
				local c = data.Palette[k]
				local dx = if mirrored then w - x else x - 1
				local o = ((y - 1) * w + dx) * 4
				buffer.writeu8(buf, o, c[1])
				buffer.writeu8(buf, o + 1, c[2])
				buffer.writeu8(buf, o + 2, c[3])
				buffer.writeu8(buf, o + 3, 255)
			end
		end
	end
	return { W = w, H = h, Buf = buf, Shadow = nil }
end

local cache: { [string]: Sprite } = {}

local function get(group: { [string]: UserSprites.SpriteData }, prefix: string, name: string, mirrored: boolean): Sprite?
	local key = prefix .. name .. (if mirrored then "|m" else "")
	local s = cache[key]
	if s then
		return s
	end
	local data = group[name]
	if not data then
		return nil
	end
	s = decode(data, mirrored)
	cache[key] = s
	return s
end

-- Character art: "lumberjack", "miner", "farmer", "pyromancer", "cryomancer",
-- "geomancer", "biomancer", plus farmer poses "farmer_hoe" / "_sow" / "_water" / "_harvest".
function UserArt.character(name: string, mirrored: boolean?): Sprite?
	return get(UserSprites.Characters, "c:", name, mirrored == true)
end

-- Full-size item icon (inventory, HUD).
function UserArt.icon(name: string): Sprite?
	return get(UserSprites.Icons, "i:", name, false)
end

-- Item icon shrunk to fit inside one 16px map tile (items lying on the ground, piles).
function UserArt.groundIcon(name: string): Sprite?
	return get(UserSprites.GroundIcons, "g:", name, false)
end

-- Walk cycle ------------------------------------------------------------------------
-- 8 frames built from the single front drawing (same method as tools/walk_preview.js):
-- contact, down, pass, up for each leg. The body bobs 1px, the swinging leg lifts up
-- to 2px, the upper body sways 1px over the planted leg and the head lags one frame.
-- Frames are 2px wider and 2px taller than the drawing; feet stay on the bottom row.
UserArt.WalkFrames = 8
local WALK_BODY = { 0, 1, 0, -1, 0, 1, 0, -1 }
local WALK_LIFT = { 0, 0, 1, 2 }

local function buildWalk(base: Sprite, frame: number): Sprite
	local w, h = base.W, base.H
	local ow, oh = w + 2, h + 2
	local out = buffer.create(ow * oh * 4)
	local src = base.Buf
	local legTop = h - 5
	local headBottom = math.floor(h * 0.44)
	-- split the legs where the opaque leg pixels are centred
	local sum, count = 0, 0
	for y = legTop, h - 1 do
		for x = 0, w - 1 do
			if buffer.readu8(src, (y * w + x) * 4 + 3) > 0 then
				sum += x
				count += 1
			end
		end
	end
	local split = if count > 0 then math.floor(sum / count + 0.5) else w // 2

	local i = frame % 8 -- 0-based
	local bodyDy = WALK_BODY[i + 1]
	local headDy = WALK_BODY[(i + 7) % 8 + 1]
	local half = if i < 4 then 0 else 1 -- 0: right leg swings, 1: left leg swings
	local phase = i % 4
	local lift = WALK_LIFT[phase + 1]
	local sway = if phase >= 2 then (if half == 0 then -1 else 1) else 0
	local liftL = if half == 1 then lift else 0
	local liftR = if half == 0 then lift else 0

	local function solid(x: number, y: number): boolean
		return buffer.readu8(src, (y * w + x) * 4 + 3) > 0
	end
	local function outSolid(x: number, y: number): boolean
		return buffer.readu8(out, (y * ow + x) * 4 + 3) > 0
	end
	local function put(sx: number, sy: number, dx: number, dy: number)
		local x, y = dx + 1, dy + 2
		if x < 0 or y < 0 or x >= ow or y >= oh then
			return
		end
		buffer.writeu32(out, (y * ow + x) * 4, buffer.readu32(src, (sy * w + sx) * 4))
	end

	for y = legTop, h - 1 do
		for x = 0, w - 1 do
			if solid(x, y) then
				put(x, y, x, y - (if x < split then liftL else liftR))
			end
		end
	end
	for y = 0, legTop - 1 do
		local dy = if y < headBottom then headDy else bodyDy
		for x = 0, w - 1 do
			if solid(x, y) then
				put(x, y, x + sway, y + dy)
			end
		end
	end
	-- close the neck seam (body dropped below the lagging head) and the hip seam
	for x = 0, w - 1 do
		if solid(x, headBottom) then
			for y = headBottom + headDy, headBottom + bodyDy - 1 do
				if not outSolid(x + sway + 1, y + 2) then
					put(x, headBottom, x + sway, y)
				end
			end
		end
		if solid(x, legTop - 1) then
			for y = legTop - 1 + bodyDy, legTop - 1 do
				if not outSolid(x + sway + 1, y + 2) then
					put(x, legTop - 1, x + sway, y)
				end
			end
		end
	end
	return { W = ow, H = oh, Buf = out, Shadow = nil }
end

-- One frame (0-based) of a character's walk cycle.
function UserArt.walkFrame(name: string, mirrored: boolean?, frame: number): Sprite?
	local key = "w:" .. name .. "#" .. tostring(frame % 8) .. (if mirrored then "|m" else "")
	local s = cache[key]
	if s then
		return s
	end
	local base = UserArt.character(name, mirrored)
	if not base then
		return nil
	end
	s = buildWalk(base, frame)
	cache[key] = s
	return s
end

-- The same procedural walk cycle for any standing sprite (used by the 32 px villagers in
-- GameArt). `key` names the sprite (include "|m" when it is the mirrored one).
function UserArt.walkOf(key: string, base: Sprite, frame: number): Sprite
	local k = "wo:" .. key .. "#" .. tostring(frame % 8)
	local s = cache[k]
	if s then
		return s
	end
	s = buildWalk(base, frame)
	cache[k] = s
	return s
end

function UserArt.hasCharacter(name: string): boolean
	return UserSprites.Characters[name] ~= nil
end

-- EditableImage holding a sprite, or nil when the experience can't create them.
local imageCache: { [Sprite]: any } = {}
function UserArt.editableFor(sprite: Sprite): any
	local img = imageCache[sprite]
	if img then
		return img
	end
	local ok, result = pcall(function()
		return (AssetService :: any):CreateEditableImage({ Size = Vector2.new(sprite.W, sprite.H) })
	end)
	if not ok or not result then
		return nil
	end
	result:WritePixelsBuffer(Vector2.zero, Vector2.new(sprite.W, sprite.H), sprite.Buf)
	imageCache[sprite] = result
	return result
end

-- Points an ImageLabel at a sprite. Returns false if EditableImage isn't available.
function UserArt.apply(label: ImageLabel, sprite: Sprite): boolean
	local img = UserArt.editableFor(sprite)
	if not img then
		return false
	end
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	local ok = pcall(function()
		(label :: any).ImageContent = (Content :: any).fromObject(img)
	end)
	return ok
end

-- A ready-made ImageLabel showing an item icon, scaled to fit `size` while keeping
-- its aspect ratio. Falls back to a coloured square when images are unavailable.
function UserArt.iconLabel(name: string, size: UDim2, fallback: Color3?): GuiObject
	local sprite = UserArt.icon(name)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Size = size
	label.ScaleType = Enum.ScaleType.Fit
	if sprite and UserArt.apply(label, sprite) then
		return label
	end
	label.BackgroundTransparency = 0
	label.BackgroundColor3 = fallback or Color3.fromRGB(200, 200, 200)
	return label
end

-- Picks the art for a colonist: mage class first, then their trade outfit.
local MAGE_ART: { [string]: string } = {
	Pyromancer = "pyromancer",
	Cryomancer = "cryomancer",
	Geomancer = "geomancer",
	Biomancer = "biomancer",
}
local OUTFIT_ART: { [string]: string } = {
	Lumberjack = "lumberjack",
	Miner = "miner",
	Farmer = "farmer",
}
function UserArt.characterNameFor(mageClass: string?, outfit: string?): string
	if mageClass and MAGE_ART[mageClass] then
		return MAGE_ART[mageClass]
	end
	if outfit and OUTFIT_ART[outfit] then
		return OUTFIT_ART[outfit]
	end
	return "lumberjack"
end

return UserArt
