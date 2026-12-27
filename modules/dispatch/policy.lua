local policy = {}
function policy.coords(value)
    if type(value) ~= 'table' and type(value) ~= 'vector3' then return nil end
    local out = {}
    for _, key in ipairs({ 'x', 'y', 'z' }) do
        local n = value[key]
        if type(n) ~= 'number' or n ~= n or math.abs(n) > 16000 then return nil end
        out[key] = n
    end
    return out
end
function policy.writable(mdt, actor, action, id)
    if not actor or not actor.onduty then return false end
    return mdt.can(actor, 'calls.' .. action, id and { type = 'call', id = id } or nil)
end
return policy
