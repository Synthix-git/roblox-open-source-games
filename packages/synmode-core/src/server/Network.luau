--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:FindFirstChild("SYNMODECore")
assert(Shared, "SYNMODECore shared package is missing")
local Validate = require(Shared:FindFirstChild("Validate") :: ModuleScript)
local RateLimiter = require(Shared:FindFirstChild("RateLimiter") :: ModuleScript)

local Network = {}
Network.__index = Network
local REMOTE_NAME = "SYNMODECoreRemotes"
local function validName(name: any): boolean
	return type(name) == "string" and #name >= 1 and #name <= 48 and string.match(name, "^[%a][%w_]*$") ~= nil
end

export type Endpoint = {
	validate: Validate.Validator,
	handler: (player: Player, payload: any) -> (),
	rate: {capacity: number, refillPerSecond: number},
	enabled: boolean?,
}
export type Transport = {
	Connect: (self: any, callback: (any, ...any) -> ()) -> any,
	ConnectRemoving: (self: any, callback: (any) -> ()) -> any,
	IsPlayer: (self: any, player: any) -> boolean,
	Send: (self: any, player: any, packet: any) -> (),
	Destroy: ((self: any) -> ())?,
}
export type Options = {
	transport: Transport?, ownsTransport: boolean?, clock: (() -> number)?,
	globalRate: {capacity: number, refillPerSecond: number}?,
}

local function defaultTransport(): Transport
	assert(RunService:IsServer(), "Server Network requires the server")
	assert(ReplicatedStorage:FindFirstChild(REMOTE_NAME) == nil, "Network remote name already exists")
	local remote = Instance.new("RemoteEvent")
	remote.Name = REMOTE_NAME
	remote.Parent = ReplicatedStorage
	return {
		Connect=function(_, callback) return remote.OnServerEvent:Connect(callback) end,
		ConnectRemoving=function(_, callback) return Players.PlayerRemoving:Connect(callback) end,
		IsPlayer=function(_, player)
			return typeof(player) == "Instance" and player:IsA("Player") and player.Parent == Players
		end,
		Send=function(_, player, packet) remote:FireClient(player, packet) end,
		Destroy=function() remote:Destroy() end,
	}
end

-- Dynamic state is private; all wire values cross explicit validators below.
function Network.new(options: Options?): any
	local settings = options or {}
	local globalRate = settings.globalRate or {capacity=30,refillPerSecond=15}
	return setmetatable({
		_transport=settings.transport, _ownsTransport=settings.transport == nil or settings.ownsTransport == true,
		_clock=settings.clock, _global=RateLimiter.new({capacity=globalRate.capacity,refillPerSecond=globalRate.refillPerSecond,clock=settings.clock}),
		_endpoints={}, _channels={}, _connections={}, _started=false, _destroyed=false, _generation=0,
	}, Network)
end

function Network.Register(self: any, name: string, definition: Endpoint)
	assert(not self._started and not self._destroyed, "Register before Start")
	assert(validName(name) and self._endpoints[name] == nil, "Invalid or duplicate endpoint")
	assert(type(definition.validate) == "function" and type(definition.handler) == "function", "Endpoint requires validator and handler")
	assert(definition.enabled == nil or type(definition.enabled) == "boolean", "Invalid enabled flag")
	local count = 0
	for _ in self._endpoints do count += 1 end
	assert(count < 64, "Endpoint limit reached")
	self._endpoints[name] = {
		validate=definition.validate, handler=definition.handler, enabled=definition.enabled ~= false,
		limiter=RateLimiter.new({capacity=definition.rate.capacity,refillPerSecond=definition.rate.refillPerSecond,clock=self._clock}),
	}
end

function Network.DefineChannel(self: any, name: string, schema: Validate.Validator, limits: Validate.Limits?)
	assert(not self._started and not self._destroyed, "Define channels before Start")
	assert(validName(name) and self._channels[name] == nil and type(schema) == "function", "Invalid or duplicate channel")
	local count = 0
	for _ in self._channels do count += 1 end
	assert(count < 64, "Channel limit reached")
	self._channels[name] = {schema=schema,limits=if limits then table.clone(limits) else nil}
end

function Network._receive(self: any, player: any, ...: any)
	if not self._started or not self._transport:IsPlayer(player) or not self._global:Allow(player) then return end
	if select("#", ...) ~= 1 then return end
	local packet = ...
	-- Inspect only constant-size envelope fields before the per-endpoint limiter.
	if type(packet) ~= "table" or getmetatable(packet) ~= nil or packet.v ~= 1 or not validName(packet.name) then return end
	local endpoint = self._endpoints[packet.name]
	if not endpoint or not endpoint.enabled or not endpoint.limiter:Allow(player) then return end
	if not Validate.serializable(packet, {maxDepth=9,maxNodes=264,maxStringBytes=1024,maxTotalBytes=8256}) then return end
	for key in packet do
		if key ~= "v" and key ~= "name" and key ~= "payload" then return end
	end
	if not Validate.check(endpoint.validate, packet.payload) then return end
	-- A remote callback must not retain a yielding handler or expose its error to clients.
	local thread = coroutine.create(endpoint.handler)
	local ok = coroutine.resume(thread, player, packet.payload)
	if coroutine.status(thread) ~= "dead" then
		task.cancel(thread)
		warn("SYNMODECore Network handler yielded; request aborted")
	elseif not ok then
		warn("SYNMODECore Network handler failed")
	end
end

function Network.Start(self: any)
	assert(not self._destroyed, "Network is destroyed")
	if self._started then return end
	if not self._transport then self._transport = defaultTransport() end
	self._generation += 1
	local generation = self._generation
	self._started = true
	local ok, reason = pcall(function()
		table.insert(self._connections, self._transport:Connect(function(player: any, ...: any)
			if self._generation == generation then self:_receive(player, ...) end
		end))
		table.insert(self._connections, self._transport:ConnectRemoving(function(player: any)
			self._global:Remove(player)
			for _, endpoint in self._endpoints do endpoint.limiter:Remove(player) end
		end))
	end)
	if not ok then self:Stop(); error(reason, 2) end
end

function Network.Send(self: any, player: any, channel: string, payload: any): (boolean, string?)
	if not self._started or not self._transport:IsPlayer(player) then return false, "unavailable" end
	local definition = self._channels[channel]
	if not definition or not Validate.check(definition.schema, payload, definition.limits) then return false, "invalid output" end
	local ok = pcall(function() self._transport:Send(player, {v=1,name=channel,payload=payload}) end)
	return ok, if ok then nil else "transport unavailable"
end

function Network.Stop(self: any)
	self._started = false
	self._generation += 1
	for _, connection in self._connections do connection:Disconnect() end
	table.clear(self._connections)
	self._global:Clear()
	for _, endpoint in self._endpoints do endpoint.limiter:Clear() end
end

function Network.Destroy(self: any)
	if self._destroyed then return end
	self:Stop()
	self._destroyed = true
	self._global:Destroy()
	for _, endpoint in self._endpoints do endpoint.limiter:Destroy() end
	table.clear(self._endpoints)
	table.clear(self._channels)
	if self._ownsTransport and self._transport and self._transport.Destroy then self._transport:Destroy() end
	self._transport = nil
end

return table.freeze(Network)
