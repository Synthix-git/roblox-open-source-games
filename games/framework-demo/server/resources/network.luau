--!strict
return function(Core: any, config: any)
	local network: any
	local V=Core.Shared.Validate
	local allowed={refresh=true,buy=true,upgrade=true,reload=true,collect=true}
	return {
		name="network",version="0.1.0",dependencies={"sandbox"},enabled=config.EnableSandbox,
		Init=function(ctx: any)
			network=Core.Network.new()
			ctx.Cleanup:Add(network)
			local function send(player: Player,status: string)
				local snapshot=ctx:Call("sandbox","Snapshot",player)
				if not snapshot then return end
				snapshot.status=status
				network:Send(player,"DemoState",snapshot)
			end
			network:DefineChannel("DemoState",V.object({credits=V.integer(0,1000000),tokens=V.integer(0,100),rank=V.integer(0,3),status=V.string(128)}))
			local actionSchema=V.object({action=V.string(16)})
			network:Register("DemoAction",{validate=function(payload)
				return V.check(actionSchema,payload) and allowed[payload.action]==true
			end,rate={capacity=5,refillPerSecond=2},handler=function(player,payload)
				local ok=payload.action=="refresh" or ctx:Call("sandbox","Action",player,payload.action)
				send(player,if ok then "Ready" else "Action rejected; check range, capacity or balance")
			end})
			ctx:On("sandbox:changed",function(player) send(player,"State updated") end)
			ctx:Export("SendState",send)
		end,
		Start=function() network:Start() end,
	}
end
