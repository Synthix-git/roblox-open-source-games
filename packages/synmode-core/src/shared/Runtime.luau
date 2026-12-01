--!strict
local invokeSync = require(script.Parent.InvokeSync)
local Runtime = {}
Runtime.__index = Runtime
export type Service = {
	Init: ((any, any, any) -> ())?,
	Start: ((any, any, any) -> ())?,
	Stop: ((any, any, any) -> ())?,
}
type Entry = { service: Service, dependencies: { string } }
export type Runtime = typeof(setmetatable({
	_context = nil :: any,
	_entries = {} :: { [string]: Entry },
	_initialized = {} :: { string },
	_state = "Idle",
}, Runtime))

function Runtime.new(context: any?): Runtime
	return setmetatable({ _context = context, _entries = {}, _initialized = {}, _state = "Idle" }, Runtime)
end

function Runtime.Register(self: Runtime, name: string, service: Service, dependencies: { string }?): Runtime
	assert(self._state == "Idle", "registration is closed")
	assert(type(name) == "string" and #name > 0, "service name is required")
	assert(self._entries[name] == nil, "duplicate service: " .. name)
	assert(type(service) == "table", "service must be a table")
	for _, hook in { "Init", "Start", "Stop" } do
		local callback = (service :: any)[hook]
		assert(callback == nil or type(callback) == "function", hook .. " must be a function")
	end
	local copied = {}
	for _, dependency in dependencies or {} do
		assert(type(dependency) == "string", "dependency names must be strings")
		table.insert(copied, dependency)
	end
	table.sort(copied)
	self._entries[name] = { service = service, dependencies = copied }
	return self
end

function Runtime.Get(self: Runtime, name: string): Service?
	local entry = self._entries[name]
	return if entry then entry.service else nil
end

function Runtime.GetState(self: Runtime): string
	return self._state
end

local function resolve(entries: { [string]: Entry }): { string }
	local names, order = {}, {}
	local visiting: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}
	for name in entries do table.insert(names, name) end
	table.sort(names)
	local function visit(name: string)
		assert(entries[name] ~= nil, "missing dependency: " .. name)
		assert(not visiting[name], "dependency cycle: " .. name)
		if visited[name] then return end
		visiting[name] = true
		for _, dependency in entries[name].dependencies do visit(dependency) end
		visiting[name] = nil
		visited[name] = true
		table.insert(order, name)
	end
	for _, name in names do visit(name) end
	return order
end

function Runtime.Stop(self: Runtime): (boolean, { string })
	if self._state == "Stopping" then return false, { "shutdown already in progress" } end
	assert(self._state ~= "Starting", "cannot stop during startup hook")
	if self._state == "Stopped" then return true, {} end
	local failed = self._state == "Failed"
	self._state = "Stopping"
	local errors = {}
	local initialized = self._initialized
	self._initialized = {}
	for index = #initialized, 1, -1 do
		local name = initialized[index]
		local service = self._entries[name].service
		if service.Stop then
			local ok, message = invokeSync(service.Stop, service, self._context, self)
			if not ok then table.insert(errors, name .. ": " .. tostring(message)) end
		end
	end
	self._state = if failed then "Failed" else "Stopped"
	return #errors == 0, errors
end

function Runtime.Start(self: Runtime): (boolean, string?)
	if self._state ~= "Idle" then return false, "runtime can start only once" end
	self._state = "Starting"
	local resolved, result = pcall(resolve, self._entries)
	if not resolved then self._state = "Failed"; return false, tostring(result) end
	local order = result :: { string }
	local function invoke(name: string, hook: string): (boolean, any)
		local service = self._entries[name].service
		local callback = (service :: any)[hook]
		if callback == nil then return true, nil end
		return invokeSync(callback, service, self._context, self)
	end
	local function rollback(name: string, hook: string, message: any): (boolean, string?)
		self._state = "Failed"
		local _, errors = self:Stop()
		local suffix = if #errors > 0 then "; rollback: " .. table.concat(errors, "; ") else ""
		return false, name .. "." .. hook .. ": " .. tostring(message) .. suffix
	end
	for _, name in order do
		table.insert(self._initialized, name)
		local ok, message = invoke(name, "Init")
		if not ok then return rollback(name, "Init", message) end
	end
	for _, name in order do
		local ok, message = invoke(name, "Start")
		if not ok then return rollback(name, "Start", message) end
	end
	self._state = "Running"
	return true, nil
end

return table.freeze(Runtime)
