--!strict
-- Deterministic home-island generation (100x100). Same seed -> same island, so a map
-- can always be rebuilt from its seed if a save is damaged.
--
-- Terrain: W sea/river, S sand (beaches, river banks, fords), R camp dirt,
-- D gravel, Y dry grass meadow, G grass, K cliff edge of a raised plateau.
-- The clan's starting camp sits on clear dirt in the island centre.

local GameConfig = require(script.Parent.Config.GameConfig)
local GridMath = require(script.Parent.GridMath)

local N = GameConfig.GridSize
local EMPTY = GameConfig.Empty

local MapGen = {}

MapGen.CampRadius = 6 -- no resources inside this radius of the island centre
MapGen.CampDirtRadius = 3.2 -- bare dirt camp ground
MapGen.RiverFreeRadius = 9 -- rivers never cut through the camp

-- Returns terrainString, resourceString (one character per tile).
function MapGen.generate(seed: number): (string, string)
	local rng = Random.new(seed)
	local ox, oy = rng:NextNumber(0, 500), rng:NextNumber(0, 500)
	local terrain: { string } = table.create(N * N, "G")
	local resources: { string } = table.create(N * N, EMPTY)
	local high: { boolean } = table.create(N * N, false)
	local center = (N - 1) / 2
	local maxR = N / 2

	local function noise(x: number, y: number, z: number?): number
		return math.noise(x, y, z or 0)
	end

	for y = 0, N - 1 do
		for x = 0, N - 1 do
			local i = GridMath.toIndex(x, y)
			local dx, dy = x - center, y - center
			local dist = math.sqrt(dx * dx + dy * dy)
			local falloff = 1 - math.clamp(dist / maxR, 0, 1) ^ 2.6
			local h = falloff * 0.85 + noise(x / 17 + ox, y / 17 + oy) * 0.7 + noise(x / 6 + ox, y / 6 + oy, 3) * 0.2
			local river = math.abs(noise(x / 45 + ox + 51, y / 45 + oy + 51) + noise(x / 9 + ox, y / 9 + oy, 5) * 0.04)
			local cover = noise(x / 14 + ox + 9, y / 14 + oy + 9)
			local gravel = noise(x / 11 + ox + 120, y / 11 + oy + 120)
			local plateau = noise(x / 19 + ox + 300, y / 19 + oy + 300)
			local nearCamp = dist < MapGen.RiverFreeRadius

			local t = "G"
			if h < 0.2 then
				t = "W"
			elseif h < 0.24 then
				t = "S"
			elseif river < 0.011 and not nearCamp then
				-- the river, with sandy fords so both banks stay reachable
				t = if noise(x / 7 + ox + 900, y / 7 + oy + 900) > 0.3 then "S" else "W"
			elseif river < 0.02 and not nearCamp then
				t = "S"
			elseif dist <= 5 then
				t = if dist <= MapGen.CampDirtRadius then "R" else "G"
			elseif gravel > 0.2 then
				t = "D"
			elseif cover < -0.02 then
				t = "Y"
			end
			terrain[i] = t
			high[i] = plateau > 0.1 and dist > 12 and h > 0.42 and t ~= "W" and t ~= "S"
		end
	end

	-- Cliffs along the plateau borders, with gaps that act as ramps.
	for y = 0, N - 1 do
		for x = 0, N - 1 do
			local i = GridMath.toIndex(x, y)
			if high[i] then
				local edge = false
				for _, d in { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } } do
					local nx, ny = x + d[1], y + d[2]
					if GridMath.inBounds(nx, ny) and not high[GridMath.toIndex(nx, ny)] then
						edge = true
					end
				end
				if edge and noise(x / 5 + ox + 700, y / 5 + oy + 700) < 0.28 then
					terrain[i] = "K"
				end
			end
		end
	end

	local function terrainAt(x: number, y: number): string?
		if not GridMath.inBounds(x, y) then
			return nil
		end
		return terrain[GridMath.toIndex(x, y)]
	end

	-- Resources
	for y = 0, N - 1 do
		for x = 0, N - 1 do
			local i = GridMath.toIndex(x, y)
			local t = terrain[i]
			local dx, dy = x - center, y - center
			local dist = math.sqrt(dx * dx + dy * dy)
			if dist > MapGen.CampRadius and t ~= "W" and t ~= "R" then
				local r = rng:NextNumber()
				local forest = noise(x / 9 + ox + 191, y / 9 + oy + 191)
				if t == "K" then
					-- mana crystals grow out of the cliff faces that look down on low ground
					local below = terrainAt(x, y + 1)
					local southLow = below ~= nil and below ~= "K" and not high[GridMath.toIndex(x, y + 1)]
					if southLow and r < 0.09 then
						resources[i] = "m"
					end
				elseif t == "S" then
					local nearWater = false
					for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
						if terrainAt(x + d[1], y + d[2]) == "W" then
							nearWater = true
						end
					end
					if nearWater and r < 0.22 then
						resources[i] = "r"
					elseif r < 0.05 then
						resources[i] = "c"
					end
				elseif t == "D" then
					if r < 0.16 then
						resources[i] = "B"
					elseif r < 0.19 then
						resources[i] = "c"
					end
				else -- G / Y
					if forest > 0.02 and r < 0.75 then
						resources[i] = if rng:NextNumber() < 0.85 then "P" else "T"
					elseif forest > 0 and r < 0.25 then
						resources[i] = "u"
					elseif r < 0.03 then
						resources[i] = "b"
					elseif r < 0.045 then
						resources[i] = "u"
					elseif r < 0.055 then
						resources[i] = "P"
					elseif r < 0.065 then
						resources[i] = "B"
					end
				end
			end
		end
	end

	-- Guarantee a playable amount of key resources.
	local function ensure(code: string, minimum: number, allowed: { [string]: boolean }, minDist: number)
		local count = 0
		for i = 1, N * N do
			if resources[i] == code then
				count += 1
			end
		end
		local attempts = 0
		while count < minimum and attempts < 8000 do
			attempts += 1
			local x, y = rng:NextInteger(0, N - 1), rng:NextInteger(0, N - 1)
			local i = GridMath.toIndex(x, y)
			local dx, dy = x - center, y - center
			if allowed[terrain[i]] and resources[i] == EMPTY and math.sqrt(dx * dx + dy * dy) > minDist then
				resources[i] = code
				count += 1
			end
		end
	end
	ensure("b", 20, { G = true, Y = true }, 7)
	ensure("m", 18, { K = true }, 0)
	ensure("B", 50, { D = true, G = true, Y = true }, 8)
	ensure("r", 14, { S = true }, 8)
	ensure("c", 14, { S = true, D = true }, 8)
	MapGen.addWildCrops(terrain, resources, seed)

	return table.concat(terrain), table.concat(resources)
end

-- Wild wheat and wild carrots on open grass, wheat more common than carrots (5:3, the
-- owner's 50% / 30%). Also run once on older saves that predate them (ColonyService).
-- Only fills empty grass tiles at least 8 tiles from the island centre.
function MapGen.addWildCrops(terrain: { string }, resources: { string }, seed: number)
	local rng = Random.new(seed + 9187)
	local N = GameConfig.GridSize
	local center = math.floor(N / 2)
	for _, crop in { { "w", 25 }, { "k", 15 } } do
		local placed, attempts = 0, 0
		while placed < crop[2] and attempts < 6000 do
			attempts += 1
			local x, y = rng:NextInteger(0, N - 1), rng:NextInteger(0, N - 1)
			local i = GridMath.toIndex(x, y)
			local t = terrain[i]
			if (t == "G" or t == "Y") and resources[i] == GameConfig.Empty and math.abs(x - center) + math.abs(y - center) > 8 then
				resources[i] = crop[1]
				placed += 1
			end
		end
	end
end

return MapGen
