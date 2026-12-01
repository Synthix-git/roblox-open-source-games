--!strict
local RunService = game:GetService("RunService")
local SharedTable = require(game:GetService("ReplicatedStorage").SYNMODECore.Table)
local Progression = {}
Progression.__index = Progression
export type Track = { costs: { number }, currency: string, maxLevel: number }
export type Config = { tracks: { [string]: Track } }
local function integer(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value <= 9007199254740991 and value % 1 == 0
end
local function idValid(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= 128 and utf8.len(value) ~= nil
end

function Progression.new(config: Config, economy: any): any
	assert(type(config) == "table" and type(config.tracks) == "table", "tracks required")
	assert(type(economy) == "table" and type(economy.ApplyDraft) == "function", "economy service required")
	local count = 0
	for id, track in config.tracks do
		count += 1
		assert(count <= 128 and idValid(id) and type(track) == "table", "invalid track")
		assert(integer(track.maxLevel) and track.maxLevel <= 10000 and type(track.costs) == "table", "invalid maxLevel")
		assert(idValid(track.currency) and economy._currencies[track.currency], "unknown track currency")
		local costs = 0
		for level, amount in track.costs do
			costs += 1
			assert(integer(level) and level >= 1 and level <= track.maxLevel and integer(amount) and amount > 0, "invalid upgrade cost")
		end
		assert(costs == track.maxLevel, "one cost per level required")
	end
	return setmetatable({ _tracks = SharedTable.copy(config.tracks), _economy = economy }, Progression)
end

function Progression.Upgrade(self: any, profile: any, trackId: string, receiptId: string?): (boolean, string?)
	if not RunService:IsServer() then return false, "server only" end
	if not idValid(trackId) or not self._tracks[trackId] then return false, "unknown track" end
	if receiptId ~= nil and not idValid(receiptId) then return false, "invalid receipt ID" end
	if not profile:IsActive() then return false, "profile inactive" end
	local track = self._tracks[trackId]
	local context = "progression:" .. trackId
	return profile:Update(function(draft)
		if receiptId then
			local receipt, receiptError = self._economy:FindReceipt(draft, receiptId)
			if receiptError then error(receiptError, 0) end
			if receipt then
				if receipt.context ~= context then error("receipt conflict", 0) end
				return
			end
		end
		if draft.progression ~= nil and type(draft.progression) ~= "table" then error("invalid stored progression", 0) end
		local levels = draft.progression or {}
		local level = levels[trackId] or 0
		if not integer(level) or level > track.maxLevel then error("invalid stored level", 0) end
		if level >= track.maxLevel then error("maximum level reached", 0) end
		local ok, message = self._economy:ApplyDraft(draft, { id = receiptId, currencies = { [track.currency] = -track.costs[level + 1] } }, context)
		if not ok then error(message, 0) end
		levels[trackId] = level + 1
		draft.progression = levels
	end)
end

return Progression
