-- No frames, globals or live SavedVariables. All host calls are injected.
local Protocol, Session, Database = ...
local Adapter = {}
Adapter.__index = Adapter
local prefix = "FlowNav2"

local function result(code, reason)
    return {code=code, reason=reason, transport="none", localSaved=false,
        uncertain=code == "completion-uncertain"}
end

local function read(api, value)
    if api.issecretvalue and api.issecretvalue(value) then error("restricted") end
    return value
end

local function name(api, unit, extended)
    local value = read(api,api.GetUnitName(unit,extended))
    if type(value) ~= "string" or not value:find("%S") or value:find("%c") then return end
    return value
end

-- Reject names which might be interpreted as unit tokens by UnitGUID.
local function ambiguous(value)
    local base = value:lower():match("^[^-]+")
    if not base then return true end
    -- Unit tokens can chain pet and target suffixes in either order.
    while true do
        if base:match("target$") then base = base:sub(1,-7)
        elseif base:match("pet$") then base = base:sub(1,-4)
        else break end
    end
    for _,root in ipairs({"player","target","focus","mouseover","pet","vehicle",
        "party","partypet","raid","raidpet","arena","arenapet","boss","nameplate","npc"}) do
        if base:match("^"..root.."%d*$") then return true end
    end
    return base == ""
end

-- Match the protocol's wire token requirements before reporting eligibility.
local function validGUID(value)
    return type(value) == "string" and #value <= 64 and value:match("^[%w_%-]+$")
end

local function roster(api)
    if read(api,api.InCombatLockdown()) ~= false then return nil, "combat" end
    if read(api,api.GetNumGroupMembers()) ~= 2 or read(api,api.IsInRaid()) ~= false then
        return nil, "party-size"
    end
    if read(api,api.UnitIsConnected("player")) ~= true
        or read(api,api.UnitIsConnected("party1")) ~= true then return nil, "offline" end
    local id = read(api,api.UnitGUID("player"))
    local peer = read(api,api.UnitGUID("party1"))
    local own, other = name(api,"player",false), name(api,"party1",false)
    local ownFull, otherFull = name(api,"player",true), name(api,"party1",true)
    if not validGUID(id) or not validGUID(peer) or id == peer or not own or not other
        or own == other or ownFull ~= own or otherFull ~= other
        or ambiguous(own) or ambiguous(other) then return end
    return {id=id,peer=peer,name=own,address=other,
        size=2,raid=false,online=true,combat=false}
end

-- Also used under pcall by the isolated identity router. No session or
-- prefix registration is needed to read the current roster.
Adapter.readDuo = roster

local function elapsed(api)
    local now = read(api,api.GetTime())
    if type(now) == "number" and now >= 0 and now < math.huge then return now end
end

function Adapter.new(api, store, db, state)
    return setmetatable({api=api,store=store,db=db,state=state,epoch={}},Adapter)
end

local function register(api)
    local chat = api.C_ChatInfo
    local code = read(api,chat.RegisterAddonMessagePrefix(prefix))
    return (code == 0 or code == 1) and read(api,chat.IsAddonMessagePrefixRegistered(prefix)) == true
end

local function bound(self)
    return type(self.store) == "table" and type(self.db) == "table"
        and rawequal(self.store.FlowNavigatorDB,self.db)
end

local function interrupted(self, reason)
    local protocol = self.protocol
    protocol:invalidate(reason)
    local notice = protocol:takeInterruption()
    if not notice then return result("ignored",reason) end
    local out = result(notice.uncertain and "completion-uncertain" or "registration-interrupted",reason)
    out.interruption = notice
    return out
end

local function disable(self, reason)
    local out = interrupted(self,reason)
    if out.code == "ignored" then
        out.code = reason == "database-changed" and "database-unavailable" or "session-unavailable"
    end
    self.protocol, self.duo, self.disabled = nil, nil, reason
    return out
end

local function checkStore(self)
    if not bound(self) then return disable(self,"database-changed") end
    if not Session.current(self.store,self.generation) then return disable(self,"counter-changed") end
end

local function before(self)
    if not self.protocol then return result("not-ready",self.disabled) end
    if self.away then return result("not-ready","leaving-world") end
    local ok, now = pcall(elapsed,self.api)
    if not ok or not now or now < self.now then return disable(self,"invalid-clock") end
    self.now = now
    local valid, duo, blocked = pcall(roster,self.api)
    self.duo = valid and duo or nil
    self.blocked = valid and blocked or "identity-unavailable"
    return checkStore(self)
