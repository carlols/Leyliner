-- One in-memory endpoint per logged-in character. No WoW APIs or transport.
local Database = ...
local Protocol = {}
Protocol.__index = Protocol

local function token(s)
    return type(s) == "string" and #s <= 64 and s:match("^[%w_%-]+$") ~= nil
end

local function name(s)
    return type(s) == "string" and s:find("%S") and not s:find("%c")
end

local function eligible(r)
    return type(r) == "table" and r.size == 2 and r.raid == false and r.online == true
        and r.combat == false and token(r.id) and token(r.peer) and r.id ~= r.peer
        and name(r.name) and name(r.address) and r.name ~= r.address
end

local function packet(a, verb)
    return {prefix="FlowNav2", channel="PARTY",
        body=table.concat({a.operation, verb, a.attempt, a.challenge or "-", a.main, a.navigator}, " ")}
end

local challenged = {ACCEPT=true, CONFIRM=true, ACK=true}
local initial = {OFFER=true, DECLINE=true, REVIEW=true}
local function identifier(s)
    return token(s) and #s <= 36 and s ~= "-"
end

local function parse(body)
    if type(body) ~= "string" or #body > 220 then return end
    local op, verb, attempt, challenge, main, nav =
        body:match("^(%u+) (%u+) (%S+) (%S+) (%S+) (%S+)$")
    if op ~= "REGISTER" and op ~= "REFRESH" then return end
    if not identifier(attempt) or not token(main) or not token(nav) then return end
    if challenge == "-" then
        if not initial[verb] and verb ~= "CANCEL" then return end
        challenge = nil
    elseif not identifier(challenge) or (not challenged[verb] and verb ~= "CANCEL") then
        return
    end
    return op, verb, attempt, challenge, main, nav
end

