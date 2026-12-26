local Session = ...
local api = {
    GetServerTime=function() return 1700000000 end,
    GetTimePreciseSec=function() return 42.125 end,
    random=function() return 12345 end,
}
local function issue(store, mode)
    local token, reason, generation = Session.issue(store,api,mode)
    assert(token and #token == 24 and token:match("^%x+$"),reason)
    assert(Session.current(store,generation))
    return token
end
local function fails(store, mode, reason)
    local old = store.FlowNavigatorSessionDB
    local token, actual = Session.issue(store,api,mode)
    assert(not token and actual == reason and store.FlowNavigatorSessionDB == old,actual)
end

local data, backup = {}, {}
local store = {FlowNavigatorDB=data,FlowNavigatorMigrationBackup=backup}
fails(store,"existing","invalid-counter")
fails(store,"restored","storage-unverified")
fails(store,"concurrent","storage-unverified")
local first = issue(store,"new")
local base = 12345*65536 + 12345
assert(next(store.FlowNavigatorSessionDB) == "generation" and
    next(store.FlowNavigatorSessionDB,"generation") == nil)
fails(store,"new","already-initialized")
local initial = store.FlowNavigatorSessionDB
local seen = {[first]=true}
for i=2,100 do
    local token = issue(store,"existing")
    assert(not seen[token] and store.FlowNavigatorSessionDB.generation == base+i)
    seen[token] = true
end
assert(not Session.current(store,base+1))
assert(store.FlowNavigatorDB == data and store.FlowNavigatorMigrationBackup == backup)
store.FlowNavigatorSessionDB = initial
fails(store,"existing","counter-changed")
store.FlowNavigatorSessionDB = nil
fails(store,"new","already-initialized")

for _,bad in ipairs({false,"1",{}, {generation=0},{generation=-1},{generation=1.5},
    {generation=0/0},{generation=math.huge},{generation=4294967296},{generation=1,token="old"}}) do
    fails({FlowNavigatorSessionDB=bad},"existing","invalid-counter")
end
local final = {FlowNavigatorSessionDB={generation=4294967294}}
issue(final,"existing")
fails(final,"existing","counter-exhausted")
for _,key in ipairs({"GetTimePreciseSec","GetServerTime","random"}) do
    local fn = api[key]
    api[key] = nil
    fails({},"new","session-source-unavailable")
    api[key] = function() error("private error") end
    fails({},"new","session-source-unavailable")
    for _,bad in ipairs({-1,0/0,math.huge,"0"}) do
        api[key] = function() return bad end
        fails({},"new",key == "random" and "invalid-random" or "invalid-clock")
    end
    api[key] = fn
end
api.GetTimePreciseSec = function() return 42.126 end
assert(issue({},"new") ~= first)
api.GetTimePreciseSec = function() return 42.125 end
api.GetServerTime = function() return 1700000001 end
assert(issue({},"new") ~= first)
api.GetServerTime = function() return 1700000000 end
api.random = function() return 12346 end
assert(issue({},"new") ~= first)
api.issecretvalue = function(value) return value == 1700000000 end
fails({},"new","invalid-clock")
api.issecretvalue = function(value) return value == 12346 end
fails({},"new","invalid-random")
api.issecretvalue = nil

-- Detect a nonadjacent repeat across account table replacements, even when
-- the caller incorrectly accepts the snapshot. Never advance on collision.
local restored = {FlowNavigatorSessionDB={generation=base+97}}
fails(restored,"restored","storage-unverified")
api.random = function() return 12345 end
fails(restored,"existing","repeated-session")
assert(restored.FlowNavigatorSessionDB.generation == base+97)
-- The 64-label cache is deliberately bounded. A host must still reject
-- known restores after eviction or a UI restart.
local evicted = {FlowNavigatorSessionDB={generation=base+1}}
fails(evicted,"restored","storage-unverified")
assert(seen[issue(evicted,"existing")])

-- Recreate the original offset attack. Draws 5 and 6 can no longer
-- cancel a generation increment, including across a 16-bit carry.
local repeatStore = {FlowNavigatorSessionDB={generation=65533}}
local previous = {}
for i=0,2 do
    local draws = 0
    api.random = function()
        draws = draws+1
        return draws == 5 and 12345-i or 12345
    end
    local token = issue(repeatStore,"existing")
    assert(not previous[token] and draws == 4)
    previous[token] = true
end
assert(Session.current(repeatStore,65536))
api.random = function() return 65535 end
local upper = {}
issue(upper,"new")
assert(upper.FlowNavigatorSessionDB.generation == 2147483648)

-- A competing write during allocation must not be overwritten.
local race = {}
api.random = function()
    race.FlowNavigatorSessionDB = {generation=8}
    return 0
end
local token, reason = Session.issue(race,api,"new")
assert(not token and reason == "counter-changed" and race.FlowNavigatorSessionDB.generation == 8)
assert(FlowNavigatorSessionDB == nil)
