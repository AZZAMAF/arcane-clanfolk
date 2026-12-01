--!strict
-- Raw materials, crafted goods, resource nodes on the island, and the "Idea" unlocks
-- that turn gathering milestones into new buildings and recipes.

export type ItemDef = {
	DisplayName: string,
	Tier: string, -- "Basic" | "Deep" | "Refined" | "Arcane"
	Color: Color3,
	FoodValue: number?, -- hunger restored when eaten
	Icon: string?, -- name of the user's icon art (art/icons/<Icon>.png)
	Slot: string?, -- equipment slot for gear: Head | Body | Tool | Weapon | Accessory
	Order: number,
}

export type ResourceNodeDef = {
	Code: string, -- single character stored in the map string
	DisplayName: string,
	Zone: string, -- which designation (GameConfig.ZoneKinds) harvests it
	Verb: string,
	Item: string,
	Yield: number,
	WorkSeconds: number, -- at work speed 1.0
	Walkable: boolean,
}

export type IdeaDef = {
	DisplayName: string,
	Description: string,
	Requirements: { [string]: number }, -- lifetime gathered totals
	Unlocks: { string }, -- building ids
	Order: number,
}

local Config = {}

Config.Items = {
	-- Basic (island surface)
	Wood = { DisplayName = "Wood", Tier = "Basic", Color = Color3.fromRGB(176, 120, 70), Icon = "wood", Order = 1 },
	Stone = { DisplayName = "Stone", Tier = "Basic", Color = Color3.fromRGB(160, 160, 170), Icon = "stone", Order = 2 },
	Berries = { DisplayName = "Berries", Tier = "Basic", Color = Color3.fromRGB(214, 52, 86), FoodValue = 22, Icon = "berries", Order = 3 },
	Fish = { DisplayName = "Raw Fish", Tier = "Basic", Color = Color3.fromRGB(120, 170, 210), FoodValue = 20, Icon = "raw_fish", Order = 4 },
	Reeds = { DisplayName = "Fiber", Tier = "Basic", Color = Color3.fromRGB(178, 186, 90), Icon = "fiber", Order = 5 },
	Clay = { DisplayName = "Clay", Tier = "Basic", Color = Color3.fromRGB(196, 116, 78), Icon = "clay", Order = 6 },
	Mushroom = { DisplayName = "Mushroom", Tier = "Basic", Color = Color3.fromRGB(190, 110, 70), FoodValue = 15, Icon = "mushroom", Order = 7 },
	RawMeat = { DisplayName = "Raw Meat", Tier = "Basic", Color = Color3.fromRGB(200, 70, 70), FoodValue = 18, Icon = "raw_meat", Order = 8 },
	Carrot = { DisplayName = "Carrot", Tier = "Basic", Color = Color3.fromRGB(240, 130, 40), FoodValue = 20, Icon = "carrot", Order = 9 },
	-- Deep (mines only, Milestone 5)
	IronOre = { DisplayName = "Iron Ore", Tier = "Deep", Color = Color3.fromRGB(190, 130, 100), Order = 10 },
	-- Refined (crafting, later milestones)
	IronIngot = { DisplayName = "Iron Ingot", Tier = "Refined", Color = Color3.fromRGB(200, 200, 210), Order = 20 },
	Charcoal = { DisplayName = "Charcoal", Tier = "Refined", Color = Color3.fromRGB(60, 56, 60), Order = 21 },
	CutStone = { DisplayName = "Cut Stone", Tier = "Refined", Color = Color3.fromRGB(190, 186, 176), Order = 22 },
	PreservedFood = { DisplayName = "Preserved Food", Tier = "Refined", Color = Color3.fromRGB(170, 100, 60), FoodValue = 45, Order = 23 },
	CookedFish = { DisplayName = "Cooked Fish", Tier = "Refined", Color = Color3.fromRGB(200, 160, 90), FoodValue = 40, Icon = "cooked_fish", Order = 24 },
	CookedMeat = { DisplayName = "Cooked Meat", Tier = "Refined", Color = Color3.fromRGB(150, 80, 50), FoodValue = 45, Icon = "cooked_meat", Order = 25 },
	Bread = { DisplayName = "Bread", Tier = "Refined", Color = Color3.fromRGB(214, 160, 80), FoodValue = 35, Icon = "bread", Order = 26 },
	-- Gear (crafted later; equipment slots from PRD 3.1a)
	Axe = { DisplayName = "Axe", Tier = "Gear", Color = Color3.fromRGB(150, 150, 160), Icon = "axe", Slot = "Tool", Order = 40 },
	Pickaxe = { DisplayName = "Pickaxe", Tier = "Gear", Color = Color3.fromRGB(150, 150, 160), Icon = "pickaxe", Slot = "Tool", Order = 41 },
	Hoe = { DisplayName = "Hoe", Tier = "Gear", Color = Color3.fromRGB(150, 150, 160), Icon = "hoe", Slot = "Tool", Order = 42 },
	WateringCan = { DisplayName = "Watering Can", Tier = "Gear", Color = Color3.fromRGB(150, 160, 170), Icon = "watering_can", Slot = "Tool", Order = 43 },
	FishingRod = { DisplayName = "Fishing Rod", Tier = "Gear", Color = Color3.fromRGB(150, 110, 70), Icon = "fishing_rod", Slot = "Tool", Order = 44 },
	Sickle = { DisplayName = "Sickle", Tier = "Gear", Color = Color3.fromRGB(150, 150, 160), Icon = "sickle", Slot = "Tool", Order = 45 },
	WoodenSword = { DisplayName = "Wooden Sword", Tier = "Gear", Color = Color3.fromRGB(170, 120, 70), Icon = "wooden_sword", Slot = "Weapon", Order = 46 },
	StoneSword = { DisplayName = "Stone Sword", Tier = "Gear", Color = Color3.fromRGB(140, 140, 140), Icon = "stone_sword", Slot = "Weapon", Order = 47 },
	Spear = { DisplayName = "Spear", Tier = "Gear", Color = Color3.fromRGB(150, 120, 80), Icon = "spear", Slot = "Weapon", Order = 48 },
	Bow = { DisplayName = "Bow", Tier = "Gear", Color = Color3.fromRGB(150, 100, 60), Icon = "bow", Slot = "Weapon", Order = 49 },
	LeatherArmor = { DisplayName = "Leather Armor", Tier = "Gear", Color = Color3.fromRGB(140, 90, 60), Icon = "leather_armor", Slot = "Body", Order = 50 },
	Backpack = { DisplayName = "Backpack", Tier = "Gear", Color = Color3.fromRGB(150, 110, 60), Icon = "backpack", Slot = "Accessory", Order = 51 },
	Waterskin = { DisplayName = "Waterskin", Tier = "Gear", Color = Color3.fromRGB(150, 90, 50), Icon = "waterskin", Slot = "Accessory", Order = 52 },
	-- Arcane
	ManaCrystal = { DisplayName = "Mana Crystal", Tier = "Arcane", Color = Color3.fromRGB(110, 220, 245), Icon = "mana_crystal", Order = 30 },
	EnchantedRune = { DisplayName = "Enchanted Rune", Tier = "Arcane", Color = Color3.fromRGB(170, 120, 230), Order = 31 },
	SpellTome = { DisplayName = "Spell Tome", Tier = "Arcane", Color = Color3.fromRGB(120, 80, 170), Order = 32 },
} :: { [string]: ItemDef }

