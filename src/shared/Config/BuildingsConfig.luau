--!strict
-- Buildings players can place as blueprints. Which ones are available comes from
-- ResearchConfig (starting unlocks and research topics).
-- Colonists haul the cost from a stockpile
-- and then spend BuildSeconds of work (scaled by their Build skill) to finish them.

export type BuildingDef = {
	DisplayName: string,
	Description: string,
	Cost: { [string]: number },
	BuildSeconds: number,
	MaxHealth: number,
	Walkable: boolean,
	Order: number,
	Sleeps: number?, -- how many colonists can sleep here at once
	StarterOnly: boolean?, -- part of the starting camp, not in the build menu
	Drinks: boolean?, -- villagers can drink here
}

local BuildingsConfig = {
	-- Starting camp (placed for free on a new island)
	Tent = {
		DisplayName = "Tent",
		Description = "A canvas shelter from the first night. Sleeps three.",
		Cost = { Wood = 4, Reeds = 4 },
		BuildSeconds = 5,
		MaxHealth = 50,
		Walkable = true,
		Order = 0,
		Sleeps = 3,
		StarterOnly = true,
	},
	Campfire = {
		DisplayName = "Campfire",
		Description = "The heart of the camp.",
		Cost = { Wood = 3 },
		BuildSeconds = 3,
		MaxHealth = 40,
		Walkable = false,
		Order = 0,
		StarterOnly = true,
	},
	Chest = {
		DisplayName = "Supply Chest",
		Description = "What the clan carried ashore.",
		Cost = { Wood = 6 },
		BuildSeconds = 4,
		MaxHealth = 60,
		Walkable = false,
		Order = 0,
		StarterOnly = true,
	},
	Bed = {
		DisplayName = "Straw Bed",
		Description = "Colonists sleep faster in a bed than on the ground.",
		Cost = { Wood = 6 },
		BuildSeconds = 6,
		MaxHealth = 60,
		Walkable = true,
		Order = 1,
		Sleeps = 1,
	},
	Well = {
		DisplayName = "Well",
		Description = "Fresh water by the camp, so thirsty villagers don't walk to the shore.",
		Cost = { Stone = 8, Wood = 4 },
		BuildSeconds = 8,
		MaxHealth = 150,
		Walkable = false,
		Order = 1.5,
		Drinks = true,
	},
	WoodWall = {
		DisplayName = "Log Wall",
		Description = "Keeps wind and wanderers out.",
		Cost = { Wood = 2 },
		BuildSeconds = 3,
		MaxHealth = 120,
		Walkable = false,
		Order = 2,
	},
	Workbench = {
		DisplayName = "Workbench",
		Description = "Crafting station: queue wooden and stone gear here (Craft panel, key C).",
		Cost = { Wood = 12 },
		BuildSeconds = 8,
		MaxHealth = 100,
		Walkable = false,
		Order = 3,
	},
	ResearchTable = {
		DisplayName = "Research Table",
		Description = "Study new tools and buildings: pick a topic in the Research panel (key I).",
		Cost = { Wood = 8 },
		BuildSeconds = 6,
		MaxHealth = 80,
		Walkable = false,
		Order = 3,
	},
	StoneHearth = {
		DisplayName = "Stone Hearth",
		Description = "Warms the room in winter and cooks food.",
		Cost = { Stone = 12, Wood = 4 },
		BuildSeconds = 10,
		MaxHealth = 200,
		Walkable = false,
		Order = 4,
	},
	StoneWall = {
		DisplayName = "Stone Wall",
		Description = "Tougher than logs. Raiders will notice.",
		Cost = { Stone = 3 },
		BuildSeconds = 5,
		MaxHealth = 300,
		Walkable = false,
		Order = 5,
	},
	DryingRack = {
		DisplayName = "Drying Rack",
		Description = "Turns berries and fish into preserved winter food.",
		Cost = { Wood = 6, Reeds = 6 },
		BuildSeconds = 6,
		MaxHealth = 80,
		Walkable = false,
		Order = 6,
	},
	Kiln = {
		DisplayName = "Clay Kiln",
		Description = "Fires pottery and smelts ore brought up from the mines.",
		Cost = { Stone = 16, Clay = 10 },
		BuildSeconds = 12,
		MaxHealth = 220,
		Walkable = false,
		Order = 7,
	},
	ArcaneAltar = {
		DisplayName = "Arcane Altar",
		Description = "Awakens a colonist's elemental affinity (Milestone 3).",
		Cost = { Stone = 20, ManaCrystal = 10 },
		BuildSeconds = 16,
		MaxHealth = 250,
		Walkable = false,
		Order = 8,
	},
	TradePost = {
		DisplayName = "Trade Post",
		Description = "Trade with clanmates and send caravans (Milestone 4).",
		Cost = { Wood = 40, Stone = 20 },
		BuildSeconds = 18,
		MaxHealth = 250,
		Walkable = false,
		Order = 9,
	},
} :: { [string]: BuildingDef }

return BuildingsConfig
