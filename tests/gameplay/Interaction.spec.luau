--!strict
local Interaction = require(game:GetService("ServerScriptService").SYNMODECore.Interaction)
return function(t)
	t.test("interaction checks distance enabled cooldown alive and cleanup on server", function()
		local part = Instance.new("Part"); part.Anchored=true; part.Position=Vector3.new(0,20,0); part.Parent=workspace
		local now, distance, alive, enabled, calls = 10, 2, true, true, 0
		local actor = {}
		local system=Interaction.new({clock=function() return now end,resolveActor=function(_player)
			return {position=part.Position+Vector3.new(distance,0,0),alive=alive,active=true}
		end})
		system:Register("test",part,{maxDistance=5,cooldown=2,enabled=function() return enabled end,callback=function() calls+=1 end})
		t.truthy(system:Try(actor,"test")); t.equal(calls,1)
		t.equal(system:Try(actor,"test"),false)
		now+=2; distance=10; t.equal(system:Try(actor,"test"),false)
		distance=2; enabled=false; t.equal(system:Try(actor,"test"),false)
		enabled=true; alive=false; t.equal(system:Try(actor,"test"),false)
		alive=true; t.truthy(system:Try(actor,"test"))
		system:RemovePlayer(actor); t.truthy(system:Try(actor,"test"))
		local prompt=system:BindPrompt("test",{actionText="Inspect",objectText="Test"})
		prompt.Enabled=false; now+=2; t.equal(system:Try(actor,"test"),false)
		system:Destroy(); t.equal(system:Try(actor,"test"),false)
		t.equal(prompt.Parent,nil); part:Destroy()
	end)
	t.test("interaction rejects duplicate registrations and failed callbacks consume cooldown",function()
		local part=Instance.new("Part"); part.Anchored=true; part.Parent=workspace
		local system=Interaction.new({resolveActor=function() return {position=part.Position,alive=true,active=true} end})
		local calls=0
		local definition={maxDistance=5,cooldown=1,callback=function() calls+=1; error("failure") end}
		system:Register("id",part,definition)
		t.raises(function() system:Register("id",part,definition) end)
		local actor={}
		t.equal(system:Try(actor,"id"),false); t.equal(system:Try(actor,"id"),false); t.equal(calls,1)
		system:Destroy(); part:Destroy()
	end)
	t.test("interaction rejects nonfinite positions and yielding callbacks",function()
		local part=Instance.new("Part"); part.Anchored=true; part.Parent=workspace
		local position=Vector3.new(0/0,0,0)
		local system=Interaction.new({resolveActor=function() return {position=position,alive=true,active=true} end})
		system:Register("id",part,{maxDistance=5,cooldown=1,callback=function() coroutine.yield() end})
		t.equal(system:Try({},"id"),false)
		position=part.Position
		local ok,reason=system:Try({},"id")
		t.equal(ok,false); t.truthy(string.find(reason,"yield",1,true))
		system:Destroy(); part:Destroy()
	end)
	t.test("interaction enforces server line of sight",function()
		local target=Instance.new("Part"); target.Anchored=true; target.Position=Vector3.new(5000,1000,5000); target.Parent=workspace
		local wall=Instance.new("Part"); wall.Anchored=true; wall.Size=Vector3.new(1,10,10); wall.Position=target.Position+Vector3.new(5,0,0); wall.Parent=workspace
		local system=Interaction.new({resolveActor=function() return {position=target.Position+Vector3.new(10,0,0),alive=true,active=true} end})
		local calls=0
		system:Register("id",target,{maxDistance=20,cooldown=1,lineOfSight=true,callback=function() calls+=1 end})
		t.equal(system:Try({},"id"),false); t.equal(calls,0)
		wall:Destroy(); t.truthy(system:Try({},"id")); t.equal(calls,1)
		system:Destroy(); target:Destroy()
	end)
end
