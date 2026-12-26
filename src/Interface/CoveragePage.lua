-- The quality filter affects the table only. Metrics always describe
-- the destination selection, with one optimisation vote per location.
local ui,button,option,right,yards,highlight,white,muted,teal,gold,card,rule,open,chevron,normal,rail,entrance=...
local small="GameFontNormalSmall"
local levels={
    {"Best known",teal},{"Near best",{.46,.78,.96}},
    {"Improvement available",gold},{"Significant improvement",{1,.59,.35}},
    {"Unknown",muted},
}
local colors={}
local filter=1
local choices={"All rows","Improvement available","Unknown"}
local legends={"best known","near best","could improve","could improve significantly","unassessed"}
for _,item in ipairs(levels) do colors[item[1]]=item[2] end

local function overview(p,s,width,filtered)
    local t=s.optimisation
    local n=#t.groups
    local metrics={
        {filtered and "Selection optimisation" or "Network optimisation",
            t.score and ("%.1f / 100"):format(t.score) or "—",t.assessed.." of "..t.total.." assessed"},
        {"Covered",s.current.covered.." / "..#s.rows,"Within 1,000 yd"},
        {"Best known",t.total>0 and t.counts["Best known"] or "—","Distinct locations"},
        {"No saved position",t.total>0 and t.total-t.assessed or "—","Distinct locations"},
    }
    local size=(width+6)/4
    local y=8
    for i,m in ipairs(metrics) do
        y=math.max(y,ui.label(p,"metricTitle"..i,m[1],(i-1)*size+8,8,size-22,muted,small)+12)
    end
    local bottom=0
    for i,m in ipairs(metrics) do
        local x=(i-1)*size+8
        local h=ui.label(p,"metricValue"..i,tostring(m[2]),x,y,size-22,i==1 and teal or white,"name")
        local foot=ui.label(p,"metricNote"..i,m[3],x,y+h+3,size-22,muted,small)
        bottom=math.max(bottom,y+h+foot+11)
    end
    for i=1,4 do ui.line(p,"metricCard"..i,(i-1)*size,0,size-6,bottom,card,-2) end
    y=bottom+12
    ui.label(p,"qualityTitle","Placement quality",0,y,width-218,white,"name")
    right(p,"distinct",n..(n==1 and " distinct location" or " distinct locations"),width-218,y+2,218,muted)
    y=y+22
    local x=0
    for i,item in ipairs(levels) do
        local count=t.counts[item[1]]
        if count>0 then
            local w=width*count/n
            ui.line(p,"qualityBar"..i,x,y,w,8,item[2])
            x=x+w
        end
    end
    y=y+14
    local col=width/3
    local used,high=0,0
    for i,item in ipairs(levels) do
        local count=t.counts[item[1]]
        if count>0 then
            if used==3 then y,used,high=y+high+4,0,0 end
            local text=count.." "..legends[i]
            high=math.max(high,ui.label(p,"qualityCount"..i,text,used*col,y,col-6,item[2],small))
            used=used+1
        end
    end
    y=y+high+8
    local notes={}
    local pending=s.unknown.ambiguous or 0
    if pending>0 then notes[#notes+1]=pending..(pending==1 and " destination needs an approach" or " destinations need an approach") end
    if t.unresolved>pending then notes[#notes+1]="Map unavailable for "..(t.unresolved-pending) end
    if t.noReference>0 then notes[#notes+1]=t.noReference.." without a known resting location" end
    if s.missing and s.missing>0 then notes[#notes+1]="Some resting locations could not be mapped" end
    if #notes>0 then
        y=y+ui.label(p,"coverageNotes",table.concat(notes," · "),0,y,width,muted,small)+7
    end
    return y
end

local function columns(p,key,y,width,name,distance,grade,quality,color,header)
    local q=width-188
    local g=q-86
    local d=g-106
    local h=ui.label(p,key.."Name",name,28,y+6,d-34,header and muted or white,small)
    h=math.max(h,right(p,key.."Yards",distance,d,y+6,98,muted))
    h=math.max(h,right(p,key.."Grade",grade,g,y+6,78,grade=="Distant" and gold or muted))
    h=math.max(h,right(p,key.."Quality",quality,q,y+6,165,color))
    if not header then right(p,key.."Arrow",">",width-20,y+6,14,teal) end
    return h+13
end

return function(p,s,width,query,filtered)
    local function empty(message)
        return ui.label(p,"coverageEmpty",message,0,4,width,muted)+10,0
    end
    if not s.collecting then
        return empty("Turn on Remember Navigator positions in Travel settings to see coverage.")
    end
    if #s.rows==0 then return empty("No matching destinations.") end
    if not s.sites then return empty("Unable to find resting locations for your faction.") end
    local y=overview(p,s,width,filtered)
    ui.label(p,"tableTitle","Destinations",0,y+5,width-206,white,"name")
    local control=option("qualityFilter",choices[filter],function()
        p.qualityOpen=not p.qualityOpen
        p.ageOpen,p.categoryOpen=nil,nil
    end)
    chevron(button(p,"qualityFilter",control,width-198,y,198,28,filter==1 and white or teal,rail,nil,normal),p.qualityOpen)
    y=y+34
    if p.qualityOpen then
        local size=(width-8)/3
        for i,title in ipairs(choices) do
            local key="qualityOption"..i
            local choose=option(key,title,function()
                filter=i
                p.qualityOpen=nil
            end)
            button(p,key,choose,(i-1)*(size+4),y,size,28,filter==i and teal or white,rail,nil,normal)
        end
        y=y+34
    end
    local h=columns(p,"coverageHeader",y,width,"Destination","Closest known","Proximity","Placement quality",muted,true)
    ui.line(p,"coverageHead",0,y,width,h,card,-2)
    y=y+h
    local found=0
    for _,row in ipairs(s.rows) do
        local g=s.optimisation.byDestination[row.key]
        local quality=g and g.quality or "Unknown"
        local improve=quality=="Improvement available" or quality=="Significant improvement"
        if filter==1 or filter==2 and improve or filter==3 and quality=="Unknown" then
            found=found+1
            local text=quality
            if not g then text=row.reason=="ambiguous" and "Choose approach" or "Map unavailable"
            elseif g.reason then text=g.reason=="reference" and "No known resting location" or "No position" end
            local key="coverageRow"..found
            local height=columns(p,key,y,width,row.name,yards(row.yards),row.grade,text,colors[quality])
            highlight(p,key.."Name",row.name,query)
            ui.line(p,key.."End",0,y+height-p.stroke,width,p.stroke,rule)
            local control=option(key,row.name,function() open(row.key,row.approach) end,nil,
                row.key.."/"..(row.approach or ""))
            local pin=row.target and entrance(row.key,row.approach)
            local inset=pin and 24 or 0
            button(p,key,control,inset,y,width-inset,height,white).caption:Hide()
            if pin then ui.mapLink(p,key,row.name,pin,1,y+height/2-11,22,22) end
            y=y+height
        end
    end
    if found==0 then
        y=y+ui.label(p,"coverageNone","No destinations match this placement filter.",6,y+10,width-12,muted)+16
    end
    return y,found
end
