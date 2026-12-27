-- One volatile route per registered duo. The sender, direction and local
-- registration are rechecked by Identity before every operation.
local Identity,api,current,report,flag,newPanel,Database,font,feedback,readyPreferences,auto = ...
local router = Identity.new(api,current)
local prefix = "FlowNavT1"
local travel, route, departure, panel = {}
local interrupted, activation, lastCastGUID
local generation, elapsed, once = 0, 0, true
-- The native summon prompt allows two minutes. Reserve 30s for loading
-- and proximity checks, measured from the cast, never from a retry.
local modeWindow, arrivalWindow = 4, 120 + 30
local activationWindow = 12
local probe = newJourneyProbe(report,arrivalWindow)
local earlySummonWindow = 5
local scroll = 213548
local previews = Preferences.soundKits

local function read(v)
    if issecretvalue and issecretvalue(v) then error("restricted") end
    return v
end

-- GetTime is local to one client. Use whole server seconds on the wire,
-- and keep local deadlines too so a clock adjustment cannot extend a wait.
local function serverTime()
    local now = read(GetServerTime())
    if type(now) ~= "number" or not (now > 0 and now < 2^32 and now%1 == 0) then
        error("invalid server time")
    end
    return now
end

local function timedOut(wait)
    return GetTime() >= wait.deadline or serverTime() >= wait.expires
end

local function remaining(stamp,window)
    if not stamp or #stamp > 10 or stamp:sub(1,1) == "0" then return end
    local left = tonumber(stamp)-serverTime()
    if left > 0 and left <= window then return left end
end

local function isolated()
    for _,name in ipairs({"FlowNavigator","FlowNavBridge","FlowNavInvite","FlowNavTravel"}) do
        local loading,loaded = C_AddOns.IsAddOnLoaded(name)
        if read(loading) ~= false or read(loaded) then return false end
    end
    return true
end

function travel:isolated()
    local ok,clear = pcall(isolated)
    return ok and clear
end

function travel:available()
    return isolated() and read(C_ChatInfo.IsAddonMessagePrefixRegistered(prefix)) == true
end

local function enabled()
    if travel:available() then
        return current()
    end
end

local function safe()
    return not api.InCombatLockdown() and flag(IsResting) and not flag(UnitIsDeadOrGhost,"player")
end

local function valid(r,op,channel,sender)
    return r and route == r and enabled() == r.db
        and router:check(r.handle,op,channel,sender).matched and route == r
end

local function reset()
    Directory.stop()
    router:invalidate()
    route = nil
end

function travel:cancel()
    reset()
    departure = nil
    pcall(panel.draw,panel,nil)
    if feedback then feedback() end
end

local function send(r,op,body)
    if #body <= 220 and valid(r,op) then
        return read(C_ChatInfo.SendAddonMessage(prefix,body,"PARTY")) == 0
    end
end

local function bit(value) return value and "1" or "0" end

local function status(r)
    if not r.main then return end
    local loc = read(GetSubZoneText())
    if not loc or loc == "" then loc = read(GetZoneText()) or "" end
    if #loc > 100 or loc:find("[%c|]") then loc = "" end
    r.version = r.version+1
    send(r,"sendState",table.concat({"S",r.main,r.query,r.token,r.version,r.modeRevision,
        bit(once),bit(flag(IsResting)),loc}," "))
end

local function query(r,want)
    r.query = r.query+1
    local now = GetTime()
    r.nextQuery = now+(r.state and 5 or 2)
    if want == nil then
        send(r,"requestState","G "..r.token.." "..r.query)
    else
        local expires = serverTime()+modeWindow
        r.pending = {want=want,deadline=now+modeWindow,expires=expires}
        send(r,"setMode",table.concat({"M",r.token,r.query,r.nav,r.modeRevision,bit(want),expires}," "))
    end
end

local function fresh(r)
    return r and r.state and GetTime() < r.state.untilTime
end

-- A bag count is independent of cooldown. Restricted or missing item
-- data must block the scroll without invalidating the registered duo.
local function quantity()
    local count = read(C_Item.GetItemCount(scroll,false,false,false,false))
    if type(count) == "number" and count >= 0 and count < 2^32 and count%1 == 0 then
        return count
    end
end

