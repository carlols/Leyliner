-- Local annotations and the last accepted place. Never consulted by routing.
local Directory = {limits={label=42,nick=24,note=120}}
local live, nextAge
local collecting,pending=false,nil
Directory.positionRevision=0

function Directory.isCollecting()
    return collecting
end

function Directory.collection(on)
    Directory.positionRevision=Directory.positionRevision+1
    collecting,pending=on==true,nil
    if Directory.rest then Directory.rest.reset() end
    Directory.dirty=true
end

local function seconds()
    local ok,t = pcall(GetServerTime)
    if ok and not (issecretvalue and issecretvalue(t)) and type(t)=="number"
        and t>0 and t<2^32 and t%1==0 then return t end
end

-- Lua 5.1 has no utf8 library. Reject broken sequences, overlong encodings,
-- surrogates, control characters and WoW escape sequences in both sources.
local function clean(s,limit)
    if (issecretvalue and issecretvalue(s)) or type(s)~="string" or #s>limit*4
        or s:find("[%c|]") then return end
    local i,count = 1,0
    while i<=#s do
        count=count+1
        if count>limit then return end
        local b=s:byte(i)
        local n=0
        if b>=128 then
            if b<194 or b>244 then return end
            n=b<224 and 1 or b<240 and 2 or 3
            for j=1,n do
                local c=s:byte(i+j)
                if not c or c<128 or c>191 then return end
            end
            local c=s:byte(i+1)
            if b==194 and c<160 or b==224 and c<160 or b==237 and c>=160
                or b==240 and c<144 or b==244 and c>=144 then return end
        end
        i=i+1+n
    end
    return s:match("^%s*(.-)%s*$")
end

Directory.clean = clean

function Directory.writable()
    local db=FlowNavTravelDirectory
    return db==nil or type(db)=="table" and db.version==1 and type(db.mains)=="table"
end

local function bucket(id,create)
    local db=FlowNavTravelDirectory
    if db==nil and create then
        db={version=1,mains={}}
        FlowNavTravelDirectory=db
    end
    if not db or not Directory.writable() then return end
    local links=db.mains[id]
    if type(links)=="table" then return links end
    if create then db.mains[id]={} return db.mains[id] end
end

-- Additive v1 field. Copy only validated data so edits cannot promote a
-- malformed saved point, or associate it with a different reported place.
local function savedPoint(p,place,time)
    if type(p)~="table" or p.place~=place or type(p.map)~="number"
        or not (p.map>0 and p.map<2^31 and p.map%1==0)
        or type(p.time)~="number" or not (p.time>0 and p.time<=time and p.time%1==0)
        or type(p.x)~="number" or not (p.x>=0 and p.x<=1)
        or type(p.y)~="number" or not (p.y>=0 and p.y<=1)
        or (p.x==0 and p.y==0) then return end
    return {map=p.map,x=p.x,y=p.y,place=place,time=p.time}
end

Directory.links=bucket

local function record(id,peer)
    local links=bucket(id)
    local old=links and links[peer]
    local entry={}
    if type(old)=="table" then
        for key,max in pairs(Directory.limits) do entry[key]=clean(old[key],max) end
        entry.favourite=old.favourite==true
        local t=old.time
        if type(t)=="number" and t>0 and t%1==0 and t<2^32
            and type(old.place)=="string" and #old.place<=100 then
            local place=clean(old.place,100)
            if place and place~="" then
                entry.place,entry.time=place,t
                entry.point=savedPoint(old.point,place,t)
            end
        end
    end
    return entry
end

function Directory.stop()
    pending=nil
    if Directory.rest then Directory.rest.stop() end
    if live then live=nil Directory.dirty=true end
end

-- Resolve a localized display name on demand. Saved map
-- metadata can outlive a client update. Keep the ID as a fallback.
function Directory.mapName(id)
    local ok,name=pcall(function()
        local info=C_Map.GetMapInfo(id)
        if info and info.mapID==id then return clean(info.name,100) end
    end)
    if ok and name and name~="" then return name end
    return "Map "..id
end

local function observe(route,sample,entry,place,now)
    local prior=pending
    pending=nil
    if entry.place~=place or (entry.point and entry.point.time>now) then entry.point=nil end
    if not collecting then return end
    local ok,p,conflict=pcall(sample,route.peer,entry.point)
    if not ok or not p then return end
    if conflict then entry.point=nil end
    local at=GetTime()
    if prior and prior.route==route and prior.nav==route.nav and prior.place==place
        and prior.version+1==route.version and at<prior.deadline and now>=prior.time
        and prior.map==p.map and prior.c==p.c and (prior.x-p.x)^2+(prior.y-p.y)^2<=30^2 then
        -- Bursts of status packets in a single frame are one observation.
        if at-prior.at>=1 then
            entry.point=savedPoint({map=p.map,place=place,time=now,
                x=math.floor(p.u*10000+.5)/10000,y=math.floor(p.v*10000+.5)/10000},place,now)
        else
            prior.version=route.version
            pending=prior
            return
        end
    end
    pending={route=route,nav=route.nav,version=route.version,deadline=route.state.untilTime,
        place=place,map=p.map,c=p.c,x=p.x,y=p.y,at=at,time=now}
