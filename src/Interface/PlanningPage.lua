-- Read-only alternatives for adding one Navigator. Each projection
-- starts from the same saved network, never from the preceding choice.
local ui,button,option,right,yards,normal,white,muted,teal,gold,card,rail,active,violet,open,entrance=...
local small="GameFontNormalSmall"
local modes={{"Balanced","balanced",82},{"Prioritise favourites","favourites",150},{"Expand coverage","gaps",132}}
local priority,selected,reveal="balanced"
local plans={}

local function priorities(w,edge,y)
    local left=edge-364
    for i,item in ipairs(modes) do
        local title,mode,size=unpack(item)
        local key="planMode"..i
        local on=priority==mode
        local control=option(key,title,function()
            priority,selected,reveal=mode,nil,nil
            w.offsets.Planning=0
            w.categoryOpen,w.ageOpen=nil,nil
        end)
        button(w,key,control,left,y,size,28,on and teal or muted,on and active or rail,nil,normal)
        left=left+size
    end
end

local function score(value)
    return value and ("%.1f"):format(value) or "—"
end

local reasons={
    ["first known"]="First saved position for this destination",
    ["reaches best known"]="Matches the best known placement",
    ["closes gap"]="Brings the destination within 1,000 yd",
    ["improves placement"]="Closer to the best known placement",
    ["shortens long approach"]="Shorter approach",
}
local expanded
local function details(page,result,index,x,y,width,filtered,planning)
    local p=result.ranked[index]
    local now,projected=result.snapshot.optimisation.score,p.optimisation.score
    local e=p.example
    local function line(key,text,color,font,point)
        local inset=point and 20 or 0
        local h=ui.label(page,"plan"..key,text,x+10+inset,y,width-20-inset,color,font or small)
        if point then ui.mapLink(page,"plan"..key,text,point,x+7,y-2,width-17,h+4) end
        y=y+h+5
    end
    local function pair(key,label,value,color,point,saved)
        local a=ui.label(page,"plan"..key,label,x+10,y,width-132,muted,small)
        if point then ui.mapLink(page,"plan"..key,label,point,x+10,y-2,width-132,a+4,saved,true) end
        local b=right(page,"plan"..key.."Value",value,x+width-118,y,108,color)
        y=y+math.max(a,b)+4
    end
    local top=y
    y=y+8
    line("Rank","SUGGESTED PLACEMENT "..index.." · "..planning.evidenceLabel(p.site),gold)
    line("Site",p.site.name,white,"name",p.site)
    line("Area",("%s · %.1f, %.1f"):format(Directory.mapName(p.site.map),p.site.x*100,p.site.y*100),muted)
    pair("Optimisation",filtered and "Selection optimisation" or "Network optimisation",score(projected).." / 100",teal)
    local track=width-20
    ui.line(page,"planTrack",x+10,y,track,7,rail,-1)
    if projected and projected>0 then ui.line(page,"planProjected",x+10,y,track*projected/100,7,teal,0) end
    if now and now>0 then ui.line(page,"planCurrent",x+10,y,track*now/100,7,muted,1) end
    y=y+12
    pair("Gain","Now  "..score(now),p.optimisation.gain and "+"..score(p.optimisation.gain).." points" or "First score",teal)
    y=y+4
    ui.line(page,"planSummary",x,top,width,y-top,active,-2)
    local high=0
    y=y+8
    for i,m in ipairs({{"Destinations",p.improved},{"Locations",p.locations},{"Newly covered","+"..p.newlyCovered}}) do
        local left=x+(i-1)*width/3+6
        local h=ui.label(page,"planStat"..i,m[1],left,y,width/3-10,muted,small)
        h=h+ui.label(page,"planCount"..i,tostring(m[2]),left,y+h+2,width/3-10,white,"name")
        high=math.max(high,h)
    end
    y=y+high+11
    top=y
    y=y+8
    line("Reason",reasons[e.reason] or "Example destination",gold)
    line("Example",e.name,white,"name",entrance(e.key,e.approach))
    pair("From",e.teleport and e.teleport.name.." teleport" or "Closest saved Navigator",
        e.baseline and yards(e.baseline) or "No position",e.teleport and violet or white,
        e.teleport and e.teleport.landing or not e.teleport and e.row.nearest,not e.teleport)
    pair("To","From "..p.site.name,yards(e.after),teal,p.site)
    y=y+4
    ui.line(page,"planExampleCard",x,top,width,y-top,card,-2)
    ui.line(page,"planExampleEdge",x,top,3,y-top,gold)
    local key,choice=e.key,e.approach
    local control=option("planExplore","Explore destination",function() open(key,choice) end,nil,key.."/"..(choice or ""))
    button(page,"planExplore",control,x,y+6,width,28,teal,active,nil,normal)
    y=y+42
    local id=p.site.key
    if p.overlap or p.warning then
        local title=expanded==id and "Hide teleport details" or "Show teleport details"
        local toggle=option("planToggle",title,function()
            expanded=expanded~=id and id or nil
        end,nil,id)
        button(page,"planToggle",toggle,x,y,width,26,violet,rail)
        y=y+32
    end
    local example=p.overlap or p.warning
    if expanded==id and example then
        local port=example.teleport or example.port
        line("Overlap",(p.overlap and "Limited benefit for " or "Possible alternative for ")..example.name,violet,nil,example.key and entrance(example.key,example.approach))
        pair("Port",port.name.." teleport"..(p.overlap and "" or " (unverified landing)"),
            yards(example.baseline or example.yards),violet,port.landing)
        pair("Proposed","From "..p.site.name,yards(example.after),white,p.site)
        line("Method","Straight-line distances. Flight paths and other transport are excluded.",muted)
    end
    if priority=="gaps" then
        line("Points",score(p.value).." ranking points · "..p.gaps..(p.gaps==1 and " coverage gap closed" or " coverage gaps closed"),muted)
    elseif priority=="favourites" and p.favourites>0 then
        line("Weight",p.favourites..(p.favourites==1 and " favourite location earns" or " favourite locations earn").." triple points.",muted)
    end
    if p.firstKnown>0 then
        line("First","First saved position for "..p.firstKnown..(p.firstKnown==1 and " location." or " locations."),muted)
    end
    return y
