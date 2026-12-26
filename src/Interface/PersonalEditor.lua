-- One draft per window. Edit boxes survive cosmetic repaints, never a new draft.
local ui,button,option,normal,white,muted,teal,gold,rail,card,
    repaint,canEdit,border,glyph,danger,violet,finish=...
local active,red={.07,.18,.21},{1,.53,.49}
local limits={name=54,note=120,zone=100,coords=48}
local function close(w)
    for _,box in pairs(w.placeBoxes or {}) do box:ClearFocus() box:Hide() end
    w.placeDraft=nil
end
local function open(w,item)
    close(w)
    w.closePlace=function() close(w) end
    w.page.ageOpen=nil
    w.page.offsets.placeEditor=0
    local map,x,y=Personal.here()
    local d={here={map,x,y},manual=item~=nil or not map,expanded=item~=nil,
        category="General",icon="Pin",favourite=false,name="",note="",focus=true}
    if item then
        local p=item.approaches[1]
        map,x,y=p.map,p.x,p.y
        d.id,d.name,d.note=item.personal,item.name,item.note
        d.category,d.icon,d.favourite=item.category,item.icon,item.favourite
        d.custom=d.icon~=(Personal.defaults[d.category] or "Pin")
    end
    d.hint=map
    d.zone=map and Directory.mapName(map) or ""
    d.coords=map and ("%.4f, %.4f"):format(x*100,y*100) or ""
    d.original={map,x,y,d.zone,d.coords}
    w.placeDraft=d
end

local function accept(w,point)
    if not w.placeDraft then open(w) end
    local d=w.placeDraft
    d.picked,d.manual,d.dirty,d.menu,d.error=point,false,true,nil,nil
    d.hint=point[1]
    d.zone=Directory.mapName(point[1])
    d.coords=("%.4f, %.4f"):format(point[2]*100,point[3]*100)
    d.original={point[1],point[2],point[3],d.zone,d.coords}
    for _,key in ipairs({"zone","coords"}) do
        local box=w.placeBoxes and w.placeBoxes[key]
        if box then box.draft=nil end
    end
    w.page.offsets.placeEditor=0
end

local function save(w,d)
    if w.placeDraft~=d or d.confirm then return end
    local map,x,y=unpack(d.picked or d.here)
    if d.manual then
        local p=d.original
        if p[1] and d.zone==p[4] and d.coords==p[5] then
            map,x,y=p[1],p[2],p[3]
        else
            map,x,y=Personal.parse(d.zone,d.coords,d.hint)
            if not map then d.error=x return end
        end
    end
    d.map,d.x,d.y=map,x,y
    local id,reason=Personal.save(d.id,d)
    if not id then d.error=reason return end
    close(w)
    finish(w,id)
end