end

local function prefixReady(api)
    return read(api,api.C_ChatInfo.IsAddonMessagePrefixRegistered(prefix)) == true
end

-- A solo character can open settings even when registration is unavailable.
local function character(api)
    local id = read(api,api.UnitGUID("player"))
    if validGUID(id) then return id, name(api,"player",false) end
end

function Adapter:status()
    -- A readiness poll can be the only observation of a transient duo change.
    local out = self:tick()
    if out.code == "pending" or out.code == "ignored" then
        local ok, registered = pcall(prefixReady,self.api)
        if ok and registered then
            local stage, remaining = out.reason, out.remaining
            out = result("ready")
            if remaining then
                out.stage, out.remaining = stage, remaining
                -- tick uses this exact clock sample, including shortened incoming offers.
                out.deadline = self.now+remaining
            end
            if self.duo then
                out.id, out.name = self.duo.id, self.duo.name
                out.peer, out.address = self.duo.peer, self.duo.address
            else
                local known, id, address = pcall(character,self.api)
                if known and id and address then out.id, out.name = id, address end
                out.blocked = self.blocked
            end
        else
            out = interrupted(self,"prefix-unavailable")
            if out.code == "ignored" then out.code = "transport-failed" end
        end
    end
    out.initialized = self.protocol ~= nil
    out.available = out.code == "ready"
    out.eligible = out.available and self.duo ~= nil
    return out
end

-- Once a conflict is observed, restoring the old value cannot establish
-- ownership again. Require the host to reopen storage with a fresh adapter.
local function checkOffline(self)
    if self.offline == nil then return end
    if not bound(self) then
        self.disabled = "database-changed"
    elseif Session.unclaimed(self.store,self.state) ~= self.offline then
        self.disabled = "counter-changed"
    end
    if self.disabled then self.offline = nil end
end

local function login(self)
    checkOffline(self)
    if self.disabled then return result("not-ready",self.disabled) end
    if self.protocol then
        local out = self:status()
        if out.available then return result("ignored","already-ready") end
        return out
    end
    if not bound(self) then return result("database-unavailable","database-changed") end
    local ok, ready = pcall(register,self.api)
    self.offline = nil
    if not ok or not ready then
        self.offline = Session.unclaimed(self.store,self.state)
        return result("transport-failed","prefix-unavailable")
    end
    local valid, now = pcall(elapsed,self.api)
    if not valid or not now then return result("session-unavailable","invalid-clock") end
    local token, reason, generation = Session.issue(self.store,self.api,self.state)
    if not token then return result("session-unavailable",reason) end
    self.generation, self.now = generation, now
    -- One coherent snapshot per synchronous action. Never reuse it across calls.
    self.protocol = Protocol.new(self.db, function() return self.duo end,
        function() return self.now end, token)
    return self:status()
end

local codes = {
    prompt="confirmation-required", complete="registration-complete",
    ["saved-local"]="registration-saved-local", declined="registration-declined",
    cancelled="registration-cancelled", uncertain="completion-uncertain",
}

-- The live Bridge replaces OFFER's unused dash with a server-second stamp.
-- Leave the isolated preview's wire format and synthetic clock unchanged.
local function serverSecond(api)
    local now = read(api,api.GetServerTime())
    if type(now) ~= "number" or now < 1 or now > 4294967295 or now%1 ~= 0 then return end
    return now
end

local function transmit(api, packet)
    local body = packet.body
    if api.timedOffers and body:match("^%u+ OFFER ") then
        local stamp = serverSecond(api)
        if not stamp then error("invalid-clock") end
        body = body:gsub(" %- "," "..stamp.." ",1)
        if #body > 220 then error("oversize offer") end
    end
    return read(api,api.C_ChatInfo.SendAddonMessage(prefix,body,"PARTY"))
end

local function send(api, packet)
    if packet.prefix ~= prefix or packet.channel ~= "PARTY" or #packet.body > 220 then
        return "failed", "invalid-packet"
    end
    local ok, registered = pcall(prefixReady,api)
    if not ok or not registered then return "failed", "prefix-unavailable" end
    local called, code = pcall(transmit,api,packet)
    if not called then return "unknown", "send-error" end
    if code == 0 then return "sent" end
    if code == 3 or code == 8 then return "failed", "throttled" end
    -- Explicit invalid input, channel, membership, lockdown or offline errors.
    -- Treat general error (9), missing and unfamiliar results conservatively.
    if type(code) == "number" and code >= 1 and code <= 12 and code ~= 9 and code%1 == 0 then
        return "failed", "send-rejected"
    end
    return "unknown", "send-unconfirmed"
