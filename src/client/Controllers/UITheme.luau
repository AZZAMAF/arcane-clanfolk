--!strict
-- Cozy wood-and-parchment UI helpers so every panel looks like it belongs to the same
-- hand-made village.

local UITheme = {}

UITheme.Wood = Color3.fromRGB(110, 70, 42)
UITheme.WoodDark = Color3.fromRGB(70, 42, 26)
UITheme.WoodLight = Color3.fromRGB(176, 120, 70)
UITheme.Parchment = Color3.fromRGB(246, 230, 190)
UITheme.ParchmentDark = Color3.fromRGB(226, 202, 152)
UITheme.Ink = Color3.fromRGB(64, 40, 26)
UITheme.InkSoft = Color3.fromRGB(120, 88, 60)
UITheme.Accent = Color3.fromRGB(240, 190, 80)
UITheme.Good = Color3.fromRGB(120, 180, 80)
UITheme.Bad = Color3.fromRGB(214, 80, 70)
UITheme.Font = Font.new("rbxasset://fonts/families/PressStart2P.json")
UITheme.BodyFont = Font.fromEnum(Enum.Font.Arcade)

function UITheme.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 6)
	c.Parent = parent
end

function UITheme.stroke(parent: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or UITheme.WoodDark
	s.Thickness = thickness or 3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

function UITheme.padding(parent: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = parent
end

-- A wooden frame with a parchment inside.
function UITheme.panel(name: string, parent: Instance): (Frame, Frame)
	local outer = Instance.new("Frame")
	outer.Name = name
	outer.BackgroundColor3 = UITheme.Wood
	outer.BorderSizePixel = 0
	outer.Parent = parent
	UITheme.corner(outer, 8)
	UITheme.stroke(outer, UITheme.WoodDark, 3)

	local inner = Instance.new("Frame")
	inner.Name = "Inner"
	inner.BackgroundColor3 = UITheme.Parchment
	inner.BorderSizePixel = 0
	inner.Position = UDim2.fromOffset(6, 6)
	inner.Size = UDim2.new(1, -12, 1, -12)
	inner.Parent = outer
	UITheme.corner(inner, 5)
	return outer, inner
end

function UITheme.label(text: string, size: number, parent: Instance?, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.FontFace = font or UITheme.BodyFont
	l.TextColor3 = UITheme.Ink
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.new(1, 0, 0, size + 4)
	if parent then
		l.Parent = parent
	end
	return l
end

function UITheme.button(text: string, parent: Instance?): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = UITheme.WoodLight
	b.BorderSizePixel = 0
	b.Text = text
	b.TextSize = 16
	b.FontFace = UITheme.BodyFont
	b.TextColor3 = UITheme.Parchment
	b.Size = UDim2.fromOffset(96, 34)
	UITheme.corner(b, 6)
	UITheme.stroke(b, UITheme.WoodDark, 2)
	if parent then
		b.Parent = parent
	end
	return b
end

function UITheme.setActive(button: GuiButton, active: boolean)
	button.BackgroundColor3 = if active then UITheme.Accent else UITheme.WoodLight
	if button:IsA("TextButton") and button.TextColor3 ~= UITheme.Bad then
		button.TextColor3 = if active then UITheme.Ink else UITheme.Parchment
	end
end

-- Small horizontal need bar. Returns the frame and a setter (0..100).
function UITheme.bar(parent: Instance, color: Color3): (Frame, (value: number) -> ())
	local back = Instance.new("Frame")
	back.BackgroundColor3 = UITheme.ParchmentDark
	back.BorderSizePixel = 0
	back.Size = UDim2.fromOffset(60, 10)
	back.Parent = parent
	UITheme.corner(back, 3)
	UITheme.stroke(back, UITheme.WoodDark, 1)
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = back
	UITheme.corner(fill, 3)
	return back, function(value: number)
		local v = math.clamp(value / 100, 0, 1)
		fill.Size = UDim2.fromScale(v, 1)
		fill.BackgroundColor3 = if v < 0.25 then UITheme.Bad else color
	end
end

function UITheme.screenGui(name: string, order: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = order
	return gui
end

return UITheme
