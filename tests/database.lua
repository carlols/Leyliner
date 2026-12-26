local db = ...
local function rejected(reason, result, actual)
    assert(result == nil and actual == reason, "Expected rejection: " .. reason)
end

local now = 1700000000
local fresh, result = db.open(nil)
assert(result == "new" and fresh.schema == 2)
assert(fresh.settings.auto==false and not fresh.settings.sound and not fresh.settings.x)
assert(not next(fresh.characters) and not next(fresh.mainAddresses))
assert(db.open({}, nil, now).settings.auto==false)

-- A legacy pair describes an entire account. Never derive a character role from it.
local old = {auto=false, sound=true, x=0.412345, y=0.625, main="Example Mage", guid="Main-A"}
local migrated, status, snapshot = db.open(old, nil, now)
assert(status == "migrated" and migrated ~= old)
assert(migrated.settings.auto == false and migrated.settings.sound == true)
assert(migrated.settings.x == old.x and migrated.settings.y == old.y)
assert(migrated.legacyPair.name == old.main and migrated.legacyPair.guid == old.guid)
assert(not next(migrated.characters) and not next(migrated.mainAddresses))
assert(not db.address(migrated, "Alt-A", old.guid))
local again, current = db.open(migrated)
assert(again == migrated and current == "current")
assert(db.open({auto=false, sound=false, x=0, y=1}, nil, now).settings.auto == false)
-- Simulate abandoning a migration and retrying against the untouched backup.
migrated.settings.x = 0.9
migrated.legacyPair.name = "Changed"
assert(old.schema == nil and old.x == 0.412345 and old.main == "Example Mage")
assert(db.open(old, nil, now).settings.x == old.x)
assert(snapshot.data ~= old and snapshot.data.x == old.x and snapshot.data.main == old.main)
assert(snapshot.data.auto == false and snapshot.data.sound == true)

local future = {schema=3, settings={auto=false}, futureField="keep"}
rejected("unsupported-schema", db.open(future))
assert(future.schema == 3 and future.futureField == "keep" and future.settings.auto == false)
rejected("unknown-layout", db.open({characters={}}))
for _,bad in ipairs({
    false, 1, "invalid", {auto=0}, {sound="false"}, {guid="Main-A"},
    {main="Example Mage"}, {main="",guid="Main-A"}, {main="Name",guid="bad id"},
    {schema=2}, {schema=2, settings={auto=true,sound=false}, characters={}, mainAddresses=false},
}) do
    rejected("invalid-save", db.open(bad))
end

-- A saved main with zero links should behave exactly like a revoked last link.
local empty = db.open(nil)
empty.characters.M = {role="main", navigators={}}
local cleaned, cleanup = db.open(empty)
assert(cleanup == "repaired" and empty.characters.M and not cleaned.characters.M)
assert(db.register(cleaned, "M", "navigator", "Other", "New Main"))
assert(db.open(cleaned) == cleaned)
for _,bad in ipairs({
    {role="other"}, {role="main"}, {role="main",navigators={A={name="Self"}}},
    {role="navigator",mainGUID="Missing"}, {role="main",navigators={B={name=false}}},
}) do
    local corrupt = db.open(nil)
    corrupt.characters.A = bad
    rejected("invalid-save", db.open(corrupt))
    assert(corrupt.characters.A == bad)
end

-- Same name under a new GUID has no rights. Refresh only an existing pair.
local mains = db.open(nil)
for i=1,10 do
    assert(db.register(mains,"M","main","Alt-"..i,"Traveler "..i))