local function cooldown()
    local start,duration,enabled = C_Item.GetItemCooldown(scroll)
    if read(enabled) ~= true or type(read(start)) ~= "number" or type(read(duration)) ~= "number"
        or not (start >= 0 and start < math.huge and duration >= 0 and duration < math.huge) then
        return
    end
    return math.max(0,math.ceil(start+duration-GetTime()))
end

local function inventory()
    local ok,count = pcall(quantity)
    if not ok or not count then return "Count unavailable",nil,"unknown" end
    if count == 0 then return "No scrolls",0,nil,"empty" end
    local known,seconds = pcall(cooldown)
    if not known or not seconds then return "Cooldown unknown",count,"unknown" end
    if seconds > 0 then return "Ready in "..seconds.."s",count end
    return nil,count
end

local function play(kit)
    local ok,played = pcall(PlaySound,kit,"Master")
    return ok and played == true
end

local function localWarning()
    if flag(UnitIsDeadOrGhost,"player") then return "Revive" end
    if not flag(IsResting) then return "Enter a rest area" end
end

local function reason(r)
    if r.pending then return "Setting mode...","pending" end
    if not fresh(r) then return "Waiting for Navigator","pending" end
    if api.InCombatLockdown() then return "In combat" end
    local warning = localWarning()
    if warning then return warning,nil,"local" end
    if flag(UnitIsDeadOrGhost,"party1") then return "Navigator is dead",nil,"dead" end
    if not r.state.rest then return "Navigator not resting",nil,"rest" end
end

local function solo(d)
    local db,id,session = enabled()
    return d and d.db == db and d.id == id and d.session == session and read(UnitGUID("player")) == id
        and db.characters[id] == d.link and db.mainAddresses[d.peer] == d.address
        and once and safe() and not flag(IsInGroup) and read(GetNumGroupMembers()) == 0
end

local function allowed(kind)
    if kind == "logout" then return departure and departure.ready and solo(departure) end
    local r = route
    if kind == "travel" and r and not r.awaiting and not reason(r)
        and not inventory() and valid(r,"travel") then
        -- Keep the first route across down/up, combat and rapid retries.
        -- Only a new eligible click after a quiet interval can replace it.
        -- Clearing it on a timer would let a late success look like a
        -- standalone cast on a different route.
        local now = GetTime()
        if not activation or now >= activation.retryAt then
            activation = {main=r.token,nav=r.nav,revision=r.modeRevision}
        elseif activation.main ~= r.token or activation.nav ~= r.nav
            or activation.revision ~= r.modeRevision then
            activation.ambiguous = true
        end
        activation.retryAt = now + activationWindow
        pcall(History.capture,activation,r)
        pcall(probe.capture,activation,r)
        return true
    end
end

local function destination(r)
    local loc = r.state.loc
    if loc == "" or #loc > 25 then return r.name end
    return loc
end

local function drawPanel()
    local db,id = enabled()
    local r = route
    if departure and departure.ready and solo(departure) then
        panel:draw(db,"logout","Arrival confirmed","|cffffbc91Log out|r")
        return
    end
    if db and Database.identity(db,id) == "navigator" and not departure then
        local name = read(GetUnitName("player",false))
        if r and r.flight then
            panel:draw(db,"navigator",name,"Awaiting arrival...",once)
            return
        end
        local warning = localWarning()
        panel:draw(db,"navigator",warning or name,nil,once,nil,warning and "blocked")
        if warning then return "warning",warning,"Your Navigator needs to be alive and resting to travel." end
        return
    end
    if not r or r.loading or not valid(r,"travel") then
        return panel:draw(db)
    end
    if r.awaiting then
        local known,count = pcall(quantity)
        return panel:draw(db,"waiting",r.awaiting,"Awaiting arrival...",true,
            known and count or nil)
    end
    if not r.state then return panel:draw(db) end
    local unavailable,count,stockTone,stockIssue = inventory()
    local why,tone,issue = reason(r)
    if not why then why,tone,issue = unavailable,stockTone,stockIssue end
    local s = r.state
    local dest = destination(r)
    local ready = panel:draw(db,"travel",dest,why,s.once,count,tone)
    if ready and not r.sounded then
        r.sounded = true
        local chime,chat = readyPreferences()
        if chat then
            report(r.name.." is ready for Liminal Passage  ·  "..dest.."  ·  "..(s.once and "One-shot" or "Stay grouped"))
        end
        if db.settings.sound then
            local kit = previews[chime] or previews.chime
            if not play(kit) and kit~=previews.chime then play(previews.chime) end
        end
    end
    if ready then
        return "info","Liminal Passage is ready",r.name.."  ·  "..dest.."  ·  "..(s.once and "One-shot" or "Stay grouped")
    elseif issue=="rest" then
        return "warning",r.name.." needs to rest","Move your Navigator to an inn or a capital city."
    elseif issue=="dead" then
        return "warning",why,"Revive "..r.name.." before travelling."
    elseif issue=="local" then
        return "warning",why,"Your Main needs to be alive and resting to travel."
    elseif issue=="empty" then
        return "warning",why,"Put a Scroll of Liminal Passage in your bags."
    end
