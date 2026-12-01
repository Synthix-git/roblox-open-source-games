--!strict
return function(Core: any, config: any)
	local HttpService=game:GetService("HttpService")
	local inventory: any
	local economy: any
	local progression: any
	local interaction: any
	return {
		name="sandbox",version="0.1.0",dependencies={"profiles"},enabled=config.EnableSandbox,
		Init=function(ctx: any)
			inventory=Core.Inventory.new({definitions=config.Items,maxSlots=20,maxWeight=100})
			economy=Core.Economy.new({currencies=config.Currencies,inventory=inventory})
			progression=Core.Progression.new({tracks=config.Tracks},economy)
			interaction=Core.Interaction.new()
			ctx.Cleanup:Add(interaction)
			local function get(player: Player): any return ctx:Call("profiles","Get",player) end
			local function changed(player: Player) ctx:Emit("sandbox:changed",player) end
			ctx:On("profiles:loaded",function(player: Player)
				local profile=get(player)
				if profile then
					assert(economy:Transaction(profile,{id="demo-starter",currencies={credits=100},items={token=1}}))
					changed(player)
				end
			end)
			ctx:Export("Snapshot",function(player: Player)
				local profile=get(player)
				if not profile or not profile:IsActive() then return nil end
				local snapshot=profile:Snapshot()
				return {credits=snapshot.balances.credits or 0,tokens=inventory:Count(profile,"token"),rank=snapshot.progression.rank or 0}
			end)
			ctx:Export("Action",function(player: Player,action: string)
				local profile=get(player)
				if not profile or not profile:IsActive() then return false end
				local ok=false
				if action=="buy" then
					ok=economy:Transaction(profile,{id=HttpService:GenerateGUID(false),currencies={credits=-config.PurchasePrice},items={token=1}})
				elseif action=="upgrade" then ok=progression:Upgrade(profile,"rank",HttpService:GenerateGUID(false))
				elseif action=="reload" then ok=ctx:Call("profiles","Reload",player)
				elseif action=="collect" then ok=interaction:Try(player,"demo_collect") end
				changed(player)
				return ok
			end)
		end,
		Start=function(ctx: any)
			assert(not workspace:FindFirstChild("SYNMODECoreDemo"),"Core demo world root already exists")
			local model=Instance.new("Model");model.Name="SYNMODECoreDemo"
			ctx.Cleanup:Add(model)
			local pad=Instance.new("Part");pad.Name="Pad";pad.Size=Vector3.new(14,0.2,14)
			pad.Position=config.DemoPosition+Vector3.new(0,0.1,0);pad.Anchored=true;pad.CanTouch=false
			pad.Color=Color3.fromRGB(32,48,55);pad.Material=Enum.Material.Concrete;pad.Parent=model
			local part=Instance.new("Part");part.Name="DemoTerminal";part.Size=Vector3.new(3,3,3)
			part.Position=config.DemoPosition+Vector3.new(0,1.7,0);part.Anchored=true;part.CanTouch=false
			part.Color=Color3.fromRGB(63,188,166);part.Material=Enum.Material.Metal;part.Parent=model
			local gui=Instance.new("BillboardGui");gui.Name="Label";gui.Size=UDim2.fromOffset(280,70)
			gui.StudsOffsetWorldSpace=Vector3.new(0,4,0);gui.MaxDistance=65;gui.Parent=part
			local text=Instance.new("TextLabel");text.Size=UDim2.fromScale(1,1);text.BackgroundTransparency=0.2
			text.BackgroundColor3=Color3.fromRGB(20,29,35);text.TextColor3=Color3.new(1,1,1);text.TextSize=18
			text.Font=Enum.Font.GothamBold;text.Text="CORE DEMO\nCollect token · mocked storage";text.Parent=gui
			model.Parent=workspace
			interaction:Register("demo_collect",part,{maxDistance=10,cooldown=1,lineOfSight=true,callback=function(player)
				local profile=ctx:Call("profiles","Get",player)
				if not profile then return false end
				local ok=inventory:Add(profile,"token",1)
				if ok then ctx:Emit("sandbox:changed",player) end
				return ok
			end})
			interaction:BindPrompt("demo_collect",{actionText="Collect token",objectText="Core demo",holdDuration=0.3})
		end,
	}
end
