-- Isolated schema work. No WoW APIs, events, disk access or global assignment.
local Database = {schema = 2}

local function text(value)
    return type(value) == "string" and value:find("%S") ~= nil and not value:find("%c")
end

local function guid(value)
    return text(value) and not value:find("%s")
end

local function coordinate(value)
    return type(value) == "number" and value >= 0 and value <= 1
end

local function onlyFields(record, fields)
    if type(record) ~= "table" then return false end
    for key in pairs(record) do
        if not fields[key] then return false end
    end
    return true
end

local function copyFields(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function normalizeSettings(s)
    if not onlyFields(s, {auto=true, sound=true, x=true, y=true}) then return nil end
    if s.auto ~= nil and type(s.auto) ~= "boolean" then return nil end
    if s.sound ~= nil and type(s.sound) ~= "boolean" then return nil end
    local reset = (s.x ~= nil or s.y ~= nil) and not (coordinate(s.x) and coordinate(s.y))
    if not reset and s.auto ~= nil and s.sound ~= nil then return s end
    local settings = copyFields(s)
    if settings.auto == nil then settings.auto = false end
    if settings.sound == nil then settings.sound = false end
    if reset then
        settings.x, settings.y = nil, nil
        return settings, "position-reset"
    end
    return settings
end

local function addressValid(address)
    return onlyFields(address, {name=true}) and text(address.name)
end

local function validateRecords(db)
    if not onlyFields(db, {schema=true, settings=true, characters=true,
                           mainAddresses=true, legacyPair=true})
        or db.schema ~= Database.schema
        or type(db.characters) ~= "table" or type(db.mainAddresses) ~= "table" then
        return false
    end
    local hint = db.legacyPair
    if hint ~= nil and not (onlyFields(hint, {name=true, guid=true})
        and text(hint.name) and guid(hint.guid)) then return false end

    local referenced = {}
    for id, character in pairs(db.characters) do
        if not guid(id) or type(character) ~= "table" then return false end
        if character.role == "main" then
            if not onlyFields(character, {role=true, navigators=true})
                or type(character.navigators) ~= "table" then return false end
            for peer, address in pairs(character.navigators) do
                if not guid(peer) or peer == id or not addressValid(address) then return false end
            end
        elseif character.role == "navigator" then
            local main = character.mainGUID
            if not onlyFields(character, {role=true, mainGUID=true})
                or not guid(main) or main == id or not db.mainAddresses[main] then return false end
            referenced[main] = true
        else
            return false
        end
    end
    for main, address in pairs(db.mainAddresses) do
        if not referenced[main] or not addressValid(address) then return false end
    end
    return true
end

local function normalize(db)
    if not validateRecords(db) then return nil end
    local settings, warning = normalizeSettings(db.settings)
    if not settings then return nil end
    -- An empty roster grants no role, just as after removing the last peer.
    local characters = db.characters
    for id, c in pairs(db.characters) do
        if c.role == "main" and not next(c.navigators) then
            if characters == db.characters then characters = copyFields(characters) end
            characters[id] = nil
        end
    end
    if settings == db.settings and characters == db.characters then return db end
    local repaired = copyFields(db)
    repaired.settings, repaired.characters = settings, characters
    return repaired, warning
end

-- Unversioned 1.2.2 contains only scalar fields. Reject nested or non-finite
-- values rather than creating a snapshot we cannot safely persist.
local function legacyLayout(old)
    if not onlyFields(old, {auto=true, sound=true, x=true, y=true, main=true, guid=true}) then
        return false
    end
    for _, value in pairs(old) do
        local kind = type(value)
        if kind == "number" then
            if not (math.abs(value) < math.huge) then return false end
        elseif kind ~= "boolean" and kind ~= "string" then
            return false
        end
    end
    return true
end

-- Pure preparation. Return the existing backup unchanged unless migration succeeds.
function Database.open(saved, backup, now)
    if saved ~= nil and type(saved) ~= "table" then return nil, "invalid-save", backup end
    if saved and saved.schema ~= nil then
        if saved.schema ~= Database.schema then return nil, "unsupported-schema", backup end
        local db, warning = normalize(saved)
        if not db then return nil, "invalid-save", backup end
        return db, db == saved and "current" or "repaired", backup, warning
    end
    local old = saved or {}
    if not legacyLayout(old) then return nil, "unknown-layout", backup end
    local settings = {auto=old.auto, sound=old.sound, x=old.x, y=old.y}
    local db = {schema=Database.schema, settings=settings, characters={}, mainAddresses={}}
    if old.main ~= nil or old.guid ~= nil then
        db.legacyPair = {name=old.main, guid=old.guid}
    end
    local candidate, warning = normalize(db)
    if not candidate then return nil, "invalid-save", backup end
    if not saved then return candidate, "new", backup end
    if type(now) ~= "number" or now <= 0 or now % 1 ~= 0 then
        return nil, "invalid-timestamp", backup
    end
    local snapshot = {
        backupFormat=1, sourceSchema=1, targetSchema=Database.schema,
        createdAt=now, data=copyFields(old),
    }
    return candidate, "migrated", snapshot, warning
end

-- The caller supplies an account's two SavedVariables slots and a timestamp.
-- Tests inject a plain table. No real globals are bound in this module.
function Database.initialize(store, now)
    local db, status, backup, warning = Database.open(
        store.FlowNavigatorDB, store.FlowNavigatorMigrationBackup, now)
    if not db then return nil, status end
    store.FlowNavigatorDB, store.FlowNavigatorMigrationBackup = db, backup
    return db, status, warning
end

-- Storage operations take an opened database and a pair already verified
-- by the caller. They do not authenticate messages or initiate registration.
-- Login needs the role and, for a Navigator, the stored whisper destination.
function Database.identity(db, id)
    local c = db.characters[id]
    if not c then return "unregistered" end
    if c.role == "main" then return "main" end
    return "navigator", c.mainGUID, db.mainAddresses[c.mainGUID].name
end

function Database.address(db, id, peer)
    local c = db.characters[id]
    if not c then return nil end
    if c.role == "main" then
        local address = c.navigators[peer]
        return address and address.name
    end
    if c.mainGUID == peer then return db.mainAddresses[peer].name end
end

-- Opaque in-memory revisions. Never expose mutable records to the renderer
-- or add fields to saved data. Recreating an identical link changes its key.
local revisions = setmetatable({}, {__mode="k"})
local function revision(record)
    if not revisions[record] then revisions[record] = {} end
    return revisions[record]
end

function Database.references(db, main)
    local count = 0
    for _, character in pairs(db.characters) do
        if character.mainGUID == main then count = count+1 end
    end
    return count
end

-- Detached rows for one settings screen. Equal names remain distinct links.
function Database.links(db, id)
    local role, main, address = Database.identity(db,id)
    local rows = {}
    if role == "navigator" then
        rows[1] = {peer=main, name=address, revision=revision(db.characters[id]),
            shared=revision(db.mainAddresses[main])}
    elseif role == "main" then
        for peer, link in pairs(db.characters[id].navigators) do
            rows[#rows+1] = {peer=peer, name=link.name, revision=revision(link)}
        end
        table.sort(rows,function(a,b)
            if a.name == b.name then return a.peer < b.peer end
            return a.name < b.name
        end)
    end
    return rows
end

-- Exact address, scoped to a single main. Even a unique candidate needs
-- independent sender verification before any automatic invitation.
function Database.candidate(db, id, name)
    local c = db.characters[id]
    if not c or c.role ~= "main" or not text(name) then return nil, "unknown" end
    local match
    for peer, address in pairs(c.navigators) do
        if address.name == name then
            if match then return nil, "ambiguous" end
            match = peer
        end
    end
    if match then return match, "unique" end
    return nil, "unknown"
end

-- Check before OFFER/ACCEPT without saving consent or creating a link.
function Database.canRegister(db, id, role, peer, name)
    if not guid(id) or not guid(peer) or id == peer or not text(name) then
        return nil, "invalid-pair"
    end
    local c = db.characters[id]
    if c and c.role ~= role then return nil, "role-conflict" end
    if role == "main" then
        local address = c and c.navigators[peer]
        if address and address.name ~= name then return nil, "refresh-required" end
    elseif role == "navigator" then
        if c and c.mainGUID ~= peer then return nil, "unpair-first" end
        local address = db.mainAddresses[peer]
        if address and address.name ~= name then
            return nil, c and "refresh-required" or "refresh-on-registered-navigator"
        end
    else
        return nil, "invalid-role"
    end
    return true
end

function Database.register(db, id, role, peer, name)
    -- The roster or local registration may have changed during confirmation.
    local ok, reason = Database.canRegister(db, id, role, peer, name)
    if not ok then return nil, reason end
    if Database.address(db, id, peer) then return true end
    if role == "main" then
        local c = db.characters[id] or {role="main", navigators={}}
        c.navigators[peer] = {name=name}
        db.characters[id] = c
    else
        db.mainAddresses[peer] = {name=name}
        db.characters[id] = {role="navigator", mainGUID=peer}
    end
    return true
end

function Database.refresh(db, id, peer, previousName, name)
    local current = Database.address(db, id, peer)
    if not current then return nil, "unregistered" end
    if current ~= previousName then return nil, "stale-address" end
    if not text(name) then return nil, "invalid-name" end
    local c = db.characters[id]
    local addresses = c.role == "main" and c.navigators or db.mainAddresses
    addresses[peer] = {name=name}
    return true
end

function Database.remove(db, id, peer)
    if not Database.address(db, id, peer) then return nil, "unregistered" end
    local c = db.characters[id]
    if c.role == "main" then
        c.navigators[peer] = nil
        if not next(c.navigators) then db.characters[id] = nil end
    else
        db.characters[id] = nil
        for _, other in pairs(db.characters) do
            if other.mainGUID == peer then return true end
        end
        db.mainAddresses[peer] = nil
    end
    return true
end

return Database
