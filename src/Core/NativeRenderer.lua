-- Native presentation only. The host owns the controller and event loop.
local Renderer = {}
local navy, slate, surface = {.046,.069,.10,.98}, {.27,.34,.41}, {.085,.145,.20}
local teal, white, muted = {.39,.85,.79}, {.95,.96,.98}, {.66,.72,.78}
local gold, red, green = {.95,.78,.43}, {.91,.46,.46}, {.40,.84,.55}

local function plain(s)
    return (s:gsub("|","||"))
end

local function place(region, parent, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
end

local function fill(parent, layer, color, inset)
    local t = parent:CreateTexture(nil,layer)
    t:SetPoint("TOPLEFT",parent,"TOPLEFT",inset,-inset)
    t:SetPoint("BOTTOMRIGHT",parent,"BOTTOMRIGHT",-inset,inset)
    t:SetColorTexture(unpack(color))
    return t
end

local function window(width, strata, skin)
    local f = CreateFrame("Frame",nil,UIParent)
    f:SetSize(width,200)
    f:SetPoint("CENTER",UIParent,"CENTER",0,0)
    f:SetFrameStrata(strata)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    fill(f,"BACKGROUND",slate,0)
    local inner = fill(f,"BORDER",navy,1)
    local bar = CreateFrame("Frame",nil,f)
    bar:SetSize(width-104,38)
    place(bar,f,1,1)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    local w = {frame=f,inner=inner,bar=bar,width=width,buttons={},labels={},lines={}}
    bar:SetScript("OnDragStart",function()
        w.dragging = true
        f:StartMoving()
    end)
    local function stop()
        if not w.dragging then return end
        w.dragging = false
        f:StopMovingOrSizing()
        if skin then skin.rememberPosition(f) end
        f:SetUserPlaced(false)
    end
    bar:SetScript("OnDragStop",function()
        stop()
        if skin then skin.refreshPreferences() end
    end)
    bar:SetScript("OnHide",stop)
    f:Hide()
    return w
end

local function newLabel(w,font)
    local l = w.frame:CreateFontString(nil,"OVERLAY",w.skin and "GameFontHighlight" or font or "GameFontHighlight")
    l:SetJustifyH("LEFT")
    l:SetWordWrap(true)
    l:SetNonSpaceWrap(true)
    if w.skin then w.skin.font(l,font,w.layout) end
    return l
end

local function textHeight(l,s,width)
    l:SetWidth(width)
    l:SetText(plain(s))
    return math.max(16,math.ceil(l:GetStringHeight()))
end

local function label(w,key,s,x,y,width,color,font)
    local l = w.labels[key]
    if not l then
        l = newLabel(w,font)
        w.labels[key] = l
    end
    place(l,w.frame,x,y)
    l:SetTextColor(unpack(color or white))
    l:Show()
    l.used = true
    return textHeight(l,s,width)
end

local function line(w,key,x,y,width,height,color,sublevel)
    local t = w.lines[key]
    if not t then
        -- Each pooled key keeps its draw order across repaints.
        t = w.frame:CreateTexture(nil,key == "track" and "BORDER" or "ARTWORK",nil,sublevel or 0)
        w.lines[key] = t
    end
    place(t,w.frame,x,y)
    t:SetSize(width,height)
    t:SetColorTexture(unpack(color))
    t:Show()
    t.used = true
end

local tips = {
    resetScale="Restore the window scale to 100%.",
    centerWindow="Center Leyliner without changing its scale.",
    confirmRemove="The other account keeps its own copy.",
    register="Review your party member before sending a request.",
}

-- Leyliner explains these actions inline. Earlier hosts still need the tips.
local legacyManageTips = {
    remove="Review this local registration before removing it.",
    refresh="Check the current names with both characters.",
    retry="Repeat the request with fresh consent.",
}

local function makeButton(w,key)
    local b = CreateFrame("Button",nil,w.frame)
    b:RegisterForClicks("LeftButtonUp")
    local bg = fill(b,"BACKGROUND",surface,0)
    b.surface = bg
    local feedback = w.skin and w.skin.buttonFeedback
    if not feedback then fill(b,"HIGHLIGHT",{.4,.8,1,.14},0) end
    b.caption = b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    if w.skin then w.skin.font(b.caption,"caption",w.layout) end
    b.caption:SetPoint("CENTER",b,"CENTER",0,0)
    b:SetScript("OnMouseDown",function(_,mouse)
        if mouse == "LeftButton" then
            b.pressed = b.action
            if feedback then return feedback(b,true) end
            bg:SetColorTexture(.15,.31,.38,b.setting and .28 or 1)
        end
    end)
    local function release()
        if feedback then return feedback(b,false) end
        bg:SetColorTexture(unpack(b.restColor or surface))
    end
    b:SetScript("OnMouseUp",release)
    b:SetScript("OnClick",function(_,mouse)
        local pressed = b.pressed
        b.pressed = nil
        if mouse == "LeftButton" and pressed and pressed == b.action then pressed() end
    end)
    local function leave()
        if feedback then b.hovered=false feedback(b) end
        if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    end
    b:SetScript("OnEnter",function()
        if feedback then b.hovered=true feedback(b) end
        local tip = tips[key] or (not w.skin and legacyManageTips[key])
        if tip and GameTooltip and GameTooltip.IsOwned then
            GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
            GameTooltip:SetText(tip)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave",leave)
    b:SetScript("OnHide",function()
        b.pressed,b.hovered = nil,false
        release()
        leave()
        if feedback then b:SetScript("OnUpdate",nil) b.blend,b.target = 0,0 end
    end)
    return b
end

local function button(w,key,control,x,y,width,color)
    if not control then return end
    local b = w.buttons[key] or makeButton(w,key)
    w.buttons[key] = b
    if b.action ~= control.click then b.pressed = nil end
    b.action = control.click
    b.caption:SetText(plain(control.label))
    b.caption:SetTextColor(unpack(color or white))
    place(b,w.frame,x,y)
    b:SetSize(width,26)
    b.used = true
    b:Show()
    return b
end

local function recycle(w,visible)
    for _,pool in ipairs({w.buttons,w.labels,w.lines}) do
        for _,item in pairs(pool) do
            if not item.used or not visible then
                item:Hide()
                if item.portraitFallback then item:SetTexture(item.portraitFallback) end
                item.action = nil
            end
            item.used = nil
        end
    end
end

local function fitLimit(w,height)
    local width, available = UIParent:GetWidth(), UIParent:GetHeight()
    if width>0 and available>0 then
        return math.min(width/(w.width+12),available/(height+12)),width,available
    end
end

local function finish(w,height,visible)
    recycle(w,visible)
    if not visible then w.frame:Hide() return end
    w.frame:SetHeight(height)
    local limit,width,available = fitLimit(w,height)
    if limit then
        if w.skin then w.skin.fit(w,limit,width,available)
        else w.frame:SetScale(math.min(1,limit)) end
    end
    w.frame:Show()
end

local function header(w,title,close)
    label(w,"title",title,18,13,w.width-112,teal,"GameFontNormalLarge")
    button(w,"close",close,w.width-82,8,66,muted)
    line(w,"rule",16,42,w.width-32,1,slate)
end

local function paragraph(w,key,text,y,color)
    if not text then return y end
    local x = w.inset or 20
    return y+label(w,key,text,x,y,w.width-x-(w.margin or 20),color)+10
end

local function notices(w,v,y)
    y = paragraph(w,"notice",v.message,y,v.success and green or white)
    y = paragraph(w,"warning",v.warning,y,gold)
    if v.controls.dismiss then
        button(w,"dismiss",v.controls.dismiss,w.inset or 20,y,162,gold)
        y = y+36
    end
    return y
end

local rowWidth, rowHeight = 310, 34
local function roster(w,v,y)
    if not v.roster then return y end
    -- Reserve the tallest page before placing navigation, even if a long
    -- name or a second line occurs only on a different page.
    local reserve = v.role == "Main" and v.pageSize*rowHeight or 0
    for first=1,#v.roster,v.pageSize do
        local height = 0
        for i=first,math.min(first+v.pageSize-1,#v.roster) do
            local row = v.roster[i]
            local slot = i-first+1
            local function measure(key,text,offset,color)
                if row.control then
                    return label(w,key..slot,text,24,y+height+offset,rowWidth,color)
                end
                return textHeight(w.measure,text,rowWidth)
            end
            local h = measure("row",row.name,6,white)
            if row.detail then h = h+measure("detail",row.detail,h+8,gold)+4 end
            if row.control then button(w,row.control,v.controls[row.control],352,y+height,108,teal) end
            height = height+math.max(rowHeight,h+16)
            if row.control then line(w,"row"..slot,20,y+height-5,440,1,surface) end
        end
        reserve = math.max(reserve,height)
    end
    return y+reserve
end

-- A standard six-row page uses 436 units through Register Navigator.
-- Reserve two lines plus paragraph spacing for ordinary status messages.
local settingsBody, statusSpace = 436, 2*16+10
local function settings(w,v,title)
    local c = v.controls
    header(w,title,c.close)
    local y = paragraph(w,"role","REGISTRATION    /    "..(v.role or "Unavailable"),58,muted)
    if v.character then
        y = y+label(w,"name",v.character,20,y,440,white,"GameFontNormalLarge")+14
    end
    if v.prompt then
        y = paragraph(w,"pending","Respond in the separate registration window.",y,teal)
    elseif v.manage then
        local m = v.manage
        y = paragraph(w,"partner",m.name,y,teal)
        y = paragraph(w,"detail",m.detail,y,muted)
        y = paragraph(w,"confirm",m.confirm,y,gold)
        for _,key in ipairs({"refresh","retry","remove","confirmRemove","back"}) do
            if c[key] then
                local destructive = key == "remove" or key == "confirmRemove"
                button(w,key,c[key],20,y,212,destructive and red or white)
                y = y+34
            end
        end
    else
        y = paragraph(w,"intro",v.intro,y)
        if v.count and v.count > 0 then
            local heading = v.role == "Main" and ("Registered Navigators   "..v.count) or "Registered main"
            y = paragraph(w,"heading",heading,y,teal)
        end
        y = roster(w,v,y)
        if v.pages and (v.pages > 1 or (v.role == "Main" and c.register)) then
            -- Keep Register Navigator in place when the roster drops to one page.
            y = y+12
            if v.pages > 1 then
                button(w,"previous",c.previous,20,y,104)
                label(w,"page",v.page.." / "..v.pages,220,y+6,90,muted)
                button(w,"next",c.next,356,y,104)
            end
            y = y+42
        end
        if c.register then button(w,"register",c.register,136,y,208,teal) y=y+38 end
    end
    y = paragraph(w,"hint",v.hint,y,muted)
    local footerY = math.max(settingsBody,y)+statusSpace
    if not v.prompt then y = notices(w,v,y) end
    y = math.max(footerY,y)+4
    if v.footer then
        line(w,"footer",16,y,w.width-32,1,slate)
        y = paragraph(w,"footer",v.footer,y+10,muted)
    end
    finish(w,y+8,true)
end

local function dialog(w,v,title,close)
    local c, p = v.controls,v.prompt
    header(w,title,not p and close or nil)
    local y = 58
    if p then
        y = paragraph(w,"operation",p.title,y,teal)
        y = paragraph(w,"main","Main   "..p.main,y)
        y = paragraph(w,"navigator","Navigator   "..p.navigator,y)
        if p.previous then
            y = paragraph(w,"old","Previous   "..p.previous,y,muted)
            y = paragraph(w,"new","Current   "..p.current,y,teal)
        end
        y = paragraph(w,"body",p.text,y)
        local color = p.seconds <= 5 and red or p.seconds < 10 and gold or teal
        line(w,"track",20,y,320,4,slate)
        line(w,"time",20,y,320*p.seconds/30,4,color)
        y = paragraph(w,"seconds","Expires in "..p.seconds..(p.seconds == 1 and " second" or " seconds"),y+12,color)
        button(w,"decline",c.decline,20,y,148)
        button(w,"approve",c.approve,192,y,148,teal)
        button(w,"cancel",c.cancel,90,y,180,gold)
        y = y+38
    end
    y = notices(w,v,y)
    finish(w,paragraph(w,"footer",v.footer,y+4,muted)+10,true)
end

function Renderer.new(host)
    local skin = host.skin
    local layout = skin and skin.layout
    local panel = window(layout and layout.width or 480,"DIALOG",skin)
    local popup = window(skin and 452 or 360,"FULLSCREEN_DIALOG")
    panel.skin, popup.skin = skin, skin
    if skin then
        panel.layout, panel.inset, popup.inset = layout,layout.contentX,24
        panel.bar:SetSize(panel.width-2,layout.header-1)
        popup.bar:Hide()
    end
    panel.measure = newLabel(panel)
    panel.measure:Hide()
    -- Older hosts leave the title bar accessible. Orbit covers all controls.
    local shade = CreateFrame("Frame",nil,panel.frame)
    shade:SetPoint("TOPLEFT",panel.frame,"TOPLEFT",1,skin and -1 or -43)
    shade:SetPoint("BOTTOMRIGHT",panel.frame,"BOTTOMRIGHT",-1,1)
    shade:EnableMouse(skin ~= nil)
    if skin then shade:SetFrameLevel(panel.frame:GetFrameLevel()+5) end
    fill(shade,"BACKGROUND",{0,.025,.05,skin and .68 or .48},0)
    shade:Hide()
    local escape = CreateFrame("Frame",host.escapeName,UIParent)
    escape:Hide()
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames,host.escapeName) end
    if not skin then
        panel.frame:EnableMouseWheel(true)
        panel.frame:SetScript("OnMouseWheel",function(_,delta) host.scroll(delta) end)
    end
    local showing, updating, last = false, false, nil
    escape:SetScript("OnHide",function()
        if showing and not updating and not escape:IsShown() then
            host.dismiss()
        end
    end)
    local close = {label="Close",click=host.dismiss}
    local function paint(v)
        if skin then skin.filterNotice(v) end
        last = v
        updating = true
        local removal = skin and v.open and v.manage and v.manage.confirm
        if v.open and (v.prompt or removal) then shade:Show() else shade:Hide() end
        if skin and not v.open then
            skin.clearPages(panel)
        end
        if not v.open then finish(panel,0,false)
        elseif skin then skin.draw(panel,v)
        else settings(panel,v,host.title) end
        local notice = not v.open and (v.message or v.warning)
        if skin then
            skin.popup(popup,v,v.open and panel.frame,close,notice)
        elseif v.prompt or notice then dialog(popup,v,host.title,close)
        else finish(popup,0,false) end
        showing = v.open or v.prompt or notice
        if showing and not (skin and skin.picker and skin.picker.active) then escape:Show() else escape:Hide() end
        updating = false
    end
    if skin then
        skin.attach(panel, {label=label, line=line, button=button, paragraph=paragraph,
            notices=notices, finish=finish, fitLimit=fitLimit, place=place, measure=textHeight, recycle=recycle},
            function() if last and (last.open or last.prompt) then paint(last) end end)
    end
    -- Coalesce display changes until the next frame, after UIParent resizes.
    -- Reuse the same view so a held click stays tied to its original control.
    local layout = CreateFrame("Frame",nil,UIParent)
    layout:RegisterEvent("DISPLAY_SIZE_CHANGED")
    layout:RegisterEvent("UI_SCALE_CHANGED")
    layout:SetScript("OnEvent",function()
        layout:SetScript("OnUpdate",function()
            if showing and (UIParent:GetWidth()<=0 or UIParent:GetHeight()<=0) then return end
            layout:SetScript("OnUpdate",nil)
            if showing then paint(last) end
        end)
    end)
    return paint
end

return Renderer
