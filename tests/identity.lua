-- Synthetic Forever event arguments and current schema 2 accounts only.
local DB, Identity = ...
local main, nav, alt = "Player-M", "Player-N", "Player-Alt"
local mName, nName = "Aster Vale-Example", "Lyra North-Example"
local secret = {}
local function client(id, name, peer, address)
    local c = {id=id, name=name, peer=peer, address=address, size=0,
        raid=false, connected=true, combat=false, db=DB.open(nil)}
    local api = {
        issecretvalue=function(x) return x == secret end,
        InCombatLockdown=function() return c.combat end,
        GetNumGroupMembers=function() return c.size end,
        IsInRaid=function() return c.raid end,
        UnitIsConnected=function(unit) return c.connected end,
        UnitGUID=function(unit)
            if unit == "player" then return c.id end
            if unit == "party1" then return c.peer end
            if unit == "target" then return c.target end
            if unit == c.address then
                if c.onLookup then return c.onLookup() end
                return c.peer
            end
        end,
        GetUnitName=function(unit, extended)
            if unit == "player" then return c.name end
            if extended and c.extended then return c.extended end
            return c.address
        end,
    }
    c.router = Identity.new(api,function() return c.db end)
    return c
end
local function denied(out, reason)
    assert(out.matched == false and out.reason == reason, tostring(out.reason).." expected "..reason)
    assert(not out.handle and not out.peer and not out.address and not out.target)
end
local m = client(main,mName,nav,nName)
local n = client(nav,nName,main,mName)
local function signal(sender, body, channel, prefix)
    return m.router:event("CHAT_MSG_ADDON",prefix or "FlowNav1",
        body or "READY Player-M AUTO",channel or "WHISPER",sender,
        mName,1,2,nav,3) -- Even a matching extra field is not sender proof.
end
local function invite(name,guid)
    return n.router:event("PARTY_INVITE_REQUEST",name,false,false,true,true,false,false,guid,true)
end
denied(signal(nName),"wrong-role")
denied(invite(mName,main),"wrong-role")
assert(DB.register(m.db,main,"main",nav,nName))
assert(DB.register(n.db,nav,"navigator",main,mName))
assert(DB.register(n.db,alt,"navigator",main,mName))

for _,code in ipairs({"AUTO","MANUAL","RELOAD","DEAD","COMBAT","REST"}) do
    denied(signal(nName,"READY Player-M "..code),"unverified-sender")
end
for _,body in ipairs({"READY Player-M","READY Player-M AUTO Player-N","READY  Player-M AUTO",
    "READY Player-M AUTO\n","READY Player-M FAKE",string.rep("x",221),secret}) do
    denied(signal(nName,body),body == secret and "unavailable" or "invalid-signal")
end
denied(signal(nName,"READY Player-Alt AUTO"),"wrong-target")
denied(signal(nName,nil,"PARTY"),"wrong-route")
denied(signal(nName,nil,nil,"FlowNav2"),"wrong-route")
denied(signal(secret),"unavailable")
denied(signal("Lyra North"),"unknown")
denied(signal("Lyra North-Other"),"unknown")
assert(DB.register(m.db,"Player-Other","main",alt,nName))
denied(signal(nName),"unverified-sender")
assert(DB.register(m.db,main,"main",alt,nName))
denied(signal(nName),"ambiguous")
assert(DB.remove(m.db,main,alt))
denied(m.router:event("BN_CHAT_MSG_ADDON"),"unsupported-event")
assert(DB.address(m.db,main,nav) == nName and not m.router.active)

assert(invite(mName,main).matched)
-- The original event cannot survive an interruption in the ownership
-- callback, even when both characters have registered the same main.
local navigatorStore = n.router.current
for _,change in ipairs({
    function() n.combat=true end,
    function() n.size=2 end,
    function() n.id=alt end,
    function() n.router:event("LOCAL_REVOCATION") end,
}) do
    n.router.current = function()
        change()
        return n.db
    end
    denied(invite(mName,main),"interrupted")
    n.router.current,n.combat,n.size,n.id = navigatorStore,false,0,nav
    assert(invite(mName,main).matched)