end

local function draw()
    if api.InCombatLockdown() then return end
    local kind,title,detail = drawPanel()
    if feedback then feedback(kind,title,detail) end
end

local function setLocalMode(r,want)
    if r and r.flight then return end
    if once ~= want and r then
        r.modeRevision = r.modeRevision+1
        r.recentSummon = nil
    end
    once = want
end

local function mode(want)
    local r = route
    local db,id = enabled()
    if db and Database.identity(db,id) == "navigator" then
        if departure and not departure.ready then return end
        departure = nil
        if want == nil then want = not once end
        setLocalMode(r,want)
        if r and valid(r,"sendState") then
            status(r)
        end
        draw()
        return
    end
    if not valid(r,"setMode") or r.pending or not fresh(r) or r.awaiting then return end
    if want == nil then want = not r.state.once end
    if want ~= r.state.once then query(r,want) end
    draw()
end

local function guarded(fn,...)
    local ok,result = pcall(fn,...)
    if not ok then travel:cancel() return false end
    return result
end
panel = newPanel(enabled,function(kind) return guarded(allowed,kind) end,
    function() guarded(mode) end,report,scroll,font,auto)

-- The initial mode is seeded once before world entry. Layout updates never
-- negotiate a mode change or invalidate an active trip.
function travel:layout(locked,percent,initialMode)
    if initialMode then
        once = initialMode ~= "stay"
        panel:layout(nil,locked,percent)
        return
    end
    local db = enabled()
    panel:layout(db,locked,percent)
    if db then guarded(draw) end
end

local function bind()
    local db,id,session = enabled()
    if not db or api.InCombatLockdown() or read(GetNumGroupMembers()) ~= 2 then return end
    local peer = read(UnitGUID("party1"))
    local result = router:bind(peer)
    if not result.matched then return end
    generation = generation+1
    local r = {db=db,id=id,session=session,role=result.role,handle=result.handle,
        token=session.."-"..generation, name=read(GetUnitName("party1",false)),
        query=0,version=0,modeRevision=1,cast=0,lastCast=0}
    r.peer = peer
    route = r
    if r.role == "main" then
        -- Combat invalidates the route, but the original summon may still
        -- be open. Carry only the lock, never the old notice or readiness.
        if interrupted and timedOut(interrupted) then interrupted = nil end
        if interrupted then
            r.awaiting = "Travel paused"
            r.deadline,r.expires = interrupted.deadline,interrupted.expires
        end
        query(r)
    else send(r,"sendState","H") end
end

local function reconcile()
    if route and not valid(route,route.role == "main" and "travel" or "sendState") then reset() end
    if not route and not departure then bind() end
end

local function expireFlight(r)
    if r.flight and timedOut(r.flight) then
        r.closedThrough = r.flight.expires
        r.flight = nil
        report("Arrival unconfirmed. Staying grouped.")
    end
end

-- The unit status has no trip ID. It can veto a proximity sample, never
-- authorize a departure. A vanished prompt alone does not mean acceptance.
local none,pending,accepted,declined = 0,1,2,3 -- Forever SummonStatus
local function summonAllowsSample(f)
    if f.declined then return false end
    local lookup = C_IncomingSummon and C_IncomingSummon.IncomingSummonStatus
    if not lookup then return not f.pending end
    local state = read(lookup("party1"))
    if state == pending then f.pending = true
    elseif state == accepted then f.pending = nil
    elseif state == declined then f.declined = true
    elseif state ~= none then return false end
    return not f.pending and not f.declined
end

