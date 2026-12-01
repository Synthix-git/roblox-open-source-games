--!strict
local Inventory = require(game:GetService("ServerScriptService").SYNMODECore.Inventory)
local profile = require(script.Parent.Profile)
return function(t)
	local function inventory()
		return Inventory.new({ definitions = { token = { maxStack = 5, weight = 2 }, key = { maxStack = 1, weight = 1 } }, maxSlots = 1, maxWeight = 8 })
	end
	t.test("inventory rejects invalid and unknown item operations atomically", function()
		local inv, p = inventory(), profile({})
		for _, amount in { 0, -1, 0.5, math.huge, 0/0, 9007199254740992 } do
			t.equal(inv:Add(p, "token", amount), false)
		end
		t.equal(inv:Add(p, "unknown", 1), false)
		t.deepEqual(p:Snapshot(), {})
	end)
	t.test("inventory enforces weight, slots, stacks and removal without partial changes", function()
		local inv, p = inventory(), profile({})
		t.truthy(inv:Add(p, "token", 4))
		t.equal(inv:Add(p, "token", 1), false)
		t.equal(inv:Add(p, "key", 1), false)
		t.equal(inv:Remove(p, "token", 5), false)
		t.equal(inv:Count(p, "token"), 4)
		local snapshot = inv:Snapshot(p); snapshot.token = 99
		t.equal(inv:Count(p, "token"), 4)
		t.truthy(inv:Remove(p, "token", 4))
		t.deepEqual(inv:Snapshot(p), {})
		t.truthy(inv:Add(p, "key", 1))
		p.active = false
		t.equal(inv:Remove(p, "key", 1), false)
	end)
	t.test("inventory copies definitions and rejects corrupt persisted counts", function()
		local config = { definitions = { token = { maxStack = 1, weight = 1 } }, maxSlots = 1, maxWeight = 1 }
		local inv = Inventory.new(config)
		config.definitions.token.maxStack = 100
		t.equal(inv:Add(profile({}), "token", 2), false)
		t.equal(inv:Add(profile({inventory={token=-1}}), "token", 1), false)
	end)
	t.test("inventory rejects stack overflow independently of total capacity", function()
		local inv=Inventory.new({definitions={token={maxStack=2,weight=0}},maxSlots=10,maxWeight=100})
		local p=profile({})
		t.truthy(inv:Add(p,"token",2))
		t.equal(inv:Add(p,"token",1),false)
		t.equal(inv:Count(p,"token"),2)
	end)
end
