--!strict
local RunService = game:GetService("RunService")
local SharedTable = require(game:GetService("ReplicatedStorage").SYNMODECore.Table)
local Inventory = {}
Inventory.__index = Inventory
local MAX_INTEGER = 9007199254740991

export type Definition = { maxStack: number, weight: number }
export type Config = { definitions: { [string]: Definition }, maxSlots: number, maxWeight: number }
export type Profile = { IsActive: (any) -> boolean, Update: (any, (any) -> ()) -> (boolean, string?), Snapshot: (any) -> any }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function integer(value: any): boolean
	return finite(value) and value % 1 == 0 and math.abs(value) <= MAX_INTEGER
end
local function idValid(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= 128 and utf8.len(value) ~= nil
end

function Inventory.new(config: Config): any
	assert(type(config) == "table" and type(config.definitions) == "table", "definitions required")
	assert(integer(config.maxSlots) and config.maxSlots >= 0 and config.maxSlots <= 512, "maxSlots must be 0..512")
	assert(finite(config.maxWeight) and config.maxWeight >= 0 and config.maxWeight <= MAX_INTEGER, "invalid maxWeight")
	local count = 0
	for id, definition in config.definitions do
		count += 1
		assert(count <= 512 and idValid(id) and type(definition) == "table", "invalid item definition")
		assert(integer(definition.maxStack) and definition.maxStack > 0, "invalid maxStack")
		assert(finite(definition.weight) and definition.weight >= 0 and definition.weight <= MAX_INTEGER, "invalid weight")
	end
	return setmetatable({ _definitions = SharedTable.copy(config.definitions), _maxSlots = config.maxSlots, _maxWeight = config.maxWeight }, Inventory)
end

-- Internal composition hook. Call only on an isolated profile draft.
function Inventory.ApplyDraft(self: any, draft: any, deltas: { [string]: number }): (boolean, string?)
	if not RunService:IsServer() then return false, "server only" end
	if type(draft) ~= "table" or type(deltas) ~= "table" then return false, "invalid inventory input" end
	local current = draft.inventory
	if current ~= nil and type(current) ~= "table" then return false, "invalid stored inventory" end
	local updated: { [string]: number } = {}
	local entries = 0
	for id, amount in current or {} do
		entries += 1
		local definition = self._definitions[id]
		if entries > 512 or not definition or not integer(amount) or amount <= 0 or amount > definition.maxStack then
			return false, "invalid stored inventory"
		end
		updated[id] = amount
	end
	entries = 0
	for id, delta in deltas do
		entries += 1
		local definition = self._definitions[id]
		if entries > 512 or not idValid(id) or not definition or not integer(delta) or delta == 0 then return false, "invalid item delta" end
		local amount = (updated[id] or 0) + delta
		if not integer(amount) or amount < 0 or amount > definition.maxStack then return false, "item balance out of bounds" end
		updated[id] = if amount == 0 then nil else amount
	end
	local slots, weight = 0, 0
	for id, amount in updated do
		slots += 1
		weight += self._definitions[id].weight * amount
		if slots > self._maxSlots or not finite(weight) or weight > self._maxWeight then return false, "inventory capacity exceeded" end
	end
	draft.inventory = updated
	return true, nil
end

local function change(self: any, profile: Profile, id: string, count: number, direction: number): (boolean, string?)
	if not RunService:IsServer() then return false, "server only" end
	if not idValid(id) or not integer(count) or count <= 0 or not self._definitions[id] then return false, "invalid item or count" end
	if not profile:IsActive() then return false, "profile inactive" end
	return profile:Update(function(draft)
		local ok, message = self:ApplyDraft(draft, { [id] = count * direction })
		if not ok then error(message, 0) end
	end)
end

function Inventory.Add(self: any, profile: Profile, id: string, count: number): (boolean, string?)
	return change(self, profile, id, count, 1)
end
function Inventory.Remove(self: any, profile: Profile, id: string, count: number): (boolean, string?)
	return change(self, profile, id, count, -1)
end
function Inventory.Snapshot(_self: any, profile: Profile): { [string]: number }
	assert(RunService:IsServer(), "server only")
	return SharedTable.copy(profile:Snapshot().inventory or {})
end
function Inventory.Count(self: any, profile: Profile, id: string): number
	assert(idValid(id) and self._definitions[id], "unknown item")
	return self:Snapshot(profile)[id] or 0
end

return Inventory
