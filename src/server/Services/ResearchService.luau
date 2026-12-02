--!strict
-- Research Table (docs/superpowers/specs/2026-12-02-research-crafting-design.md).
-- The player starts one topic at a time from the Research panel; its cost leaves the
-- stockpile right away. From then on the topic's mission counts what villagers do
-- (record), and villagers with Craft priority add work at a Research Table (addWork).
-- When both are done the topic's buildings and recipes unlock. Cancelling refunds the cost.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local ResearchConfig = require(Shared:WaitForChild("Config"):WaitForChild("ResearchConfig"))
local ColonyService = require(script.Parent.ColonyService)

type Colony = ColonyService.Colony

local ResearchService = {}

local function dirty(colony: Colony)
	colony.Pending.ResearchDirty = true
end

function ResearchService.canStart(colony: Colony, topicId: string): string?
	local topic = ResearchConfig.Topics[topicId]
	local research = colony.Save.Research
	if not topic then
		return "Unknown topic."
	end
	if research.Completed[topicId] then
		return "Already researched."
	end
	if research.Active then
		return "Finish or cancel the current research first."
	end
	for _, need in topic.Requires do
		if not research.Completed[need] then
			return "Research " .. ResearchConfig.Topics[need].DisplayName .. " first."
		end
	end
	for item, n in topic.Cost do
		if (colony.Save.Stockpile[item] or 0) < n then
			return "Not enough in the stockpile."
		end
	end
	return nil
end

local function tryComplete(colony: Colony)
	local research = colony.Save.Research
	local active = research.Active
	if not active then
		return
	end
	local topic = ResearchConfig.Topics[active.Id]
	if active.Mission >= topic.Mission.Count and active.Work >= topic.WorkSeconds then
		research.Completed[active.Id] = true
		research.Active = nil
		ColonyService.unlock(colony, topic.Unlocks)
		ColonyService.notice(colony, "Research done: " .. topic.DisplayName .. "!")
		dirty(colony)
	end
end

-- Mission progress: called where work finishes (AI and Play mode) and when wolves are hit.
function ResearchService.record(colony: Colony, kind: string, detail: string?, amount: number?)
	local active = colony.Save.Research.Active
	if not active then
		return
	end
	local mission = ResearchConfig.Topics[active.Id].Mission
	if mission.Kind ~= kind or (mission.Detail ~= nil and mission.Detail ~= detail) then
		return
	end
	if active.Mission >= mission.Count then
		return
	end
	active.Mission = math.min(mission.Count, active.Mission + (amount or 1))
	dirty(colony)
	tryComplete(colony)
end

-- True while the active topic still needs time at a Research Table.
function ResearchService.needsWork(colony: Colony): boolean
	local active = colony.Save.Research.Active
	return active ~= nil and active.Work < ResearchConfig.Topics[active.Id].WorkSeconds
end

function ResearchService.addWork(colony: Colony, seconds: number)
	local active = colony.Save.Research.Active
	if not active then
		return
	end
	active.Work = math.min(ResearchConfig.Topics[active.Id].WorkSeconds, active.Work + seconds)
	dirty(colony)
	tryComplete(colony)
end

local function onStart(player: Player, topicId: any)
	local colony = ColonyService.getForRequest(player)
	if not colony or typeof(topicId) ~= "string" then
		return
	end
	local problem = ResearchService.canStart(colony, topicId)
	if problem then
		ColonyService.notice(colony, problem)
		return
	end
	local topic = ResearchConfig.Topics[topicId]
	local paid: { [string]: number } = {}
	for item, n in topic.Cost do
		paid[item] = ColonyService.withdraw(colony, item, n)
	end
	colony.Save.Research.Active = { Id = topicId, Paid = paid, Mission = 0, Work = 0 }
	ColonyService.notice(colony, "Researching " .. topic.DisplayName .. ": " .. topic.Mission.Text .. ", and work at a Research Table.")
	dirty(colony)
end

local function onCancel(player: Player)
	local colony = ColonyService.getForRequest(player)
	if not colony then
		return
	end
	local active = colony.Save.Research.Active
	if not active then
		return
	end
	for item, n in active.Paid do
		ColonyService.refund(colony, item, n)
	end
	colony.Save.Research.Active = nil
	ColonyService.notice(colony, "Research cancelled; the cost went back to the stockpile.")
	dirty(colony)
end

function ResearchService.init()
	Net.event("StartResearch").OnServerEvent:Connect(onStart)
	Net.event("CancelResearch").OnServerEvent:Connect(onCancel)
end

return ResearchService
