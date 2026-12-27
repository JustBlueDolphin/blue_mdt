-- Copies public policy values so callers cannot mutate cached authority.
local function copy(value)
    if type(value) ~= 'table' then return value end
    local out = {}; for k, v in pairs(value) do out[k] = copy(v) end
    return out
end
return copy
