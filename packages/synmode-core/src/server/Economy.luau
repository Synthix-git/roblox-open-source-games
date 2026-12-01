--!strict
local RunService = game:GetService("RunService")
local SharedTable = require(game:GetService("ReplicatedStorage").SYNMODECore.Table)
local Economy = {}
Economy.__index = Economy
local MAX_INTEGER = 9007199254740991
local RECEIPT_LIMIT = 128

export type Transaction = { id: string, currencies: { [string]: number }?, items: { [string]: number }? }
export type Config = { currencies: { [string]: { maxBalance: number } }, inventory: any? }

local function integer(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) <= MAX_INTEGER and value % 1 == 0
end
local function idValid(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= 128 and utf8.len(value) ~= nil
end
local function equalMap(a: any, b: any): boolean
	for key, value in a do if b[key] ~= value then return false end end
	for key, value in b do if a[key] ~= value then return false end end
	return true
end

function Economy.new(config: Config): any
	assert(type(config) == "table" and type(config.currencies) == "table", "currencies required")
	local count = 0
	for id, definition in config.currencies do
		count += 1
		assert(count <= 128 and idValid(id) and type(definition) == "table", "invalid currency definition")
		assert(integer(definition.maxBalance) and definition.maxBalance >= 0, "invalid maxBalance")
	end
	assert(config.inventory == nil or type(config.inventory.ApplyDraft) == "function", "invalid inventory service")
	return setmetatable({ _currencies = SharedTable.copy(config.currencies), _inventory = config.inventory }, Economy)
end

local function normalize(self: any, transaction: any, context: string?): (any?, string?)
	if type(transaction) ~= "table" then return nil, "invalid transaction" end
	if transaction.id ~= nil and not idValid(transaction.id) then return nil, "invalid receipt ID" end
	local result = { id = transaction.id, currencies = {}, items = {}, context = context or "economy" }
	local total = 0
	for _, name in { "currencies", "items" } do
		local deltas = transaction[name]
		if deltas ~= nil and type(deltas) ~= "table" then return nil, "invalid deltas" end
		for id, delta in deltas or {} do
			total += 1
			if total > 640 or not idValid(id) or not integer(delta) or delta == 0 then return nil, "invalid delta" end
			if name == "currencies" and not self._currencies[id] then return nil, "unknown currency" end
			result[name][id] = delta
		end
	end
	if total == 0 then return nil, "empty transaction" end
	if next(result.items) ~= nil and not self._inventory then return nil, "inventory service required" end
	return result, nil
end

local function receipts(draft: any): (any?, string?)
	local values = draft.economyReceipts
	if values == nil then return {}, nil end
	if type(values) ~= "table" then return nil, "invalid receipt history" end
	local count = 0
	local seen = {}
	for index, receipt in values do
		count += 1
		if not integer(index) or index < 1 or index > RECEIPT_LIMIT or type(receipt) ~= "table"
			or not idValid(receipt.id) or seen[receipt.id] or type(receipt.context) ~= "string"
			or type(receipt.currencies) ~= "table" or type(receipt.items) ~= "table" then return nil, "invalid receipt history" end
		seen[receipt.id] = true
	end
	if count ~= #values then return nil, "invalid receipt history" end
	return SharedTable.copy(values), nil
end

-- Internal composition hooks for modules operating inside one Profile:Update.
function Economy.FindReceipt(_self: any, draft: any, id: string): (any?, string?)
	local history, message = receipts(draft)
	if not history then return nil, message end
	for _, receipt in history do if receipt.id == id then return receipt, nil end end
	return nil, nil
end

function Economy.ApplyDraft(self: any, draft: any, transaction: any, context: string?): (boolean, string?, boolean?)
	if not RunService:IsServer() then return false, "server only" end
	if type(draft) ~= "table" then return false, "invalid draft" end
	local normalized, message = normalize(self, transaction, context)
	if not normalized then return false, message end
	local history, historyError = receipts(draft)
	if not history then return false, historyError end
	if normalized.id then
		for _, receipt in history do
			if receipt.id == normalized.id then
				if receipt.context == normalized.context and equalMap(receipt.currencies, normalized.currencies) and equalMap(receipt.items, normalized.items) then
					return true, nil, true
				end
				return false, "receipt conflict"
			end
		end
	end
	if draft.balances ~= nil and type(draft.balances) ~= "table" then return false, "invalid stored balances" end
	local balances: { [string]: number } = {}
	local count = 0
	for id, amount in draft.balances or {} do
		count += 1
		local definition = self._currencies[id]
		if count > 128 or not definition or not integer(amount) or amount < 0 or amount > definition.maxBalance then return false, "invalid stored balances" end
		balances[id] = amount
	end
	for id, delta in normalized.currencies do
		local amount = (balances[id] or 0) + delta
		if not integer(amount) or amount < 0 or amount > self._currencies[id].maxBalance then return false, "currency balance out of bounds" end
		balances[id] = amount
	end
	if next(normalized.items) ~= nil then
		local ok, reason = self._inventory:ApplyDraft(draft, normalized.items)
		if not ok then return false, reason end
	end
	draft.balances = balances
	if normalized.id then
		table.insert(history, normalized)
		if #history > RECEIPT_LIMIT then table.remove(history, 1) end
		draft.economyReceipts = history
	end
	return true, nil, false
end

local function commit(self: any, profile: any, transaction: any): (boolean, string?)
	if not RunService:IsServer() then return false, "server only" end
	local normalized, message = normalize(self, transaction, nil)
	if not normalized then return false, message end
	if not profile:IsActive() then return false, "profile inactive" end
	return profile:Update(function(draft)
		local ok, reason = self:ApplyDraft(draft, normalized)
		if not ok then error(reason, 0) end
	end)
end

function Economy.Transaction(self: any, profile: any, transaction: Transaction): (boolean, string?)
	if type(transaction) ~= "table" or not idValid(transaction.id) then return false, "receipt ID required" end
	return commit(self, profile, transaction)
end
function Economy.Credit(self: any, profile: any, currency: string, amount: number): (boolean, string?)
	if not idValid(currency) or not integer(amount) or amount <= 0 then return false, "invalid credit" end
	return commit(self, profile, { currencies = { [currency] = amount } })
end
function Economy.Debit(self: any, profile: any, currency: string, amount: number): (boolean, string?)
	if not idValid(currency) or not integer(amount) or amount <= 0 then return false, "invalid debit" end
	return commit(self, profile, { currencies = { [currency] = -amount } })
end

return Economy
