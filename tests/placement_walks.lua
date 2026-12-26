local f=...
local logs,calls={},0
function print(s) logs[#logs+1]=s end
local function trap() calls=calls+1 end
Enum={UIMapType={Zone=3}}
function UnitFactionGroup() return "Alliance" end
function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
C_Map={
    GetMapInfo=function(id)
        if id==2548 then return {mapID=id,mapType=3,name="Riverglades"} end
    end,
    GetWorldPosFromMapPos=function(id,p)
        local x,y=p:GetXY()
        return 0,CreateVector2D(50000+x*5000,50000+y*5000)
    end,
    GetMapPosFromWorldPos=function(c,p,id)
        local x,y=p:GetXY()
        return id,CreateVector2D((x-50000)/5000,(y-50000)/5000)
    end,
}

ShortestPathForever={API={version=2,minor=18,NavVersion=trap,EstimateWalks=trap,WalkPath=trap}}
for _,cmd in ipairs({"plan walks","plan walks favourites","plan walks expand"}) do
    logs={}
    f.cmd(cmd)
    f.advance(.5)
    assert(#logs==1 and logs[1]:find("Ground routes unavailable",1,true))
    assert(logs[1]:find("/ley plan",1,true) and calls==0)
    f.cmd("plan stop")
    assert(#logs==1)
end
logs={}
f.cmd("plan")
assert(table.concat(logs," "):find("Farholde Keep",1,true) and calls==0)
