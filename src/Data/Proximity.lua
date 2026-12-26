-- No map canvas, player position, travel estimates or navigation requests.
-- Convert each outdoor position on demand, in its own coordinate system.
local resolve=...

local function number(n)
    if issecretvalue and issecretvalue(n) then return end
    if type(n)=="number" and n > -2^53 and n < 2^53 then return n end
end

local function valid(x,y)
    return number(x) and number(y) and (x~=0 or y~=0)
end

local function project(p)
    if not valid(p.x,p.y) then return end
    if not p.map then
        if p.continent==0 or p.continent==1 then return {c=p.continent,x=p.x,y=p.y} end
        return
    end
    if p.x<0 or p.x>1 or p.y<0 or p.y>1 then return end
    local info=C_Map.GetMapInfo(p.map)
    if not info or number(info.mapID)~=p.map or not Enum.UIMapType.Zone
        or number(info.mapType)~=Enum.UIMapType.Zone then return end
    local c,v=C_Map.GetWorldPosFromMapPos(p.map,CreateVector2D(p.x,p.y))
    if not number(c) or c<0 or c%1~=0 then return end
    local x,y=v:GetXY()
    if not valid(x,y) then return end
    -- Request this exact map, even if a different zone is visible or
    -- several UI maps cover the same world location.
    local map,back=C_Map.GetMapPosFromWorldPos(c,CreateVector2D(x,y),p.map)
    if number(map)~=p.map then return end
    local u,w=back:GetXY()
    if not valid(u,w) or u<0 or u>1 or w<0 or w>1 then return end
    if math.abs(u-p.x)>.0001 or math.abs(w-p.y)>.0001 then return end
    return {c=c,x=x,y=y,map=p.map}
end

local function world(point)
    local ok,result=pcall(project,point)
    if ok then return result end
end

local function preferred(a,b)
    if a.time~=b.time then return a.time>b.time end
    if a.name~=b.name then return a.name<b.name end
    return a.peer<b.peer
end

local function nearer(a,b)
    if a.yards~=b.yards then return a.yards<b.yards end
    return preferred(a,b)
end

-- Scope projections to one draw. Shared approaches and saved points
-- are converted once, including failed conversions.
local function batch(main,rows,maxAge)
    local candidates,names,targets={},{},{}
    for _,row in ipairs(rows) do names[row.name]=(names[row.name] or 0)+1 end
    for _,row in ipairs(rows) do
        local e=Directory.read(main,row.peer,false)
        local r={peer=row.peer,name=row.name,namesake=names[row.name]>1,place=e.place,zone=e.zone}
        if not e.point then
            r.reason=e.place and "text" or "unknown"
        else
            r.time,r.age,r.seconds=e.point.time,e.pointAgeText,e.pointSeconds
            r.map,r.x,r.y=e.point.map,e.point.x,e.point.y
            if maxAge and r.seconds>maxAge then
                r.reason="older"
            else
                local pos=world(e.point)
                if not pos then r.reason="projection"
                else r.world=pos end
            end
        end
        candidates[#candidates+1]=r
    end
    return function(id,key,summary)
        local destination,point=resolve(id,key)
        if not destination then return nil,"selection" end
        if not point then
            if #destination.approaches~=1 then return nil,"ambiguous" end
            point=destination.approaches[1]
        end
        if targets[point]==nil then targets[point]=world(point) or false end
        local target=targets[point]
        if not target then return nil,"approach" end
        local ranked,other,best,nearest
        local count=0
        if not summary then ranked,other={},{} end
        for _,r in ipairs(candidates) do
            local pos=r.world
            local yards
            if pos and pos.c==target.c then
                yards=math.sqrt((pos.x-target.x)^2+(pos.y-target.y)^2)
                count=count+1
                -- Reuse the directory tie-break without sorting every link.
                if summary=="coverage" and (not best or yards<best
                    or (yards==best and preferred(r,nearest))) then nearest=r end
                if not best or yards<best then best=yards end
            end
            if not summary then
                local copy={}
                for k,v in pairs(r) do copy[k]=v end
                if yards then
                    copy.yards=yards
                    ranked[#ranked+1]=copy
                else
                    copy.reason=r.reason or "continent"
                    copy.world=nil
                    other[#other+1]=copy
                end
            end
        end
        if summary=="coverage" then
            return {target=target,nearest=nearest,yards=best,comparable=count,approach=point.key}
        end
        if summary then return best end
        table.sort(ranked,nearer)
        return {destination=destination,approach=point,target=target,total=#rows,ranked=ranked,other=other}
    end
end

local function closest(db,main,id,key,maxAge)
    if Database.identity(db,main)~="main" then return nil,"main" end
    if maxAge~=nil and (not number(maxAge) or maxAge<0) then return nil,"age" end
    return batch(main,Database.links(db,main),maxAge)(id,key)
end
return closest,batch,world
