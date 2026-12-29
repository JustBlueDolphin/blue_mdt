fx_version 'cerulean'
game 'gta5'
node_version '22'
lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'blue_mdt'
description 'Public service MDT for department management, training, records, courts and live documents'
version '0.4.0-rc.1'

-- Optional Blue-Box grouping. Stock Qbox uses ox_lib's normal key mapping.
client_script 'client/keybinds.lua'
shared_script '@ox_lib/init.lua'

client_script 'client/init.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/browser.js',
    'server/init.lua',
    -- Holds the live documents (Yjs). Built from web/collab by `npm run build`.
    'server/dist/collab.js',
}

ui_page 'web/build/index.html'

files {
    'config/shared.lua',
    'config/modules.lua',
    'client/*.lua',
    'modules/**/client.lua',
    'web/build/index.html',
    'web/build/assets/*',
}

dependencies {
    '/onesync',
    'ox_lib',
    'oxmysql',
    'qbx_core',
}
