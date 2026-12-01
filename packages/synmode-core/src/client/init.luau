--!strict
-- Resolve modules on demand. Requiring this root never starts client work.
local exports: { [string]: any } = {}
local names = table.freeze({Network = true, State = true, Screens = true, Notifications = true})
return setmetatable(exports, {
	__index = function(_, name: string): any
		assert(names[name], `Unknown client module: {name}`)
		local child = script:FindFirstChild(name)
		assert(child and child:IsA("ModuleScript"), `Missing client module: {name}`)
		local value = require(child)
		rawset(exports, name, value)
		return value
	end,
})
