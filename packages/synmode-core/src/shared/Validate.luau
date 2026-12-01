--!strict
-- Wire values intentionally support only finite JSON-like primitives and dense arrays.
local Validate = {}
export type Validator = (value: any) -> (boolean, string?)
export type Limits = {maxDepth: number?, maxNodes: number?, maxStringBytes: number?, maxTotalBytes: number?}

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function Validate.number(minimum: number, maximum: number): Validator
	assert(finite(minimum) and finite(maximum) and minimum <= maximum, "Invalid numeric bounds")
	return function(value: any): (boolean, string?)
		local ok = finite(value) and value >= minimum and value <= maximum
		return ok, if ok then nil else "number out of range"
	end
end

function Validate.integer(minimum: number, maximum: number): Validator
	local check = Validate.number(minimum, maximum)
	return function(value: any): (boolean, string?)
		local ok = check(value) and value % 1 == 0
		return ok, if ok then nil else "invalid integer"
	end
end

function Validate.string(maxBytes: number, minBytes: number?): Validator
	local minimum = minBytes or 0
	assert(finite(maxBytes) and maxBytes % 1 == 0 and maxBytes >= minimum and minimum >= 0, "Invalid string bounds")
	return function(value: any): (boolean, string?)
		local ok = type(value) == "string" and #value >= minimum and #value <= maxBytes and utf8.len(value) ~= nil
		return ok, if ok then nil else "invalid string"
	end
end

function Validate.boolean(): Validator
	return function(value: any): (boolean, string?)
		return type(value) == "boolean", if type(value) == "boolean" then nil else "invalid boolean"
	end
end

function Validate.literal(expected: string | number | boolean): Validator
	assert(type(expected) ~= "number" or finite(expected), "Invalid literal")
	return function(value: any): (boolean, string?)
		return value == expected, if value == expected then nil else "invalid literal"
	end
end

function Validate.optional(schema: Validator): Validator
	return function(value: any): (boolean, string?)
		if value == nil then return true, nil end
		return schema(value)
	end
end

function Validate.object(fields: {[string]: Validator}): Validator
	local definitions = table.clone(fields)
	for name, schema in definitions do
		assert(type(name) == "string" and type(schema) == "function", "Invalid object schema")
	end
	return function(value: any): (boolean, string?)
		if type(value) ~= "table" or getmetatable(value) ~= nil then return false, "invalid object" end
		for key in value do
			if definitions[key] == nil then return false, "unknown field" end
		end
		for key, schema in definitions do
			local ok = schema(value[key])
			if not ok then return false, "invalid field" end
		end
		return true, nil
	end
end

function Validate.array(schema: Validator, maxItems: number): Validator
	assert(finite(maxItems) and maxItems >= 0 and maxItems % 1 == 0, "Invalid array bound")
	return function(value: any): (boolean, string?)
		if type(value) ~= "table" or getmetatable(value) ~= nil then return false, "invalid array" end
		local count = 0
		for key, item in value do
			count += 1
			if count > maxItems or type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > maxItems or not schema(item) then
				return false, "invalid array item"
			end
		end
		for index = 1, count do
			if value[index] == nil then return false, "sparse array" end
		end
		return true, nil
	end
end

function Validate.serializable(value: any, limits: Limits?): (boolean, string?)
	local options = limits or {}
	local maxDepth, maxNodes = options.maxDepth or 8, options.maxNodes or 256
	local maxString, maxBytes = options.maxStringBytes or 1024, options.maxTotalBytes or 8192
	for _, limit in {maxDepth, maxNodes, maxString, maxBytes} do
		assert(finite(limit) and limit >= 0 and limit % 1 == 0, "Invalid validation limit")
	end
	local nodes, bytes = 0, 0
	local active: {[any]: boolean} = {}
	local function visit(item: any, depth: number): boolean
		nodes += 1
		if nodes > maxNodes or depth > maxDepth then return false end
		local kind = type(item)
		if kind == "nil" or kind == "boolean" then bytes += 1
		elseif kind == "number" then
			if not finite(item) then return false end
			bytes += 8
		elseif kind == "string" then
			if #item > maxString or utf8.len(item) == nil then return false end
			bytes += #item
		elseif kind == "table" then
			if active[item] or getmetatable(item) ~= nil then return false end
			active[item] = true
			local keyKind: string? = nil
			local count, highest = 0, 0
			for key, child in item do
				local currentKind = type(key)
				if currentKind ~= "string" and currentKind ~= "number" then return false end
				if keyKind and currentKind ~= keyKind then return false end
				keyKind = currentKind
				if currentKind == "number" then
					if not finite(key) or key < 1 or key % 1 ~= 0 or key > maxNodes then return false end
					highest = math.max(highest, key)
				end
				count += 1
				if not visit(key, depth + 1) or not visit(child, depth + 1) then return false end
			end
			active[item] = nil
			if keyKind == "number" and highest ~= count then return false end
		else return false end
		return bytes <= maxBytes
	end
	local ok = visit(value, 0)
	return ok, if ok then nil else "payload exceeds wire policy"
end

function Validate.check(schema: Validator, value: any, limits: Limits?): (boolean, string?)
	local safe, reason = Validate.serializable(value, limits)
	if not safe then return false, reason end
	local thread = coroutine.create(schema)
	local ok, accepted = coroutine.resume(thread, value)
	if coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		return false, "schema must not yield"
	end
	if not ok or accepted ~= true then return false, "schema rejected payload" end
	return true, nil
end

return table.freeze(Validate)
