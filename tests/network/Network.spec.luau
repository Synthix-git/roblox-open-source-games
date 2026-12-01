--!strict
return function(t: any)
	local Core = require(game:GetService("ReplicatedStorage").SYNMODECore)
	local Network = require(game:GetService("ServerScriptService").SYNMODECore.Network)
	local function setup()
		local transport: any = {connected=false,sent={}}
		function transport:Connect(callback: any)
			self.receive=callback; self.connected=true
			return {Disconnect=function() self.connected=false end}
		end
		function transport:ConnectRemoving(callback: any)
			self.remove=callback; return {Disconnect=function() end}
		end
		function transport:IsPlayer(player: any) return player == "a" or player == "b" end
		function transport:Send(player: any, packet: any) table.insert(self.sent,{player,packet}) end
		local net = Network.new({transport=transport})
		local calls = 0
		net:Register("Action", {validate=Core.Validate.object({id=Core.Validate.integer(1,2)}),rate={capacity=2,refillPerSecond=1},handler=function() calls+=1 end})
		net:DefineChannel("State", Core.Validate.object({count=Core.Validate.integer(0,10)}))
		net:Start()
		return net, transport, function() return calls end
	end
	t.test("malformed packets never execute authority", function()
		local net, wire, count = setup()
		for _, packet in {false, {}, {v=2,name="Action",payload={id=1}}, {v=1,name="Unknown",payload={}}, {v=1,name="Action",payload={id=0}}, {v=1,name="Action",payload={id=1,reward=100}}} do
			wire.receive("a",packet)
		end
		wire.receive("b",{v=1,name="Action",payload={id=1}},"extra")
		t.equal(count(),0); net:Destroy()
	end)
	t.test("endpoint bucket isolates players and cleans on leave", function()
		local net, wire, count = setup()
		local packet={v=1,name="Action",payload={id=1}}
		wire.receive("a",packet); wire.receive("a",packet); wire.receive("a",packet)
		wire.receive("b",packet); t.equal(count(),3)
		wire.remove("a"); wire.receive("a",packet); t.equal(count(),4)
		net:Stop(); wire.receive("b",packet); t.equal(count(),4)
		net:Start(); wire.receive("b",packet); t.equal(count(),5)
		net:Destroy()
	end)
	t.test("output requires declared schema and correct recipient", function()
		local net, wire = setup()
		t.equal(net:Send("a","State",{count=2}),true)
		t.equal(net:Send("bad","State",{count=2}),false)
		t.equal(net:Send("b","State",{count=100}),false)
		t.equal(net:Send("a","Missing",{}),false)
		t.equal(#wire.sent,1); t.equal(wire.sent[1][1],"a"); net:Destroy()
	end)
	t.test("global and endpoint rates run before custom validation", function()
		local net, wire = setup()
		net:Stop()
		local checked = 0
		net:Register("Bounded", {validate=function() checked+=1; return true end,rate={capacity=1,refillPerSecond=1},handler=function() end})
		net:Start()
		wire.receive("a",{v=1,name="Bounded",payload={}})
		for _=1,40 do wire.receive("a",{v=1,name="Bounded",payload={}}) end
		t.equal(checked,1); net:Destroy()
	end)
	t.test("disabled and failing handlers cannot grant output or break later requests", function()
		local net, wire, count = setup()
		net:Stop()
		net:Register("Disabled", {validate=Core.Validate.object({}),enabled=false,rate={capacity=2,refillPerSecond=1},handler=function() error("must not run") end})
		net:Register("Fails", {validate=Core.Validate.object({}),rate={capacity=2,refillPerSecond=1},handler=function() error("private error") end})
		net:Start()
		wire.receive("a",{v=1,name="Disabled",payload={}})
		wire.receive("a",{v=1,name="Fails",payload={}})
		wire.receive("a",{v=1,name="Action",payload={id=1}})
		t.equal(count(),1); t.equal(#wire.sent,0); net:Destroy()
	end)
	t.test("injected transport ownership stays explicit", function()
		local net, wire = setup()
		local destroyed = 0
		wire.Destroy=function() destroyed+=1 end
		net:Destroy(); net:Destroy()
		t.equal(destroyed,0)
		local owned = Network.new({transport=wire,ownsTransport=true})
		owned:Destroy(); t.equal(destroyed,1)
		t.raises(function() owned:Start() end)
	end)
end