end

function plans.render(page,s,width,inline,filtered,planning,mage,side)
    local function empty(text)
        return ui.label(page,"planEmpty",text,0,4,width,muted)+10
    end
    if not s.collecting then return empty("Turn on Remember Navigator positions in Travel settings to plan placements.") end
    if #s.rows==0 then return empty("No matching destinations.") end
    if not s.sites then return empty("Planning unavailable. Check your faction and map data.") end
    if #s.rows==1 and s.rows[1].reason=="ambiguous" then
        return empty("Choose an approach in Explore to plan for this destination.")
    end
    local result=planning.rank(s,priority,mage.placements(side))
    local count=math.min(4,#result.ranked)
    local index=1
    for i=1,count do
        if result.ranked[i].site.key==selected then index=i end
    end
    priorities(page,width,0)
    local y=math.max(28,ui.label(page,"planTitle","Add one new Navigator",0,4,width-372,white,"name")+4)+8
    local left=inline and width or math.floor(width*.38)
    local bottom=y
    if count==0 then
        local message=#result.excluded>0 and "Learned teleports already cover the useful placements."
            or "No meaningful placement improvement found."
        y=y+ui.label(page,"planNone",message,0,y,width,muted)+8
    elseif not inline then
        bottom=details(page,result,index,left+14,y,width-left-14,filtered,planning)
    end
    for i=1,count do
        local p=result.ranked[i]
        local site=p.site
        local key="planChoice"..i
        local on=i==index
        local gaps=priority=="gaps"
        local size=gaps and 94 or 62
        local a=ui.label(page,key.."Name",site.name,48,y+8,left-size-60,white,"name")
        local b=ui.label(page,key.."Area",Directory.mapName(site.map),48,y+10+a,left-size-60,muted,small)
        ui.label(page,key.."Rank",tostring(i),28,y+8,18,on and teal or muted,small)
        local value=gaps and "+"..p.newlyCovered.." covered" or score(p.value)
        local unit=gaps and (p.newlyCovered==1 and "destination" or "destinations") or "points"
        local v=right(page,key.."Value",value,left-size-8,y+8,size,teal)
        local u=right(page,key.."Unit",unit,left-size-8,y+10+v,size,muted)
        local h=math.max(a+b,v+u)+18
        ui.line(page,key.."Fill",0,y,left,h,on and active or card,-2)
        if on then
            ui.line(page,"planSelected",0,y,3,h,teal)
            if inline and reveal and i>1 then page.offsets.Planning=y end
        end
        local id=site.key
        local control=option(key,site.name,function()
            selected,reveal=id,true
            page.offsets.Planning=0
        end,nil,id)
        ui.mapLink(page,key,site.name,site,3,y+h/2-11,22,22)
        button(page,key,control,25,y,left-25,h,white).caption:Hide()
        y=y+h+5
        if inline and on then y=details(page,result,i,0,y,width,filtered,planning)+8 end
    end
    reveal=nil
    local function note(key,text)
        y=y+ui.label(page,"planNote"..key,text,0,y,left,muted,small)+7
    end
    if count>0 then
        note("Score",priority=="gaps" and "Ranked by new locations within 1,000 yd, then points. A shared entrance counts once for ranking."
            or priority=="favourites" and "Favourite locations earn triple points."
            or "Points reflect improvements after accounting for learned teleports.")
        note("Distance","Optimisation uses straight-line distances from saved Navigators.")
    end
    if result.ports.provisional>0 then note("Provisional","Unverified teleport landings do not affect ranking.") end
    if result.ports.unmapped+result.ports.unknown>0 then note("Unknown","Some teleport data is unavailable.") end
    if s.missing>0 then note("Missing","Some resting locations could not be checked.") end
    if (s.unknown.ambiguous or 0)>0 then note("Unresolved","Choose an approach in Explore for destinations with multiple entrances.") end
    if s.optimisation.unresolved>(s.unknown.ambiguous or 0) then note("Maps","Destinations with unavailable maps are skipped.") end
    return math.max(y,bottom)
end

return plans
