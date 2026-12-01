--!strict
-- Deterministic island generation. Same seed -> same island, so a map can always be
-- rebuilt from its seed if a save is damaged.

local GameConfig = require(script.Parent.Config.GameConfig)
local GridMath = require(script.Parent.GridMath)

local N = GameConfig.GridSize
local EMPTY = GameConfig.Empty

local MapGen = {}

MapGen.CampRadius = 6 -- clear grass around the island centre where the clan starts

-- Returns terrainString, resourceString (one character per tile).
function MapGen.generate(seed: number): (string, string)
	local rng = Random.new(seed)
	local ox, oy = rng:NextNumber(0, 500), rng:NextNumber(0, 500)
	local terrain: { string } = table.create(N * N, "G")
	local resources: { string } = table.create(N * N, EMPTY)
	local center = (N - 1) / 2
	local maxR = N / 2

	for y = 0, N - 1 do
		for x = 0, N - 1 do
			local i = GridMath.toIndex(x, y)
			local dx, dy = x - center, y - center
			local dist = math.sqrt(dx * dx + dy * dy)
			-- Island falloff: high in the middle, sinking toward the edges.
			local falloff = 1 - math.clamp(dist / maxR, 0, 1) ^ 2.4
			local coast = math.noise(x / 13 + ox, y / 13 + oy) * 0.75 + math.noise(x / 5 + ox, y / 5 + oy, 3) * 0.25
			local height = falloff * 0.85 + coast
			local pond = math.noise(x / 8 + ox + 333, y / 8 + oy + 333)
			local rocky = math.noise(x / 10 + ox + 77, y / 10 + oy + 77)
			local forest = math.noise(x / 8 + ox + 191, y / 8 + oy + 191)

			local t = "G"
			if dist <= MapGen.CampRadius + 2 then
				t = "G"
			elseif height < 0.2 or (pond > 0.36 and dist > 12) then
				t = "W" -- sea, plus a few inland ponds
			elseif height < 0.3 or (pond > 0.3 and dist > 12) then
				t = "S"
			elseif rocky > 0.16 then
				t = "D"
			end
			terrain[i] = t

			if dist > MapGen.CampRadius and t ~= "W" then
				local roll = rng:NextNumber()
				if t == "S" then
					if roll < 0.16 then
						resources[i] = "r"
					elseif roll < 0.21 then
						resources[i] = "c"
					end
				elseif t == "D" then
					if roll < 0.24 then
						resources[i] = "B"
					elseif roll < 0.26 then
						resources[i] = "m"
					elseif roll < 0.3 then
						resources[i] = "c"
					end
				else
					if forest > 0.06 and roll < 0.7 then
						resources[i] = if rng:NextNumber() < 0.35 then "P" else "T"
					elseif roll < 0.035 then
						resources[i] = "b"
					elseif roll < 0.05 then
						resources[i] = "T"
					elseif roll < 0.055 then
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
		while count < minimum and attempts < 4000 do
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
	ensure("b", 14, { G = true }, MapGen.CampRadius + 1)
	ensure("m", 12, { D = true, G = true }, 14)
	ensure("B", 30, { D = true, G = true }, MapGen.CampRadius + 2)
	ensure("r", 10, { S = true, G = true }, MapGen.CampRadius + 2)
	ensure("c", 10, { S = true, D = true }, MapGen.CampRadius + 2)

	return table.concat(terrain), table.concat(resources)
end

return MapGen
