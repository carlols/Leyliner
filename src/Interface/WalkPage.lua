-- Geographic alternatives only. Rebuild from the current snapshot on
-- every draw so no saved position or map action survives a context change.
local book,ui,button,option,right,yards,icon,
    normal,white,muted,teal,gold,violet,active,card,rule=...
local small="GameFontNormalSmall"
local points,selected={}

local function startingPoints(result,s)
    local rows,sites,restricted={},{}
    local function add(kind,name,p,yards)
        rows[#rows+1]={kind=kind,name=name,point=p,direct=yards}
    end
    if result.ranked[1] then
        local name=Directory.clean(result.ranked[1].name,100) or "Closest known"
        add("Navigator",name,result.ranked[1],result.ranked[1].yards)
    end
    local missing=s.missing or 0
    for _,p in ipairs(s.caps.ports) do
        if p.c==result.target.c and p.learned~=false then
            if p.learned and p.landing then
                local yards=book.planning.teleportDistance(p,result.target)
                if yards then
                    add(p.verified and "Teleport" or "Provisional teleport",p.name,p.landing,yards)
                elseif p.cityOnly then
                    restricted=p.name
                end
            else missing=missing+1 end
        end
    end
    for _,p in ipairs(book.planning.candidates(s.sites)) do
        local yards=book.coverage.distance(p,result.target)
        if yards then sites[#sites+1]={point=p,direct=yards} end
    end
    table.sort(sites,function(a,b)
        if a.direct~=b.direct then return a.direct<b.direct end
        return a.point.key<b.point.key
    end)
    for i=1,math.min(3,#sites) do
        local p=sites[i].point
        add("Rest",p.name,p,sites[i].direct)
    end

    return rows,restricted,missing
end

function points.reset()
    selected=nil
end

function points.draw(w,result,data,y,width)
    if not data then points.reset() return end
    local key=result.destination.key.."/"..result.approach.key
    if selected~=key then
        points.reset()
        button(w,"points",option("points","Starting points",function() selected=key end,nil,key),
            width-194,y,188,28,teal,active,nil,normal)
        return
    end
    button(w,"pointsBack",option("pointsBack","Back to overview",points.reset,nil,key),
        width-148,y,142,28,white,card,nil,normal)
    y=y+math.max(28,ui.label(w,"pointsTitle","Starting points",6,y+5,width-158,teal,"name")+5)+6
    local function note(id,text)
        y=y+ui.label(w,id,text,6,y,width-12,muted,small)+6
    end
    note("pointsHint","Straight-line distances only. Terrain and detours can change how far you travel.")
    local rows,restricted,missing=startingPoints(result,data)
    for i,row in ipairs(rows) do
        local id="pointRow"..i
        local nav,rest=row.kind=="Navigator",row.kind=="Rest"
        local color=rest and gold or nav and teal or violet
        local cell=rest and 2 or nav and 0 or 9
        ui.line(w,id.."Rule",0,y,width,w.stroke,rule)
        icon(w,id.."Icon"..cell,cell,6,y+8,13,color)
        local h=ui.label(w,id.."Name",row.name,24,y+7,width-140,white,"caption")
        local kind=rest and "Resting location"
            or row.kind=="Provisional teleport" and "Teleport (unverified landing)" or row.kind
        h=h+ui.label(w,id.."Kind",kind,24,y+9+h,width-140,color,small)+2
        ui.mapLink(w,id,row.name,row.point,4,y+5,width-120,h+4,nav,true)
        y=y+math.max(h,right(w,id.."Distance",yards(row.direct),width-104,y+7,98,muted))+14
    end
    if #rows==0 then note("pointsEmpty","No starting points available.") end
    if restricted then note("pointsRestricted",restricted.." requires additional transport.") end
    if missing>0 then note("pointsMissing","Some locations or teleport landings could not be mapped.") end
    return y+6
end
return points
