-- Isolated identity decisions. No frames, sends, invitations or saved writes.
local Database, Adapter = ...
local Identity = {}
Identity.__index = Identity

-- current() returns the active, owned schema 2 store or nil when unavailable.
function Identity.new(api, current)
    return setmetatable({api=api, current=current, generation=0}, Identity)
end

local function deny(reason)
    return {matched=false, reason=reason}
end

local function read(api, value)
    if api.issecretvalue and api.issecretvalue(value) then error("restricted") end
    return value
end

local function store(self)
    local db = self.current()
    if type(db) ~= "table" or db.schema ~= Database.schema then return end
    local _, status = Database.open(db)
    if status == "current" then return db end
end

local function soloCharacter(api, size)
    if size ~= 0 or read(api,api.IsInRaid()) ~= false
        or read(api,api.UnitIsConnected("player")) ~= true
        or read(api,api.InCombatLockdown()) ~= false then return end
    local id = read(api,api.UnitGUID("player"))
    if type(id) == "string" and #id <= 64 and id:match("^[%w_%-]+$") then return id end
end

local function solo(self)
    local api = self.api
    local size = read(api,api.GetNumGroupMembers())
    -- Retire even an in-progress bind if we missed the roster event.
    if size ~= 2 then self:invalidate() end
    return soloCharacter(api,size)
end

local reasons = {AUTO=true, MANUAL=true, RELOAD=true, REST=true, DEAD=true, COMBAT=true}

-- Classify the existing READY envelope for diagnostics only. Even a unique
-- address is not proof of who sent a whisper. Never return an invite target.
local function ready(self, prefix, body, channel, sender)
    local api = self.api
    if read(api,prefix) ~= "FlowNav1" or read(api,channel) ~= "WHISPER" then
        return deny("wrong-route")
    end
    if type(read(api,body)) ~= "string" or #body > 220 or type(read(api,sender)) ~= "string" then
        return deny("invalid-signal")
    end
    local target, code = body:match("^READY ([%w_%-]+) (%u+)$")
    if not reasons[code] then return deny("invalid-signal") end
    local id = solo(self)
    if not id then return deny("unavailable") end
    if target ~= id then return deny("wrong-target") end
    local db = store(self)
    if not db then return deny("storage") end
    if Database.identity(db,id) ~= "main" then return deny("wrong-role") end
    local peer, reason = Database.candidate(db,id,sender)
    if not peer then return deny(reason) end
    return deny("unverified-sender")
end

-- Consume PARTY_INVITE_REQUEST directly. The eighth argument belongs to
-- the game event, never to an addon packet. Match both GUID and address.
local function invitation(self, name, _, _, _, _, _, _, guid)
    local api = self.api
    if type(read(api,name)) ~= "string" or type(read(api,guid)) ~= "string"
        or guid == "" then return deny("missing-identity") end
    local id = solo(self)
    if not id then return deny("unavailable") end
    -- The ownership callback can interrupt this event. Recheck without
    -- invalidating a newer route or accepting a different registered alt.
    local generation = self.generation
    local db = store(self)
    if generation ~= self.generation then return deny("interrupted") end
    if not db then return deny("storage") end
    local latest = soloCharacter(api,read(api,api.GetNumGroupMembers()))
    if generation ~= self.generation or latest ~= id then return deny("interrupted") end
    local role, main, address = Database.identity(db,id)
    if role ~= "navigator" then return deny("wrong-role") end
    if guid ~= main then return deny("wrong-peer") end
    if name ~= address then return deny("refresh-required") end
    return {matched=true, reason="registered-inviter", peer=main}
end

-- A route lives only for the current duo. The host invalidates it on any
-- interruption, even if the same characters immediately regroup.
function Identity:invalidate()
    self.generation = self.generation + 1
    self.active = nil
end

local function sameDuo(a, b)
    return a.id == b.id and a.peer == b.peer and a.name == b.name and a.address == b.address
end

-- Sender resolution and the ownership callback can both change the roster.
-- Re-read it before examining link revisions or publishing a new handle.
local function link(self, duo, generation)
    local db = store(self)
    if generation ~= self.generation then return nil, "interrupted" end
    if not db then return nil, "storage" end
    local latest, reason = Adapter.readDuo(self.api)
    if generation ~= self.generation then return nil, "interrupted" end
    if not latest then return nil, reason or "unavailable" end
    if not sameDuo(duo,latest) then return nil, "duo-changed" end
    for _, row in ipairs(Database.links(db,duo.id)) do
        if row.peer == duo.peer then
            if row.name ~= duo.address then return nil, "refresh-required" end
            return {db=db, id=duo.id, name=duo.name, peer=row.peer, address=row.name,
                role=Database.identity(db,duo.id), revision=row.revision, shared=row.shared}
        end
    end
    return nil, "unregistered"
