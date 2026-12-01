--!strict
local Cleanup = {}
local InvokeSync = require(script.Parent.InvokeSync)
Cleanup.__index = Cleanup
type Entry = { item: any, method: string? }
export type Cleanup = typeof(setmetatable({ _entries = {} :: { Entry }, _destroyed = false, _cleaning = false }, Cleanup))

local function release(entry: Entry)
	local item = entry.item
	if type(item) == "function" then item(); return end
	if entry.method then item[entry.method](item); return end
	if typeof(item) == "RBXScriptConnection" then item:Disconnect(); return end
	if typeof(item) == "Instance" then item:Destroy(); return end
	if type(item.Destroy) == "function" then item:Destroy(); return end
	item:Disconnect()
end

function Cleanup.new(): Cleanup
	return setmetatable({ _entries = {}, _destroyed = false, _cleaning = false }, Cleanup)
end

function Cleanup.Add(self: Cleanup, item: any, method: string?): any
	assert(item ~= nil, "cleanup item is required")
	local kind = typeof(item)
	assert(type(item) == "function" or kind == "RBXScriptConnection" or kind == "Instance" or type(item) == "table", "unsupported cleanup item")
	if type(item) == "table" then
		assert(type(item[method or "Destroy"]) == "function" or (method == nil and type(item.Disconnect) == "function"), "cleanup method is missing")
	end
	local entry = { item = item, method = method }
	if self._destroyed or self._cleaning then
		local ok, message = InvokeSync(release, entry)
		if not ok then warn("Cleanup: " .. tostring(message)) end
	else table.insert(self._entries, entry) end
	return item
end

function Cleanup.Clean(self: Cleanup): { string }
	if self._cleaning then return {} end
	self._cleaning = true
	local errors = {}
	local entries = self._entries
	self._entries = {}
	for index = #entries, 1, -1 do
		local ok, message = InvokeSync(release, entries[index])
		if not ok then table.insert(errors, tostring(message)) end
	end
	self._cleaning = false
	return errors
end

function Cleanup.Destroy(self: Cleanup): { string }
	self._destroyed = true
	return self:Clean()
end

return table.freeze(Cleanup)
