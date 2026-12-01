--!strict
-- Explicitly injected persistence. Requiring this module never opens a store.
local SharedTable = require(game:GetService("ReplicatedStorage").SYNMODECore.Table)
local MockStore = require(script.MockStore)
local RobloxStore = require(script.RobloxStore)
local Data = {MockStore = MockStore, RobloxStore = RobloxStore}
local Service = {}; Service.__index = Service
local Profile = {}; Profile.__index = Profile
local nextToken = 0

export type Config = {
	store: any, sessionId: string, schemaVersion: number, defaults: {[string]: any},
	migrations: {[number]: (any) -> any}?, clock: (() -> number)?, leaseSeconds: number?,
	autosaveSeconds: number?, limits: any?,
}

local function finite(value: any): boolean
	return type(value)=="number" and value==value and math.abs(value)<math.huge
end
local function integer(value: any): boolean
	return finite(value) and value>=0 and value%1==0 and value<9007199254740991
end
local function synchronous(callback: (...any) -> ...any, ...: any): (boolean, any)
	local thread = coroutine.create(callback)
	local ok, result = coroutine.resume(thread, ...)
	if coroutine.status(thread) ~= "dead" then
		pcall(coroutine.close, thread)
		return false, "callback must not yield"
	end
	return ok, result
end
local function valid(value: any, limits: any): (boolean, string?)
	if type(value) ~= "table" then return false, "profile data must be a table" end
	return SharedTable.validateSerializable(value, limits)
end
local function keyValid(key: any): boolean
	return type(key)=="string" and #key>0 and #key<=50 and utf8.len(key)~=nil
end
local function envelopeValid(value: any, limits: any): boolean
	if type(value)~="table" or value.formatVersion~=1 or not integer(value.schemaVersion)
		or value.schemaVersion<1 or not integer(value.revision) then return false end
	local ok = valid(value.data, limits)
	if not ok then return false end
	if value.lease~=nil then
		if type(value.lease)~="table" or type(value.lease.owner)~="string"
			or not finite(value.lease.expiresAt) then return false end
	end
	return SharedTable.validateSerializable(value, limits)
end

