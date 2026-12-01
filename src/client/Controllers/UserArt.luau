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
