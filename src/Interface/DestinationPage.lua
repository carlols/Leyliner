-- Main only. A single directory snapshot supplies the shortlist and ranking.
local ui,button,option,chevron,normal,highlight,icon,portrait,viewport,showPage,
    white,muted,teal,gold,rail,card,rule,repaint,canEdit,border,glyph,danger=...
local book=newDestinations()
local small="GameFontNormalSmall"
local active={.07,.18,.21}
local ages={{"All saved positions"},{"Last 24 hours",86400},{"Last hour",3600}}
local kind,age,selected,approach=nil,1
local onlyStars,category=false,nil
local reveal,lastQuery,lastWidth
local view,coverageQuery,coverageWidth="Explore"
local violet={.82,.69,1}
local editor=newPersonalEditor(ui,button,option,normal,white,muted,teal,gold,rail,card,
    repaint,canEdit,border,glyph,danger,violet,function(w,id)
        view="Explore"
        w.page.filtersOpen=nil
        kind,selected,approach="personal",id and "personal/"..id,nil
        onlyStars,category=false,nil
        w.queries.Destinations=""
        reveal=true
    end)

local function yards(n)
    if not n then return "—" end
    local s=("%.0f"):format(n)
    return "~"..s:gsub("^(%d+)(%d%d%d)$","%1,%2").." yd"
end

local function right(w,key,text,x,y,width,color)
    local h=ui.label(w,key,text,x,y,width,color,small)
    w.labels[key]:SetJustifyH("RIGHT")
    return h
end

local function openDestination(key,choice)
    selected,approach=key,choice
    view,reveal="Explore",true
