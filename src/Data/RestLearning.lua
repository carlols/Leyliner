-- One local observation per existing directory link. Never used for consent.
local links=...
local _,_,world=newProximity()
local rest={}
local enabled,previous,fresh,epoch=false,nil,nil,0

function rest.stop()
    previous,fresh=nil,nil
end

function rest.reset()
    rest.stop()
    epoch=epoch+1
end

function rest.enable(on)
    Directory.positionRevision=Directory.positionRevision+1
    enabled=on==true
    rest.reset()
end

local function active()
    return enabled and Directory.isCollecting()
end

local function faction(s)
    return s=="Alliance" or s=="Horde"
end

local function side(peer)
    local a,b=UnitFactionGroup("player"),UnitFactionGroup("party1")
    if faction(a) and a==b and UnitGUID("party1")==peer then return a end
end

local function nearby(a,b)
    return a and b and a.c==b.c and (a.x-b.x)^2+(a.y-b.y)^2<=30^2
end

local function read(p,s,now)
    if type(p)~="table" or p.version~=1 or not faction(s) or p.faction~=s
        or type(p.map)~="number" or not (p.map>0 and p.map<2^31 and p.map%1==0)
        or type(p.time)~="number" or not (p.time>0 and p.time<=now and p.time%1==0)
        or type(p.travel)~="boolean" then return end
    local w=world(p)
    if w and (w.c==0 or w.c==1) then return w end
end

function rest.observe(r,entry,confirmed,now)
    local prior=previous
    rest.stop()
    if not active() or r.role~="main" or not r.state.rest then return rest.reset() end
    local s=side(r.peer)
    if not s then return rest.reset() end
    local at=GetTime()
    previous={route=r,nav=r.nav,version=r.version,side=s,at=at,deadline=r.state.untilTime}
    -- Directory has already checked consecutive reports, GUID, place,
    -- zone, projection, movement and the server clock.
    if not prior or prior.route~=r or prior.nav~=r.nav or prior.side~=s
        or prior.version+1~=r.version or at>=prior.deadline then return end
    if at-prior.at<1 then previous.at=prior.at return end
    if not confirmed then return end
    local p,old=entry.point,entry.restSite
    local w=world(p)
    if not w or (w.c~=0 and w.c~=1) then return end
    if old~=nil and (type(old)~="table" or old.version~=1) then return end
    local priorWorld=read(old,s,now)
    if old and old.map==p.map and old.faction==s and not priorWorld then return end
    local same=priorWorld and old.map==p.map and nearby(priorWorld,w)
    -- Anchor a placement to its first sample. Never walk travel evidence
    -- across a town through a sequence of small coordinate changes.
    if not same then
        Directory.positionRevision=Directory.positionRevision+1
        old={version=1,map=p.map,x=p.x,y=p.y,faction=s,travel=false}
        entry.restSite=old
    end
    old.time=now
    fresh={route=r,state=r.state,point=old,world=same and priorWorld or w}
end

function rest.freeze(r,target)
    if not active() or not fresh or fresh.route~=r or fresh.state~=r.state
        or not r.state.rest or GetTime()>=r.state.untilTime or not target
        or target.map~=fresh.point.map or not nearby(fresh.world,target)
        or side(r.peer)~=fresh.point.faction then return end
    return {id=r.id,peer=r.peer,epoch=epoch,point=fresh.point}
end

-- One-shot may disband before the verified arrival. Only upgrade the
-- original, still retained record. Never recreate a forgotten location.
function rest.arrive(snapshot)
    if not snapshot or not active() or epoch~=snapshot.epoch then return end
    local rows=links(snapshot.id)
    local row=rows and rows[snapshot.peer]
    if row and row.restSite==snapshot.point and not row.restSite.travel then
        row.restSite.travel=true
        Directory.positionRevision=Directory.positionRevision+1
    end
end

function rest.forRoster(roster,id,s,catalogue)
    local result={}
    if not active() or not faction(s) then return result end
    local now=GetServerTime()
    local saved=links(id) or {}
    for _,link in ipairs(roster) do
        local row=saved[link.peer]
        local p=type(row)=="table" and row.restSite
        local w=read(p,s,now)
        if w then
            result[#result+1]={map=p.map,x=p.x,y=p.y,time=p.time,faction=s,world=w,
                confidence=p.travel and "travel" or "rest",site=catalogue.match(p,w)}
        end
    end
    return result
end

function rest.list(db,id,s,catalogue)
    return rest.forRoster(Database.links(db,id),id,s,catalogue)
end

function rest.describe(db,id,s,catalogue,report)
    if not active() then return report("Rested location learning paused.") end
    local rows=rest.list(db,id,s,catalogue)
    local travel,localOnly,unknown=0,0,0
    for _,p in ipairs(rows) do
        if p.confidence=="travel" then travel=travel+1 end
        if p.site=="local" then localOnly=localOnly+1
        elseif not p.site then unknown=unknown+1 end
    end
    report(("Rest confirmed: %d / travel confirmed: %d / local only: %d / unresolved: %d")
        :format(#rows-travel,travel,localOnly,unknown))
end

return rest
