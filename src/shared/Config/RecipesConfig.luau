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
}

local RecipesConfig = {}

RecipesConfig.Recipes = {
	WoodenSword = { Station = "Workbench", Cost = { Wood = 4 }, WorkSeconds = 8, Output = 1, Order = 1 },
	Axe = { Station = "Workbench", Cost = { Wood = 3, Stone = 2 }, WorkSeconds = 10, Output = 1, Order = 2 },
	Pickaxe = { Station = "Workbench", Cost = { Wood = 3, Stone = 3 }, WorkSeconds = 10, Output = 1, Order = 3 },
	Sickle = { Station = "Workbench", Cost = { Wood = 2, Stone = 2 }, WorkSeconds = 9, Output = 1, Order = 4 },
	StoneSword = { Station = "Workbench", Cost = { Wood = 2, Stone = 4 }, WorkSeconds = 12, Output = 1, Order = 5 },
	Spear = { Station = "Workbench", Cost = { Wood = 3, Stone = 2, Reeds = 1 }, WorkSeconds = 12, Output = 1, Order = 6 },
	Bow = { Station = "Workbench", Cost = { Wood = 4, Reeds = 4 }, WorkSeconds = 14, Output = 1, Order = 7 },
} :: { [string]: RecipeDef }

RecipesConfig.MaxQueue = 10

return RecipesConfig
