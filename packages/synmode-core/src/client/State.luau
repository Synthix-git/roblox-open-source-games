--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local shared = ReplicatedStorage:FindFirstChild("SYNMODECore")
assert(shared, "SYNMODECore shared package is missing")
local Table = require(shared:FindFirstChild("Table") :: ModuleScript)

export type Connection = {Disconnect: (self: Connection) -> ()}
export type State = {
	Get: (self: State, key: (string | number)?) -> any,
	Snapshot: (self: State) -> {[any]: any},
	Set: (self: State, key: string | number, value: any) -> (),
	Update: (self: State, updater: ({[any]: any}) -> any) -> (),
	Subscribe: (self: State, callback: (any, any) -> ()) -> Connection,
	Destroy: (self: State) -> (),
}
local State = {}

local function checkedCopy(value: any): {[any]: any}
	assert(type(value) == "table", "State requires a serializable table")
	local ok, reason = Table.validateSerializable(value)
	assert(ok, reason)
	return Table.copy(value)
end

function State.new(initial: {[any]: any}): State
	local data = checkedCopy(initial)
	local destroyed, busy = false, false
	local listeners: {any} = {}
	local api: any = {}
	function api:Snapshot(): {[any]: any}
		assert(not destroyed, "State is destroyed")
		return Table.copy(data)
	end
	function api:Get(key: (string | number)?): any
		assert(not destroyed, "State is destroyed")
		return Table.copy(if key == nil then data else data[key])
	end
	function api:Update(updater: ({[any]: any}) -> any)
		assert(not destroyed and not busy, "State is destroyed or updating")
		assert(type(updater) == "function", "State updater must be a function")
		busy = true
		local previous = data
		local draft = Table.copy(data)
		local thread = coroutine.create(updater)
		local ok, result = coroutine.resume(thread, draft)
		if coroutine.status(thread) ~= "dead" then
			task.cancel(thread)
			ok, result = false, "State updater must not yield"
		end
		if ok and not destroyed then
			ok, result = pcall(checkedCopy, if result == nil then draft else result)
		elseif destroyed then
			ok, result = false, "State destroyed during update"
		end
		if not ok then busy = false; error(result, 2) end
		data = result
		local dispatch = table.clone(listeners)
		for _, listener in dispatch do
			if listener.connected and not destroyed then
				local callbackThread = coroutine.create(listener.callback)
				local accepted, message = coroutine.resume(callbackThread, Table.copy(data), Table.copy(previous))
				if coroutine.status(callbackThread) ~= "dead" then
					task.cancel(callbackThread)
					accepted, message = false, "State subscriber must not yield"
				end
				if not accepted then warn(`SYNMODECore State: {tostring(message)}`) end
			end
		end
		busy = false
	end
	function api:Set(key: string | number, value: any)
		assert(type(key) == "string" or type(key) == "number", "Invalid state key")
		self:Update(function(draft: {[any]: any}) draft[key] = value end)
	end
	function api:Subscribe(callback: (any, any) -> ()): Connection
		assert(not destroyed and type(callback) == "function", "Invalid state subscription")
		assert(#listeners < 256, "State subscriber limit reached")
		local listener: any = {callback = callback, connected = true}
		table.insert(listeners, listener)
		return {Disconnect = function()
			if not listener.connected then return end
			listener.connected = false
			listener.callback = nil
			local index = table.find(listeners, listener)
			if index then table.remove(listeners, index) end
		end}
	end
	function api:Destroy()
		if destroyed then return end
		destroyed = true
		for _, listener in listeners do listener.connected = false; listener.callback = nil end
		table.clear(listeners)
		data = {}
	end
	return table.freeze(api) :: State
end

return table.freeze(State)
