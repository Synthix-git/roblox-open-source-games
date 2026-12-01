--!strict
return function(t: any)
	local Core = require(game:GetService("ReplicatedStorage").SYNMODECore)
	t.test("yielding cleanup cannot prevent later resource release",function()
		local cleanup=Core.Cleanup.new()
		local released=false
		cleanup:Add(function() released=true end)
		cleanup:Add(function() coroutine.yield() end)
		t.equal(#cleanup:Clean(),1)
		t.truthy(released)
	end)
	t.test("cleanup releases in reverse order after errors and terminal Add", function()
		local calls = {}
		local cleanup = Core.Cleanup.new()
		cleanup:Add(function() table.insert(calls, "A") end)
		cleanup:Add(function() table.insert(calls, "B"); error("release failure") end)
		t.equal(#cleanup:Clean(), 1)
		t.equal(table.concat(calls), "BA")
		t.equal(#cleanup:Clean(), 0)
		cleanup:Destroy()
		cleanup:Add(function() table.insert(calls, "C") end)
		t.equal(table.concat(calls), "BAC")
	end)
	t.test("signal dispatch tolerates listener mutation and Once recursion", function()
		local signal = Core.Signal.new()
		local calls = {}
		local second: any
		signal:Connect(function() table.insert(calls, "A"); second:Disconnect(); signal:Connect(function() table.insert(calls, "C") end) end)
		second = signal:Connect(function() table.insert(calls, "B") end)
		signal:Fire()
		t.equal(table.concat(calls), "A")
		signal:Fire()
		t.equal(table.concat(calls), "AAC")
		signal:Destroy()
		t.raises(function() signal:Connect(function() end) end)
		local once = Core.Signal.new()
		local count = 0
		once:Once(function() count += 1; once:Fire() end)
		once:Fire()
		t.equal(count, 1)
	end)
	t.test("signal errors do not interrupt later listeners", function()
		local signal = Core.Signal.new()
		local count = 0
		signal:Connect(function() error("expected listener failure") end)
		signal:Connect(function() count += 1 end)
		signal:Fire()
		t.equal(count, 1)
		signal:Destroy()
	end)
	t.test("yielding signal listener does not suspend dispatch", function()
		local signal = Core.Signal.new()
		local called = false
		signal:Connect(function() coroutine.yield() end)
		signal:Connect(function() called = true end)
		signal:Fire()
		t.truthy(called)
		signal:Destroy()
	end)
	t.test("serializable data rejects dangerous and oversized shapes", function()
		local data = { nested = { 1, 2 }, enabled = true }
		t.truthy(Core.Table.validateSerializable(data))
		local copy = Core.Table.copy(data)
		copy.nested[1] = 9
		t.equal(data.nested[1], 1)
		local cycle: any = {}; cycle.self = cycle
		for _, bad in { cycle, { [2] = true }, { [1] = true, key = true }, { number = 0 / 0 }, setmetatable({}, {}) } do
			t.equal(Core.Table.validateSerializable(bad), false)
		end
		t.equal(Core.Table.validateSerializable({ nested = {} }, { maxDepth = 0 }), false)
		t.equal(Core.Table.validateSerializable("abc", { maxStringBytes = 2 }), false)
		t.equal(Core.Table.validateSerializable(string.char(255)), false)
		t.equal(Core.Table.validateSerializable({ a = 1 }, { maxNodes = 1 }), false)
		t.equal(Core.Table.validateSerializable({}, { maxDepth = "invalid" } :: any), false)
		t.equal(Core.Table.validateSerializable({}, { maxNodes = false } :: any), false)
		t.raises(function() Core.Table.copy(cycle) end)
		local child = { amount = 1 }
		local repeated = Core.Table.copy({ first = child, second = child })
		t.equal(repeated.first, repeated.second)
		t.truthy(repeated.first ~= child)
	end)
	t.test("configuration and logger isolate mutable fields", function()
		local defaults = { feature = false, nested = { amount = 1 } }
		local config = Core.Config.new(defaults, { feature = true })
		defaults.nested.amount = 9
		local snapshot = config:Snapshot(); snapshot.nested.amount = 8
		t.equal(config:Get("nested").amount, 1)
		t.truthy(config:IsEnabled("feature"))
		local received: any
		local logger = Core.Logger.new("spec", function(level, scope, message, fields) received = {level, scope, message, fields}; fields.value = 9 end)
		local fields = { value = 1 }
		logger:Info("event", fields)
		t.equal(received[1], "Info")
		t.equal(received[2], "spec")
		t.equal(fields.value, 1)
		t.equal(Core.Version, "0.1.0")
	end)
end
