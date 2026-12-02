--!strict
-- Workbench recipes, keyed by the item they make (ItemsAndIdeasConfig.Items). A recipe can
-- be queued once it is unlocked (ResearchConfig.StartingUnlocks or a finished topic).
-- Villagers with Craft priority take the materials from the stockpile when they start,
-- work WorkSeconds (scaled by Craft skill) at a Workbench and put Output items back.

export type RecipeDef = {
	Station: string, -- building type that crafts it
	Cost: { [string]: number },
	WorkSeconds: number,
	Output: number,
	Order: number,
	AutoCook: boolean?, -- hearth recipes villagers cook on their own when the queue is empty
}

local RecipesConfig = {}

RecipesConfig.Recipes = {
	WoodenSword = { Station = "Workbench", Cost = { Wood = 4 }, WorkSeconds = 8, Output = 1, Order = 1 },
	WoodenAxe = { Station = "Workbench", Cost = { Wood = 4 }, WorkSeconds = 8, Output = 1, Order = 0 },
	WoodenSpatula = { Station = "Workbench", Cost = { Wood = 2 }, WorkSeconds = 5, Output = 1, Order = 8 },
	Hoe = { Station = "Workbench", Cost = { Wood = 3, Stone = 2 }, WorkSeconds = 10, Output = 1, Order = 9 },
	Hammer = { Station = "Workbench", Cost = { Wood = 2, Stone = 3 }, WorkSeconds = 10, Output = 1, Order = 10 },
	FishingRod = { Station = "Workbench", Cost = { Wood = 3, Reeds = 3 }, WorkSeconds = 10, Output = 1, Order = 11 },
	FryingPan = { Station = "Workbench", Cost = { Stone = 4, Wood = 1 }, WorkSeconds = 12, Output = 1, Order = 12 },
	Axe = { Station = "Workbench", Cost = { Wood = 3, Stone = 2 }, WorkSeconds = 10, Output = 1, Order = 2 },
	Pickaxe = { Station = "Workbench", Cost = { Wood = 3, Stone = 3 }, WorkSeconds = 10, Output = 1, Order = 3 },
	Sickle = { Station = "Workbench", Cost = { Wood = 2, Stone = 2 }, WorkSeconds = 9, Output = 1, Order = 4 },
	StoneSword = { Station = "Workbench", Cost = { Wood = 2, Stone = 4 }, WorkSeconds = 12, Output = 1, Order = 5 },
	Spear = { Station = "Workbench", Cost = { Wood = 3, Stone = 2, Reeds = 1 }, WorkSeconds = 12, Output = 1, Order = 6 },
	Bow = { Station = "Workbench", Cost = { Wood = 4, Reeds = 4 }, WorkSeconds = 14, Output = 1, Order = 7 },
	-- cooking at a Stone Hearth (REVISIONS #11); Craft-priority villagers cook these on their own
	CookedMeat = { Station = "StoneHearth", Cost = { RawMeat = 1 }, WorkSeconds = 6, Output = 1, Order = 20, AutoCook = true },
	CookedFish = { Station = "StoneHearth", Cost = { Fish = 1 }, WorkSeconds = 6, Output = 1, Order = 21, AutoCook = true },
	Bread = { Station = "StoneHearth", Cost = { Wheat = 3 }, WorkSeconds = 10, Output = 1, Order = 22, AutoCook = true },
} :: { [string]: RecipeDef }

RecipesConfig.MaxQueue = 10

return RecipesConfig
