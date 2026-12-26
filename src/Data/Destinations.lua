-- Construct once on demand. No player, party, routing or map state required.
-- These short names and area hints are search terms, never coordinate inputs.
local aliases={
    [33]="SFK",[34]="Stocks",[36]="VC",[43]="WC",[47]="RFK",[48]="BFD",
    [90]="Gnomer",[109]="ST",[129]="RFD",[209]="ZF",[230]="BRD",[249]="Ony",
    [289]="Scholo",[309]="ZG",[329]="Strat",[349]="Mara",[389]="RFC",
    [409]="MC",[469]="BWL",[509]="AQ20",[531]="AQ40",
    ["Lower Blackrock Spire"]="LBRS",["Upper Blackrock Spire"]="UBRS",
    ["Scarlet Monastery - Graveyard"]="SM GY",["Scarlet Monastery - Library"]="SM Lib",
    ["Scarlet Monastery - Armory"]="SM Arm",["Scarlet Monastery - Cathedral"]="SM Cath",
    ["Dire Maul - East"]="DM East",["Dire Maul - West"]="DM West",["Dire Maul - North"]="DM North",
}
local areas={
    [33]="Silverpine Forest",[34]="Stormwind City",[36]="Westfall",[43]="The Barrens",
    [47]="The Barrens",[48]="Ashenvale",[70]="Badlands",[90]="Dun Morogh",
    [109]="Swamp of Sorrows",[129]="The Barrens",[189]="Tirisfal Glades",
    [209]="Tanaris",[229]="Blackrock Mountain",[230]="Blackrock Mountain",
    [249]="Dustwallow Marsh",[289]="Western Plaguelands",[309]="Stranglethorn Vale",
    [329]="Eastern Plaguelands",[349]="Desolace",[389]="Orgrimmar",
    [429]="Feralas",[509]="Silithus",
}

local destinations,points={},{}
local ordered={}
for _,row in ipairs(newApproaches()) do
    -- A shared approach has one identity across wings. A destination can
    -- have several alternative map placements. Keep those choices explicit.
    local first=row.instances[1].id
    local key=first..(row.map and "/map/"..row.map or "/world/"..row.continent)
    local point={key=key,map=row.map,continent=row.continent,x=row.x,y=row.y,
        area=row.map and Directory.mapName(row.map) or areas[first]}
    points[key]=point
    for _,item in ipairs(row.instances) do
        local id=item.id.."/"..item.name
        local d=destinations[id]
        if not d then
            d={key=id,instance=item.id,name=item.name,kind=item.raid and "raid" or "dungeon",
                alias=aliases[item.name] or aliases[item.id],approaches={}}
            destinations[id]=d
            ordered[#ordered+1]=d
        end
        d.approaches[#d.approaches+1]=point
    end
end
local lower=strlower or string.lower
local builtins,book,revision=ordered,{}
local function refresh()
    if revision==Personal.revision then return end
    revision=Personal.revision
    for _,d in ipairs(ordered) do
        if d.personal then destinations[d.key],points[d.key]=nil,nil end
    end
    ordered={}
    local stars=Personal.writable() and FlowNavTravelPlaces and FlowNavTravelPlaces.favourites
    for i,d in ipairs(builtins) do
        d.favourite=stars and stars[d.key] or false
        ordered[i]=d
    end
    Personal.each(function(id,p)
        local key="personal/"..id
        local point={key=key,map=p.map,x=p.x,y=p.y,area=Directory.mapName(p.map)}
        local d={key=key,personal=id,kind="personal",name=p.name,category=p.category,
            favourite=p.favourite,icon=p.icon,note=p.note,approaches={point}}
        destinations[key],points[key]=d,point
        ordered[#ordered+1]=d
    end)
    table.sort(ordered,function(a,b)
        local x,y=lower(a.name),lower(b.name)
        return x<y or x==y and a.key<b.key
    end)
    book.total=#ordered
end
refresh()
local function search(text,kind,onlyStars,category)
    refresh()
    local query=Directory.clean(text,100)
    if not query then return {} end
    query=lower(query)
    local results={}
    local function match(d,field,value,point)
        if not value or not lower(value):find(query,1,true) then return false end
        results[#results+1]={destination=d,field=field,text=value,approach=point}
        return true
    end
    for _,d in ipairs(ordered) do
        if (not kind or d.kind==kind) and (not onlyStars or d.favourite)
            and (not category or d.category==category) then
            if not match(d,"name",d.name) and not match(d,"alias",d.alias)
                and not match(d,"category",d.category) and not match(d,"note",d.note) then
                for _,p in ipairs(d.approaches) do
                    if match(d,"area",p.area,p) then break end
                end
            end
        end
    end
    return results
end

local function resolve(id,key)
    refresh()
    local d=destinations[id]
    if not d then return end
    if not key then return d end
    for _,p in ipairs(d.approaches) do
        if p==points[key] then return d,p end
    end
end

local closest,batch,world=newProximity(resolve)
local catalogue
function book.rested()
    if not catalogue then catalogue=newRestCatalogue(world,newRestSites()) end
    return catalogue
end

-- Read-only development check. Never guess which wing or map was meant.
local function describe(db,main,query,report)
    if query=="" then return report("Try /ley closest strat or /ley closest krol") end
    local hits=search(query)
    if #hits==0 then return report("No matching destination.") end
    if #hits>1 then return report(#hits.." destinations match. Try a more specific name.") end
    local hit=hits[1]
    local result,reason=closest(db,main,hit.destination.key,hit.approach and hit.approach.key)
    if reason=="ambiguous" then return report("Multiple approaches. Search by map area.") end
    if not result then return report("Cannot verify the destination position.") end
    report(result.destination.name.." ("..result.approach.area..") - "..#result.ranked.."/"..result.total.." comparable")
    local best=result.ranked[1]
    if best then
        local name=Directory.clean(best.name,100) or "Navigator"
        if best.namesake then name=name.." (shared name)" end
        report(("Closest known - %s, ~%.0f yd straight-line to approach, saved %s"):format(name,best.yards,best.age))
    else
        report("No comparable saved positions.")
    end
end

book.search,book.resolve,book.closest,book.describe,book.batch=search,resolve,closest,describe,batch
book.coverage=newCoverage(book)
book.planning=newPlanning(book.coverage)
return book
