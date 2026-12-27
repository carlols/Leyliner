-- One local offer or one inbound challenge at a time. Tokens correlate
-- packets only. Identity comes from the game and the current registration.
local Database, Identity, api, current, report, flag, slash, groupRest = ...
local router = Identity.new(api,current)
local prefix = "FlowNavTI2"
local auto, active, entered, serial, cooldown = {}, nil, false, 0, 0
local accepted, preview, requestedUntil, singleMember, lastExpiry
-- Cancelling consent cannot retract an F reply already in transit.
-- Retain only the original deadline and peer, never an acceptance handle.
local pendingUntil, pendingPeer
local retries = {.5,2,5,9}
local lifetime, deliveryMargin = 15, 2

local function read(value)
    if issecretvalue and issecretvalue(value) then error("restricted") end
    return value
end

local function absent(name)
    local loading, loaded = C_AddOns.IsAddOnLoaded(name)
    return read(loading) == false and (read(loaded) == nil or loaded == false)
end

function auto:standalone()
    local ok, clear = pcall(absent,"FlowNavBridge")
    return ok and clear
end

local function canInvite()
    return absent("FlowNavigator") and absent("FlowNavBridge")
        and absent("FlowNavInvite") and absent("FlowNavTravel")
        and read(C_ChatInfo.IsAddonMessagePrefixRegistered("FlowNav2")) == true
        and type(C_BattleNet.InviteFriend) == "function"
        and type(C_BattleNet.GetGameAccountInfoByGUID) == "function"
        and type(C_BattleNet.GetGameAccountInfoByID) == "function"
end

local function exchangeAvailable()
    return read(C_ChatInfo.IsAddonMessagePrefixRegistered(prefix)) == true
        and type(C_BattleNet.SendGameData) == "function"
        and type(AcceptGroup or (C_PartyInfo and C_PartyInfo.AcceptGroup)) == "function"
end

local function available()
    return canInvite() and exchangeAvailable()
end

function auto:cancel()
    active, accepted, preview = nil, nil, nil
end

function auto:available()
    local ok, ready = pcall(available)
    return ok and ready
end

function auto:command(cmd,db)
    if cmd == "auto off" then
        self:cancel()
        db.settings.auto = false
    end
    local ready = self:available()
    if cmd == "auto on" and ready then db.settings.auto = true end
    if not ready then
        return report("Automatic invitations blocked. Check addon conflicts and API availability.")
    end
    report(db.settings.auto and "Automatic invitations and acceptance enabled."
        or "Automatic invitations and acceptance off. Use "..slash.." auto on.")
end

local function solo(id)
    return read(UnitGUID("player")) == id and api.UnitIsConnected("player")
        and read(GetNumGroupMembers()) == 0 and not api.IsInRaid()
        and not api.InCombatLockdown() and not flag(UnitIsDeadOrGhost,"player")
end

local function eligible(db,id,session)
    return db and db.settings.auto == true and session and available() and solo(id)
end

local function accountID(id)
    return type(read(id)) == "number" and id > 0 and id < 2^53 and id%1 == 0
end

local function online(id)
    if not accountID(id) then return end
    local info = read(C_BattleNet.GetGameAccountInfoByID(id))
    if info and read(info.gameAccountID) == id and read(info.isOnline) == true then
        return read(info.playerGuid)
    end
end

local function resolve(peer)
    local info = read(C_BattleNet.GetGameAccountInfoByGUID(peer))
    if info and read(info.isOnline) == true and read(info.playerGuid) == peer then
        local id = read(info.gameAccountID)
        if online(id) == peer then return id end
    end
end

local function link(db,id,peer)
    for _,row in ipairs(Database.links(db,id)) do
        if row.peer == peer then return row end
    end
end

-- GetTime is local to each client. Echo the Navigator's server deadline
-- throughout the exchange so a delayed packet cannot extend its window.
local function serverTime()
    local now = read(GetServerTime())
    if type(now) ~= "number" or not (now > 0 and now < 2^32 and now%1 == 0) then
        error("invalid server time")
    end
    return now
end

local function inWindow(role,expires)
    local now = serverTime()
    local margin = role == "main" and deliveryMargin or 0
    return expires <= now+lifetime and now+margin < expires
end

local function candidate(role,sender,now)
    local db,id,session = current()
    if not eligible(db,id,session) then return end
    local actual,main = Database.identity(db,id)
    if actual ~= role then return end
    local peer = main
    if role == "main" then peer = online(sender) end
    if type(peer) ~= "string" then return end
    local row = link(db,id,peer)
    if not row then return end
    return {db=db,id=id,session=session,row=row,role=role,start=now,policy=groupRest(),
        deadline=now+lifetime,attempt=1,offers=0,replies=0}
