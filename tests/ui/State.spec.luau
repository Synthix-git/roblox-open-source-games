--!strict
return function(t: any)
	local State = require(game:GetService("ReplicatedStorage").SYNMODECoreClient.State)
	t.test("state snapshots, drafts and subscribers cannot leak references", function()
		local input = {nested = {value = 1}}
		local state = State.new(input)
		input.nested.value = 99
		t.equal(state:Get("nested").value, 1)
		local snapshot = state:Snapshot()
		snapshot.nested.value = 99
		local draftReference: any
		local calls = 0
		local connection = state:Subscribe(function(nextValue: any, previous: any)
			calls += 1
			t.equal(previous.nested.value, 1)
			nextValue.nested.value = 99
		end)
		state:Update(function(draft: any) draftReference = draft; draft.nested.value = 2 end)
		draftReference.nested.value = 99
		t.equal(state:Get("nested").value, 2)
		t.equal(calls, 1)
		connection:Disconnect(); connection:Disconnect()
		state:Set("nested", {value = 3})
		t.equal(calls, 1)
		state:Destroy(); state:Destroy()
		t.raises(function() state:Snapshot() end)
	end)
	t.test("state invalid mutations roll back and reject yields and reentrancy", function()
		local state = State.new({count = 1})
		t.raises(function() state:Update(function(draft: any) draft.count = 2; error("failed") end) end)
		t.raises(function() state:Set("count", math.huge) end)
		t.raises(function() state:Update(function(draft: any) draft.self = draft end) end)
		t.raises(function() state:Update(function() coroutine.yield() end) end)
		t.raises(function() state:Update(function() state:Set("count", 2) end) end)
		t.deepEqual(state:Snapshot(), {count = 1})
		state:Update(function() return {count = 3} end)
		t.equal(state:Get("count"), 3)
		state:Destroy()
	end)
	t.test("state isolates listener errors and subscription mutation", function()
		local state = State.new({count = 0})
		local calls = 0
		local second: any
		state:Subscribe(function() second:Disconnect(); error("listener failure") end)
		second = state:Subscribe(function() calls += 10 end)
		state:Subscribe(function() calls += 1 end)
		state:Set("count", 1)
		t.equal(calls, 1)
		state:Destroy()
	end)
	t.test("state detaches input values, skips new listeners until next dispatch and releases on destroy", function()
		local state = State.new({value = {count = 0}})
		local value = {count = 1}
		state:Set("value", value)
		value.count = 2
		t.equal(state:Get("value").count, 1)
		local calls = 0
		local added = false
		state:Subscribe(function()
			if not added then
				added = true
				state:Subscribe(function() calls += 1 end)
			end
		end)
		state:Set("value", {count = 3}); t.equal(calls, 0)
		state:Set("value", {count = 4}); t.equal(calls, 1)
		state:Destroy()
		t.raises(function() state:Subscribe(function() end) end)
		t.raises(function() state:Set("value", 1) end)
	end)
	t.test("state rejects malformed initial values and destroy inside updater rolls back", function()
		t.raises(function() State.new({count = 0 / 0}) end)
		t.raises(function() State.new({[1] = "mixed", name = "mixed"}) end)
		local state = State.new({count = 1})
		t.raises(function() state:Update(function() state:Destroy(); return {count = 2} end) end)
		t.raises(function() state:Snapshot() end)
	end)
end
