-- In-resource announcement bus. A module calls emit(event, record, fields) after its write committed; the
-- announce module attaches the sender when it loads. With announce switched off, nothing is announced.
-- A field may be a function: it is called at delivery, after the settings and visibility reads, for values that
-- can stop being publishable meanwhile (a scratched VIN). It returns the value, or nil to leave it out.
local sink
local bus = {}
function bus.attach(fn) sink = fn end
function bus.emit(event, record, fields)
    if sink then sink(event, record, fields or {}) end
end
return bus
