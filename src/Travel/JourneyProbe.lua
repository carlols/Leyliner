-- Development only. Observe one Main journey at a time. No messages to
-- other clients or decisions about travel or party membership.
local report,window = ...
local probe = {}
local prepared,click,trip,last

local function readable(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function number(v)
    v = readable(v)
    if type(v)=="number" and v > -2^53 and v < 2^53 then return v end
end

local function coords(v)
    if not readable(v) then return end
    local x,y = v:GetXY()
    return number(x),number(y)
end

local function world(map,pos)
    local continent,v = C_Map.GetWorldPosFromMapPos(map,pos)
    local x,y = coords(v)
    if number(continent) and x and y then return continent,x,y end
end

local function lookup(unit)
    local map = number(C_Map.GetBestMapForUnit(unit))
    if not map or map<=0 or map%1~=0 then return end
    local pos = C_Map.GetPlayerMapPosition(map,unit)
    local x,y = coords(pos)
    if not x or not y or x<0 or y<0 or x>1 or y>1 or (x==0 and y==0) then return end
    local ok,c,wx,wy = pcall(world,map,pos)
    if ok and c then return {map=map,c=c,x=wx,y=wy,u=x,v=y} end
    return {map=map}
end

local function point(unit)
    local ok,p = pcall(lookup,unit)
    if ok then return p end
end

local function label(p)
    if not p then return "unavailable" end
    return "map "..p.map..(p.c and "" or " (no world position)")
end

local function endpoints()
    local a,b = point("player"),point("party1")
    local relation = "continent unknown"
    if a and a.c and b and b.c then
        relation = a.c==b.c and "same continent" or "cross-continent"
    end
    return a,b,label(a).." to "..label(b).." ("..relation..")"
end

local function distance(a,b)
    if a and b and a.c and a.c==b.c then
        return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    end
end

-- Called only from an accepted status report. Never infer a precise point
-- from the peer's label or from a continent map during a loading screen.
function probe.directoryPoint(peer,old)
    if readable(UnitGUID("party1"))~=peer then return end
    local p=point("party1")
    if not p or not p.c or not Enum or not Enum.UIMapType then return end
    local info=readable(C_Map.GetMapInfo(p.map))
    if not info or number(info.mapID)~=p.map or not Enum.UIMapType.Zone
        or readable(info.mapType)~=Enum.UIMapType.Zone then return end
    local conflict=false
    if old then
        if old.map~=p.map then conflict=true
        else
            local c,x,y=world(old.map,CreateVector2D(old.x,old.y))
            if not c then return end
            conflict=c~=p.c or (x-p.x)^2+(y-p.y)^2>30^2
        end
    end
    if readable(UnitGUID("party1"))==peer then return p,conflict end
end

function probe.nearHub(map,id)
    local here=point("player")
    if not here or not here.c then return false end
    for _,node in ipairs(C_TaxiMap.GetTaxiNodesForMap(map)) do
        if number(node.nodeID)==id and readable(node.position) then
            local c,x,y=world(map,node.position)
            return c==here.c and (x-here.x)^2+(y-here.y)^2<=60^2
        end
    end
    return false
end
local settling,version=nil,History.resetVersion

local function syncReset()
    if version~=History.resetVersion then
        prepared,trip,click,last,settling=nil,nil,nil,nil,nil
        version=History.resetVersion
    end
end

local function server()
    local ok,s = pcall(GetServerTime)
    if ok then return number(s) end
end

local function area()
    local ok,s = pcall(GetSubZoneText)
    if ok and type(readable(s))=="string" and s~="" then return s end
    ok,s = pcall(GetZoneText)
    if ok and type(readable(s))=="string" and s~="" then return s end
end

-- Keep an availability summary from the first accepted report. The live
-- click gets fresh endpoints even when a party has been idle for minutes.
function probe.prepare(r)
    if r.role~="main" or not r.state or r.pending or r.awaiting then return end
    if prepared and prepared.token==r.token and prepared.nav==r.nav then return end
    local _,_,summary = endpoints()
    prepared = {token=r.token,nav=r.nav,summary=summary}
end

function probe.capture(a,r)
    syncReset()
    if a.ambiguous or not a.history then click=nil return end
    if click and click.snapshot==a.history then return end -- button down/up
    probe.prepare(r)
    local origin,target,summary = endpoints()
    click = {snapshot=a.history,start=GetTime(),server=server(),origin=origin,target=target,
        mode=r.state.once and "One-shot" or "Stay grouped",summary=summary,
        initial=prepared and prepared.summary,area=area(),destination=r.state.loc}
    click.rest=Directory.rest.freeze(r,target)
end

local function finish(reason,sample,matched)
    local t = trip
    trip = nil
    local timing = "Elapsed time unavailable"
    local measured
    if sample then
        local elapsed = sample.time-t.start
        local delta = t.server and sample.server and sample.server-t.server
        timing = (sample.entryOnly and "Click to world entry %.2fs" or "Click to first sample %.2fs"):format(elapsed)
        if delta then
            timing = timing..(" / server %.0fs"):format(delta)
            if math.abs(elapsed-delta)>2 then timing=timing.." (clock mismatch)"
            elseif elapsed>0 and matched and t.summon=="accepted" then measured=elapsed end
        else timing=timing.." / server unavailable" end
    end
    local after = sample and area()
    local match = after and t.destination~="" and (after==t.destination and "yes" or "no") or "unknown"
    local changed = after and t.area and (after~=t.area and "yes" or "no") or "unknown"
    last = {t.mode.." - "..reason, "First report: "..(t.initial or "unavailable"),
        "Click: "..t.summary, "After: "..label(sample and sample.point)
        .." / world transition: "..(t.entered and ("%.2fs"):format(t.entered-t.left) or "unobserved")
        .." / summon: "..(t.summon or "unobserved"),
        "Area changed: "..changed.." / matches Navigator report: "..match, timing}
    settling=nil
    if matched then
        settling={map=t.target.map,destination=t.destination,at=sample.time}
    end
    if measured and version==History.resetVersion then
        pcall(Directory.rest.arrive,t.rest)
        pcall(Learning.passage,t.origin,t.target,measured)
    end
end

function probe.success(a,recorded)
    local pending = click
    click,prepared = nil,nil
    if trip then finish("Overlapping activations") return end
    if not recorded or not pending or not a or pending.snapshot~=a.history then return end
    pending.snapshot=nil
    trip,settling = pending,nil
end

local function expired(t,now)
    local s = server()
    return now<t.start or now-t.start>=window or
        (s and t.server and (s<t.server or s-t.server>=window))
end

-- Diagnostic thresholds only. Never feed these observations to One-shot.
function probe.sample()
    syncReset()
    local now = GetTime()
    if click and now>=click.snapshot.deadline then click=nil end
    if settling then
        local p=point("player")
        local delay=now-settling.at
        if delay>6 then
            last[7]="Map and area unresolved within 6s."
            settling=nil
        elseif p and p.map==settling.map and area()==settling.destination then
            last[7]=("Map %d and area agree at +%.2fs."):format(p.map,delay)
            settling=nil
        end
    end
    local t = trip
    if not t or t.loading then return end
    if expired(t,now) then finish("Timed out",t.first) return end
    local p = point("player")
    local d = distance(p,t.target)
    local moved = distance(p,t.origin)
    local changed = p and p.c and t.origin and t.origin.c and
        (p.c~=t.origin.c or (moved and moved>30))
    -- If the remote point was unreadable we can still learn about loading
    -- and timing. A transition alone can never produce a proximity match.
    if not p or not p.c then
        if t.entered and now-t.entered>=3 then
            finish("Position unavailable after loading",{point=p,time=t.entered,server=t.entryServer,entryOnly=true})
        end
        t.first=nil
        return
    end
    if not (t.entered or (changed and d and d<=20)) then
        t.first=nil
        return
    end
    local drift = t.first and distance(p,t.first.point)
    if not drift or drift>10 then
        t.first={point=p,time=now,server=server()}
        return
    end
    if now-t.first.time<.25 then return end
    local firstDistance = distance(t.first.point,t.target)
    if changed and d and d<=20 and firstDistance and firstDistance<=20 and t.summon~="pending" then
        finish(("Destination match (~%.0f yd)"):format(firstDistance),t.first,true)
    elseif t.entered and now-t.entered>=3 then
        finish("Arrival inconclusive",t.first)
    end
end

function probe.event(key)
    if key=="PLAYER_LEAVING_WORLD" or key=="PLAYER_REGEN_DISABLED" then
        settling=nil
    end
    local t = trip
    if not t then return end
    if key=="PLAYER_LEAVING_WORLD" then
        if t.entered then finish("Multiple world transitions") return end
        t.loading,t.left,t.first = true,GetTime(),nil
    elseif key=="PLAYER_ENTERING_WORLD" and t.loading then
        t.loading,t.entered,t.entryServer = false,GetTime(),server()
        probe.sample()
    elseif key=="INCOMING_SUMMON_CHANGED" then
        local s = number(C_IncomingSummon.IncomingSummonStatus("player"))
        if s==3 then t.summon="declined" finish("Summon declined")
        elseif s==2 then t.summon="accepted"
        elseif s==1 then t.summon="pending" end
    elseif key=="PLAYER_DEAD" or key=="PLAYER_REGEN_DISABLED" then
        finish("Interrupted")
    end
end

function probe.command(cmd,r)
    syncReset()
    if cmd:match("^estimate") then
        return report("Time estimates unavailable. Terrain cannot be verified.")
    end
    if cmd=="probe off" then
        settling=nil
        probe.enabled,prepared,last = false,nil,nil
        return report("Journey diagnostics off. Diagnostic output cleared.")
    end
    if cmd=="probe on" then
        probe.enabled=true
        report("Journey diagnostics on for this session. Use /leycontrol probe after travel.")
    end
    if not probe.enabled then return report("Journey diagnostics off. Use /leycontrol probe on.") end
    if trip then return report("Journey diagnostics: waiting for arrival.") end
    if last then
        for _,line in ipairs(last) do report(line) end
    elseif r and r.role=="main" and r.state and GetTime()<r.state.untilTime then
        probe.prepare(r)
        if prepared then report("First report: "..prepared.summary) end
    else report("Waiting for a registered Navigator on the Main.") end
end

return probe
