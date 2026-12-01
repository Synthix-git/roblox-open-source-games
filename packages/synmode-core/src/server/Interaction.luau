--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local InvokeSync = require(game:GetService("ReplicatedStorage").SYNMODECore.InvokeSync)
local Interaction = {}
Interaction.__index = Interaction

export type Actor = { position: Vector3, alive: boolean, active: boolean, character: Model? }
export type Definition = {
	maxDistance: number,
	cooldown: number,
	enabled: (boolean | ((any) -> boolean))?,
	lineOfSight: boolean?,
	callback: (any, string) -> (boolean?, string?),
}
export type Options = { clock: (() -> number)?, resolveActor: ((any) -> Actor?)? }
export type PromptOptions = { actionText: string?, objectText: string?, holdDuration: number? }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function idValid(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= 128 and utf8.len(value) ~= nil
end
local function vectorValid(value: any): boolean
	return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end
local function resolveActor(player: any): Actor?
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then return nil end
	local character = player.Character
	if not character or not character:IsDescendantOf(workspace) then return nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then return nil end
	return {position=root.Position, alive=humanoid.Health > 0, active=true, character=character}
end

function Interaction.new(options: Options?): any
	local config = options or {}
	assert(type(config) == "table", "invalid interaction options")
	assert(config.clock == nil or type(config.clock) == "function", "invalid clock")
	assert(config.resolveActor == nil or type(config.resolveActor) == "function", "invalid actor resolver")
	return setmetatable({ _clock=config.clock or os.clock, _resolve=config.resolveActor or resolveActor,
		_entries={}, _count=0, _states={}, _destroyed=false, _leave=nil }, Interaction)
end

function Interaction.Register(self: any, id: string, part: BasePart, definition: Definition): ()
	assert(RunService:IsServer(), "server only")
	assert(not self._destroyed and idValid(id) and not self._entries[id], "invalid or duplicate interaction ID")
	assert(self._count < 512, "interaction registration limit exceeded")
	assert(typeof(part) == "Instance" and part:IsA("BasePart") and part:IsDescendantOf(workspace), "live workspace BasePart required")
	assert(type(definition) == "table" and type(definition.callback) == "function", "callback required")
	assert(finite(definition.maxDistance) and definition.maxDistance > 0 and definition.maxDistance <= 10000, "invalid maxDistance")
	assert(finite(definition.cooldown) and definition.cooldown >= 0.05, "cooldown must be at least 0.05 seconds")
	assert(definition.enabled == nil or type(definition.enabled) == "boolean" or type(definition.enabled) == "function", "invalid enabled rule")
	assert(definition.lineOfSight == nil or type(definition.lineOfSight) == "boolean", "invalid lineOfSight")
	self._entries[id] = {part=part, definition=table.clone(definition), prompt=nil, connection=nil}
	self._count += 1
	if not self._leave then
		self._leave=Players.PlayerRemoving:Connect(function(player) self:RemovePlayer(player) end)
	end
end

function Interaction.Try(self: any, player: any, id: string): (boolean, string?)
	if not RunService:IsServer() then return false, "server only" end
	if self._destroyed then return false, "interaction service destroyed" end
	if not idValid(id) then return false, "invalid interaction ID" end
	local entry = self._entries[id]
	if not entry or not entry.part:IsDescendantOf(workspace) then return false, "interaction unavailable" end
	if player == nil then return false, "invalid player" end
	local actor: any = nil
	local resolved, resolveError = InvokeSync(function() actor=self._resolve(player) end)
	if not resolved then return false, "actor resolver failed: " .. tostring(resolveError) end
	if type(actor) ~= "table" or actor.active ~= true or actor.alive ~= true or not vectorValid(actor.position) then return false, "actor inactive" end
	local position = entry.part.Position
	if not vectorValid(position) then return false, "invalid interaction position" end
	local distance = (actor.position-position).Magnitude
	if not finite(distance) or distance > entry.definition.maxDistance then return false, "out of range" end
	local now: any = nil
	local clockOk = InvokeSync(function() now=self._clock() end)
	if not clockOk or not finite(now) then return false, "invalid clock" end
	local state = self._states[player]
	if not state then state={}; self._states[player]=state end
	local previous = state[id]
	if previous and (previous.busy or now < previous.at + entry.definition.cooldown) then return false, "cooldown" end
	-- Guard recursion from custom eligibility callbacks as well as the action itself.
	state[id] = {at=now, busy=true}
	local function reject(message: string): (boolean, string)
		state[id] = previous
		return false, message
	end
	if entry.prompt and (not entry.prompt:IsDescendantOf(entry.part) or not entry.prompt.Enabled) then return reject("prompt disabled") end
	local enabled = entry.definition.enabled
	if enabled == false then return reject("interaction disabled") end
	if type(enabled) == "function" then
		local allowed: any = nil
		local checked = InvokeSync(function() allowed=enabled(player) end)
		if not checked or allowed ~= true then return reject("interaction disabled") end
	end
	if entry.definition.lineOfSight then
		local params = RaycastParams.new()
		params.FilterType=Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances=if actor.character then {actor.character} else {}
		local result=workspace:Raycast(actor.position,position-actor.position,params)
		if result and result.Instance ~= entry.part then return reject("line of sight blocked") end
	end
	local accepted: any, reason: any = nil, nil
	local ok, message=InvokeSync(function() accepted,reason=entry.definition.callback(player,id) end)
	if not self._destroyed and self._states[player] == state then state[id]={at=now,busy=false} end
	if not ok then return false, "interaction callback failed: " .. tostring(message) end
	if accepted == false then return false, if type(reason) == "string" then reason else "interaction rejected" end
	return true, nil
end

function Interaction.BindPrompt(self: any, id: string, options: PromptOptions?): ProximityPrompt
	assert(RunService:IsServer() and not self._destroyed, "active server service required")
	assert(idValid(id) and self._entries[id], "unknown interaction ID")
	local entry=self._entries[id]
	assert(not entry.prompt, "prompt already bound")
	local config=options or {}
	assert(type(config) == "table", "invalid prompt options")
	for _, text in {config.actionText or "", config.objectText or ""} do
		assert(type(text) == "string" and #text <= 128 and utf8.len(text) ~= nil, "invalid prompt text")
	end
	local holdDuration=config.holdDuration or 0
	assert(finite(holdDuration) and holdDuration >= 0 and holdDuration <= 60, "invalid holdDuration")
	local prompt=Instance.new("ProximityPrompt")
	prompt.Name="CoreInteraction"
	prompt.ActionText=config.actionText or ""
	prompt.ObjectText=config.objectText or ""
	prompt.MaxActivationDistance=entry.definition.maxDistance
	prompt.RequiresLineOfSight=entry.definition.lineOfSight == true
	prompt.HoldDuration=holdDuration
	prompt.Enabled=entry.definition.enabled ~= false
	entry.prompt=prompt
	entry.connection=prompt.Triggered:Connect(function(player) self:Try(player,id) end)
	prompt.Parent=entry.part
	return prompt
end

function Interaction.RemovePlayer(self: any, player: any): ()
	self._states[player]=nil
end

function Interaction.Destroy(self: any): ()
	if self._destroyed then return end
	self._destroyed=true
	if self._leave then self._leave:Disconnect(); self._leave=nil end
	for _, entry in self._entries do
		if entry.connection then entry.connection:Disconnect() end
		if entry.prompt then entry.prompt:Destroy() end
	end
	table.clear(self._entries)
	table.clear(self._states)
	self._count=0
end

return Interaction
