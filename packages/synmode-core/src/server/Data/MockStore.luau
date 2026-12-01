--!strict
-- Deterministic process-local adapter. No Roblox DataStore access.
local Table = require(game:GetService("ReplicatedStorage").SYNMODECore.Table)
local MockStore = {}; MockStore.__index = MockStore
function MockStore.new(): any
	return setmetatable({_values={},_failures=0,_replays=0,Calls=0},MockStore)
end
function MockStore.FailNext(self: any,count: number?)
	local value=count or 1
	assert(value>=0 and value%1==0 and value<=10000,"invalid failure count")
	self._failures=value
end
function MockStore.RetryCallbacks(self: any,count: number?)
	local value=count or 1
	assert(value>=0 and value%1==0 and value<=100,"invalid replay count")
	self._replays=value
end
function MockStore.Seed(self: any,key: string,value: any)
	self._values[key]=Table.copy(value)
end
function MockStore.Peek(self: any,key: string): any
	return Table.copy(self._values[key])
end
function MockStore.UpdateAsync(self: any,key: string,transform: (any)->any): any
	self.Calls+=1
	if self._failures>0 then self._failures-=1; error("injected store failure") end
	local replays=self._replays; self._replays=0
	for _=1,replays do
		local thread=coroutine.create(transform)
		local ok,result=coroutine.resume(thread,Table.copy(self._values[key]))
		if coroutine.status(thread)~="dead" then pcall(coroutine.close,thread); error("transform must not yield") end
		if not ok then error(result) end
	end
	local thread=coroutine.create(transform)
	local ok,result=coroutine.resume(thread,Table.copy(self._values[key]))
	if coroutine.status(thread)~="dead" then pcall(coroutine.close,thread); error("transform must not yield") end
	if not ok then error(result) end
	if result==nil then return nil end
	self._values[key]=Table.copy(result)
	return Table.copy(self._values[key])
end
function MockStore.Clock(initial: number?): any
	local now=initial or 0
	assert(now==now and math.abs(now)<math.huge,"invalid clock")
	return {
		now=function(): number return now end,
		advance=function(seconds: number)
			assert(seconds==seconds and seconds>=0 and seconds<math.huge,"clock must move forward")
			now+=seconds
		end,
	}
end
return MockStore