function Data.new(config: Config): any
	assert(type(config)=="table" and type(config.store)=="table" and type(config.store.UpdateAsync)=="function", "injected UpdateAsync store required")
	assert(type(config.sessionId)=="string" and #config.sessionId>0 and #config.sessionId<=128, "unique sessionId required")
	assert(integer(config.schemaVersion) and config.schemaVersion>=1, "positive schemaVersion required")
	local lease = config.leaseSeconds or 120
	assert(finite(lease) and lease>0, "leaseSeconds must be positive")
	local autosave = config.autosaveSeconds or lease/3
	assert(finite(autosave) and autosave>0 and autosave<lease, "autosaveSeconds must be below leaseSeconds")
	local ok, err = valid(config.defaults, config.limits); assert(ok, err)
	return setmetatable({_store=config.store, _sessionId=config.sessionId, _schema=config.schemaVersion,
		_defaults=SharedTable.copy(config.defaults), _migrations=table.clone(config.migrations or {}),
		_clock=config.clock or os.time, _lease=lease, _autosave=autosave,
		_limits=config.limits and table.clone(config.limits), _profiles={}, _loading={}, _closed=false}, Service)
end

function Service.Load(self: any, key: string): (any?, string?)
	if self._closed then return nil, "service closed" end
	if not keyValid(key) then return nil,"invalid key" end
	if self._loading[key] or self._profiles[key] then return nil,"key already loaded or loading" end
	self._loading[key]=true
	nextToken+=1
	local token = self._sessionId..":"..tostring(nextToken)
	local rejection: string? = nil
	local ok, committed = pcall(function()
		return self._store:UpdateAsync(key, function(current)
			rejection=nil
			local now=self._clock()
			if not finite(now) then rejection="invalid clock"; return nil end
			local envelope
			if current==nil then
				envelope={formatVersion=1,schemaVersion=self._schema,data=SharedTable.copy(self._defaults),revision=0}
			else
				if not envelopeValid(current,self._limits) then rejection="invalid stored envelope"; return nil end
				if current.schemaVersion>self._schema then rejection="newer schema"; return nil end
				if current.lease and current.lease.expiresAt>now and current.lease.owner~=token then
					rejection="profile locked"; return nil
				end
				envelope=SharedTable.copy(current)
			end
			while envelope.schemaVersion<self._schema do
				local migrate=self._migrations[envelope.schemaVersion]
				if type(migrate)~="function" then rejection="missing migration"; return nil end
				local migrated, result=synchronous(migrate,SharedTable.copy(envelope.data))
				if not migrated then rejection="migration failed: "..tostring(result); return nil end
				local good, reason=valid(result,self._limits)
				if not good then rejection="invalid migration: "..tostring(reason); return nil end
				envelope.data=SharedTable.copy(result); envelope.schemaVersion+=1
			end
			envelope.revision+=1
			envelope.lease={owner=token,expiresAt=now+self._lease}
			if not envelopeValid(envelope,self._limits) then rejection="envelope exceeds limits"; return nil end
			return envelope
		end)
	end)
	self._loading[key]=nil
	if not ok then return nil,"store load failed: "..tostring(committed) end
	if rejection or committed==nil then return nil,rejection or "load cancelled" end
	if not envelopeValid(committed,self._limits) or not committed.lease or committed.lease.owner~=token then
		return nil,"invalid adapter load result"
	end
	local profile=setmetatable({_service=self,_key=key,_token=token,_data=SharedTable.copy(committed.data),
		_revision=committed.revision,_expires=committed.lease.expiresAt,_nextSave=self._clock()+self._autosave,
		_active=true,_busy=false},Profile)
	if self._closed then
		-- Close can race a yielding adapter load. Keep the handle recoverable for a later Close.
		self._profiles[key]=profile
		profile:Release()
		return nil,"service closed during load"
	end
	self._profiles[key]=profile
	return profile,nil
end

function Profile.IsActive(self: any): boolean
	if self._active and self._service._clock()>=self._expires then
		self._active=false
		self._service._profiles[self._key]=nil
	end
	return self._active
end
function Profile.Snapshot(self: any): any
	return SharedTable.copy(self._data)
end
-- A normal save copies the data before it yields, so updates may continue during it and are
-- written by the next save. Only a release (final write) blocks updates.
function Profile.Update(self: any, callback: (any) -> ()): (boolean,string?)
	if self._busy or self._releasing then return false,"profile busy" end
	if not self:IsActive() then return false,"session inactive" end
	if type(callback)~="function" then return false,"update callback required" end
	self._busy=true
	local draft=SharedTable.copy(self._data)
	local ok,err=synchronous(callback,draft)
	if ok then ok,err=valid(draft,self._service._limits) end
	if ok and not self:IsActive() then ok=false; err="session expired" end
	if ok then self._data=SharedTable.copy(draft) end
	self._busy=false
	return ok,if ok then nil else tostring(err)
end

local function write(profile: any, release: boolean): (boolean,string?)
	if profile._busy or profile._writing then return false,"profile busy" end
	if not profile:IsActive() then return false,"session inactive" end
	profile._writing=true;profile._releasing=release
	local service=profile._service
	local payload=SharedTable.copy(profile._data)
	local rejection: string?=nil
	local lost=false
	local ok,committed=pcall(function()
		return service._store:UpdateAsync(profile._key,function(current)
			rejection=nil; lost=false
			local now=service._clock()
			if not finite(now) then rejection="invalid clock"; return nil end
			if not envelopeValid(current,service._limits) or not current.lease
				or current.lease.owner~=profile._token or current.lease.expiresAt<=now
				or current.revision~=profile._revision or current.schemaVersion~=service._schema then
				lost=true; rejection="session fence rejected"; return nil
			end
			local result=SharedTable.copy(current)
			result.data=SharedTable.copy(payload); result.revision+=1
			result.lease=if release then nil else {owner=profile._token,expiresAt=now+service._lease}
			if not envelopeValid(result,service._limits) then rejection="envelope exceeds limits"; return nil end
			return result
		end)
	end)
	profile._writing=false;profile._releasing=false
	if lost then profile._active=false; service._profiles[profile._key]=nil end
	if not ok then return false,"store write failed (outcome may be unknown): "..tostring(committed) end
	if rejection or committed==nil then return false,rejection or "write cancelled" end
	if not envelopeValid(committed,service._limits) or committed.revision~=profile._revision+1 then
		profile._active=false; service._profiles[profile._key]=nil
		return false,"invalid adapter write result"
	end
	profile._revision=committed.revision
	if release then profile._active=false; service._profiles[profile._key]=nil
	else profile._expires=committed.lease.expiresAt; profile._nextSave=service._clock()+service._autosave end
	return true,nil
end
function Profile.Save(self: any): (boolean,string?) return write(self,false) end
function Profile.Release(self: any): (boolean,string?) return write(self,true) end

local function flush(service: any, maxProfiles: number?, closing: boolean): (boolean,{string})
	local limit=maxProfiles or 100
	assert(integer(limit) and limit>=1 and limit<=10000,"maxProfiles must be 1..10000")
	local keys={}
	for key in service._profiles do table.insert(keys,key) end
	table.sort(keys,function(a,b)
		local left=service._profiles[a]; local right=service._profiles[b]
		return if left._nextSave==right._nextSave then a<b else left._nextSave<right._nextSave
	end)
	local errors={}; local count=0
	for _,key in keys do
		local profile=service._profiles[key]
		if profile and (closing or service._clock()>=profile._nextSave) then
			if count>=limit then break end
			count+=1
			local ok,err
			if closing then ok,err=profile:Release() else ok,err=profile:Save() end
			if not ok then table.insert(errors,key..": "..tostring(err)) end
		end
	end
	if closing and (next(service._profiles)~=nil or next(service._loading)~=nil) then table.insert(errors,"close incomplete; retry Close") end
	return #errors==0,errors
end
function Service.Step(self: any,maxProfiles: number?): (boolean,{string}) return flush(self,maxProfiles,false) end
function Service.Close(self: any,maxProfiles: number?): (boolean,{string})
	self._closed=true
	return flush(self,maxProfiles,true)
end
return Data

