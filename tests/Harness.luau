--!strict
-- Small engine-native assertion harness. No production dependency on tests.
local Harness = {}

local function equalTrees(actual: any, expected: any, seen: { [any]: any }): boolean
	if actual == expected then return true end
	if typeof(actual) ~= "table" or typeof(expected) ~= "table" then return false end
	if seen[actual] then return seen[actual] == expected end
	seen[actual] = expected
	for key, value in actual do
		if not equalTrees(value, expected[key], seen) then return false end
	end
	for key in expected do
		if actual[key] == nil then return false end
	end
	return true
end

function Harness.new()
	local results = { passed = 0, failed = 0, assertions = 0, failures = {} :: { string }, tests = {} :: { string } }
	local api: any = {}
	function api.equal(actual: any, expected: any, message: string?)
		results.assertions += 1
		assert(actual == expected, message or `Expected {tostring(expected)}, got {tostring(actual)}`)
	end
	function api.truthy(value: any, message: string?)
		results.assertions += 1
		assert(value, message or "Expected a truthy value")
	end
	function api.deepEqual(actual: any, expected: any, message: string?)
		results.assertions += 1
		assert(equalTrees(actual, expected, {}), message or "Tables differ")
	end
	function api.raises(callback: () -> (), message: string?): string
		results.assertions += 1
		local ok, result = pcall(callback)
		assert(not ok, message or "Expected an error")
		return tostring(result)
	end
	function api.test(name: string, callback: () -> ())
		table.insert(results.tests, name)
		local ok, message = xpcall(callback, debug.traceback)
		if ok then
			results.passed += 1
		else
			results.failed += 1
			table.insert(results.failures, `{name}: {tostring(message)}`)
		end
	end
	return api, results
end

return Harness