-- Resource nodes on the island surface, keyed by their map code.
Config.ResourceNodes = {
	T = { Code = "T", DisplayName = "Oak Tree", Zone = "Chop", Verb = "Chopping", Item = "Wood", Yield = 4, WorkSeconds = 4.5, Walkable = false },
	P = { Code = "P", DisplayName = "Pine Tree", Zone = "Chop", Verb = "Chopping", Item = "Wood", Yield = 3, WorkSeconds = 3.5, Walkable = false },
	B = { Code = "B", DisplayName = "Boulder", Zone = "Mine", Verb = "Mining", Item = "Stone", Yield = 3, WorkSeconds = 5, Walkable = false },
	m = { Code = "m", DisplayName = "Mana Crystal", Zone = "Mine", Verb = "Mining", Item = "ManaCrystal", Yield = 2, WorkSeconds = 7, Walkable = false },
	c = { Code = "c", DisplayName = "Clay Deposit", Zone = "Mine", Verb = "Digging", Item = "Clay", Yield = 2, WorkSeconds = 4, Walkable = true },
	b = { Code = "b", DisplayName = "Berry Bush", Zone = "Forage", Verb = "Foraging", Item = "Berries", Yield = 3, WorkSeconds = 2, Walkable = true },
	r = { Code = "r", DisplayName = "Reeds", Zone = "Forage", Verb = "Cutting", Item = "Reeds", Yield = 2, WorkSeconds = 2, Walkable = true },
	u = { Code = "u", DisplayName = "Thicket", Zone = "Chop", Verb = "Clearing", Item = "Wood", Yield = 1, WorkSeconds = 2, Walkable = false },
} :: { [string]: ResourceNodeDef }

Config.Ideas = {
	SurvivalBasics = {
		DisplayName = "Survival Basics",
		Description = "Every clan knows how to sleep warm and build a fence.",
		Requirements = {},
		Unlocks = { "Bed", "Well", "WoodWall" },
		Order = 1,
	},
	Woodworking = {
		DisplayName = "Woodworking",
		Description = "Enough timber to think about proper tools.",
		Requirements = { Wood = 15 },
		Unlocks = { "Workbench" },
		Order = 2,
	},
	Hearthcraft = {
		DisplayName = "Hearthcraft",
		Description = "Stone and wood together make a fire that lasts the night.",
		Requirements = { Stone = 20, Wood = 10 },
		Unlocks = { "StoneHearth" },
		Order = 3,
	},
	Masonry = {
		DisplayName = "Masonry",
		Description = "Stack stone high enough and it becomes a wall.",
		Requirements = { Stone = 30 },
		Unlocks = { "StoneWall" },
		Order = 4,
	},
	FoodPreservation = {
		DisplayName = "Food Preservation",
		Description = "Dry the harvest so winter doesn't win.",
		Requirements = { Berries = 20, Reeds = 10 },
		Unlocks = { "DryingRack" },
		Order = 5,
	},
	Pottery = {
		DisplayName = "Pottery & Kilns",
		Description = "Clay hardens in fire. A kiln could melt ore too.",
		Requirements = { Clay = 12, Stone = 15 },
		Unlocks = { "Kiln" },
		Order = 6,
	},
	ArcaneInsight = {
		DisplayName = "Arcane Insight",
		Description = "The crystals hum. Someone should listen.",
		Requirements = { ManaCrystal = 15 },
		Unlocks = { "ArcaneAltar" },
		Order = 7,
	},
	Bartering = {
		DisplayName = "Bartering",
		Description = "A surplus is only useful if someone else wants it.",
		Requirements = { Wood = 60, Stone = 40, Berries = 30 },
		Unlocks = { "TradePost" },
		Order = 8,
	},
} :: { [string]: IdeaDef }

function Config.foodItems(): { string }
	local list = {}
	for id, def in Config.Items do
		if def.FoodValue then
			table.insert(list, id)
		end
	end
	table.sort(list, function(a, b)
		return (Config.Items[a].FoodValue or 0) > (Config.Items[b].FoodValue or 0)
	end)
	return list
end

return Config
