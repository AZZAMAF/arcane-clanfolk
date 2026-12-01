--!strict
-- Buildings players can place as blueprints. Colonists haul the cost from a stockpile
-- and then spend BuildSeconds of work (scaled by their Build skill) to finish them.

export type BuildingDef = {
	DisplayName: string,
	Description: string,
	Cost: { [string]: number },
	BuildSeconds: number,
	MaxHealth: number,
	Walkable: boolean,
	Idea: string, -- ItemsAndIdeasConfig.Ideas key that unlocks it
	Order: number,
}

local BuildingsConfig = {
	Bed = {
		DisplayName = "Straw Bed",
		Description = "Colonists sleep faster in a bed than on the ground.",
		Cost = { Wood = 6 },
		BuildSeconds = 6,
		MaxHealth = 60,
		Walkable = true,
		Idea = "SurvivalBasics",
		Order = 1,
	},
	WoodWall = {
		DisplayName = "Log Wall",
		Description = "Keeps wind and wanderers out.",
		Cost = { Wood = 2 },
		BuildSeconds = 3,
		MaxHealth = 120,
		Walkable = false,
		Idea = "SurvivalBasics",
		Order = 2,
	},
	Workbench = {
		DisplayName = "Workbench",
		Description = "Crafting station for tools and furniture (recipes arrive in a later milestone).",
		Cost = { Wood = 12 },
		BuildSeconds = 8,
		MaxHealth = 100,
		Walkable = false,
		Idea = "Woodworking",
		Order = 3,
	},
	StoneHearth = {
		DisplayName = "Stone Hearth",
		Description = "Warms the room in winter and cooks food.",
		Cost = { Stone = 12, Wood = 4 },
		BuildSeconds = 10,
		MaxHealth = 200,
		Walkable = false,
		Idea = "Hearthcraft",
		Order = 4,
	},
	StoneWall = {
		DisplayName = "Stone Wall",
		Description = "Tougher than logs. Raiders will notice.",
		Cost = { Stone = 3 },
		BuildSeconds = 5,
		MaxHealth = 300,
		Walkable = false,
		Idea = "Masonry",
		Order = 5,
	},
	DryingRack = {
		DisplayName = "Drying Rack",
		Description = "Turns berries and fish into preserved winter food.",
		Cost = { Wood = 6, Reeds = 6 },
		BuildSeconds = 6,
		MaxHealth = 80,
		Walkable = false,
		Idea = "FoodPreservation",
		Order = 6,
	},
	Kiln = {
		DisplayName = "Clay Kiln",
		Description = "Fires pottery and smelts ore brought up from the mines.",
		Cost = { Stone = 16, Clay = 10 },
		BuildSeconds = 12,
		MaxHealth = 220,
		Walkable = false,
		Idea = "Pottery",
		Order = 7,
	},
	ArcaneAltar = {
		DisplayName = "Arcane Altar",
		Description = "Awakens a colonist's elemental affinity (Milestone 3).",
		Cost = { Stone = 20, ManaCrystal = 10 },
		BuildSeconds = 16,
		MaxHealth = 250,
		Walkable = false,
		Idea = "ArcaneInsight",
		Order = 8,
	},
	TradePost = {
		DisplayName = "Trade Post",
		Description = "Trade with clanmates and send caravans (Milestone 4).",
		Cost = { Wood = 40, Stone = 20 },
		BuildSeconds = 18,
		MaxHealth = 250,
		Walkable = false,
		Idea = "Bartering",
		Order = 9,
	},
} :: { [string]: BuildingDef }

return BuildingsConfig
