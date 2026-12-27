-- Numbered SQL migrations. The core's are sql/001.sql, sql/002.sql, ...; a module's are
-- modules/<name>/sql/001.sql, ... Each file runs once, in order, and is recorded in blue_mdt_migrations.
-- Statements may only touch blue_mdt_* tables: anything else stops the migration.
local migrate = {}

local resource = GetCurrentResourceName()

---Splits a file into statements on `;`, skipping `--` comments and semicolons inside quotes.
---@param sql string
---@return string[]
local function split(sql)
    local statements, buffer = {}, {}
    local quote
    local i, n = 1, #sql

    while i <= n do
        local c = sql:sub(i, i)

        if quote then
            buffer[#buffer + 1] = c
            if c == '\\' then
                buffer[#buffer + 1] = sql:sub(i + 1, i + 1)
                i = i + 1
            elseif c == quote then
                quote = nil
            end
        elseif c == '-' and sql:sub(i + 1, i + 1) == '-' then
            local eol = sql:find('\n', i, true) or n
            i = eol
        elseif c == "'" or c == '"' or c == '`' then
            quote = c
            buffer[#buffer + 1] = c
        elseif c == ';' then
            local statement = table.concat(buffer):match('^%s*(.-)%s*$')
            if statement ~= '' then statements[#statements + 1] = statement end
            buffer = {}
        else
            buffer[#buffer + 1] = c
        end

        i = i + 1
    end

    local rest = table.concat(buffer):match('^%s*(.-)%s*$')
    if rest ~= '' then statements[#statements + 1] = rest end

    return statements
end

---@param statement string
---@return boolean ok
---@return string? why
local function allowed(statement)
    local tokens, i = {}, 1
    while i <= #statement do
        local c = statement:sub(i, i)
        if c:match('%s') then i = i + 1
        elseif c == "'" or c == '"' then
            local q, closed = c, false
            i = i + 1
            while i <= #statement do
                c = statement:sub(i, i)
                i = i + 1
                if c == '\\' then i = i + 1
                elseif c == q then
                    if statement:sub(i, i) == q then i = i + 1 else closed = true; break end
                end
            end
            if not closed then return false, 'unterminated literal' end
            tokens[#tokens + 1] = '<literal>'
        elseif c == '`' then
            local stop = statement:find('`', i + 1, true)
            if not stop then return false, 'unterminated identifier' end
            local identifier = statement:sub(i + 1, stop - 1)
            if not identifier:match('^[%w_]+$') then return false, 'bad identifier' end
            tokens[#tokens + 1] = '@' .. identifier:upper()
            i = stop + 1
        else
            local word = statement:match('^[%w_]+', i)
            if word then tokens[#tokens + 1] = word:upper(); i = i + #word
            else tokens[#tokens + 1] = c; i = i + 1 end
        end
    end
    -- A deliberately small grammar. Unknown statement shapes/options fail closed.
    local t, pos = tokens, 1
    local function take(v) if t[pos] == v then pos = pos + 1; return true end return false end
    local function need(v) assert(take(v), 'expected ' .. v) end
    local function ident()
        local v = t[pos]; assert(v and v:match('^@?[A-Z_][A-Z0-9_]*$'), 'identifier required')
        pos = pos + 1; return (v:gsub("^@", ""))
    end
    local function target() assert(ident():match('^BLUE_MDT_[A-Z0-9_]+$'), 'foreign target') end
    local function value()
        take('-')
        local v = t[pos]
        assert(v and (v == '<literal>' or v:match('^%d+$') or v == 'NULL' or v == 'CURRENT_TIMESTAMP'), 'literal required')
        pos = pos + 1
    end
    local function columns()
        need('('); ident()
        while take(',') do ident() end
        need(')')
    end
    local types = { INT=true, INTEGER=true, BIGINT=true, TINYINT=true, SMALLINT=true, MEDIUMINT=true,
        VARCHAR=true, CHAR=true, TEXT=true, LONGTEXT=true, MEDIUMTEXT=true, DATETIME=true,
        TIMESTAMP=true, DATE=true, JSON=true, BOOLEAN=true, DECIMAL=true, DOUBLE=true, FLOAT=true, BLOB=true, LONGBLOB=true }
    local function definition()
        if take('PRIMARY') then need('KEY'); columns(); return end
        if take('UNIQUE') then
            if not take('KEY') then take('INDEX') end
            if t[pos] ~= '(' then ident() end
            columns(); return
        end
        if take('KEY') or take('INDEX') then
            if t[pos] ~= '(' then ident() end
            columns(); return
        end
        ident()
        assert(types[t[pos]], 'unsupported column type'); pos = pos + 1
        if take('(') then
            assert(t[pos] and t[pos]:match('^%d+$')); pos = pos + 1
            if take(',') then assert(t[pos] and t[pos]:match('^%d+$')); pos = pos + 1 end
            need(')')
        end
        while true do
            if take('UNSIGNED') or take('AUTO_INCREMENT') or take('NULL') then
                -- Accepted flag.
            elseif take('NOT') then need('NULL')
            elseif take('DEFAULT') then value()
            elseif take('ON') then need('UPDATE'); need('CURRENT_TIMESTAMP')
            elseif take('PRIMARY') then need('KEY')
            elseif take('UNIQUE') then take('KEY')
            else break end
        end
    end
    local function assignments()
        repeat ident(); need('='); value() until not take(',')
    end
    local function where()
        if take('WHERE') then
            repeat
                ident()
                if take('IN') then need('('); value(); while take(',') do value() end; need(')')
                else
                    assert(take('=') or take('<') or take('>'), 'comparison required')
                    take('='); value()
                end
            until not (take('AND') or take('OR'))
        end
        if take('ORDER') then need('BY'); ident(); if not take('DESC') then take('ASC') end end
        if take('LIMIT') then assert(t[pos] and t[pos]:match('^%d+$')); pos = pos + 1 end
    end
    local ok, err = pcall(function()
        if take('CREATE') then
            if take('TABLE') then
                if take('IF') then need('NOT'); need('EXISTS') end
                target(); need('('); definition()
                while take(',') do definition() end
                need(')')
                while pos <= #t do
                    if take('ENGINE') then
                        take('=')
                        assert(take('INNODB') or take('ARIA') or take('MYISAM'), 'unsupported engine')
                    elseif take('DEFAULT') then
                        if take('CHARACTER') then need('SET') else need('CHARSET') end
                        take('='); assert(take('UTF8MB4') or take('UTF8'), 'unsupported charset')
                    elseif take('COLLATE') then
                        take('='); assert(take('UTF8MB4_UNICODE_CI') or take('UTF8MB4_GENERAL_CI') or take('UTF8MB4_BIN'), 'unsupported collation')
                    else error('unsupported table option') end
                end
            else
                take('UNIQUE'); need('INDEX'); ident(); need('ON'); target(); columns()
            end
        elseif take('ALTER') then
            need('TABLE'); target()
            repeat
                if take('ADD') or take('MODIFY') then take('COLUMN'); definition()
                elseif take('CHANGE') then take('COLUMN'); ident(); definition()
                elseif take('DROP') then
                    if take('PRIMARY') then need('KEY')
                    else if not take('COLUMN') then if not take('INDEX') then take('KEY') end end; ident() end
                else error('unsupported ALTER') end
            until not take(',')
        elseif take('INSERT') then
            take('IGNORE'); need('INTO'); target()
            if take('SET') then assignments()
            else
                if t[pos] == '(' then columns() end
                need('VALUES')
                repeat need('('); value(); while take(',') do value() end; need(')') until not take(',')
            end
        elseif take('UPDATE') then target(); need('SET'); assignments(); where()
        elseif take('DELETE') then need('FROM'); target(); where()
        else error('unsupported statement') end
        assert(pos > #t, 'unsupported SQL tail')
    end)
    return ok, not ok and tostring(err) or nil
end
migrate.allowed = allowed
migrate.split = split

local function ensureTable()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS `blue_mdt_migrations` (
        `scope` VARCHAR(48) NOT NULL,
        `version` INT UNSIGNED NOT NULL,
        `applied_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (`scope`, `version`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS blue_mdt_migration_steps (scope VARCHAR(48) NOT NULL, version INT UNSIGNED NOT NULL, statement INT UNSIGNED NOT NULL, PRIMARY KEY (scope, version, statement)) ENGINE=InnoDB]])
end

local ready = false

---Runs the pending migrations in `folder` (e.g. 'sql' or 'modules/reports/sql') under `scope`.
---@param scope string
---@param folder string
---@return boolean ok
function migrate.run(scope, folder)
    if not ready then
        ensureTable()
        ready = true
    end

    local done = {}
    local rows = MySQL.query.await('SELECT version FROM blue_mdt_migrations WHERE scope = ?', { scope }) or {}

    for i = 1, #rows do done[rows[i].version] = true end

    local version = 1

    while true do
        local file = ('%s/%03d.sql'):format(folder, version)
        local sql = LoadResourceFile(resource, file)
        if not sql then break end

        if not done[version] then
            local statements = split(sql)

            for i = 1, #statements do
                local ok, why = allowed(statements[i])

                if not ok then
                    lib.print.error(('migration %s refused: statement %d %s'):format(file, i, why))
                    return false
                end
            end

            local progress = {}
            for _, row in ipairs(MySQL.query.await('SELECT statement FROM blue_mdt_migration_steps WHERE scope = ? AND version = ?', { scope, version }) or {}) do progress[row.statement] = true end
            for i = 1, #statements do
                local ok, err = true, nil
                if not progress[i] then
                    ok, err = pcall(MySQL.query.await, statements[i])
                    if ok then MySQL.insert.await('INSERT INTO blue_mdt_migration_steps (scope, version, statement) VALUES (?, ?, ?)', { scope, version, i }) end
                end

                if not ok then
                    lib.print.error(('migration %s failed at statement %d: %s'):format(file, i, err))
                    return false
                end
            end

            MySQL.insert.await('INSERT INTO blue_mdt_migrations (scope, version) VALUES (?, ?)', { scope, version })
            lib.print.info(('applied migration %s'):format(file))
        end

        version = version + 1
    end

    return true
end

return migrate