end

local function bind(self, expected)
    local generation = self.generation
    local duo, reason = Adapter.readDuo(self.api)
    if not duo then return deny(reason or "unavailable") end
    if read(self.api,expected) ~= duo.peer then return deny("wrong-peer") end
    local route, failure = link(self,duo,generation)
    if not route then return deny(failure) end
    route.handle = {}
    self.active = route
    return {matched=true, reason="registered-duo", handle=route.handle, role=route.role}
end

function Identity:bind(expected)
    self:invalidate()
    local ok, result = pcall(bind,self,expected)
    if ok then return result end
    return deny("unavailable")
end

-- The host selects an operation after parsing. Inbound evidence comes
-- from the event, never from a name or GUID supplied in the message body.
local localRole = {travel="main", setMode="main", requestState="main",
    sendState="navigator", sendArrival="main"}
local incomingRole = {state="main", mode="navigator", getState="navigator", arrival="navigator"}

local function fromPeer(api, duo, channel, sender)
    return read(api,channel) == "PARTY" and read(api,sender) == duo.address
        and read(api,api.UnitGUID(sender)) == duo.peer
end

local function validate(self, active, generation)
    local now, failure = link(self,active,generation)
    if not now then return nil, failure end
    if self.active ~= active or now.db ~= active.db or now.role ~= active.role
        or now.revision ~= active.revision or now.shared ~= active.shared then
        return nil, "link-changed"
    end
    return now
end

-- Observers must never invalidate a travel handle on a failed read.
function Identity:matchesMain(handle)
    local active = self.active
    return active and active.handle == handle and active.role == "main"
        and validate(self,active,self.generation) ~= nil
end

local function check(self, active, operation, channel, sender)
    local generation = self.generation
    local api = self.api
    local duo, reason = Adapter.readDuo(api)
    if not duo then return nil, reason or "unavailable" end
    if not sameDuo(active,duo) then return nil, "duo-changed" end
    local inbound = incomingRole[operation]
    local role = inbound or localRole[operation]
    local readable, senderOK = true, true
    if inbound then readable, senderOK = pcall(fromPeer,api,duo,channel,sender) end
    local now, failure = validate(self,active,generation)
    if not now then return nil, failure end
    if not role then return deny("unknown-operation") end
    if role ~= active.role then return deny("wrong-role") end
    if not readable or not senderOK then return deny("wrong-sender") end
    return {matched=true, reason="registered-peer", peer=now.peer}
end

function Identity:check(handle, operation, channel, sender)
    local active = self.active
    if not active or active.handle ~= handle then return deny("stale-route") end
    local ok, result, reason = pcall(check,self,active,operation,channel,sender)
    if ok and result then return result end
    if self.active == active then self:invalidate() end
    return deny(ok and reason or "unavailable")
end

local interrupts = {GROUP_ROSTER_UPDATE=true, UNIT_CONNECTION=true, PLAYER_REGEN_DISABLED=true,
    PLAYER_LEAVING_WORLD=true, PLAYER_ENTERING_WORLD=true, LOCAL_REVOCATION=true}

local function unrelatedConnection(self, unit)
    local active, generation = self.active, self.generation
    return active and Adapter.unrelatedUnit(self.api,active,unit)
        and validate(self,active,generation) ~= nil
end

function Identity:event(event, ...)
    if interrupts[event] then
        if event == "UNIT_CONNECTION" then
            local generation = self.generation
            local ok, unrelated = pcall(unrelatedConnection,self,...)
            if generation ~= self.generation then return deny("interrupted") end
            if ok and unrelated then return deny("unrelated-unit") end
        end
        self:invalidate()
        return deny("interrupted")
    end
    local handler = event == "CHAT_MSG_ADDON" and ready
        or event == "PARTY_INVITE_REQUEST" and invitation
    if not handler then return deny("unsupported-event") end
    local ok, result = pcall(handler,self,...)
    if ok then return result end
    return deny("unavailable")
end

return Identity
