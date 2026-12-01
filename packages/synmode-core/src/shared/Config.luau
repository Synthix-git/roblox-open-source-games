--!strict
local Table = require(script.Parent.Table)
local Config = {}
Config.__index = Config
export type Config = typeof(setmetatable({ _values = {} :: { [string]: any } }, Config))

function Config.new(defaults: { [string]: any }, overrides: { [string]: any }?): Config
	local values = Table.copy(defaults)
	for key, value in overrides or {} do
		assert(type(key) == "string", "configuration keys must be strings")
		values[key] = Table.copy(value)
	end
	for key in values do assert(type(key) == "string", "configuration keys must be strings") end
	local valid, message = Table.validateSerializable(values)
	assert(valid, message)
	return setmetatable({ _values = values }, Config)
end

function Config.Get(self: Config, key: string): any
	return Table.copy(self._values[key])
end

function Config.IsEnabled(self: Config, key: string): boolean
	return self._values[key] == true
end

function Config.Snapshot(self: Config): { [string]: any }
	return Table.copy(self._values)
end

return table.freeze(Config)