end

local function beginOffer(account)
    local t = candidate("navigator",nil,GetTime())
    if not t then return end
    local expires = serverTime()+lifetime
    -- A quick disband and click can share a server second with the last
    -- offer. Never reuse its token or extend the protocol deadline.
    if lastExpiry and expires <= lastExpiry then
        report("Please wait a moment before requesting another invite.")
        return
    end
    lastExpiry = expires
    t.expires,t.token = expires,t.session.."-"..expires
    t.requestAccount = account
    active = t
end

-- The displayed account is a hint only. Re-resolve both directions on
-- release and reject any change since mouse-down, even a recreated link.
local function manualStatus(fresh)
    local db,id,session = current()
    if not db or not session or api.IsInRaid() then return end
    local role,peer = Database.identity(db,id)
    if role ~= "navigator" then return end
    local count = read(GetNumGroupMembers())
    if count == 1 and (singleMember or (requestedUntil and read(GetTime()) < requestedUntil)) then
        return "Invite pending"
    end
    if count ~= 0 then return end
    if active then
        if active.confirmed then return "Invite pending" end
        return active.requestAccount and "Requesting..." or "Auto-grouping..."
    end
    if accepted then return "Invite pending" end
    local now = read(GetTime())
    if pendingUntil then
        if now < pendingUntil then return "Invite pending" end
        pendingUntil,pendingPeer = nil,nil
    end
    if requestedUntil and now < requestedUntil then return "Invite requested" end
    if not solo(id) or not canInvite() then return "Invite unavailable" end
    local row = link(db,id,peer)
    if not row then return end
    local p = preview
    if not p or p.db ~= db or p.id ~= id or p.session ~= session
        or p.row.peer ~= peer or p.row.name ~= row.name
        or p.row.revision ~= row.revision or p.row.shared ~= row.shared then
        p = {db=db,id=id,session=session,row=row}
        preview = p
    end
    local policy = groupRest()
    local request = db.settings.auto == true and (policy == "anywhere" or flag(IsResting))
        and exchangeAvailable()
    if fresh or not p.refresh or now >= p.refresh then
        p.account = resolve(peer)
        p.refresh = now+2
    end
    if not p.account then p.ticket = nil return "Main unavailable" end
    if not p.ticket or p.ticket.account ~= p.account or p.ticket.request ~= request
        or p.ticket.policy ~= policy then
        p.ticket = {name=row.name,account=p.account,request=request,policy=policy}
    end
    return request and "Request invite" or "Invite Main",p.ticket
end

function auto:manualStatus(fresh)
    local ok,text,ticket = pcall(manualStatus,fresh)
    if not ok then
        preview = nil
        return "Invite unavailable"
    end
    if not ticket and text ~= "Main unavailable" then preview = nil end
    return text,ticket
end

-- Some clients return no value on success. An explicit false is a failure
-- even when the API call itself did not throw.
local function requestInvite(account)
    return read(C_BattleNet.InviteFriend(account)) ~= false
end

local function invite(account)
    local ok,requested = pcall(requestInvite,account)
    return ok and requested
end

function auto:inviteMain(pressed,direct)
    local _,ticket = self:manualStatus(true)
    if not ticket or ticket ~= pressed then return end
    local account = ticket.account
    if ticket.request and not direct then
        preview = nil
        if not pcall(beginOffer,account) then report("Unable to request an invitation.") end
        return
    end
    preview,requestedUntil = nil,GetTime()+lifetime
    if not invite(account) then
        requestedUntil = nil
        report("Could not invite your Main. Use the game's party controls.")
    end
end

local function sameRegistration(t)
    local db,id,session = current()
    if db ~= t.db or id ~= t.id or session ~= t.session or db.settings.auto ~= true
        or Database.identity(db,id) ~= t.role then return false end
    local row = link(db,id,t.row.peer)
    return row and row.name == t.row.name and row.revision == t.row.revision
        and row.shared == t.row.shared
end

local function valid(t,now,expected)
    return t.policy == groupRest() and sameRegistration(t) and eligible(t.db,t.id,t.session)
        and now >= t.start and now < t.deadline
        and inWindow(t.role,t.expires) and active == expected
end

-- Only startup may wait for a missing mapping. Once pinned, losing either
-- direction of the lookup ends this exchange even if the ID is later reused.
local function verified(t)
    local id = resolve(t.row.peer)
    if not id or id ~= t.account or (not t.allowAway and not flag(IsResting))
        or not valid(t,GetTime(),t) then
        if active == t then active = nil end
        return false
    end
    return true
end

