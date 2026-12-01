--!strict
-- Example-game choices. None of these definitions belong to Core.
return table.freeze({
	Enabled=true,
	EnableSandbox=true,
	Items={token={maxStack=100,weight=1}},
	Currencies={credits={maxBalance=1000000}},
	Tracks={rank={currency="credits",maxLevel=3,costs={25,50,100}}},
	PurchasePrice=10,
	DemoPosition=Vector3.new(28,0,22),
})
