--!strict
local invokeSync = require(script.Parent.InvokeSync)
local Signal = {}
Signal.__index = Signal
export type Connection = { Connected: boolean, Disconnect: (Connection) -> () }
type Listener = { connection: Connection, callback: ((...any) -> ())? }
export type Signal = typeof(setmetatable({ _listeners = {} :: { Listener }, _destroyed = false }, Signal))

function Signal.new(): Signal
	return setmetatable({ _listeners = {}, _destroyed = false }, Signal)
end

function Signal.Connect(self: Signal, callback: (...any) -> ()): Connection
	assert(not self._destroyed, "signal is destroyed")
	assert(type(callback) == "function", "callback must be a function")
	local connection: Connection
	local listener: Listener
	local owner: Signal? = self
	connection = {
		Connected = true,
		Disconnect = function(current: Connection)
			if not current.Connected then return end
			current.Connected = false
			local signal = owner
			if signal then
				local index = table.find(signal._listeners, listener)
				if index then table.remove(signal._listeners, index) end
			end
			listener.callback = nil
			owner = nil
		end,
	}
	listener = { connection = connection, callback = callback }
	table.insert(self._listeners, listener)
	return connection
end

function Signal.Once(self: Signal, callback: (...any) -> ()): Connection
	local connection: Connection
	connection = self:Connect(function(...: any)
		connection:Disconnect()
		callback(...)
	end)
	return connection
end

function Signal.Fire(self: Signal, ...: any)
	if self._destroyed then return end
	for _, listener in table.clone(self._listeners) do
		local callback = listener.callback
		if listener.connection.Connected and callback then
			local ok, message = invokeSync(callback, ...)
			if not ok then warn("Signal listener: " .. tostring(message)) end
		end
	end
end

function Signal.Destroy(self: Signal)
	self._destroyed = true
	for _, listener in table.clone(self._listeners) do listener.connection:Disconnect() end
end

return table.freeze(Signal)
