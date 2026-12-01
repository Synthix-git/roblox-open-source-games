--!strict
local RateLimiter = {}
RateLimiter.__index = RateLimiter
export type Options = {capacity: number, refillPerSecond: number, clock: (() -> number)?}
export type Limiter = typeof(setmetatable({} :: {
	_capacity: number, _refill: number, _clock: () -> number,
	_buckets: {[any]: {tokens: number, last: number}}, _destroyed: boolean,
}, RateLimiter))

local function finite(value: number): boolean
	return value == value and value > -math.huge and value < math.huge
end

function RateLimiter.new(options: Options): Limiter
	assert(finite(options.capacity) and options.capacity >= 1, "Invalid bucket capacity")
	assert(finite(options.refillPerSecond) and options.refillPerSecond > 0, "Invalid bucket refill")
	return setmetatable({_capacity=options.capacity, _refill=options.refillPerSecond,
		_clock=options.clock or os.clock, _buckets={}, _destroyed=false}, RateLimiter)
end

function RateLimiter.Allow(self: Limiter, key: any, cost: number?): boolean
	local amount = cost or 1
	if self._destroyed or key == nil or (type(key) == "number" and key ~= key) or not finite(amount) or amount <= 0 or amount > self._capacity then return false end
	local now = self._clock()
	if not finite(now) then return false end
	local bucket = self._buckets[key]
	if not bucket then
		bucket = {tokens=self._capacity, last=now}
		self._buckets[key] = bucket
	end
	local elapsed = math.max(0, now - bucket.last)
	bucket.tokens = math.min(self._capacity, bucket.tokens + elapsed * self._refill)
	bucket.last = math.max(bucket.last, now)
	if bucket.tokens < amount then return false end
	bucket.tokens -= amount
	return true
end

function RateLimiter.Remove(self: Limiter, key: any) self._buckets[key] = nil end
function RateLimiter.Clear(self: Limiter) table.clear(self._buckets) end
function RateLimiter.Destroy(self: Limiter)
	self:Clear()
	self._destroyed = true
end

return table.freeze(RateLimiter)
