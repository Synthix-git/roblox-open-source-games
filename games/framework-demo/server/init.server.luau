--!strict
-- Example game bootstrap. Core remains independent of these resources.
local Core=require(game:GetService("ServerScriptService").SYNMODECore)
local config=require(script.Config)
game:SetAttribute("SYNMODEDemoEnabled",config.Enabled and config.EnableSandbox)
game:GetService("ReplicatedStorage").SYNMODECore:SetAttribute("DemoEnabled",config.Enabled and config.EnableSandbox)
if not config.Enabled then return end
local resources=Core.Shared.Resources.new()
for _,module in script.resources:GetChildren() do
	if module:IsA("ModuleScript") then resources:Register(require(module)(Core,config)) end
end
local ok,reason=resources:Start()
game:SetAttribute("SYNMODECoreVersion",Core.Shared.Version)
game:SetAttribute("SYNMODECoreStatus",if ok then "Running" else "Failed")
assert(ok,reason)
script.Destroying:Once(function() resources:Destroy() end)
game:BindToClose(function() resources:Stop() end)