end
denied(invite(mName,alt),"wrong-peer")
denied(invite(mName,nil),"missing-identity")
denied(invite("Aster Vale",main),"refresh-required")
denied(invite(mName,secret),"unavailable")
denied(n.router:event("PARTY_INVITE_REQUEST",mName,main),"missing-identity")
n.id = "Player-New"
denied(invite(mName,main),"wrong-role")
n.id, n.combat = nav, true
denied(invite(mName,main),"unavailable")
n.combat = false
m.size, n.size = 2, 2
denied(signal(nName),"unavailable")
denied(invite(mName,main),"unavailable")

local function bind(c)
    local result = c.router:bind(c.peer)
    assert(result.matched and result.handle, result.reason)
    return result.handle
end
denied(m.router:bind(alt),"wrong-peer")
local left, right = bind(m), bind(n)
for _,op in ipairs({"travel","setMode","requestState","sendArrival"}) do
    assert(m.router:check(left,op).matched)
    denied(n.router:check(right,op),"wrong-role")
end
assert(n.router:check(right,"sendState").matched)
denied(m.router:check(left,"sendState"),"wrong-role")
for _,op in ipairs({"mode","getState","arrival"}) do
    assert(n.router:check(right,op,"PARTY",mName).matched)
    denied(m.router:check(left,op,"PARTY",nName),"wrong-role")
end
denied(n.router:check(right,"state","PARTY",mName),"wrong-role")
denied(m.router:check(left,"logout"),"unknown-operation")
denied(m.router:check(right,"travel"),"stale-route")
for _,sender in ipairs({mName,"Lyra North","Lyra North-Other",secret}) do
    denied(m.router:check(left,"state","PARTY",sender),"wrong-sender")
end
denied(m.router:check(left,"state","WHISPER",nName),"wrong-sender")
for _,lookup in ipairs({function() return alt end,function() return secret end,
        function() error("unavailable") end}) do
    m.onLookup = lookup
    denied(m.router:check(left,"state","PARTY",nName),"wrong-sender")
end
m.onLookup = nil
assert(m.router:check(left,"state","PARTY",nName).matched)

-- A lookup can resolve the original sender while the duo changes.
for key,value in pairs({peer=alt, id=alt, address="Other", name="New",
        connected=false, combat=true, raid=true, size=0}) do
    left = bind(m)
    local old = m[key]
    m.onLookup = function()
        m[key] = value
        return nav
    end
    local result = m.router:check(left,"state","PARTY",nName)
    m[key], m.onLookup = old, nil
    assert(not result.matched and not result.peer,key)
    denied(m.router:check(left,"travel"),"stale-route")
end

-- A callback can interrupt a bind before it has published a handle.
local current = m.router.current
left = bind(m)
m.onLookup = function()
    m.router:event("GROUP_ROSTER_UPDATE")
    return nav
end
denied(m.router:check(left,"state","PARTY",nName),"interrupted")
m.onLookup = nil
denied(m.router:check(left,"travel"),"stale-route")
for _,event in ipairs({"GROUP_ROSTER_UPDATE","LOCAL_REVOCATION","PLAYER_LEAVING_WORLD"}) do
    m.router.current = function()
        m.router:event(event)
        return m.db
    end
    denied(m.router:bind(nav),"interrupted")
    assert(not m.router.active)
end
m.router.current = function()
    m.peer = alt
    return m.db
end
denied(m.router:bind(nav),"duo-changed")
m.peer = nav
local nested
m.router.current = function()
    m.router.current = current
    nested = bind(m)
    return m.db
end
denied(m.router:bind(nav),"interrupted")
assert(m.router:check(nested,"travel").matched)
m.router.current = function()
    m.size = 0
    return m.db
end
denied(m.router:check(nested,"travel"),"party-size")
m.size, m.router.current = 2, current
denied(m.router:check(nested,"travel"),"stale-route")

-- Solo observations must retire old routes even if no roster event arrived.
left = bind(m)
denied(signal(nName),"unavailable")
assert(m.router:check(left,"travel").matched)
for _,size in ipairs({0,1,3}) do
    left = bind(m)
    m.size = size
    denied(signal(nName),size == 0 and "unverified-sender" or "unavailable")
    m.size = 2
    denied(m.router:check(left,"travel"),"stale-route")
end
n.size = 0
assert(invite(mName,main).matched)
n.size = 2
denied(n.router:check(right,"sendState"),"stale-route")
right = bind(n)

