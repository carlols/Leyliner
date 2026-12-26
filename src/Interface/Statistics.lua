-- Overview for the Travel development window. Only the history body scrolls.
local ui,border,white,muted,teal,gold,rail,card,rule,button,option,chevron,normal,highlight,matches = ...
local small="GameFontNormalSmall"

local function box(w,key,x,y,width,height,fill)
    ui.line(w,key,x,y,width,height,fill,-2)
    border(w,key.."Edge",x,y,width,height,rule)
end

local function rightLabel(w,key,text,x,y,width,color)
    ui.label(w,key,text,x,y,width,color,small)
    w.labels[key]:SetJustifyH("RIGHT")
end

-- Only chart labels have a fixed line budget. Leave full names in the log.
local function fit(w,text,width)
    local probe=w.statsMeasure
    probe:SetWidth(2000)
    probe:SetText(text)
    if probe:GetStringWidth()<=width then return text end
    repeat
        text=text:gsub("[^\128-\191][\128-\191]*$","")
        probe:SetText(text.."…")
    until text=="" or probe:GetStringWidth()<=width
    return text.."…"
end

local function summary(w,data,x,y,width)
    local leader=data.ranking[1]
    local name=leader and leader.name or "—"
    if leader and data.ranking[2] and data.ranking[2].count==leader.count then
        local tied=2
        while data.ranking[tied+1] and data.ranking[tied+1].count==leader.count do tied=tied+1 end
        name=tied.." tied"
    end
    local extra=width-392
    local function tile(key,label,value,color,n)
        box(w,key,x,y,n,70,card)
        ui.label(w,key.."Title",label,x+7,y+9,n-14,muted,small)
        ui.label(w,key.."Value",fit(w,value,n-14),x+7,y+34,n-14,color,key=="castLeader" and small or "name")
        x=x+n+6
    end
    tile("castTotal","Journeys",tostring(data.total),white,80+extra*.2)
    tile("castLeader","Most used",name,gold,106+extra*.4)
    tile("castOnce","One-shot",tostring(data.oneShot),teal,80+extra*.2)
    tile("castStay","Stay grouped",tostring(data.stayGrouped),gold,108+extra*.2)
    return y+78
end

local function choose(page,peer)
    page.historyPeer,page.historyMenu=peer,nil
    page.offsets["Statistics:filtered"]=0
end

