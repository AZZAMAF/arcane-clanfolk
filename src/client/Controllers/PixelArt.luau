--!strict
-- Procedural pixel art for the map: terrain, trees, rocks and buildings are drawn here
-- in code until the user's own drawings for them arrive (villagers and item icons
-- already use the user's art, see UserArt). Tiles are 16x16; tall objects (trees, walls, buildings) reach up into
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

local UserArt = require(script.Parent.UserArt)
local GameArt = require(script.Parent.GameArt)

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
-- Every terrain has a hue-shifted ramp: dark steps lean cool (blue/purple), light steps
-- lean warm (yellow). A pixel's value comes from big soft sun patches, the terrain's own
-- texture and local shading (cliff shadows, edge lips and rims, water depth), and is
-- turned into a ramp colour in flat bands with a thin ordered-dither strip at each edge.
-- Previewed and approved as art/preview/codixel/map/ (2026-12-02).

local OUTLINE = rgb(38, 26, 20)
local RAMP: { [string]: { RGB } } = {
	G = { rgb(40, 78, 58), rgb(52, 98, 56), rgb(72, 122, 54), rgb(98, 146, 56), rgb(130, 168, 62), rgb(168, 188, 80) },
	Y = { rgb(128, 92, 58), rgb(160, 116, 60), rgb(190, 140, 68), rgb(212, 164, 82), rgb(228, 186, 102), rgb(240, 206, 134) },
	D = { rgb(92, 72, 70), rgb(118, 92, 80), rgb(144, 114, 92), rgb(168, 138, 106), rgb(190, 162, 126), rgb(212, 188, 152) },
	R = { rgb(90, 56, 50), rgb(118, 76, 58), rgb(146, 98, 68), rgb(172, 122, 84), rgb(196, 148, 104), rgb(218, 176, 130) },
	S = { rgb(176, 124, 80), rgb(200, 150, 96), rgb(220, 174, 114), rgb(234, 196, 136), rgb(244, 216, 160) },
	W = { rgb(28, 58, 112), rgb(34, 80, 142), rgb(44, 108, 170), rgb(60, 140, 190), rgb(86, 170, 200), rgb(130, 200, 206) },
	K = { rgb(70, 44, 56), rgb(98, 62, 64), rgb(128, 84, 74), rgb(160, 110, 88), rgb(190, 140, 106), rgb(220, 176, 134) },
}
local GRASS = RAMP.G

local function clamp01(v: number): number
	return math.clamp(v, 0, 0.999)
end
local DRY = RAMP.Y
local FLOWERS = { rgb(240, 236, 220), rgb(240, 200, 80), rgb(220, 120, 160) }
local FOAM = rgb(226, 236, 214)
local GLINT = rgb(236, 244, 220)
local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }
local STRIP = 0.28 -- width of the dither strip at the top of each band, in ramp steps

-- value 0..1 -> ramp colour, shifted by `shift` steps (details one step lighter/darker)
local function band(ramp: { RGB }, v: number, px: number, py: number, shift: number?): RGB
	local n = #ramp
	local s = math.clamp(v * n, 0, n - 0.001)
	local i = math.floor(s)
	local f = s - i
	if f > 1 - STRIP and (BAYER[bit32.band(py, 3) * 4 + bit32.band(px, 3) + 1] + 0.5) / 16 < (f - (1 - STRIP)) / STRIP then
		i += 1
	end
	return ramp[math.clamp(i + (shift or 0), 0, n - 1) + 1]
end

-- big soft light patches, roughly 5-8 tiles across
local function sun(px: number, py: number): number
	return math.noise(px / 120, py / 120, 7.7) * 0.8 + math.noise(px / 48, py / 48, 8.8) * 0.36
end

-- How far (in pixels) a higher terrain layer spills over its edge, wobbly.
local function edgeBand(px: number, py: number): number
	return 3.5 + math.noise(px / 5, py / 5, 6.6) * 4 + math.noise(px / 2, py / 2, 8.8) * 1.2
end

local function terrainAt(view: MapView, x: number, y: number): string
	if not GridMath.inBounds(x, y) then
		return "W"
	end
	return view.Terrain[GridMath.toIndex(x, y)]
end

local function layerOf(code: string): number
	local def = GameConfig.Terrain[code]
	return if def then def.Layer else 0
end

-- distance from a tile-local pixel to the edge / corner shared with neighbour (dx, dy)
local function edgeDistance(lx: number, ly: number, dx: number, dy: number): number
	local ex = if dx < 0 then lx elseif dx > 0 then T - 1 - lx else 0
	local ey = if dy < 0 then ly elseif dy > 0 then T - 1 - ly else 0
	return if dx ~= 0 and dy ~= 0 then math.max(ex, ey) elseif dx ~= 0 then ex else ey
