--!strict
return function(t: any)
	local Core = require(game:GetService("ReplicatedStorage").SYNMODECore)
	t.test("runtime orders dependencies and reverses shutdown", function()
		local calls = {}
		local runtime = Core.Runtime.new({ token = true })
		local function service(name: string)
			return {
				Init = function(_, context, supplied) t.truthy(context.token); t.equal(supplied, runtime); table.insert(calls, "I" .. name) end,
				Start = function() table.insert(calls, "S" .. name) end,
				Stop = function() table.insert(calls, "X" .. name) end,
			}
		end
		runtime:Register("B", service("B"), { "A" })
		runtime:Register("A", service("A"))
		t.truthy(runtime:Start())
		t.equal(runtime:GetState(), "Running")
		t.truthy(runtime:Stop())
		t.equal(table.concat(calls, ","), "IA,IB,SA,SB,XB,XA")
		runtime:Stop()
		t.equal(#calls, 6)
		t.raises(function() runtime:Register("C", {}) end)
	end)
	t.test("runtime rejects missing dependencies and cycles before hooks", function()
		for _, dependencies in { { "missing" }, { "A" } } do
			local runtime = Core.Runtime.new()
			runtime:Register("A", { Init = function() error("hook must not execute") end }, dependencies)
			local ok, message = runtime:Start()
			t.equal(ok, false)
			t.truthy(string.find(message, "dependency") or string.find(message, "cycle"))
		end
	end)
	t.test("runtime rolls back failed Init and continues failed Stop", function()
		local calls = {}
		local runtime = Core.Runtime.new()
		runtime:Register("A", { Stop = function() table.insert(calls, "A") end })
		runtime:Register("B", { Init = function() error("init failure") end, Stop = function() table.insert(calls, "B"); error("stop failure") end }, { "A" })
		local ok, message = runtime:Start()
		t.equal(ok, false)
		t.truthy(string.find(message, "init failure"))
		t.equal(table.concat(calls), "BA")
		t.equal(runtime:GetState(), "Failed")
	end)
	t.test("runtime rolls back failed Start and rejects repeated startup", function()
		local stopped = 0
		local runtime = Core.Runtime.new()
		runtime:Register("A", { Start = function() error("start failure") end, Stop = function() stopped += 1 end })
		t.equal(runtime:Start(), false)
		t.equal(stopped, 1)
		t.equal(runtime:Start(), false)
	end)
	t.test("runtime rejects yielding lifecycle hooks without suspending caller", function()
		for _, hook in { "Init", "Start" } do
			local runtime = Core.Runtime.new()
			local service: any = {}
			service[hook] = function() coroutine.yield() end
			runtime:Register("Yielding", service)
			local ok, message = runtime:Start()
			t.equal(ok, false)
			t.truthy(string.find(message, "must not yield"))
		end
		local runtime = Core.Runtime.new()
		local released = false
		runtime:Register("A", { Stop = function() released = true end })
		runtime:Register("B", { Stop = function() coroutine.yield() end }, { "A" })
		t.truthy(runtime:Start())
		local ok, errors = runtime:Stop()
		t.equal(ok, false)
		t.equal(#errors, 1)
		t.truthy(released)
	end)
end