end

function Directory.report(route,sample)
    local state=route.state
    local place=clean(state.loc,100)
    local now=seconds()
    if not now or not place or place=="" or #state.loc>100 then return Directory.stop() end
    local links=bucket(route.id,true)
    if not links then return Directory.stop() end
    local entry=record(route.id,route.peer)
    local prior=entry.point
    observe(route,sample,entry,place,now)
    local p=entry.point
    -- observe replaces the point on confirmation, even at the same spot.
    local confirmed=p~=nil and p~=prior
    entry.restSite=type(links[route.peer])=="table" and links[route.peer].restSite or nil
    if Directory.rest then pcall(Directory.rest.observe,route,entry,confirmed,now) end
    if (prior and not p) or (confirmed and (not prior or prior.map~=p.map or prior.x~=p.x or prior.y~=p.y)) then
        Directory.positionRevision=Directory.positionRevision+1
    end
    if not live or live.route~=route or live.state.untilTime<=GetTime() or entry.place~=place
        or live.confirmed~=confirmed or (prior and not p)
        or (confirmed and (not prior or prior.map~=p.map or prior.x~=p.x or prior.y~=p.y)) then
        Directory.dirty=true
    end
    entry.place,entry.time=place,now
    links[route.peer]=entry
    live={route=route,state=state,confirmed=confirmed}
    Directory.timestampChanged=true
end

function Directory.remove(id,peer)
    Directory.positionRevision=Directory.positionRevision+1
    if Directory.rest then Directory.rest.reset() end
    local links=bucket(id)
    if links then links[peer]=nil end
    if live and live.route.id==id and live.route.peer==peer then Directory.stop() end
end

function Directory.update(id,peer,action,values)
    local e=record(id,peer)
    if action=="forget" then
        Directory.positionRevision=Directory.positionRevision+1
        if Directory.rest then Directory.rest.reset() end
        e.place,e.time,e.point=nil,nil,nil
        if live and live.route.id==id and live.route.peer==peer then Directory.stop() end
    elseif action=="star" then e.favourite=not e.favourite
    elseif action=="save" then
        for key,max in pairs(Directory.limits) do
            local value=clean(values[key],max)
            if not value then return false end
            e[key]=value~="" and value or nil
        end
    else return false end
    local links=bucket(id,true)
    if not links then return false end
    if action~="forget" and type(links[peer])=="table" then e.restSite=links[peer].restSite end
    links[peer]=e
    return true
end

local function current()
    return live and live.route.state==live.state and GetTime()<live.state.untilTime
end

function Directory.changed(details)
    if live and not current() then Directory.stop() end
    if Directory.dirty or (details and Directory.timestampChanged) or not nextAge or GetTime()>=nextAge then
        Directory.dirty=nil
        Directory.timestampChanged=nil
        if not nextAge or GetTime()>=nextAge then nextAge=GetTime()+60 end
        return true
    end
end

local function age(dt)
    local size=dt>=86400 and 86400 or dt>=3600 and 3600 or 60
    local unit=size==86400 and "day" or size==3600 and "hour" or "minute"
    local n=math.floor(dt/size)
    return n==0 and "under a minute ago" or n.." "..unit..(n==1 and "" or "s").." ago"
end

function Directory.read(id,peer,party)
    local e=record(id,peer)
    local now=seconds()
    if not collecting then e.point=nil end
    if not e.time or not now or now<e.time then
        e.point=nil
        e.place,e.time=nil,nil
        e.text=party and "Waiting for location" or "Location unknown"
    elseif party and current() and live.route.id==id and live.route.peer==peer then
        e.age,e.fresh="Just reported",true
        e.text=e.place.." · "..e.age
    else
        e.age=age(now-e.time)
        e.text="Last known · "..e.place.." · "..e.age
    end
    if e.point then
        e.zone=Directory.mapName(e.point.map)
        e.pointSeconds=now-e.point.time
        e.pointAgeText=age(e.pointSeconds)
        if e.point.time<e.time or (e.fresh and not live.confirmed) then
            e.pointAge="Saved "..e.pointAgeText
        end
    end
    return e
end

return Directory
