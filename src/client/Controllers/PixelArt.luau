--!strict
-- Procedural pixel art. Every sprite in the game is drawn here in code: no external
-- image assets. Tiles are 16x16; tall objects (trees, walls, buildings) reach up into
-- the tile above so the island reads like a cozy 3/4 top-down farm scene.
--
-- Pixels are RGBA8 buffers so they can be written straight into an EditableImage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local Types = require(Shared:WaitForChild("Types"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))

local T = GameConfig.TilePixels -- 16
local N = GameConfig.GridSize
local EMPTY = GameConfig.Empty
local hash = GridMath.hash01

type RGB = { number }

export type Sprite = {
	W: number,
	H: number,
	Buf: buffer,
	Shadow: { number }?, -- cx, cy, rx, ry in tile-local pixels (bottom tile)
}

-- What the composer needs to know about the map (ClientColonyState satisfies it).
export type MapView = {
	Terrain: { string },
	Resources: { string },
	Zones: { string },
	BuildingAt: { [number]: Types.TileObjectData },
	Ground: { [number]: { Item: string, Count: number } },
}

local PixelArt = {}
PixelArt.Tile = T

-- Colour helpers -------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): RGB
	return { r, g, b }
end

local function mix(a: RGB, b: RGB, t: number): RGB
	return {
		a[1] + (b[1] - a[1]) * t,
		a[2] + (b[2] - a[2]) * t,
		a[3] + (b[3] - a[3]) * t,
	}
end

local function mul(c: RGB, f: number): RGB
	return { math.min(255, c[1] * f), math.min(255, c[2] * f), math.min(255, c[3] * f) }
end

local function fromColor3(c: Color3): RGB
	return { c.R * 255, c.G * 255, c.B * 255 }
end

