local f,checkMap=...
local logs,calls={},0
function print(s) logs[#logs+1]=s end
local function trap() calls=calls+1 end
Enum={UIMapType={Zone=3}}
function UnitFactionGroup() return "Alliance" end
function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
C_SpellBook={IsSpellKnown=function(id) return id==3562 end}
C_Map={
    GetMapInfo=function(id)
        if id==1452 then return {mapID=id,mapType=3,name="Winterspring"} end
        if id==1457 then return {mapID=id,mapType=3,name="Darnassus"} end
        if id==1453 then return {mapID=id,mapType=3,name="Stormwind"} end
        if id==2548 or id==1455 then return {mapID=id,mapType=3,name="Test"} end
    end,
    GetWorldPosFromMapPos=function(id,p)
        local x,y=p:GetXY()
        if id==1457 then return 1,CreateVector2D(9656.5+(x-.5)*5000,2518.3+(y-.5)*5000) end
        if id==1453 then return 0,CreateVector2D(-9003+(x-.5)*5000,870+(y-.5)*5000) end
        return id==1452 and 1 or 0,CreateVector2D(-4614+(x-.5)*5000,-915+(y-.5)*5000)
    end,
    GetMapPosFromWorldPos=function(c,p,id)
        local x,y=p:GetXY()
        if id==1457 then return id,CreateVector2D(.5+(x-9656.5)/5000,.5+(y-2518.3)/5000) end
        if id==1453 then return id,CreateVector2D(.5+(x+9003)/5000,.5+(y-870)/5000) end
        return id,CreateVector2D(.5+(x+4614)/5000,.5+(y+915)/5000)
    end,
}

ShortestPathForever={API={version=2,minor=18,NavVersion=trap,EstimateWalks=trap,WalkPath=trap,PlanRoute=trap}}
for _,query in ipairs({"camp","barrow","barrow @ winterspring","missingxyz"}) do
    logs={}
    f.cmd("walks "..query)
    f.advance(.5)
    assert(#logs==1 and logs[1]:find("Ground routes unavailable",1,true))
    assert(not logs[1]:find(" yd",1,true) and calls==0)
end
logs={}
f.cmd()
f.click("Destinations")
f.click("Filters")
f.click("Personal")
assert(not f.hasButton("Compare ground routes") and f.hasButton("Starting points"))
f.click("Starting points")
assert(f.has("Straight-line distances only") and f.has("Powderfuse Port") and f.has("Lyra"))
assert(f.has("Ironforge") and f.has(" yd") and not f.has("Est. length"))
assert(not f.has("Best resting location") and not f.has("routes calculated"))
checkMap(f)
local clip=f.button("Back to overview").parent.parent
clip:fire("OnMouseWheel",-100)
assert(f.has("Closest known") and not f.has("Est. length"))
clip:fire("OnMouseWheel",100)
f.click("Back to overview")
assert(f.hasButton("Starting points") and not f.has("Straight-line distances only"))
ShortestPathForever=nil
f.click("Starting points")
assert(f.has("Straight-line distances only") and f.has("Lyra"))
f.click("Coverage")
f.click("Explore")
assert(f.hasButton("Starting points") and calls==0 and #logs==0)