end

-- Water depth: each tile's distance (in tiles) to the nearest land tile, built once per
-- terrain table (breadth-first from every land tile).
local depthTerrain: { string }? = nil
local depthField: { number } = {}

local function ensureDepth(view: MapView)
	if depthTerrain == view.Terrain then
		return
	end
	depthTerrain = view.Terrain
	local field = table.create(N * N, 99)
	local queue = {}
	for i = 1, N * N do
		if view.Terrain[i] ~= "W" then
			field[i] = 0
			table.insert(queue, i)
		end
	end
	local head = 1
	while head <= #queue do
		local i = queue[head]
		head += 1
		local x, y = (i - 1) % N, (i - 1) // N
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local nx, ny = x + d[1], y + d[2]
			if nx >= 0 and ny >= 0 and nx < N and ny < N then
				local k = ny * N + nx + 1
				if field[k] > field[i] + 1 then
					field[k] = field[i] + 1
					table.insert(queue, k)
				end
			end
		end
	end
	depthField = field
end

-- Call after terrain codes change in place (the depth field is rebuilt on next paint).
function PixelArt.invalidateTerrain()
	depthTerrain = nil
end

local function depthAt(x: number, y: number): number
	if x < 0 or y < 0 or x >= N or y >= N then
		return 8
	end
	return depthField[y * N + x + 1]
end

-- smooth depth at a pixel: bilinear over tile centres
local function depthPx(px: number, py: number): number
	local fx, fy = px / T - 0.5, py / T - 0.5
	local x0, y0 = math.floor(fx), math.floor(fy)
	local tx, ty = fx - x0, fy - y0
	local a, b = depthAt(x0, y0), depthAt(x0 + 1, y0)
	local c, d = depthAt(x0, y0 + 1), depthAt(x0 + 1, y0 + 1)
	return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty
end

