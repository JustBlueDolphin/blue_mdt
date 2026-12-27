-- Pure, independently testable validation rules.
local policy = {}
function policy.plate(value)
    if type(value) ~= 'string' then return end
    value = value:upper():match('^%s*(.-)%s*$')
    if #value > 0 and #value <= 8 and value:match('^[%w ]+$') then return value end
end
function policy.near(a, b, radius)
    return (a.x-b.x)^2 + (a.y-b.y)^2 + (a.z-b.z)^2 <= radius^2
end
function policy.outcome(code)
    -- A returned refusal is definite; a thrown call, error result or missing result is unknown.
    if code == nil or code == 'error' or code == 'integration_failed' then return 'needs_review' end
    return 'failed'
end
function policy.unsettled(status)
    return status == 'active' or status == 'pending' or status == 'releasing' or status == 'needs_review'
end
return policy