local function summonChanged(r)
    if not r or r.role ~= "navigator" or not valid(r,"sendState") then return end
    expireFlight(r)
    if r.flight then
        local ok,allowedSample = pcall(summonAllowsSample,r.flight)
        if not ok or not allowedSample then r.flight.hits = 0 end
        return
    end
    -- The native transition can precede the Main's notice. Keep only
    -- a short-lived veto on this route. Never cache permission to leave.
    if not once or departure then return end
    local recent = r.recentSummon
    if not recent or GetTime() >= recent.untilTime then recent = {} end
    local wasDeclined = recent.declined
    pcall(summonAllowsSample,recent)
    -- A decline gets its own window even if Pending was seen earlier.
    if not recent.untilTime or (recent.declined and not wasDeclined) then
        recent.untilTime = GetTime()+earlySummonWindow
    end
    r.recentSummon = (recent.pending or recent.declined) and recent or nil
end

local function arrival(r,expires)
    if not once or departure or not valid(r,"sendState") then return end
    expireFlight(r)
    local now,server = GetTime(),serverTime()
    if expires <= server or (r.closedThrough and expires <= r.closedThrough) then return end
    if r.flight then return end
    r.flight = {deadline=now+(expires-server),expires=expires,hits=0,nextCheck=now}
    local recent = r.recentSummon
    r.recentSummon = nil
    if recent and now < recent.untilTime then
        r.flight.pending,r.flight.declined = recent.pending,recent.declined
    end
    pcall(summonAllowsSample,r.flight)
end

local function nearby()
    local close = CheckInteractDistance and read(CheckInteractDistance("party1",2))
    if close == true or close == 1 then return true end
    if UnitDistanceSquared then
        local distance,known = UnitDistanceSquared("party1")
        return read(known) == true and type(read(distance)) == "number" and distance >= 0 and distance <= 144
    end
end

local function checkArrival(r,now)
    expireFlight(r)
    local f = r.flight
    if not f or now < f.nextCheck then return end
    f.nextCheck = now+.3
    local ok,allowedSample = pcall(summonAllowsSample,f)
    if ok and allowedSample and safe() and flag(UnitIsVisible,"party1") and nearby() then
        f.hits = f.hits+1
    else f.hits = 0 end
    if f.hits < 2 or not valid(r,"sendState") then return end
    r.closedThrough,r.flight = f.expires,nil
    local _,peer = Database.identity(r.db,r.id)
    departure = {db=r.db,id=r.id,session=r.session,deadline=now+5,peer=peer,
        link=r.db.characters[r.id],address=r.db.mainAddresses[peer]}
    local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    local ok,result = pcall(leave)
    if not ok or result == false then
        departure = nil
        report("Could not leave automatically. Leave manually.")
    end
end

local function ticket(value)
    return value and #value <= 34 and value:sub(25,25) == "-" and value:match("^[a-f0-9]+%-[1-9]%d*$")
end
local function number(s)
    if s and #s <= 9 and s:match("^[1-9]%d*$") then return tonumber(s) end
end

local function receive(tag,body,channel,sender)
    local r = route
    if not r or departure or read(tag) ~= prefix or type(read(body)) ~= "string"
        or #body > 220 or body:find("[%c|]") then return end
    local function from(op) return valid(r,op,channel,sender) end
    if r.role == "main" then
        if body == "H" and not r.pending and from("state") then
            if not r.hello or GetTime()>=r.hello+1 then
                r.hello,r.state = GetTime(),nil
                query(r)
            end
            return
        end
        local main,q,nav,v,rev,one,rest,loc = body:match("^S (%S+) (%d+) (%S+) (%d+) (%d+) ([01]) ([01]) (.*)$")
        local version = number(v)
        if main ~= r.token or number(q) ~= r.query or not ticket(nav) or not version
            or not number(rev) or #loc > 100 or not from("state") then return end
        if nav == r.nav and version <= r.version then return end
        if r.pending and (timedOut(r.pending) or nav ~= r.nav or (one=="1") ~= r.pending.want) then return end
        -- A newer revision from this Navigator invalidates the cast even
        -- after a round trip through Stay. Never unlock a combat pause.
        if r.trip and nav == r.trip.nav and number(rev) > r.trip.revision then
            r.trip,r.awaiting,r.notice,r.repeatAt = nil,nil,nil,nil
            report("Travel mode changed. Staying grouped for this trip.")
        end
        r.nav,r.version,r.modeRevision,r.pending = nav,version,number(rev),nil
        r.state = {once=one=="1",rest=rest=="1",loc=loc,untilTime=GetTime()+12}
        r.nextQuery = GetTime()+5
        Directory.report(r,probe.directoryPoint)
        if probe.enabled then pcall(probe.prepare,r) end
        return
    end
    local main,q = body:match("^G (%S+) (%d+)$")
    if ticket(main) and number(q) and from("getState") then
        if main == r.main and number(q) <= r.query then return end
        if r.main and main ~= r.main then
            -- A new Main route invalidates both old packets and any arrival
            -- already waiting for its second proximity sample.
            r.flight,r.recentSummon = nil,nil
            generation = generation+1
            r.token,r.lastCast = r.session.."-"..generation,0
        end
        r.main,r.query = main,number(q)
        status(r)
        return
    end
    local token,index,nav,revision,want,expiry = body:match("^M (%S+) (%d+) (%S+) (%d+) ([01]) (%d+)$")
    if nav == r.token and token == r.main and number(revision) == r.modeRevision
        and number(index) and number(index)>r.query and from("mode") and remaining(expiry,modeWindow) then
        r.query = number(index)
        setLocalMode(r,want=="1")
        status(r)
        return
    end
    local source,target,rev,serial,stamp = body:match("^L (%S+) (%S+) (%d+) (%d+) (%d+)$")
    if target == r.token and source == r.main and number(rev) == r.modeRevision
        and number(serial) and number(serial)>r.lastCast
        and from("arrival") and remaining(stamp,arrivalWindow) then
        r.lastCast = number(serial)
        arrival(r,tonumber(stamp))
    end
