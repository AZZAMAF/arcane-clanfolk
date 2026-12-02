--!strict
-- Card for a clicked wolf or wild animal (docs/REVISIONS.md #16): name, health bar and
-- what it is doing. Follows the creature until it is gone; Escape or the x closes it.
local UserInputService = game:GetService("UserInputService")
local State = require(script.Parent.ClientColonyState)
local UITheme = require(script.Parent.UITheme)

local CreatureInfo = {}

local panel: Frame
local title: TextLabel
local status: TextLabel
local fill: Frame
local shownKind: string? = nil
local shownId: string? = nil

local STATE_TEXT: { [string]: string } = {
	Hunt = "Hunting", Bite = "Biting!", Flee = "Backing off", Leave = "Leaving",
	Idle = "Standing", Graze = "Grazing", Rest = "Resting", Walk = "Wandering", Run = "Running", Alert = "On alert",
}

local function find(): { Name: string, State: string, Health: number, Max: number }?
	if shownKind == "wolf" then
		for _, w in State.Wolves do
			if w.Id == shownId then
				return { Name = "Wolf", State = w.State, Health = w.Health or 0, Max = w.MaxHealth or 1 }
			end
		end
	elseif shownKind == "animal" then
		for _, a in State.Animals do
			if a.Id == shownId then
				local name = string.upper(string.sub(a.Kind, 1, 1)) .. string.sub(a.Kind, 2)
				return { Name = name .. (if a.Tamed then " (tame)" else ""), State = a.State, Health = a.Health or 0, Max = a.MaxHealth or 1 }
			end
		end
	end
	return nil
end

local function refresh()
	if not panel.Visible then
		return
	end
	local info = find()
	if not info then
		panel.Visible = false
		return
	end
	title.Text = info.Name
	fill.Size = UDim2.fromScale(math.clamp(info.Health / info.Max, 0, 1), 1)
	status.Text = string.format("Health %d/%d   %s", math.max(0, math.floor(info.Health)), info.Max, STATE_TEXT[info.State] or info.State)
end

function CreatureInfo.show(kind: string, id: string)
	shownKind, shownId = kind, id
	panel.Visible = true
	refresh()
end

function CreatureInfo.hide()
	panel.Visible = false
end

function CreatureInfo.init(parent: Instance)
	local gui = UITheme.screenGui("CreatureInfo", 7)
	gui.Parent = parent
	local outer, inner = UITheme.panel("Creature", gui)
	outer.AnchorPoint = Vector2.new(0.5, 0)
	outer.Position = UDim2.new(0.5, 0, 0, 70)
	outer.Size = UDim2.fromOffset(260, 84)
	outer.Visible = false
	panel = outer
	title = UITheme.label("", 18, inner, UITheme.Font)
	title.Position = UDim2.fromOffset(8, 4)
	title.Size = UDim2.new(1, -40, 0, 22)
	local close = UITheme.button("x", inner)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -4, 0, 4)
	close.Size = UDim2.fromOffset(24, 24)
	close.MouseButton1Click:Connect(CreatureInfo.hide)
	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = UITheme.ParchmentDark
	bar.BorderSizePixel = 0
	bar.Position = UDim2.fromOffset(8, 32)
	bar.Size = UDim2.new(1, -16, 0, 12)
	bar.Parent = inner
	UITheme.corner(bar, 4)
	fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.fromRGB(200, 60, 60)
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = bar
	UITheme.corner(fill, 4)
	status = UITheme.label("", 14, inner)
	status.Position = UDim2.fromOffset(8, 48)
	status.Size = UDim2.new(1, -16, 0, 20)
	State.ColonistsUpdated:Connect(refresh)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.Escape then
			CreatureInfo.hide()
		end
	end)
end

return CreatureInfo