function Protocol.new(db, roster, clock, session)
    assert(identifier(session) and #session <= 24, "supply a unique session token")
    return setmetatable({db=db, roster=roster, clock=clock, session=session,
        serial=0, recent={}, order={}}, Protocol)
end

local function nextID(self)
    self.serial = self.serial + 1
    return self.session .. "-" .. self.serial
end

-- A bounded replay filter for prompts. Consent always needs a fresh local click.
local function remember(self, op, main, nav, attempt)
    local key = table.concat({op, main, nav, attempt}, " ")
    if self.recent[key] then return false end
    if #self.order == 64 then self.recent[table.remove(self.order, 1)] = nil end
    self.order[#self.order+1], self.recent[key] = key, true
    return true
end

local function checkLink(self, a)
    local role = Database.identity(self.db, a.id)
    if role ~= "unregistered" and role ~= a.role then return nil, "role-conflict" end
    if Database.address(self.db, a.id, a.peer) ~= a.previous then
        return nil, "link-changed"
    end
    if a.operation == "REFRESH" then
        if not a.previous then return nil, "unregistered" end
        if a.references and Database.references(self.db,a.peer) ~= a.references then
            return nil, "link-changed"
        end
        return true
    end
    return Database.canRegister(self.db, a.id, a.role, a.peer, a.address)
end

local function prompt(self, r, role, op, attempt, remaining)
    local a = {role=role, operation=op, attempt=attempt, stage="prompt",
        id=r.id, peer=r.peer, name=r.name, address=r.address,
        previous=Database.address(self.db, r.id, r.peer), deadline=self.clock()+(remaining or 30),
        main=role == "main" and r.id or r.peer,
        navigator=role == "main" and r.peer or r.id}
    if op == "REFRESH" and role == "navigator" and a.previous ~= a.address then
        a.references = Database.references(self.db,a.peer)
    end
    local ok, reason = checkLink(self, a)
    if not ok then
        -- Report the conflict locally. Don't disclose stored names or roles.
        if role == "navigator" then return "review-required", packet(a, "REVIEW"), reason end
        return nil, reason
    end
    -- Use object identity for clicks. Never read consent parameters from the UI.
    a.handle = {operation=op, role=role, id=a.id, previous=a.previous, address=a.address,
        peer=a.peer, name=a.name, references=a.references}
    self.active = a
    return "prompt", a.handle
end

-- Call even for transient roster replacement, combat, disconnect and revocation.
function Protocol:invalidate(reason)
    local a = self.active
    if not a then return end
    local notice = {handle=a.handle, reason=reason or "interrupted", uncertain=a.stage == "wait-ack"}
    self.interruption = notice
    self.active = nil
    return notice
end

-- A packet rejection and a local interruption can happen on the same call.
function Protocol:takeInterruption()
    local notice = self.interruption
    self.interruption = nil
    return notice
end

local function current(self, r)
    local a = self.active
    if not a then return nil, "idle" end
    local reason
    if self.clock() >= a.deadline then
        reason = "timeout"
    elseif not eligible(r) or r.id ~= a.id or r.peer ~= a.peer
        or r.name ~= a.name or r.address ~= a.address then
        reason = "duo-changed"
    else
        local ok, failure = checkLink(self, a)
        if ok then return a end
        reason = failure
    end
    self:invalidate(reason)
    return nil, reason
end

function Protocol:tick()
    local a, reason = current(self, self.roster())
    if a then return a.stage, nil, a.deadline - self.clock() end
    return nil, reason
end

function Protocol:preview(op)
    local r = self.roster()
    if current(self, r) then return nil, "busy" end
    if not eligible(r) then return nil, "invalid-duo" end
    if op ~= "REGISTER" and op ~= "REFRESH" then return nil, "invalid-operation" end
    return prompt(self, r, "main", op, nextID(self))
end

function Protocol:decide(handle, accept)
    local a, reason = current(self, self.roster())
    if not a then return nil, reason end
    if handle ~= a.handle or a.stage ~= "prompt" then return nil, "stale-click" end
    if accept == false then
        self.active = nil
        if a.role == "main" then return "cancelled" end
        return "declined", packet(a, "DECLINE")
    end
    if accept ~= true then return nil, "invalid-decision" end
    if a.role == "main" then
        a.stage, a.deadline = "wait-accept", self.clock()+30
        return a.stage, packet(a, "OFFER")
    end
    a.stage, a.challenge = "wait-confirm", nextID(self)
    return a.stage, packet(a, "ACCEPT")
end

function Protocol:cancel(handle)
    local a, reason = current(self, self.roster())
    if not a then return nil, reason end
    if handle ~= a.handle then return nil, "stale-click" end
    local notice = self:invalidate("cancelled")
    if notice.uncertain then return "uncertain", packet(a, "CANCEL") end
    if a.role == "main" and a.stage == "prompt" then return "cancelled" end
    return "cancelled", packet(a, "CANCEL")
end

local function finish(self, a)
    self.active = nil
    local ok, reason
    if a.operation == "REFRESH" then
        ok, reason = Database.refresh(self.db, a.id, a.peer, a.previous, a.address)
    else
        ok, reason = Database.register(self.db, a.id, a.role, a.peer, a.address)
    end
    if not ok then return nil, reason end
    if a.role == "navigator" then return "saved-local", packet(a, "ACK") end
    return "complete"
end

-- senderGUID must be established independently by the adapter, never by body.
function Protocol:receive(prefix, channel, senderGUID, body, remaining)
    local r = self.roster()
    local a, reason = current(self, r)
    if prefix ~= "FlowNav2" or channel ~= "PARTY" then return nil, "wrong-route" end
    if not eligible(r) then return nil, reason == "idle" and "invalid-duo" or reason end
    if senderGUID ~= r.peer then return nil, "unverified-peer" end
    local op, verb, attempt, challenge, main, nav = parse(body)
    if not op then return nil, "malformed" end
    -- A main can cancel before its OFFER reaches the Navigator.
    if verb == "CANCEL" and not challenge and main == r.peer and nav == r.id then
        remember(self, op, main, nav, attempt)
    end
    if verb == "OFFER" then
        if main ~= r.peer or nav ~= r.id then return nil, "wrong-pair" end
        if remaining ~= nil and (type(remaining) ~= "number" or not (remaining > 0 and remaining <= 30)) then
            return nil, "expired-offer"
        end
        if not remember(self, op, main, nav, attempt) then return nil, "duplicate" end
        if a then return nil, "busy" end
        return prompt(self, r, "navigator", op, attempt, remaining)
    end
    if not a then return nil, reason end
    if a.operation ~= op or a.attempt ~= attempt or a.main ~= main or a.navigator ~= nav
        or (a.role == "main" and a.stage == "prompt") then
        return nil, "unmatched"
    end
    if verb == "CANCEL" then
        -- A pre-ACCEPT cancellation may cross ACCEPT in flight.
        if challenge ~= a.challenge and not (a.stage == "wait-accept"
            or (a.stage == "wait-confirm" and not challenge)) then
            return nil, "unmatched"
        end
        local notice = self:invalidate("peer-cancelled")
        return notice.uncertain and "uncertain" or "cancelled"
    end
    if a.stage == "wait-accept" and (verb == "DECLINE" or verb == "REVIEW") then
        self.active = nil
        return verb == "DECLINE" and "declined" or "review-required"
    end
    if verb == "ACCEPT" and a.stage == "wait-accept" then
        a.stage, a.challenge = "wait-ack", challenge
        return a.stage, packet(a, "CONFIRM")
    end
    if (verb == "CONFIRM" and a.stage == "wait-confirm")
        or (verb == "ACK" and a.stage == "wait-ack") then
        if a.challenge ~= challenge then return nil, "unmatched" end
        return finish(self, a)
    end
    return nil, "unexpected-verb"
end

return Protocol
