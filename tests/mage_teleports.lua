-- Synthetic city maps and spellbook, isolated from the real client.
local f=...
local side,economy,runes,reads="Alliance",true,0,0
local known,cd,usable={}, {}, {}
local city,offset,broken=1455,0,false
local maps={
    [1453]={0,-8998.1,861.3},[1455]={0,-4614,-915},[1457]={1,9656.5,2518.3},
    [1458]={0,1773,61},[1456]={1,-965,283},[1454]={1,1470,-4222},
}
local log={}
function print(s) log[#log+1]=s end
local function check(text,here)
    log={}
    f.cmd(here and "teleports here" or "teleports")
    local s=table.concat(log," ")
    assert(s:find(text,1,true),s)
    return s
end
function UnitFactionGroup() return side end
local secret={}
function issecretvalue(v) return v==secret end
C_SpellBook={IsSpellKnown=function(id)
    if id==1225503 then return economy end
    if known[id]=="error" then error("missing") end
    return known[id]
end}
C_Spell={
    IsSpellUsable=function(id) return usable[id] end,
    GetSpellCooldown=function(id) return cd[id] end,
}
for _,id in ipairs({3561,3562,3563,3565,3566,3567}) do
    known[id],usable[id],cd[id]=true,true,{duration=0,isEnabled=true}
end
local count=C_Item.GetItemCount
C_Item.GetItemCount=function(id,...)
    if id==17031 then reads=reads+1 return runes end
    return count(id,...)
end
Enum={UIMapType={Zone=3}}
function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
C_Map={
    GetBestMapForUnit=function() return city end,
    GetMapInfo=function(id) return {mapID=id,mapType=3} end,
    GetPlayerMapPosition=function(id,unit)
        assert(id==city and unit=="player")
        return CreateVector2D(.5+offset,.5)
    end,
    GetMapPosFromWorldPos=function(c,p,id)
        local m=maps[id]
        assert(c==m[1])
        local x,y=p:GetXY()
        return broken and 999 or id,CreateVector2D(.5+(x-m[2])/1000,.5+(y-m[3])/1000)
    end,
    GetWorldPosFromMapPos=function(id,p)
        local x,y=p:GetXY()
        local m=maps[id]
        return m[1],CreateVector2D(m[2]+1000*(x-.5),m[3]+1000*(y-.5))
    end,
}
local s=check("Alliance teleports: 3/3 learned / 3 ready / 0 unknown / Reagent Economy")
assert(reads==0 and not s:find("Undercity") and select(2,s:gsub("verified horizontal landing",""))==3)
assert(s:find("city-only planning",1,true))
city=1453
check("Stormwind / 0.0 yd from verified landing",true)
city=1457
check("Darnassus / 0.0 yd from verified landing",true)
city=1455
check("Ironforge / 0.0 yd",true)
offset=.125
check("Ironforge / 125.0 yd",true)
broken=true
check("Landing comparison unavailable",true)
check("landing unavailable")
broken=false
economy=false
check("3/3 learned / 0 ready / 0 unknown / no rune")
runes=1
known[3561],cd[3562].duration,usable[3565]=false,30,false
local mage=makeMage()
local previous=reads
local ports=mage.placements(side).ports
assert(#ports==3 and not ports[1].landing and ports[2].landing and ports[2].verified)
assert(ports[3].landing and ports[3].cityOnly and reads==previous)
assert(#mage.placements(side,0).ports==2 and #mage.placements(side,1).ports==1)
s=check("2/3 learned / 0 ready / 0 unknown / rune")
assert(s:find("not known") and s:find("learned, on cooldown") and s:find("learned, not usable"))
known[3561],known[3562],known[3565]=nil,secret,"error"
check("0/3 learned / 0 ready / 3 unknown")
side="Horde"
assert(not mage.placements(side).ports[1].verified)
s=check("Horde teleports: 3/3 learned / 3 ready")
assert(not s:find("Ironforge") and select(2,s:gsub("provisional landing",""))==3)
check("Wait for a faction capital map",true)
city=1458
check("Undercity / 125.0 yd",true)
cd[3563].isEnabled=false
cd[3566].duration=secret
usable[3567]=nil
s=check("3/3 learned / 0 ready")
assert(s:find("disabled") and s:find("cooldown unknown") and s:find("usability unknown"))
economy,runes=secret,0
check("reagent unknown")
C_Map=nil
check("landing unavailable")
check("Current map unavailable",true)
side="Neutral"
check("Teleport faction unavailable")
