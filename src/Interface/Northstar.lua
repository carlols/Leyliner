-- World map only. HBD owns projection, parenting and placement. All visual
-- state below is private to the current Main and independent of travel.
local current, getSkin = ...
local path=mediaRoot
local atlas=path.."Northstar"
local ice,gold,mint={.76,.88,.98},{1,.81,.5},{.38,.91,.84}
local colors={ice,gold,mint}
local violet={.83,.69,1}
local white,muted={.96,.98,1},{.69,.8,.86}
local owner,active,pool={},{},{}
local tip,hovered,skin
local function anchor(o,parent,x,y)
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
end
local function cell(t,i)
    t:SetTexture(atlas)
    t:SetVertexColor(1,1,1)
    t:SetTexCoord(i/4,(i+1)/4,0,1)
end
local function artwork(t,e)
    if not e.personal then return cell(t,e.kind) end
    local n=Personal.cells[e.icon]
    local x,y=n%8,math.floor(n/8)
    t:SetTexture(path.."OrbitIcons")
    t:SetTexCoord(x/8,(x+1)/8,y/2,(y+1)/2)
    t:SetVertexColor(unpack(e.color))
end
local function hideTip()
    hovered=nil
    if tip then tip:Hide() end
end

-- A single reusable, non-interactive card, anchored away from the mouse.
local function tooltip(pin)
    local group=pin.group
    if not group or group[1]~=pin or not pin.enabled then return hideTip() end
    if not tip then
        tip=CreateFrame("Frame",nil,UIParent)
        tip:SetFrameStrata("TOOLTIP")
        tip:SetClampedToScreen(true)
        tip:EnableMouse(false)
        tip.items={text={},icon={},rule={}}
        local edge=tip:CreateTexture(nil,"BACKGROUND",nil,-1)
        edge:SetPoint("TOPLEFT",tip,"TOPLEFT",-1,1)
        edge:SetPoint("BOTTOMRIGHT",tip,"BOTTOMRIGHT",1,-1)
        edge:SetColorTexture(.3,.42,.51,1)
        local bg=tip:CreateTexture(nil,"BACKGROUND")
        bg:SetAllPoints(tip)
        bg:SetColorTexture(.04,.08,.12,1)
        local sky=tip:CreateTexture(nil,"BACKGROUND",nil,1)
        sky:SetTexture(path.."ScenicHeader")
        sky:SetTexCoord(.36,1,0,1)
        sky:SetPoint("TOPRIGHT",tip,"TOPRIGHT",0,0)
        sky:SetSize(216,49)
    end
    local width=math.min(324,UIParent:GetWidth()-16)
    local used={text=0,icon=0,rule=0}
    local function item(kind)
        local index=used[kind]+1
        used[kind]=index
        local o=tip.items[kind][index]
        if not o then
            o=kind=="text" and tip:CreateFontString(nil,"OVERLAY") or tip:CreateTexture(nil,"BORDER")
            tip.items[kind][index]=o
        end
        o:Show()
        return o
    end
    local function text(s,x,y,w,c,style,justify)
        local o=item("text")
        skin.font(o,style or "GameFontNormalSmall")
        o:SetTextColor(unpack(c))
        o:SetJustifyH(justify or "LEFT")
        o:SetWordWrap(true)
        o:SetNonSpaceWrap(true)
        if o.SetMaxLines then o:SetMaxLines(2) end
        o:SetWidth(w)
        o:SetText(s)
        anchor(o,tip,x,y)
        return math.ceil(o:GetStringHeight())
    end
    local function rule(y)
        local line=item("rule")
        anchor(line,tip,0,y)
        line:SetSize(width,y==0 and 2 or 1)
        if y==0 then line:SetColorTexture(unpack(gold)) else line:SetColorTexture(.18,.28,.35,1) end
    end
    local first=pin.entry
    local multiple=#group>1
    local same,shared,places=true,true,0
    for _,other in ipairs(group) do
        local e=other.entry
        if e.personal then places=places+1 end
        if e.place~=first.place or e.point.map~=first.point.map then shared=false end
        if e.point.map~=first.point.map or e.point.x~=first.point.x or e.point.y~=first.point.y then same=false end
    end
    local noun=places==0 and "Navigators" or places==#group and "destinations" or "markers"
    local title=multiple and (shared and first.place or "Nearby "..noun) or first.name
    rule(0)
    text("L E Y L I N E R",12,6,width-24,gold,"GameFontHighlightSmall")
    local y=math.max(49,25+text(title,12,21,width-24,white,"name"))
    for i,other in ipairs(group) do
        if i>6 or (i>1 and y+174>UIParent:GetHeight()) then
            rule(y)
            y=y+14+text("+"..(#group-i+1).." more "..noun,12,y+7,width-24,muted)
            break
        end
        local e=other.entry
        rule(y)
        local icon=item("icon")
        artwork(icon,e)
        icon:SetSize(24,24)
        anchor(icon,tip,9,y+10)
        local label=multiple and e.name or e.label or e.place
        local detail=multiple and (shared and (e.label or e.zone) or e.place)
            or (e.label and e.place or e.fresh and "Current report" or "Saved position")
        local age=e.fresh and not e.pointAge and "Just reported" or e.pointAgeText
        if e.personal then
            label=multiple and e.name or e.category
            detail=multiple and (e.category.." · "..e.zone) or e.note~="" and e.note or e.zone
            age=e.favourite and "Favourite" or "Personal"
        end
        local size=width-53
        local h=text(label,40,y+6,size-(e.fresh and 82 or 0),multiple and white or gold,"caption")
        local second=y+8+h
        local detailH=text(detail,40,second,size-115,muted)
        local stamp=text(age,width-126,second,113,e.color,nil,"RIGHT")
        if e.fresh then text("In party",width-96,y+6,83,mint,"GameFontHighlightSmall","RIGHT") end
        y=second+math.max(detailH,stamp)+7
    end
    rule(y)
    local footer=multiple and not shared and (#group.." "..noun) or first.zone
    local footH=text(footer,12,y+7,width-135,muted)
    if same then
        text(("%.1f, %.1f"):format(first.point.x*100,first.point.y*100),width-118,y+7,105,mint,nil,"RIGHT")
    else
        text("Saved positions",width-118,y+7,105,muted,nil,"RIGHT")
    end
    for kind,list in pairs(tip.items) do
        for i=used[kind]+1,#list do list[i]:Hide() end
    end
    tip:SetSize(width,y+math.max(16,footH)+14)
    tip:ClearAllPoints()
    local left=pin.x>UIParent:GetWidth()/2
    tip:SetPoint(left and "RIGHT" or "LEFT",pin.frame,left and "LEFT" or "RIGHT",left and -9 or 9,0)
    tip:Show()
end

local function enable(pin,on)
    if pin.enabled==on then return end
    pin.enabled=on
    local f=pin.frame
    f:SetAlpha(on and 1 or 0)
    if f.SetMouseMotionEnabled and f.SetMouseClickEnabled then
        f:SetMouseMotionEnabled(on)
        f:SetMouseClickEnabled(false)
    else f:EnableMouse(on) end
    if not on and hovered==pin then hideTip() end
end

local function create()
    local f=CreateFrame("Frame",nil,UIParent)
    f:Hide()
    local pin={frame=f,art=f:CreateTexture(nil,"ARTWORK"),disc=f:CreateTexture(nil,"OVERLAY"),
        count=f:CreateFontString(nil,"OVERLAY")}
    pin.art:SetAllPoints(f)
    cell(pin.disc,3)
    pin.disc:SetSize(22,22)
    pin.disc:SetPoint("CENTER",f,"TOPRIGHT",-3,-3)
    pin.count:SetPoint("CENTER",pin.disc,"CENTER",0,0)
    skin.font(pin.count,"GameFontHighlightSmall")
    pin.count:SetTextColor(unpack(white))
    f:SetScript("OnEnter",function()
        if pin.enabled and skin.safe() then
            hovered=pin
            if not pcall(tooltip,pin) then hideTip() end
        end
    end)
    local function leave() if hovered==pin then hideTip() end end
    f:SetScript("OnLeave",leave)
    f:SetScript("OnHide",leave)
    enable(pin,false)
    return pin
end

local function render(pin,e,size)
    local f=pin.frame
    if not e.personal then
        if pin.rim then pin.rim:Hide() pin.ink:Hide() end
        if pin.personal then
            pin.art:ClearAllPoints()
            pin.art:SetAllPoints(f)
        end
    else
        if not pin.rim then
            local function square(layer)
                local t=f:CreateTexture(nil,"BACKGROUND",nil,layer)
                t:SetPoint("CENTER",f,"CENTER",0,0)
                t:SetRotation(math.pi/4)
                return t
            end
            pin.rim,pin.ink=square(0),square(1)
            pin.ink:SetColorTexture(.08,.07,.15,1)
        end
        pin.rim:SetSize(size*.73,size*.73)
        pin.rim:SetColorTexture(unpack(violet))
        pin.ink:SetSize(size*.62,size*.62)
        pin.rim:Show()
        pin.ink:Show()
        pin.art:ClearAllPoints()
        pin.art:SetPoint("CENTER",f,"CENTER",0,0)
        pin.art:SetSize(size*.49,size*.49)
    end
    artwork(pin.art,e)
    pin.personal,pin.kind,pin.icon,pin.sizeDrawn=e.personal,e.kind,e.icon,size
end

local function remove(peer,pin)
    pin.retired=true
    enable(pin,false)
    pin.frame:Hide()
    -- Never recycle a frame while a provider could still reference it.
    if pcall(pin.lib.RemoveWorldMapIcon,pin.lib,owner,pin.frame) then
        active[peer]=nil
        pin.entry,pin.group,pin.lib,pin.retired=nil,nil,nil,nil
        pool[#pool+1]=pin
    end
end
local function clear()
    hideTip()
    for peer,pin in pairs(active) do remove(peer,pin) end
end

local function library()
    if not LibStub or not LibStub.GetLibrary then return end
    local lib=LibStub:GetLibrary("HereBeDragons-Pins-2.0",true)
    if lib and type(lib.AddWorldMapIconMap)=="function" and type(lib.RemoveWorldMapIcon)=="function" then return lib end
end

-- A saved personal point never ages. Rebuild only after a local change or
-- a visibility change, keeping the map tick independent of note lengths.
local places,revision,visibility,highlights={}
local function personalEntries(prefs)
    if revision==Personal.revision and visibility==prefs.placeMarkers and highlights==prefs.markerStars then
        return places
    end
    places={}
    Personal.each(function(key,row)
        if prefs.placeMarkers=="all" or row.favourite then
            local star=row.favourite and prefs.markerStars
            local area=Directory.mapName(row.map)
            places[key]={personal=true,point=row,place=area,zone=area,name=row.name,icon=row.icon,
                category=row.category,note=row.note,favourite=row.favourite,
                kind=star and 1.5 or .5,color=star and gold or violet}
        end
    end)
    revision,visibility,highlights=Personal.revision,prefs.placeMarkers,prefs.markerStars
    return places
end
local function update()
    skin=getSkin()
    local prefs=skin and skin.mapOptions()
    local db,id=current()
    if not prefs or not db or Database.identity(db,id)~="main" then return clear() end
    local lib=library()
    if not lib then return clear() end
    local flag=prefs.markerContinents and HBD_PINS_WORLDMAP_SHOW_CONTINENT or 0
    local keep={}
    local function register(key,e)
        local p=e.point
        local pin=active[key]
        if pin then
            local old=pin.entry.point
            if pin.retired or pin.lib~=lib or pin.main~=id or pin.flag~=flag or p.map~=old.map or p.x~=old.x or p.y~=old.y then
                remove(key,pin)
                pin=nil
            end
        end
        local size=28*prefs.markerSize/100
        if not pin and not active[key] then
            pin=table.remove(pool) or create()
            pin.entry,pin.lib,pin.main,pin.flag=e,lib,id,flag
            active[key]=pin
            pin.frame:SetSize(size,size)
            local ok,accepted=pcall(lib.AddWorldMapIconMap,lib,owner,pin.frame,p.map,p.x,p.y,flag)
            if not ok or not accepted then remove(key,pin) pin=nil end
        end
        if pin then
            pin.entry=e
            if pin.frame:GetWidth()~=size then pin.frame:SetSize(size,size) end
            if pin.kind~=e.kind or pin.icon~=e.icon or pin.sizeDrawn~=size then render(pin,e,size) end
            keep[key]=true
        end
    end
    if prefs.rememberPositions and prefs.markers~="off" then
        for _,row in ipairs(Database.links(db,id)) do
            local e=Directory.read(id,row.peer,true)
            if e.point and (prefs.markers=="all" or e.favourite) then
                e.name=Directory.clean(row.name,100) or "Navigator"
                e.kind=e.fresh and 2 or e.favourite and prefs.markerStars and 1 or 0
                e.color=colors[e.kind+1]
                register(row.peer,e)
            end
        end
    end
    if prefs.placeMarkers~="off" then
        for key,e in pairs(personalEntries(prefs)) do register(key,e) end
    end
    for peer,pin in pairs(active) do if not keep[peer] then remove(peer,pin) end end
end

-- Use actual centers after HBD/OpenMap placement. A collapsed member
-- stays attached with no hit area so zooming apart restores it naturally.
local function layout(refreshTip)
    local prior=hovered and hovered.group
    local shown={}
    for peer,pin in pairs(active) do
        local f=pin.frame
        pin.group=nil
        if not pin.retired and f:IsVisible() then
            local x,y=f:GetCenter()
            if x and y then
                local scale=f:GetEffectiveScale()/UIParent:GetEffectiveScale()
                pin.x,pin.y,pin.size,pin.peer=x*scale,y*scale,f:GetWidth()*scale,peer
                shown[#shown+1]=pin
            end
        end
    end
    table.sort(shown,function(a,b)
        local x,y=a.entry,b.entry
        if x.kind~=y.kind then return x.kind>y.kind end
        if x.name~=y.name then return x.name<y.name end
        return a.peer<b.peer
    end)
    local leaders={}
    for _,pin in ipairs(shown) do
        for _,lead in ipairs(leaders) do
            if (lead.x-pin.x)^2+(lead.y-pin.y)^2 < ((lead.size+pin.size)/2)^2 then
                pin.group=lead.group
                table.insert(pin.group,pin)
                break
            end
        end
        if not pin.group then
            pin.group={pin}
            leaders[#leaders+1]=pin
        end
    end
    for _,pin in pairs(active) do
        local group=pin.group
        enable(pin,group~=nil and group[1]==pin)
        if pin.enabled and pin.badge~=#group then
            pin.badge=#group
            if #group>1 then
                pin.count:SetText(tostring(#group))
                pin.count:Show()
                pin.disc:Show()
            else pin.count:Hide() pin.disc:Hide() end
        end
    end
    if hovered then
        if not refreshTip and prior then
            if #prior~=#hovered.group then refreshTip=true end
            for i,pin in ipairs(prior) do
                if pin~=hovered.group[i] then refreshTip=true break end
            end
        end
        if refreshTip then tooltip(hovered) end
    end
end

local elapsed,refresh=0,0
local function tick(dt)
    if not WorldMapFrame or not WorldMapFrame.IsShown or not WorldMapFrame:IsShown() then
        if next(active) then clear() end
        refresh=0
        return
    end
    elapsed,refresh=elapsed+dt,refresh-dt
    if elapsed<.15 then return end
    elapsed=0
    local sync=refresh<=0
    if sync then update() refresh=.6 end
    if next(active) then layout(sync) end
end
return function(dt)
    if not next(active) and (not WorldMapFrame or not WorldMapFrame.IsShown or not WorldMapFrame:IsShown()) then
        refresh=0
        return
    end
    if not getSkin().safe() then return hideTip() end
    if not pcall(tick,dt) then pcall(clear) end
end