local function send(t,body)
    local result = read(C_BattleNet.SendGameData(t.account,prefix,body))
    return result == Enum.SendAddonMessageResult.Success and result ~= nil
end

local function update(t)
    local now = GetTime()
    if not (now >= t.start and now < t.deadline) then
        active = nil
        if t.requestAccount then
            report("Invite request timed out. Check grouping settings on both accounts or Shift-click for a direct invite.")
        elseif t.role == "navigator" then
            report("Automatic grouping timed out. Use the travel panel to try again.")
        end
        return
    end
    if t.role ~= "navigator" then return end
    local elapsed = now-t.start
    if elapsed > 10 then return end
    if not t.account then
        -- Match the shipped login cadence locally. Loading rest or friend
        -- data must not waste a send slot or require another character login.
        if elapsed < (t.nextCheck or .5) then return end
        t.nextCheck = (math.floor(elapsed*2)+1)/2
    elseif not retries[t.attempt] or elapsed < retries[t.attempt] then return end
    if not valid(t,now,t) then active = nil return end
    if not t.account then
        local resting = flag(IsResting)
        if not resting and t.policy ~= "anywhere" then return end
        t.account = resolve(t.row.peer)
        if t.requestAccount and t.account ~= t.requestAccount then active = nil return end
        if not t.account then return end
        -- N on the offer requires Anywhere on BOTH accounts. An older
        -- Main ignores this offer.
        if not resting then
            t.token = t.token.."N"
            t.allowAway = true
        end
    elseif t.allowAway and not t.confirmed and flag(IsResting) then
        -- Rest data may load late. A stricter or older Main can now
        -- answer the ordinary offer. Reject late replies to the N offer.
        t.token,t.allowAway = t.token:sub(1,-2),false
    end
    -- Count even a failed send. Skip missed slots and avoid sending twice
    -- within a second when the first successful lookup falls near a retry.
    repeat t.attempt = t.attempt+1 until not retries[t.attempt] or retries[t.attempt] >= elapsed+1
    if verified(t) and send(t,"R "..t.token) then t.offers = t.offers+1 end
end

local function challenge(t,token,expires,sender,now)
    if not inWindow("main",expires) then return end
    local navAway = token:sub(-1) == "N"
    local mainAway = not flag(IsResting)
    local policy = groupRest()
    if (navAway and policy ~= "anywhere") or (mainAway and policy == "both") then return end
    if t then
        if t.role ~= "main" or sender ~= t.account or t.offers >= 4
            or expires < t.expires or (t.retryAfter[token] and now < t.retryAfter[token]) then return end
    elseif now < cooldown then return end
    if not t or token ~= t.token then
        -- Verify both directions before reserving the slot or displacing an
        -- existing login. A partial lookup may recover on the next READY.
        local nextOffer = candidate("main",sender,now)
        if not nextOffer or resolve(nextOffer.row.peer) ~= sender then return end
        nextOffer.expires = expires
        if not valid(nextOffer,GetTime(),t) then return end
        -- Two logins can share a whole-second deadline. Suppress immediate
        -- replays but let a later READY prove liveness with a new challenge.
        nextOffer.retryAfter = {}
        if t then
            nextOffer.offers, nextOffer.retryAfter = t.offers, t.retryAfter
            nextOffer.retryAfter[t.token] = now+1
        end
        serial = serial+1
        t = nextOffer
        t.account, t.token, t.challenge = sender, token, t.session.."-"..serial
        -- A resting Navigator must allow a non-resting Main. Bind
        -- that permission to the exact challenge echoed in the final reply.
        if mainAway and not navAway then t.challenge = t.challenge.."M" end
        t.allowAway = navAway or mainAway
        active = t
        cooldown = now+lifetime
    elseif (t.last and now < t.last+1) or not verified(t) then return
    elseif not mainAway and t.challenge:sub(-1) == "M" then
        -- Retry under the original rest checks without extending the window.
        t.challenge,t.allowAway,t.sent = t.challenge:sub(1,-2),false,false
    end
    t.last, t.offers = now, t.offers+1
    if send(t,"C "..token.." "..t.challenge) then t.sent = true end
end

