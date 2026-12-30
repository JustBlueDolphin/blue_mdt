-- The feature modules that load, in order. A module is the folder modules/<name>/ plus its pages in
-- web/src/modules/<name>/ (see docs/MODULES.md). Taking a line out switches that module off: its callbacks,
-- pages and permissions are gone, its tables stay.
return {
    'dashboard',
    'officer',
    'roster',
    'management',
    'pd',
    'bulletins',
    'legislation',
    'courts',
    -- 'budget',  -- Requires blue_city.
    'people',
    'records',
    'medical',
    'vehicles',
    'cad',       -- Live board and role grants for the separate blue_dispatch resource.
    -- 'dispatch',  -- Optional built-in dispatch.
    'announce',
    'applications',
}
