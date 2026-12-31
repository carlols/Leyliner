-- Presentation for the assembled Travel trial. No registration or travel decisions.
local openSettings, canEdit, soundEnabled, toggleSound, commandName, grouping, setGrouping, panelLayout, previewChime, cancelGrouping = ...
-- Dialogs and travel panels keep their own metrics.
local layout = {width=Preferences.widths.wide, height=Preferences.windowBounds.minHeight, header=108, sidebar=170, padding=22, footer=35}
layout.contentX = layout.sidebar+layout.padding
local left, right = layout.contentX, layout.width-layout.padding
local span, body = right-left, layout.header+60
local skin = {layout=layout,continuous=true,directory=Directory}
local path = mediaRoot
local emblem = path.."StarOrbitEmblem"
local teal, gold, muted = {.38,.91,.82}, {.94,.77,.49}, {.66,.76,.82}
local red, rail, card = {1,.53,.49}, {.039,.089,.133}, {.068,.122,.17}
local fraction,percent = Preferences.fraction,Preferences.percent
local launcher,account,character
function skin.mapOptions() return account end
local function preferredScale()
    return account.windowScale or 100
end

function skin.safe()
    local ok, combat = pcall(InCombatLockdown)
    return ok and not (issecretvalue and issecretvalue(combat)) and combat == false
end

local function position(angle)
    local radius = Minimap:GetWidth()/2+5
    launcher:ClearAllPoints()
    launcher:SetPoint("CENTER",Minimap,"CENTER",radius*math.cos(angle),radius*math.sin(angle))
end

function skin.disable()
    if launcher then launcher:Hide() end
end

function skin.login()
    if not account then
        local writable
        account,character,writable = Preferences.open(FlowNavTravelPreferences,FlowNavTravelLauncher)
        Directory.collection(account.rememberPositions)
        Directory.rest.enable(account.learnRest)
        panelLayout(account.panelLocked,account.panelScale,character.defaultMode)
        if writable then
            FlowNavTravelPreferences,FlowNavTravelLauncher = account,character
        else
            print("Leyliner  Unrecognized preferences. Layout changes will last only this session.")
        end
    end
    if launcher or not Minimap or _G.LeylinerMinimapButton then return end
    launcher = CreateFrame("Button","LeylinerMinimapButton",Minimap)
    launcher:SetSize(32,32)
    position(character.angle)
    local icon = launcher:CreateTexture(nil,"ARTWORK")
    launcher.icon = icon
    icon:SetAllPoints(launcher)
    icon:SetTexture(path.."StarOrbitMinimap")
    local glow = launcher:CreateTexture(nil,"HIGHLIGHT")
    glow:SetAllPoints(launcher)
    glow:SetColorTexture(.45,.9,1,.16)
    launcher:RegisterForClicks("LeftButtonUp")
    launcher:SetScript("OnClick",function(_,key)
        if key == "LeftButton" then openSettings(true) end
    end)
    launcher:SetScript("OnEnter",function(b)
        if not GameTooltip then return end
        GameTooltip:SetOwner(b,"ANCHOR_LEFT")
        GameTooltip:SetText("Leyliner")
        GameTooltip:AddLine("Open Leyliner ("..commandName()..")")
        GameTooltip:Show()
    end)
    local function leave(b)
        if GameTooltip and GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    end
    launcher:SetScript("OnLeave",leave)
    local function stop(b) b:SetScript("OnUpdate",nil) end
    launcher:RegisterForDrag("LeftButton")
    launcher:SetScript("OnDragStart",function(b)
        if b:GetParent() ~= Minimap or not skin.safe() then return end
        b:SetScript("OnUpdate",function()
            if b:GetParent() ~= Minimap or not skin.safe() then return stop(b) end
            local x,y = GetCursorPosition()
            local cx,cy = Minimap:GetCenter()
            if not cx or not cy then return end
            local scale = Minimap:GetEffectiveScale()
            character.angle = math.atan2(y/scale-cy,x/scale-cx)
            position(character.angle)
        end)
    end)
    launcher:SetScript("OnDragStop",stop)
    launcher:SetScript("OnHide",function(b) stop(b) leave(b) end)
    if account.hidden then launcher:Hide() end
end

-- Store the center as fractions of the viewport, independent of UI scale.
-- GetCenter and anchor offsets use the scaled frame's own units.
function skin.rememberPosition(f)
    local x,y = f:GetCenter()
    local width,height = UIParent:GetWidth(),UIParent:GetHeight()
    if not x or not y or width<=0 or height<=0 then return end
    local scale = f:GetScale()
    x,y = x*scale/width,y*scale/height
    if fraction(x) and fraction(y) then character.windowX,character.windowY = x,y end
end

local function offset(center,screen,size,scale)
    local room = math.max(0,(screen/scale-size)/2)
    return math.max(-room,math.min(room,((center or .5)-.5)*screen/scale))
end

-- One UI unit can rasterize to zero pixels at fractional scales. Keep a
-- physical pixel inside the original bounds, even as the canvas scrolls.
local function stroke(scale)
    local pixels
    if GetPhysicalScreenSize then
        local _,height = GetPhysicalScreenSize()
        if height and height>0 then pixels = UIParent:GetHeight()/height end
    end
    pixels = pixels or 1/UIParent:GetEffectiveScale()
    return math.max(1,math.ceil(pixels/scale*64)/64)
end

local function windowScale(w,limit)
    return math.min(limit or 1.5,w.ownerScale or preferredScale()/100)
end

function skin.fit(w,limit,width,height)
    if w.dragging then return end
    local f = w.frame
    local scale = windowScale(w,limit)
    f:SetScale(scale)
    local inset = stroke(scale)
    w.inner:ClearAllPoints()
    w.inner:SetPoint("TOPLEFT",f,"TOPLEFT",inset,-inset)
    w.inner:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-inset,inset)
    if not w.layout then return end -- Dialogs keep their own parent anchor.
    f:ClearAllPoints()
    f:SetPoint("CENTER",UIParent,"CENTER",
        offset(character.windowX,width,w.width,scale),
        offset(character.windowY,height,f:GetHeight(),scale))
    if not w.slider.tracking then
        local capped = scale < preferredScale()/100
        w.labels.percent:SetTextColor(unpack(capped and gold or teal))
        w.labels.percent:SetText(math.floor(scale*100+.5).."%")
    end
end

local steel, lineColor = {84/255,113/255,131/255}, {.14,.22,.29}
local clear, white = {0,0,0,0}, {.94,.96,.99}
local faces = {
    travelTitle={"SemiBold",15},
    GameFontNormalHuge={"Bold",38}, GameFontNormalLarge={"Bold",26},
    GameFontNormalSmall={"Medium",14}, name={"SemiBold",19}, caption={"SemiBold",16},
    GameFontHighlightSmall={"SemiBold",13}, GameFontNormal={"SemiBold",14},
}
local panelFaces = {
    GameFontNormalHuge={"Bold",32}, GameFontNormalLarge={"Bold",22},
    GameFontNormalSmall={"Medium",13}, name={"SemiBold",15}, caption={"SemiBold",14},
}
function skin.font(label,style,panel)
    local locale = GetLocale and GetLocale()
    local fallback = style and style:match("^GameFont") and style or "GameFontHighlight"
    if not locale or locale=="koKR" or locale=="zhCN" or locale=="zhTW" or locale=="ruRU" then
        label:SetFontObject(fallback)
        return
    end
    local face = panel and panelFaces[style] or faces[style]
    local file = path.."BarlowSemiCondensed-"..(face and face[1] or "Medium")..".ttf"
    if not label:SetFont(file,face and face[2] or (panel and 13 or 16),"") then label:SetFontObject(fallback) end
end

local ui, repaint, travelNotice, windowOpen, directoryPage, statistics, destinationPage
-- The map shortcut may be used before the first settings window exists.
local mainWindow
function skin.pickAllowed()
    return not windowOpen or canEdit() and not (mainWindow.placeDraft and mainWindow.placeDraft.confirm)
        and not mainWindow.page.editing
end
function skin.focusAllowed()
    return windowOpen and (canEdit() or directoryPage=="details") and not mainWindow.page.editing
end
function skin.pickChanged(point)
    if point then
        if not windowOpen then openSettings(false) end
        if not windowOpen or not canEdit() then return end
        skin.tab="Destinations"
        repaint()
        if skin.tab=="Destinations" and mainWindow.acceptPoint then mainWindow.acceptPoint(point) end
    end
    if windowOpen then repaint() end
end

function skin.directoryTick()
    if History.changed and (skin.tab=="Statistics" or skin.tab=="Settings") and skin.safe() then
        History.changed=false
        repaint()
    end
    if directoryPage and skin.safe() and Directory.changed(directoryPage=="details") then repaint() end
end
local function picture(f,file,x,y,width,height,layer)
    local t = f:CreateTexture(nil,layer or "ARTWORK")
    ui.place(t,f,x,y)
    t:SetSize(width,height)
    t:SetTexture(file)
    return t
end

-- Each viewport owns a child canvas and its own pools. Scrolling moves the
-- canvas without rebuilding controls, querying the roster or changing scale.
local function viewport(w,width,step)
    local clip = CreateFrame("ScrollFrame",nil,w.frame)
    clip:SetSize(width,1)
    local child = CreateFrame("Frame",nil,clip)
    child:SetSize(width,1)
    clip:SetScrollChild(child)
    local pane = {clip=clip,frame=child,buttons={},labels={},lines={},width=width,
        inset=0,margin=0,skin=skin,layout=layout,offsets={},measure=w.measure}
    -- Use one downward-positive coordinate for both the thumb and content.
    -- The native vertical slider dragged backwards on Forever 16001.
    local bar = CreateFrame("Frame",nil,w.frame)
    pane.scrollbar = bar
    bar:SetSize(12,1)
    bar:Hide()
    local track = bar:CreateTexture(nil,"BACKGROUND")
    track:SetPoint("CENTER",bar,"CENTER",0,0)
    local thumb = bar:CreateTexture(nil,"ARTWORK")
    thumb:SetSize(5,24)
    pane.track,pane.thumb = track,thumb
    local hovered,grab
    local function highlight()
        local on = hovered or grab~=nil
        track:SetColorTexture(unpack(on and steel or lineColor))
        thumb:SetColorTexture(unpack(on and teal or muted))
    end
    highlight()
    bar:SetScript("OnEnter",function() hovered=true highlight() end)
    bar:SetScript("OnLeave",function() hovered=false highlight() end)
    local function stop()
        grab = nil
        bar:SetScript("OnUpdate",nil)
        highlight()
    end
    function pane.cancelDrag()
        hovered = false
        stop()
    end
    bar:SetScript("OnHide",pane.cancelDrag)
    local function render(offset)
        clip:SetVerticalScroll(offset)
        if pane.paintRows then pane.paintRows(offset) end
        if pane.limit>0 then
            pane.thumbTop = pane.travel*offset/pane.limit
            ui.place(thumb,bar,3.5,pane.thumbTop)
        end
    end
    pane.render = render
    local function scroll(value)
        if pane.locked or not pane.key or pane.limit==0 then return end
        value = math.max(0,math.min(pane.limit,value))
        if value==pane.offsets[pane.key] then return end
        -- Releasing after the list moves must never activate a row.
        for _,b in pairs(pane.buttons) do b.pressed = nil end
        pane.offsets[pane.key] = value
        render(value)
    end
    local function pointer()
        local _,y = GetCursorPosition()
        return bar:GetTop()-y/bar:GetEffectiveScale()
    end
    local function drag()
        if grab and pane.travel>0 then
            scroll((pointer()-grab)*pane.limit/pane.travel)
        end
    end
    bar:SetScript("OnMouseDown",function(_,key)
        if key~="LeftButton" or pane.locked or not pane.key or pane.travel<=0 then return end
        grab = pointer()-pane.thumbTop
        if grab<0 or grab>thumb:GetHeight() then grab=thumb:GetHeight()/2 end
        highlight()
        drag()
        bar:SetScript("OnUpdate",drag)
    end)
    bar:SetScript("OnMouseUp",function(_,key)
        if key=="LeftButton" then drag() stop() end
    end)
    local function wheel(_,delta)
        if pane.key and not grab then scroll(pane.offsets[pane.key]-delta*step) end
    end
    for _,target in ipairs({clip,bar}) do
        target:EnableMouseWheel(true)
        target:SetScript("OnMouseWheel",wheel)
    end
    return pane
end

local function showPage(pane,key,x,y,height,content,locked)
    ui.recycle(pane,true)
    local clip,bar = pane.clip,pane.scrollbar
    height = math.max(1,height)
    local limit = math.max(0,content-height)
    local offset = math.min(pane.offsets[key] or 0,limit)
    if locked or key~=pane.key or limit~=pane.limit then pane.cancelDrag() end
    pane.key,pane.limit,pane.locked = key,limit,locked
    pane.offsets[key] = offset
    ui.place(clip,clip:GetParent(),x,y)
    clip:SetHeight(height)
    pane.frame:SetHeight(math.max(height,content))
    clip:UpdateScrollChildRect()
    if limit>0 then
        ui.place(bar,bar:GetParent(),x+pane.width+2,y)
        bar:SetHeight(height)
        pane.track:SetSize(3,height)
        pane.thumb:SetHeight(math.min(height,math.max(24,height*height/content)))
        pane.travel = height-pane.thumb:GetHeight()
        bar:EnableMouse(not locked)
        bar:Show()
    else
        bar:Hide()
    end
    pane.render(offset)
