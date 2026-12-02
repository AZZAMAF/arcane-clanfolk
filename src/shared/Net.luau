--!strict
-- Remote registry. The server creates every remote at startup; clients wait for them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = {}

Net.FolderName = "ArcaneRemotes"

Net.Events = {
	"ColonyDelta", -- server -> client: batched changes every sim tick
	"DesignateZone", -- client -> server: (kind, x1, y1, x2, y2)
	"CancelArea", -- client -> server: (x1, y1, x2, y2) clears zones and blueprints
	"PlaceBlueprint", -- client -> server: (buildingType, x, y)
	"SetPriority", -- client -> server: (colonistId, job, value)
	"Possess", -- client -> server: (colonistId or nil to release)
	"PossessMove", -- client -> server: (x, y) predicted position while in Play mode
	"PossessInteract", -- client -> server: (targetX, targetY) gather / pick up
	"PossessCorrection", -- server -> client: (x, y) authoritative position after a rejected move
	"StartResearch", -- client -> server: (topicId)
	"CancelResearch", -- client -> server: ()
	"QueueCraft", -- client -> server: (recipeId, count)
	"CancelCraft", -- client -> server: (queueIndex)
	"Equip", -- client -> server: (colonistId, slot, itemId or nil to unequip)
	"SetSlotLock", -- client -> server: (colonistId, slot, locked)
	"CommandAttack", -- client -> server: (colonistId, wolf or animal id) the villager hunts it down
	"SetJob", -- client -> server: (colonistId, job or nil for Any)
	"BuyCosmetic", -- client -> server: (cosmeticId) pays premium Mana
	"SetCosmetic", -- client -> server: (colonistId, slot, cosmeticId or "None" or nil for the starter)
	"BuyMana", -- client -> server: (pack index) prompts a Robux purchase
	"ProfileUpdated", -- server -> client: ({ Mana, Owned })
}

Net.Functions = {
	"GetColonySnapshot",
	"GetProfile",
}

function Net.setupServer()
	local folder = ReplicatedStorage:FindFirstChild(Net.FolderName)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = Net.FolderName
		folder.Parent = ReplicatedStorage
	end
	assert(folder)
	for _, name in Net.Events do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
	for _, name in Net.Functions do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteFunction")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

local function folder(): Instance
	return ReplicatedStorage:WaitForChild(Net.FolderName)
end

function Net.event(name: string): RemoteEvent
	return folder():WaitForChild(name) :: RemoteEvent
end

function Net.func(name: string): RemoteFunction
	return folder():WaitForChild(name) :: RemoteFunction
end

return Net
