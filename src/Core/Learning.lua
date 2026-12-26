-- Per-character calibration for diagnostics. Keep positions and pending
-- selections in memory only. Never invoke a taxi action or alter its result.
local L={revision=0}
local offers,closed,hooked,ride,last,available
local mount,recorded
local function read(v)
    if issecretvalue and issecretvalue(v) then error("restricted") end
    return v
end
local function within(n,lo,hi)
    return type(n)=="number" and n>=lo and n<=hi
end
local function data(write)
    if write and FlowNavTravelLearning==nil then
        FlowNavTravelLearning={version=1,times={},paths={},samples={}}
    end
    local db=FlowNavTravelLearning
    if type(db)=="table" and db.version==1 and type(db.times)=="table"
        and type(db.paths)=="table" and type(db.samples)=="table" then return db end
end
local function append(row,value)
    if #row>=5 then table.remove(row,1) end
    row[#row+1]=value
    L.revision=L.revision+1
end
local function median(row,lo,hi,minimum,tolerance)
    if type(row)~="table" or #row>5 then return nil,0 end
    local copy={}
    for i=1,#row do
        if not within(row[i],lo,hi) then return nil,0 end
        copy[i]=row[i]
    end
    local n=#copy
    if n<minimum then return nil,n end
    table.sort(copy)
    local mid=(copy[math.ceil(n/2)]+copy[math.floor(n/2)+1])/2
    local agrees=0
    for _,v in ipairs(copy) do
        if math.abs(v-mid)<=mid*tolerance then agrees=agrees+1 end
    end
    if agrees>=minimum then return mid,n end
    return nil,n
end
local function sample(key,value)
    local db=data(true)
    if not db then return end
    local row=db.samples[key] or {}
    if type(row)~="table" or #row>5 then return end
    append(row,value)
    db.samples[key]=row
end
function L.value(key)
    local db=data()
    local row=db and db.samples[key]
    if key=="mount" then return median(row,10,14.1,3,.04) end
    return median(row,1,20,3,.35)
end
function L.passage(origin,target,seconds)
    if origin and target and origin.c and target.c and within(seconds,1,20) then
        sample(origin.c==target.c and "localTrip" or "crossing",seconds)
    end
end
function L.perk()
    local known=C_SpellBook and C_SpellBook.IsSpellKnown
    if not known then return end
    local ok,v=pcall(known,1225490)
    if ok and not (issecretvalue and issecretvalue(v)) then
        if v==true then return "perk" elseif v==false then return "base" end
    end
end
local function pair(a,b) return a..">"..b end
function L.duration(a,b,perk)
    local db=data()
    if not db or not perk or Flights.connection(a,b)~=true then return end
    local key=pair(a,b)
    local row=db.times[key]
    if type(row)=="table" and type(row.path)=="string" and row.path==db.paths[key] then
        return median(row[perk],5,1800,2,.08)
    end
end

-- Resolve a complete ordered itinerary while slot indices still exist.
local function itinerary(scan,slot)
    local count=read(GetNumRoutes(slot))
    if not within(count,1,32) or count%1~=0 then return end
    local path,seen={scan.origin},{[scan.origin]=true}
    for i=1,count do
        local a=scan.slots[read(TaxiGetNodeSlot(slot,i,true))]
        local b=scan.slots[read(TaxiGetNodeSlot(slot,i,false))]
        if a~=path[i] or not b or seen[b] then return end
        path[i+1],seen[b]=b,true
    end
    if path[#path]==scan.slots[slot] then return table.concat(path,">") end
end
local function selected(slot)
    if not offers or (closed and GetTime()-closed>.2) then return end
    local item=offers[read(slot)]
    offers=nil
    last="No complete itinerary for selection."
    if not item then return end
    item.perk=L.perk()
    if not item.perk then last="Frequent Flier state unknown." return end
    ride=item
    ride.selected=GetTime()
    last="Waiting for takeoff."
end
function L.scan(scan)
    offers,closed,available=nil,nil,nil
    if not scan or not GetNumRoutes or not TaxiGetNodeSlot then return end
    if not hooked and hooksecurefunc then
        hooked=pcall(hooksecurefunc,"TakeTaxiNode",function(slot) pcall(selected,slot) end)
    end
    local db=data(true)
    if not db then return end
    local nextOffers={}
    available=0
    for slot,id in pairs(scan.slots) do
        if scan.changes[id] then
            local ok,path=pcall(itinerary,scan,slot)
            local key=pair(scan.origin,id)
            if ok and path then
                db.paths[key]=path
                available=available+1
                nextOffers[slot]={path=path,key=key,id=id,map=scan.map}
            else
                db.paths[key]=nil
            end
        end
    end
    offers=nextOffers
end
function L.close()
    -- Some clients close the map synchronously before the secure post-hook.
    closed=GetTime()
end
function L.interrupt()
    if ride then last="Interrupted flight discarded." end
    ride,offers,mount,closed=nil,nil,nil,nil
end
local function stop(reason)
    last,ride=reason,nil
end
local function sampleCount(n)
    return n..(n==1 and " sample" or " samples")
end
local function landed(r,now,near)
    if not r.landed then r.landed=now end
    if now-r.landed>2 then return stop("Landing did not match destination.") end
    if not near(r.map,r.id) then return end
    local duration=r.landed-r.start
    if not within(duration,5,1800) or math.abs(read(GetServerTime())-r.server-duration)>2
        or r.perk~=L.perk() then return stop("Timing or perk state uncertain.") end
    local db=data()
    if not db or db.paths[r.key]~=r.path then return stop("Itinerary changed.") end
    local row=db.times[r.key]
    if type(row)~="table" or row.path~=r.path then row={path=r.path} end
    local samples=row[r.perk] or {}
    if type(samples)~="table" or #samples>5 then return stop("Timing data unavailable.") end
    append(samples,duration)
    row[r.perk],db.times[r.key]=samples,row
    stop(("%s / %.1fs / %s / %s"):format(r.path,duration,r.perk,sampleCount(#samples)))
end
local function tick(now,near)
    if closed and now-closed>.2 then offers,closed=nil,nil end
    local taxi=read(UnitOnTaxi("player"))
    if ride then
        if now<ride.selected or now-ride.selected>1810 or
            (ride.tick and now-ride.tick>3) then return stop("Timing gap. Flight discarded.") end
        ride.tick=now
        if not ride.start and now-ride.selected>8 then return stop("No takeoff observed.") end
        if taxi then
            if ride.landed then return stop("Interrupted landing.") end
            if not ride.start then
                ride.start,ride.server=now,read(GetServerTime())
                last="Flight in progress."
            end
        elseif ride.start then landed(ride,now,near) end
        return
    end
    if taxi or not IsMounted or not read(IsMounted()) then mount,recorded=nil,nil return end
    if recorded then return end
    local speed,limit=GetUnitSpeed("player")
    if (IsFlying and read(IsFlying())) or read(IsSwimming()) or read(IsFalling())
        or (UnitInVehicle and read(UnitInVehicle("player")))
        or not within(read(limit),10,14.1) or not within(read(speed),limit-.2,limit+.2) then
        mount=nil
        return
    end
    if not mount or mount.speed~=limit or now-mount.tick>1 then
        mount={speed=limit,start=now}
    end
    mount.tick=now
    if now-mount.start>=2 then
        sample("mount",limit)
        recorded=true
    end
end
function L.tick(near)
    if not pcall(tick,GetTime(),near) then L.interrupt() end
end
function L.describe(report)
    report("Flight timing: "..(last or (hooked and "ready" or "waiting for a supported flight map")))
    if available then report("Complete itineraries on last scan: "..available) end
    local db=data()
    if not db and FlowNavTravelLearning~=nil then return report("Calibration data unavailable.") end
    local count,ready=0,0
    local perk=L.perk()
    for key,row in pairs(db and db.times or {}) do
        if type(row)=="table" then
            count=count+1
            if perk and row.path==db.paths[key] and median(row[perk],5,1800,2,.08) then ready=ready+1 end
        end
    end
    report(("Timed itineraries: %d / consistent at current speed: %d / Frequent Flier: %s"):format(
        count,ready,perk=="perk" and "known" or perk=="base" and "not detected" or "unknown"))
    for _,v in ipairs({{"mount","Ground mount","yd/s"},{"localTrip","Same continent","s"},
        {"crossing","Cross-continent","s"}}) do
        local value,count=L.value(v[1])
        report(("%s: %s / %s"):format(v[2],sampleCount(count),value and ("%.1f %s"):format(value,v[3]) or "learning"))
    end
end
return L