end

local function hideSearch(w)
    w.searchKey = nil
    if w.search then
        w.search:ClearFocus()
        w.search:Hide()
    end
end

local function stopBanner(w)
    if not w.banner then return end
    w.banner.frame:SetScript("OnUpdate",nil)
    w.banner.frame:Hide()
end

function skin.clearPages(w)
    if w.cancelResize then w.cancelResize() end
    if w.closePoints then w.closePoints() end
    if skin.picker then skin.picker.stop() end
    if w.closePlace then w.closePlace() end
    directoryPage=nil
    w.page.filtersOpen,w.page.qualityOpen=nil,nil
    w.page.historyConfirm,w.page.historyMenu=nil,nil
    w.page.paintRows=nil
    w.page.editing=nil
    for _,box in pairs(w.page.fields or {}) do box:ClearFocus() box:Hide() end
    windowOpen = false
    travelNotice = nil
    stopBanner(w)
    skin.tab = nil
    hideSearch(w)
    for _,pane in ipairs({w.page,w.tabs,w.ranks}) do
        pane.key = nil
        ui.recycle(pane,false)
        pane.scrollbar:Hide()
    end
end

-- Extend only the quiet band behind the title. Preserve the compass and moon.
local function resizeWindow(w)
    local size=account.windowSize
    local width=size and size.width or Preferences.widths[account.windowWidth]
    layout.height=size and size.height or Preferences.windowBounds.minHeight
    if w.appliedWidth==width then return end
    w.appliedWidth,w.width,layout.width=width,width,width
    right=width-layout.padding
    span=right-left
    w.frame:SetWidth(width)
    w.bar:SetWidth(width-2)
    w.page.width=span
    w.page.clip:SetWidth(span)
    w.page.frame:SetWidth(span)
    w.page.cancelDrag()
    local source=Preferences.widths.narrow
    local function slice(key,x,size,a,b)
        local t=w[key]
        if not t then
            t=picture(w.frame,path.."ScenicHeader",x,0,size,layout.header)
            t:SetTexCoord(a/source,b/source,0,1)
            w[key]=t
        end
        ui.place(t,w.frame,x,0)
        t:SetWidth(size)
    end
    slice("compass",0,190,0,190)
    slice("sky",190,width-source+130,190,320)
    slice("mountains",width-source+320,source-320,320,source)
end

function skin.attach(w,helpers,refresh)
    ui, repaint, mainWindow = helpers,refresh,w
    ui.mapLink=skin.mapLink
    picture(w.frame,emblem,59,20,68,68,"OVERLAY")
    w.nameMeasure = w.frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    skin.font(w.nameMeasure,"name",layout)
    w.nameMeasure:SetWordWrap(true)
    w.nameMeasure:SetNonSpaceWrap(true)
    w.nameMeasure:Hide()
    w.page = viewport(w,span,48)
    w.page.nameMeasure = w.nameMeasure
    local small=w.frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    skin.font(small,"GameFontNormalSmall",layout)
    small:SetWordWrap(true)
    small:SetNonSpaceWrap(true)
    small:Hide()
    w.page.smallMeasure=small
    w.tabs = viewport(w,layout.sidebar-14,40)
    -- Some first-open font metrics settle only once the frame is visible.
    -- Check once, without polling after layout or rebuilding the roster.
    w.frame:SetScript("OnShow",function(f)
        f:SetScript("OnUpdate",function()
            f:SetScript("OnUpdate",nil)
            if math.ceil(w.labels.character:GetStringHeight())>w.profileHeight then
                refresh()
            end
        end)
    end)
end

-- The two rows of OrbitIcons contain eight square cells each.
local function glyph(f,cell,x,y,size,color)
    local col,row = cell%8,math.floor(cell/8)
    local t = picture(f,path.."OrbitIcons",x,y,size,size,"OVERLAY")
    t:SetTexCoord(col/8,(col+1)/8,row/2,(row+1)/2)
    t:SetVertexColor(unpack(color))
    return t
end

local function icon(w,key,cell,x,y,size,color)
    local t = w.lines[key]
    if not t then
        t = glyph(w.frame,cell,x,y,size,color)
        w.lines[key] = t
    end
    ui.place(t,w.frame,x,y)
    t:SetVertexColor(unpack(color))
    t.used = true
    t:Show()
end

local function border(w,key,x,y,width,height,color)
    local d = w.stroke
    ui.line(w,key.."Top",x,y,width,d,color)
    ui.line(w,key.."Bottom",x,y+height-d,width,d,color)
    ui.line(w,key.."Left",x,y,d,height,color)
    ui.line(w,key.."Right",x+width-d,y,d,height,color)
end

-- Animate only the paint. The renderer owns click identity across redraws.
local normal = {hover={.098,.212,.267},down={.125,.286,.325},edge=steel}
local primary = {hover={.078,.463,.451},down={.043,.314,.318},edge={.20,.58,.56}}
local danger = {hover={.251,.145,.169},down={.384,.184,.208},edge={.706,.38,.388},
    hot={1,.57,.545},text={1,.76,.737},pressedText={1,.96,.94}}
-- A translucent wash keeps Settings labels on the underlying canvas legible.
local subtle = {hover={.26,.65,.76,.14},down={.15,.31,.38,.28}}
local function mix(a,b,t)
    return a+(b-a)*t
end
local function tint(texture,a,b,t)
    texture:SetColorTexture(mix(a[1],b[1],t),mix(a[2],b[2],t),mix(a[3],b[3],t),
        mix(a[4] or 1,b[4] or 1,t))
end
local function paintButton(b)
    local p = b.palette
    local t = b.down and 1 or b.blend
    tint(b.surface,b.restColor,b.down and p.down or p.hover,t)
    if b.edges then
        for _,edge in ipairs(b.edges) do tint(edge,p.edge,p.hot or teal,t) end
    end
    local a = b.action and b.labelColor or muted
    local z = b.down and p.pressedText or p.text or a
    b.caption:SetTextColor(mix(a[1],z[1],t),mix(a[2],z[2],t),mix(a[3],z[3],t))
end
local function blendButton(b)
    local t = math.min(1,(GetTime()-b.transition)/.12)
    b.blend = mix(b.from,b.target,t*t*(3-2*t))
    paintButton(b)
    if t>=1 then b:SetScript("OnUpdate",nil) end
end
function skin.buttonFeedback(b,down)
    if not b.palette then return end
    if down~=nil then b.down = down and b.action~=nil end
    if not b.pressed then b.down=false end
    local target = b.action and b.hovered and 1 or 0
    if not b.action or b.blend==nil then
        b.blend,b.target = 0,0
        b:SetScript("OnUpdate",nil)
    end
    if target~=b.target then
        b.from,b.target,b.transition = b.blend,target,GetTime()
        b:SetScript("OnUpdate",blendButton)
    end
    paintButton(b)
end

-- Keep outlines on the button above its surface, including during presses.
local function edges(b,width,height,d)
    b.edges = b.edges or {}
    local function edge(i,x,y,wide,high)
        local t = b.edges[i] or b:CreateTexture(nil,"BORDER")
        b.edges[i] = t
        ui.place(t,b,x,y)
        t:SetSize(wide,high)
    end
    edge(1,0,0,width,d)
    edge(2,0,height-d,width,d)
    edge(3,0,0,d,height)
    edge(4,width-d,0,d,height)
end

local deepTeal = {16/255,105/255,104/255}

local function button(w,key,control,x,y,width,height,color,background,caption,palette)
    local b = ui.button(w,key,control,x,y,width,color)
    if not b then return end
    b:SetHeight(height)
    b.restColor = background or clear
    b.palette = palette or subtle
    b.labelColor = color or white
    if b.palette.edge then edges(b,width,height,w.stroke) end
    skin.buttonFeedback(b)
    if caption then b.caption:SetText(caption) end
    return b
end

local function outline(w,key,control,x,y,width,color)
    if not control then return end
    return button(w,key,control,x,y,width,32,color or white,nil,nil,color==red and danger or normal)
end

local function portrait(w,key,unit,x,y,size)
    local t = w.lines[key]
    if not t then
        t = picture(w.frame,emblem,x,y,size,size,"OVERLAY")
        t.portraitFallback = emblem
        w.lines[key] = t
    end
    ui.place(t,w.frame,x,y)
    t.used = true
    t:Show()
    t:SetTexture(nil)
    if unit and SetPortraitTexture then
        local ok,loaded = pcall(function()
            local result = SetPortraitTexture(t,unit)
            if (issecretvalue and issecretvalue(result)) or result == false then return false end
            local texture = t:GetTexture()
            return not (issecretvalue and issecretvalue(texture)) and texture
        end)
        if ok and loaded then return end
    end
    t:SetTexture(emblem)
end

function skin.refreshPortraits()
    if repaint then repaint() end
end

function skin.refreshPreferences()
    if repaint and skin.tab=="Settings" then repaint() end
end

-- A drawer may undo Hide or ignore Show while it owns a visible grid.
-- Wait for it to close without hooking the drawer or moving its children.
local function drawerOpen()
    local parent = launcher:GetParent()
    return parent and parent ~= Minimap and parent ~= UIParent and parent:IsShown()
end

local function setHidden(hidden)
    if hidden then launcher:Hide() else launcher:Show() end
    account.hidden = hidden
end

local function changeVisibility()
    if skin.pendingVisibility then
        skin.pendingVisibility = nil
    elseif drawerOpen() then
        skin.pendingVisibility = {hidden=not account.hidden}
    else
        setHidden(not account.hidden)
    end
end

function skin.applyVisibility()
    if drawerOpen() or not skin.safe() then return end
    local request = skin.pendingVisibility
    skin.pendingVisibility = nil
    setHidden(request.hidden)
    skin.refreshPreferences()
end

local function manageButton(w,key,control,y)
    button(w,key,control,span-95,y,80,28,white,nil,nil,normal)
end

local function matches(text,query)
    return text:lower():find(query,1,true)
end

