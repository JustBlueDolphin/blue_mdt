-- The civilian justice portal: /law, or exports.blue_mdt:OpenLawPortal('docket') from a phone app or a
-- courthouse terminal. Anyone with a character may open it; it shows public records only.
local PAGES <const> = { laws = 'laws', penal = 'penal-code', docket = 'portal-docket', documents = 'portal-docs', applications = 'applicationsPublic' }

---@param which string? 'laws' | 'penal' | 'docket' | 'documents' | 'applications'
local function openPortal(which)
    exports[cache.resource]:OpenPortal({ page = PAGES[which] or 'laws', params = {} })
end

RegisterCommand('law', function(_, args) openPortal(args[1]) end, false)
exports('OpenLawPortal', openPortal)
