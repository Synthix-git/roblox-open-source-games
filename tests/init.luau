--!strict
local Harness = require(script.Harness)
local Tests = {}

function Tests.Run(filter: string?)
	local t, results = Harness.new()
	local specs: { ModuleScript } = {}
	for _, descendant in script:GetDescendants() do
		if descendant:IsA("ModuleScript") and string.sub(descendant.Name, -5) == ".spec" then
			if not filter or string.find(descendant:GetFullName(), filter, 1, true) then
				table.insert(specs, descendant)
			end
		end
	end
	table.sort(specs, function(a, b) return a:GetFullName() < b:GetFullName() end)
	assert(#specs > 0, "No matching test specifications")
	for _, spec in specs do
		local ok, message = xpcall(function()
			local run = require(spec) :: any
			assert(type(run) == "function", "Spec must return a function")
			run(t)
		end, debug.traceback)
		if not ok then
			results.failed += 1
			table.insert(results.failures, `{spec:GetFullName()}: {tostring(message)}`)
		end
	end
	return results
end

return Tests
