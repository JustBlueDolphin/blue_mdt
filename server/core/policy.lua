-- Record policy changes. `generation` counts record ACL/visibility/tag/sharing changes (pushed to clients);
-- `epoch` also counts every envelope invalidation (an officer's owning department moving, a cache reset).
-- Read callbacks compare `epoch` around the whole reply (api.lua `read`).
local policy = { generation = 0, epoch = 0 }
local listeners = {}
function policy.onChange(fn) listeners[#listeners + 1] = fn end
function policy.touch() policy.epoch = policy.epoch + 1 end
function policy.changed(scope)
    policy.generation = policy.generation + 1
    policy.touch()
    for _, fn in ipairs(listeners) do fn(scope) end
end
return policy