local function receive(p,body,_,sender)
    if read(p) ~= prefix or type(read(body)) ~= "string" or #body > 80
        or not accountID(sender) then return end
    local t, now = active, GetTime()
    local session,stamp,away = body:match("^R ([a-f0-9]+)%-([1-9]%d*)(N?)$")
    if session and #session == 24 and #stamp <= 10 then
        return challenge(t,session.."-"..stamp..away,tonumber(stamp),sender,now)
    end
    if not t or t.account ~= sender then return end
    local op,offer,nonce,index,exception = body:match("^([CF]) ([a-f0-9]+%-%d+N?) ([a-f0-9]+)%-(%d+)(M?)$")
    if not op or #nonce ~= 24 or #index > 10 or index:sub(1,1) == "0" then return end
    if exception == "M" and (t.policy == "both" or offer:sub(-1) == "N") then return end
    local key = nonce.."-"..index..exception
    if op == "C" and t.role == "navigator" and offer == t.token
        and t.replies < t.offers and (not t.nonce or (t.nonce == nonce and tonumber(index) >= t.index))
        and verified(t) then
        t.nonce, t.index, t.replies = nonce, tonumber(index), t.replies+1
        if send(t,"F "..offer.." "..key) then
            t.confirmed = true
            pendingUntil,pendingPeer = t.deadline,t.row.peer
        end
    elseif op == "F" and t.role == "main" and t.sent and offer == t.token
        and key == t.challenge and verified(t) then
        active = nil
        cooldown = now+lifetime
        report(invite(sender) and "Invitation requested for the registered Navigator."
            or "Automatic invitation unavailable. Invite manually.")
    end
end

-- AcceptGroup can leave the native prompt visible. Only a roster change
-- confirming this exact duo can retire it. Never click or decline a prompt.
local function finishAcceptance(t)
    local elapsed = read(GetTime())-t.acceptedAt
    if not (elapsed >= 0 and elapsed < 10) or not sameRegistration(t)
        or not available() or api.InCombatLockdown() or api.IsInRaid()
        or read(GetNumGroupMembers()) ~= 2 or read(UnitGUID("player")) ~= t.id then
        accepted = nil
        return
    end
    local peer = read(UnitGUID("party1"))
    if not peer then return end -- The next roster update may supply the GUID.
    if accepted ~= t then return end
    accepted = nil
    if peer == t.row.peer and type(StaticPopup_Hide) == "function" then
        StaticPopup_Hide("PARTY_INVITE")
    end
end

local function event(key,...)
    if key == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    elseif key == "PLAYER_ENTERING_WORLD" and not entered then
        entered = true
        local login,reload = ...
        if (read(login) == true or login == 1) and (read(reload) == false or reload == 0) then
            beginOffer()
        end
    elseif key == "BN_CHAT_MSG_ADDON" then
        receive(...)
    elseif key == "PARTY_INVITE_REQUEST" then
        accepted = nil -- Never dismiss a later invitation, even from the same Main.
        local t = active
        if t and t.confirmed and router:event(key,...).matched and verified(t) then
            active = nil
            local accept = AcceptGroup or C_PartyInfo.AcceptGroup
            t.acceptedAt = read(GetTime())
            accepted = t
            local ok, result = pcall(accept)
            if not ok or read(result) == false then
                accepted = nil
                report("Automatic acceptance unavailable. Accept manually.")
            elseif accepted == t then
                t.returned = true
                if t.groupSeen then finishAcceptance(t) end
            end
        end
    elseif key == "GROUP_ROSTER_UPDATE" then
        preview = nil
        local count = read(GetNumGroupMembers())
        if count == 0 then
            singleMember = nil
            if accepted and accepted.groupSeen then accepted = nil end
            return
        end
        -- A direct invitation may create a temporary one-player party.
        -- Keep a display-only wait until the roster resolves, even after
        -- the local retry delay. Never make a grouped player actionable.
        if count == 1 and requestedUntil and not api.IsInRaid()
            and (singleMember or read(GetTime()) < requestedUntil) then
            singleMember = true
            return
        end
        singleMember = nil
        -- A completed group may immediately switch to another Navigator.
        active, cooldown, requestedUntil = nil, 0, nil
        if pendingPeer and read(GetNumGroupMembers()) == 2 and not api.IsInRaid()
            and read(UnitGUID("party1")) == pendingPeer then
            pendingUntil,pendingPeer = nil,nil
        end
        if accepted then
            accepted.groupSeen = true
            if accepted.returned then finishAcceptance(accepted) end
        end
    elseif key == "PLAYER_LEAVING_WORLD" or key == "PLAYER_REGEN_DISABLED"
        or (key == "UNIT_CONNECTION" and read(...) == "player") then
        auto:cancel()
    end
end

function auto:event(...)
    if not pcall(event,...) then self:cancel() end
end

local function expireAcceptance(t)
    local elapsed = read(GetTime())-t.acceptedAt
    if not (elapsed >= 0 and elapsed < 10) then accepted = nil end
end

function auto:tick()
    if active and not pcall(update,active) then self:cancel() end
    if accepted and not pcall(expireAcceptance,accepted) then accepted = nil end
end

return auto
