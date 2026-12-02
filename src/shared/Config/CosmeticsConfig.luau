--!strict
-- Cosmetics: looks only, never stats (the game stays free of pay-to-win). Players own
-- cosmetics on their profile (CosmeticService) and dress any villager in them.
-- Price is in premium Mana, which players buy with Robux (ManaPacks); Price 0 is a free
-- starter every villager can wear.
--
-- Art: art/characters/layers/<folder>/<Art>.png, drawn on the shared 32x48 villager
-- canvas. A version for one body type is "<Art>@<body>.png" (body: baby, child, teen,
-- male, female); without it the plain file is used for every body.

export type CosmeticDef = {
	DisplayName: string,
	Slot: string, -- Hair | Outfit | Hat | Accessory
	Art: string,
	Price: number,
	Order: number,
}

local CosmeticsConfig = {}

CosmeticsConfig.Slots = { "Hair", "Outfit", "Hat", "Accessory" }

-- layer folder per slot, and the order layers are stacked (first is drawn first)
CosmeticsConfig.Folder = { Hair = "hair", Outfit = "outfit", Hat = "head", Accessory = "accessory" }
CosmeticsConfig.DrawOrder = { "Outfit", "Hair", "Hat", "Accessory" }

-- body types by age; adults are male or female
CosmeticsConfig.Bodies = { "baby", "child", "teen", "male", "female" }
CosmeticsConfig.BabyBelow = 3
CosmeticsConfig.ChildBelow = 13
CosmeticsConfig.TeenBelow = 18
-- babies and children don't work; teens and adults do
CosmeticsConfig.WorkingBodies = { teen = true, male = true, female = true }
-- until a body type has its own drawings, the adult drawing is shown at this size
CosmeticsConfig.FallbackScale = { baby = 0.55, child = 0.72, teen = 0.88, male = 1, female = 1 }

CosmeticsConfig.Items = {
	Hair01 = { DisplayName = "Messy Crop", Slot = "Hair", Art = "hair_01", Price = 0, Order = 1 },
	Hair02 = { DisplayName = "Short Neat", Slot = "Hair", Art = "hair_02", Price = 0, Order = 2 },
	Hair03 = { DisplayName = "Tousled", Slot = "Hair", Art = "hair_03", Price = 0, Order = 3 },
	Hair04 = { DisplayName = "Ponytail", Slot = "Hair", Art = "hair_04", Price = 0, Order = 4 },
	Hair05 = { DisplayName = "Twin Tails", Slot = "Hair", Art = "hair_05", Price = 60, Order = 5 },
	Hair06 = { DisplayName = "Wavy Bob", Slot = "Hair", Art = "hair_06", Price = 60, Order = 6 },
	Hair07 = { DisplayName = "Long Straight", Slot = "Hair", Art = "hair_07", Price = 80, Order = 7 },
	Hair08 = { DisplayName = "Shaggy", Slot = "Hair", Art = "hair_08", Price = 60, Order = 8 },
	Hair09 = { DisplayName = "Long Waves", Slot = "Hair", Art = "hair_09", Price = 100, Order = 9 },
	Hair10 = { DisplayName = "Top Bun", Slot = "Hair", Art = "hair_10", Price = 80, Order = 10 },
	Hair11 = { DisplayName = "Curly", Slot = "Hair", Art = "hair_11", Price = 80, Order = 11 },
	Hair12 = { DisplayName = "Side Braid", Slot = "Hair", Art = "hair_12", Price = 100, Order = 12 },
	VillagerTunic = { DisplayName = "Villager Tunic", Slot = "Outfit", Art = "villager_tunic", Price = 0, Order = 20 },
	BiomancerTunic = { DisplayName = "Leaf Tunic", Slot = "Outfit", Art = "biomancer_tunic", Price = 150, Order = 21 },
	AlchemistRobe = { DisplayName = "Alchemist Robe", Slot = "Outfit", Art = "alchemist_robe", Price = 200, Order = 22 },
	BiomancerCloak = { DisplayName = "Forest Cloak", Slot = "Outfit", Art = "biomancer_cloak", Price = 200, Order = 23 },
	PyromancerRobe = { DisplayName = "Ember Robe", Slot = "Outfit", Art = "pyromancer_robe", Price = 250, Order = 24 },
	CryomancerRobe = { DisplayName = "Frost Robe", Slot = "Outfit", Art = "cryomancer_robe", Price = 250, Order = 25 },
	StrawHat = { DisplayName = "Straw Hat", Slot = "Hat", Art = "straw_hat", Price = 80, Order = 40 },
	ChefHat = { DisplayName = "Chef Hat", Slot = "Hat", Art = "chef_hat", Price = 80, Order = 41 },
	PyromancerHood = { DisplayName = "Ember Hood", Slot = "Hat", Art = "pyromancer_hood", Price = 120, Order = 42 },
	CryomancerHood = { DisplayName = "Frost Hood", Slot = "Hat", Art = "cryomancer_hood", Price = 120, Order = 43 },
	IceCirclet = { DisplayName = "Ice Circlet", Slot = "Hat", Art = "ice_circlet", Price = 150, Order = 44 },
} :: { [string]: CosmeticDef }

-- Robux mana packs. ProductId 0 = not set up yet (create the Developer Products in the
-- Creator Dashboard and paste their ids here); unset packs are hidden in the shop.
CosmeticsConfig.ManaPacks = {
	{ ProductId = 0, Mana = 100, Label = "100 Mana" },
	{ ProductId = 0, Mana = 550, Label = "550 Mana" },
	{ ProductId = 0, Mana = 1200, Label = "1200 Mana" },
}

-- a new profile in Studio starts with this much Mana so the shop can be tested
CosmeticsConfig.StudioStartMana = 1000

function CosmeticsConfig.starters(slot: string): { string }
	local list = {}
	for id, def in CosmeticsConfig.Items do
		if def.Slot == slot and def.Price == 0 then
			table.insert(list, id)
		end
	end
	table.sort(list, function(a, b)
		return CosmeticsConfig.Items[a].Order < CosmeticsConfig.Items[b].Order
	end)
	return list
end

return CosmeticsConfig
