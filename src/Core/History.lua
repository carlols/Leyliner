-- Passive Main-side cast accounting. No UI, messages or travel decisions.
local History = {resetVersion=0}
local seen = {} -- Local spell GUIDs only, discarded on reload.
History.limits = {50,100,250,500}
local limits = {}
for _,n in ipairs(History.limits) do limits[n]=true end

local function place(value)
    local s = Directory.clean(value,100)
    if s and s ~= "" then return s end
end

local function origin()
    local ok,zone = pcall(GetZoneText)
    if ok then return place(zone) end
end

function History.capture(a,r)
    -- Down and up can both reach PreClick. Keep the first snapshot while
    -- its report is fresh. A later retry can replace expired metadata.
    if a.ambiguous or (a.history and GetTime() < a.history.deadline) then return end
    a.history = {id=r.id,peer=r.peer,name=Directory.clean(r.name,100),
        origin=origin(),destination=place(r.state.loc),once=r.state.once,
        deadline=r.state.untilTime}
end

local function count(n)
    return type(n)=="number" and n>=0 and n%1==0 and n<2^53
end

local function increment(old,once)
    if old==nil then old={oneShot=0,stayGrouped=0} end
    if type(old)~="table" or not count(old.oneShot) or not count(old.stayGrouped) then return end
    return {oneShot=old.oneShot+(once and 1 or 0),
        stayGrouped=old.stayGrouped+(once and 0 or 1)}
end

local function store(s,stamp)
    local db=FlowNavTravelHistory
    if db==nil then db={version=1,mains={}} end
    if type(db)~="table" or db.version~=1 or type(db.mains)~="table" then return end
    local main=db.mains[s.id]
    if main==nil then main={peers={},rows={},limit=100} end
    if type(main)~="table" or type(main.peers)~="table" or type(main.rows)~="table"
        or not limits[main.limit] or #main.rows>500 then return end
    local total=increment(main.total,s.once)
    local peer=increment(main.peers[s.peer],s.once)
    if not total or not peer then return end
    -- Retain the latest name for unlinked peers. Personal details remain
    -- in the directory. Total casts are the sum of the two mode counts.
    peer.name=s.name
    local rows={{time=stamp,peer=s.peer,origin=s.origin,destination=s.destination,once=s.once}}
    for i=1,math.min(#main.rows,main.limit-1) do rows[i+1]=main.rows[i] end
    main.total,main.peers[s.peer],main.rows=total,peer,rows
    db.mains[s.id]=main
    FlowNavTravelHistory=db
    History.changed=true
    return rows[1]
end

function History.success(guid,a,r,router)
    if type(guid)~="string" or guid=="" or #guid>128 or seen[guid] then return end
    seen[guid]=true
    local s=a and a.history
    if not s or a.ambiguous or not r or r.role~="main" or r.pending or r.awaiting
        or s.id~=r.id or s.peer~=r.peer or a.main~=r.token or a.nav~=r.nav
        or a.revision~=r.modeRevision or not r.state or s.once~=r.state.once
        or GetTime()>=s.deadline or not router:matchesMain(r.handle) then return end
    local stamp=GetServerTime()
    if (issecretvalue and issecretvalue(stamp)) or not count(stamp) or stamp==0 or stamp>=2^32 then return end
    return store(s,stamp)
end

function History.hasRecord(id)
    local db=FlowNavTravelHistory
    return type(db)=="table" and db.version==1 and type(db.mains)=="table"
        and db.mains[id]~=nil
end

local function totals(t)
    if type(t)=="table" and count(t.oneShot) and count(t.stayGrouped) then
        return t.oneShot+t.stayGrouped
    end
end

-- Preserve legacy timing fields in storage only. Geographic proximity
-- does not establish a traversable route or time saved.
-- Read-only projection. Keep the saved peer identity separate from display
-- names so renames and unlinked characters never merge two counters.
function History.overview(id,roster)
    local db=FlowNavTravelHistory
    local out={total=0,oneShot=0,stayGrouped=0,ranking={},rows={}}
    if db==nil then return out end
    if type(db)~="table" or db.version~=1 or type(db.mains)~="table" then return end
    local main=db.mains[id]
    if main==nil then return out end
    if type(main)~="table" or type(main.peers)~="table" or type(main.rows)~="table"
        or not limits[main.limit] or #main.rows>main.limit or not totals(main.total) then return end
    out.total=totals(main.total)
    out.oneShot,out.stayGrouped=main.total.oneShot,main.total.stayGrouped
    local names,linked={},{}
    for _,row in ipairs(roster or {}) do
        if row.peer then linked[row.peer]=row.name end
    end
    local once,stay=0,0
    for peer,t in pairs(main.peers) do
        local n=totals(t)
        if type(peer)~="string" or not n or n==0 then return end
        once,stay=once+t.oneShot,stay+t.stayGrouped
        local name=place(linked[peer]) or place(t.name) or "Unknown"
        names[peer]=name
        out.ranking[#out.ranking+1]={peer=peer,name=name,count=n}
    end
    if once~=out.oneShot or stay~=out.stayGrouped then return end
    table.sort(out.ranking,function(a,b)
        if a.count~=b.count then return a.count>b.count end
        if a.name~=b.name then return a.name<b.name end
        return a.peer<b.peer
    end)
    for i=1,#main.rows do
        local r=main.rows[i]
        if type(r)~="table" or not names[r.peer] or not count(r.time) or r.time==0
            or r.time>=2^32 or type(r.once)~="boolean" then return end
        out.rows[i]={time=r.time,peer=r.peer,name=names[r.peer],once=r.once,
            origin=place(r.origin) or "Unknown",destination=place(r.destination) or "Unknown"}
    end
    return out
end

-- The row list is replaced on every write. Use its identity to invalidate
-- a pending trim/reset if another cast arrives before confirmation.
function History.settings(id)
    if not id then return end
    local db=FlowNavTravelHistory
    if db==nil then return {limit=100,size=0,total=0} end
    if type(db)~="table" or db.version~=1 or type(db.mains)~="table" then return end
    local m=db.mains[id]
    if m==nil then return {limit=100,size=0,total=0} end
    if type(m)~="table" or not limits[m.limit] or type(m.rows)~="table"
        or #m.rows>m.limit or not totals(m.total) or type(m.peers)~="table" then return end
    return {limit=m.limit,size=#m.rows,total=totals(m.total),revision=m.rows}
end

function History.apply(id,choice,revision,confirmed)
    local player=UnitGUID("player")
    if (issecretvalue and issecretvalue(player)) or player~=id then return end
    local current=History.settings(id)
    if not current or revision~=current.revision or not History.overview(id) then return end
    local reset=choice=="reset"
    if not reset and not limits[choice] then return end
    if (reset or choice<current.size) and confirmed~=true then return end
    local db=FlowNavTravelHistory or {version=1,mains={}}
    local old=db.mains[id]
    local nextMain={limit=reset and current.limit or choice,rows={},peers={},total={oneShot=0,stayGrouped=0}}
    if old and not reset then
        nextMain.timing=old.timing
        nextMain.total,nextMain.peers=old.total,old.peers
        for i=1,math.min(choice,current.size) do nextMain.rows[i]=old.rows[i] end
    end
    db.mains[id]=nextMain
    if reset then History.resetVersion=History.resetVersion+1 end
    FlowNavTravelHistory=db
    History.changed=true
    return true
end

return History
