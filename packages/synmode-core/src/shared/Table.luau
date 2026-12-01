--!strict
local Table = {}
export type Limits = { maxDepth: number?, maxNodes: number?, maxStringBytes: number? }

function Table.validateSerializable(value: any, limits: Limits?): (boolean, string?)
	local options = limits or {}
	local maxDepth = if options.maxDepth == nil then 32 else options.maxDepth
	local maxNodes = if options.maxNodes == nil then 10000 else options.maxNodes
	local maxStringBytes = if options.maxStringBytes == nil then 1000000 else options.maxStringBytes
	for _, limit in { maxDepth, maxNodes, maxStringBytes } do
		if type(limit) ~= "number" or limit < 0 or limit ~= limit or limit == math.huge or limit % 1 ~= 0 then
			return false, "limits must be finite nonnegative integers"
		end
	end
	local active: { [any]: boolean } = {}
	local nodes, bytes = 0, 0
	local function visit(current: any, depth: number): (boolean, string?)
		nodes += 1
		if nodes > maxNodes then return false, "node limit exceeded" end
		if depth > maxDepth then return false, "depth limit exceeded" end
		local kind = type(current)
		if kind == "nil" or kind == "boolean" then return true end
		if kind == "number" then
			return current == current and math.abs(current) ~= math.huge, "number must be finite"
		end
		if kind == "string" then
			if utf8.len(current) == nil then return false, "strings must be valid UTF-8" end
			bytes += #current
			if bytes > maxStringBytes then return false, "string byte limit exceeded" end
			return true
		end
		if kind ~= "table" then return false, "unsupported value type: " .. kind end
		if getmetatable(current) ~= nil then return false, "metatables are not serializable" end
		if active[current] then return false, "cyclic table" end
		active[current] = true
		local count, highest = 0, 0
		local hasStrings, hasNumbers = false, false
		for key, child in current do
			count += 1
			if type(key) == "number" and key >= 1 and key < math.huge and key % 1 == 0 then
				hasNumbers = true
				highest = math.max(highest, key)
			elseif type(key) == "string" then hasStrings = true
			else active[current] = nil; return false, "keys must be strings or positive integers" end
			if hasNumbers and hasStrings then active[current] = nil; return false, "mixed table keys" end
			local keyOk, keyError = visit(key, depth + 1)
			if not keyOk then active[current] = nil; return false, keyError end
			local childOk, childError = visit(child, depth + 1)
			if not childOk then active[current] = nil; return false, childError end
		end
		active[current] = nil
		if hasNumbers and highest ~= count then return false, "sparse arrays are not serializable" end
		return true
	end
	local ok, message = visit(value, 0)
	return ok, if ok then nil else message
end

function Table.copy(value: any): any
	local active: { [any]: boolean } = {}
	local copies: { [any]: any } = {}
	local nodes = 0
	local function clone(current: any, depth: number): any
		nodes += 1
		assert(depth <= 64 and nodes <= 100000, "copy traversal limit exceeded")
		local kind = type(current)
		if kind ~= "table" then
			assert(kind == "nil" or kind == "boolean" or kind == "string" or kind == "number", "unsupported copy value")
			return current
		end
		assert(getmetatable(current) == nil, "cannot copy metatable")
		assert(not active[current], "cannot copy cyclic table")
		if copies[current] then return copies[current] end
		active[current] = true
		local result = {}
		copies[current] = result
		for key, child in current do result[clone(key, depth + 1)] = clone(child, depth + 1) end
		active[current] = nil
		return result
	end
	return clone(value, 0)
end

return table.freeze(Table)
