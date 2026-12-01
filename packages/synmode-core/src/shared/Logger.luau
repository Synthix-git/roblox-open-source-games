--!strict
local Table = require(script.Parent.Table)
local Logger = {}
Logger.__index = Logger
export type Sink = (level: string, scope: string, message: string, fields: any) -> ()
export type Logger = typeof(setmetatable({ _scope = "", _sink = function(_level: string, _scope: string, _message: string, _fields: any) end :: Sink }, Logger))

local function defaultSink(level: string, scope: string, message: string, _fields: any)
	local output = string.format("[%s][%s] %s", level, scope, message)
	if level == "Warn" or level == "Error" then warn(output) else print(output) end
end

function Logger.new(scope: string, sink: Sink?): Logger
	assert(type(scope) == "string" and #scope > 0, "logger scope is required")
	return setmetatable({ _scope = scope, _sink = sink or defaultSink }, Logger)
end

local function emit(self: Logger, level: string, message: string, fields: any)
	assert(type(message) == "string", "log message must be a string")
	self._sink(level, self._scope, message, Table.copy(fields))
end

function Logger.Debug(self: Logger, message: string, fields: any?) emit(self, "Debug", message, fields) end
function Logger.Info(self: Logger, message: string, fields: any?) emit(self, "Info", message, fields) end
function Logger.Warn(self: Logger, message: string, fields: any?) emit(self, "Warn", message, fields) end
function Logger.Error(self: Logger, message: string, fields: any?) emit(self, "Error", message, fields) end

return table.freeze(Logger)
