--!strict
-- Realm-local resource lifecycle and exports. Never exposes server exports to clients.
local Runtime = require(script.Parent.Runtime)
local Cleanup = require(script.Parent.Cleanup)
local Config = require(script.Parent.Config)
local Signal = require(script.Parent.Signal)
local Resources = {}
Resources.__index = Resources

local function validName(name: any): boolean
	return type(name)=="string" and #name>0 and #name<=64 and name:match("^[%w_%.:%-]+$")~=nil
end

local function invoke(callback: (...any)->...any, ...: any): ...any
	local thread=coroutine.create(callback)
	local values=table.pack(coroutine.resume(thread,...))
	if coroutine.status(thread)~="dead" then
		coroutine.close(thread)
		error("resource callback must not yield",3)
	end
	if not values[1] then error(tostring(values[2]),3) end
	return table.unpack(values,2,values.n)
end

function Resources.new(): any
	return setmetatable({_runtime=Runtime.new(),_contexts={},_signals={},_eventCount=0,_destroyed=false},Resources)
end

function Resources.On(self: any, name: string, callback: (...any)->()): any
	assert(not self._destroyed and validName(name),"invalid resource event or destroyed host")
	local state=self._runtime:GetState()
	assert(state=="Idle" or state=="Starting" or state=="Running","resource host is stopped")
	if not self._signals[name] then
		assert(self._eventCount<64,"resource event limit exceeded")
		self._signals[name]=Signal.new();self._eventCount+=1
	end
	return self._signals[name]:Connect(callback)
end

function Resources.Emit(self: any, name: string, ...: any)
	assert(validName(name),"invalid resource event")
	local signal=self._signals[name]
	if not self._destroyed and signal then signal:Fire(...) end
end

local function callExport(self: any, name: string, export: string, ...: any): ...any
	local context=self._contexts[name]
	assert(context and context._active and context._initialized,"resource is not available: "..tostring(name))
	local callback=context._exports[export]
	assert(type(callback)=="function","missing resource export: "..tostring(export))
	return invoke(callback,...)
end

function Resources.Call(self: any, name: string, export: string, ...: any): ...any
	assert(not self._destroyed and self._runtime:GetState()=="Running","resource host is not running")
	return callExport(self,name,export,...)
end

function Resources.Register(self: any, manifest: any)
	assert(not self._destroyed and self._runtime:GetState()=="Idle","resource registration is closed")
	assert(type(manifest)=="table" and validName(manifest.name),"resource name required")
	assert(type(manifest.version)=="string" and manifest.version:match("^%d+%.%d+%.%d+$"),"resource semantic version required")
	assert(manifest.enabled==nil or type(manifest.enabled)=="boolean","enabled must be boolean")
	assert(not self._contexts[manifest.name],"duplicate resource")
	local dependencies={}
	local allowed={}
	for index, dependency in manifest.dependencies or {} do
		assert(type(index)=="number" and index%1==0 and validName(dependency),"invalid dependency")
		assert(not allowed[dependency],"duplicate dependency")
		table.insert(dependencies,dependency);allowed[dependency]=true
	end
	for _,hook in {"Init","Start","Stop"} do
		assert(manifest[hook]==nil or type(manifest[hook])=="function","invalid resource hook")
	end
	local context: any={Name=manifest.name,Version=manifest.version,Config=Config.new(manifest.config or {}),
		Cleanup=Cleanup.new(),_exports={},_active=false,_initialized=false,_phase="Idle"}
	self._contexts[manifest.name]=context
	function context:Export(name: string, callback: (...any)->...any)
		assert(self._active and self._phase=="Init","declare exports during Init")
		assert(validName(name) and type(callback)=="function" and not self._exports[name],"invalid or duplicate export")
		local count=0;for _ in self._exports do count+=1 end
		assert(count<64,"resource export limit exceeded")
		self._exports[name]=callback
	end
	local host=self
	function context:Call(name: string, export: string, ...: any): ...any
		assert(self._active and (name==self.Name or allowed[name]),"export requires declared resource dependency")
		return callExport(host,name,export,...)
	end
	function context:On(name: string, callback: (...any)->()): any
		assert(self._active,"resource is stopped")
		return self.Cleanup:Add(host:On(name,callback))
	end
	function context:Emit(name: string,...: any)
		assert(self._active,"resource is stopped")
		host:Emit(name,...)
	end
	if manifest.enabled==false then return end
	-- Copy references now; later changes to the caller's manifest cannot change lifecycle.
	local init,start,stop=manifest.Init,manifest.Start,manifest.Stop
	local wrapper={}
	function wrapper:Init()
		context._active=true;context._initialized=true;context._phase="Init"
		if init then invoke(init,context) end
		context._phase="Ready"
	end
	function wrapper:Start()
		context._phase="Start"
		if start then invoke(start,context) end
		context._phase="Running"
	end
	function wrapper:Stop()
		context._phase="Stop"
		local ok,reason=true,nil
		if stop then ok,reason=pcall(invoke,stop,context) end
		local failures=context.Cleanup:Destroy()
		context._active=false;context._initialized=false;context._phase="Stopped"
		table.clear(context._exports)
		if not ok then error(tostring(reason)) end
		assert(#failures==0,table.concat(failures,"; "))
	end
	self._runtime:Register(manifest.name,wrapper,dependencies)
end

local function clearEvents(self: any)
	for _,signal in self._signals do signal:Destroy() end
	table.clear(self._signals);self._eventCount=0
end

function Resources.Start(self: any): (boolean,string?)
	assert(not self._destroyed,"resource host is destroyed")
	local ok,reason=self._runtime:Start()
	if not ok then clearEvents(self) end
	return ok,reason
end

function Resources.Stop(self: any): (boolean,{string})
	local ok,reasons=self._runtime:Stop()
	clearEvents(self)
	return ok,reasons
end

function Resources.GetState(self: any): string return self._runtime:GetState() end

function Resources.Destroy(self: any)
	if self._destroyed then return end
	self:Stop();self._destroyed=true
	for _,ctx in self._contexts do ctx.Cleanup:Destroy();table.clear(ctx._exports) end
	table.clear(self._contexts)
end

return table.freeze(Resources)