local function pick(tones: { RGB }, v: number): RGB
	local i = math.clamp(math.floor(v * #tones) + 1, 1, #tones)
	return tones[i]
end

PixelArt.rgb = rgb
PixelArt.mix = mix
PixelArt.fromColor3 = fromColor3

-- Sprite primitives ------------------------------------------------------------------

local function newSprite(w: number, h: number): Sprite
	return { W = w, H = h, Buf = buffer.create(w * h * 4), Shadow = nil }
end

local function put(s: Sprite, x: number, y: number, c: RGB)
	x, y = math.floor(x), math.floor(y)
	if x < 0 or y < 0 or x >= s.W or y >= s.H then
		return
	end
	local o = (y * s.W + x) * 4
	buffer.writeu8(s.Buf, o, math.clamp(math.floor(c[1]), 0, 255))
	buffer.writeu8(s.Buf, o + 1, math.clamp(math.floor(c[2]), 0, 255))
	buffer.writeu8(s.Buf, o + 2, math.clamp(math.floor(c[3]), 0, 255))
	buffer.writeu8(s.Buf, o + 3, 255)
end

local function alphaAt(s: Sprite, x: number, y: number): number
	if x < 0 or y < 0 or x >= s.W or y >= s.H then
		return 0
	end
	return buffer.readu8(s.Buf, (y * s.W + x) * 4 + 3)
end

local function colorAt(s: Sprite, x: number, y: number): RGB
	local o = (y * s.W + x) * 4
	return { buffer.readu8(s.Buf, o), buffer.readu8(s.Buf, o + 1), buffer.readu8(s.Buf, o + 2) }
end

-- Dark 1px outline around every opaque shape: the single biggest "this is real pixel
-- art" cue.
local function outline(s: Sprite, strength: number?)
	local f = strength or 0.42
	local adds: { { number } } = {}
	for y = 0, s.H - 1 do
		for x = 0, s.W - 1 do
			if alphaAt(s, x, y) == 0 then
				local nx, ny = -1, -1
				if alphaAt(s, x + 1, y) > 0 then
					nx, ny = x + 1, y
				elseif alphaAt(s, x - 1, y) > 0 then
					nx, ny = x - 1, y
				elseif alphaAt(s, x, y + 1) > 0 then
					nx, ny = x, y + 1
				elseif alphaAt(s, x, y - 1) > 0 then
					nx, ny = x, y - 1
				end
				if nx >= 0 then
					local c = colorAt(s, nx, ny)
					table.insert(adds, { x, y, c[1] * f, c[2] * f, c[3] * f })
				end
			end
		end
	end
	for _, a in adds do
		put(s, a[1], a[2], { a[3], a[4], a[5] })
	end
end

local function fillEllipse(s: Sprite, cx: number, cy: number, rx: number, ry: number, shader: (x: number, y: number, nx: number, ny: number) -> RGB?)
	for y = math.floor(cy - ry), math.ceil(cy + ry) do
		for x = math.floor(cx - rx), math.ceil(cx + rx) do
			local nx, ny = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
			if nx * nx + ny * ny <= 1 then
				local c = shader(x, y, nx, ny)
				if c then
					put(s, x, y, c)
				end
			end
		end
	end
end

local function fillRect(s: Sprite, x0: number, y0: number, w: number, h: number, c: RGB)
	for y = y0, y0 + h - 1 do
		for x = x0, x0 + w - 1 do
			put(s, x, y, c)
		end
	end
end

-- Light comes from the top-left. Returns 0 (shadow) .. 1 (lit) for a sphere normal.
local function light(nx: number, ny: number): number
	local nz = math.sqrt(math.max(0, 1 - nx * nx - ny * ny))
	return math.clamp(0.5 - nx * 0.38 - ny * 0.5 + nz * 0.25, 0, 1)
end

-- Terrain ---------------------------------------------------------------------------

local GRASS = { rgb(70, 128, 52), rgb(90, 152, 60), rgb(108, 170, 66), rgb(128, 186, 76) }
local SAND = { rgb(214, 188, 134), rgb(228, 204, 150), rgb(238, 218, 168) }
local DIRT = { rgb(128, 104, 82), rgb(146, 120, 94), rgb(162, 136, 106) }
local WATER = { rgb(52, 118, 190), rgb(62, 134, 204), rgb(74, 150, 214) }
local FOAM = rgb(226, 244, 250)
local SHALLOW = rgb(118, 186, 226)
local FLOWERS = { rgb(250, 246, 236), rgb(250, 214, 80), rgb(240, 140, 180), rgb(150, 170, 250), rgb(250, 160, 90) }

local function terrainPixel(code: string, px: number, py: number): RGB
	if code == "G" then
		local n = math.noise(px / 9, py / 9, 0.37) * 0.9 + math.noise(px / 3.5, py / 3.5, 4.1) * 0.35
		local v = math.clamp(n + 0.5 + (hash(px, py, 1) - 0.5) * 0.25, 0, 0.999)
		local c = pick(GRASS, v)
		-- little grass blades: a lighter pixel with a darker one under it
		if hash(px, py, 2) < 0.05 then
			c = GRASS[4]
		elseif hash(px, py - 1, 2) < 0.05 then
			c = GRASS[1]
		end
		return c
	elseif code == "S" then
		local v = math.clamp(math.noise(px / 6, py / 6, 1.7) + 0.5 + (hash(px, py, 3) - 0.5) * 0.3, 0, 0.999)
		local c = pick(SAND, v)
		if hash(px, py, 4) < 0.025 then
			c = rgb(196, 168, 116)
		end
		return c
	elseif code == "D" then
		local v = math.clamp(math.noise(px / 5, py / 5, 2.9) + 0.5 + (hash(px, py, 5) - 0.5) * 0.3, 0, 0.999)
		local c = pick(DIRT, v)
		-- pebbles: light pixel with a shadow underneath
		if hash(px, py, 6) < 0.03 then
			c = rgb(186, 182, 176)
		elseif hash(px, py - 1, 6) < 0.03 then
			c = rgb(104, 84, 68)
		end
		return c
	else -- water
		local v = math.clamp(math.noise(px / 10, py / 10, 3.3) + 0.55, 0, 0.999)
		local c = pick(WATER, v)
		-- short horizontal wave glints
		local wave = math.sin(px * 0.55 + math.noise(px / 7, py / 7, 9.1) * 5 + py * 1.3)
		if wave > 0.93 and hash(px // 3, py, 7) < 0.5 then
			c = rgb(150, 206, 240)
		end
		return c
	end
end

-- How far (in pixels) a higher terrain layer spills over its edge: 1..7, wobbly.
local function edgeBand(px: number, py: number): number
	return 4 + math.noise(px / 5, py / 5, 6.6) * 5 + math.noise(px / 2, py / 2, 8.8) * 1.5
end

local function terrainAt(view: MapView, x: number, y: number): string
	if not GridMath.inBounds(x, y) then
		return "W"
	end
	return view.Terrain[GridMath.toIndex(x, y)]
end

-- One terrain pixel with soft, irregular edges where a higher terrain layer (grass
-- over rocky ground over sand over water) meets a lower one.
local function blendedTerrain(view: MapView, x: number, y: number, lx: number, ly: number, uniform: boolean): RGB
	local px, py = x * T + lx, y * T + ly
	local own = terrainAt(view, x, y)
	if uniform then
		return terrainPixel(own, px, py) -- fast path: all neighbours share this terrain
	end
	local ownLayer = GameConfig.Terrain[own].Layer
	local best: string? = nil
	local bestDepth = 99

	for dy = -1, 1 do
		for dx = -1, 1 do
			if dx ~= 0 or dy ~= 0 then
				local other = terrainAt(view, x + dx, y + dy)
				if other ~= own and GameConfig.Terrain[other].Layer > ownLayer then
					-- distance from this pixel to the shared edge / corner
					local ex = if dx < 0 then lx elseif dx > 0 then T - 1 - lx else 0
					local ey = if dy < 0 then ly elseif dy > 0 then T - 1 - ly else 0
					local d = if dx ~= 0 and dy ~= 0 then math.max(ex, ey) elseif dx ~= 0 then ex else ey
					local band = edgeBand(px, py)
					if d < band and d < bestDepth then
						best = other
						bestDepth = d
					end
				end
			end
		end
	end

	if best then
		return terrainPixel(best, px, py)
	end

	local c = terrainPixel(own, px, py)
	if own == "W" then
		-- foam and shallows along the shore
		local nearest = 99
		for dy = -1, 1 do
			for dx = -1, 1 do
				if (dx ~= 0 or dy ~= 0) and terrainAt(view, x + dx, y + dy) ~= "W" then
					local ex = if dx < 0 then lx elseif dx > 0 then T - 1 - lx else 0
					local ey = if dy < 0 then ly elseif dy > 0 then T - 1 - ly else 0
					local d = if dx ~= 0 and dy ~= 0 then math.max(ex, ey) elseif dx ~= 0 then ex else ey
					-- the land's soft edge eats into this water tile, so measure past it
					local band = edgeBand(px, py)
					nearest = math.min(nearest, d - band)
				end
			end
		end
		if nearest < 1 then
			c = FOAM
		elseif nearest < 3 then
			c = mix(c, SHALLOW, 0.55)
		end
	else
		-- a slightly darker lip just below a higher layer's edge gives depth
		for dy = -1, 1 do
			for dx = -1, 1 do
				if (dx ~= 0 or dy ~= 0) then
					local other = terrainAt(view, x + dx, y + dy)
					if other ~= own and GameConfig.Terrain[other].Layer > ownLayer then
						local ex = if dx < 0 then lx elseif dx > 0 then T - 1 - lx else 0
						local ey = if dy < 0 then ly elseif dy > 0 then T - 1 - ly else 0
						local d = if dx ~= 0 and dy ~= 0 then math.max(ex, ey) elseif dx ~= 0 then ex else ey
						local band = edgeBand(px, py)
						if d < band + 1 then
							c = mul(c, 0.86)
						end
					end
				end
			end
		end
	end
	return c
end

-- Objects ---------------------------------------------------------------------------

local cache: { [string]: Sprite } = {}

local function cached(key: string, build: () -> Sprite): Sprite
	local s = cache[key]
	if not s then
		s = build()
		cache[key] = s
	end
	return s
end

local function trunk(s: Sprite, top: number, bottom: number)
	local bark = { rgb(84, 56, 36), rgb(112, 76, 48), rgb(140, 98, 62) }
	for y = top, bottom do
		for x = 6, 9 do
			local c = if x == 6 then bark[3] elseif x == 9 then bark[1] else bark[2]
			if hash(x, y, 31) < 0.15 then
				c = bark[1]
			end
			put(s, x, y, c)
		end
	end
	put(s, 5, bottom, bark[2])
	put(s, 10, bottom, bark[1])
end

local function oakTree(variant: number): Sprite
	return cached("oak" .. variant, function()
		local s = newSprite(16, 30)
		trunk(s, 19, 29)
		local warm = variant == 2
		local tones = if warm
			then { rgb(56, 96, 40), rgb(82, 128, 46), rgb(118, 160, 56), rgb(164, 194, 82) }
			else { rgb(34, 92, 50), rgb(50, 120, 58), rgb(78, 152, 68), rgb(124, 188, 86) }
		local blobs = { { 8, 10, 7 }, { 4, 14, 4.5 }, { 12, 14, 4.5 }, { 8, 5, 5 }, { 8, 16, 5 } }
		for y = 0, 22 do
			for x = 0, 15 do
				local inside = false
				for _, b in blobs do
					local dx, dy = x + 0.5 - b[1], y + 0.5 - b[2]
					if dx * dx + dy * dy <= b[3] * b[3] then
						inside = true
						break
					end
				end
				if inside then
					local nx, ny = (x + 0.5 - 8) / 8, (y + 0.5 - 11) / 10
					local l = light(nx, ny) + (hash(x // 2, y // 2, 32 + variant) - 0.5) * 0.35
					put(s, x, y, pick(tones, math.clamp(l, 0, 0.999)))
				end
			end
		end
		-- leafy highlights clusters
		for i = 1, 6 do
			local x, y = 3 + math.floor(hash(i, variant, 33) * 9), 3 + math.floor(hash(i, variant, 34) * 9)
			put(s, x, y, tones[4])
			put(s, x + 1, y, tones[3])
		end
		if variant == 3 then -- some oaks carry little red fruit
			for i = 1, 4 do
				put(s, 3 + math.floor(hash(i, 9, 35) * 10), 8 + math.floor(hash(i, 9, 36) * 8), rgb(214, 60, 60))
			end
		end
		outline(s)
		s.Shadow = { 8, 13, 7, 3 }
		return s
	end)
end

local function pineTree(variant: number): Sprite
	return cached("pine" .. variant, function()
		local s = newSprite(16, 30)
		trunk(s, 23, 29)
		local tones = if variant == 2
			then { rgb(30, 74, 66), rgb(40, 100, 84), rgb(58, 128, 98), rgb(96, 160, 116) }
			else { rgb(28, 80, 58), rgb(38, 106, 70), rgb(56, 134, 84), rgb(94, 168, 102) }
		local tiers = { { 1, 9, 4 }, { 6, 15, 6 }, { 11, 21, 7 }, { 16, 25, 7.5 } } -- topY, bottomY, halfWidth
		for _, tier in tiers do
			local top, bottom, half = tier[1], tier[2], tier[3]
			for y = top, bottom do
				local t = (y - top) / math.max(1, bottom - top)
				local w = half * t + 0.6
				for x = 0, 15 do
					local dx = x + 0.5 - 8
					if math.abs(dx) <= w then
						local l = 0.62 - dx / (w + 1) * 0.45 - t * 0.25 + (hash(x, y, 37) - 0.5) * 0.25
						put(s, x, y, pick(tones, math.clamp(l, 0, 0.999)))
					end
				end
			end
		end
		outline(s)
		s.Shadow = { 8, 13, 6, 3 }
		return s
	end)
end

local STONE = { rgb(92, 94, 108), rgb(124, 126, 138), rgb(156, 158, 168), rgb(192, 194, 202) }

local function boulder(variant: number): Sprite
	return cached("boulder" .. variant, function()
		local s = newSprite(16, 16)
		fillEllipse(s, 8, 9.5, 6.5, 5.2, function(x, y, nx, ny)
			local l = light(nx, ny) + (hash(x, y, 40 + variant) - 0.5) * 0.2
			return pick(STONE, math.clamp(l, 0, 0.999))
		end)
		if variant ~= 2 then
			fillEllipse(s, 12, 11.5, 3, 2.6, function(x, y, nx, ny)
				return pick(STONE, math.clamp(light(nx, ny) - 0.1, 0, 0.999))
			end)
		end
		-- crack
		put(s, 7, 8, STONE[1])
		put(s, 8, 9, STONE[1])
		put(s, 8, 10, STONE[1])
		-- moss
		put(s, 5, 6, rgb(98, 150, 70))
		put(s, 6, 6, rgb(80, 132, 60))
		outline(s, 0.45)
		s.Shadow = { 8, 13, 7, 2.5 }
		return s
	end)
end

local function manaCrystal(): Sprite
	return cached("mana", function()
		local s = newSprite(16, 22)
		local dark, mid, light2, glint = rgb(40, 110, 190), rgb(70, 170, 230), rgb(130, 224, 248), rgb(236, 252, 255)
		local function shard(cx: number, top: number, bottom: number, half: number)
			for y = top, bottom do
				local t = (y - top) / math.max(1, bottom - top)
				local w = if t < 0.3 then half * (t / 0.3) else half
				for x = math.floor(cx - w), math.ceil(cx + w) - 1 do
					local left = x + 0.5 < cx
					put(s, x, y, if left then light2 else mid)
				end
				if w >= 1 then
					put(s, math.floor(cx + w) - 1, y, dark)
				end
			end
			put(s, math.floor(cx) - 1, top + 2, glint)
		end
		-- rocky base
		fillEllipse(s, 8, 19, 6.5, 2.6, function(x, y, nx, ny)
			return pick(STONE, math.clamp(light(nx, ny), 0, 0.999))
		end)
		shard(4.5, 10, 19, 2)
		shard(12, 8, 19, 2.2)
		shard(8, 2, 19, 2.8)
		outline(s, 0.5)
		-- sparkles (after outline so they float)
		put(s, 1, 6, glint)
		put(s, 14, 3, glint)
		put(s, 13, 13, light2)
		s.Shadow = { 8, 13, 6.5, 2.2 }
		return s
	end)
end

local function berryBush(): Sprite
	return cached("berry", function()
		local s = newSprite(16, 16)
		local tones = { rgb(36, 96, 52), rgb(52, 124, 60), rgb(76, 150, 70), rgb(110, 176, 84) }
		fillEllipse(s, 8, 9, 6.8, 5.6, function(x, y, nx, ny)
			local l = light(nx, ny) + (hash(x // 2, y // 2, 50) - 0.5) * 0.4
			return pick(tones, math.clamp(l, 0, 0.999))
		end)
		for i = 1, 7 do
			local x = 3 + math.floor(hash(i, 1, 51) * 10)
			local y = 5 + math.floor(hash(i, 2, 51) * 7)
			put(s, x, y, rgb(200, 40, 70))
			put(s, x + 1, y, rgb(150, 24, 50))
			put(s, x, y - 1, rgb(255, 150, 170))
		end
		outline(s)
		s.Shadow = { 8, 13, 7, 2.5 }
		return s
	end)
end

local function reeds(): Sprite
	return cached("reeds", function()
		local s = newSprite(16, 18)
		local stalk, stalkDark, head = rgb(150, 176, 80), rgb(104, 136, 58), rgb(122, 80, 46)
		for i = 0, 6 do
			local x = 2 + i * 2 + (if i % 2 == 0 then 0 else 1)
			local h = 8 + math.floor(hash(i, 3, 52) * 7)
			for y = 17 - h, 17 do
				put(s, x, y, if y % 3 == 0 then stalkDark else stalk)
			end
			if i % 2 == 0 then
				fillRect(s, x, 17 - h - 1, 1, 3, head)
				put(s, x, 17 - h - 2, stalk)
			else
				put(s, x - 1, 17 - h + 2, stalk) -- leaf
			end
		end
		outline(s, 0.5)
		return s
	end)
end

local function clayDeposit(): Sprite
	return cached("clay", function()
		local s = newSprite(16, 16)
		local tones = { rgb(150, 82, 54), rgb(184, 106, 70), rgb(206, 132, 92), rgb(228, 164, 124) }
		fillEllipse(s, 8, 10, 6.8, 4, function(x, y, nx, ny)
			return pick(tones, math.clamp(light(nx, ny) + (hash(x, y, 53) - 0.5) * 0.2, 0, 0.999))
		end)
		fillEllipse(s, 9, 10.5, 2.4, 1.3, function()
			return rgb(110, 60, 40)
		end)
		put(s, 5, 8, rgb(246, 210, 180)) -- wet shine
		put(s, 6, 8, rgb(236, 190, 160))
		outline(s, 0.5)
		return s
	end)
end

-- Buildings ---------------------------------------------------------------------------

local WOOD = { rgb(96, 62, 38), rgb(130, 88, 54), rgb(164, 116, 72), rgb(196, 148, 98) }

local function bed(): Sprite
	return cached("Bed", function()
		local s = newSprite(16, 16)
		fillRect(s, 2, 1, 12, 14, WOOD[2])
		fillRect(s, 2, 1, 12, 2, WOOD[3])
		fillRect(s, 3, 3, 10, 4, rgb(244, 238, 226)) -- pillow
		fillRect(s, 3, 6, 10, 1, rgb(214, 206, 192))
		for y = 7, 13 do -- blanket with a stripe
			for x = 3, 12 do
				local c = if y == 9 then rgb(240, 200, 90) else rgb(66, 140, 150)
				if x == 12 then
					c = mul(c, 0.8)
				end
				put(s, x, y, c)
			end
		end
		outline(s)
		return s
	end)
end

local function wall(kind: string): Sprite
	return cached("Wall" .. kind, function()
		local s = newSprite(16, 22)
		if kind == "Wood" then
			fillRect(s, 0, 0, 16, 7, WOOD[4]) -- top face
			for x = 0, 15 do
				if x % 4 == 0 then
					for y = 0, 6 do
						put(s, x, y, WOOD[3])
					end
				end
			end
			for y = 7, 21 do -- front face: stacked logs
				for x = 0, 15 do
					local row = (y - 7) % 5
					local c = if row == 0 then WOOD[1] elseif row == 1 then WOOD[3] else WOOD[2]
					put(s, x, y, c)
				end
			end
		else
			fillRect(s, 0, 0, 16, 7, STONE[4])
			for y = 7, 21 do
				for x = 0, 15 do
					local row = (y - 7) // 4
					local offset = if row % 2 == 0 then 0 else 4
					local seam = (y - 7) % 4 == 3 or (x + offset) % 8 == 7
					put(s, x, y, if seam then STONE[1] elseif (y - 7) % 4 == 0 then STONE[3] else STONE[2])
				end
			end
		end
		outline(s, 0.5)
		s.Shadow = { 8, 15, 8, 1.5 }
		return s
	end)
end

local function workbench(): Sprite
	return cached("Workbench", function()
		local s = newSprite(16, 18)
		fillRect(s, 1, 4, 14, 7, WOOD[3]) -- table top
		fillRect(s, 1, 4, 14, 1, WOOD[4])
		for x = 1, 14 do
			if x % 5 == 0 then
				put(s, x, 7, WOOD[2])
			end
		end
		fillRect(s, 1, 11, 14, 2, WOOD[2]) -- front edge
		fillRect(s, 2, 13, 2, 5, WOOD[1]) -- legs
		fillRect(s, 12, 13, 2, 5, WOOD[1])
		fillRect(s, 3, 6, 5, 1, rgb(190, 194, 204)) -- saw blade
		put(s, 2, 6, WOOD[1])
		fillRect(s, 10, 5, 1, 4, WOOD[1]) -- hammer
		fillRect(s, 9, 5, 3, 1, rgb(120, 124, 134))
		outline(s)
		s.Shadow = { 8, 15, 7, 1.5 }
		return s
	end)
end

local function hearth(): Sprite
	return cached("StoneHearth", function()
		local s = newSprite(16, 18)
		fillEllipse(s, 8, 11, 7.5, 6, function(x, y, nx, ny)
			local ring = nx * nx + ny * ny > 0.45
			if ring then
				return pick(STONE, math.clamp(light(nx, ny) + (hash(x // 2, y // 2, 60) - 0.5) * 0.4, 0, 0.999))
			end
			return rgb(60, 40, 34)
		end)
		fillRect(s, 5, 11, 6, 2, WOOD[2]) -- logs
		-- flames
		local flame = { { 8, 5 }, { 7, 6 }, { 8, 6 }, { 9, 7 }, { 6, 8 }, { 7, 7 }, { 8, 7 }, { 9, 8 }, { 7, 8 }, { 8, 8 }, { 7, 9 }, { 8, 9 }, { 9, 9 }, { 6, 10 }, { 10, 10 } }
		for i, p in flame do
			put(s, p[1], p[2], if i < 4 then rgb(255, 236, 140) elseif i < 10 then rgb(255, 170, 50) else rgb(230, 90, 40))
		end
		outline(s, 0.5)
		s.Shadow = { 8, 14, 7.5, 2 }
		return s
	end)
end

local function dryingRack(): Sprite
	return cached("DryingRack", function()
		local s = newSprite(16, 22)
		fillRect(s, 1, 4, 2, 18, WOOD[2])
		fillRect(s, 13, 4, 2, 18, WOOD[2])
		fillRect(s, 0, 4, 16, 2, WOOD[3])
		fillRect(s, 0, 11, 16, 1, WOOD[2])
		for i = 0, 3 do -- hanging herbs / fish
			local x = 3 + i * 3
			fillRect(s, x, 6, 1, 1, rgb(220, 210, 180))
			fillRect(s, x, 7, 2, 3, if i % 2 == 0 then rgb(110, 150, 70) else rgb(150, 170, 200))
			fillRect(s, x, 12, 2, 4, if i % 2 == 0 then rgb(190, 60, 70) else rgb(170, 110, 60))
		end
		outline(s)
		s.Shadow = { 8, 15, 8, 1.5 }
		return s
	end)
end

local function kiln(): Sprite
	return cached("Kiln", function()
		local s = newSprite(16, 24)
		local clay = { rgb(140, 74, 50), rgb(176, 98, 66), rgb(204, 128, 88), rgb(226, 160, 120) }
		fillRect(s, 6, 0, 4, 7, clay[1]) -- chimney
		fillRect(s, 7, 0, 2, 7, clay[2])
		fillEllipse(s, 8, 14, 7.5, 9.5, function(x, y, nx, ny)
			if y > 21 then
				return nil
			end
			return pick(clay, math.clamp(light(nx, ny) + (hash(x // 2, y // 3, 61) - 0.5) * 0.25, 0, 0.999))
		end)
		fillEllipse(s, 8, 18, 3.2, 3.5, function(x, y)
			if y > 21 then
				return nil
			end
			return if y < 17 then rgb(255, 200, 80) else rgb(240, 110, 40)
		end)
		outline(s, 0.5)
		s.Shadow = { 8, 15, 8, 1.8 }
		return s
	end)
end

local function altar(): Sprite
	return cached("ArcaneAltar", function()
		local s = newSprite(16, 24)
		fillRect(s, 1, 18, 14, 6, STONE[2])
		fillRect(s, 1, 18, 14, 1, STONE[4])
		fillRect(s, 3, 12, 10, 6, STONE[3])
		fillRect(s, 3, 12, 10, 1, STONE[4])
		fillRect(s, 5, 14, 6, 2, rgb(150, 90, 220)) -- rune band
		put(s, 6, 14, rgb(230, 200, 255))
		put(s, 9, 15, rgb(230, 200, 255))
		fillEllipse(s, 8, 6, 3, 4.2, function(_, _, nx, ny) -- floating crystal
			return if nx < 0 then rgb(214, 170, 255) else rgb(140, 90, 210)
		end)
		outline(s, 0.45)
		put(s, 2, 4, rgb(240, 220, 255))
		put(s, 13, 8, rgb(240, 220, 255))
		s.Shadow = { 8, 15, 8, 1.6 }
		return s
	end)
end

local function tradePost(): Sprite
	return cached("TradePost", function()
		local s = newSprite(16, 26)
		for y = 2, 9 do -- striped awning
			for x = 0, 15 do
				local red = (x // 2) % 2 == 0
				local c = if red then rgb(206, 64, 60) else rgb(246, 236, 214)
				if y == 9 then
					c = mul(c, 0.8)
				end
				put(s, x, y, c)
			end
		end
		fillRect(s, 1, 10, 2, 16, WOOD[2]) -- posts
		fillRect(s, 13, 10, 2, 16, WOOD[2])
		fillRect(s, 0, 17, 16, 4, WOOD[3]) -- counter
		fillRect(s, 0, 17, 16, 1, WOOD[4])
		fillRect(s, 0, 21, 16, 2, WOOD[1])
		put(s, 4, 16, rgb(214, 52, 86)) -- goods
		put(s, 5, 16, rgb(214, 52, 86))
		put(s, 8, 16, rgb(110, 220, 245))
		put(s, 11, 16, rgb(250, 214, 92))
		put(s, 10, 16, rgb(250, 214, 92))
		outline(s)
		s.Shadow = { 8, 15, 8, 1.6 }
		return s
	end)
end

local BUILDING_SPRITES: { [string]: () -> Sprite } = {
	Bed = bed,
	WoodWall = function()
		return wall("Wood")
	end,
	StoneWall = function()
		return wall("Stone")
	end,
	Workbench = workbench,
	StoneHearth = hearth,
	DryingRack = dryingRack,
	Kiln = kiln,
	ArcaneAltar = altar,
	TradePost = tradePost,
}

function PixelArt.buildingSprite(buildingType: string): Sprite?
	local builder = BUILDING_SPRITES[buildingType]
	return if builder then builder() else nil
end

local function resourceSprite(code: string, x: number, y: number): Sprite?
	local variant = 1 + math.floor(hash(x, y, 70) * 3)
	if code == "T" then
		return oakTree(variant)
	elseif code == "P" then
		return pineTree(if variant == 2 then 2 else 1)
	elseif code == "B" then
		return boulder(if variant == 2 then 2 else 1)
	elseif code == "m" then
		return manaCrystal()
	elseif code == "b" then
		return berryBush()
	elseif code == "r" then
		return reeds()
	elseif code == "c" then
		return clayDeposit()
	end
	return nil
end

-- The object standing on a tile, if any, plus whether it is an unfinished blueprint.
local function objectAt(view: MapView, x: number, y: number): (Sprite?, boolean)
	if not GridMath.inBounds(x, y) then
		return nil, false
	end
	local index = GridMath.toIndex(x, y)
	local building = view.BuildingAt[index]
	if building then
		local meta = building.Metadata
		return PixelArt.buildingSprite(building.Type), meta ~= nil and meta.Blueprint == true
	end
	local code = view.Resources[index]
	if code ~= EMPTY then
		return resourceSprite(code, x, y), false
	end
	return nil, false
end

-- Tile composition ---------------------------------------------------------------------

local BLUEPRINT = rgb(120, 190, 255)

local function blitSprite(out: buffer, sprite: Sprite, rowOffset: number, ghost: boolean)
	-- rowOffset: sprite row that lands on tile row 0
	for ly = 0, T - 1 do
		local sy = ly + rowOffset
		if sy >= 0 and sy < sprite.H then
			for lx = 0, math.min(T, sprite.W) - 1 do
				local so = (sy * sprite.W + lx) * 4
				if buffer.readu8(sprite.Buf, so + 3) > 0 then
					local o = (ly * T + lx) * 4
					local r, g, b = buffer.readu8(sprite.Buf, so), buffer.readu8(sprite.Buf, so + 1), buffer.readu8(sprite.Buf, so + 2)
					if ghost then
						-- translucent blue blueprint over whatever is below
						local br, bg, bb = buffer.readu8(out, o), buffer.readu8(out, o + 1), buffer.readu8(out, o + 2)
						local lum = (r * 0.3 + g * 0.59 + b * 0.11) / 255
						r = br * 0.45 + (BLUEPRINT[1] * (0.6 + lum * 0.6)) * 0.55
						g = bg * 0.45 + (BLUEPRINT[2] * (0.6 + lum * 0.6)) * 0.55
						b = bb * 0.45 + (BLUEPRINT[3] * (0.6 + lum * 0.6)) * 0.55
					end
					buffer.writeu8(out, o, math.clamp(math.floor(r), 0, 255))
					buffer.writeu8(out, o + 1, math.clamp(math.floor(g), 0, 255))
					buffer.writeu8(out, o + 2, math.clamp(math.floor(b), 0, 255))
				end
			end
		end
	end
end

local function darken(out: buffer, lx: number, ly: number, f: number)
	local o = (ly * T + lx) * 4
	buffer.writeu8(out, o, math.floor(buffer.readu8(out, o) * f))
	buffer.writeu8(out, o + 1, math.floor(buffer.readu8(out, o + 1) * f))
	buffer.writeu8(out, o + 2, math.floor(buffer.readu8(out, o + 2) * f))
end

local function tint(out: buffer, lx: number, ly: number, c: RGB, t: number)
	local o = (ly * T + lx) * 4
	for k = 0, 2 do
		local v = buffer.readu8(out, o + k)
		buffer.writeu8(out, o + k, math.clamp(math.floor(v + (c[k + 1] - v) * t), 0, 255))
	end
end

local SACK = {
	".####.",
	"######",
	"######",
	"######",
	".####.",
}

local function drawGround(out: buffer, item: string, count: number)
	local def = ItemsConfig.Items[item]
	local base = if def then fromColor3(def.Color) else rgb(200, 200, 200)
	local piles = if count >= 6 then 2 else 1
	for p = 1, piles do
		local ox, oy = if p == 1 then 8 else 3, if p == 1 then 9 else 10
		for ry, row in SACK do
			for rx = 1, 6 do
				if string.sub(row, rx, rx) == "#" then
					local c = if rx <= 2 and ry <= 2 then mul(base, 1.2) elseif rx == 6 or ry == 5 then mul(base, 0.7) else base
					local o = ((oy + ry - 1) * T + (ox + rx - 1)) * 4
					buffer.writeu8(out, o, math.clamp(math.floor(c[1]), 0, 255))
					buffer.writeu8(out, o + 1, math.clamp(math.floor(c[2]), 0, 255))
					buffer.writeu8(out, o + 2, math.clamp(math.floor(c[3]), 0, 255))
				end
			end
		end
		-- tie string and a little shadow under the pile
		tint(out, ox + 2, oy + 1, rgb(80, 56, 36), 0.7)
		tint(out, ox + 3, oy + 1, rgb(80, 56, 36), 0.7)
		for rx = 1, 4 do
			darken(out, ox + rx, math.min(T - 1, oy + 5), 0.75)
		end
	end
end

-- Builds the final 16x16 RGBA pixels for one tile.
function PixelArt.composeTile(view: MapView, x: number, y: number): buffer
	local out = buffer.create(T * T * 4)
	local index = GridMath.toIndex(x, y)

	-- 1. terrain
	local own = terrainAt(view, x, y)
	local uniform = true
	for dy = -1, 1 do
		for dx = -1, 1 do
			if terrainAt(view, x + dx, y + dy) ~= own then
				uniform = false
			end
		end
	end
	for ly = 0, T - 1 do
		for lx = 0, T - 1 do
			local c = blendedTerrain(view, x, y, lx, ly, uniform)
			local o = (ly * T + lx) * 4
			buffer.writeu8(out, o, math.clamp(math.floor(c[1]), 0, 255))
			buffer.writeu8(out, o + 1, math.clamp(math.floor(c[2]), 0, 255))
			buffer.writeu8(out, o + 2, math.clamp(math.floor(c[3]), 0, 255))
			buffer.writeu8(out, o + 3, 255)
		end
	end

	-- 2. flowers on plain grass
	if view.Terrain[index] == "G" and view.Resources[index] == EMPTY and view.BuildingAt[index] == nil then
		if hash(x, y, 80) < 0.22 then
			local count = 1 + math.floor(hash(x, y, 81) * 3)
			for i = 1, count do
				local fx = 2 + math.floor(hash(x * 7 + i, y, 82) * 11)
				local fy = 2 + math.floor(hash(x, y * 7 + i, 83) * 11)
				local petal = FLOWERS[1 + math.floor(hash(x + i, y + i, 84) * #FLOWERS)]
				local o = (fy * T + fx) * 4
				buffer.writeu8(out, o, 250)
				buffer.writeu8(out, o + 1, 220)
				buffer.writeu8(out, o + 2, 80)
				for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					local px, py = fx + d[1], fy + d[2]
					local po = (py * T + px) * 4
					buffer.writeu8(out, po, petal[1])
					buffer.writeu8(out, po + 1, petal[2])
					buffer.writeu8(out, po + 2, petal[3])
				end
			end
		end
	end

	-- grass tufts
	if view.Terrain[index] == "G" and view.Resources[index] == EMPTY and view.BuildingAt[index] == nil then
		for k = 1, 2 do
			if hash(x, y, 85 + k) < 0.35 then
				local gx = 2 + math.floor(hash(x, y, 87 + k) * 11)
				local gy = 4 + math.floor(hash(x, y, 89 + k) * 10)
				local dark, lit = GRASS[1], GRASS[4]
				local function set(px: number, py: number, c: RGB)
					local o = (py * T + px) * 4
					buffer.writeu8(out, o, c[1])
					buffer.writeu8(out, o + 1, c[2])
					buffer.writeu8(out, o + 2, c[3])
				end
				set(gx, gy, dark)
				set(gx + 2, gy, dark)
				set(gx + 1, gy, dark)
				set(gx, gy - 1, lit)
				set(gx + 2, gy - 1, lit)
				set(gx + 1, gy - 2, lit)
			end
		end
	end

	-- 3. this tile's object (shadow first)
	local sprite, ghost = objectAt(view, x, y)
	if sprite then
		local shadow = sprite.Shadow
		if shadow and not ghost then
			for ly = 0, T - 1 do
				for lx = 0, T - 1 do
					local nx, ny = (lx + 0.5 - shadow[1]) / shadow[3], (ly + 0.5 - shadow[2]) / shadow[4]
					if nx * nx + ny * ny <= 1 then
						darken(out, lx, ly, 0.72)
					end
				end
			end
		end
		blitSprite(out, sprite, sprite.H - T, ghost)
	end

	-- 4. items lying on the ground
	local stack = view.Ground[index]
	if stack then
		drawGround(out, stack.Item, stack.Count)
	end

	-- 5. zone designation: soft tint plus a dashed border on the zone's outer edge
	local zone = view.Zones[index]
	if zone ~= EMPTY then
		local kind = GameConfig.ZoneCodeToKind[zone]
		local zc = fromColor3(GameConfig.ZoneKinds[kind].Color)
		for ly = 0, T - 1 do
			for lx = 0, T - 1 do
				tint(out, lx, ly, zc, 0.2)
			end
		end
		local function edge(dx: number, dy: number): boolean
			local ex, ey = x + dx, y + dy
			return not GridMath.inBounds(ex, ey) or view.Zones[GridMath.toIndex(ex, ey)] ~= zone
		end
		for i = 0, T - 1 do
			if (i // 2) % 2 == 0 then
				if edge(0, -1) then tint(out, i, 0, zc, 0.85) end
				if edge(0, 1) then tint(out, i, T - 1, zc, 0.85) end
				if edge(-1, 0) then tint(out, 0, i, zc, 0.85) end
				if edge(1, 0) then tint(out, T - 1, i, zc, 0.85) end
			end
		end
	end

	-- 6. tall objects from the tile(s) below reach up into this one and sit in front
	for below = 1, 2 do
		local belowSprite, belowGhost = objectAt(view, x, y + below)
		if belowSprite and belowSprite.H > T * below then
			blitSprite(out, belowSprite, belowSprite.H - T * (below + 1), belowGhost)
		end
	end

	return out
end

-- Colonists ---------------------------------------------------------------------------

local SKIN = { rgb(246, 210, 176), rgb(226, 178, 136), rgb(188, 132, 94), rgb(132, 88, 60) }
local HAIR = { rgb(70, 46, 32), rgb(150, 92, 46), rgb(232, 196, 110), rgb(40, 36, 44), rgb(190, 80, 50), rgb(220, 220, 226) }
local TUNIC = {
	rgb(70, 120, 190), rgb(190, 70, 70), rgb(80, 150, 90), rgb(200, 150, 60),
	rgb(140, 90, 170), rgb(60, 150, 150), rgb(210, 110, 140), rgb(120, 120, 130),
}

export type Palette = { Skin: RGB, Hair: RGB, Tunic: RGB }

function PixelArt.paletteFor(id: string): Palette
	local seed = 0
	for i = 1, #id do
		seed = (seed * 31 + string.byte(id, i)) % 100003
	end
	return {
		Skin = SKIN[1 + seed % #SKIN],
		Hair = HAIR[1 + (seed // 7) % #HAIR],
		Tunic = TUNIC[1 + (seed // 41) % #TUNIC],
	}
end

PixelArt.ColonistFrames = 9 -- down x3, up x3, side x3 (idle, step A, step B)

-- 16x16 chibi villager. dir: "Down" | "Up" | "Side"; step: 0 idle, 1 / 2 walking.
local function drawColonist(s: Sprite, ox: number, palette: Palette, dir: string, step: number)
	local skin, hair, tunic = palette.Skin, palette.Hair, palette.Tunic
	local tunicDark, pants, boots = mul(tunic, 0.72), rgb(84, 70, 60), rgb(60, 44, 34)
	local bob = if step ~= 0 then 1 else 0
	local function p(x: number, y: number, c: RGB)
		put(s, ox + x, y + (if y < 13 then bob else 0), c)
	end
	-- head (rows 1-8)
	for y = 1, 8 do
		for x = 4, 11 do
			local edge = (y == 1 or y == 8) and (x == 4 or x == 11)
			if not edge then
				p(x, y, skin)
			end
		end
	end
	-- hair
	for x = 4, 11 do
		p(x, 1, hair)
		p(x, 2, hair)
	end
	if dir == "Up" then
		for y = 3, 7 do
			for x = 4, 11 do
				p(x, y, hair)
			end
		end
	elseif dir == "Side" then
		for y = 3, 6 do
			p(4, y, hair)
			p(5, y, hair)
		end
		p(9, 5, rgb(40, 30, 30)) -- eye
		p(11, 6, mul(skin, 0.9))
	else
		p(4, 3, hair)
		p(11, 3, hair)
		p(4, 4, hair)
		p(11, 4, hair)
		p(6, 5, rgb(40, 30, 30)) -- eyes
		p(9, 5, rgb(40, 30, 30))
		p(5, 6, rgb(240, 150, 140)) -- cheeks
		p(10, 6, rgb(240, 150, 140))
	end
	-- body (rows 9-12)
	for y = 9, 12 do
		for x = 4, 11 do
			p(x, y, if x >= 10 then tunicDark else tunic)
		end
	end
	p(5, 12, rgb(120, 90, 60)) -- belt
	p(6, 12, rgb(120, 90, 60))
	p(7, 12, rgb(220, 190, 90))
	p(8, 12, rgb(120, 90, 60))
	p(9, 12, rgb(120, 90, 60))
	-- arms
	if dir ~= "Side" then
		p(3, 10, skin)
		p(12, 10, skin)
		p(3, 9, tunic)
		p(12, 9, tunicDark)
	else
		p(7, 10 + (if step == 1 then 1 else 0), skin)
	end
	-- legs (rows 13-15)
	local leftY, rightY = 15, 15
	if step == 1 then
		leftY = 14
	elseif step == 2 then
		rightY = 14
	end
	for y = 13, leftY do
		p(5, y, if y == leftY then boots else pants)
		p(6, y, if y == leftY then boots else pants)
	end
	for y = 13, rightY do
		p(9, y, if y == rightY then boots else pants)
		p(10, y, if y == rightY then boots else pants)
	end
end

-- Builds the sprite strip for one colonist: 9 frames of 16x16 side by side.
function PixelArt.colonistStrip(palette: Palette, mirrored: boolean): Sprite
	local frames = PixelArt.ColonistFrames
	local strip = newSprite(T * frames, T)
	local dirs = { "Down", "Up", "Side" }
	for d = 1, 3 do
		for step = 0, 2 do
			local frame = newSprite(T, T)
			drawColonist(frame, 0, palette, dirs[d], step)
			outline(frame, 0.4)
			local ox = ((d - 1) * 3 + step) * T
			for y = 0, T - 1 do
				for x = 0, T - 1 do
					if alphaAt(frame, x, y) > 0 then
						local sx = if mirrored and dirs[d] == "Side" then T - 1 - x else x
						put(strip, ox + sx, y, colorAt(frame, x, y))
					end
				end
			end
		end
	end
	return strip
end

function PixelArt.averageColor(buf: buffer): Color3
	local r, g, b = 0, 0, 0
	local count = T * T
	for i = 0, count - 1 do
		r += buffer.readu8(buf, i * 4)
		g += buffer.readu8(buf, i * 4 + 1)
		b += buffer.readu8(buf, i * 4 + 2)
	end
	return Color3.fromRGB(r / count, g / count, b / count)
end

return PixelArt