local function input(w,d,key,x,y,width)
    local page=w.page
    w.placeBoxes=w.placeBoxes or {}
    local box=w.placeBoxes[key]
    if not box then
        box=CreateFrame("EditBox",nil,page.frame)
        w.placeBoxes[key]=box
        box:SetAutoFocus(false)
        box:SetMaxLetters(limits[key])
        box:SetHeight(28)
        w.skin.font(box,"caption",w.layout)
        box:SetTextColor(unpack(white))
        box:SetScript("OnTextChanged",function(self,typed)
            local draft=w.placeDraft
            if typed and draft and self.draft==draft then
                local value=self:GetText()
                if issecretvalue and issecretvalue(value) then value="" end
                draft[key],draft.dirty=value,true
            end
        end)
        local function bind(event,action)
            box:SetScript(event,function(self)
                local draft=w.placeDraft
                if draft and draft==self.draft and draft.visible[key] and w.skin.safe() and canEdit() then
                    action(draft)
                end
            end)
        end
        bind("OnTabPressed",function(draft)
            local order=draft.order
            local step=IsShiftKeyDown() and -1 or 1
            w.placeBoxes[order[(draft.visible[key]-1+step)%#order+1]]:SetFocus()
        end)
        bind("OnEscapePressed",function() close(w) repaint() end)
        bind("OnEnterPressed",function(draft) save(w,draft) repaint() end)
    end
    if box.draft~=d then box.draft=d box:SetText(d[key]) end
    table.insert(d.order,key)
    d.visible[key]=#d.order
    border(page,"placeInput"..key,x,y,width,28,muted)
    ui.place(box,page.frame,x+6,y)
    box:SetWidth(width-12)
    box:Show()
end

local function list(w,p,size,hits,height)
    local d=w.placeDraft
    local top=ui.label(p,"placeList","PERSONAL",0,4,size,gold,"GameFontNormalSmall")+14
    local key="editList"
    for i,hit in ipairs(hits) do
        local item=hit.destination
        local h=ui.label(p,"item"..i,item.name,8,top+6,size-16,white,"caption")
        h=h+ui.label(p,"area"..i,item.approaches[1].area,8,top+h+8,size-16,muted,"GameFontNormalSmall")+14
        local selected=item.personal==d.id
        ui.line(p,"placeCard"..i,0,top,size,h,selected and active or card,-1)
        if selected then
            ui.line(p,"placeChosen",0,top,3,h,teal)
            local offset=p.offsets[key] or 0
            if d.focus and (top<offset or top+h>offset+height) then p.offsets[key]=top end
        elseif not d.confirm then
            local slot="switchPlace"..i
            local pick=option(slot,item.name,function()
                if w.placeDraft~=d then return end
                if d.dirty then d.confirm=item w.page.offsets.placeEditor=0 else open(w,item) end
            end,nil,d)
            button(p,slot,pick,0,top,size,h,white).caption:Hide()
        end
        top=top+h+5
    end
    return top
end

local function render(w,span)
    local d,p=w.placeDraft,w.page
    local width=math.min(span,430)
    local x=math.floor((span-width)/2)
    local y=4
    d.order,d.visible={},{}
    local function action(key,title,fn,left,top,size,on,color,palette,identity)
        key="personal"..key
        local control=option(key,title,function()
            if w.placeDraft~=d then return end
            d.error=nil
            fn()
        end,nil,identity or d)
        return button(p,key,control,left,top,size,28,color or (on and teal or white),
            on and active or rail,nil,palette or normal)
    end
    local function text(key,s,left,top,size,color,face)
        return ui.label(p,"placeForm"..key,s,left,top,size,color or muted,face or "GameFontNormalSmall")
    end
    text("title",d.id and "Edit destination" or "Quick save",x,y,width-110,white,"name")
    text("scope","Account-wide",x+width-98,y,98,gold)
    y=y+26
    if d.confirm then
        local deleting=d.confirm==true
        local title=deleting and "Delete this destination for every character on this account?"
            or "Discard your changes and edit another destination?"
        y=y+text("question",title,x,y,width,gold)+6
        y=y+text("target",deleting and d.name or d.confirm.name,x,y,width,white,"name")+12
        action("Keep","Keep editing",function() d.confirm=nil end,x,y,120)
        action("Confirm",deleting and "Confirm delete" or "Discard changes",function()
            if deleting then
                if Personal.remove(d.id) then close(w) finish(w,nil) end
            else open(w,d.confirm) end
        end,x+width-144,y,144,false,red,danger)
        y=y+34
    else
        text("name","Name",x,y+6,53)
        input(w,d,"name",x+56,y,width-94)
        local star=action("Star","Favourite",function()
            d.favourite=not d.favourite d.dirty=true
        end,x+width-32,y,32,d.favourite)
        star.caption:Hide()
        star.symbol=star.symbol or glyph(star,9,7,5,18,gold)
        star.symbol:SetVertexColor(unpack(d.favourite and gold or muted))
        y=y+36
        local half=math.floor((width-6)/2)
        local third=math.floor((width-8)/3)
        action("Here","My location",function()
            if not d.here[1] then d.here={Personal.here()} end
            if d.here[1] then d.manual=false d.picked=nil d.dirty=true
            else d.error="Location unavailable. Enter a zone and coordinates." end
        end,x,y,third,not d.manual and not d.picked)
        action("Manual","Coordinates",function() d.manual=true d.dirty=true end,
            x+third+4,y,third,d.manual)
        action("Map","Pick on map",function()
            for _,box in pairs(w.placeBoxes) do box:ClearFocus() end
            if not w.skin.picker.begin() then
                d.error="Open the world map, then choose Pick on map again. You can also enter coordinates."
            end
        end,x+2*third+8,y,width-2*third-8,d.picked and not d.manual)
        y=y+34
        if d.manual then
            text("zone","Zone or map ID",x,y,half)
            text("coords","X, Y  (0–100)",x+half+6,y,half)
            input(w,d,"zone",x,y+18,half)
            input(w,d,"coords",x+half+6,y+18,half)
            y=y+52
        else
            local map,a,b=unpack(d.picked or d.here)
            y=y+text("here",("%s · %.2f, %.2f"):format(Directory.mapName(map),a*100,b*100),
                x,y+3,width,violet,"caption")+12
        end
        text("category","Category",x,y+6,80)
        action("Category",d.category.."  +",function() d.menu=not d.menu end,x+85,y,width-85,d.menu)
        y=y+34
        if d.menu then
            local size=math.floor((width-8)/3)
            for i,name in ipairs(Personal.categories) do
                action("Cat"..i,name,function()
                    d.category,d.menu,d.dirty=name,nil,true
                    if not d.custom then d.icon=Personal.defaults[name] or "Pin" end
                end,x+(i-1)%3*(size+4),y+math.floor((i-1)/3)*32,size,d.category==name)
            end
            y=y+math.ceil(#Personal.categories/3)*32
        end
        if not d.id then
            action("Extras",d.expanded and "−  Map icon and note" or "+  Map icon and note",
                function() d.expanded=not d.expanded end,x,y,width,d.expanded,teal)
            y=y+34
        end
        if d.expanded then
            text("icon","Map icon",x,y+6,70)
            for i,name in ipairs(Personal.icons) do
                local b=action("Glyph"..i,name,function()
                    d.icon,d.custom,d.dirty=name,true,true
                end,x+74+(i-1)*36,y,32,d.icon==name)
                b.caption:Hide()
                b.symbol=b.symbol or glyph(b,Personal.cells[name],7,5,18,violet)
                b.symbol:SetVertexColor(unpack(d.icon==name and teal or violet))
            end
            y=y+34
            text("note","Note",x,y+6,52)
            input(w,d,"note",x+56,y,width-56)
            y=y+36
        end
        if d.error then y=y+text("error",d.error,x,y,width,red)+6 end
        ui.line(p,"personalRule",x,y,width,p.stroke,muted)
        y=y+10
        if d.id then
            action("Delete","Delete",function()
                d.confirm=true p.offsets.placeEditor=0
            end,x,y,72,false,red,danger)
        end
        action("Cancel","Cancel",function() close(w) end,x+width-216,y,76)
        action("Save",d.id and "Save changes" or "Save destination",function() save(w,d) end,
            x+width-134,y,134,true)
        y=y+34
    end
    for key,box in pairs(w.placeBoxes or {}) do
        if not d.visible[key] then box:ClearFocus() box:Hide() end
    end
    if d.focus and d.visible.name then d.focus=nil w.placeBoxes.name:SetFocus() end
    return y
end
return {open=open,render=render,list=list,accept=accept}