-- Color only matched slices of a known label. Never interpolate typed markup.
local function highlight(w,key,text,query)
    if query=="" or text:find("|",1,true) then return end
    local lower,start,parts = text:lower(),1,{}
    while true do
        local first,last = lower:find(query,start,true)
        if not first then break end
        parts[#parts+1] = text:sub(start,first-1).."|cffffce80"..text:sub(first,last).."|r"
        start = last+1
    end
    if start>1 then w.labels[key]:SetText(table.concat(parts)..text:sub(start)) end
end

local options = {}
local function option(key,title,action,back,identity)
    -- A state change invalidates a held click, a cosmetic repaint does not.
    if not options[key] or options[key].label ~= title or options[key].back ~= back
        or options[key].identity~=identity then
        options[key] = {label=title,back=back,identity=identity,click=function()
            if not skin.safe() then return end
            if back then back.click() end
            if canEdit() then action() repaint() end
        end}
    end
    return options[key]
end

-- Only adjust our own window. Leave placement, zoom and scroll state alone.
local behind
function skin.behindMap(on)
    if not on and mainWindow and mainWindow.pickShield then mainWindow.pickShield:Hide() end
    if mainWindow and behind~=on and (on or behind) then
        mainWindow.frame:SetFrameStrata(on and "LOW" or "DIALOG")
        behind=on
    end
end

-- Keep an existing view visible but inert until the map releases it.
-- Picker stop also goes through behindMap(false) on interruption.
local function suspendForPicker(w)
    if not w.frame:IsShown() then return end
    if not w.pickShield then
        local shield=CreateFrame("Frame",nil,w.frame)
        shield:SetPoint("TOPLEFT",w.frame,"TOPLEFT",0,0)
        shield:SetPoint("BOTTOMRIGHT",w.frame,"BOTTOMRIGHT",0,0)
        shield:EnableMouse(true)
        shield:EnableMouseWheel(true)
        shield:SetScript("OnMouseWheel",function() end)
        local tint=shield:CreateTexture(nil,"BACKGROUND")
        tint:SetPoint("TOPLEFT",shield,"TOPLEFT",0,0)
        tint:SetPoint("BOTTOMRIGHT",shield,"BOTTOMRIGHT",0,0)
        tint:SetColorTexture(0,.025,.05,.35)
        w.pickShield=shield
    end
    if w.search then w.search:ClearFocus() end
    for _,box in pairs(w.placeBoxes or {}) do box:ClearFocus() end
    skin.behindMap(true)
    w.pickShield:SetFrameLevel(w.frame:GetFrameLevel()+20)
    w.pickShield:Show()
end

local function mapTip(b,message)
    if not GameTooltip or not GameTooltip.IsOwned then return end
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    GameTooltip:SetText(message or "Show on map")
    GameTooltip:Show()
end

-- Keep the click separate from selection. Recycled slots must reject a
-- mouse-up after a sort, a changed entrance or a new position report.
function skin.mapLink(w,key,name,p,x,y,width,height,saved,plain)
    if not p or not skin.picker or saved and not Directory.isCollecting() then return end
    key="mapLink"..key
    local old=w.buttons[key]
    local control=old and old.mapControl
    local id=table.concat({name,p.map or "-",p.continent or "-",p.x,p.y,saved and "saved" or "-"},"/")
    if not control or control.id~=id then
        local point={map=p.map,continent=p.continent,x=p.x,y=p.y}
        control={id=id,label="Show on map: "..name,click=function()
            if skin.safe() and skin.focusAllowed() and not skin.picker.show(point,name,saved) then
                mapTip(w.buttons[key],"Map unavailable for this position")
            end
        end}
    end
    local b=button(w,key,control,x,y,width,height,teal)
    b.caption:Hide()
    if not b.mapHooks then
        b.mapHooks=true
        b:HookScript("OnEnter",function(self) mapTip(self) end)
        b:HookScript("OnHide",function(self) self.mapControl=nil end)
    end
    b.mapControl=control
    if not plain then
        b.mapGlyph=b.mapGlyph or glyph(b,2,4,0,14,teal)
        ui.place(b.mapGlyph,b,4,math.floor((height-14)/2))
    end
end

local function favourite(w,key,row,e,x,y)
    local control={label=e.favourite and "Unfavourite" or "Favourite"}
    if row.change then
        control.click=function()
            if skin.safe() and row.change("star") then repaint() end
        end
    end
    local b=button(w,key,control,x,y,27,32,gold)
    b.caption:Hide()
    if not b.star then
        b.star=glyph(b,9,5,7,18,gold)
        b.core=glyph(b,12,11,13,6,gold)
    end
    b.star:SetVertexColor(unpack(e.favourite and gold or muted))
    if e.favourite then b.core:Show() else b.core:Hide() end
end

-- Rotate only the right-arrow cell of the icon sheet into a down/up chevron.
local function chevron(b,open)
    if not b.chevron then
        b.chevron=glyph(b,8,0,0,14,muted)
        ui.place(b.chevron,b,b:GetWidth()-23,(b:GetHeight()-14)/2)
        b.caption:ClearAllPoints()
        b.caption:SetPoint("CENTER",b,"CENTER",-9,0)
    end
    local top,bottom=open and 1/8 or 0,open and 0 or 1/8
    b.chevron:SetTexCoord(top,1,bottom,1,top,.5,bottom,.5)
end

local function switchArt(b,width,height,on)
    local trackX = width-51
    b.caption:ClearAllPoints()
    b.caption:SetPoint("RIGHT",b,"RIGHT",-60,0)
    if not b.track then
        b.track = glyph(b,13,0,0,38,steel)
        b.knob = glyph(b,12,0,0,14,white)
    end
    b.track:SetVertexColor(unpack(on and teal or steel))
    b.knob:SetVertexColor(unpack(on and rail or white))
    ui.place(b.track,b,trackX,(height-38)/2)
    ui.place(b.knob,b,trackX+(on and 21 or 3),(height-14)/2)
end

local function directoryTools(w,y)
    local page=w.page
    local function filter(key,title,x,width,selected,action)
        button(w,key,option(key,title,action),x,y,width,28,selected and teal or muted,
            selected and {.07,.18,.21} or rail,nil,normal)
        if selected then ui.line(w,"filterRule",x,y+28,width,w.stroke,teal) end
    end
    filter("allLinks","All",left,46,not page.only,function() page.only,page.sortOpen=false,nil end)
    filter("favourites","Favourites",left+46,100,page.only,function() page.only,page.sortOpen=true,nil end)
    local on=account.detailed
    local density=option("density",on and "Detailed" or "Compact",function()
        -- Reflow above the viewport must not move the reader to a different
        -- Navigator. Keep the first visible card and the offset into it.
        local offset=page.offsets[page.key] or 0
        if offset>0 then
            for _,card in ipairs(page.positions or {}) do
                if card.bottom>offset then
                    page.anchorPeer,page.anchorInset=card.peer,offset-card.top
                    break
                end
            end
        end
        account.detailed=not account.detailed
        page.sortOpen=nil
    end)
    -- The track ends 13 units inside the hit area. Leave 16 to the picker.
    local toggle=button(w,"density",density,right-148-3-123,y,123,28,on and teal or muted)
    switchArt(toggle,123,28,on)
    local sorts=Preferences.navigatorSorts
    local title=sorts[account.navigatorSort]
    local sort=option("sorting",title,function() page.sortOpen=not page.sortOpen end)
    chevron(button(w,"sorting",sort,right-148,y,148,28,white,rail,nil,normal),page.sortOpen)
    if not page.sortOpen then return 36 end
    y=y+34
    for i,mode in ipairs({"name","favourites","recent"}) do
        local key="sortChoice"..i
        local choice=option(key,sorts[mode],function() account.navigatorSort=mode page.sortOpen=nil end)
        local active=mode==account.navigatorSort
        button(w,key,choice,right-3*154+6+(i-1)*154,y,148,28,white,
            active and deepTeal or rail,nil,active and primary or normal)
    end
    return 70
end

-- Measure both stacks before drawing so a wrapped name, place or age
-- expands just this card. Personal details use the full space below.
local function rosterText(w,slot,name,e,x,width,query)
    local split=e and layout.width>=Preferences.widths.standard and x+math.floor((span-218-x)*.42)
    local left=split and split-x-10 or width
    local right=split and split+10 or x
    local room=x+width-right
    local lines={}
    local function add(key,text,color,lx,y,lw)
        local font=key=="name" and w.nameMeasure or w.smallMeasure
        local height=ui.measure(font,text,lw)
        lines[#lines+1]={key=key..slot,text=text,color=color,x=lx,y=y,width=lw,height=height}
        return y+height
    end
    local function extent(font)
        return math.ceil(font.GetUnboundedStringWidth and font:GetUnboundedStringWidth() or font:GetStringWidth())
    end
    local h=add("name",name,white,x,0,left)
    if e and e.label then
        local offset=extent(w.nameMeasure)+12
        ui.measure(w.smallMeasure,e.label,10000)
        if not split and offset+extent(w.smallMeasure)<=left then
            h=math.max(h,add("destination",e.label,gold,x+offset,0,left-offset))
        else
            h=add("destination",e.label,gold,x,h+2,left)
        end
    end
    local identity=#lines
    local pin,base
    if e then
        local place=e.place or e.text
        if e.zone and e.zone:lower()~=place:lower() then place=place.." · "..e.zone end
        local age=e.age
        local showPoint=e.point and (split or account.detailed)
        if age and (e.pointAge or (not split and not showPoint)) then
            place=place.." · "..age
            age=nil
        end
        local y=add("location",place,e.fresh and teal or muted,right,split and 0 or h+2,room)
        local ax,ay=right,y+2
        if showPoint then
            local coords=("%.1f, %.1f"):format(e.point.x*100,e.point.y*100)
            local color=e.pointAge and muted or teal
            pin={y=ay,color=color}
            age=e.pointAge or age
            ui.measure(w.smallMeasure,coords,10000)
            local cw=extent(w.smallMeasure)+2
            local offset=cw+26
            if age then
                ui.measure(w.smallMeasure,age,10000)
                if offset+extent(w.smallMeasure)<=room then ax=right+offset end
            end
            y=add("coordinates",coords,color,right+16,ay,math.min(cw,room-16))
            if ax==right then ay=y+2 end
        end
        if age then
            y=math.max(y,add("reportAge",age,e.fresh and not e.pointAge and teal or muted,ax,ay,x+width-ax))
        end
        base=math.max(h,y)
        if split then
            for i,line in ipairs(lines) do line.y=line.y+(base-(i<=identity and h or y))/2 end
            if pin then pin.y=pin.y+(base-y)/2 end
        end
        h=base
        if e.nick and (account.detailed or query~="" and matches(e.nick,query)) then
            h=add("nickname","Nickname · "..e.nick,muted,x,h+2,width)
        end
        if e.note and (account.detailed or query~="" and matches(e.note,query)) then
            h=add("note","Note · "..e.note,muted,x,h+2,width)
        end
    end
    return h,function(top)
        if split then ui.line(w,"positionRule"..slot,split,top,w.stroke,base,lineColor) end
        if e and e.point then
            local first,place=lines[1],lines[identity+1]
            skin.mapLink(w,"roster"..slot,name,e.point,x,top+first.y,left,first.height,true,true)
            skin.mapLink(w,"where"..slot,name,e.point,right,top+place.y,room,place.height,true,true)
            if pin then skin.mapLink(w,"coords"..slot,name,e.point,right,top+pin.y,math.min(room,100),16,true,true) end
        end
        if pin then icon(w,"positionPin"..slot,2,right,top+pin.y+1,13,pin.color) end
        for i,line in ipairs(lines) do
            ui.label(w,line.key,line.text,line.x,top+line.y,line.width,line.color,i==1 and "name" or "GameFontNormalSmall")
            highlight(w,line.key,line.text,query)
        end
    end
end

local function roster(w,v,y,query)
    local rows = {}
    for index,row in ipairs(v.roster or {}) do
        local unit=row.portraitUnit and row.portraitUnit()
        local e=row.directory and row.directory(unit)
        if (not e or not w.only or e.favourite) and (matches(row.name,query)
            or e and (matches(e.place or "",query) or matches(e.zone or "",query) or matches(e.label or "",query)
                or matches(e.nick or "",query) or matches(e.note or "",query))) then
            rows[#rows+1]={index=index,row=row,unit=unit,entry=e}
        end
    end
    if v.role=="Main" and account.navigatorSort~="name" then
        local function rank(r)
            if not r.entry then return 0 end
            if account.navigatorSort=="favourites" then return r.entry.favourite and 1 or 0 end
            return r.entry.time or 0
        end
        table.sort(rows,function(a,b)
            return rank(a)>rank(b) or rank(a)==rank(b) and a.index<b.index
        end)
    end
    local order,positions={},{}
    for slot,r in ipairs(rows) do
        local row,unit,e=r.row,r.unit,r.entry
        local detail = row.detail or (unit and "In party" or "Registered")
        local x=e and 76 or 65
        local statusX=span-(e and not row.detail and 196 or 228)
        local width=statusX-22-x
        local textH,drawText=rosterText(w,slot,row.name,e,x,width,query)
        local statusWidth=span-110-statusX
        local statusH = ui.measure(w.measure,detail,statusWidth)
        -- Namesake explanations can swap slots on a party change.
        -- Reserve equal space and a common top edge for both labels.
        local h = math.max(56,textH+12,statusH+16,row.detail and 64 or 0)
        order[slot]=r.index..":"..h
        local top = y
        if e then
            positions[slot]={peer=row.peer,top=top,bottom=top+h}
            if w.anchorPeer==row.peer then
                w.offsets[w.key]=math.max(0,top+math.min(w.anchorInset,h-1))
            end
        end
        -- All three sit above the window's BORDER background.
        -- Order by sublevel even when the stripe is reused after disbanding.
        ui.line(w,"edge"..slot,0,top,span,h,unit and {.22,.48,.5} or steel,-2)
        local d = w.stroke
        ui.line(w,"card"..slot,d,top+d,span-2*d,h-2*d,unit and {.07,.18,.21} or card,-1)
        if unit then ui.line(w,"active"..slot,0,top,3,h,teal,0) end
        if e then favourite(w,"fav"..slot,row,e,5,top+h/2-16) end
        local size=e and 32 or 38
        portrait(w,"avatar"..slot,unit,e and 34 or 15,top+(h-size)/2,size)
        drawText(top+(h-textH)/2)
        if unit then icon(w,"dot"..slot,12,statusX-11,top+h/2-3,6,teal) end
        ui.label(w,"detail"..slot,detail,statusX,top+(row.detail and 8 or (h-statusH)/2),statusWidth,
            unit and teal or row.detail and gold or muted)
        manageButton(w,row.control,v.controls[row.control],top+h/2-14)
        y = y+h+5
    end
    w.positions,w.anchorPeer,w.anchorInset=positions,nil,nil
    -- Filtering, sorting or a wrapped report can move a button under the mouse.
    local signature=table.concat(order,",")
    if w.order~=signature then
        for _,b in pairs(w.buttons) do b.pressed=nil end
        w.order=signature
    end
    return y,#rows
end

local function switch(w,key,title,y,height,on,action)
    local control = option(key,on and "On" or "Off",action)
    local width = span-2*w.stroke
    local b = button(w,key,control,w.stroke,y,width,height,on and teal or muted)
    b.setting = title
    switchArt(b,width,height,on)
end

local function disclosure(w,key,control,cell,y,open)
    ui.line(w,key.."Rule",0,y,span,w.stroke,lineColor)
    local b = button(w,key,control,0,y+w.stroke,span,38,white,open and {.07,.18,.21} or clear)
    ui.place(b.caption,b,40,11)
    if not b.icon then
        b.icon = glyph(b,cell,11,10,18,teal)
        b.sign = b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        skin.font(b.sign,"name",layout)
        b.sign:SetTextColor(unpack(teal))
        b.stripe = b:CreateTexture(nil,"ARTWORK")
        ui.place(b.stripe,b,0,0)
        b.stripe:SetSize(3,38)
        b.stripe:SetColorTexture(unpack(teal))
    end
    ui.place(b.sign,b,span-24,10)
    b.sign:SetText(open and "-" or "+")
    if open then b.stripe:Show() else b.stripe:Hide() end
    return b
end

local groupingHelp = {
    Main="Invite linked Navigators on login or request. Enable on both accounts.",
    Navigator="Request and accept invites on login or on demand. Enable on both accounts.",
}

function skin.groupRest()
    return account and Preferences.groupRest[account.groupRest] and account.groupRest or "both"
end

function skin.readyPreferences()
    return account.chime,account.readinessChat
end

local chimeNames = Preferences.soundNames
local panelSizes = {75,85,100,115,125,150}
local windowSizes = {}
for size=75,150,5 do windowSizes[#windowSizes+1] = size end
local positionNames = {center="Center",left="Upper left",right="Upper right",custom="Custom"}

-- Edge coordinates use the same clamping as a dragged center. This keeps
-- a preset at its corner across scale and resolution changes.
local function windowPosition()
    local x,y = character.windowX,character.windowY
    if not x or (x==.5 and y==.5) then return "center" end
    if y==1 and x==0 then return "left" end
    if y==1 and x==1 then return "right" end
    return "custom"
end

local function setPosition(value)
    if value=="center" then
        character.windowX,character.windowY = nil,nil
    else
        character.windowX,character.windowY = value=="left" and 0 or 1,1
    end
end

local modeNames = {once="One-shot",stay="Stay grouped"}
local widthNames = {narrow="Narrow",standard="Standard",wide="Wide"}

-- Destructive actions use the specific prompt and row revision that the
-- player reviewed. Never carry consent across a new cast, tab or search.
local function changeHistory(w,choice)
    local s=History.settings(w.historyID)
    if not s then return end
    w.picker,w.historyConfirm=nil,nil
    if choice=="reset" or choice<s.size then
        w.historyConfirm={id=w.historyID,choice=choice,revision=s.revision,reveal=true}
    else
        History.apply(w.historyID,choice,s.revision,false)
    end
end

local function confirmHistory(w,s,y)
    local request=w.historyConfirm
    local reset=request.choice=="reset"
    local text
    if reset then
        text="Permanently reset this character's statistics and clear "
            ..(s.total==1 and "1 journey" or "all "..s.total.." journeys").."? Links and preferences stay unchanged."
    else
        local remove=s.size-request.choice
        text="Keep the newest "..request.choice.." entries and permanently remove "..remove
            ..(remove==1 and " older entry?" or " older entries?").." Journey totals stay unchanged."
    end
    y=y+ui.label(w,"historyWarning",text,46,y,span-60,gold,"GameFontNormalSmall")+8
    if request.reveal then
        w.offsets[w.key]=math.max(w.offsets[w.key] or 0,y+44-w.clip:GetHeight())
        request.reveal=nil
    end
    outline(w,"historyCancel",option("historyCancel","Cancel",function() w.historyConfirm=nil end),span-288,y,106)
    local function confirm()
        if not skin.safe() or not canEdit() or w.historyConfirm~=request or w.historyID~=request.id then return end
        w.historyConfirm=nil
        if History.apply(request.id,request.choice,request.revision,true) and reset then
            w.historyPeer=nil
            w.historyQueries.Statistics=nil
            w.offsets.Statistics,w.offsets["Statistics:filtered"]=0,0
        end
        repaint()
    end
    request.confirm=request.confirm or {label=reset and "Confirm reset" or "Remove older",click=confirm}
    outline(w,"historyConfirm",request.confirm,span-174,y,160,red)
    return y+44
end

-- Expand in the scroll child so the choices stay inside the Settings viewport.
local function picker(w,key,title,y,bottom,history)
    local values,value,names
    if key=="historyLimit" then
        values,value=History.limits,history.limit
    elseif key=="groupRest" then
        values,value,names = {"both","navigator","anywhere"},skin.groupRest(),Preferences.groupRest
    elseif key=="markers" or key=="placeMarkers" then
        values,value,names={"all","favourites","off"},account[key],Preferences[key]
    elseif key=="markerSize" then
        values,value=panelSizes,account.markerSize
    elseif key=="panelSize" then
        values,value = panelSizes,account.panelScale
    elseif key=="windowScale" then
        values,value = windowSizes,preferredScale()
    elseif key=="windowWidth" then
        values,value,names = {"narrow","standard","wide"},account.windowSize and "custom" or account.windowWidth,widthNames
    elseif key=="windowPosition" then
        values,value,names = {"center","left","right"},windowPosition(),positionNames
    elseif key=="chime" then
        values,value,names = Preferences.sounds,account.chime,chimeNames
        outline(w,"previewChime",option("previewChime","Preview",function()
            previewChime(account.chime)
        end),span-264,(y+bottom-32)/2,92,teal)
    else
        values,value,names = {"once","stay"},character.defaultMode,modeNames
    end
    local function caption(v)
        if key=="windowWidth" and v=="custom" then return layout.width.." x "..layout.height end
        if key=="historyLimit" then return v.." entries" end
        return names and names[v] or v.."%"
    end
    local open = w.picker==key
    local control = option(key,caption(value),function()
        w.historyConfirm=nil
        if w.picker==key then
            w.picker = nil
        else
            w.picker,w.revealPicker = key,key
        end
    end)
    local controlWidth = key=="groupRest" and 180 or 150
    local b = button(w,key,control,span-controlWidth-14,(y+bottom-32)/2,controlWidth,32,white,nil,nil,normal)
    chevron(b,open)
    b.setting = title
    if not open then return bottom end
    local columns = key=="chime" and 4 or math.min(#values,8)
    local height = 44+38*(math.ceil(#values/columns)-1)
    if w.revealPicker==key then
        local offset = w.offsets[w.key] or 0
        w.offsets[w.key] = math.max(offset,bottom+height-w.clip:GetHeight())
        w.revealPicker = nil
    end
    local width = (span-46-14-6*(columns-1))/columns
    for i,v in ipairs(values) do
        local id = key.."Choice"..i
        local choice = option(id,caption(v),function()
            w.picker = nil
            if key=="historyLimit" then
                changeHistory(w,v)
            elseif key=="groupRest" then
                if account.groupRest~=v then
                    cancelGrouping()
                    account.groupRest=v
                end
            elseif key=="chime" then
                account.chime = v
            elseif key=="windowScale" then
                account.windowScale = v
            elseif key=="windowWidth" then
                account.windowWidth,account.windowSize = v,nil
            elseif key=="windowPosition" then
                setPosition(v)
            elseif key=="markers" or key=="placeMarkers" or key=="markerSize" then
                account[key]=v
            elseif key=="panelSize" then
                account.panelScale = v
                panelLayout(account.panelLocked,v)
            else
                character.defaultMode = v
            end
        end)
        local column,row = (i-1)%columns,math.floor((i-1)/columns)
        button(w,id,choice,46+column*(width+6),bottom+row*38,width,32,white,
            value==v and deepTeal or nil,nil,value==v and primary or normal)
    end
    return bottom+height
end

local function preferences(w,query,role,history)
    local enabled,ready = grouping()
    local help = groupingHelp[role] or "Group linked characters on Navigator login. Enable on both accounts."
    if not ready then help = "Automatic grouping unavailable. Check for conflicting addons and reload." end
    local essentials = {
        {"grouping",0,"Account","Automatic grouping",help},
        {"sound",3,"Account","Ready chime","Play a sound when Liminal Passage is ready."},
    }
    local lock = {"panelLock",1,"Account","Lock travel panel","Turn off to drag the panel by its dotted handle."}
    local rows = {{"panelSize",9,"Account","Travel panel scale","Resize the travel panel independently of this window."}}
    local summary = "Panel "..account.panelScale.."%"
    if role=="Navigator" then
        table.insert(essentials,2,{"defaultMode",9,"Character","Default travel mode",
            "Start in this mode on login or reload. Your current trip stays unchanged."})
        table.insert(rows,1,lock)
        summary = summary..(account.panelLocked and "  ·  Locked" or "  ·  Unlocked")
    else
        table.insert(essentials,2,lock)
        if role=="Main" then
            rows[#rows+1]={"rememberPositions",2,"Account","Remember Navigator positions",
                "Save the latest position per Navigator. Off hides saved points and keeps recording place names. Use Forget location to clear both."}
            rows[#rows+1]={"learnRest",2,"Account","Rested location learning",
                "Learn one resting spot per Navigator while saving coordinates. Off pauses learning. Forget location also clears the learned spot."}
        end
    end
    if enabled then
        table.insert(essentials,2,{"groupRest",0,"Account","Grouping requirements",
            "The stricter rest rule applies. Both characters still need to rest to travel."})
    end
    local minimap = skin.pendingVisibility and "Change pending" or
        not launcher and "Minimap unavailable" or account.hidden and "Minimap off" or "Minimap on"
    local categories = {
        {key="travelSettings",title="Travel",cell=9,summary=summary,rows=rows},
        {key="notifications",title="Sound & notifications",cell=3,
            summary=chimeNames[account.chime]..(account.readinessChat and "  ·  Chat on" or "  ·  Chat off"),
            rows={
                {"chime",3,"Account","Chime sound","Choose the sound for travel readiness."},
                {"readinessChat",10,"Account","Readiness in chat","Show the destination and mode in chat."},
                {"infoBanners",6,"Account","Informational banners","Show readiness and cancellation updates. Warnings and errors stay visible."},
            }},
        {key="interface",title="Interface",cell=2,
            summary=(account.windowSize and "Custom" or widthNames[account.windowWidth]).."  ·  "..preferredScale().."%  ·  "..minimap,
            rows={
                {"launcher",2,"Account","Minimap button","Show the Leyliner shortcut on your minimap."},
                {"windowWidth",1,"Account","Window size","Drag the bottom-right corner to resize. Choose a preset to restore the standard height."},
                {"windowScale",1,"Account","Window scale","Resize Leyliner and its dialogs on this account."},
                {"windowPosition",2,"Character","Window position","Choose a preset or drag the header for a custom position."},
            }},
    }
    if role=="Main" then
        categories[#categories+1]={key="mapSettings",title="Map",cell=2,
            summary=(account.rememberPositions and Preferences.markers[account.markers] or "Positions off")
                .."  ·  "..Preferences.placeMarkers[account.placeMarkers],
            rows={
                {"markers",2,"Account","Navigator markers","Show saved positions on the world map. Requires Remember Navigator positions in Travel."},
                {"placeMarkers",2,"Account","Personal markers","Show your saved destinations independently of Navigator markers."},
                {"markerSize",1,"Account","Marker size","Resize both kinds of markers on the map."},
                {"markerContinents",2,"Account","Show on continent maps","Include markers when viewing a continent."},
                {"markerStars",9,"Account","Highlight favourites","Give favourite Navigators and personal destinations a gold accent."},
                {"mapButton",2,"Account","Map picker button","Show a shortcut to save personal destinations on the world map."},
            }}
    end
    if history then
        categories[#categories+1]={key="historySettings",title="Travel history",cell=10,
            summary=history.limit.." entries",rows={
                {"historyLimit",1,"Character","History retention","Keep your most recent journeys in the log. Older journeys still count toward your totals."},
                {"historyReset",6,"Character","Reset statistics","Clear this character's journey totals and travel history."},
            }}
    end
    local d,y,total = w.stroke,0,#essentials
    for _,category in ipairs(categories) do total = total+#category.rows end
    local function setting(key,cell,group,title,text)
        local pending = key=="launcher" and skin.pendingVisibility
        local padding=history and (key=="grouping" or key=="sound" or key=="panelLock") and 6 or history and 9 or 12
        local x,top = 46,y+padding
        local choice = key=="groupRest" or key=="panelSize" or key=="defaultMode" or key=="chime" or key=="historyLimit" or key=="historyReset"
            or key=="markers" or key=="placeMarkers" or key=="markerSize"
            or key=="windowScale" or key=="windowWidth" or key=="windowPosition"
        local width = span-x-(key=="chime" and 278 or key=="groupRest" and 208 or choice and 178 or pending and 158 or 108)
        icon(w,key.."Icon",cell,13,top,21,teal)
        local titleH = ui.label(w,key,title,x,top,width,white,"name")
        local label = w.labels[key]
        local titleW = math.ceil(label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth())
        local offset = titleW+10
        local groupY = top+1
        if titleW<=0 or offset+88>width then
            offset,groupY = 0,top+titleH+2
        else
            label:SetWidth(titleW+2)
        end
        local groupH = ui.label(w,key.."Group",group,x+offset,groupY,width-offset,query=="" and gold or muted,"GameFontNormalSmall")
        local descY = math.max(top+titleH,groupY+groupH)+4
        local bottom = descY+ui.label(w,key.."Text",text,x,descY,width,muted,"GameFontNormalSmall")+padding
        highlight(w,key.."Group",group,query)
        highlight(w,key,title,query)
        highlight(w,key.."Text",text,query)
        if key=="grouping" then
            if ready or enabled then
                switch(w,"toggleGrouping",title,y,bottom-y,enabled,function()
                    w.picker = nil
                    setGrouping(not enabled)
                end)
            else
                ui.label(w,"blockedGrouping","Off",span-48,y+(bottom-y)/2-8,42,muted)
            end
        elseif key=="panelLock" then
            switch(w,"toggleLock",title,y,bottom-y,account.panelLocked,function()
                account.panelLocked = not account.panelLocked
                panelLayout(account.panelLocked,account.panelScale)
            end)
        elseif key=="historyReset" then
            if history.total==0 then
                ui.label(w,"nothingToReset","No journeys yet",span-164,(y+bottom)/2-8,150,muted)
            elseif w.historyConfirm and w.historyConfirm.choice=="reset" then
                bottom=confirmHistory(w,history,bottom)
            else
                outline(w,"historyReset",option("historyReset","Reset statistics",function()
                    changeHistory(w,"reset")
                end),span-164,(y+bottom-32)/2,150,red)
            end
        elseif choice then
            bottom = picker(w,key,title,y,bottom,history)
            if key=="historyLimit" and w.historyConfirm and w.historyConfirm.choice~="reset" then
                bottom=confirmHistory(w,history,bottom)
            end
        elseif key=="readinessChat" or key=="infoBanners" or key=="rememberPositions"
            or key=="markerContinents" or key=="markerStars" or key=="mapButton" or key=="learnRest" then
            switch(w,"toggle"..key,title,y,bottom-y,account[key],function()
                account[key] = not account[key]
                if key=="rememberPositions" then Directory.collection(account[key]) end
                if key=="learnRest" then Directory.rest.enable(account[key]) end
                if key=="infoBanners" and not account[key] and travelNotice and travelNotice.kind=="info" then
                    travelNotice.dismissed = true
                end
            end)
        elseif key=="sound" then
            switch(w,"toggleSound",title,y,bottom-y,soundEnabled(),toggleSound)
        elseif not launcher then
            bottom = bottom+ui.label(w,"unavailable","Minimap button unavailable.",x,bottom,span-x-14,gold)+12
        elseif pending then
            outline(w,"pendingVisibility",option("pendingVisibility","Cancel change",changeVisibility),
                span-145,y+(bottom-y-32)/2,132,gold)
            bottom = bottom+ui.label(w,"queued","Close the minimap drawer to apply this change.",
                x,bottom,span-x-14,gold)+12
        else
            switch(w,"visibility",title,y,bottom-y,not account.hidden,changeVisibility)
        end
        y = bottom
    end
    local function stack(key,rows)
        local top = y
        y = y+d
        for i,row in ipairs(rows) do
            if i>1 then
                ui.line(w,row[1].."Rule",d,y,span-2*d,d,lineColor)
                y = y+d
            end
            setting(unpack(row))
        end
        y = y+d
        ui.line(w,key.."Fill",0,top,span,y-top,rail,-2)
        border(w,key.."Edge",0,top,span,y-top,steel)
    end
    if query~="" then
        -- Search the same strings we draw, including rows in collapsed sections.
        local results = {}
        local function collect(rows)
            for _,row in ipairs(rows) do
                if matches(row[3],query) or matches(row[4],query) or matches(row[5],query) then
                    results[#results+1] = row
                end
            end
        end
        collect(essentials)
        for _,category in ipairs(categories) do collect(category.rows) end
        if #results>0 then stack("results",results) end
        return y,#results,total
    end
    local function heading(key,title)
        local h = ui.label(w,key,title,0,y,span,gold,"caption")
        local x = math.ceil(w.labels[key]:GetStringWidth())+12
        if x<span then ui.line(w,key.."Rule",x,y+h/2,span-x,d,lineColor) end
        y = y+h+(history and 5 or 10)
    end
    heading("essentials","ESSENTIALS")
    stack("essentials",essentials)
    y = y+(history and 6 or 20)
    heading("more","MORE SETTINGS")
    local function category(entry)
        local key = entry.key
        local open = w.category==key
        local control = option(key,entry.title,function()
            for _,b in pairs(w.buttons) do b.pressed=nil end
            w.historyConfirm=nil
            w.picker = nil
            if w.category==key then w.category=nil else w.category=key end
            w.revealCategory = key
        end)
        if w.revealCategory==key then
            w.offsets.Settings = math.max(0,y-8)
            w.revealCategory = nil
        end
        local b = disclosure(w,key,control,entry.cell,y,open)
        if not b.summary then
            b.summary = b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
            skin.font(b.summary,"GameFontNormalSmall",layout)
            b.summary:SetTextColor(unpack(muted))
            b.summary:SetPoint("RIGHT",b,"RIGHT",-42,0)
        end
        b.summary:SetText(entry.summary)
        y = y+38+d
        if open then
            stack(key,entry.rows)
            if key=="interface" then
                y = y+16
                icon(w,"info",6,1,y,16,muted)
                y = y+ui.label(w,"access","Use "..commandName().." to open Leyliner even when the button is hidden.",
                    26,y,span-26,muted,"GameFontNormalSmall")+12
            end
        end
    end
    for _,entry in ipairs(categories) do category(entry) end
    ui.line(w,"categoriesEnd",0,y,span,d,lineColor)
    return y+d,total,total
end

local pale = {245/255,1,254/255}

local linkSteps = {
    {"Form a two-person party", "Invite the character on your other account. Both characters need Leyliner."},
    {"Send the request on your Main", "Choose Register Navigator, check both names and select Send request."},
    {"Accept on your Navigator", "Check the Main's name and choose Accept before the timer runs out."},
}
local travelSteps = {
    {"Meet in a party", "To group early, set Grouping requirements on both accounts. Both characters must be resting and out of combat to travel."},
    {"Check the travel panel", "Confirm the destination, scroll count and mode. Each Navigator can set a starting mode."},
    {"Start the trip", "Activate Liminal Passage on your Main when ready. Accept the game's summon to travel."},
}
local hostSteps = {
    {"Choose the destination", "Leave your Navigator in a resting area where you want the Main to arrive."},
    {"Group with your Main", "Click Request invite to have your Main lead. For a direct invite, Shift-click or use Invite Main, then accept on your Main."},
    {"Wait for arrival", "In One-shot, stay put while Leyliner checks for your Main. After leaving the party, you can choose to log out."},
}
local modes = {
    {"One-shot", "After confirming arrival, the Navigator leaves the party and offers a logout button. Logging out takes a separate click."},
    {"Stay grouped", "Both characters stay in the party after arrival. There is no logout offer."},
}
local destinationSteps = {
    {"Explore", "Search or use Filters to narrow the list. Choose a destination to compare saved Navigator positions. A suggested placement is for a new Navigator."},
    {"Coverage", "Covered means within 1,000 yards in a straight line. Best known means close to the best resting location we know, even if the entrance is far away. The table filter leaves the overview unchanged."},
    {"Network optimisation", "Each distinct entrance or location counts once. The score compares your Navigator positions with known resting locations. Missing positions earn no points."},
    {"Planning", "Each suggestion adds one new Navigator. Learned teleports can reduce ranking points. Prioritise favourites triples points for favourite locations."},
    {"Expand coverage", "A coverage gap is a location with no saved Navigator or usable teleport within 1,000 yards in a straight line. Planning favours placements that close the most gaps, then uses points to break ties. The count shows destinations newly covered by Navigators. Four dungeons sharing an entrance can add four destinations while closing one gap."},
    {"Show on map", "Click a map pin or a name in the details or Starting points to highlight its position for 10 seconds. Choose an entrance first if there are several. A Navigator needs a saved position. Close the map to return to the same view."},
    {"Starting points", "See straight-line distances from nearby resting locations, your closest saved Navigator and learned teleport landings. Terrain and detours can change how far you travel. Click a name to show it on the map."},
}
local troubleshooting = {
    {"Can't register?", "Use a two-person party outside a raid. The Main sends the request and the Navigator accepts."},
    {"Travel unavailable?", "Check that both characters are resting, your Main has a scroll and the cooldown has ended."},
    {"Changed a name?", "Group the linked characters. On the Main, open Navigators, choose Manage and then Refresh name."},
}

local function guideLink(w,key,title,x,y,width,action)
    local b = button(w,key,option(key,title,action),x,y,width,32,pale,deepTeal,nil,primary)
    ui.place(b.caption,b,14,8)
    if not b.arrow then b.arrow = glyph(b,8,width-25,8,16,pale) end
end

local function welcome(w)
    local y = 16+ui.label(w,"welcome","Link your first pair",18,16,span-36,white,"name")
    y = y+8+ui.label(w,"welcomeText","Your Main travels to your Navigator using a Scroll of Liminal Passage. Start by forming a two-person party.",
        18,y+8,span-36,muted)
    -- Illustrate the roles without implying a character has already been linked.
    for i,role in ipairs({"Main","Navigator"}) do
        local x = i==1 and 150 or span-150
        portrait(w,"example"..i,nil,x-22,y+16,44)
        ui.label(w,"exampleRole"..i,role,x-68,y+66,136,gold,"caption")
        w.labels["exampleRole"..i]:SetJustifyH("CENTER")
    end
    icon(w,"exampleStar",9,span/2-12,y+30,24,gold)
    guideLink(w,"openGuide","Open Guide",18,y+100,134,function() skin.tab="Guide" end)
    y = y+148
    ui.line(w,"welcomeFill",0,0,span,y,rail,-2)
    ui.line(w,"welcomeAccent",0,0,3,y,teal)
    return y+10
end

local function steps(w,prefix,items,y,query)
    for i,item in ipairs(items) do
        local key = prefix..i
        if prefix=="quick" then
            icon(w,key.."Ring",12,0,y,24,steel)
            icon(w,key.."Inner",12,1,y+1,22,rail)
        end
        ui.label(w,key.."Number",tostring(i),0,y+4,24,prefix=="quick" and teal or gold,"caption")
        w.labels[key.."Number"]:SetJustifyH("CENTER")
        y = y+ui.label(w,key.."Title",item[1],34,y,span-46,white,"name")
        y = y+4+ui.label(w,key.."Text",item[2],34,y+4,span-46,muted)+12
        if query then
            highlight(w,key.."Title",item[1],query)
            highlight(w,key.."Text",item[2],query)
        end
    end
    return y
end

local function topic(w,key,title,cell,items,y)
    local open = w.topic==key
    local control = option(key,title,function()
        for _,b in pairs(w.buttons) do b.pressed=nil end
        if w.topic==key then w.topic=nil else w.topic=key end
        w.revealTopic = key
    end)
    -- Resolve the row after layout changes, since the previous topic may
    -- have collapsed above it. showPage clamps this to the new scroll range.
    if w.revealTopic==key then
        w.offsets.Guide = math.max(0,y-8)
        w.revealTopic = nil
    end
    disclosure(w,key,control,cell,y,open)
    y = y+38+w.stroke
    if open then
        local bottom = steps(w,"answer",items,y+10)
        ui.line(w,"answerFill",0,y,span,bottom-y,rail,-2)
        y = bottom
    end
    return y
end

local function guide(w,role,query)
    local title,items = "Link your first pair",linkSteps
    if role=="Main" then title,items = "Travel on your Main",travelSteps
    elseif role=="Navigator" then title,items = "Host a trip",hostSteps end
    if w.guideRole~=role then
        w.guideRole,w.topic,w.revealTopic,w.offsets.Guide = role,nil,nil,0
    end
    local purpose="Leyliner helps your Main travel to a Navigator using a Scroll of Liminal Passage. Link the characters once, then reuse the link for future trips."
    local y=0
    -- Search renders complete topics with separate label pools. The regular
    -- accordion and its scroll position stay intact until the query clears.
    local function section(key,heading,cell,rows,intro)
        if query=="" then
            if intro then
                y=ui.paragraph(w,"purpose",intro,y,muted)
                y=y+ui.label(w,"quickHeading",heading,0,y,span,gold,"name")+10
                y=steps(w,"quick",rows,y)+4
            else
                y=topic(w,key,heading,cell,rows,y)
            end
            return
        end
        local match=matches(heading,query) or (intro and matches(intro,query))
        for _,item in ipairs(rows) do
            if matches(item[1],query) or matches(item[2],query) then match=true break end
        end
        if not match then return end
        local prefix="guideResult"..key
        y=y+ui.label(w,prefix,heading,0,y,span,teal,"name")+8
        highlight(w,prefix,heading,query)
        if intro then
            y=y+ui.label(w,"guideIntro",intro,0,y,span,muted)+10
            highlight(w,"guideIntro",intro,query)
        end
        y=steps(w,prefix,rows,y,query)+8
    end
    section("quick",title,nil,items,purpose)
    if items==linkSteps then section("firstTrip","Take your first trip",9,travelSteps)
    else section("linkPair","Link two characters",0,linkSteps) end
    section("modes","Travel modes",1,modes)
    if role=="Main" then
        section("usingDestinations","Using Destinations",2,destinationSteps)
    end
    section("troubleshoot","Troubleshooting",6,troubleshooting)
    if y==0 then return 0,0 end
    ui.line(w,"topicsEnd",0,y,span,w.stroke,lineColor)
    return y+w.stroke
end

local function sidebar(w,v,home,hasStats)
    local c = v.controls
    local h = ui.label(w,"character",v.character or "Unavailable",60,layout.header+20,98,white,"caption")
    -- On first show the wrapped height can still describe a single line.
    local name = w.labels.character
    if name.GetUnboundedStringWidth and name:GetUnboundedStringWidth()>98 then
        h = math.max(h,32)
    end
    w.profileHeight = h
    h = h+ui.label(w,"role",v.role or "Unavailable",60,layout.header+23+h,98,gold,"GameFontNormalSmall")
    local y = layout.header+math.max(76,40+h)
    -- Keep the fill below the profile rule and selection stripe, even on reuse.
    local d = w.stroke
    ui.line(w,"sidebar",d,layout.header+d,layout.sidebar-d,layout.height-layout.header-2*d,rail,-1)
    portrait(w,"player","player",15,layout.header+21,34)
    ui.line(w,"profileRule",12,y,layout.sidebar-24,d,lineColor)
    local tabs = w.tabs
    local function tab(target,top,key,text,cell,selected,allowed,action)
        local color = selected and white or muted
        local b
        if allowed then
            b = button(target,key,option(key,text,action,c.back),15,top,tabs.width-15,36,color,selected and {.08,.19,.23} or clear)
            ui.place(b.caption,b,37,9)
            if cell then
                if not b.icon then b.icon = glyph(b,cell,9,9,18,muted) end
                b.icon:SetVertexColor(unpack(selected and teal or muted))
            end
        else
            if cell then icon(target,key.."Icon",cell,24,top+9,18,selected and teal or muted) end
            ui.label(target,key.."Static",text,52,top+9,106,color,"caption")
        end
        if not cell then
            for i,height in ipairs({7,14,10}) do
                local x=25+(i-1)*5
                if b then
                    b.bars=b.bars or {}
                    local t=b.bars[i] or b:CreateTexture(nil,"OVERLAY")
                    b.bars[i]=t
                    ui.place(t,b,x-15,25-height)
                    t:SetSize(3,height)
                    t:SetColorTexture(unpack(selected and teal or muted))
                else
                    ui.line(target,"chartIcon"..i,x,top+25-height,3,height,muted)
                end
            end
        end
        if selected then ui.line(target,"selected",12,top,3,36,teal) end
    end
    local enabled = not v.prompt and not (v.manage and v.manage.confirm)
    local other = enabled and not v.warning
    local guideY = layout.height-layout.footer-44
    tab(tabs,0,"registration",home,0,not skin.tab,enabled,function() skin.tab=nil end)
    local nextY=40
    if v.role=="Main" then
        tab(tabs,nextY,"destinations","Destinations",2,skin.tab=="Destinations",other,function() skin.tab="Destinations" end)
        nextY=nextY+40
    end
    if hasStats then
        tab(tabs,nextY,"statistics","Statistics",nil,skin.tab=="Statistics",other,function() skin.tab="Statistics" end)
        nextY=nextY+40
    end
    tab(tabs,nextY,"preferences","Settings",1,skin.tab=="Settings",other,function() skin.tab="Settings" end)
    tab(w,guideY,"guide","Guide",6,skin.tab=="Guide",other,function() skin.tab="Guide" end)
    local start = y+12
    showPage(tabs,"tabs",0,start,guideY-start-8,nextY+36,not enabled)
end

-- Keep the Main on the left on both clients. Only the selected peer can
-- supply a party portrait, even when two saved names are identical.
local function linkedPair(w,v)
    local m = v.manage
    local unit = m.portraitUnit and m.portraitUnit()
    local main = v.role=="Main"
    local function centered(key,text,x,y,width,color,font)
        local h = ui.label(w,key,text,x,y,width,color,font)
        w.labels[key]:SetJustifyH("CENTER")
        return y+h
    end
    local function person(key,role,x,own)
        local name = own and v.character or m.name
        portrait(w,key.."Portrait",own and "player" or unit,x-26,14,52)
        local y = centered(key.."Role",role,x-92,72,184,gold,"GameFontNormalSmall")
        return centered(key.."Name",name or "Unavailable",x-92,y+4,184,white,"name")
    end
    local a = person("pairMain","MAIN",110,main)
    local b = person("pairNavigator","NAVIGATOR",span-110,not main)
    local mid = span/2
    for i=1,6 do
        local gap = 18+(i-1)*10
        ui.line(w,"linkLeft"..i,mid-gap-5,49,5,w.stroke,gold)
        ui.line(w,"linkRight"..i,mid+gap,49,5,w.stroke,gold)
    end
    icon(w,"linkStar",9,mid-12,37,24,gold)
    local status = centered("pairStatus",unit and "In party" or "Registered",mid-64,67,128,unit and teal or muted)
    local bottom = math.max(a,b,status)
    if m.detail then
        bottom = centered("pairDetail",m.detail,12,bottom+8,span-24,gold)
    end
    local h = bottom+14
    ui.line(w,"pairFill",0,0,span,h,rail,-3)
    border(w,"pairEdge",0,0,span,h,lineColor)
    return h
end

local function actionCard(w,key,control,cell,text,x,y,width)
    local b = button(w,key,control,x,y,width,32,white,card,nil,normal)
    if not b.help then
        b.help = b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        skin.font(b.help,"GameFontNormalSmall",layout)
        b.help:SetTextColor(unpack(muted))
        for _,label in ipairs({b.caption,b.help}) do
            label:SetJustifyH("LEFT")
            label:SetWordWrap(true)
            label:SetNonSpaceWrap(true)
        end
        b.icon = glyph(b,cell,0,0,21,teal)
        b.arrow = glyph(b,8,0,0,16,muted)
    end
    local textWidth = width-78
    local titleH = ui.measure(b.caption,control.label,textWidth)
    local helpH = ui.measure(b.help,text,textWidth)
    local h = 16+titleH+4+helpH+16
    b:SetHeight(h)
    ui.place(b.caption,b,46,16)
    ui.place(b.help,b,46,16+titleH+4)
    ui.place(b.icon,b,13,(h-21)/2)
    ui.place(b.arrow,b,width-26,(h-16)/2)
    edges(b,width,h,w.stroke)
    paintButton(b)
    return h
end

local function closeEditor(w)
    w.editing,w.editError=nil,nil
    for _,box in pairs(w.fields or {}) do box:ClearFocus() box:Hide() end
end

local personalFields={{"label","Destination label"},{"nick","Nickname"},{"note","Private notes"}}
local function directoryDetails(w,m,y)
    local e=m.directory(m.portraitUnit and m.portraitUnit())
    local function action(key,title,x,top,width,fn)
        outline(w,key,{label=title,click=function()
            if skin.safe() then fn() repaint() end
        end},x,top,width,teal)
    end
    local where=e.text
    if e.time then
        local ok,stamp=pcall(date,"%Y-%m-%d %H:%M:%S",e.time)
        if ok and stamp then where=where.."  ·  "..stamp end
    end
    y=y+ui.label(w,"lastReport",where,0,y,span,muted,"GameFontNormalSmall")+8
    if e.point then
        local p=e.point
        local ok,stamp=pcall(date,"%Y-%m-%d %H:%M:%S",p.time)
        local line=("Saved position · %s · %.1f, %.1f"):format(e.zone,p.x*100,p.y*100)
        if ok and stamp then line=line.."  ·  "..stamp end
        local h=ui.label(w,"savedPosition",line,22,y,span-22,muted,"GameFontNormalSmall")
        if not w.editing then skin.mapLink(w,"saved",e.place or "Saved position",p,0,y-2,span,h+4,true) end
        y=y+h+8
    end
    if w.editing then
        for _,field in ipairs(personalFields) do
            local key,title=unpack(field)
            local box=w.fields[key]
            ui.label(w,key.."Label",title,0,y+7,146,gold,"GameFontNormalSmall")
            border(w,key.."Border",150,y,span-150,30,steel)
            ui.place(box,w.frame,158,y)
            box:Show()
            y=y+36
        end
        if w.editError then y=y+ui.label(w,"editError",w.editError,0,y,span,red)+6 end
        action("cancelDetails","Cancel",span-226,y,90,function() closeEditor(w) end)
        action("saveDetails","Save changes",span-128,y,128,function()
            local values={}
            for key,box in pairs(w.fields) do values[key]=box:GetText() end
            if m.change("save",values) then closeEditor(w)
            else w.editError="Could not save. Check the link and use plain text without markup." end
        end)
        return y+32
    end
    for _,field in ipairs(personalFields) do
        local key,title=unpack(field)
        if e[key] then y=y+ui.label(w,"saved"..key,title.." · "..e[key],0,y,span,gold,"GameFontNormalSmall")+4 end
    end
    if not Directory.writable() then
        return y+ui.label(w,"unavailable","Directory data unavailable. Saved data is unchanged.",0,y,span,gold)
    end
    if not m.change then return y end
    favourite(w,"detailStar",m,e,0,y)
    action("editDetails","Edit details",36,y,116,function()
        w.editing=m.peer
        w.fields=w.fields or {}
        for index,field in ipairs(personalFields) do
            local key=field[1]
            local box=w.fields[key]
            if not box then
                box=CreateFrame("EditBox",nil,w.frame)
                w.fields[key]=box
                box:SetAutoFocus(false)
                box:SetMaxLetters(Directory.limits[key])
                box:SetHeight(30)
                skin.font(box,"caption",layout)
                box:SetTextColor(unpack(white))
                box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
                box:SetScript("OnTabPressed",function()
                    if not w.editing or not skin.safe() then return end
                    local step=IsShiftKeyDown() and -1 or 1
                    local nextField=personalFields[(index-1+step)%#personalFields+1]
                    w.fields[nextField[1]]:SetFocus()
                end)
                box:SetScript("OnEscapePressed",function() closeEditor(w) repaint() end)
            end
            box:SetWidth(span-166)
            box:SetText(e[key] or "")
        end
    end)
    if e.time then
        action("forgetPlace","Forget location",span-154,y,154,function() m.change("forget") end)
    end
    return y+32
end

local function manage(w,v,height)
    local c = v.controls
    local y = linkedPair(w,v)+16
    if v.manage.directory then
        y=directoryDetails(w,v.manage,y)+14
        if w.editing then return y end
    end
    local width = c.refresh and c.retry and (span-12)/2 or span
    local cards = 0
    if c.refresh then
        cards = actionCard(w,"refresh",c.refresh,4,"Update the saved name after a rename.",0,y,width)
    end
    if c.retry then
        cards = math.max(cards,actionCard(w,"retry",c.retry,5,
            "Ask this Navigator to confirm the link again.",span-width,y,width))
    end
    y = y+cards
    if v.hint then y = ui.paragraph(w,"manageHint",v.hint,y+(cards>0 and 12 or 0),muted) end
    if c.remove then
        local text = "Only your account loses this link."
        local labelH = ui.measure(w.measure,text,span-190)
        local rowH = math.max(32,labelH)
        y = math.max(y+24,height-rowH-32)
        ui.line(w,"removeRule",0,y,span,w.stroke,lineColor)
        y = y+16
        ui.label(w,"scope",text,0,y+(rowH-labelH)/2,span-190,muted)
        outline(w,"remove",c.remove,span-172,y+(rowH-32)/2,172,red)
        y = y+rowH+16
    end
    return y
end

local function resetScale()
    if skin.safe() then account.windowScale = 100 repaint() end
end

local function centerWindow()
    if skin.safe() then setPosition("center") repaint() end
end

local function newSlider(w)
    local s = CreateFrame("Slider",nil,w.frame)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(134,24)
    s:SetMinMaxValues(75,150)
    s:SetValueStep(5)
    s:SetObeyStepOnDrag(true)
    local track = s:CreateTexture(nil,"BACKGROUND")
    track:SetPoint("CENTER",s,"CENTER",0,0)
    track:SetSize(124,4)
    track:SetColorTexture(unpack(steel))
    local progress = s:CreateTexture(nil,"BORDER")
    progress:SetPoint("LEFT",s,"LEFT",5,0)
    progress:SetColorTexture(unpack(teal))
    progress:Hide()
    local thumb = s:CreateTexture(nil,"ARTWORK")
    thumb:SetSize(10,16)
    thumb:SetColorTexture(unpack(teal))
    s:SetThumbTexture(thumb)
    s:EnableMouse(true)
    -- Keep the track still under the pointer until the user lets go.
    s:SetScript("OnMouseDown",function(_,key)
        if key=="LeftButton" then
            s.tracking = true
            w.labels.percent:SetTextColor(unpack(teal))
            w.labels.percent:SetText(percent(s:GetValue()).."%")
        end
    end)
    s:SetScript("OnValueChanged",function(_,value)
        if value>75 then
            progress:SetSize(124*(value-75)/75,4)
            progress:Show()
        else progress:Hide() end
        if s.tracking then w.labels.percent:SetText(percent(value).."%") end
    end)
    local function showTooltip()
        if not GameTooltip then return end
        GameTooltip:SetOwner(s,"ANCHOR_TOP")
        GameTooltip:SetText("Window scale ("..preferredScale().."%)")
        GameTooltip:AddLine("Release to resize Leyliner and its dialogs.")
        if w.frame:GetScale() < preferredScale()/100 then
            GameTooltip:AddLine("The gold percentage shows the reduced scale that fits your screen.")
        end
        GameTooltip:Show()
    end
    s:SetScript("OnMouseUp",function(_,key)
        if key~="LeftButton" or not s.tracking then return end
        s.tracking = nil
        if skin.safe() then account.windowScale = percent(s:GetValue()) end
        repaint()
        if GameTooltip and GameTooltip:IsOwned(s) then showTooltip() end
    end)
    local function leave()
        if GameTooltip and GameTooltip:IsOwned(s) then GameTooltip:Hide() end
    end
    s:SetScript("OnEnter",showTooltip)
    s:SetScript("OnLeave",leave)
    s:SetScript("OnHide",function() s.tracking = nil leave() end)
    return s
end

local function footerLabel(w,key,text,x,y,width,color)
    ui.label(w,key,text,x,y,width,color,"GameFontNormalSmall")
    local label = w.labels[key]
    label:SetHeight(layout.footer)
    label:SetJustifyV("MIDDLE")
end

-- Preview only geometry during a drag. A single repaint on release keeps
-- roster, search, route comparisons and Planning out of the cursor loop.
local function resizeGrip(w)
    local f=w.frame
    local grip=CreateFrame("Frame",nil,f)
    grip:SetSize(20,22)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    local marks={}
    for i=1,3 do
        for j=1,i do
            local dot=grip:CreateTexture(nil,"OVERLAY")
            dot:SetSize(3,3)
            ui.place(dot,grip,16-j*5,18-(i-j)*5)
            marks[#marks+1]=dot
        end
    end
    local function tint(color)
        for _,dot in ipairs(marks) do dot:SetColorTexture(unpack(color)) end
    end
    tint(muted)
    local preview=CreateFrame("Frame",nil,grip)
    preview:SetFrameLevel(f:GetFrameLevel()+10)
    preview:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    local function patch(color)
        local t=preview:CreateTexture(nil,"OVERLAY")
        t:SetColorTexture(unpack(color))
        return t
    end
    local top,bottom,leftEdge,rightEdge=patch(teal),patch(teal),patch(teal),patch(teal)
    local bg=patch(rail)
    bg:SetSize(132,28)
    bg:SetPoint("BOTTOMRIGHT",preview,"BOTTOMRIGHT",-3,3)
    local label=preview:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    skin.font(label,"caption",layout)
    label:SetPoint("CENTER",bg,"CENTER",0,0)
    label:SetTextColor(unpack(teal))
    preview:Hide()
    local drag
    local function leave()
        if GameTooltip and GameTooltip:IsOwned(grip) then GameTooltip:Hide() end
        tint(muted)
    end
    local function cancel()
        drag=nil
        grip:SetScript("OnUpdate",nil)
        preview:Hide()
        leave()
    end
    w.cancelResize=cancel
    local function allowed()
        return not w.resizeLocked and not w.dragging and not w.slider.tracking and skin.safe()
    end
    local function update()
        local d=drag
        if not d then return end
        if not allowed() or d.sw~=UIParent:GetWidth() or d.sh~=UIParent:GetHeight()
            or d.scale~=f:GetEffectiveScale() then return cancel() end
        local x,y=GetCursorPosition()
        local b=Preferences.windowBounds
        local function clamp(n,lo,hi)
            return math.max(lo,math.min(math.floor(hi),math.floor(n+.5)))
        end
        local width=clamp(d.width+(x-d.x)/d.scale,b.minWidth,d.maxWidth)
        local height=clamp(d.height+(d.y-y)/d.scale,b.minHeight,d.maxHeight)
        if width==d.w and height==d.h then return end
        d.w,d.h=width,height
        preview:SetSize(width,height)
        top:SetSize(width,2)
        bottom:SetSize(width,2)
        leftEdge:SetSize(2,height)
        rightEdge:SetSize(2,height)
        ui.place(top,preview,0,0)
        ui.place(bottom,preview,0,height-2)
        ui.place(leftEdge,preview,0,0)
        ui.place(rightEdge,preview,width-2,0)
        label:SetText(width.." x "..height)
        preview:Show()
    end
    grip:SetScript("OnEnter",function()
        if drag or not allowed() then return end
        tint(teal)
        if not GameTooltip then return end
        GameTooltip:SetOwner(grip,"ANCHOR_TOP")
        GameTooltip:SetText("Resize window")
        GameTooltip:AddLine("Drag to resize for all characters. Release to apply.")
        GameTooltip:AddLine("Move the window up or left for more room.")
        GameTooltip:AddLine("Restore a preset in Settings under Interface.")
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave",leave)
    grip:SetScript("OnHide",cancel)
    grip:SetScript("OnDragStart",function()
        if not allowed() or not canEdit() then return end
        local sw,sh=UIParent:GetWidth(),UIParent:GetHeight()
        local cx,cy=f:GetCenter()
        if not cx or not cy or sw<=0 or sh<=0 then return end
        leave()
        local x,y=GetCursorPosition()
        local scale=f:GetScale()
        local l,t=cx-layout.width/2,cy+layout.height/2
        local b=Preferences.windowBounds
        -- Keep the top left fixed and honour the same fit margin as ui.fitLimit.
        drag={x=x,y=y,scale=f:GetEffectiveScale(),sw=sw,sh=sh,l=l,t=t,
            width=layout.width,height=layout.height,
            maxWidth=math.min(b.maxWidth,sw/scale-math.max(12,l)+.0001),
            maxHeight=math.min(b.maxHeight,t,sh/scale-12)+.0001}
        grip:SetScript("OnUpdate",update)
        update()
    end)
    grip:SetScript("OnDragStop",function()
        update()
        local d=drag
        cancel()
        if not d or (d.w==d.width and d.h==d.height) or not canEdit() then return end
        account.windowSize={width=d.w,height=d.h}
        local scale=windowScale(w,math.min(d.sw/(d.w+12),d.sh/(d.h+12)))
        -- Shrinking a screen-fitted window can restore the preferred scale.
        -- Save the centre actually reachable at that scale.
        local halfW,halfH=d.w*scale/2,d.h*scale/2
        character.windowX=math.max(halfW,math.min(d.sw-halfW,d.l*f:GetScale()+halfW))/d.sw
        character.windowY=math.max(halfH,math.min(d.sh-halfH,d.t*f:GetScale()-halfH))/d.sh
        repaint()
    end)
    return grip
end

local function scaleControls(w,y,locked)
    local s = w.slider or newSlider(w)
    w.slider = s
    w.grip=w.grip or resizeGrip(w)
    w.resizeLocked=locked
    if locked then w.cancelResize() end
    w.grip:EnableMouse(not locked)
    ui.place(w.grip,w.frame,layout.width-21,layout.height-24)
    ui.place(s,w.frame,right-330,y+(layout.footer-s:GetHeight())/2)
    footerLabel(w,"scale","Window scale",right-423,y,91,muted)
    footerLabel(w,"percent",percent(s.tracking and s:GetValue() or preferredScale()).."%",
        right-188,y,48,teal)
    if locked then s.tracking = nil end
    if not s.tracking then s:SetValue(preferredScale()) end
    s:EnableMouse(not locked)
    button(w,"resetScale",{label="Reset",click=not locked and resetScale or nil},
        right-134,y+5,60,25,white,card)
    button(w,"centerWindow",{label="Center",click=not locked and centerWindow or nil},
        right-68,y+5,68,25,white,card)
end

local function searchField(w,key)
    if not key then hideSearch(w) return "" end
    local x,y = right-232-(key=="Guide" and 190 or 0),layout.header+12
    if not w.search then
        local box = CreateFrame("EditBox",nil,w.frame)
        w.search,w.queries = box,{}
        box:SetAutoFocus(false)
        box:SetMaxLetters(60)
        box:SetSize(172,32)
        skin.font(box,"caption",layout)
        box:SetTextColor(unpack(white))
        local function update(raw)
            local section = w.searchKey
            if not section or (issecretvalue and issecretvalue(raw)) then return end
            w.page.picker = nil
            w.page.historyConfirm,w.page.historyMenu=nil,nil
            w.page.sortOpen = nil
            w.queries[section] = raw
            w.page.offsets[section..":filtered"] = 0
            w.page.offsets[section..":filtered:favourites"] = 0
            for _,b in pairs(w.page.buttons) do b.pressed=nil end
            repaint()
        end
        w.clearQuery = function()
            box:ClearFocus()
            box:SetText("")
            update("")
        end
        box:SetScript("OnTextChanged",function(self,typed)
            if typed then update(self:GetText()) end
        end)
        box:SetScript("OnEscapePressed",w.clearQuery)
        box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    end
    local raw = w.queries[key] or ""
    if w.searchKey~=key then
        w.search:ClearFocus()
        w.searchKey = key
        w.search:SetText(raw)
    end
    ui.place(w.search,w.frame,x+30,y)
    w.search:Show()
    ui.line(w,"searchFill",x,y,232,32,rail,-1)
    border(w,"searchEdge",x,y,232,32,steel)
    icon(w,"lens",12,x+8,y+9,13,muted)
    icon(w,"lensHole",12,x+10,y+11,9,rail)
    ui.line(w,"handle",x+18,y+21,6,2,muted)
    w.lines.handle:SetRotation(-math.pi/4)
    if raw=="" then
        local hint=key=="Guide" and "Search guide" or key=="Statistics" and "Search history" or key=="Destinations" and "Search destinations" or "Search"
        ui.label(w,"placeholder",hint,x+30,y+8,160,muted,"caption")
    else
        local clearButton = button(w,"clearSearch",option("clearSearch","Clear",w.clearQuery),x+202,y,30,32,teal)
        clearButton.caption:Hide()
        if not clearButton.icon then clearButton.icon=glyph(clearButton,11,7,8,16,muted) end
    end
    return raw:lower():match("^%s*(.-)%s*$")
end

-- Filter the completed result before choosing a standalone popup or inline
-- banner. A failed cancellation may have been promoted to an error.
function skin.filterNotice(v)
    local notice = v.notice
    if notice and notice.kind=="info" and (notice.dismissed or not account.infoBanners) then
        notice.dismissed = true
        v.notice,v.message = nil,nil
    end
end

-- Travel feedback belongs to the open window only. Repeated state packets
-- must not renew a deadline or undo a dismissal.
function skin.travelFeedback(kind,title,detail)
    if not windowOpen then return end
    if travelNotice and travelNotice.kind==kind and travelNotice.title==title and travelNotice.detail==detail then return end
    if not travelNotice and not kind then return end
    travelNotice = kind and {kind=kind,title=title,detail=detail,started=GetTime(),
        dismissed=kind=="info" and not account.infoBanners} or nil
    repaint()
end

local themes = {
    success={color={120/255,230/255,163/255},cell=0,title="Registration complete",seconds=5},
    warning={color={1,202/255,118/255},cell=1,title="Check registration"},
    error={color={1,145/255,139/255},cell=2,title="Registration error"},
    info={color={115/255,218/255,250/255},cell=3,title="Registration update",seconds=8},
}
local fade = .23
local function opacity(event,deadline,t)
    local alpha = math.min(1,(t-event.started)/fade)
    if deadline then alpha = math.min(alpha,(deadline-t)/fade) end
    if event.leaving then alpha = math.min(alpha,1-(t-event.leaving)/fade) end
    alpha = math.max(0,alpha)
    return alpha*alpha*(3-2*alpha)
end

local function banner(w,v,y,width,allowTravel)
    local event,detail,dismiss
    if v.warning then
        event,detail,dismiss = v.warningEvent,v.warning,v.controls.dismiss
    elseif v.message then
        event,detail,dismiss = v.notice,v.message,v.controls.dismissMessage
    elseif allowTravel and travelNotice and not travelNotice.dismissed then
        local duration = themes[travelNotice.kind].seconds
        if not duration or GetTime()<travelNotice.started+duration then
            event,detail = travelNotice,travelNotice.detail
        end
    end
    if not event then stopBanner(w) return y end
    local theme = themes[event.kind or "warning"]
    local color = theme.color
    if not w.banner then
        local frame = CreateFrame("Frame",nil,w.frame)
        w.banner = {frame=frame,skin=skin,layout=layout,labels={},lines={},buttons={}}
    end
    local b = w.banner
    local f = b.frame
    b.stroke = w.stroke
    ui.place(f,w.frame,w.inset,y)
    local textWidth = width-90
    local titleH = ui.label(b,"heading",event.title or theme.title,44,12,textWidth,color,"name")
    local h = 28+titleH+ui.label(b,"detail",event.detail or detail,44,16+titleH,textWidth,white,"GameFontNormalSmall")
    f:SetSize(width,h)
    ui.line(b,"fill",0,0,width,h,rail,-3)
    ui.line(b,"wash",0,0,width,h,{color[1],color[2],color[3],.09},-2)
    border(b,"edge",0,0,width,h,{color[1],color[2],color[3],.4})
    ui.line(b,"accent",0,0,3,h,color)
    local symbol = b.lines.symbol or picture(f,path.."FeedbackIcons",0,0,21,21,"OVERLAY")
    b.lines.symbol = symbol
    ui.place(symbol,f,12,(h-21)/2)
    symbol:SetTexCoord(theme.cell/4,(theme.cell+1)/4,0,1)
    symbol:SetVertexColor(unpack(color))
    symbol.used = true
    symbol:Show()
    local now = GetTime()
    event.started = event.started or now
    local deadline = theme.seconds and event.started+theme.seconds
    local function animate()
        local t = GetTime()
        if (deadline and t>=deadline) or (event.leaving and t>=event.leaving+fade) then
            stopBanner(w)
            if dismiss then dismiss.click()
            elseif travelNotice==event then event.dismissed=true repaint() end
            return
        end
        f:SetAlpha(opacity(event,deadline,t))
        if not deadline and not event.leaving and t>=event.started+fade then
            f:SetScript("OnUpdate",nil)
        end
    end
    -- Preserve a held click across repaints of this event only. Use the
    -- latest snapshot's dismiss action when the exit animation completes.
    b.animate = animate
    if b.event~=event then
        b.event = event
        b.close = {label=dismiss and dismiss.label or "Dismiss notification",click=function()
            if skin.safe() and not event.leaving then
                event.leaving = GetTime()
                f:SetScript("OnUpdate",b.animate)
            end
        end}
    end
    local close = button(b,"dismiss",b.close,width-37,(h-32)/2,32,32,muted)
    close.caption:Hide()
    if not close.icon then close.icon = glyph(close,11,8,8,16,muted) end
    ui.recycle(b,true)
    f:SetAlpha(opacity(event,deadline,now))
    f:SetScript("OnUpdate",animate)
    f:Show()
    return y+h+16
end

function skin.draw(w,v)
    windowOpen = true
    if skin.picker and skin.picker.active then
        if v.prompt or v.warning or v.manage or v.role~="Main" then skin.picker.stop()
        else
            if w.closePoints then w.closePoints() end
            suspendForPicker(w)
            return
        end
    end
    resizeWindow(w)
    -- Measure labels at the final scale, including the first frame after login.
    local scale = windowScale(w,ui.fitLimit(w,layout.height))
    if not w.dragging then w.frame:SetScale(scale) end
    w.stroke = stroke(w.frame:GetScale())
    w.page.stroke = w.stroke
    local c = v.controls
    local hasStats=v.role=="Main" or (v.role=="Unregistered" and History.hasRecord(v.characterID))
    if v.prompt or v.manage or v.warning or (skin.tab=="Statistics" and not hasStats)
        or (skin.tab=="Destinations" and (v.role~="Main" or not v.roster)) then skin.tab = nil end
    -- The dotted trail moves left with the mountains on smaller windows.
    local lift=math.min(19,math.max(0,(Preferences.widths.wide-layout.width)/3))
    ui.label(w,"title","Leyliner",197,24-lift*.7,340,nil,"GameFontNormalHuge")
    ui.label(w,"subtitle","A R C A N E   T R A V E L   N E T W O R K",198,66-lift,360,gold,"GameFontNormalSmall")
    if not v.prompt and not (v.manage and v.manage.confirm) then
        local close = button(w,"close",c.close,layout.width-39,13,26,26,muted,rail)
        close:SetFrameLevel(w.bar:GetFrameLevel()+1)
        close.caption:Hide()
        if not close.icon then close.icon = glyph(close,11,3,3,20,white) end
    end
    ui.line(w,"rule",0,layout.header,layout.width,w.stroke,gold)
    local home = v.role=="Main" and "Navigators" or v.role=="Navigator" and "My Main" or "Registration"
    local section = skin.tab or v.manage and "Manage registration" or home
    ui.label(w,"section",section,v.manage and right-302 or left,layout.header+16,302,nil,"GameFontNormalLarge")
    w.labels.section:SetJustifyH(v.manage and "RIGHT" or "LEFT")
    sidebar(w,v,home,hasStats)
    local destinations=section=="Destinations"
    local searchable = not v.prompt and not v.warning and (section=="Navigators" or section=="Settings" or section=="Statistics" or section=="Guide" or destinations)
    if w.placeDraft and (not destinations or not searchable or v.manage) then w.closePlace() end
    local query = searchField(w,searchable and not w.placeDraft and section)
    local found,total,pageInset,destinationKey
    local page = w.page
    if not destinations then
        if w.closePoints then w.closePoints() end
        page.ageOpen,page.categoryOpen,page.filtersOpen,page.qualityOpen=nil,nil,nil,nil
        if page.width~=span then
            page.width=span
            page.clip:SetWidth(span)
            page.frame:SetWidth(span)
        end
    end
    if w.ranks and (not destinations or layout.width<Preferences.widths.standard) then
        w.ranks.clip:Hide()
        w.ranks.scrollbar:Hide()
    end
    page.historyQueries=w.queries
    page.paintRows=nil
    if section~="Statistics" then page.historyMenu=nil end
    if page.historyID~=v.characterID then
        page.historyID,page.historyPeer,page.historyConfirm=v.characterID,nil,nil
    end
    local history=section=="Settings" and hasStats and History.settings(page.historyID)
    if not history or page.historyConfirm and history.revision~=page.historyConfirm.revision then
        page.historyConfirm=nil
    end
    local footer = layout.height-layout.footer
    if page.editing and (not v.manage or not v.manage.change or page.editing~=v.manage.peer) then
        closeEditor(page)
    end
    local directory=searchable and section=="Navigators" and v.roster
    directoryPage=(directory or destinations) and "list" or (v.manage and v.manage.directory and "details")
    -- Keep responses and dismissible warnings in sight even on long lists.
    local start = body
    if v.prompt or (v.manage and v.manage.confirm) then stopBanner(w)
    else start = banner(w,v,body,span,not skin.tab and not v.manage) end
    if directory then start=start+directoryTools(w,start) else page.sortOpen=nil end
    local height = footer-start-8
    local locked = v.prompt or (v.manage and v.manage.confirm)
    local y = 0
    if v.prompt then
        y = ui.paragraph(page,"pending","Respond to the registration request.",0,teal)
    elseif v.manage then
        if not v.manage.confirm then
            local destination = home=="My Main" and "Back to my Main" or "Back to Navigators"
            local back = button(w,"back",c.back,left,layout.header+12,168,32,muted,nil,destination)
            ui.place(back.caption,back,22,8)
            if not back.arrow then
                back.arrow = glyph(back,8,0,8,16,muted)
                back.arrow:SetTexCoord(1/8,0,1/2,1)
            end
        end
        y = manage(page,v,height)
    elseif destinations then
        destinationPage=destinationPage or newDestinationPage(ui,button,option,chevron,normal,highlight,
            icon,portrait,viewport,showPage,white,muted,teal,gold,rail,card,lineColor,
            repaint,canEdit,border,glyph,danger)
        start,y,found,total,pageInset,destinationKey=destinationPage(w,v,left,start,span,footer-8,query)
        height=footer-start-8
    elseif section=="Statistics" then
        statistics=statistics or newStatistics(ui,border,white,muted,teal,gold,rail,card,lineColor,
            button,option,chevron,normal,highlight,matches)
        start,y=statistics(w,v,left,start,span,footer-8,query)
        height=footer-start-8
    elseif section=="Guide" then
        local destination = home=="Navigators" and "View Navigators" or home=="My Main" and "View my Main" or "Open Registration"
        guideLink(w,"guideHome",destination,right-180,layout.header+12,180,function() skin.tab=nil end)
        y,found = guide(page,v.role,query)
    elseif section=="Settings" then
        y,found,total = preferences(page,query,v.role,history)
    else
        if v.intro and v.role=="Unregistered" and not v.warning then
            y = welcome(page)
        else
            y = ui.paragraph(page,"intro",v.intro,0)
        end
        y,found = roster(page,v,y,query)
        y = y+4
        if section=="Navigators" then total = v.count end
        if c.register then
            -- Keep registration reachable even at the top of a long roster.
            height = height-40
            outline(w,"register",c.register,right-206,footer-40,206,teal)
        end
    end
    if total then
        local filtered=query~="" or directory and page.only or destinations and found~=total
        local count = filtered and found.."/"..total or tostring(total)
        local title = w.labels.section
        local width = title:GetStringWidth()
        ui.label(w,"number",count,left+math.ceil(width)+10,layout.header+21,90,teal,"caption")
    end
    if directory and page.only and query=="" and found==0 then
        y=ui.paragraph(page,"empty","No favourites yet. Select a star beside a Navigator.",0,muted)
    elseif not destinations and query~="" and found==0 then
        local message = section=="Guide" and "No matching guide topics" or section=="Settings" and "No matching settings" or "No matching Navigators"
        y = ui.paragraph(page,"empty",message,0,muted)
        outline(page,"clearFilter",option("clearFilter","Clear search",w.clearQuery),0,y+8,132,teal)
        y = y+40
    elseif not skin.tab and not v.prompt and not v.manage and v.hint then
        y = y+ui.label(page,"hint",v.hint,0,y,span,muted)
    end
    if section~="Settings" then page.picker=nil end
    local pageKey = query~="" and section..":filtered" or section
    if destinationKey then pageKey=destinationKey end
    if destinations and w.placeDraft then pageKey="placeEditor" end
    if section=="Statistics" then
        if page.historyMenu then pageKey="Statistics:menu"
        elseif page.historyPeer then pageKey="Statistics:filtered" end
    end
    if directory and page.only then pageKey=pageKey..":favourites" end
    showPage(page,v.prompt and "prompt" or pageKey,left+(pageInset or 0),start,height,y,locked)
    ui.line(w,"railEdge",layout.sidebar,layout.header+w.stroke,w.stroke,layout.height-layout.header-2*w.stroke,lineColor)
    ui.line(w,"divider",left,footer,span,w.stroke,lineColor)
    icon(w,"versionIcon",9,16,footer+10,15,muted)
    footerLabel(w,"version",productVersion,38,footer,120,muted)
    icon(w,"chat",10,left,footer+10,15,muted)
    footerLabel(w,"footer",commandName(),left+22,footer,96,muted)
    scaleControls(w,footer,locked)
    ui.finish(w,footer+layout.footer,true)
end

local function pairing(w,v,record,y)
    local unit = record.portraitUnit and record.portraitUnit()
    local h
    if v.prompt then
        local function person(key,name,role,token,x)
            portrait(w,key.."Portrait",token,x+59,y+14,52)
            local roleH = ui.label(w,key.."Role",role,x,y+72,170,gold,"GameFontNormalSmall")
            local nameH = ui.label(w,key,name,x,y+75+roleH,170,white,"caption")
            w.labels[key.."Role"]:SetJustifyH("CENTER")
            w.labels[key]:SetJustifyH("CENTER")
            return 75+roleH+nameH+14
        end
        local mainUnit,navUnit = "player",unit
        if not record.isMain then mainUnit,navUnit = unit,"player" end
        h = math.max(person("main",record.main,"MAIN",mainUnit,32),
            person("navigator",record.navigator,"NAVIGATOR",navUnit,250))
        icon(w,"star",9,214,y+h/2-12,24,gold)
    else
        local role = v.role=="Main" and "Navigator" or "Main"
        if record.detail then role = role.." - "..record.detail end
        local nameH = ui.label(w,"selected",record.name,88,y+14,322,white,"caption")
        local roleH = ui.label(w,"selectedRole",role,88,y+16+nameH,322,muted,"GameFontNormalSmall")
        h = math.max(72,nameH+roleH+30)
        portrait(w,"selectedPortrait",unit,40,y+(h-36)/2,36)
    end
    ui.line(w,"pairFill",24,y,404,h,rail,-2)
    border(w,"pair",24,y,404,h,steel)
    return y+h+16
end

-- Interpolate over the first second of each urgency band. Derive every
-- frame from the protocol clock so delayed frames never extend an offer.
local function urgency(left)
    local from,to,t
    if left>10 then return unpack(teal) end
    if left>5 then from,to,t = teal,gold,10-left
    else from,to,t = gold,red,5-left end
    if t>=1 then return unpack(to) end
    t = t*t*(3-2*t)
    return from[1]+(to[1]-from[1])*t,from[2]+(to[2]-from[2])*t,from[3]+(to[3]-from[3])*t
end

local function stopCountdown(w)
    if w.deadline then
        w.frame:SetScript("OnUpdate",nil)
        w.deadline = nil
    end
end

local function countdown(w,p,y)
    ui.line(w,"track",24,y,404,4,lineColor,-1)
    ui.line(w,"time",24,y,404,4,teal)
    icon(w,"clock",7,24,y+26,16,teal)
    ui.label(w,"seconds",p.seconds.."s left",46,y+25,104,teal,"GameFontNormalSmall")
    if not w.animate then
        w.animate = function()
            local now = GetTime()
            if issecretvalue and issecretvalue(now) or type(now)~="number" or not (now>=0) then return end
            local left = math.max(0,math.min(30,w.deadline-now))
            local bar,label = w.lines.time,w.labels.seconds
            if left>0 then bar:SetWidth(404*left/30) else bar:Hide() end
            local seconds = math.ceil(left)
            if seconds~=w.shownSeconds then
                label:SetText(seconds.."s left")
                w.shownSeconds = seconds
            end
            local r,g,b = urgency(left)
            if r~=w.lastRed or g~=w.lastGreen or b~=w.lastBlue then
                bar:SetColorTexture(r,g,b)
                label:SetTextColor(r,g,b)
                w.lines.clock:SetVertexColor(r,g,b)
                w.lastRed,w.lastGreen,w.lastBlue = r,g,b
            end
            -- Only the controller expires the request or changes consent.
            if left==0 then stopCountdown(w) end
        end
    end
    w.shownSeconds,w.lastRed = p.seconds,nil
    if not w.deadline then w.frame:SetScript("OnUpdate",w.animate) end
    w.deadline = p.deadline
    w.animate()
end

function skin.popup(w,v,parent,close,notice)
    local p,c = v.prompt,v.controls
    if not p then stopCountdown(w) end
    local remove = v.manage and v.manage.confirm
    if not notice or p then stopBanner(w) end
    if not (p or remove or notice) then return ui.finish(w,0,false) end
    w.ownerScale = parent and parent:GetScale() or nil
    w.stroke = stroke(windowScale(w))
    w.frame:ClearAllPoints()
    w.frame:SetPoint("CENTER",parent or UIParent,"CENTER",0,0)
    ui.line(w,"accent",1,1,450,2,remove and red or gold)
    portrait(w,"logo",nil,24,21,42)
    ui.label(w,"brand","L E Y L I N E R",80,18,280,gold,"GameFontNormalSmall")
    local title = p and p.title or remove and "Remove registration?" or "Registration"
    local y = 52+ui.label(w,"operation",title,80,35,notice and 246 or 344,white,"GameFontNormalLarge")
    if p then
        y = pairing(w,v,p,y)
        if p.previous then
            y = ui.paragraph(w,"old","Previous   "..p.previous,y,muted)
            y = ui.paragraph(w,"new","Current   "..p.current,y,teal)
        end
        y = ui.paragraph(w,"body",p.text,y)
        countdown(w,p,y+6)
        y = y+24
        outline(w,"decline",c.decline,158,y,116)
        button(w,"approve",c.approve,286,y,142,32,pale,deepTeal,nil,primary)
        outline(w,"cancel",c.cancel,280,y,148,gold)
        y = y+42
    elseif remove then
        y = pairing(w,v,v.manage,y)
        y = ui.paragraph(w,"confirm",remove,y)
        outline(w,"back",c.back,186,y+6,114)
        outline(w,"confirmRemove",c.confirmRemove,314,y+6,114,red)
        y = y+48
    else
        outline(w,"close",close,340,16,88)
    end
    if p then y = ui.notices(w,v,y)
    elseif notice then y = banner(w,v,y,404,false) end
    ui.finish(w,y+14,true)
end

return skin
