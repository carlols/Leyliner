local book=...
local _,_,world=newProximity()
-- A world-only approach needs a UI map. Prefer the client's zone, then
-- try the continent, accepting only fractions that project back within 2 yd.
local function convert(b,map)
    local id,pos=C_Map.GetMapPosFromWorldPos(b.c,CreateVector2D(b.x,b.y),map)
    if not id or not pos or (map and id~=map) then return end
    local x,y=pos:GetXY()
    if not (x>=0 and x<=1 and y>=0 and y<=1) then return end
    local p={map=id,x=x,y=y}
    if not map then
        local w=world(p)
        if w and w.c==b.c and (w.x-b.x)^2+(w.y-b.y)^2<=4 then return p end
    else
        local c,v=C_Map.GetWorldPosFromMapPos(id,CreateVector2D(x,y))
        if c==b.c and v then
            local u,t=v:GetXY()
            if (u-b.x)^2+(t-b.y)^2<=4 then return p end
        end
    end
end

local function projectWorld(b)
    local ok,zone=pcall(convert,b)
    if ok and zone then return zone end
    if b.c==0 or b.c==1 then return convert(b,b.c==0 and 1415 or 1414) end
end

local function target(change)
    local _,p=book.resolve(change.key,change.approach)
    local b=change.row.target
    if not p or not b then return end
    if p.map then return p end
    return projectWorld(b)
end

local function job(origin,to,change,expected)
    local a,b=world(origin),change.row.target
    if not a or a.c~=b.c then return end
    local direct=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    if math.abs(direct-expected)>2 then return end
    return {from=origin,to=to,a=a,b=b,direct=direct,name=change.name}
end
return target,job,projectWorld
