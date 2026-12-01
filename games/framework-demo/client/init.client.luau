--!strict
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local sharedRoot=RS:WaitForChild("SYNMODECore",10)
assert(sharedRoot,"Core shared package missing")
local deadline=os.clock()+10
while sharedRoot:GetAttribute("DemoEnabled")==nil and os.clock()<deadline do task.wait(0.05) end
if sharedRoot:GetAttribute("DemoEnabled")~=true then return end
local Shared=require(sharedRoot)
local Client=require(RS:WaitForChild("SYNMODECoreClient",10))
local playerGui=Players.LocalPlayer:WaitForChild("PlayerGui",10)
assert(playerGui and playerGui:IsA("PlayerGui"))
local cleanup=Shared.Cleanup.new()
local network=Client.Network.new()
local state=Client.State.new({credits=0,tokens=0,rank=0,status="Connecting"})
local screens=Client.Screens.new(playerGui)
local notices=Client.Notifications.new(playerGui,2)
cleanup:Add(network);cleanup:Add(state);cleanup:Add(screens);cleanup:Add(notices)
local label: TextLabel
screens:Register("CoreDemo",function(frame: Frame,scope: any)
	local card=Instance.new("Frame");card.Name="Dashboard";card.Position=UDim2.fromScale(0,0.03)
	card.Size=UDim2.new(0.3,0,0,350);card.BackgroundColor3=Color3.fromRGB(20,29,35);card.BackgroundTransparency=0.08
	local size=Instance.new("UISizeConstraint");size.MinSize=Vector2.new(230,350);size.MaxSize=Vector2.new(330,350);size.Parent=card
	card.Parent=frame
	local padding=Instance.new("UIPadding");padding.PaddingTop=UDim.new(0,14);padding.PaddingBottom=UDim.new(0,14)
	padding.PaddingLeft=UDim.new(0,14);padding.PaddingRight=UDim.new(0,14);padding.Parent=card
	local list=Instance.new("UIListLayout");list.Padding=UDim.new(0,8);list.SortOrder=Enum.SortOrder.LayoutOrder;list.Parent=card
	local title=Instance.new("TextLabel");title.Size=UDim2.new(1,0,0,52);title.BackgroundTransparency=1
	title.Text="SYNMODE Core "..Shared.Version.."\nResource framework demo";title.TextColor3=Color3.fromRGB(139,233,211)
	title.TextSize=17;title.Font=Enum.Font.GothamBold;title.TextWrapped=true;title.Parent=card
	label=Instance.new("TextLabel");label.Name="State";label.LayoutOrder=1;label.Size=UDim2.new(1,0,0,74)
	label.BackgroundTransparency=1;label.TextColor3=Color3.new(1,1,1);label.TextSize=15;label.TextWrapped=true
	label.Font=Enum.Font.Gotham;label.Parent=card
	for index,definition in {{"Refresh","refresh"},{"Buy token · 10 credits","buy"},{"Upgrade rank","upgrade"},{"Save / reload mock profile","reload"}} do
		local button=Instance.new("TextButton");button.Name=definition[2];button.LayoutOrder=index+1
		button.Size=UDim2.new(1,0,0,36);button.BackgroundColor3=Color3.fromRGB(43,64,72)
		button.TextColor3=Color3.new(1,1,1);button.Text=definition[1];button.Font=Enum.Font.Gotham;button.TextSize=14
		button.Selectable=true;button.Parent=card
		scope:Add(button.Activated:Connect(function() network:Request("DemoAction",{action=definition[2]}) end))
	end
end)
local function render(snapshot: any)
	label.Text=`Credits: {snapshot.credits}    Tokens: {snapshot.tokens}\nRank: {snapshot.rank} · In-memory storage\n{snapshot.status}`
end
cleanup:Add(state:Subscribe(function(snapshot) render(snapshot) end))
local V=Shared.Validate
cleanup:Add(network:Subscribe("DemoState",V.object({credits=V.integer(0,1000000),tokens=V.integer(0,100),rank=V.integer(0,3),status=V.string(128)}),function(payload)
	state:Update(function() return payload end)
end))
network:Start()
screens:Open("CoreDemo");render(state:Snapshot())
network:Request("DemoAction",{action="refresh"})
notices:Push("Core resources running. Terminal nearby collects tokens. Demo data stays in memory.","info",6)
script.Destroying:Once(function() cleanup:Destroy() end)
