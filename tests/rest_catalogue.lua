-- Run inside the assembled travel factory scope. No game files or map addons.
local book=newDestinations()
local cat=assert(book.rested())
assert(cat==book.rested() and cat.count==54)
local sources={olympus=0,["all-the-things"]=0,["eg-link"]=0}
for _,row in ipairs(newRestSites()) do
    local source=cat.get(row[1]).source
    sources[source]=sources[source]+1
end
assert(sources.olympus==45 and sources["all-the-things"]==3 and sources["eg-link"]==6)
assert(cat.get("talrendis").source=="all-the-things" and cat.get("lights-hope").source=="olympus")
assert(cat.get("shendar").access=="conditional")
local port=cat.get("powderfuse")
assert(port.source=="eg-link")
assert(port.map==2548 and math.abs(port.x-.788)<1e-8 and port.y==.54)
assert(port.confidence=="catalogued" and not cat.get("unknown"))
port.name="changed"
assert(cat.get("powderfuse").name=="Powderfuse Port")
assert(cat.get("valanaar").access=="conditional")
assert(not cat.candidates(nil,"Alliance") and not cat.candidates("Horde","Neutral"))
local list,skip=cat.candidates("Alliance","Alliance")
assert(#list==0 and #skip.projection==30)

Enum={UIMapType={Zone=3}}
function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
local fault
C_Map={
    GetMapInfo=function(id)
        if fault=="error" and id==2548 then error("map unavailable") end
        return {mapID=id,mapType=(fault=="type" and id==2548) and 4 or 3}
    end,
    GetWorldPosFromMapPos=function(id,v)
        local west=id<=1413 or (id>=1438 and id<=1452) or id==1454 or id==1456 or id==1457 or id==2482
        local x,y=v:GetXY()
        if id==2548 and fault=="continent" then west=true end
        return west and 1 or 0,CreateVector2D(x*1000,y*1000)
    end,
    GetMapPosFromWorldPos=function(c,v,id)
        local x,y=v:GetXY()
        if id==2548 and fault=="offset" then x=x+1 end
        return id,CreateVector2D(x/1000,y/1000)
    end,
}
for _,side in ipairs({"Alliance","Horde"}) do
    list,skip=cat.candidates(side,side)
    assert(#list==30 and #skip.projection==0 and skip.faction==22 and skip.conditional==2)
    local seen={}
    for _,site in ipairs(list) do
        assert(not seen[site.key] and site.world.c==site.continent)
        assert(site.access=="standard" and (site.faction=="Both" or site.faction==side))
        seen[site.key]=site
    end
    assert(seen["lights-hope"].map==1423 and seen.summit.map==2482 and seen.powderfuse)
    assert(seen["elderwild-"..side:lower()].name=="Elderwild")
    assert((seen.farholde~=nil)==(side=="Alliance"))
    assert((seen.rogmar~=nil)==(side=="Horde"))
end
assert(#cat.candidates("Alliance","Horde")==8)
for _,mode in ipairs({"continent","offset","error","type"}) do
    fault=mode
    list,skip=cat.candidates("Alliance","Alliance")
    assert(#list==28 and #skip.projection==2)
end
fault=nil
assert(#cat.candidates("Alliance","Alliance")==30)

local observed={map=1434,faction="Alliance"}
local function match(x,y)
    return cat.match(observed,{c=0,x=x,y=y})
end
assert(match(270,773)=="booty-bay" and match(320,773)=="booty-bay")
assert(not match(321,773) and not match(420,773))
assert(match(421,773)=="local")
assert(not match(315,298))
observed.faction="Horde"
assert(match(315,298)=="gromgol")
assert(cat.get("booty-bay").confidence=="catalogued")

local function reject(edit)
    local rows=newRestSites()
    edit(rows)
    assert(not newRestCatalogue(nil,rows))
end
reject(function(t) t[2]=nil end)
reject(function(t) t[2][1]=t[1][1] end)
reject(function(t) t[1][2]="|cffff0000" end)
reject(function(t) t[1][3]=1415 end)
reject(function(t) t[1][4]=0/0 end)
reject(function(t) t[1][5]=101 end)
reject(function(t) t[1][6]="Unknown" end)
reject(function(t) t[1][7]=nil end)
reject(function(t) t[1][8]="unreviewed" end)
reject(function(t) t[2][3],t[2][4],t[2][5]=t[1][3],t[1][4],t[1][5] end)
