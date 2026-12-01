--!strict
local Server = game:GetService("ServerScriptService").SYNMODECore
local Economy, Inventory = require(Server.Economy), require(Server.Inventory)
local profile = require(script.Parent.Profile)
return function(t)
	local function economy()
		local inv = Inventory.new({ definitions = { token = { maxStack = 2, weight = 1 } }, maxSlots = 1, maxWeight = 2 })
		return Economy.new({ currencies = { credits = { maxBalance = 100 } }, inventory = inv })
	end
	t.test("economy purchase uses one update and rolls back all deltas on rejection", function()
		local e, p = economy(), profile({ balances = { credits = 10 } })
		t.truthy(e:Transaction(p, { id = "purchase-1", currencies = { credits = -3 }, items = { token = 2 } }))
		t.equal(p.updates, 1)
		t.equal(p:Snapshot().balances.credits, 7)
		local before = p:Snapshot()
		t.equal(e:Transaction(p, { id = "purchase-2", currencies = { credits = -3 }, items = { token = 1 } }), false)
		t.deepEqual(p:Snapshot(), before)
	end)
	t.test("economy replays exact receipts once and rejects conflicting IDs", function()
		local e, p = economy(), profile({ balances = { credits = 10 } })
		local purchase = { id = "receipt", currencies = { credits = -3 }, items = { token = 1 } }
		t.truthy(e:Transaction(p, purchase))
		t.truthy(e:Transaction(p, purchase))
		t.equal(p:Snapshot().balances.credits, 7)
		t.equal(p:Snapshot().inventory.token, 1)
		t.equal(e:Transaction(p, { id = "receipt", currencies = { credits = -4 }, items = { token = 1 } }), false)
	end)
	t.test("economy bounds receipts and rejects nonfinite, negative and overflowing grants", function()
		local e, p = economy(), profile({})
		for _, amount in { 0, -1, 0.5, math.huge, 0/0 } do t.equal(e:Credit(p, "credits", amount), false) end
		t.equal(e:Credit(p, "unknown", 1), false)
		t.truthy(e:Credit(p, "credits", 100))
		t.equal(e:Credit(p, "credits", 1), false)
		t.equal(e:Debit(p, "credits", 101), false)
		for index = 1, 140 do
			t.truthy(e:Transaction(p, { id = tostring(index), currencies = { credits = if index % 2 == 1 then -1 else 1 } }))
		end
		t.equal(#p:Snapshot().economyReceipts, 128)
	end)
	t.test("economy rejects malformed receipts and deltas without writes",function()
		local e,p=economy(),profile({balances={credits=10}})
		for _,transaction in {
			{id="",currencies={credits=1}},
			{id="a",currencies={credits=0}},
			{id="a",currencies={credits=0/0}},
			{id="a",currencies={missing=1}},
			{id="a",items={missing=1}},
			{id="a",currencies={credits=-11}},
		} do t.equal(e:Transaction(p,transaction),false) end
		t.deepEqual(p:Snapshot(),{balances={credits=10}})
		local corrupt=profile({balances={credits=-2}})
		t.equal(e:Credit(corrupt,"credits",5),false)
		t.equal(corrupt:Snapshot().balances.credits,-2)
	end)
	t.test("economy supports atomic slot swaps using final inventory capacity",function()
		local inv=Inventory.new({definitions={a={maxStack=1,weight=1},b={maxStack=1,weight=1}},maxSlots=1,maxWeight=1})
		local e=Economy.new({currencies={},inventory=inv})
		local p=profile({inventory={a=1}})
		t.truthy(e:Transaction(p,{id="swap",items={a=-1,b=1}}))
		t.deepEqual(p:Snapshot().inventory,{b=1})
	end)
end
