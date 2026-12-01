--!strict
-- Atomic in-memory profile double; no DataStore or player lifecycle side effects.
local Copy = require(game:GetService("ReplicatedStorage").SYNMODECore.Table).copy
return function(initial: any): any
	local profile: any = { data = Copy(initial), active = true, updates = 0 }
	function profile:IsActive() return self.active end
	function profile:Snapshot() return Copy(self.data) end
	function profile:Update(callback)
		if not self.active then return false, "inactive" end
		self.updates += 1
		local draft = Copy(self.data)
		local thread = coroutine.create(callback)
		local ok, message = coroutine.resume(thread, draft)
		if coroutine.status(thread) ~= "dead" then coroutine.close(thread); return false, "yield" end
		if not ok then return false, tostring(message) end
		self.data = Copy(draft)
		return true, nil
	end
	return profile
end
