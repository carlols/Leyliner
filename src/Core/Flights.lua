-- Character-local evidence from the open flight master. No travel actions.
local Flights = {}
local outcome
local function read(value)
    if issecretvalue and issecretvalue(value) then error("restricted") end
    return value
end

local function valid(id)
    return type(id)=="number" and id>0 and id<2^31 and id%1==0
end

local function store()
    local db=FlowNavTravelFlights
    if type(db)=="table" and db.version==1 and type(db.points)=="table"
        and type(db.routes)=="table" then return db end
end

-- nil means unobserved. A distant slot only describes this departure.
function Flights.connection(from,to)
    local db=store()
    local row=db and db.routes[from]
    if type(row)=="table" and type(row[to])=="boolean" then return row[to] end
end

local function capture()
    local map=read(GetTaxiMapID())
    local count=read(NumTaxiNodes())
    if not valid(map) or not valid(count) or count>512 then return nil,"invalid map or slot count" end
    local list=read(C_TaxiMap.GetAllTaxiNodes(map))
    if type(list)~="table" or #list>512 then return nil,"invalid node list" end
    -- Map data supplies stable identities only. Its state can overreport
    -- reachability. Never guess a slot from an array index or a name.
    local slots,seen={},{}
    for _,entry in ipairs(list) do
        local slot=read(read(entry).slotIndex)
        if slot and slot~=0 then
            local id=read(entry.nodeID)
            if not valid(slot) or slot>count or slots[slot] or not valid(id) or seen[id] then
                return nil,"ambiguous node or slot"
            end
            slots[slot],seen[id]=id,true
        end
    end
    local origin,changes=nil,{}
    for slot=1,count do
        local id,kind=slots[slot],read(TaxiNodeGetType(slot))
        if kind=="CURRENT" then
            if origin or not id then return nil,"ambiguous origin" end
            origin=id
        elseif kind=="REACHABLE" then
            if not id then return nil,"unmatched destination slot" end
            changes[id]=true
        elseif kind=="DISTANT" then
            if id then changes[id]=false end
        elseif kind~="NONE" then return nil,"unknown slot status" end
    end
    if not origin then return nil,"no current flight master" end
    return map,origin,changes,slots
end

function Flights.observe()
    local ok,map,origin,changes,slots=pcall(capture)
    if not ok or not map then
        outcome="Flight map skipped: "..(ok and origin or "API unavailable")..". Previous observations kept."
        return false
    end
    local db=store()
    if FlowNavTravelFlights==nil then db={version=1,points={},routes={}} end
    if not db or (db.routes[origin]~=nil and type(db.routes[origin])~="table") then
        outcome="Flight data format unavailable. Saved data kept."
        return true
    end
    local row=db.routes[origin] or {}
    db.points[origin]=map
    for id,offered in pairs(changes) do
        if offered then db.points[id]=map end
        row[id]=offered
    end
    db.routes[origin],db.last=row,origin
    FlowNavTravelFlights=db
    outcome=nil
    return true,{map=map,origin=origin,changes=changes,slots=slots}
end

function Flights.describe(report)
    if outcome then report(outcome) end
    local db=store()
    if not db then
        if FlowNavTravelFlights~=nil then return report("Flight data unavailable.") end
        return report("No flight points recorded. Open a flight map at a flight master.")
    end
    local points,west,east,origins,offers,last=0,0,0,0,0,0
    for id,map in pairs(db.points) do
        if valid(id) and valid(map) then
            points=points+1
            -- Forever's Eastern Kingdoms taxi map differs from the world
            -- map. Keep the original ID for projection and landing checks.
            if map==1414 then west=west+1
            elseif map==1415 or map==1463 then east=east+1 end
        end
    end
    for from,row in pairs(db.routes) do
        if valid(from) and type(row)=="table" then
            origins=origins+1
            for to,offered in pairs(row) do
                if valid(to) and offered==true then
                    offers=offers+1
                    if from==db.last then last=last+1 end
                end
            end
        end
    end
    report(("Flight points: %d / Kalimdor: %d / Eastern Kingdoms: %d / Other: %d"):format(
        points,west,east,points-west-east))
    report(("Visited origins: %d / directed connections: %d"):format(origins,offers))
    if valid(db.last) then report(("Last origin: node %d / destinations: %d"):format(db.last,last)) end
end

return Flights
