--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

export type Screens = {
	Register: (self: Screens, name: string, build: (Frame, any) -> ()) -> Frame,
	Open: (self: Screens, name: string) -> Frame,
	Close: (self: Screens, name: string?) -> (),
	Destroy: (self: Screens) -> (),
}
local Screens = {}
local nextId = 0

local function isVisible(object: GuiObject, root: Instance): boolean
	local cursor: Instance? = object
	while cursor and cursor ~= root do
		if cursor:IsA("GuiObject") and not cursor.Visible then return false end
		if cursor:IsA("ScreenGui") and not cursor.Enabled then return false end
		cursor = cursor.Parent
	end
	return cursor == root
end

function Screens.new(parent: PlayerGui | ScreenGui): Screens
	assert(RunService:IsClient(), "Screens requires a client")
	assert(typeof(parent) == "Instance" and (parent:IsA("PlayerGui") or parent:IsA("ScreenGui")), "Screens requires PlayerGui or ScreenGui")
	local shared = ReplicatedStorage:FindFirstChild("SYNMODECore")
	assert(shared, "SYNMODECore shared package is missing")
	local Cleanup = require(shared:FindFirstChild("Cleanup") :: ModuleScript)
	local owned = parent:IsA("PlayerGui")
	local gui = if owned then Instance.new("ScreenGui") else parent :: ScreenGui
	if owned then
		gui.Name = "SYNMODEScreens"
		gui.ResetOnSpawn = false
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	end
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local root = Instance.new("Frame")
	root.Name = "Screens"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	if owned then gui.Parent = parent end
	local records: {[string]: any} = {}
	local active: string? = nil
	local previousFocus: GuiObject? = nil
	local destroyed = false
	local registering = false
	nextId += 1
	local action = `SYNMODEScreensClose{nextId}`
	local api: any = {}
	local function chooseFocus(frame: Frame)
		if UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then return end
		for _, descendant in frame:GetDescendants() do
			if descendant:IsA("GuiButton") and descendant.Selectable and descendant.Active and isVisible(descendant, root) then
				GuiService.SelectedObject = descendant
				return
			end
		end
		GuiService.SelectedObject = nil
	end
	function api:Close(name: string?)
		if destroyed or not active or (name ~= nil and name ~= active) then return end
		records[active].frame.Visible = false
		active = nil
		ContextActionService:UnbindAction(action)
		local selected = GuiService.SelectedObject
		if selected == nil or selected:IsDescendantOf(root) then
			GuiService.SelectedObject = if previousFocus and previousFocus.Parent and previousFocus.Selectable and isVisible(previousFocus, game) then previousFocus else nil
		end
		previousFocus = nil
	end
	function api:Register(name: string, build: (Frame, any) -> ()): Frame
		assert(not destroyed and not registering, "Screens is destroyed or registering")
		assert(type(name) == "string" and #name > 0 and #name <= 64 and records[name] == nil, "Invalid or duplicate screen name")
		assert(type(build) == "function", "Screen builder must be a function")
		local count = 0
		for _ in records do count += 1 end
		assert(count < 64, "Screen registry limit reached")
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundTransparency = 1
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.5)
		frame.Size = UDim2.fromScale(0.96, 0.94)
		frame.Visible = false
		frame.SelectionGroup = true
		local constraint = Instance.new("UISizeConstraint")
		constraint.MaxSize = Vector2.new(1600, 1200)
		constraint.Parent = frame
		frame.Parent = root
		local cleanup = Cleanup.new()
		registering = true
		local thread = coroutine.create(build)
		local ok, message = coroutine.resume(thread, frame, cleanup)
		if coroutine.status(thread) ~= "dead" then
			task.cancel(thread)
			ok, message = false, "Screen builder must not yield"
		end
		registering = false
		if not ok or destroyed then
			cleanup:Destroy(); frame:Destroy()
			error(if destroyed then "Screens destroyed during registration" else message, 2)
		end
		-- Builders may style content, but initial visibility belongs to the registry.
		frame.Visible = false
		records[name] = {frame = frame, cleanup = cleanup}
		return frame
	end
	function api:Open(name: string): Frame
		assert(not destroyed and records[name], "Unknown screen or destroyed registry")
		if active == name then return records[name].frame end
		if not active then previousFocus = GuiService.SelectedObject
		else records[active].frame.Visible = false end
		active = name
		local frame = records[name].frame
		frame.Visible = true
		chooseFocus(frame)
		ContextActionService:BindAction(action, function(_, state)
			if state == Enum.UserInputState.Begin then self:Close() end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.ButtonB, Enum.KeyCode.Escape)
		return frame
	end
	local inputConnection = UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		if not destroyed and active then chooseFocus(records[active].frame) end
	end)
	function api:Destroy()
		if destroyed then return end
		self:Close()
		destroyed = true
		inputConnection:Disconnect()
		ContextActionService:UnbindAction(action)
		for _, record in records do
			record.cleanup:Destroy()
			record.frame:Destroy()
		end
		table.clear(records)
		root:Destroy()
		if owned then gui:Destroy() end
	end
	root.Destroying:Connect(function() api:Destroy() end)
	return table.freeze(api) :: Screens
end

return table.freeze(Screens)
