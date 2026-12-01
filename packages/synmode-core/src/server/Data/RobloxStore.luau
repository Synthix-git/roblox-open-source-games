--!strict
-- Explicit opt-in adapter. No store or service is accessed at require time.
local RobloxStore = {}; RobloxStore.__index = RobloxStore
export type Config = {
	namespace: string, mode: "test" | "live", allowLive: boolean?,
	attempts: number?, retryDelay: number?, maxElapsedSeconds: number?,
	dataStoreService: any?, sleep: ((number)->())?, clock: (()->number)?,
}
local function positive(value: any): boolean
	return type(value)=="number" and value==value and value>0 and value<math.huge
end
function RobloxStore.new(config: Config): any
	assert(type(config)=="table","configuration required")
	assert(type(config.namespace)=="string" and #config.namespace>0 and #config.namespace<=50
		and config.namespace:match("^[%w_%-]+$")~=nil,"explicit namespace required (ASCII letters, digits, _ or -)")
	assert(config.mode=="test" or config.mode=="live","explicit test/live mode required")
	assert(config.mode~="live" or config.allowLive==true,"live store requires allowLive=true")
	local attempts=config.attempts or 3
	local delaySeconds=config.retryDelay or 0.5
	local maxElapsed=config.maxElapsedSeconds or 10
	assert(positive(attempts) and attempts%1==0 and attempts<=5,"attempts must be 1..5")
	assert(positive(delaySeconds) and delaySeconds<=10,"retryDelay must be 0..10 exclusive of zero")
	assert(positive(maxElapsed) and maxElapsed<=30,"maxElapsedSeconds must be 0..30 exclusive of zero")
	-- Test and live namespaces cannot alias, even when caller reuses the same base name.
	local name=(if config.mode=="test" then "TEST_" else "LIVE_")..config.namespace
	assert(#name<=50,"prefixed namespace exceeds 50 bytes")
	local service=config.dataStoreService or game:GetService("DataStoreService")
	local ok,store=pcall(function() return service:GetDataStore(name) end)
	assert(ok,"could not open store: "..tostring(store))
	return setmetatable({_service=service,_store=store,_attempts=attempts,_delay=delaySeconds,
		_maxElapsed=maxElapsed,_sleep=config.sleep or task.wait,_clock=config.clock or os.clock},RobloxStore)
end
function RobloxStore.UpdateAsync(self: any,key: string,transform: (any)->any): any
	assert(type(key)=="string" and #key>0 and #key<=50,"invalid key")
	local started=self._clock()
	local lastError="request budget unavailable"
	for attempt=1,self._attempts do
		if self._clock()-started>=self._maxElapsed then break end
		-- UpdateAsync consumes read and write budget. The UpdateAsync budget reports their minimum.
		local budgetOk,budget=pcall(function()
			return self._service:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync)
		end)
		if budgetOk and type(budget)=="number" and budget>=1 then
			local transformFailed=false
			local ok,result=pcall(function()
				return self._store:UpdateAsync(key,function(current,info)
					local thread=coroutine.create(transform)
					local success,value=coroutine.resume(thread,current)
					if coroutine.status(thread)~="dead" then
						pcall(coroutine.close,thread); transformFailed=true; error("transform must not yield")
					end
					if not success then transformFailed=true; error(value) end
					-- Preserve metadata and associate player keys with their owner for erasure.
					local userIds=if info then info:GetUserIds() else {}
					local owner=tonumber(key:match("^User_(%d+)$"))
					if owner and owner>0 and not table.find(userIds,owner) then table.insert(userIds,owner) end
					return value,userIds,if info then info:GetMetadata() else {}
				end)
			end)
			if ok then return result end
			lastError=tostring(result)
			if transformFailed then error(lastError) end
		else
			lastError=if budgetOk then "request budget unavailable" else tostring(budget)
		end
		if attempt<self._attempts then
			local remaining=self._maxElapsed-(self._clock()-started)
			local delaySeconds=math.min(self._delay*2^(attempt-1),remaining)
			if delaySeconds<=0 then break end
			self._sleep(delaySeconds)
		end
	end
	error("DataStore retry budget exhausted (write outcome may be unknown): "..lastError)
end
return RobloxStore
