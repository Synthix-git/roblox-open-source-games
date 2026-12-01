--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:FindFirstChild("SYNMODECore")
assert(Shared, "SYNMODECore shared package is missing")
local Validate = require(Shared:FindFirstChild("Validate") :: ModuleScript)

local Network = {}
Network.__index = Network
export type Transport = {
	Connect: (self: any, callback: (...any) -> ()) -> any,
	Send: (self: any, packet: any) -> (), Destroy: ((self: any) -> ())?,
}
export type Options = {transport: Transport?, ownsTransport: boolean?, timeout: number?}
local function validName(name: any): boolean
	return type(name) == "string" and #name >= 1 and #name <= 48 and string.match(name, "^[%a][%w_]*$") ~= nil
end

local function defaultTransport(timeout: number): Transport
	assert(RunService:IsClient(), "Client Network requires a client")
	local remote = ReplicatedStorage:WaitForChild("SYNMODECoreRemotes", timeout)
	assert(remote and remote:IsA("RemoteEvent"), "Network remote missing or wrong class")
	return {
		Connect=function(_, callback) return remote.OnClientEvent:Connect(callback) end,
		Send=function(_, packet) remote:FireServer(packet) end,
	}
end

function Network.new(options: Options?): any
	local settings = options or {}
	local timeout = settings.timeout or 10
	assert(type(timeout) == "number" and timeout == timeout and timeout > 0 and timeout <= 60, "Invalid network timeout")
	return setmetatable({_transport=settings.transport,_ownsTransport=settings.ownsTransport == true,
		_timeout=timeout,_started=false,_starting=false,_destroyed=false,_generation=0,_connection=nil,_subscriptions={}},Network)
end

function Network.Subscribe(self: any, channel: string, schema: Validate.Validator, callback: (any) -> (), limits: Validate.Limits?): () -> ()
	assert(not self._destroyed and validName(channel), "Invalid channel")
	assert(type(schema) == "function" and type(callback) == "function", "Subscription requires validator and callback")
	assert(self._subscriptions[channel] == nil, "Channel already subscribed")
	local count = 0
	for _ in self._subscriptions do count += 1 end
	assert(count < 64, "Subscription limit reached")
	local subscription = {validate=schema,callback=callback,limits=if limits then table.clone(limits) else nil}
	self._subscriptions[channel] = subscription
	return function()
		if self._subscriptions[channel] == subscription then self._subscriptions[channel] = nil end
	end
end

function Network.Start(self: any)
	assert(not self._destroyed, "Network is destroyed")
	if self._started or self._starting then return end
	self._starting = true
	self._generation += 1
	local generation = self._generation
	local ok, reason = pcall(function()
		local transport = self._transport or defaultTransport(self._timeout)
		if self._destroyed or self._generation ~= generation then return end
		self._transport = transport
		self._started = true
		self._connection = self._transport:Connect(function(...: any)
			if not self._started or self._generation ~= generation or select("#",...) ~= 1 then return end
			local packet = ...
			if type(packet) ~= "table" or packet.v ~= 1 or not validName(packet.name) then return end
			for key in packet do if key ~= "v" and key ~= "name" and key ~= "payload" then return end end
			local subscription = self._subscriptions[packet.name]
			if not subscription then return end
			local limits=subscription.limits
			local envelope=if limits then {maxDepth=(limits.maxDepth or 8)+1,maxNodes=(limits.maxNodes or 256)+8,
				maxStringBytes=limits.maxStringBytes or 1024,maxTotalBytes=(limits.maxTotalBytes or 8192)+64}
				else {maxDepth=9,maxNodes=264,maxStringBytes=1024,maxTotalBytes=8256}
			if not Validate.serializable(packet,envelope) or not Validate.check(subscription.validate,packet.payload,limits) then return end
			local thread = coroutine.create(subscription.callback)
			local accepted = coroutine.resume(thread,packet.payload)
			if coroutine.status(thread) ~= "dead" then
				task.cancel(thread)
				warn("SYNMODECore Network subscriber yielded; callback aborted")
			elseif not accepted then warn("SYNMODECore Network subscriber failed") end
		end)
	end)
	self._starting = false
	if not ok then self:Stop(); error(reason,2) end
end

function Network.Request(self: any, endpoint: string, payload: any): (boolean, string?)
	if not self._started then return false, "unavailable" end
	if not validName(endpoint) or not Validate.serializable(payload) then return false, "invalid request" end
	local ok = pcall(function() self._transport:Send({v=1,name=endpoint,payload=payload}) end)
	return ok, if ok then nil else "transport unavailable"
end

function Network.Stop(self: any)
	self._started = false
	self._generation += 1
	if self._connection then self._connection:Disconnect(); self._connection=nil end
end

function Network.Destroy(self: any)
	if self._destroyed then return end
	self:Stop()
	self._destroyed = true
	table.clear(self._subscriptions)
	if self._ownsTransport and self._transport and self._transport.Destroy then self._transport:Destroy() end
	self._transport = nil
end

return table.freeze(Network)