end

local function outcome(self, status, value, reason)
    local notice = self.protocol:takeInterruption()
    if not status then
        local code = "rejected"
        if notice then
            code = notice.uncertain and "completion-uncertain" or "registration-interrupted"
            value = notice.reason
        elseif value == "idle" or value == "duplicate" then code = "ignored"
        elseif value == "invalid-duo" then code = "identity-unavailable" end
        local out = result(code,value)
        out.interruption = notice
        return out
    end
    local out = result(codes[status] or status,reason)
    out.interruption = notice
    out.localSaved = status == "saved-local" or status == "complete"
    if status == "prompt" then
        out.prompt = value
    elseif value then
        out.transport, out.transportReason = send(self.api,value)
        if out.transport ~= "sent" then
            -- A notification failure cannot undo a local decision.
            if status == "declined" or status == "review-required" or
                status == "cancelled" or status == "uncertain" then return out end
            self.protocol:invalidate(out.transportReason)
            local stopped = self.protocol:takeInterruption()
            out.uncertain = out.localSaved or (status == "wait-ack" and out.transport == "unknown")
            if stopped then
                -- Protocol entered wait-ack before the transport result was known.
                stopped.uncertain = out.uncertain
                out.interruption = stopped
            end
            out.reason = out.transportReason
            out.code = out.uncertain and "completion-uncertain" or "transport-failed"
        end
    end
    return out
end

local function action(self, method, ...)
    local failure = before(self)
    if failure then return failure end
    return outcome(self,method(self.protocol,...))
end

function Adapter:preview(op) return action(self,Protocol.preview,op) end
function Adapter:decide(handle, approved) return action(self,Protocol.decide,handle,approved) end
function Adapter:cancel(handle) return action(self,Protocol.cancel,handle) end
function Adapter:tick()
    local failure = before(self)
    if failure then return failure end
    local stage, reason, remaining = self.protocol:tick()
    if not stage then return outcome(self,nil,reason) end
    local out = result("pending",stage)
    out.remaining = remaining
    return out
end

local function inspect(api, duo, route, body, channel, sender)
    if read(api,route) ~= prefix or read(api,channel) ~= "PARTY" then return "wrong-route" end
    if type(read(api,body)) ~= "string" or #body > 220 then return "invalid-packet" end
    if not duo or type(read(api,sender)) ~= "string" then return "identity-unavailable" end
    if sender == duo.name then return "self" end
    if sender ~= duo.address or read(api,api.UnitGUID(sender)) ~= duo.peer then
        return "identity-unavailable"
    end
    if api.timedOffers and body:match("^%u+ OFFER ") then
        local stamp = body:match("^%u+ OFFER %S+ ([1-9]%d*) %S+ %S+$")
        if not stamp or #stamp > 10 then return "invalid-packet" end
        local now = serverSecond(api)
        if not now then return "invalid-packet" end
        local age = now-tonumber(stamp)
        if age < 0 or age >= 30 then return "invalid-packet" end
        return nil, body:gsub("^(%u+ OFFER %S+) %d+ ", "%1 - ", 1), 30-age
    end
end

local interrupts = {
    GROUP_ROSTER_UPDATE="roster-update", PLAYER_REGEN_DISABLED="combat",
    UNIT_CONNECTION="connection-change", PLAYER_LEAVING_WORLD="leaving-world",
    LOCAL_REVOCATION="revoked",
}

local function unrelated(api, duo, unit)
    if not duo or type(read(api,unit)) ~= "string" or unit == "" or unit == "party1"
        or unit == "player" then return false end
    local guid = read(api,api.UnitGUID(unit))
    return validGUID(guid) and guid ~= duo.id and guid ~= duo.peer
end

Adapter.unrelatedUnit = unrelated

