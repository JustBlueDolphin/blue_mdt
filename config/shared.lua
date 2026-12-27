-- Settings both sides read. Access, super-admins, uploads and limits are in config/server.lua.
return {
    command = 'mdt',
    keybind = 'F11',

    -- Hold a tablet while the MDT is open.
    tablet = {
        enabled = true,
        model = 'prop_cs_tablet',
        dict = 'amb@code_human_in_bus_passenger_idles@female@tablet@base',
        clip = 'base',
    },

    -- Unit statuses, in picker order. `tone` picks the colour: green, amber, red, blue or grey.
    statuses = {
        { value = 'available', label = 'Available', tone = 'green' },
        { value = 'busy', label = 'Busy', tone = 'amber' },
        { value = 'enroute', label = 'En route', tone = 'amber' },
        { value = 'onscene', label = 'On scene', tone = 'blue' },
        { value = 'offduty', label = 'Off duty', tone = 'grey' },
    },

    -- Clock and dates in the MDT: '24h' or '12h', and day/month order 'dmy', 'mdy' or 'ymd'.
    clock = '24h',
    dateOrder = 'dmy',

    callsign = {
        maxLength = 12,
        -- Letters, digits, spaces and dashes.
        pattern = '^[%w%- ]+$',
    },
}
