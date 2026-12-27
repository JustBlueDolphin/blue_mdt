-- FIFO per-key serialization across SQL awaits. Always release on failure.
-- Reentrant: the coroutine holding a key runs a nested call for that key inline (it would otherwise wait on
-- itself forever), so records.lock(...) may call records.update(...) on the same record.
local tails, holders = {}, {}
return function(key, fn, ...)
    local co = coroutine.running()
    if holders[key] == co then return fn(...) end
    local previous = tails[key]
    local done = promise.new()
    tails[key] = done
    if previous then Citizen.Await(previous) end
    holders[key] = co
    local result = table.pack(pcall(fn, ...))
    holders[key] = nil
    if tails[key] == done then tails[key] = nil end
    done:resolve(true)
    if not result[1] then error(result[2]) end
    return table.unpack(result, 2, result.n)
end