function Adapter:event(event, route, body, channel, sender)
    if event == "LOCAL_REVOCATION" then self.epoch = {} end
    if event == "PLAYER_LOGIN" then return login(self) end
    if event == "PLAYER_ENTERING_WORLD" then
        self.away = false
        return self:status()
    end
    if event == "PLAYER_LEAVING_WORLD" then
        self.away, self.duo = true, nil
    end
    if not self.protocol then return result("not-ready") end
    if event == "UNIT_CONNECTION" then
        local state = self:tick()
        if state.code ~= "pending" then return state end
        local ok, other = pcall(unrelated,self.api,self.duo,route)
        if ok and other then return result("ignored","unrelated-unit") end
    end
    if interrupts[event] then return interrupted(self,interrupts[event]) end
    if event ~= "CHAT_MSG_ADDON" then return result("ignored","unrelated-event") end
    local failure = before(self)
    if failure then return failure end
    local ok, reason, normalized, remaining = pcall(inspect,self.api,self.duo,route,body,channel,sender)
    local checked, registered
    if ok and not reason then checked, registered = pcall(prefixReady,self.api) end
    -- Sender resolution is another host callback before a possible write.
    failure = checkStore(self)
    if failure then return failure end
    if not ok or reason then
        -- Even unrelated packets can coincide with a timeout or changed duo.
        local state = outcome(self,self.protocol:tick())
        if state.interruption then return state end
        if reason == "wrong-route" or reason == "self" then return result("ignored",reason) end
        return result(ok and reason or "identity-unavailable")
    end
    if not checked or not registered then
        local out = interrupted(self,"prefix-unavailable")
        if out.code == "ignored" then out.code = "transport-failed" end
        return out
    end
    return outcome(self,self.protocol:receive(route,channel,self.duo.peer,normalized or body,remaining))
end

-- Local inspection and revocation do not require a working chat prefix.
-- Recheck ownership after the final host callback, before reading any rows.
function Adapter:settings()
    local out = self:status()
    out.canView, out.canRemove = false, false
    if self.away then return out end
    if not out.id then
        -- Local roster evidence remains useful for namesakes during a
        -- messaging outage. It does not make the endpoint eligible to send.
        local duo = self.duo
        if self.offline ~= nil then
            local ok, current = pcall(roster,self.api)
            duo = ok and current or nil
        end
        if duo then
            out.id, out.name = duo.id, duo.name
            out.peer, out.address = duo.peer, duo.address
        else
            local known, id, address = pcall(character,self.api)
            if known then out.id, out.name = id, address end
        end
    end
    checkOffline(self)
    if self.disabled then out.reason = self.disabled end
    if not bound(self) or not out.id or not out.name then return out end
    out.canView = true
    local owned = self.protocol and Session.current(self.store,self.generation)
    if self.offline ~= nil then
        owned, out.reason = true, "prefix-unavailable"
    end
    out.canRemove = owned == true and not out.stage and not out.interruption
    out.role = Database.identity(self.db,out.id)
    out.linked = out.peer and Database.address(self.db,out.id,out.peer)
    out.rows = Database.links(self.db,out.id)
    local counts = {}
    for _, row in ipairs(out.rows) do counts[row.name] = (counts[row.name] or 0)+1 end
    for _, row in ipairs(out.rows) do
        row.id, row.epoch = out.id, self.epoch
        row.identified = true
        if counts[row.name] > 1 then
            if row.peer == out.peer then row.distinction = "current"
            elseif counts[row.name] == 2 and out.linked == row.name then row.distinction = "other"
            else row.distinction, row.identified = "ambiguous", false end
        end
    end
    out.namesake = out.address and counts[out.address] ~= nil
    return out
end

-- A cached display row can be painted again after the party changed.
-- Recheck the live unit before lending its portrait to the renderer.
function Adapter:portraitUnit(row)
    local ok, duo = pcall(roster,self.api)
    if ok and duo and duo.id == row.id and duo.peer == row.peer then return "party1" end
end

function Adapter:matches(snapshot, selected)
    for _, row in ipairs(snapshot.rows or {}) do
        if row.id == selected.id and row.peer == selected.peer and row.name == selected.name
            and row.revision == selected.revision and row.shared == selected.shared
            and row.epoch == selected.epoch and row.distinction == selected.distinction then
            return row
        end
    end
end

function Adapter:remove(selected)
    local check = self:settings()
    if check.interruption then return check end
    local row = check.canRemove and self:matches(check,selected)
    if not row or not row.identified then return result("rejected","link-changed") end
    self:event("LOCAL_REVOCATION")
    if not Database.remove(self.db,row.id,row.peer) then return result("rejected","link-changed") end
    return result("removed-local")
end

return Adapter
