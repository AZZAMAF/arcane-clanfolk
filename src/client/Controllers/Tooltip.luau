--!strict
-- One shared tooltip: a small parchment card with a title and a few lines of text.
--
-- Tooltip.attach(button, getContent) shows it next to a button on mouse hover, and on
-- touch screens after holding the button for a moment (hover doesn't exist there).
-- Tooltip.showAt(screenPos, title, body) / Tooltip.hide() are for things that aren't
-- GUI buttons, such as villagers on the map.

local UserInputService = game:GetService("UserInputService")

local UITheme = require(script.Parent.UITheme)

local Tooltip = {}

local HOVER_DELAY = 0.15
local HOLD_DELAY = 0.45
local MAX_W = 260

local frame: Frame
local titleLabel: TextLabel
local bodyLabel: TextLabel
local owner: any = nil -- what is showing the tooltip right now
local token = 0

local function viewport(): Vector2
	local cam = workspace.CurrentCamera
	return if cam then cam.ViewportSize else Vector2.new(1200, 800)
end

local function place(pos: Vector2, preferRight: boolean)
	local size = frame.AbsoluteSize
	local vp = viewport()
	local x = if preferRight then pos.X else pos.X + 16
	local y = pos.Y + (if preferRight then 0 else 16)
	if x + size.X > vp.X - 8 then
		x = pos.X - size.X - 16
	end
	if y + size.Y > vp.Y - 8 then
		y = vp.Y - size.Y - 8
	end
	frame.Position = UDim2.fromOffset(math.max(8, x), math.max(8, y))
end

local function fill(title: string, body: string)
	titleLabel.Text = title
	bodyLabel.Text = body
	bodyLabel.Visible = body ~= ""
end

function Tooltip.showAt(pos: Vector2, title: string, body: string, who: any?)
	owner = who or "map"
	fill(title, body)
	frame.Visible = true
	place(pos, false)
end

function Tooltip.hide(who: any?)
	if who ~= nil and owner ~= who then
		return
	end
	token += 1
	owner = nil
	frame.Visible = false
end

-- getContent is called each time, so the text can change (counts, locked state, ...).
function Tooltip.attach(button: GuiObject, getContent: () -> (string, string))
	local function showNow()
		local title, body = getContent()
		owner = button
		fill(title, body)
		frame.Visible = true
		local p = button.AbsolutePosition
		local s = button.AbsoluteSize
		place(Vector2.new(p.X + s.X + 10, p.Y), true)
	end
	local function showLater(delay: number)
		token += 1
		local mine = token
		task.delay(delay, function()
			if token == mine then
				showNow()
			end
		end)
	end
	button.MouseEnter:Connect(function()
		if UserInputService.MouseEnabled then
			showLater(HOVER_DELAY)
		end
	end)
	button.MouseLeave:Connect(function()
		token += 1
		Tooltip.hide(button)
	end)
	-- touch: hold to read, lift to close
	button.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			showLater(HOLD_DELAY)
		end
	end)
	button.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			token += 1
			task.delay(1.2, function()
				Tooltip.hide(button)
			end)
		end
	end)
end

function Tooltip.init(parent: Instance)
	local gui = UITheme.screenGui("Tooltip", 50)
	gui.Parent = parent

	local outer, inner = UITheme.panel("Tip", gui)
	outer.AutomaticSize = Enum.AutomaticSize.XY
	outer.Size = UDim2.fromOffset(0, 0)
	outer.Visible = false
	frame = outer
	UITheme.padding(outer, 4)
	inner.Position = UDim2.new()
	inner.Size = UDim2.fromOffset(0, 0)
	inner.AutomaticSize = Enum.AutomaticSize.XY
	UITheme.padding(inner, 8)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 4)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = inner

	titleLabel = UITheme.label("", 12, inner, UITheme.Font)
	titleLabel.LayoutOrder = 1
	titleLabel.AutomaticSize = Enum.AutomaticSize.X
	titleLabel.Size = UDim2.fromOffset(0, 16)

	bodyLabel = UITheme.label("", 18, inner)
	bodyLabel.LayoutOrder = 2
	bodyLabel.RichText = true
	bodyLabel.TextWrapped = true
	bodyLabel.TextColor3 = UITheme.InkSoft
	bodyLabel.AutomaticSize = Enum.AutomaticSize.Y
	bodyLabel.Size = UDim2.fromOffset(MAX_W, 0)
end

return Tooltip