-- One ground pixel of terrain `code`; `mod` adds local shading in value units.
local function groundPixel(code: string, px: number, py: number, mod: number): RGB
	local R = RAMP[code] or RAMP.G
	if code == "W" then
		local d = depthPx(px, py) + math.noise(px / 14, py / 14, 3.3) * 0.5
		local v = 0.8 - math.min(1, d / 1.6) * 0.7 + sun(px, py) * 0.25 + mod
		local wave = math.sin(px * 0.35 + math.noise(px / 9, py / 9, 9.1) * 6 + py * 0.9)
		if hash(px, py, 71) < 0.004 and math.noise(px / 30, py / 30, 5.5) > 0.1 then
			return GLINT
		elseif wave > 0.93 and hash(px // 3, py, 7) < 0.45 then
			return band(R, v, px, py, 1)
		end
		return band(R, v, px, py)
	end
	local v = 0.5 + sun(px, py) + mod
	if code == "G" then
		v += math.noise(px / 7, py / 7, 0.37) * 0.3 + math.noise(px / 2.7, py / 2.7, 4.1) * 0.1
		-- grass blades: lit tip over a shaded root, one ramp step each way
		if hash(px, py, 2) < 0.05 then
			return band(R, v, px, py, 1)
		elseif hash(px, py - 1, 2) < 0.05 then
			return band(R, v, px, py, -1)
		end
	elseif code == "Y" then
		v += math.noise(px / 8, py / 8, 1.2) * 0.3 + math.noise(px / 3, py / 9, 2.2) * 0.12
		if hash(px, py // 3, 12) < 0.07 then
			return band(R, v, px, py, if py % 3 == 0 then 1 else -1) -- dry stalk strokes
		end
	elseif code == "D" then
		v += math.noise(px / 6, py / 6, 2.9) * 0.26
		if hash(px // 2, py // 2, 6) < 0.13 then
			-- 2x2 pebble: lit top-left, shaded bottom-right
			local a, b = px % 2, py % 2
			return band(R, v, px, py, if a == 0 and b == 0 then 2 elseif a + b == 1 then 1 else -2)
		end
	elseif code == "R" then
		v += math.noise(px / 7, py / 7, 3.9) * 0.28 + math.noise(px / 3, py / 3, 3.1) * 0.08
		if hash(px, py, 14) < 0.025 then
			return band(R, v, px, py, 1)
		end
	else -- sand: soft wind ripples
		v += math.noise(px / 6, py / 6, 1.7) * 0.12 + math.sin(px * 0.22 + py * 0.6 + math.noise(px / 10, py / 10, 2.4) * 4) * 0.03
	end
	return band(R, v, px, py)
end

-- Shadow cast onto ground by a cliff above it (and, softer, by one to the west, since
-- light comes from the top-left). Returns a darkening in value units.
local function cliffShadow(view: MapView, x: number, y: number, lx: number, ly: number, px: number): number
	local s = 0
	for k = 1, 2 do
		if terrainAt(view, x, y - k) == "K" then
			local d = (k - 1) * T + ly
			local L = 18 + math.noise(px / 6, 0.5, 4.4) * 6
			if d < L then
				s = math.max(s, 0.34 * (1 - d / L))
			end
		end
	end
	if lx < 6 and terrainAt(view, x - 1, y) == "K" then
		s = math.max(s, 0.16 * (1 - lx / 6))
	end
	return s
end

-- One terrain pixel with soft, irregular edges where a higher terrain layer overhangs
-- a lower one (grass over dry grass over gravel over dirt over sand over water): a lit
-- rim on the higher layer's edge, a shaded lip on the lower side, foam on water.
-- Cliffs are drawn separately, so they never bleed into their neighbours.
local function blendedTerrain(view: MapView, x: number, y: number, lx: number, ly: number, uniform: boolean): RGB
	local px, py = x * T + lx, y * T + ly
	local own = terrainAt(view, x, y)
	local shade = -cliffShadow(view, x, y, lx, ly, px)
	if uniform then
		return groundPixel(own, px, py, shade) -- fast path: all neighbours share this terrain
	end
	local ownLayer = layerOf(own)
	local bandW = edgeBand(px, py)
	local best: string? = nil
	local bestDepth = 99
	local nearest = 99
	for dy = -1, 1 do
		for dx = -1, 1 do
			if dx ~= 0 or dy ~= 0 then
				local other = terrainAt(view, x + dx, y + dy)
				if other ~= own and other ~= "K" and layerOf(other) > ownLayer then
					local d = edgeDistance(lx, ly, dx, dy)
					if d < bandW and d < bestDepth then
						best = other
						bestDepth = d
					end
					nearest = math.min(nearest, d - bandW)
				end
			end
		end
	end
	if best then
		return groundPixel(best, px, py, shade + (if bandW - bestDepth < 1.2 then 0.12 else 0))
	end
	if own == "W" then
		if nearest < 1.2 then
			return FOAM
		elseif nearest < 3 then
			shade += 0.12 -- lighter shallows just past the foam
		end
	elseif nearest < 2 then
		shade -= 0.14 -- shaded lip just below a higher layer's edge
	end
	return groundPixel(own, px, py, shade)
end

-- Cliff tiles: a rock face (lit rim on top, cracked vertical columns darkening downward)
-- where the ground drops to the south, rubbly blocks lit from the top-left elsewhere.
local function cliffPixel(view: MapView, x: number, y: number, lx: number, ly: number): RGB
	local px, py = x * T + lx, y * T + ly
	local R = RAMP.K
	if terrainAt(view, x, y + 1) ~= "K" then
		if ly < 3 then
			return band(R, if ly == 0 then 0.95 else 0.8 + sun(px, py) * 0.3, px, py)
		end
		local column = (px + math.floor(math.noise(py / 6, px / 6, 4) * 4)) % 5
		local v = 0.66 - (ly / 16) * 0.42 + sun(px, py) * 0.3 + math.noise(px / 3, py / 5, 4.4) * 0.08
		if column == 0 then
			v -= 0.2
		elseif column == 1 then
			v += 0.1
		end
		if ly >= 14 then
			v -= 0.12
		end
		return band(R, v, px, py)
	end
	local n = math.noise(px / 4, py / 4, 5.5)
	local nx = math.noise((px - 1) / 4, py / 4, 5.5)
	local ny = math.noise(px / 4, (py - 1) / 4, 5.5)
	return band(R, 0.6 + (n - nx) * 1.6 + (n - ny) * 1.6 + sun(px, py) * 0.3, px, py)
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

-- Solid 1px outline in one colour (the user's art uses a dark brown outline).
local function outlineWith(s: Sprite, c: RGB)
	local adds: { { number } } = {}
	for y = 0, s.H - 1 do
		for x = 0, s.W - 1 do
			if alphaAt(s, x, y) == 0 then
				if alphaAt(s, x + 1, y) > 0 or alphaAt(s, x - 1, y) > 0 or alphaAt(s, x, y + 1) > 0 or alphaAt(s, x, y - 1) > 0 then
					table.insert(adds, { x, y })
				end
			end
		end
	end
	for _, a in adds do
		put(s, a[1], a[2], c)
	end
end

local PINE = { rgb(26, 58, 40), rgb(34, 74, 48), rgb(46, 92, 58), rgb(64, 112, 68), rgb(86, 134, 80) }

-- Dense dark pine: five jagged tiers on a short trunk, two tiles tall.
local function pineTree(variant: number): Sprite
	return cached("pine" .. variant, function()
		local s = newSprite(16, 32)
		for y = 26, 30 do
			for x = 7, 9 do
				put(s, x, y, if x == 9 then rgb(70, 46, 30) else rgb(96, 64, 40))
			end
		end
		local tiers = { { 1, 8, 3.2 }, { 5, 13, 4.6 }, { 9, 18, 5.8 }, { 13, 23, 6.8 }, { 17, 27, 7.6 } }
		for _, tier in tiers do
			local top, bottom, half = tier[1], tier[2], tier[3]
			for y = top, bottom do
				local t = (y - top) / math.max(1, bottom - top)
				local w = half * t + 0.8
				for x = 0, 15 do
					local dx = x + 0.5 - 8
					local jag = y == bottom and x % 2 == 0
					if math.abs(dx) <= w and not jag then
						local l = 0.7 - dx / (w + 1) * 0.5 - t * 0.35 + (hash(x, y, 37 + variant) - 0.5) * 0.25
						put(s, x, y, pick(PINE, clamp01(l)))
					end
				end
			end
			put(s, math.floor(8 - half * 0.6), bottom - 1, PINE[5]) -- lit tip on the left
		end
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 14, 7, 2.5 }
		return s
	end)
end

local OAK = { rgb(48, 78, 34), rgb(66, 98, 40), rgb(88, 120, 48), rgb(112, 142, 60), rgb(140, 164, 76) }

local function oakTree(variant: number): Sprite
	return cached("oak" .. variant, function()
		local s = newSprite(16, 30)
		for y = 19, 29 do
			for x = 6, 9 do
				put(s, x, y, if x == 9 then rgb(74, 50, 32) else rgb(98, 66, 42))
			end
		end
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
					local l = light((x + 0.5 - 8) / 8, (y + 0.5 - 11) / 10) + (hash(x // 2, y // 2, 32 + variant) - 0.5) * 0.35
					put(s, x, y, pick(OAK, clamp01(l)))
				end
			end
		end
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 13, 7, 3 }
		return s
	end)
end

local BUSH = { rgb(30, 60, 34), rgb(40, 78, 40), rgb(54, 98, 48), rgb(72, 118, 58) }

-- Round shrub; with berries it is a berry bush, without it is a thicket.
local function bush(berries: boolean): Sprite
	return cached(if berries then "berrybush" else "thicket", function()
		local s = newSprite(16, 16)
		for _, b in { { 5, 9, 4.5 }, { 11, 9, 4.5 }, { 8, 6, 4.8 }, { 8, 11, 4.5 } } do
			fillEllipse(s, b[1], b[2], b[3], b[3] * 0.9, function(x, y, nx, ny)
				return pick(BUSH, clamp01(light(nx, ny) + (hash(x // 2, y // 2, 50) - 0.5) * 0.5))
			end)
		end
		if berries then
			for i = 1, 7 do
				local x = 3 + math.floor(hash(i, 1, 51) * 10)
				local y = 4 + math.floor(hash(i, 2, 51) * 8)
				put(s, x, y, rgb(196, 42, 62))
				put(s, x + 1, y, rgb(140, 26, 44))
				put(s, x, y - 1, rgb(250, 140, 150))
			end
		end
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 13, 7, 2.2 }
		return s
	end)
end

local STONE = { rgb(90, 84, 76), rgb(118, 110, 98), rgb(146, 138, 124), rgb(176, 168, 152) }

local function boulder(variant: number): Sprite
	return cached("boulder" .. variant, function()
		local s = newSprite(16, 16)
		local stones = if variant == 1
			then { { 7, 9.5, 5.5, 4.5 }, { 12, 11.5, 3.2, 2.8 }, { 3.5, 12, 2.6, 2.2 } }
			else { { 8, 9, 6, 5 }, { 4, 12.5, 2.6, 2.2 } }
		for _, st in stones do
			fillEllipse(s, st[1], st[2], st[3], st[4], function(x, y, nx, ny)
				return pick(STONE, clamp01(light(nx, ny) + (hash(x, y, 40 + variant) - 0.5) * 0.15))
			end)
		end
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 13.5, 7, 2 }
		return s
	end)
end

-- Mana crystal cluster. Cyan to match the user's Mana Crystal icon.
local function manaCrystal(): Sprite
	return cached("mana", function()
		local s = newSprite(16, 16)
		local dark, mid, lit, glint = rgb(30, 100, 150), rgb(60, 160, 210), rgb(120, 214, 240), rgb(226, 250, 255)
		local function shard(cx: number, top: number, bottom: number, half: number)
			for y = top, bottom do
				local t = (y - top) / math.max(1, bottom - top)
				local w = half * math.min(1, t / 0.35)
				for x = math.floor(cx - w), math.ceil(cx + w) - 1 do
					put(s, x, y, if x + 0.5 < cx then lit else mid)
				end
				if w >= 1 then
					put(s, math.floor(cx + w) - 1, y, dark)
				end
			end
			put(s, math.floor(cx) - 1, top + 2, glint)
		end
		shard(5, 7, 13, 1.6)
		shard(11, 6, 13, 1.8)
		shard(8, 2, 13, 2.3)
		outlineWith(s, rgb(16, 40, 60))
		return s
	end)
end

local function reeds(): Sprite
	return cached("reeds", function()
		local s = newSprite(16, 18)
		local stalk, stalkDark, head = rgb(118, 150, 64), rgb(84, 116, 48), rgb(110, 72, 40)
		for i = 0, 6 do
			local x = 2 + i * 2 + i % 2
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
		outlineWith(s, rgb(30, 40, 20))
		return s
	end)
end

local function clayDeposit(): Sprite
	return cached("clay", function()
		local s = newSprite(16, 16)
		local tones = { rgb(120, 70, 46), rgb(150, 90, 58), rgb(174, 112, 74), rgb(196, 138, 98) }
		fillEllipse(s, 8, 10, 6.8, 4, function(x, y, nx, ny)
			return pick(tones, clamp01(light(nx, ny) + (hash(x, y, 53) - 0.5) * 0.2))
		end)
		fillEllipse(s, 9, 10.5, 2.4, 1.3, function()
			return rgb(90, 52, 34)
		end)
		put(s, 5, 8, rgb(224, 180, 150)) -- wet shine
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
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
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 15, 8, 1.6 }
		return s
	end)
end

local CANVAS = { rgb(150, 130, 96), rgb(184, 164, 124), rgb(212, 194, 154) }

local function tent(): Sprite
	return cached("Tent", function()
		local s = newSprite(16, 26)
		for y = 3, 24 do
			local t = (y - 3) / 21
			local w = 1 + t * 7.4
			for x = 0, 15 do
				local dx = x + 0.5 - 8
				if math.abs(dx) <= w then
					local c = if dx < -1 then CANVAS[3] elseif dx < 1.5 then CANVAS[2] else CANVAS[1]
					if y % 5 == 0 and math.abs(dx) > 1.5 then
						c = mul(c, 0.9)
					end
					put(s, x, y, c)
				end
			end
		end
		for y = 14, 24 do -- door flap
			local w = (y - 14) / 10 * 2.8
			for x = 0, 15 do
				if math.abs(x + 0.5 - 8) <= w then
					put(s, x, y, rgb(58, 42, 30))
				end
			end
		end
		for y = 0, 3 do
			put(s, 8, y, WOOD[2])
		end
		put(s, 7, 0, rgb(176, 60, 48)) -- little pennant
		put(s, 6, 0, rgb(176, 60, 48))
		put(s, 6, 1, rgb(150, 48, 40))
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 24, 8, 1.6 }
		return s
	end)
end

local function campfire(): Sprite
	return cached("Campfire", function()
		local s = newSprite(16, 20)
		fillEllipse(s, 8, 14, 6.5, 4, function(x, y, nx, ny)
			if nx * nx + ny * ny > 0.4 then
				return pick(STONE, clamp01(light(nx, ny) + (hash(x // 2, y, 60) - 0.5) * 0.4))
			end
			return rgb(52, 36, 30)
		end)
		fillRect(s, 5, 13, 6, 2, WOOD[2])
		put(s, 5, 13, WOOD[4])
		local flame = {
			{ 8, 7, 255, 240, 150 }, { 7, 8, 255, 220, 110 }, { 8, 8, 255, 230, 120 }, { 9, 9, 255, 180, 60 },
			{ 7, 9, 255, 190, 70 }, { 8, 9, 255, 210, 90 }, { 6, 10, 240, 120, 40 }, { 7, 10, 255, 170, 50 },
			{ 8, 10, 255, 170, 50 }, { 9, 10, 250, 140, 40 }, { 10, 11, 220, 90, 30 }, { 6, 11, 230, 100, 30 },
			{ 7, 11, 250, 150, 40 }, { 8, 11, 250, 150, 40 }, { 9, 11, 240, 120, 40 }, { 7, 12, 220, 90, 30 },
			{ 8, 12, 220, 90, 30 },
		}
		for _, f in flame do
			put(s, f[1], f[2], { f[3], f[4], f[5] })
		end
		outlineWith(s, OUTLINE)
		for i, p in { { 8, 4 }, { 9, 3 }, { 9, 2 }, { 8, 1 }, { 9, 0 } } do -- smoke
			put(s, p[1], p[2], if i % 2 == 0 then rgb(180, 180, 186) else rgb(150, 150, 156))
		end
		return s
	end)
end

local function chest(): Sprite
	return cached("Chest", function()
		local s = newSprite(16, 16)
		fillRect(s, 2, 4, 12, 10, WOOD[3])
		fillRect(s, 2, 4, 12, 4, WOOD[4])
		fillRect(s, 2, 8, 12, 1, WOOD[1])
		for _, x in { 4, 11 } do
			fillRect(s, x, 4, 1, 10, rgb(90, 86, 84))
		end
		fillRect(s, 7, 8, 2, 2, rgb(220, 190, 90))
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 13.5, 7, 1.5 }
		return s
	end)
end

local WATER_TONES = { rgb(40, 84, 150), rgb(58, 116, 186), rgb(96, 156, 214), rgb(170, 214, 240) }

local function well(): Sprite
	return cached("Well", function()
		local s = newSprite(16, 22)
		-- stone ring with dark water inside
		fillEllipse(s, 8, 15, 7, 5, function(x, y, nx, ny)
			if nx * nx + ny * ny > 0.45 then
				return pick(STONE, clamp01(light(nx, ny) + (hash(x // 2, y, 61) - 0.5) * 0.35))
			end
			return if ny < -0.1 then WATER_TONES[1] else WATER_TONES[2]
		end)
		put(s, 9, 15, WATER_TONES[4]) -- glint
		-- two posts and a little roof
		fillRect(s, 2, 4, 1, 10, WOOD[2])
		fillRect(s, 13, 4, 1, 10, WOOD[1])
		fillRect(s, 1, 2, 14, 2, WOOD[3])
		fillRect(s, 1, 2, 14, 1, WOOD[4])
		fillRect(s, 3, 6, 10, 1, WOOD[1]) -- crank bar
		fillRect(s, 7, 7, 1, 5, rgb(120, 110, 96)) -- rope
		fillRect(s, 6, 11, 3, 2, WOOD[2]) -- bucket
		outlineWith(s, OUTLINE)
		s.Shadow = { 8, 19, 7.5, 1.6 }
		return s
	end)
end

-- Grey wolf seen from the side, facing right (mirror it to face left). Placeholder until
-- the art pass in docs/REVISIONS.md #1.
local FUR = { rgb(74, 74, 82), rgb(108, 108, 116), rgb(146, 146, 152), rgb(190, 188, 186) }
local function wolfSprite(frame: number): Sprite
	return cached("Wolf" .. frame, function()
		local s = newSprite(20, 13)
		-- body: light on the back, darker belly
		fillEllipse(s, 9, 6.5, 6.5, 3, function(_x, _y, _nx, ny)
			return if ny < -0.3 then FUR[3] elseif ny < 0.4 then FUR[2] else FUR[1]
		end)
		-- head and snout
		fillEllipse(s, 15.5, 4.5, 2.6, 2.2, function(_x, _y, _nx, ny)
			return if ny < 0 then FUR[3] else FUR[2]
		end)
		fillRect(s, 17, 5, 2, 1, FUR[2])
		put(s, 19, 5, OUTLINE) -- nose
		put(s, 15, 1, FUR[2]) -- ears
		put(s, 16, 1, FUR[1])
		put(s, 14, 2, FUR[2])
		put(s, 16, 4, rgb(240, 200, 80)) -- eye
		fillRect(s, 16, 6, 2, 1, FUR[4]) -- pale jaw
		-- tail
		for i, p in { { 2, 5 }, { 1, 4 }, { 0, 4 }, { 1, 5 } } do
			put(s, p[1], p[2], if i == 3 then FUR[4] else FUR[2])
		end
		-- legs: two poses for a trot
		local legs = if frame == 1 then { 5, 7, 11, 13 } else { 4, 8, 10, 14 }
		for k, lx in legs do
			local c = if k % 2 == 0 then FUR[1] else FUR[2]
			fillRect(s, lx, 9, 1, 3, c)
		end
		outlineWith(s, OUTLINE)
		s.Shadow = { 10, 12, 8, 1.2 }
		return s
	end)
end

function PixelArt.wolfSprite(frame: number, mirrored: boolean): Sprite
	local base = wolfSprite(frame)
	if not mirrored then
		return base
	end
	return cached("WolfM" .. frame, function()
		local s = newSprite(base.W, base.H)
		for y = 0, base.H - 1 do
			for x = 0, base.W - 1 do
				local from = (y * base.W + x) * 4
				local to = (y * base.W + (base.W - 1 - x)) * 4
				buffer.writeu32(s.Buf, to, buffer.readu32(base.Buf, from))
			end
		end
		return s
	end)
end

-- 9x9 icons shown above a villager when a need runs low.
local NEED_ICONS: { [string]: { string } } = {
	-- . = clear, o = outline, a/b/c = light to dark
	Thirst = { "....o....", "...oao...", "..oaabo..", "..oabbo..", ".oaabbbo.", ".oabbbco.", ".oabbcco.", "..obcco..", "...ooo..." },
	Hunger = { ".....oo..", "....oao..", "..oooo...", ".oaabbo..", "oaabbbco.", "oabbbcco.", "oabbcco..", ".occco...", "..ooo...." },
	Sleep = { "..ooo....", ".oaao....", "oaao.....", "oao......", "oao...oo.", "oaao.oao.", ".oaaoaao.", "..oaaaao.", "...oooo.." },
	Warmth = { "....o....", ".o.oao.o.", "..oaaao..", ".oaabaao.", "oaabcbaao", ".oaabaao.", "..oaaao..", ".o.oao.o.", "....o...." },
	Health = { ".oo...oo.", "oaao.oabo", "oaaaoabbo", "oaaabbbco", ".oabbbco.", "..obbco..", "...oco...", "....o....", "........." },
}
local NEED_TONES: { [string]: { RGB } } = {
	Thirst = { rgb(170, 214, 240), rgb(80, 150, 220), rgb(40, 84, 150) },
	Hunger = { rgb(236, 120, 110), rgb(196, 52, 60), rgb(130, 30, 44) },
	Sleep = { rgb(230, 226, 170), rgb(200, 190, 110), rgb(150, 140, 70) },
	Warmth = { rgb(220, 240, 255), rgb(150, 200, 240), rgb(90, 140, 200) },
	Health = { rgb(250, 140, 140), rgb(214, 60, 70), rgb(140, 30, 44) },
}
function PixelArt.needIcon(kind: string): Sprite?
	local rows = NEED_ICONS[kind]
	if not rows then
		return nil
	end
	return cached("Need" .. kind, function()
		local s = newSprite(9, 9)
		local tones = NEED_TONES[kind]
		for y, row in rows do
			for x = 1, #row do
				local ch = string.sub(row, x, x)
				local c = if ch == "o" then OUTLINE
					elseif ch == "a" then tones[1]
					elseif ch == "b" then tones[2]
					elseif ch == "c" then tones[3]
					else nil
				if c then
					put(s, x - 1, y - 1, c)
				end
			end
		end
		return s
	end)
end

local BUILDING_SPRITES: { [string]: () -> Sprite } = {
	Well = well,
	Tent = tent,
	Campfire = campfire,
	Chest = chest,
	Bed = bed,
	WoodWall = function()
		return wall("Wood")
	end,
	StoneWall = function()
		return wall("Stone")
	end,
	Workbench = workbench,
	ResearchTable = workbench, -- shares the workbench look until it gets its own art (ASSET_LIST #68)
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

-- Placeholder wild wheat / wild carrot drawn in code until the owner's art arrives
-- (docs/ASSET_LIST.md #101-102).
local function wildCrop(kind: string): Sprite
	return cached("crop_" .. kind, function()
		local s = newSprite(16, 16)
		if kind == "wheat" then
			for i = 0, 4 do
				local x = 3 + i * 2 + (i % 2)
				for y = 6 + (i % 2), 14 do
					put(s, x, y, if y < 9 then rgb(236, 200, 96) else rgb(176, 150, 70))
				end
				put(s, x - 1, 6 + (i % 2), rgb(250, 222, 130))
			end
		else
			for _, leaf in { { 6, 6 }, { 8, 5 }, { 10, 6 }, { 7, 8 }, { 9, 8 } } do
				put(s, leaf[1], leaf[2], rgb(96, 170, 70))
				put(s, leaf[1], leaf[2] + 1, rgb(70, 130, 50))
			end
			for y = 10, 13 do
				for x = 7, 9 do
					if not (y == 13 and x ~= 8) then
						put(s, x, y, if x == 7 then rgb(250, 160, 70) else rgb(226, 120, 40))
					end
				end
			end
		end
		outlineWith(s, OUTLINE)
		return s
	end)
end

local function resourceSprite(code: string, x: number, y: number): Sprite?
	local variant = 1 + math.floor(hash(x, y, 70) * 3)
	if code == "T" then
		return oakTree(variant)
	elseif code == "P" then
		return pineTree(variant)
	elseif code == "B" then
		return boulder(if variant < 3 then 1 else 2)
	elseif code == "m" then
		return manaCrystal()
	elseif code == "b" then
		return bush(true)
	elseif code == "u" then
		return bush(false)
	elseif code == "r" then
		return reeds()
	elseif code == "c" then
		return clayDeposit()
	elseif code == "w" then
		return wildCrop("wheat")
	elseif code == "k" then
		return wildCrop("carrot")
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
		local blueprint = meta ~= nil and meta.Blueprint == true
		if not blueprint and GameArt.BuildingProps[building.Type] then
			return nil, false -- drawn as a 32 px prop by PixelMapRenderer
		end
		return PixelArt.buildingSprite(building.Type), blueprint
	end
	local code = view.Resources[index]
	-- trees, rocks and bushes with 32 px art are ImageLabels on top (PixelMapRenderer props)
	if code ~= EMPTY and not GameArt.ResourceCodes[code] then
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

-- Draws a (shrunk) icon from the user's art onto the tile, bottom-centred at (cx, by).
local function stampIcon(out: buffer, icon: UserArt.Sprite, cx: number, by: number)
	local ox, oy = cx - icon.W // 2, by - icon.H + 1
	for sy = 0, icon.H - 1 do
		for sx = 0, icon.W - 1 do
			local tx, ty = ox + sx, oy + sy
			local so = (sy * icon.W + sx) * 4
			if tx >= 0 and ty >= 0 and tx < T and ty < T and buffer.readu8(icon.Buf, so + 3) > 0 then
				local o = (ty * T + tx) * 4
				buffer.writeu8(out, o, buffer.readu8(icon.Buf, so))
				buffer.writeu8(out, o + 1, buffer.readu8(icon.Buf, so + 1))
				buffer.writeu8(out, o + 2, buffer.readu8(icon.Buf, so + 2))
			end
		end
	end
end

local function drawGround(out: buffer, item: string, count: number)
	local def = ItemsConfig.Items[item]
	local icon = if def and def.Icon then UserArt.groundIcon(def.Icon) else nil
	if icon then
		-- soft shadow, then one icon (two overlapping for a bigger pile)
		for lx = 3, 12 do
			darken(out, lx, 14, 0.75)
		end
		if count >= 6 then
			stampIcon(out, icon, 6, 13)
			stampIcon(out, icon, 10, 14)
		else
			stampIcon(out, icon, 8, 14)
		end
		return
	end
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

	local function set(lx: number, ly: number, c: RGB)
		local o = (ly * T + lx) * 4
		buffer.writeu8(out, o, math.clamp(math.floor(c[1]), 0, 255))
		buffer.writeu8(out, o + 1, math.clamp(math.floor(c[2]), 0, 255))
		buffer.writeu8(out, o + 2, math.clamp(math.floor(c[3]), 0, 255))
		buffer.writeu8(out, o + 3, 255)
	end

	-- 1. terrain
	ensureDepth(view)
	local own = terrainAt(view, x, y)
	if own == "K" then
		for ly = 0, T - 1 do
			for lx = 0, T - 1 do
				set(lx, ly, cliffPixel(view, x, y, lx, ly))
			end
		end
	else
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
				set(lx, ly, blendedTerrain(view, x, y, lx, ly, uniform))
			end
		end
	end

	-- 2. grass tufts and the odd flower on plain grass / dry grass
	local plain = view.Resources[index] == EMPTY and view.BuildingAt[index] == nil and view.Ground[index] == nil
	if plain and (own == "G" or own == "Y") then
		local dark, lit = if own == "G" then GRASS[2] else DRY[2], if own == "G" then GRASS[5] else DRY[5]
		for k = 1, 3 do
			if hash(x, y, 85 + k) < 0.45 then
				local gx = 2 + math.floor(hash(x, y, 87 + k) * 11)
				local gy = 4 + math.floor(hash(x, y, 89 + k) * 10)
				set(gx, gy, dark)
				set(gx + 1, gy, dark)
				set(gx + 2, gy, dark)
				set(gx, gy - 1, lit)
				set(gx + 2, gy - 1, lit)
				set(gx + 1, gy - 2, lit)
			end
		end
		if own == "G" and hash(x, y, 80) < 0.08 then
			local fx = 2 + math.floor(hash(x, y, 82) * 11)
			local fy = 2 + math.floor(hash(x, y, 83) * 11)
			set(fx, fy, FLOWERS[1 + math.floor(hash(x, y, 84) * #FLOWERS)])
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
