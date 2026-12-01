--!strict
local Data = require(game:GetService("ServerScriptService").SYNMODECore.Data)
return function(t)
	local function fixture(store, id, clock, extra)
		local config = {store = store, sessionId = id or "server-a", clock = clock or function() return 100 end,
			schemaVersion = 1, defaults = {coins = 0}, leaseSeconds = 30}
		for key, value in extra or {} do config[key] = value end
		return Data.new(config)
	end
	t.test("data locks, saves, releases and reloads isolated snapshots", function()
		local store = Data.MockStore.new()
		local a = fixture(store)
		local b = fixture(store, "server-b")
		local p = a:Load("User_1")
		t.truthy(p)
		t.equal(b:Load("User_1"), nil)
		local copy = p:Snapshot(); copy.coins = 900
		t.equal(p:Snapshot().coins, 0)
		t.truthy(p:Update(function(value) value.coins = 12 end))
		t.truthy(p:Save())
		t.truthy(p:Release())
		t.equal(p:IsActive(), false)
		t.equal(b:Load("User_1"):Snapshot().coins, 12)
	end)
	t.test("failed load never creates defaults or writes", function()
		local store = Data.MockStore.new(); store:FailNext(1)
		local p, err = fixture(store):Load("User_2")
		t.equal(p, nil); t.truthy(err); t.equal(store:Peek("User_2"), nil)
	end)
	t.test("sequential migrations commit once despite callback replay", function()
		local store = Data.MockStore.new()
		store:Seed("User_3", {formatVersion=1,schemaVersion=1,data={gold=7},revision=2})
		store:RetryCallbacks(2)
		local service = fixture(store, nil, nil, {schemaVersion=3,migrations={
			[1]=function(value) return {coins=value.gold} end,
			[2]=function(value) value.coins += 1; return value end,
		}})
		local p = service:Load("User_3")
		t.equal(p:Snapshot().coins, 8); t.equal(store:Peek("User_3").revision, 3)
	end)
	t.test("migration errors and newer schemas preserve stored data", function()
		local store = Data.MockStore.new()
		local original = {formatVersion=1,schemaVersion=2,data={coins=4},revision=1}
		store:Seed("User_4", original)
		t.equal(fixture(store):Load("User_4"), nil)
		t.deepEqual(store:Peek("User_4"), original)
		local service = fixture(store, nil, nil, {schemaVersion=3,migrations={
			[2]=function(value) value.coins=99; error("bad migration") end}})
		t.equal(service:Load("User_4"), nil); t.deepEqual(store:Peek("User_4"), original)
	end)
	t.test("expired owner cannot mutate or overwrite new owner", function()
		local clock = Data.MockStore.Clock(100)
		local store = Data.MockStore.new()
		local a = fixture(store,"a",clock.now); local b = fixture(store,"b",clock.now)
		local old = a:Load("User_5"); clock.advance(31)
		local fresh = b:Load("User_5"); t.truthy(fresh)
		t.equal(old:Update(function(value) value.coins=999 end), false)
		t.equal(old:Save(), false); t.equal(old:IsActive(), false)
		t.equal(fresh:Snapshot().coins, 0)
	end)
	t.test("invalid local update rolls back including yielding callbacks", function()
		local p = fixture(Data.MockStore.new()):Load("User_6")
		t.equal(p:Update(function(value) value.coins=0/0 end), false)
		t.equal(p:Update(function(value) value.self=value end), false)
		t.equal(p:Update(function(value) value.coins=8; coroutine.yield() end), false)
		t.equal(p:Snapshot().coins, 0)
	end)
	t.test("release failure keeps session recoverable and close retries", function()
		local store = Data.MockStore.new(); local service=fixture(store)
		local p=service:Load("User_7"); store:FailNext(1)
		t.equal(p:Release(), false); t.truthy(p:IsActive())
		t.truthy(service:Close()); t.equal(p:IsActive(), false)
		t.equal(service:Load("User_8"), nil)
	end)
	t.test("save failure retains local pending changes", function()
		local store=Data.MockStore.new(); local p=fixture(store):Load("User_9")
		p:Update(function(value) value.coins=5 end); store:FailNext(1)
		t.equal(p:Save(),false); t.equal(p:Snapshot().coins,5)
		t.truthy(p:Save()); t.equal(store:Peek("User_9").data.coins,5)
	end)
	t.test("step renews lease and bounds requests", function()
		local clock=Data.MockStore.Clock(100); local store=Data.MockStore.new()
		local service=fixture(store,nil,clock.now,{autosaveSeconds=10})
		service:Load("User_10"); service:Load("User_11"); clock.advance(11)
		t.truthy(service:Step(1))
		local renewed=0
		for _,key in {"User_10","User_11"} do
			if store:Peek(key).lease.expiresAt==141 then renewed+=1 end
		end
		t.equal(renewed,1)
	end)
	t.test("updates continue during an in-flight save and persist on the next save; release blocks them", function()
		local store = Data.MockStore.new()
		local gate = false
		local slow = {UpdateAsync=function(_, key, transform)
			while not gate do task.wait() end
			return store:UpdateAsync(key, transform)
		end}
		local service = fixture(slow)
		gate = true; local profile = assert(service:Load("u")); gate = false
		local saved = nil
		task.spawn(function() saved = profile:Save() end)
		task.wait()
		t.equal(profile:Update(function(d) d.coins = 5 end), true) -- not "profile busy"
		t.equal(profile:Save(), false) -- a second concurrent write is still refused
		gate = true; while saved == nil do task.wait() end
		t.equal(saved, true)
		t.equal(profile:Save(), true) -- the update made during the first save is written now
		gate = false
		local released = nil
		task.spawn(function() released = profile:Release() end)
		task.wait()
		t.equal(profile:Update(function(d) d.coins = 9 end), false)
		gate = true; while released == nil do task.wait() end
		local check = fixture(store, "server-b")
		local again = assert(check:Load("u")); t.equal(again:Snapshot().coins, 5)
	end)
end
