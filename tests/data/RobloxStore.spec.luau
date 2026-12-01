--!strict
local Data = require(game:GetService("ServerScriptService").SYNMODECore.Data)
return function(t)
	t.test("roblox adapter preserves metadata and associates player keys with user IDs",function()
		local ids,metadata
		local fake={}
		function fake:GetRequestBudgetForRequestType(_) return 1 end
		function fake:GetDataStore(_)
			return {UpdateAsync=function(_,_,transform)
				local value
				value,ids,metadata=transform({coins=1},{GetUserIds=function()return {2}end,GetMetadata=function()return {tag="kept"}end})
				return value
			end}
		end
		local adapter=Data.RobloxStore.new({namespace="Players",mode="test",dataStoreService=fake})
		adapter:UpdateAsync("User_1",function(value)return value end)
		t.deepEqual(ids,{2,1});t.deepEqual(metadata,{tag="kept"})
	end)
	t.test("roblox adapter requires explicit namespace/mode/live opt-in",function()
		t.raises(function() Data.RobloxStore.new({namespace="",mode="test"}) end)
		t.raises(function() Data.RobloxStore.new({namespace="Players",mode="live"}) end)
		t.raises(function() Data.RobloxStore.new({namespace="Players"}) end)
	end)
	t.test("roblox adapter prefixes namespaces and bounds budget retries",function()
		local clock=Data.MockStore.Clock(0); local opened=""; local requests=0; local sleeps=0
		local fake={}
		function fake:GetDataStore(name)
			opened=name
			return {UpdateAsync=function(_,_,transform) requests+=1; return transform(nil) end}
		end
		function fake:GetRequestBudgetForRequestType(_) return 0 end
		local adapter=Data.RobloxStore.new({namespace="Players",mode="test",dataStoreService=fake,
			attempts=3,clock=clock.now,sleep=function(seconds) sleeps+=1; clock.advance(seconds) end})
		t.equal(opened,"TEST_Players")
		t.raises(function() adapter:UpdateAsync("User_1",function() return {} end) end)
		t.equal(requests,0); t.equal(sleeps,2)
	end)
	t.test("roblox adapter retries transport failures outside callback",function()
		local clock=Data.MockStore.Clock(0); local attempts=0; local callbacks=0
		local fake={}
		function fake:GetDataStore(_)
			return {UpdateAsync=function(_,_,transform)
				attempts+=1
				if attempts<3 then error("transport") end
				return transform(nil)
			end}
		end
		function fake:GetRequestBudgetForRequestType(_) return 1 end
		local adapter=Data.RobloxStore.new({namespace="Players",mode="test",dataStoreService=fake,
			clock=clock.now,sleep=clock.advance})
		local result=adapter:UpdateAsync("User_1",function() callbacks+=1; return {coins=4} end)
		t.equal(result.coins,4); t.equal(attempts,3); t.equal(callbacks,1)
	end)
	t.test("roblox adapter never retries a throwing or yielding transform",function()
		local attempts=0
		local fake={}
		function fake:GetDataStore(_)
			return {UpdateAsync=function(_,_,transform) attempts+=1; return transform(nil) end}
		end
		function fake:GetRequestBudgetForRequestType(_) return 1 end
		local adapter=Data.RobloxStore.new({namespace="Players",mode="test",dataStoreService=fake})
		t.raises(function() adapter:UpdateAsync("User_1",function() error("bad transform") end) end)
		t.equal(attempts,1)
		t.raises(function() adapter:UpdateAsync("User_1",function() coroutine.yield() end) end)
		t.equal(attempts,2)
	end)
end