end

local function cast(unit,guid,spell)
    local r = route
    -- A party spell event carries no mode revision. Only a verified L
    -- notice can start the Navigator's proximity checks.
    if not (activation or (r and r.role == "main")) or read(unit) ~= "player" or not read(guid)
        or guid == lastCastGUID or type(read(spell)) ~= "number" then return end
    local lookup = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local _,id
    if lookup then _,id = lookup(scroll) end
    if read(id) ~= spell then
        local name = C_Spell and C_Spell.GetSpellName and read(C_Spell.GetSpellName(spell))
        if name ~= "Liminal Passage" and name ~= "Scroll of Liminal Passage" then return end
    end
    -- Consume even during a route gap. A duplicate success after rebind
    -- must not be interpreted as a fresh trip on the replacement route.
    local original = activation
    lastCastGUID,activation = guid,nil
    local ok,recorded = pcall(History.success,guid,original,r,router)
    pcall(probe.success,original,ok and recorded)
    if not r or r.role ~= "main" or r.awaiting or not r.nav or r.pending or not fresh(r) or not r.state.once
        or not valid(r,"sendArrival") then return end
    if original and (original.ambiguous or original.main ~= r.token
        or original.nav ~= r.nav or original.revision ~= r.modeRevision) then
        report("Travel mode or party changed. Staying grouped for this trip.")
        return
    end
    r.cast = r.cast+1
    r.trip = {nav=r.nav,revision=r.modeRevision}
    r.awaiting = destination(r)
    r.expires,r.deadline = serverTime()+arrivalWindow,GetTime()+arrivalWindow
    local body = table.concat({"L",r.token,r.nav,r.modeRevision,r.cast,r.expires}," ")
    r.repeatAt,r.notice = GetTime()+2,body
    send(r,"sendArrival",body)
    return true
end

-- Always discard cached readiness before reopening the secure action.
local function recover(r)
    if not r.awaiting or not timedOut(r) then return false end
    interrupted = nil
    r.trip,r.awaiting,r.notice,r.repeatAt,r.state,r.pending = nil,nil,nil,nil,nil,nil
    report("Arrival unconfirmed. Still grouped. Checking travel readiness.")
    query(r)
    return true
end

local function poll()
    local now = GetTime()
    if departure then
        if solo(departure) then
            if route then reset() end
            if not departure.ready and now < departure.deadline then
                departure.ready = true
                report("Left party. Click Log out on this client or type /logout.")
            elseif not departure.ready then departure = nil end
        elseif departure.ready or now >= departure.deadline or not valid(route,"sendState") then
            departure = nil
            reset()
        end
        draw()
        return
    end
    reconcile()
    local r = route
    if r and r.role == "main" then
        if recover(r) then return draw() end
        if r.pending and timedOut(r.pending) then
            r.pending,r.state = nil,nil
            report("Mode unconfirmed. Checking the Navigator.")
            query(r)
        elseif not r.pending and now >= r.nextQuery then query(r) end
        if r.notice and timedOut(r) then
            r.repeatAt,r.notice = nil,nil
        elseif r.repeatAt and now >= r.repeatAt then
            r.repeatAt = nil
            send(r,"sendArrival",r.notice)
        end
    elseif r and r.flight then checkArrival(r,now) end
    draw()
