--!strict
return function(Core: any, _config: any)
	local Players=game:GetService("Players")
	local HttpService=game:GetService("HttpService")
	local data: any
	local profiles: {[Player]: any}={}
	return {
		name="profiles",version="0.1.0",
		Init=function(ctx: any)
			data=Core.Data.new({store=Core.Data.MockStore.new(),sessionId=HttpService:GenerateGUID(false),
				schemaVersion=1,defaults={inventory={},balances={},economyReceipts={},progression={}}})
			ctx:Export("Get",function(player: Player) return profiles[player] end)
			ctx:Export("Reload",function(player: Player)
				local profile=profiles[player]
				if not profile then return false end
				local ok=profile:Release()
				if not ok then return false end
				profiles[player]=nil
				local reloaded=data:Load(`User_{player.UserId}`)
				if not reloaded then return false end
				profiles[player]=reloaded
				return true
			end)
		end,
		Start=function(ctx: any)
			local function load(player: Player)
				if profiles[player] or player.Parent~=Players then return end
				local profile,reason=data:Load(`User_{player.UserId}`)
				if not profile then warn("Core demo profile load failed: "..tostring(reason));return end
				if player.Parent~=Players then profile:Release();return end
				profiles[player]=profile
				ctx:Emit("profiles:loaded",player)
			end
			ctx.Cleanup:Add(Players.PlayerAdded:Connect(load))
			ctx.Cleanup:Add(Players.PlayerRemoving:Connect(function(player)
				local profile=profiles[player]
				if profile then
					local ok,reason=profile:Release()
					if not ok then warn("Core demo release failed: "..tostring(reason)) end
				end
				profiles[player]=nil
			end))
			for _,player in Players:GetPlayers() do load(player) end
			local timer: thread?=nil
			local alive=true
			local function renew()
				if not alive then return end
				local ok,errors=data:Step(100)
				if not ok then warn("Core demo autosave: "..table.concat(errors,"; ")) end
				timer=task.delay(30,renew)
			end
			timer=task.delay(30,renew)
			ctx.Cleanup:Add(function() alive=false;if timer then task.cancel(timer);timer=nil end end)
		end,
		Stop=function()
			local ok,errors=data:Close(100)
			table.clear(profiles)
			assert(ok,table.concat(errors,"; "))
		end,
	}
end
