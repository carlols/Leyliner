-- Validate the bundled reference set once. Resolve map coordinates only
-- when requested, since unavailable map APIs can recover during play.
local world,rows=...
local continents={}
for _,id in ipairs({1417,1418,1420,1421,1423,1424,1425,1426,1429,1431,1432,
    1433,1434,1435,1436,1437,1453,1455,1458,2548}) do continents[id]=0 end
for _,id in ipairs({1411,1412,1413,1438,1439,1440,1441,1442,1443,1444,1445,
    1446,1447,1451,1452,1454,1456,1457,2482}) do continents[id]=1 end

local function faction(f)
    return f=="Alliance" or f=="Horde"
end
local function percent(n)
    return type(n)=="number" and n>0 and n<100
end
local function valid(r)
    if type(r)~="table" then return false end
    local key,name,map,x,y,side,source,access=unpack(r,1,8)
    return type(key)=="string" and #key<=48 and key:match("^[a-z][a-z0-9%-]*$")
        and Directory.clean(name,64) and name:find("%S")
        and (continents[map]~=nil or map==2521 and access=="conditional")
        and percent(x) and percent(y) and (side=="Both" or faction(side))
        and (source=="olympus" or source=="all-the-things" or source=="eg-link")
        and (access==nil or access=="conditional")
end
local byKey,positions={},{}
local count=0
for i,r in pairs(rows) do
    if type(i)~="number" or i<1 or i%1~=0 or not valid(r) then return nil,"invalid row" end
    local key,name,map,x,y,side,source,access=unpack(r,1,8)
    if byKey[key] then return nil,"duplicate key" end
    local pos=map.."/"..x.."/"..y
    if positions[pos] then return nil,"duplicate point" end
    positions[pos]=true
    byKey[key]={key=key,name=name,map=map,x=x/100,y=y/100,faction=side,
        continent=continents[map],source=source,access=access or "standard",
        confidence="catalogued"}
    count=count+1
end
if count==0 then return nil,"empty" end
local keys={}
for i=1,count do
    if not rows[i] then return nil,"missing row" end
    keys[i]=rows[i][1]
end

-- Return detached values. Local evidence must never rewrite a reference.
local function get(key)
    local site=byKey[key]
    if not site then return end
    local copy={}
    for k,v in pairs(site) do copy[k]=v end
    return copy
end
local function candidates(main,navigator)
    if not faction(main) or not faction(navigator) then return nil,"unknown faction" end
    local eligible,skipped={}, {conditional=0,faction=0,projection={}}
    for _,key in ipairs(keys) do
        local site=byKey[key]
        if site.access~="standard" then
            skipped.conditional=skipped.conditional+1
        elseif site.faction~="Both" and (site.faction~=main or site.faction~=navigator) then
            skipped.faction=skipped.faction+1
        else
            local point=world(site)
            if point and point.c==site.continent then
                local copy=get(key)
                copy.world=point
                eligible[#eligible+1]=copy
            else
                table.insert(skipped.projection,key)
            end
        end
    end
    return eligible,skipped
end
local function describe(side,report)
    local list,skip=candidates(side,side)
    if not list then return report("Rested locations unavailable. Check your faction.") end
    report(("Inn references: %d / %s candidates: %d / other faction: %d / conditional: %d / map unavailable: %d")
        :format(count,side,#list,skip.faction,skip.conditional,#skip.projection))
    for i=1,#skip.projection,6 do
        report("Check map: "..table.concat(skip.projection,", ",i,math.min(i+5,#skip.projection)))
    end
end
-- Match only a unique, nearby reference on the observed zone map.
-- Include inaccessible landmarks in the ambiguity check.
local function match(p,point)
    if not faction(p.faction) or not point then return end
    local found
    for _,site in pairs(byKey) do
        if site.map==p.map then
            local w=world(site)
            if not w or w.c~=point.c or w.c~=site.continent then return end
            local d=(w.x-point.x)^2+(w.y-point.y)^2
            if d<=150^2 then
                if found or d>50^2 or site.access~="standard"
                    or (site.faction~="Both" and site.faction~=p.faction) then return end
                found=site.key
            end
        end
    end
    return found or "local"
end
return {count=count,get=get,candidates=candidates,describe=describe,match=match}
