local db = ...
local now = 1700000000
local backupKey = "FlowNavigatorMigrationBackup"
local previous = {backupFormat=1, data={main="Preserve me"}}

-- A fresh install has no previous schema. Never infer a restore from a backup.
local fresh = {}
local active, status = db.initialize(fresh)
assert(status == "new" and active == fresh.FlowNavigatorDB and not fresh[backupKey])
local orphan = {[backupKey]=previous}
assert(db.initialize(orphan).legacyPair == nil and orphan[backupKey] == previous)

-- Rotate once on a successful upgrade. Preserve absent defaults as absent.
local source = {auto=false, x=0.25, y=0.75, main="Example Mage", guid="Main-A"}
local store = {FlowNavigatorDB=source, [backupKey]=previous}
local current, migrated, warning = db.initialize(store, now)
assert(migrated == "migrated" and warning == nil and current == store.FlowNavigatorDB)
local snapshot = store[backupKey]
assert(snapshot ~= previous and snapshot.data ~= source)
assert(snapshot.backupFormat == 1 and snapshot.createdAt == now)
assert(snapshot.sourceSchema == 1 and snapshot.targetSchema == 2)
for key, value in pairs(source) do assert(snapshot.data[key] == value) end
for key, value in pairs(snapshot.data) do assert(source[key] == value) end
assert(snapshot.data.sound == nil and current.settings.sound == false)
assert(snapshot.data.auto == false and current.settings.auto == false)
assert(previous.data.main == "Preserve me")
source.x = 0.8
current.legacyPair.name = "Changed"
current.settings.auto = true
assert(db.register(current,"A","navigator","M","Main"))
local reopened, unchanged = db.initialize(store, now+60)
assert(unchanged == "current" and reopened == current and store[backupKey] == snapshot)
assert(snapshot.data.x == 0.25 and snapshot.data.auto == false)
assert(snapshot.data.main == "Example Mage" and not snapshot.data.characters)

-- Position damage is isolated. Never replace the previous generation on repair.
for _, old in ipairs({{x=0.2}, {y=1}, {x=-1,y=0}, {x=false,y=1}, {x=0,y="bad"}}) do
    old.auto, old.sound = false, true
    local slots = {FlowNavigatorDB=old}
    local repaired, outcome, notice = db.initialize(slots, now)
    assert(outcome == "migrated" and notice == "position-reset")
    assert(repaired.settings.x == nil and repaired.settings.y == nil)
    assert(repaired.settings.auto == false and repaired.settings.sound == true)
    assert(slots[backupKey].data.x == old.x and slots[backupKey].data.y == old.y)
end
current.settings.x, current.settings.sound = nil, nil
local repaired, outcome, notice = db.initialize(store, now+120)
assert(outcome == "repaired" and notice == "position-reset")
assert(current.settings.y == 0.75 and repaired.settings.y == nil)
assert(repaired.settings.sound == false and db.address(repaired,"A","M") == "Main")
assert(store[backupKey] == snapshot)
local same, state, noWarning = db.initialize(store)
assert(same == repaired and state == "current" and noWarning == nil)

-- Block unsupported or non-serializable input, even if a position reset was possible.
local function fails(input, timestamp, expected)
    local slots = {FlowNavigatorDB=input, [backupKey]=snapshot}
    local result, reason = db.initialize(slots, timestamp)
    assert(not result and reason == expected)
    assert(slots.FlowNavigatorDB == input and slots[backupKey] == snapshot)
    assert(snapshot.createdAt == now and snapshot.data.main == "Example Mage")
end
fails({schema=3}, now, "unsupported-schema")
fails({guid="M", x=1}, now, "invalid-save")
fails({x=0/0,y=0}, now, "unknown-layout")
fails({x=1,y=math.huge}, now, "unknown-layout")
fails({x={}}, now, "unknown-layout")
fails({extra="unknown"}, now, "unknown-layout")
fails({auto=false}, nil, "invalid-timestamp")
fails({auto=false}, math.huge, "invalid-timestamp")
local corrupt = db.open(nil)
corrupt.settings.x = 0.3
corrupt.characters.A = {role="navigator", mainGUID="Missing"}
fails(corrupt, now, "invalid-save")
assert(corrupt.settings.x == 0.3 and corrupt.characters.A.mainGUID == "Missing")
assert(FlowNavigatorDB == nil and FlowNavigatorMigrationBackup == nil)
