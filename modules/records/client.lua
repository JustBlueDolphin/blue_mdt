-- Street names exist only in the game. The server sends the position of a call it has checked and gets a label back.
lib.callback.register('blue_mdt:records.street', function(x, y, z)
    local street, crossing = GetStreetNameAtCoord(x, y, z)
    local name = GetStreetNameFromHashKey(street)
    if crossing ~= 0 then name = name .. ' / ' .. GetStreetNameFromHashKey(crossing) end
    return name .. ', ' .. GetLabelText(GetNameOfZone(x, y, z))
end)

return true