end
local function entrance(key,choice)
    local d,p=book.resolve(key,choice)
    return p or (d and #d.approaches==1 and d.approaches[1] or nil)
end
local overview=newCoveragePage(ui,button,option,right,yards,highlight,white,muted,teal,gold,card,rule,openDestination,chevron,normal,rail,entrance)
local plans=newPlanningPage(ui,button,option,right,yards,normal,white,muted,teal,gold,card,rail,active,violet,openDestination,entrance)

local function tabs(w,x,y,span,writable)
    local page=w.page
    local edge=x+span
    for i,title in ipairs({"Explore","Coverage","Planning"}) do
        local key="destinationTab"..i
        local on=title==view
        local control=option(key,title,function()
            page.ageOpen,page.categoryOpen,page.filtersOpen,page.qualityOpen=nil,nil,nil,nil
            view=title
        end)
        button(w,key,control,x+(i-1)*96,y,96,30,on and teal or muted)
        if on then ui.line(w,"viewRule",x+(i-1)*96,y+30,96,2,teal) end
    end
    if writable and view=="Explore" then
        edge=edge-94
        button(w,"quickSave",option("quickSave","Quick save",function()
            page.categoryOpen,page.filtersOpen=nil,nil
            editor.open(w)
        end),edge,y,94,28,teal,active,nil,normal)
        edge=edge-8
    end
    local count=(kind and 1 or 0)+(onlyStars and 1 or 0)+(age>1 and 1 or 0)+(category and 1 or 0)
    local label=count==0 and "Filters" or "Filters ("..count..")"
    local control=option("destFilters",label,function()
        page.filtersOpen=not page.filtersOpen
        page.ageOpen,page.categoryOpen,page.qualityOpen=nil,nil,nil
    end)
    chevron(button(w,"destFilters",control,edge-118,y,118,28,count>0 and teal or white,
        page.filtersOpen and active or rail,nil,normal),page.filtersOpen)
    return y+39
end

local function tools(w,x,y,width)
    local page=w.page
    if not page.filtersOpen then return y end
    local function reset()
        page.ageOpen,page.categoryOpen=nil,nil
        page.offsets.Destinations,page.offsets["Destinations:filtered"]=0,0
        page.offsets.Coverage=0
        page.offsets.Planning=0
        reveal=true
    end
    local left=x
    for i,item in ipairs({{"All",40},{"Dungeons",80,"dungeon"},{"Raids",52,"raid"},{"Personal",74,"personal"}}) do
        local title,size,value=unpack(item)
        local on=kind==value
        local key="destKind"..i
        button(w,key,option(key,title,function()
            kind,category=value,nil
            reset()
        end),left,y,size,28,on and teal or muted,on and active or rail,nil,normal)
        if on then ui.line(w,"destKindRule",left,y+28,size,w.stroke,teal) end
        left=left+size
    end
    local edge=x+width
    button(w,"destStars",option("destStars","Favourites",function()
        onlyStars=not onlyStars
        reset()
    end),left+8,y,94,28,onlyStars and gold or muted,onlyStars and active or rail,nil,normal)
    if onlyStars then ui.line(w,"starRule",left+8,y+28,94,w.stroke,gold) end
    button(w,"clearFilters",option("clearFilters","Clear filters",function()
        kind,category,onlyStars,age=nil,nil,false,1
        reset()
    end),edge-108,y,108,28,muted,rail,nil,normal)
    y=y+34
    if kind=="personal" then
        local control=option("destCategory",category or "All categories",function()
            page.categoryOpen=not page.categoryOpen
            page.ageOpen=nil
        end)
        chevron(button(w,"destCategory",control,x,y,184,28,category and violet or white,rail,nil,normal),page.categoryOpen)
    end
    local picker=option("destAge",ages[age][1],function()
        page.categoryOpen=nil
        page.ageOpen=not page.ageOpen
    end)
    chevron(button(w,"destAge",picker,edge-184,y,184,28,white,rail,nil,normal),page.ageOpen)
    if page.categoryOpen and kind=="personal" then
        local columns=width>=620 and 5 or 4
        local size=(width+4)/columns
        for i=0,#Personal.categories do
            local value=Personal.categories[i]
            local key="destCategory"..i
            button(w,key,option(key,value or "All categories",function()
                category=value
                reset()
            end),x+i%columns*size,y+34+math.floor(i/columns)*32,size-4,28,
                category==value and teal or white,category==value and active or rail,nil,normal)
        end
        y=y+34+math.floor(#Personal.categories/columns)*32
    elseif page.ageOpen then
        y=y+34
        for i,item in ipairs(ages) do
            local key="destAgeChoice"..i
            button(w,key,option(key,item[1],function()
                age=i
                page.offsets.Coverage=0
                page.offsets.Planning=0
                page.ageOpen=nil
                reveal=true
            end),edge-(4-i)*174+4,y,170,28,i==age and teal or white,i==age and active or rail,nil,normal)
        end
    end
    return y+36
end

local function fitPane(p,width)
    if p.width~=width then
        p.cancelDrag()
        p.width=width
        p.clip:SetWidth(width)
        p.frame:SetWidth(width)
    end
end

local mage=newMageTeleports()
local points=newWalkPage(book,ui,button,option,right,yards,icon,
    normal,white,muted,teal,gold,violet,active,card,rule)
local function explore(result,v)
    if not result or not Directory.isCollecting() then return end
    local caps=mage.placements(mage.faction(),result.target.c)
    if not caps then return end
    local sites,_,missing=book.coverage.potential(v.roster,v.characterID,caps.faction,ages[age][2])
    if not sites then return end
    local view=book.planning.explore(result,sites,caps)
    view.partial=missing>0
    return view,{sites=sites,missing=missing,caps=caps}
end

local function placement(w,a,y,width)
    local top=y+7
    y=top+8
    local function line(key,text,color)
        y=y+ui.label(w,key,text,12,y,width-24,color,small)+4
    end
    if a.mode=="keep" then
        line("keep","BEST KNOWN PLACEMENT",teal)
        line("keepHint","Your closest Navigator is already within range of the best known spot.",white)
    elseif a.site then
        local inn=a.site.site~="local"
        local title=a.mode=="add" and "SUGGESTED NEW NAVIGATOR"
            or a.mode=="first" and (inn and "CLOSEST INN BY DISTANCE" or "CLOSEST RESTING LOCATION BY DISTANCE")
            or (inn and "NEARBY INN" or "NEARBY RESTING LOCATION")
        line("suggestion",title,gold)
        local h=ui.label(w,"innName",a.site.name,32,y,width-140,white,"name")
        ui.mapLink(w,"inn",a.site.name,a.site,9,y-2,width-118,h+4)
        right(w,"innDistance",yards(a.yards),width-104,y+1,92,gold)
        y=y+h+3
        local area=Directory.mapName(a.site.map)
        line("innEvidence",area and area~=a.site.name and area.." · "..book.planning.evidenceLabel(a.site) or book.planning.evidenceLabel(a.site),muted)
        if a.closer then
            line("placementBenefit",yards(a.closer).." closer than your nearest saved Navigator.",white)
        elseif a.mode=="first" then
            line("placementBenefit","A starting point for a new Navigator. Check the ground route first.",muted)
        else
            line("placementBenefit",a.port and a.port.verified and "Limited benefit over your learned teleport."
                or "Little benefit from adding a Navigator here.",muted)
        end
    else
        line("noReference","No known resting location on this continent.",muted)
    end
    if a.port or a.restricted then
        local text=a.port and (a.port.name.." teleport · "..yards(a.distance)
            ..(a.port.verified and "" or " · unverified landing")) or (a.restricted.." requires additional transport")
        if a.port then ui.mapLink(w,"port",a.port.name.." teleport",a.port.landing,10,y-2,width-20,18,false,true) end
        icon(w,"portIcon",9,12,y+1,13,violet)
        y=y+ui.label(w,"portHint",text,30,y,width-42,violet,small)+4
    end
    if a.partial then line("partial","Some resting locations could not be mapped.",muted) end
    y=y+5
    ui.line(w,"placementFill",0,top,width,y-top,card,-2)
    ui.line(w,"placementStripe",0,top,3,y-top,a.mode=="keep" and teal or gold)
    return y
end

local function ranking(w,hit,compare,units,y,width,inline,owner,v)
    local d=hit.destination
    local result,reason=compare(d.key,approach)
    local coverage=result and #result.ranked.." of "..result.total.." with usable positions"
    local title=inline and "Navigators" or d.name
    local pin=not inline and entrance(d.key,approach)
    local inset=pin and 20 or 0
    local titleH=ui.label(w,"destTitle",title,6+inset,y+4,width-180-inset,white,"name")
    if pin then ui.mapLink(w,"title",title,pin,3,y+2,width-178,titleH+4) end
    if result then titleH=math.max(titleH,right(w,"destCoverage",coverage,width-174,y+6,168,teal)+2) end
    y=y+titleH+7
    if not inline then
        local area=result and result.approach.area or #d.approaches==1 and d.approaches[1].area
        local label=d.category or (d.kind=="raid" and "Raid" or "Dungeon")
        y=y+ui.label(w,"destZone",label..(area and " · "..area or ""),6,y,width-12,muted,small)+5
    end
    if d.personal then
        local p=d.approaches[1]
        local info=("%.2f, %.2f"):format(p.x*100,p.y*100)
        if inline then info=d.category.." · "..info end
        local h=ui.label(w,"personalCoords",info,6,y+5,width-150,violet,small)
        button(w,"editPlace",option("editPlace","Edit destination",function()
            editor.open(owner,d)
        end,nil,d),width-138,y,132,27,teal,rail,nil,normal)
        y=y+math.max(32,h+10)
        if d.note~="" then
            y=y+ui.label(w,"personalNote",d.note,6,y,width-12,muted,small)+7
        end
    end
    if #d.approaches>1 then
        for i,p in ipairs(d.approaches) do
            local key="approach"..i
            local on=p.key==approach
            local control=option(key,p.area,function()
                approach=p.key
                reveal=true
            end,nil,p.key)
            -- The opaque button covers labels drawn on its parent pane.
            local h=ui.measure(w.measure,p.area,width-28)+12
            local b=button(w,key,control,6,y,width-12,h,on and teal or white,on and active or rail,nil,normal)
            b.caption:SetWidth(width-28)
            b.caption:SetWordWrap(true)
            b.caption:SetNonSpaceWrap(true)
            b.caption:SetJustifyH("LEFT")
            y=y+h+4
        end
    end
    ui.line(w,"rankDivider",0,y,width,w.stroke,rule)
    y=y+8
    local advice,context=explore(result,v)
    local details=points.draw(w,result,context,y,width)
    if details then return details end
    if result and (advice or #result.ranked>0) then
        icon(w,"distanceInfo",6,5,y+1,14,muted)
        local hint=ui.label(w,"distanceHint",d.personal and "Straight-line distance to your saved destination."
            or "Straight-line distance to the approximate entrance.",25,y,width-(context and 226 or 30),muted,small)
        y=y+math.max(hint,context and 28 or 0)+8
    end
    if not result or #result.ranked==0 then
        local message=reason=="ambiguous" and "Choose an approach to compare saved positions."
            or reason and "The map position for this approach is unavailable."
            or not Directory.isCollecting() and "Turn on Remember Navigator positions in Travel settings to compare positions."
            or age>1 and "No saved positions on this continent in this time range."
            or "Group with a linked Navigator on this continent to save a position."
        y=y+ui.label(w,"destEmpty",message,6,y,width-12,muted,small)+5
        if not advice then return y+7 end
        y=placement(w,advice,y,width)
    end
    for i,r in ipairs(result.ranked) do
        local first=i==1
        local key="near"..i
        local name=r.name..(r.namesake and " (shared name)" or "")
        local ageWidth=136
        local left,space=47,width-61-ageWidth
        local ty=y+9
        if first then
            ty=ty+ui.label(w,"closest","CLOSEST EXISTING NAVIGATOR",10,ty,width-20,teal,small)+5
        end
        local rowTop=ty
        ty=ty+ui.label(w,key.."Name",name,left,ty,space,white,"name")+2
        if first then
            local place=r.place
            if r.zone and r.zone~=place then place=place.." · "..r.zone end
            icon(w,"lastPin",2,left,ty+1,13,teal)
            ty=ty+ui.label(w,key.."Place",place,left+18,ty,space-18,muted,small)
        else
            ty=ty+ui.label(w,key.."Place",r.place,left,ty,space,muted,small)
        end
        ui.mapLink(w,key,name,r,left,rowTop,space,ty-rowTop,true,true)
        local ah=ui.measure(w.smallMeasure,r.age,ageWidth)
        local rowHeight=math.max(ty-rowTop,ah+18,30)
        local h=rowTop-y+rowHeight+9
        if first then
            local grade=book.coverage.grade(r.yards)
            local text=advice and advice.quality and grade.." · "..advice.quality or grade
            h=h+ui.label(w,"quality",text,10,y+h,width-20,teal,small)+8
            ui.line(w,"nearFill",0,y,width,h,active,-2)
            ui.line(w,"nearStripe",0,y,3,h,teal)
        end
        portrait(w,key.."Face",units[r.peer],9,rowTop+(rowHeight-30)/2,30)
        local dy=rowTop+(rowHeight-ah-18)/2
        local column=width-8-ageWidth
        right(w,key.."Yards",yards(r.yards),column,dy,ageWidth,teal)
        right(w,key.."Age",r.age,column,dy+18,ageWidth,muted)
        y=y+h
        ui.line(w,key.."End",0,y,width,w.stroke,rule)
        if first and advice then y=placement(w,advice,y,width) end
        if first and #result.ranked>1 then
            y=y+ui.label(w,"others","Other Navigators",6,y+10,width-12,muted,small)+12
        end
    end
    return y+12
end

return function(w,v,x,y,span,bottom,query)
    local page=w.page
    w.closePoints=points.reset
    if view~="Explore" or w.placeDraft then points.reset() end
    w.acceptPoint=w.acceptPoint or function(point) editor.accept(w,point) end
    local inline=w.layout.width<Preferences.widths.standard
    if w.placeDraft then
        local inset=0
        if w.placeDraft.id and not inline then
            local size=math.floor(span*.38)
            w.ranks=w.ranks or viewport(w,size,48)
            local p=w.ranks
            fitPane(p,size)
            p.stroke=w.stroke
            p.clip:Show()
            local content=editor.list(w,p,size,book.search("","personal"),bottom-y)
            showPage(p,"editList",x,y,bottom-y,content,false)
            inset=size+24
            span=span-inset
        elseif w.ranks then w.ranks.clip:Hide() w.ranks.scrollbar:Hide() end
        fitPane(page,span)
        return y,editor.render(w,span),nil,nil,inset
    end
    local writable=Personal.writable()
    y=tabs(w,x,y,span,writable)
    local width=(inline or view~="Explore") and span or math.floor(span*.41)
    fitPane(page,width)
    y=tools(w,x,y,span)
    if view~="Explore" then
        if w.ranks then w.ranks.clip:Hide() w.ranks.scrollbar:Hide() end
        if coverageQuery~=query or coverageWidth~=span then
            page.offsets.Coverage,page.offsets.Planning=0,0
        end
        coverageQuery,coverageWidth=query,span
        local side=mage.faction()
        local snapshot=book.coverage.forRoster(v.roster,v.characterID,side,{
            query=query,kind=kind,favourites=onlyStars,category=category,maxAge=ages[age][2],
            approaches=approach and {[selected]=approach},matchArea=true})
        local filtered=query~="" or kind or onlyStars or category or age>1
        if view=="Planning" then
            local height=plans.render(page,snapshot,span,inline,filtered,book.planning,mage,side)
            return y,height,#snapshot.rows,book.total,nil,"Planning"
        end
        local height,count=overview(page,snapshot,span,query,filtered)
        return y,height,count,book.total,nil,"Coverage"
    end
    local hits=book.search(query,kind,onlyStars,category)
    local current
    for _,hit in ipairs(hits) do
        if hit.destination.key==selected then current=hit end
    end
    local changed=not current
    if changed and hits[1] then
        current=hits[1]
        selected,approach=current.destination.key,nil
        reveal=true
    end
    -- A matching area can select the initial approach. An explicit choice
    -- must survive unrelated repaints while that query is still present.
    if current and current.approach and (changed or query~=lastQuery) then approach=current.approach.key end
    if lastWidth~=span then reveal=true end
    lastQuery,lastWidth=query,span
    if not current then
        points.reset()
        if w.ranks then w.ranks.clip:Hide() w.ranks.scrollbar:Hide() end
        fitPane(page,span)
        local message="No matching destinations."
        if kind=="personal" and not writable then message="Personal destinations unavailable. Saved data is unchanged."
        elseif onlyStars then message="No matching favourites. Turn off Favourites to see other destinations."
        elseif category then message="No matching destinations in this category."
        elseif kind=="personal" and query=="" then message="Use Quick save to add your first personal destination." end
        return y,ui.label(page,"noDest",message,0,0,span,muted),0,book.total
    end
    local compare=book.batch(v.characterID,v.roster,ages[age][2])
    local units={}
    for _,row in ipairs(v.roster) do
        if row.portraitUnit then units[row.peer]=row.portraitUnit() end
    end
    ui.label(w,"destListTitle","Destination",x+6,y,width-112,muted,small)
    right(w,"destDistance","Closest known",x+width-111,y,105,muted)
    if not inline then
        local rw=span-width-26
        w.ranks=w.ranks or viewport(w,rw,48)
        local p=w.ranks
        p.stroke,p.smallMeasure=w.stroke,page.smallMeasure
        fitPane(p,rw)
        p.clip:Show()
        local h=ranking(p,current,compare,units,0,rw,false,w,v)
        local id=selected..":"..(approach or "")
        if p.key~=id or reveal then p.offsets[id]=0 end
        showPage(p,id,x+width+26,y,bottom-y,h,false)
        ui.line(w,"destRule",x+width+17,y,w.stroke,bottom-y,rule)
    end
    y=y+22
    local top=0
    local offsetKey=query=="" and "Destinations" or "Destinations:filtered"
    for i,hit in ipairs(hits) do
        local d=hit.destination
        local on=hit==current
        local key="place"..i
        local point=hit.approach or d.approaches[1]
        local multi=#d.approaches>1
        local sub=multi and not hit.approach and "Multiple approaches" or point.area
        if hit.field=="alias" or hit.field=="category" or hit.field=="note" then sub=hit.text.." · "..sub end
        local nearest,reason=compare(d.key,on and approach or hit.approach and hit.approach.key,true)
        local label=reason=="ambiguous" and "Choose" or yards(nearest)
        local pin=not multi and point or on and approach and entrance(d.key,approach)
        local extra=pin and 28 or 0 -- 22-unit map button plus the standard 6-unit right inset
        local tw=width-133-extra
        local nh=ui.label(page,key.."Name",d.name,53,top+7,tw,white,"caption")
        local sh=ui.label(page,key.."Area",sub,53,top+9+nh,tw,muted,small)
        highlight(page,key.."Name",d.name,query)
        highlight(page,key.."Area",sub,query)
        local h=nh+sh+16
        ui.line(page,key.."Edge",0,top,width,h,on and teal or rule,-2)
        local s=w.stroke
        ui.line(page,key.."Fill",on and 3 or s,top+s,width-s-(on and 3 or s),h-2*s,on and active or card,-1)
        local cell=Personal.cells[d.icon] or (d.kind=="raid" and 15 or 14)
        icon(page,key.."Icon"..cell,cell,31,top+h/2-8,16,d.personal and violet or gold)
        if writable then
            local starKey=key.."Star"
            local star=option(starKey,(d.favourite and "Unfavourite " or "Favourite ")..d.name,function()
                -- Marking several rows should not scroll back to the selected card.
                Personal.toggle(d)
            end,nil,d)
            local b=button(page,starKey,star,3,top+h/2-15,26,30,gold)
            b.caption:Hide()
            b.star=b.star or glyph(b,9,4,6,18,gold)
            b.core=b.core or glyph(b,12,10,12,6,gold)
            if d.favourite then b.core:Show() else b.core:Hide() end
            b.star:SetVertexColor(unpack(d.favourite and gold or muted))
        end
        right(page,key.."Distance",label,width-80-extra,top+h/2-8,74,on and teal or muted)
        local choose=option(key,d.name,function()
            if selected~=d.key then selected,approach=d.key,nil end
            page.ageOpen,page.categoryOpen=nil,nil
            reveal=true
        end,nil,d.key)
        button(page,key,choose,29,top,width-29-extra,h,white).caption:Hide()
        if pin then ui.mapLink(page,key,d.name,pin,width-extra,top+h/2-11,22,22) end
        if on and reveal then
            local offset=page.offsets[offsetKey] or 0
            if inline or top<offset or top+h>offset+bottom-y then page.offsets[offsetKey]=top end
        end
        top=top+h+5
        if on and inline then
            top=ranking(page,hit,compare,units,top,width,true,w,v)
        end
    end
    reveal=nil
    return y,top-5,#hits,book.total
end
