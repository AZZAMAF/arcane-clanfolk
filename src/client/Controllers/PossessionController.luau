--!strict
-- Play mode on the client. The possessed colonist moves instantly from local input
-- (client prediction with tile collision); the position is streamed to the server,
-- which validates it and snaps us back if it disagrees.
--   WASD / arrows: move      E: gather or pick up      Q: stop playing

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GridMath = require(Shared:WaitForChild("GridMath"))
local Net = require(Shared:WaitForChild("Net"))
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig"))
local ItemsConfig = require(ConfigFolder:WaitForChild("ItemsAndIdeasConfig"))

local State = require(script.Parent.ClientColonyState)
local PixelMapRenderer = require(script.Parent.PixelMapRenderer)
local ZoneAndBuildController = require(script.Parent.ZoneAndBuildController)
local UITheme = require(script.Parent.UITheme)

local N = GameConfig.GridSize
local SEND_INTERVAL = 1 / GameConfig.Possession.SendRate
local HALF = 0.3 -- half size of the colonist's collision box, in tiles

local PossessionController = {}

local player = Players.LocalPlayer
local possessedId: string? = nil
local posX, posY = 0, 0
local facingX, facingY = 0, 1
local lastSent = 0
local lastSentX, lastSentY = -1, -1
local touchDir = Vector2.zero
local hint: Frame
local hintText: TextLabel
local touchPad: Frame
local playPrompt: TextButton

local function blocked(x: number, y: number): boolean
	-- check the four corners of the collision box around the tile-centre point
	for _, cx in { x + 0.5 - HALF, x + 0.5 + HALF } do
		for _, cy in { y + 0.5 - HALF, y + 0.5 + HALF } do
			local tx, ty = math.floor(cx), math.floor(cy)
			if not GridMath.inBounds(tx, ty) or not State.isWalkable(GridMath.toIndex(tx, ty)) then
				return true
			end
		end
	end
	return false
end

local function inputDirection(): Vector2
	if UserInputService:GetFocusedTextBox() then
		return Vector2.zero
	end
	local x, y = 0, 0
	if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
		x -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
		x += 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then
		y -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then
		y += 1
	end
	local v = Vector2.new(x, y) + touchDir
	if v.Magnitude > 1 then
		v = v.Unit
	end
	return v
end

local function stopLocal()
	if possessedId then
		PixelMapRenderer.LocalPositions[possessedId] = nil
	end
	possessedId = nil
	PixelMapRenderer.PanKeysEnabled = true
	PixelMapRenderer.setFollow(nil)
	ZoneAndBuildController.PlayMode = false
	hint.Visible = false
	touchPad.Visible = false
end

function PossessionController.possess(id: string?)
	if id == nil then
		Net.event("Possess"):FireServer(nil)
		stopLocal()
		return
	end
	local view = State.Colonists[id]
	if not view then
		return
	end
	if possessedId and possessedId ~= id then
		PixelMapRenderer.LocalPositions[possessedId] = nil
	end
	possessedId = id
	posX, posY = math.round(view.X), math.round(view.Y)
	PixelMapRenderer.LocalPositions[id] = Vector2.new(posX, posY)
	PixelMapRenderer.PanKeysEnabled = false
	PixelMapRenderer.setFollow(function()
		return posX, posY
	end)
	-- the toolbar stays usable: the player can keep managing the clan while playing
	ZoneAndBuildController.PlayMode = true
	State.select(id)
	hint.Visible = true
	touchPad.Visible = UserInputService.TouchEnabled
	Net.event("Possess"):FireServer(id)
end

function PossessionController.isPlaying(): boolean
	return possessedId ~= nil
end

local function interact()
	if not possessedId then
		return
	end
	local here = GridMath.toIndex(math.clamp(math.round(posX), 0, N - 1), math.clamp(math.round(posY), 0, N - 1))
	local tx, ty = GridMath.fromIndex(here)
	-- something right under our feet wins, otherwise use the tile we're facing
	if State.Ground[here] == nil and State.Resources[here] == GameConfig.Empty then
		tx += facingX
		ty += facingY
	end
	if GridMath.inBounds(tx, ty) then
		Net.event("PossessInteract"):FireServer(tx, ty)
	end
end

-- Floating "Play" button above the selected colonist.
local function updatePrompt()
	local selected = State.SelectedColonist
	local view = if selected then State.Colonists[selected] else nil
	if not view or possessedId == selected or (view.PossessedBy ~= nil and view.PossessedBy ~= player.UserId) then
		playPrompt.Visible = false
		return
	end
	local x, y = PixelMapRenderer.colonistPosition(view.Id)
	if x == nil or y == nil then
		playPrompt.Visible = false
		return
	end
	local screen = PixelMapRenderer.worldToScreen(x + 0.5, y)
	playPrompt.Position = UDim2.fromOffset(screen.X, screen.Y - 22)
	playPrompt.Text = "Play as " .. view.Name
	playPrompt.Visible = true
end