local function charts(w,data,x,y,width)
    local first=math.floor((width-10)*.6)
    box(w,"castRanking",x,y,first,112,rail)
    ui.label(w,"rankTitle","Top Navigators",x+12,y+9,first-24,white,"caption")
    local nameWidth=math.floor(first*.41)
    for i=1,math.min(3,#data.ranking) do
        local entry=data.ranking[i]
        local key,top="rank"..i,y+34+(i-1)*25
        local selected=w.page.historyPeer==entry.peer
        local control=option(key,"Filter by "..entry.name,function()
            local peer=entry.peer
            if w.page.historyPeer==peer then peer=nil end
            choose(w.page,peer)
        end,nil,entry.peer)
        local b=button(w,key,control,x+4,top-4,first-8,24,teal)
        b.caption:Hide()
        if selected then ui.line(w,key.."Selected",x+4,top-3,3,22,teal) end
        ui.label(w,key,fit(w,entry.name,nameWidth),x+12,top,nameWidth,selected and teal or white,small)
        local start,length=x+nameWidth+20,first-nameWidth-90
        ui.line(w,key.."Track",start,top+5,length,7,rule,-1)
        ui.line(w,key.."Bar",start,top+5,math.max(w.stroke,length*entry.count/data.ranking[1].count),7,teal)
        rightLabel(w,key.."Value",fit(w,tostring(entry.count),53),x+first-65,top,53,muted)
    end
    x,width=x+first+10,width-first-10
    box(w,"castModes",x,y,width,112,rail)
    x,width=x+12,width-24
    ui.label(w,"modeTitle","Travel modes",x,y+9,width,white,"caption")
    local ratio=data.oneShot/data.total
    local pct=math.floor(ratio*100+.5)
    local split=width*ratio
    if ratio>0 and ratio<1 then split=math.max(w.stroke,math.min(width-w.stroke,split)) end
    if ratio>0 then ui.line(w,"modeOnce",x,y+36,split,9,teal) end
    if ratio<1 then ui.line(w,"modeStay",x+split,y+36,width-split,9,gold) end
    ui.label(w,"modeOnceText","One-shot",x,y+56,width-46,teal,small)
    ui.label(w,"modeStayText","Stay grouped",x,y+81,width-46,gold,small)
    rightLabel(w,"modeOncePct",pct.."%",x+width-44,y+56,44,teal)
    rightLabel(w,"modeStayPct",(100-pct).."%",x+width-44,y+81,44,gold)
    return y+124
end

local function timestamp(t)
    local ok,s=pcall(date,"%Y-%m-%d\n%H:%M",t)
    return ok and type(s)=="string" and s or "Unknown"
end

local function navigatorMenu(w,ranking,width)
    local page=w.page
    local column=(width-8)/2
    local y=0
    for i=0,#ranking,2 do
        local height=32
        for j=i,math.min(i+1,#ranking) do
            local name=j==0 and "All Navigators" or ranking[j].name
            height=math.max(height,ui.measure(w.nameMeasure,name,column-20)+12)
        end
        for j=i,math.min(i+1,#ranking) do
            local peer=ranking[j] and ranking[j].peer
            local name=j==0 and "All Navigators" or ranking[j].name
            local key="historyChoice"..j
            local control=option(key,name,function() choose(page,peer) end,nil,peer)
            local active=page.historyPeer==peer
            local b=button(page,key,control,(j-i)*(column+8),y,column,height,active and teal or white,
                active and {.07,.18,.21} or rail,nil,normal)
            b.caption:SetWidth(column-20)
            b.caption:SetWordWrap(true)
            b.caption:SetNonSpaceWrap(true)
        end
        y=y+height+6
    end
    return y-6
end

local function history(w,data,x,y,width,bottom,query)
    local page=w.page
    local selected="All Navigators"
    for _,entry in ipairs(data.ranking) do
        if entry.peer==page.historyPeer then selected=entry.name end
    end
    local filter=option("historyFilter",fit(w,selected,174),function()
        page.historyMenu=not page.historyMenu
        page.offsets["Statistics:menu"]=0
    end)
    local picker=button(w,"historyFilter",filter,x+width-212,y,212,30,white,nil,nil,normal)
    chevron(picker,page.historyMenu)
    ui.label(w,"logTitle","Travel history",x,y+6,118,white,"caption")
    y=y+37
    if page.historyMenu then return y,navigatorMenu(w,data.ranking,width) end
    local rows={}
    for _,r in ipairs(data.rows) do
        if not page.historyPeer or page.historyPeer==r.peer then
            r.cells={timestamp(r.time),r.name,r.origin,r.destination,r.once and "One-shot" or "Stay grouped"}
            local include=query==""
            if not include then
                for _,s in ipairs(r.cells) do
                    if matches(s,query) then include=true break end
                end
            end
            if include then rows[#rows+1]=r end
        end
    end
    local count=tostring(#rows)
    if query~="" or page.historyPeer then count=count.."/"..#data.rows end
    ui.label(w,"logCount",count,x+122,y-30,80,teal,small)
    local flex=width-94-104
    local starts={0,94,94+math.floor(flex*.33),94+math.floor(flex*.63),width-104,width}
    local widths={}
    ui.line(w,"logHead",x,y,width,26,card,-1)
    for i,title in ipairs({"When","Navigator","From","Destination","Mode"}) do
        widths[i]=starts[i+1]-starts[i]-12
        ui.label(w,"logColumn"..i,title,x+starts[i]+6,y+5,widths[i],muted,small)
    end
    y=y+26
    if #rows==0 then
        local text=query~="" and "No matching journeys." or "No saved journeys for this Navigator."
        return y,ui.label(page,"noCasts",text,6,12,width-12,muted)+12
    end
    -- One layout only. Each column has a fixed width during this pass.
    local heights={{},{},{},{},{}}
    local height=0
    for _,r in ipairs(rows) do
        local h=0
        for i,s in ipairs(r.cells) do
            local cache=heights[i]
            if not cache[s] then cache[s]=ui.measure(w.statsMeasure,s,widths[i]) end
            h=math.max(h,cache[s])
        end
        r.top,height=height,height+h+14
        r.bottom=height
    end
    -- ScrollFrame clips pixels but retains every region. Reuse just the
    -- visible slots even when retention is set to five hundred casts.
    page.paintRows=function(offset)
        local slot=0
        local first,last=1,#rows+1
        while first<last do
            local mid=math.floor((first+last)/2)
            if rows[mid].bottom<=offset then first=mid+1 else last=mid end
        end
        for j=first,#rows do
            local r=rows[j]
            slot=slot+1
            local key="logRow"..slot
            for i,s in ipairs(r.cells) do
                local color=i==1 and muted or i==5 and (r.once and teal or gold)
                    or white
                ui.label(page,key.."Col"..i,s,starts[i]+6,r.top+7,widths[i],color,small)
                highlight(page,key.."Col"..i,s,query)
            end
            ui.line(page,key,0,r.bottom-w.stroke,width,w.stroke,rule)
            -- Keep one following row ready even when a wrapped place
            -- name fills the viewport. The ScrollFrame clips the buffer.
            if r.top>=offset+bottom-y then break end
        end
        ui.recycle(page,true)
    end
    return y,height
end

return function(w,v,x,y,width,bottom,query)
    local data=History.overview(v.characterID,v.roster)
    History.changed=false
    if not data then
        return y,ui.label(w.page,"historyUnavailable","Travel history unavailable. Saved data is unchanged.",0,0,width,gold)
    end
    if not w.statsMeasure then
        local probe=w.frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        w.skin.font(probe,small,w.layout)
        probe:SetWordWrap(true)
        probe:SetNonSpaceWrap(true)
        probe:Hide()
        w.statsMeasure=probe
    end
    ui.label(w,"statsScope","Since reset",x+132,w.layout.header+21,150,muted,small)
    y=summary(w,data,x,y,width)
    if data.total==0 then
        return y,ui.label(w.page,"historyEmpty","No journeys recorded yet. Leyliner counts a journey when you successfully activate Liminal Passage, even if you decline the summon.",0,8,width,muted)+8
    end
    -- If a tall notice is visible, leave room for the first history row.
    if bottom-y>=246 then y=charts(w,data,x,y,width) end
    return history(w,data,x,y,width,bottom,query)
end
