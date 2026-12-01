--!strict
return function(t: any)
	local RS = game:GetService("ReplicatedStorage")
	local V = require(RS.SYNMODECore).Validate
	local Network = require(RS.SYNMODECoreClient.Network)
	t.test("client sends intent only and explicitly validates subscribed state", function()
		local wire: any = {sent={}}
		function wire:Connect(callback: any)
			self.receive=callback
			return {Disconnect=function() end}
		end
		function wire:Send(packet: any) table.insert(self.sent,packet) end
		local client = Network.new({transport=wire})
		local updates = 0
		local disconnect = client:Subscribe("State",V.object({count=V.integer(0,10)}),function() updates+=1 end)
		t.equal(client:Request("Action",{}),false)
		client:Start()
		t.equal(client:Request("Action",{id=1}),true)
		t.equal(wire.sent[1].v,1); t.equal(wire.sent[1].name,"Action")
		t.equal(client:Request("Invalid name",{}),false)
		wire.receive({v=1,name="State",payload={count=2}})
		wire.receive({v=1,name="State",payload={count=100}})
		wire.receive({v=1,name="Other",payload={count=2}})
		wire.receive({v=1,name="State",payload={count=2},extra=true})
		t.equal(updates,1)
		client:Stop(); wire.receive({v=1,name="State",payload={count=2}}); t.equal(updates,1)
		client:Start(); disconnect(); disconnect()
		wire.receive({v=1,name="State",payload={count=2}}); t.equal(updates,1)
		client:Destroy(); t.equal(client:Request("Action",{}),false)
	end)
end
