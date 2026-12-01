--!strict
-- Tile grid math and A* pathfinding. Tiles are 0-based (x, y) with x to the right and
-- y downward. Flat indices are 1-based: index = y * N + x + 1, so per-tile strings and
-- arrays can be indexed directly.

local GameConfig = require(script.Parent.Config.GameConfig)

local N = GameConfig.GridSize
local NN = N * N

local GridMath = {}

GridMath.Size = N
GridMath.Count = NN

function GridMath.toIndex(x: number, y: number): number
	return y * N + x + 1
end

function GridMath.fromIndex(index: number): (number, number)
	local z = index - 1
	return z % N, z // N
end

function GridMath.inBounds(x: number, y: number): boolean
	return x >= 0 and y >= 0 and x < N and y < N
end

function GridMath.manhattan(a: number, b: number): number
	local ax, ay = GridMath.fromIndex(a)
	local bx, by = GridMath.fromIndex(b)
	return math.abs(ax - bx) + math.abs(ay - by)
end

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and math.abs(v) < 1e6
end

-- Validates untrusted rectangle input, then returns it normalised (x1 <= x2, y1 <= y2)
-- and clamped to the grid. Returns nil if any value is not a usable number.
function GridMath.clampRect(x1: any, y1: any, x2: any, y2: any): (number?, number?, number?, number?)
	if not (isFiniteNumber(x1) and isFiniteNumber(y1) and isFiniteNumber(x2) and isFiniteNumber(y2)) then
		return nil, nil, nil, nil
	end
	local ax, bx = math.floor(math.min(x1, x2)), math.floor(math.max(x1, x2))
	local ay, by = math.floor(math.min(y1, y2)), math.floor(math.max(y1, y2))
	if bx < 0 or by < 0 or ax >= N or ay >= N then
		return nil, nil, nil, nil
	end
	return math.max(ax, 0), math.max(ay, 0), math.min(bx, N - 1), math.min(by, N - 1)
end

GridMath.isFiniteNumber = isFiniteNumber

local DX = { 1, -1, 0, 0 }
local DY = { 0, 0, 1, -1 }

function GridMath.neighbors4(index: number): { number }
	local x, y = GridMath.fromIndex(index)
	local out = {}
	for d = 1, 4 do
		local nx, ny = x + DX[d], y + DY[d]
		if GridMath.inBounds(nx, ny) then
			table.insert(out, GridMath.toIndex(nx, ny))
		end
	end
	return out
end

export type PathQuery = {
	isWalkable: (index: number) -> boolean,
	isGoal: (index: number) -> boolean,
	heuristicTarget: number,
	maxExpanded: number?,
}

-- A* over 4-connected tiles. The start tile is never checked for walkability so a
-- colonist standing on a freshly built wall can still walk out. Returns the list of
-- tiles to step through (excluding the start), {} if the start is already a goal, or
-- nil if no goal is reachable.
function GridMath.findPath(start: number, query: PathQuery): { number }?
	if query.isGoal(start) then
		return {}
	end

	local tx, ty = GridMath.fromIndex(query.heuristicTarget)
	local maxExpanded = query.maxExpanded or NN

	-- Binary min-heap with lazy deletion; nodes and f-scores live in parallel arrays.
	local heapNode: { number } = {}
	local heapF: { number } = {}
	local heapSize = 0

	local function push(node: number, f: number)
		heapSize += 1
		local i = heapSize
		heapNode[i] = node
		heapF[i] = f
		while i > 1 do
			local parent = i // 2
			if heapF[parent] <= heapF[i] then
				break
			end
			heapNode[parent], heapNode[i] = heapNode[i], heapNode[parent]
			heapF[parent], heapF[i] = heapF[i], heapF[parent]
			i = parent
		end
	end

	local function pop(): number
		local top = heapNode[1]
		heapNode[1] = heapNode[heapSize]
		heapF[1] = heapF[heapSize]
		heapNode[heapSize] = nil :: any
		heapF[heapSize] = nil :: any
		heapSize -= 1
		local i = 1
		while true do
			local l, r = i * 2, i * 2 + 1
			local smallest = i
			if l <= heapSize and heapF[l] < heapF[smallest] then
				smallest = l
			end
			if r <= heapSize and heapF[r] < heapF[smallest] then
				smallest = r
			end
			if smallest == i then
				break
			end
			heapNode[smallest], heapNode[i] = heapNode[i], heapNode[smallest]
			heapF[smallest], heapF[i] = heapF[i], heapF[smallest]
			i = smallest
		end
		return top
	end

	local g: { [number]: number } = { [start] = 0 }
	local cameFrom: { [number]: number } = {}
	local closed: { [number]: boolean } = {}
	local expanded = 0

	local sx, sy = GridMath.fromIndex(start)
	push(start, math.abs(sx - tx) + math.abs(sy - ty))

	while heapSize > 0 do
		local current = pop()
		if closed[current] then
			continue
		end
		if query.isGoal(current) then
			local path = {}
			local node = current
			while node ~= start do
				table.insert(path, 1, node)
				node = cameFrom[node]
			end
			return path
		end
		closed[current] = true
		expanded += 1
		if expanded > maxExpanded then
			return nil
		end

		local cx, cy = GridMath.fromIndex(current)
		local baseG = g[current]
		for d = 1, 4 do
			local nx, ny = cx + DX[d], cy + DY[d]
			if nx >= 0 and ny >= 0 and nx < N and ny < N then
				local neighbor = ny * N + nx + 1
				if not closed[neighbor] and query.isWalkable(neighbor) then
					local tentative = baseG + 1
					local known = g[neighbor]
					if known == nil or tentative < known then
						g[neighbor] = tentative
						cameFrom[neighbor] = current
						push(neighbor, tentative + math.abs(nx - tx) + math.abs(ny - ty))
					end
				end
			end
		end
	end

	return nil
end

-- Cheap deterministic hash (0..1) used for visual variety and map generation.
function GridMath.hash01(a: number, b: number, c: number): number
	local h = bit32.bxor(a * 374761393, b * 668265263, c * 2147483647)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = (h * 1274126177) % 4294967296
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return (h % 1000003) / 1000003
end

return GridMath
