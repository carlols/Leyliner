-- Account-local points. No registration identifiers or network payloads.
local P={revision=0}
P.categories={"General","Farming","Gathering","Fishing","Trading","Services",
    "Questing","Exploration","Rare spawn","Social","Dungeon","Raid"}
P.icons={"Pin","Star","People","Bell","Dungeon","Crown"}
P.cells={Pin=2,Star=9,People=0,Bell=3,Dungeon=14,Crown=15}
P.defaults={Social="People",["Rare spawn"]="Bell",Dungeon="Dungeon",Raid="Crown",
    Trading="Star",Exploration="Star"}
local categories={}
for _,name in ipairs(P.categories) do categories[name]=true end
local function id(n)
    return type(n)=="number" and n>=1 and n<2147483647 and n%1==0
end
local function validPoint(map,x,y)
    return id(map) and Preferences.fraction(x) and Preferences.fraction(y) and (x~=0 or y~=0)
end
local function valid(p)
    return type(p)=="table" and validPoint(p.map,p.x,p.y) and categories[p.category]
        and P.cells[p.icon] and type(p.favourite)=="boolean"
        and p.name and p.name~="" and Directory.clean(p.name,54)==p.name
        and p.note and Directory.clean(p.note,120)==p.note
end
local function zone(map)
    if not id(map) then return end
    local info=C_Map.GetMapInfo(map)
    if info and info.mapID==map and Enum.UIMapType.Zone and info.mapType==Enum.UIMapType.Zone then
        return map
    end
end
function P.zonePoint(map,x,y)
    if issecretvalue and (issecretvalue(map) or issecretvalue(x) or issecretvalue(y)) then return false end
    return validPoint(map,x,y) and zone(map)~=nil
end
function P.here()
    local ok,map,x,y=pcall(function()
        if IsInInstance and IsInInstance() then return end
        local m=zone(C_Map.GetBestMapForUnit("player"))
        if not m then return end
        local a,b=C_Map.GetPlayerMapPosition(m,"player"):GetXY()
        if validPoint(m,a,b) then return m,a,b end
    end)
    if ok then return map,x,y end
end

-- Resolve a zone name without opening or changing the world map.
local lower=strlower or string.lower
local function findMap(text,hint)
    if text:match("^%d+$") then return zone(tonumber(text)) end
    local key=lower(text)
    if hint and key==lower(Directory.mapName(hint)) then return zone(hint) end
    local found
    for _,root in ipairs({1414,1415}) do
        for _,info in ipairs(C_Map.GetMapChildrenInfo(root,Enum.UIMapType.Zone,true) or {}) do
            if info.name and lower(info.name)==key then
                if found and found~=info.mapID then return end
                found=info.mapID
            end
        end
    end
    return zone(found)
end
function P.parse(text,coords,hint)
    local ok,m=pcall(findMap,Directory.clean(text,100) or "",hint)
    if not ok or not m then return nil,"Enter an exact zone name or zone map ID." end
    local s=lower(Directory.clean(coords,48) or ""):gsub("^/way%s+","")
    local a,b=s:match("^(%d+%.?%d*)%s*,%s*(%d+%.?%d*)$")
    if not a then a,b=s:match("^(%d+%.?%d*)%s+(%d+%.?%d*)$") end
    if not a or not validPoint(m,tonumber(a)/100,tonumber(b)/100) then
        return nil,"Enter two coordinates from 0 to 100, such as 78.8, 54.4. Both cannot be zero."
    end
    return m,tonumber(a)/100,tonumber(b)/100
end

function P.writable()
    local db=FlowNavTravelPlaces
    if db==nil then return true end
    if type(db)~="table" or db.version~=1 or not id(db.nextID) or type(db.rows)~="table" then return false end
    if db.favourites~=nil then
        if type(db.favourites)~="table" then return false end
        for key,on in pairs(db.favourites) do
            if type(key)~="string" or not key:match("^%d+/.+") or on~=true then return false end
        end
    end
    for k,row in pairs(db.rows) do
        if not id(k) or k>=db.nextID or not valid(row) then return false end
    end
    return true
end
-- Built-ins share entrance points across wings. Star the destination itself.
function P.toggle(d)
    if not P.writable() then return false end
    local db=FlowNavTravelPlaces or {version=1,nextID=1,rows={}}
    if d.personal then
        local row=db.rows[d.personal]
        if not row then return false end
        row.favourite=not row.favourite
    else
        db.favourites=db.favourites or {}
        db.favourites[d.key]=not db.favourites[d.key] or nil
    end
    FlowNavTravelPlaces=db
    P.revision=P.revision+1
    return true
end
function P.each(add)
    if FlowNavTravelPlaces and P.writable() then
        for k,row in pairs(FlowNavTravelPlaces.rows) do add(k,row) end
    end
end
function P.save(key,d)
    if not P.writable() then return nil,"Personal destinations unavailable." end
    local db=FlowNavTravelPlaces or {version=1,nextID=1,rows={}}
    if key and not db.rows[key] then return nil,"Destination no longer available." end
    local row={name=Directory.clean(d.name,54),note=Directory.clean(d.note,120),
        map=d.map,x=d.x,y=d.y,category=d.category,icon=d.icon,favourite=d.favourite}
    if not valid(row) then return nil,"Enter a name and use plain text without markup." end
    local ok,m=pcall(zone,row.map)
    if not ok or not m then return nil,"Zone unavailable. Check your location or coordinates." end
    if not key then
        if not id(db.nextID+1) then return nil,"No more destination IDs available." end
        key=db.nextID
        db.nextID=key+1
    end
    db.rows[key]=row
    FlowNavTravelPlaces=db
    P.revision=P.revision+1
    return key
end
function P.remove(key)
    if not P.writable() or not FlowNavTravelPlaces or not FlowNavTravelPlaces.rows[key] then return false end
    FlowNavTravelPlaces.rows[key]=nil
    P.revision=P.revision+1
    return true
end
return P
