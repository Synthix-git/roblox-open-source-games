--!strict
local RunService = game:GetService("RunService")

export type Kind = "info" | "success" | "warning" | "error"
export type Notifications = {
	Push: (self: Notifications, message: string, kind: Kind?, duration: number?) -> (() -> ()),
	Destroy: (self: Notifications) -> (),
}
local Notifications = {}
local MAX_QUEUED = 32

function Notifications.new(parent: PlayerGui | ScreenGui, maxVisible: number?): Notifications
	assert(RunService:IsClient(), "Notifications requires a client")
	assert(typeof(parent) == "Instance" and (parent:IsA("PlayerGui") or parent:IsA("ScreenGui")), "Notifications requires PlayerGui or ScreenGui")
	local capacity = maxVisible or 3
	assert(type(capacity) == "number" and capacity >= 1 and capacity <= 8 and capacity % 1 == 0, "maxVisible must be an integer from 1 to 8")
	local owned = parent:IsA("PlayerGui")
	local gui = if owned then Instance.new("ScreenGui") else parent :: ScreenGui
	if owned then
		gui.Name = "SYNMODENotifications"
		gui.ResetOnSpawn = false
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.DisplayOrder = 20
	end
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local root = Instance.new("ScrollingFrame")
	root.Name = "Notifications"
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.fromScale(0.98, 0.02)
	root.Size = UDim2.fromScale(0.92, 0.9)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.CanvasSize = UDim2.fromOffset(0, 0)
	root.AutomaticCanvasSize = Enum.AutomaticSize.Y
	root.ScrollingDirection = Enum.ScrollingDirection.Y
	root.ScrollBarThickness = 4
	root.Selectable = false
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(420, 1200)
	constraint.Parent = root
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = root
	root.Parent = gui
	if owned then gui.Parent = parent end
	local destroyed = false
	local queue: {any} = {}
	local visible: {any} = {}
	local sequence = 0
	local api: any = {}
	local pump: () -> ()
	local function dispose(item: any)
		item.alive = false
		if item.timer then task.cancel(item.timer); item.timer = nil end
		if item.connection then item.connection:Disconnect(); item.connection = nil end
		if item.button then item.button:Destroy(); item.button = nil end
		item.message = nil
	end
	local function dismiss(item: any)
		if not item.alive then return end
		local index = table.find(visible, item)
		if index then table.remove(visible, index)
		else
			local queued = table.find(queue, item)
			if queued then table.remove(queue, queued) end
		end
		dispose(item)
		if not destroyed then pump() end
	end
	pump = function()
		while not destroyed and #visible < capacity and #queue > 0 do
			local item = table.remove(queue, 1)
			table.insert(visible, item)
			local button = Instance.new("TextButton")
			button.Name = "Notification"
			button:SetAttribute("Kind", item.kind)
			button.LayoutOrder = item.order
			button.Size = UDim2.new(1, 0, 0, 52)
			button.AutomaticSize = Enum.AutomaticSize.Y
			button.BackgroundColor3 = Color3.fromRGB(28, 31, 38)
			button.TextColor3 = Color3.fromRGB(244, 246, 250)
			button.Font = Enum.Font.Gotham
			button.TextSize = 16
			button.TextWrapped = true
			button.RichText = false
			button.Text = item.message
			button.Selectable = true
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 12)
			padding.PaddingRight = UDim.new(0, 12)
			padding.PaddingTop = UDim.new(0, 12)
			padding.PaddingBottom = UDim.new(0, 12)
			padding.Parent = button
			item.button = button
			item.connection = button.Activated:Connect(function() dismiss(item) end)
			button.Parent = root
			item.timer = task.delay(item.duration, function()
				item.timer = nil
				dismiss(item)
			end)
		end
	end
	function api:Push(message: string, kind: Kind?, duration: number?): () -> ()
		assert(not destroyed, "Notifications is destroyed")
		assert(type(message) == "string" and #message > 0 and #message <= 512, "Notification message must contain 1 to 512 bytes")
		local category = kind or "info"
		assert(category == "info" or category == "success" or category == "warning" or category == "error", "Invalid notification kind")
		local seconds = duration or 5
		assert(type(seconds) == "number" and seconds == seconds and seconds >= 0.1 and seconds <= 60, "Notification duration must be from 0.1 to 60 seconds")
		if #queue >= MAX_QUEUED then dispose(table.remove(queue, 1)) end
		sequence += 1
		local item = {message = message, kind = category, duration = seconds, order = sequence, alive = true}
		table.insert(queue, item)
		pump()
		return function() dismiss(item) end
	end
	function api:Destroy()
		if destroyed then return end
		destroyed = true
		for _, item in visible do dispose(item) end
		for _, item in queue do dispose(item) end
		table.clear(visible); table.clear(queue)
		root:Destroy()
		if owned then gui:Destroy() end
	end
	root.Destroying:Connect(function() api:Destroy() end)
	return table.freeze(api) :: Notifications
end

return table.freeze(Notifications)
