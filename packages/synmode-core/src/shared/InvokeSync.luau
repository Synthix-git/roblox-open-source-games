--!strict
-- Internal lifecycle boundary: callbacks must finish in their first resume.
return function(callback: (...any) -> (), ...: any): (boolean, any)
	local thread = coroutine.create(callback)
	local ok, message = coroutine.resume(thread, ...)
	if not ok then return false, message end
	if coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		return false, "callback must not yield"
	end
	return true, nil
end
