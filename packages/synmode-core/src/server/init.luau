--!strict
local Shared = require(game:GetService("ReplicatedStorage").SYNMODECore)
local exports: { [string]: any } = { Shared = Shared }
return setmetatable(exports, {
	__index = function(target, name: string)
		local child = script:FindFirstChild(name)
		assert(child and child:IsA("ModuleScript"), "unknown server module: " .. tostring(name))
		local module = require(child :: ModuleScript)
		rawset(target, name, module)
		return module
	end,
})