end

local function event(key,...)
    if key == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(prefix)
        return
    elseif key == "PLAYER_LEAVING_WORLD" and route and route.awaiting then
        -- Suspend only a pending One-shot. Keep the original
        -- handle and notice, never a clickable action or cached readiness.
        route.loading,route.state,route.pending,route.repeatAt = true,nil,nil,nil
        panel:draw(nil)
        return
    elseif key == "PLAYER_LEAVING_WORLD" or key == "PLAYER_REGEN_DISABLED" then
        if route and route.awaiting then
            interrupted = {deadline=route.deadline,expires=route.expires}
        end
        travel:cancel()
        return
    elseif route and route.loading then
        if key ~= "PLAYER_ENTERING_WORLD" then return end
        local r = route
        r.loading = nil
        if api.InCombatLockdown() or not valid(r,"sendArrival") then
            travel:cancel()
            return
        end
        if recover(r) then return draw() end
        if r.notice then
            send(r,"sendArrival",r.notice)
        end
        r.notice = nil
        query(r)
        return
    elseif key == "CHAT_MSG_ADDON" then
        local tag = ...
        if (issecretvalue and issecretvalue(tag)) or tag ~= prefix then return end
        receive(...)
    elseif key == "UNIT_SPELLCAST_SUCCEEDED" then
        if not cast(...) then return end
    elseif key == "INCOMING_SUMMON_CHANGED" then
        -- Catch short-lived states between polls. Never count an event as
        -- a distance sample or trust its payload to select the peer.
        summonChanged(route)
        return
    elseif key == "BAG_UPDATE_DELAYED" or key == "BAG_UPDATE_COOLDOWN" then
        if not route or route.role ~= "main" then return end
    elseif key == "GROUP_ROSTER_UPDATE" or key == "UNIT_CONNECTION"
        or key == "PLAYER_ENTERING_WORLD" or key == "PLAYER_REGEN_ENABLED" then
        poll()
        return
    elseif key:match("^ZONE_CHANGED") or key == "PLAYER_UPDATE_RESTING"
        or key == "PLAYER_ALIVE" or key == "PLAYER_DEAD" or key == "PLAYER_UNGHOST" then
        if route and route.role == "navigator" then status(route) end
    else return end
    draw()
end

local taxiMapOpen,retryScan=false,false
local function flightMain()
    local db,id=enabled()
    return db and Database.identity(db,id)=="main"
end
local function observeFlights()
    if flightMain() then return Flights.observe() end
end
local function refreshFlights(retry)
    local ok,done,scan=pcall(observeFlights)
    pcall(Learning.scan,scan)
    retryScan=retry and ok and done==false
end
function travel:event(key,...)
    if key=="TAXIMAP_CLOSED" then
        pcall(Learning.close)
        taxiMapOpen,retryScan=false,false
        return
    elseif key=="TAXIMAP_OPENED" or key=="TAXI_NODE_STATUS_CHANGED" then
        if key=="TAXIMAP_OPENED" then taxiMapOpen=true end
        if taxiMapOpen then refreshFlights(true) end
        return
    elseif key=="PLAYER_LEAVING_WORLD" then
        taxiMapOpen,retryScan=false,false
        Learning.interrupt()
    elseif key=="PLAYER_DEAD" then
        Learning.interrupt()
    end
    pcall(probe.event,key,...)
    guarded(event,key,...)
end
function travel:tick(dt)
    elapsed = elapsed+dt
    if elapsed < .3 then return end
    elapsed = 0
    if retryScan and taxiMapOpen then refreshFlights(false) end
    if UnitOnTaxi then
        local ok,main=pcall(flightMain)
        if ok and main then Learning.tick(probe.nearHub) else Learning.interrupt() end
    end
    pcall(probe.sample)
    guarded(poll)
end

