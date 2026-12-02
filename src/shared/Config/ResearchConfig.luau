--!strict
-- Research Table topics (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
-- A topic is started from the Research panel: its Cost is taken from the stockpile, its
-- Mission is counted from what villagers do after that moment, and villagers with Craft
-- priority work WorkSeconds at a Research Table. When both are done, Unlocks (building ids
-- and recipe ids) become available. Every topic is visible; Requires gates the order.

export type MissionDef = {
	Kind: string, -- Chop | Mine | Forage | Build | WolfHit | WolfKill
	Detail: string?, -- optional filter: item id for harvests, building type for Build
	Count: number,
	Text: string,
}

export type TopicDef = {
	DisplayName: string,
	Description: string,
	Requires: { string },
	Cost: { [string]: number },
	Mission: MissionDef,
	WorkSeconds: number, -- at Craft work speed 1.0
	Unlocks: { string },
	Order: number,
}

local ResearchConfig = {}

-- Available from the first day without research.
ResearchConfig.StartingUnlocks = {
	"Tent", "Campfire", "Chest", "Bed", "Well", "WoodWall", "ResearchTable", "Workbench",
	"WoodenSword", "WoodenAxe", "WoodenSpatula", "CookedMeat", "CookedFish", "Bread", -- cooking needs a Stone Hearth (Stoneworking)
}

ResearchConfig.Topics = {
	Stoneworking = {
		DisplayName = "Stoneworking",
		Description = "Lash a sharp stone to a handle and the work goes faster.",
		Requires = {},
		Cost = { Stone = 10, Wood = 5 },
		Mission = { Kind = "Mine", Count = 10, Text = "Mine 10 times" },
		WorkSeconds = 60,
		Unlocks = { "Axe", "Pickaxe", "Sickle", "Hoe", "Hammer", "FryingPan", "StoneHearth" },
		Order = 1,
	},
	Weaponcraft = {
		DisplayName = "Weaponcraft",
		Description = "A stone edge for the wolves that come at night.",
		Requires = { "Stoneworking" },
		Cost = { Stone = 8, Wood = 8, Reeds = 4 },
		Mission = { Kind = "WolfHit", Count = 2, Text = "Hit wolves 2 times" },
		WorkSeconds = 60,
		Unlocks = { "StoneSword", "Spear" },
		Order = 2,
	},
	Fletching = {
		DisplayName = "Fletching",
		Description = "Strike from a distance, out of reach of the teeth.",
		Requires = { "Weaponcraft" },
		Cost = { Wood = 10, Reeds = 10 },
		Mission = { Kind = "WolfKill", Count = 1, Text = "Drive off 1 wolf for good" },
		WorkSeconds = 90,
		Unlocks = { "Bow" },
		Order = 3,
	},
	Masonry = {
		DisplayName = "Masonry",
		Description = "Stack stone high enough and it becomes a wall.",
		Requires = { "Stoneworking" },
		Cost = { Stone = 30 },
		Mission = { Kind = "Build", Detail = "WoodWall", Count = 5, Text = "Build 5 wood walls" },
		WorkSeconds = 60,
		Unlocks = { "StoneWall" },
		Order = 4,
	},
	FoodPreservation = {
		DisplayName = "Food Preservation",
		Description = "Dry the harvest so winter doesn't win.",
		Requires = {},
		Cost = { Berries = 20, Reeds = 10 },
		Mission = { Kind = "Forage", Count = 20, Text = "Forage 20 times" },
		WorkSeconds = 60,
		Unlocks = { "DryingRack", "FishingRod" },
		Order = 5,
	},
	Pottery = {
		DisplayName = "Pottery & Kilns",
		Description = "Clay hardens in fire. A kiln could melt ore too.",
		Requires = { "Stoneworking" },
		Cost = { Clay = 12, Stone = 15 },
		Mission = { Kind = "Mine", Detail = "Clay", Count = 6, Text = "Dig clay 6 times" },
		WorkSeconds = 60,
		Unlocks = { "Kiln" },
		Order = 6,
	},
	ArcaneInsight = {
		DisplayName = "Arcane Insight",
		Description = "The crystals hum. Someone should listen.",
		Requires = { "Pottery" },
		Cost = { ManaCrystal = 15 },
		Mission = { Kind = "Mine", Detail = "ManaCrystal", Count = 5, Text = "Mine mana crystal 5 times" },
		WorkSeconds = 120,
		Unlocks = { "ArcaneAltar" },
		Order = 7,
	},
	Bartering = {
		DisplayName = "Bartering",
		Description = "A surplus is only useful if someone else wants it.",
		Requires = { "Masonry" },
		Cost = { Wood = 60, Stone = 40, Berries = 30 },
		Mission = { Kind = "Build", Detail = "StoneWall", Count = 1, Text = "Build 1 stone wall" },
		WorkSeconds = 120,
		Unlocks = { "TradePost" },
		Order = 8,
	},
} :: { [string]: TopicDef }

-- The topic that unlocks a building or recipe id, if any (for "Needs research: X" labels).
function ResearchConfig.topicFor(unlockId: string): string?
	for id, topic in ResearchConfig.Topics do
		if table.find(topic.Unlocks, unlockId) then
			return id
		end
	end
	return nil
end

return ResearchConfig