-- Ignore only a demonstrably unrelated unit while the route is still valid.
left = bind(m)
m.target = alt
denied(m.router:event("UNIT_CONNECTION","target",false),"unrelated-unit")
assert(m.router:check(left,"travel").matched)
for _,unit in ipairs({"player","party1","unknown","",secret}) do
    left = bind(m)
    denied(m.router:event("UNIT_CONNECTION",unit,true),"interrupted")
    denied(m.router:check(left,"travel"),"stale-route")
end
for _,guid in ipairs({main,nav,secret,false,"","bad guid",string.rep("x",65)}) do
    left = bind(m)
    m.target = guid
    denied(m.router:event("UNIT_CONNECTION","target",false),"interrupted")
    denied(m.router:check(left,"travel"),"stale-route")
end
left = bind(m)
m.peer, m.target = alt, "Player-Other"
denied(m.router:event("UNIT_CONNECTION","target",false),"interrupted")
m.peer = nav
denied(m.router:check(left,"travel"),"stale-route")
left = bind(m)
assert(DB.remove(m.db,main,nav))
assert(DB.register(m.db,main,"main",nav,nName))
denied(m.router:event("UNIT_CONNECTION","target",false),"interrupted")
denied(m.router:check(left,"travel"),"stale-route")

-- A transient interruption permanently retires the old handle.
for _,event in ipairs({"GROUP_ROSTER_UPDATE","UNIT_CONNECTION","PLAYER_REGEN_DISABLED",
        "PLAYER_LEAVING_WORLD","PLAYER_ENTERING_WORLD","LOCAL_REVOCATION"}) do
    left = bind(m)
    denied(m.router:event(event),"interrupted")
    denied(m.router:check(left,"travel"),"stale-route")
end
for key,value in pairs({size=3,raid=true,combat=true,connected=false,id="Player-Changed",
        peer=alt,address="Lyra East-Example",extended="Lyra North-Other",name="player",db=false}) do
    left = bind(m)
    local previous = m[key]
    m[key] = value
    assert(not m.router:check(left,"travel").matched,key)
    m[key] = previous
    denied(m.router:check(left,"travel"),"stale-route")
end
-- A new store or a new binding cannot inherit a prior handle.
left = bind(m)
local replacement = DB.open(nil)
assert(DB.register(replacement,main,"main",nav,nName))
m.db = replacement
denied(m.router:check(left,"travel"),"link-changed")
left = bind(m)
local latest = bind(m)
denied(m.router:check(left,"travel"),"stale-route")
assert(m.router:check(latest,"travel").matched)
m.db.schema = 999
denied(m.router:check(latest,"travel"),"storage")
assert(m.db.schema == 999)
m.db.schema = 2
m.db.settings = nil
denied(m.router:bind(nav),"storage")
assert(m.db.settings == nil)
m.db = DB.open(nil)
assert(DB.register(m.db,main,"main",nav,nName))
m.peer = alt
denied(m.router:bind(alt),"unregistered")
m.peer = nav
m.address = "Lyra East-Example"
denied(m.router:bind(nav),"refresh-required")
assert(DB.address(m.db,main,nav) == nName)
m.address = nName
left = bind(m)
m.onLookup = function()
    assert(DB.remove(m.db,main,nav))
    assert(DB.register(m.db,main,"main",nav,nName))
    return nav
end
denied(m.router:check(left,"state","PARTY",nName),"link-changed")
m.onLookup = nil
denied(m.router:check(left,"travel"),"stale-route")
local other = client(alt,"Vela",main,mName)
other.db, other.size = n.db, 2
local sibling = bind(other)
local changed = "Aster Dawn-Example"
assert(DB.refresh(n.db,nav,main,mName,changed))
denied(n.router:check(right,"sendState"),"refresh-required")
denied(other.router:check(sibling,"sendState"),"refresh-required")
n.address, other.address = changed, changed
right, sibling = bind(n), bind(other)
assert(DB.refresh(n.db,nav,main,changed,mName))
assert(DB.refresh(n.db,nav,main,mName,changed))
denied(n.router:check(right,"sendState"),"link-changed")
denied(other.router:check(sibling,"sendState"),"link-changed")
right, sibling = bind(n), bind(other)
assert(DB.remove(n.db,nav,main))
denied(n.router:check(right,"sendState"),"unregistered")
assert(other.router:check(sibling,"sendState").matched)
assert(DB.address(m.db,main,nav) == nName)