local function command(cmd)
    local db = enabled()
    if not db then report("Travel unavailable. Check /leycontrol status.") return end
    if cmd:match("^preview") then
        local key = cmd:match("^preview +(%a+)$")
        local kit = previews[key]
        if not kit then return report("Use /leycontrol preview with: "..table.concat(Preferences.sounds,", ")) end
        if not play(kit) then
            report(Preferences.soundNames[key].." preview unavailable. Try another sound in Settings.")
        end
        return
    elseif cmd == "move" or cmd == "reset" then panel:move(db,cmd=="reset")
    elseif cmd == "sound" then
        db.settings.sound = not db.settings.sound
        report(db.settings.sound and "Ready chime on." or "Ready chime off.")
    elseif cmd == "show" and route and route.role == "main" then
        if route.loading then return end
        if route.awaiting then
            recover(route)
        else
            route.sounded,route.state = nil,nil
            if not route.pending then query(route) end
        end
    elseif cmd == "once" or cmd == "stay" or cmd == "toggle" then
        local want
        if cmd ~= "toggle" then want = cmd=="once" end
        mode(want)
    end
    draw()
end

local destinations
function travel:command(cmd)
    if cmd=="teleports" or cmd=="teleports here" then
        local ok=pcall(function()
            local db,id=current()
            if not db or Database.identity(db,id)~="main" then
                return report("Teleport diagnostics require a registered Main.")
            end
            newMageTeleports().describe(cmd=="teleports here",report)
        end)
        if not ok then report("Teleport diagnostics unavailable.") end
        return true
    end
    if cmd=="walks stop" or cmd=="plan stop" then
        return true
    end
    local walk=cmd=="walks" or cmd:match("^walks%s")
    local plan=cmd=="plan" or cmd:match("^plan%s")
    local optimise=cmd=="optimisation" or cmd=="optimization" or cmd:match("^optimi[sz]ation%s")
    if walk or plan or optimise or cmd=="coverage" or cmd=="inns" or cmd=="closest" or cmd:match("^closest%s") then
        local ok=pcall(function()
            local db,id=current()
            if not db or Database.identity(db,id)~="main" then
                return report("Destination comparisons require a registered Main.")
            end
            destinations=destinations or newDestinations()
            if optimise then
                local query=cmd:match("^%S+%s*(.-)%s*$")
                return destinations.coverage.optimisation.describe(db,id,read(UnitFactionGroup("player")),query,report)
            end
            -- Fixed-point paths lack verifiable floor and terrain evidence.
            -- Never send saved coordinates or fall back to a partial ranking.
            if walk then
                return report("Ground routes unavailable. Terrain cannot be verified. Use /ley closest for straight-line distances.")
            end
            if plan then
                local mode=cmd:sub(5):match("^%s*(.-)%s*$")
                if mode=="walks" or mode:match("^walks%s") then
                    return report("Ground routes unavailable. Terrain cannot be verified. Use /ley plan for straight-line placements.")
                end
                local side=read(UnitFactionGroup("player"))
                local trial=mode=="mage" or mode:match("^mage%s")~=nil
                if trial then mode=mode:sub(5):match("^%s*(.-)%s*$") end
                if mode=="favorites" then mode="favourites" end
                return destinations.planning.describe(db,id,side,mode,report,trial)
            end
            if cmd=="coverage" then
                local side=read(UnitFactionGroup("player"))
                return destinations.coverage.describe(db,id,side,report)
            end
            if cmd=="inns" then
                local catalogue=destinations.rested()
                if not catalogue then return report("Inn catalogue unavailable.") end
                local side=read(UnitFactionGroup("player"))
                catalogue.describe(side,report)
                return Directory.rest.describe(db,id,side,catalogue,report)
            end
            destinations.describe(db,id,cmd:sub(8):match("^%s*(.-)%s*$"),report)
        end)
        if not ok then report("Destination comparison unavailable.") end
        return true
    end
    if cmd=="flights" then
        local ok=pcall(function()
            if flightMain() then Flights.describe(report) Learning.describe(report)
            else report("Flight discovery is available on a registered Main.") end
        end)
        if not ok then report("Flight diagnostics unavailable.") end
        return true
    end
    if cmd=="probe" or cmd=="probe on" or cmd=="probe off" or cmd=="estimate"
        or cmd=="estimate last" or cmd=="estimate detail" or cmd=="estimate off" then
        local ok = pcall(probe.command,cmd,route)
        if not ok then report("Journey diagnostics unavailable.") end
        return true
    end
    if cmd ~= "preview" and not cmd:match("^preview ") and not
        ({move=true,reset=true,sound=true,show=true,stay=true,once=true,toggle=true})[cmd] then return false end
    guarded(command,cmd)
    return true
end

return travel