end
assert(db.register(mains,"M","main","Alt-1","Traveler 1"))
assert(db.address(mains,"M","Alt-10") == "Traveler 10")
assert(not db.address(mains,"N","Alt-1"))
assert(db.register(mains,"N","main","Alt-1","Traveler 1"))
rejected("unknown", db.candidate(mains,"M","Traveler 1-Realm"))
rejected("unknown", db.candidate(mains,"Unknown","Traveler 1"))
local unique, reason = db.candidate(mains,"M","Traveler 1")
assert(unique == "Alt-1" and reason == "unique")
assert(db.register(mains,"M","main","Alt-Extra","Traveler 1"))
rejected("ambiguous", db.candidate(mains,"M","Traveler 1"))
assert(db.candidate(mains,"N","Traveler 1") == "Alt-1")
assert(db.address(mains,"M","Alt-Extra") == "Traveler 1")
rejected("unregistered", db.refresh(mains,"M","Replacement","Traveler 1","Traveler 1"))
assert(not db.address(mains,"M","Replacement"))
rejected("refresh-required", db.register(mains,"M","main","Alt-1","New Name"))
assert(db.refresh(mains,"M","Alt-1","Traveler 1","New Name"))
assert(db.candidate(mains,"M","Traveler 1") == "Alt-Extra")
assert(db.candidate(mains,"M","New Name") == "Alt-1")
rejected("stale-address", db.refresh(mains,"M","Alt-1","Traveler 1","Stale"))
assert(db.address(mains,"M","Alt-1") == "New Name")
assert(db.address(mains,"N","Alt-1") == "Traveler 1")
assert(db.remove(mains,"M","Alt-1"))
assert(not db.address(mains,"M","Alt-1") and db.address(mains,"M","Alt-2"))
assert(db.remove(mains,"N","Alt-1") and not mains.characters.N)
assert(db.open(mains) == mains)

-- Navigator account. Shared routing information never enrolls an alt.
local alts = db.open(old, nil, now)
assert(db.register(alts,"A","navigator","M","First Main"))
assert(db.register(alts,"B","navigator","M","First Main"))
assert(db.register(alts,"C","navigator","N","Second Main"))
rejected("unpair-first", db.register(alts,"A","navigator","N","Second Main"))
rejected("role-conflict", db.register(alts,"A","main","B","Peer"))
rejected("invalid-pair", db.register(alts,"X","main","X","Self"))
rejected("unregistered", db.refresh(alts,"C","M","First Main","Wrong"))
rejected("refresh-on-registered-navigator", db.register(alts,"D","navigator","M","Renamed Main"))
rejected("refresh-required", db.register(alts,"A","navigator","M","Renamed Main"))
assert(not alts.characters.D and db.address(alts,"B","M") == "First Main")
assert(db.refresh(alts,"A","M","First Main","Renamed Main"))
assert(db.address(alts,"B","M") == "Renamed Main")
assert(db.address(alts,"C","N") == "Second Main")
assert(not db.address(alts,"D","M") and not db.address(alts,"A","N"))
assert(db.register(alts,"D","navigator","M","Renamed Main"))
assert(db.remove(alts,"D","M"))
assert(db.open(alts) == alts)
assert(db.remove(alts,"A","M") and alts.mainAddresses.M)
assert(db.remove(alts,"B","M") and not alts.mainAddresses.M)
assert(alts.mainAddresses.N and db.open(alts) == alts)
assert(not next(fresh.characters) and FlowNavigatorDB == nil)

-- Model PR #5's two independent stores. Simulate a lost ACK, followed by
-- another explicitly approved attempt. No protocol messages are sent here.
local left, right = db.open(nil), db.open(old, nil, now)
assert(db.canRegister(left,"M","main","A","Traveler"))
assert(db.canRegister(right,"A","navigator","M","First Main"))
assert(db.identity(left,"M") == "unregistered")
assert(db.identity(right,"A") == "unregistered" and not next(right.mainAddresses))
assert(db.register(right,"A","navigator","M","First Main"))
assert(not db.address(left,"M","A"))
assert(db.register(right,"A","navigator","M","First Main"))
assert(db.register(left,"M","main","A","Traveler"))
assert(db.identity(left,"M") == "main")
local role, mainID, destination = db.identity(right,"A")
assert(role == "navigator" and mainID == "M" and destination == "First Main")
assert(db.canRegister(right,"B","navigator","M","First Main"))
assert(db.refresh(right,"A","M","First Main","Renamed Main"))
rejected("refresh-on-registered-navigator", db.register(right,"B","navigator","M","First Main"))
assert(db.identity(right,"B") == "unregistered")
assert(select(3,db.identity(right,"A")) == "Renamed Main")
assert(db.remove(left,"M","A") and db.remove(right,"A","M"))
assert(db.identity(left,"M") == "unregistered" and db.identity(right,"A") == "unregistered")
rejected("unregistered", db.refresh(right,"A","M","Renamed Main","Old Name"))