local function update(dt: number)
	updatePrompt()
	local id = possessedId
	if not id then
		return
	end
	local view = State.Colonists[id]
	if not view or (view.PossessedBy ~= nil and view.PossessedBy ~= player.UserId) then
		stopLocal()
		return
	end

	local dir = inputDirection()
	local working = view.State == "Working"
	if dir.Magnitude > 0.01 then
		local speed = GameConfig.ColonistSpeed
		if table.find(view.Traits, "Nimble") then
			speed *= 1.15
		end
		if view.Needs.Hunger <= 0 then
			speed *= 0.7
		end
		local step = dir * speed * math.min(dt, 0.1)
		-- move each axis separately so we slide along walls
		if not blocked(posX + step.X, posY) then
			posX += step.X
		end
		if not blocked(posX, posY + step.Y) then
			posY += step.Y
		end
		posX = math.clamp(posX, 0, N - 1)
		posY = math.clamp(posY, 0, N - 1)
		if math.abs(dir.X) > math.abs(dir.Y) then
			facingX, facingY = if dir.X > 0 then 1 else -1, 0
		else
			facingX, facingY = 0, if dir.Y > 0 then 1 else -1
		end
	end
	PixelMapRenderer.LocalPositions[id] = Vector2.new(posX, posY)

	local now = os.clock()
	if now - lastSent >= SEND_INTERVAL and (math.abs(posX - lastSentX) > 0.01 or math.abs(posY - lastSentY) > 0.01) then
		lastSent = now
		lastSentX, lastSentY = posX, posY
		Net.event("PossessMove"):FireServer(posX, posY)
	end

	local status = if working then view.Activity .. "..." else "WASD move  -  E gather / drink / fight  -  Q stop"
	local carry = if view.CarryItem and ItemsConfig.Items[view.CarryItem]
		then string.format("  -  Carrying %d %s (walk onto a stockpile)", view.CarryCount, ItemsConfig.Items[view.CarryItem].DisplayName)
		else ""
	local warn = ""
	if view.Needs.Hunger < GameConfig.Needs.HungerThreshold then
		warn = "  -  Hungry!"
	elseif view.Needs.Sleep < GameConfig.Needs.SleepThreshold then
		warn = "  -  Sleepy!"
	end
	hintText.Text = string.format("Playing as %s  -  %s%s%s", view.Name, status, carry, warn)
	hintText.TextColor3 = if warn ~= "" then UITheme.Bad else UITheme.Ink
end

local function makeTouchPad(gui: ScreenGui)
	local pad = Instance.new("Frame")
	pad.Name = "TouchPad"
	pad.BackgroundTransparency = 1
	pad.AnchorPoint = Vector2.new(0, 1)
	pad.Position = UDim2.new(0, 20, 1, -90)
	pad.Size = UDim2.fromOffset(170, 170)
	pad.Visible = false
	pad.Parent = gui
	local dirs = {
		{ Label = "^", Pos = UDim2.fromOffset(57, 0), Dir = Vector2.new(0, -1) },
		{ Label = "v", Pos = UDim2.fromOffset(57, 114), Dir = Vector2.new(0, 1) },
		{ Label = "<", Pos = UDim2.fromOffset(0, 57), Dir = Vector2.new(-1, 0) },
		{ Label = ">", Pos = UDim2.fromOffset(114, 57), Dir = Vector2.new(1, 0) },
	}
	for _, d in dirs do
		local b = UITheme.button(d.Label, pad)
		b.Position = d.Pos
		b.Size = UDim2.fromOffset(56, 56)
		b.TextSize = 24
		b.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				touchDir = d.Dir
			end
		end)
		b.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				if touchDir == d.Dir then
					touchDir = Vector2.zero
				end
			end
		end)
	end
	local e = UITheme.button("E", gui)
	e.Name = "InteractButton"
	e.AnchorPoint = Vector2.new(1, 1)
	e.Position = UDim2.new(1, -30, 1, -100)
	e.Size = UDim2.fromOffset(72, 72)
	e.TextSize = 28
	e.Visible = false
	e.MouseButton1Click:Connect(interact)
	pad:GetPropertyChangedSignal("Visible"):Connect(function()
		e.Visible = pad.Visible
	end)
	return pad
end

function PossessionController.init(parent: Instance)
	local gui = UITheme.screenGui("PlayMode", 8)
	gui.Parent = parent

	local outer, inner = UITheme.panel("PlayHint", gui)
	outer.AnchorPoint = Vector2.new(0.5, 1)
	outer.Position = UDim2.new(0.5, 0, 1, -76)
	outer.Size = UDim2.fromOffset(760, 40)
	outer.Visible = false
	hint = outer
	hintText = UITheme.label("", 16, inner)
	hintText.Size = UDim2.fromScale(1, 1)
	hintText.TextXAlignment = Enum.TextXAlignment.Center
	hintText.TextScaled = true

	touchPad = makeTouchPad(gui)

	playPrompt = UITheme.button("Play", gui)
	playPrompt.Name = "PlayPrompt"
	playPrompt.AnchorPoint = Vector2.new(0.5, 1)
	playPrompt.Size = UDim2.fromOffset(150, 30)
	playPrompt.AutomaticSize = Enum.AutomaticSize.X
	playPrompt.BackgroundColor3 = UITheme.Accent
	playPrompt.TextColor3 = UITheme.Ink
	playPrompt.TextSize = 16
	playPrompt.Visible = false
	playPrompt.MouseButton1Click:Connect(function()
		local selected = State.SelectedColonist
		if selected then
			PossessionController.possess(selected)
		end
	end)

	Net.event("PossessCorrection").OnClientEvent:Connect(function(x: number, y: number)
		if possessedId then
			posX, posY = x, y
			lastSentX, lastSentY = x, y
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not possessedId then
			return
		end
		if input.KeyCode == Enum.KeyCode.E then
			interact()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			-- left click acts where the mouse points: swing at a wolf or animal there (the
			-- weapon's reach decides if it lands), or gather / pick up / drink next to you
			local wx, wy = PixelMapRenderer.screenToWorld(UserInputService:GetMouseLocation())
			Net.event("PossessInteract"):FireServer(wx, wy)
		elseif input.KeyCode == Enum.KeyCode.Q then
			PossessionController.possess(nil)
		end
	end)

	RunService.RenderStepped:Connect(update)
end

return PossessionController
