-- One synthetic client per Lua runtime. Delivery is controlled by the test.
local Database, Adapter, isMain = ...
local c = {
    id=isMain and "Player-M" or "Player-N", peer=isMain and "Player-N" or "Player-M",
    name=isMain and "Test Mage-Realm" or "Test Traveler-Realm",
    address=isMain and "Test Traveler-Realm" or "Test Mage-Realm",
    store={}, time=0, online=true, combat=false, raid=false, size=2,
    prefixCode=0, sendCode=0, registered=true, sends=0,
}
local chat = {}
function chat.RegisterAddonMessagePrefix(prefix)
    assert(prefix == "FlowNav2")
    return c.prefixCode
end
function chat.IsAddonMessagePrefixRegistered(prefix)
    return prefix == "FlowNav2" and c.registered
end
function chat.SendAddonMessage(prefix,body,channel,target)
    assert(prefix=="FlowNav2" and channel=="PARTY" and #body<=220 and target==nil)
    c.sends = c.sends+1
    if c.throwSend then error("private error") end
    if c.sendCode == 0 then c.outbox = body end
    return c.sendCode
end
c.api = {
    C_ChatInfo=chat,
    GetTime=function() return c.time end,
    GetTimePreciseSec=function() return 4321.125 end,
    GetServerTime=function() return 1700000000 end,
    random=function() return isMain and 113 or 271 end,
    issecretvalue=function(value) return value == "restricted" end,
    InCombatLockdown=function() return c.combat end,
    IsInRaid=function() return c.raid end,
    GetNumGroupMembers=function() return c.size end,
    UnitIsConnected=function(unit) return unit == "player" or c.online end,
    GetUnitName=function(unit, extended)
        if unit=="player" then return c.name end
        if unit=="party1" then return extended and c.extended or c.address end
    end,
    UnitGUID=function(unit)
        if unit=="player" then return c.id end
        if unit=="party1" then return c.peer end
        if unit=="target" then return c.target end
        if c.lookupError then error("private error") end
        if unit==c.address then
            if c.detachOnLookup then c.store.FlowNavigatorDB = nil end
            if c.missing then return nil end
            return c.lookup or c.peer
        end
    end,
}
c.db = assert(Database.initialize(c.store))
function c.mount()
    c.renders = 0
    c.ui = c.uiModule.new(c.adapter,function(view)
        c.renders, c.screen = c.renders+1, view
    end)
    function c.command(text) return c.ui:command(text) end
    function c.poll() c.ui:tick() end
    function c.forward(...) return c.ui:event(...) end
    function c.seed(peer,name) assert(Database.register(c.db,c.id,"main",peer,name)) end
    function c.seedAlt(id) assert(Database.register(c.db,id,"navigator",c.peer,c.link())) end
    function c.replaceLink()
        local role = Database.identity(c.db,c.id)
        assert(Database.remove(c.db,c.id,c.peer))
        assert(Database.register(c.db,c.id,role,c.peer,c.address))
    end
    function c.key(key) return c.ui:key(key) end
    function c.scroll(delta) c.ui:scroll(delta) end
end
function c.login(state)
    c.adapter = Adapter.new(c.api,c.store,c.db,state)
    return c.event("PLAYER_LOGIN")
end
function c.event(...) return c.adapter:event(...) end
function c.receive(body,sender,channel,prefix)
    return c.event("CHAT_MSG_ADDON",prefix or "FlowNav2",body,channel or "PARTY",sender or c.address)
end
function c.preview(op) return c.adapter:preview(op) end
function c.decide(h,yes) return c.adapter:decide(h,yes) end
function c.cancel(h) return c.adapter:cancel(h) end
function c.tick() return c.adapter:tick() end
function c.status() return c.adapter:status() end
function c.detach(replace)
    c.store.FlowNavigatorDB = replace and Database.open(nil) or nil
end
-- Simulate a host timer polling the endpoint, even during network silence.
function c.advance(seconds)
    local out
    for i=1,seconds do
        c.time = c.time+1
        out = c.tick()
        if out.code ~= "pending" then return out end
    end
    return out
end
function c.replace()
    local old = c.adapter
    assert(c.login("existing").code == "ready")
    return old:tick()
end
function c.link() return Database.address(c.db,c.id,c.peer) end
function c.activeLink()
    if c.store.FlowNavigatorDB then return Database.address(c.store.FlowNavigatorDB,c.id,c.peer) end
end
function c.remove()
    c.event("LOCAL_REVOCATION")
    assert(Database.remove(c.db,c.id,c.peer))
end
function c.pop()
    local body = assert(c.outbox,"missing packet")
    c.outbox = nil
    return body
end
return c
