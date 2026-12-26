-- A temporary click surface, independent of Northstar, routing and waypoints.
-- Never hook the map's input scripts or bind a global shortcut.
local current,getSkin=...
local picker={}
local map,scroll,shortcut,stack,surface,bar,caption,accept,mark,mode
local selected,paused,main,openedHere
local makeShortcut,activeGlow,previousLevel
local violet={.83,.69,1}
local function safeMain(viewOnly)
    local skin=getSkin()
    local db,id=current()
    if not skin or not skin.safe() or not db or Database.identity(db,id)~="main" then return end
    local styles=Enum and Enum.InputDeviceInterfaceType
    if styles and styles.Gamepad and C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
        and C_InputInterfaceStyle.GetCurrentStyle()==styles.Gamepad then return end
    if viewOnly then return skin.focusAllowed() and id or nil end
    if skin.pickAllowed and skin.pickAllowed() then return id end
end

local function fill(f,r,g,b,a)
    local t=f:CreateTexture(nil,"BACKGROUND")
    t:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    t:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",0,0)
    t:SetColorTexture(r,g,b,a or 1)
    return t
end
local function text(f,s,x,width,color)
    local t=f:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    getSkin().font(t,"GameFontNormalSmall",true)
    t:SetWidth(width)
    t:SetPoint("LEFT",f,"LEFT",x,0)
    t:SetTextColor(unpack(color))
    t:SetText(s)
    return t
end
local function diamond(f,size)
    for i,c in ipairs({violet,{.11,.08,.2},violet}) do
        local t=f:CreateTexture(nil,"ARTWORK",nil,i)
        t:SetSize(size,size)
        t:SetPoint("CENTER",f,"CENTER",0,0)
        t:SetColorTexture(unpack(c))
        t:SetRotation(math.pi/4)
        size=size-5
    end
end
local focus=newMapFocus(safeMain,getSkin,diamond)
function picker.show(point,name,saved)
    if not picker.active then return focus.show(point,name,saved) end
end

local function showButton(on)
    if not shortcut or shortcut:IsShown()==on then return end
    if on then shortcut:Show() else shortcut:Hide() end
    if stack then pcall(stack.SetPoints) end
end
local function hideShortcutTip(b)
    if b and GameTooltip and GameTooltip:IsOwned(b) then GameTooltip:Hide() end
end
function picker.stop()
    focus.stop()
    picker.active,selected,main,paused,openedHere=nil,nil,nil,nil,nil
    if previousLevel then
        hideShortcutTip(shortcut)
        activeGlow:Hide()
        shortcut:SetFrameLevel(previousLevel)
        previousLevel=nil
    end
    if surface then surface:Hide() end
    if bar then bar:Hide() end
    if mark then mark:Hide() end
end
local function finish(point,cancel)
    local hide=point or cancel and openedHere
    picker.stop()
    if hide and map:IsShown() and HideUIPanel then pcall(HideUIPanel,map) end
    getSkin().pickChanged(point)
end

-- A screen-space preview is valid only for the view in which it was picked.
-- Keep the exact zone point for saving and invalidate on pan, zoom or resize.
local function view()
    local api=OpenMapAPI
    local u,v,z
    if api then
        if api.major~=1 or type(api.IsStitched)~="function" then return end
        if api.IsStitched() then
            u,v,z=api.GetView()
            if not u or not v or not z then return end
        end
    end
    local canvas=map:GetCanvas()
    local id=map:GetMapID()
    if not canvas or not id then return end
    local signature=table.concat({id,u or "-",v or "-",z or "-",canvas:GetLeft(),canvas:GetTop(),
        canvas:GetWidth(),canvas:GetHeight(),canvas:GetEffectiveScale(),scroll:GetLeft(),scroll:GetTop(),
        scroll:GetWidth(),scroll:GetHeight(),scroll:GetEffectiveScale()},":")
    return signature,u~=nil
end
local function read()
    local signature,stitched=view()
    if not signature or not scroll:IsMouseOver() then return end
    local cx,cy=GetCursorPosition()
    local scale=scroll:GetEffectiveScale()
    local dx,dy=cx/scale-scroll:GetLeft(),scroll:GetTop()-cy/scale
    if dx<0 or dy<0 or dx>scroll:GetWidth() or dy>scroll:GetHeight() then return end
    local id,x,y
    if stitched then
        local api=OpenMapAPI
        local u,v=api.CursorPosition()
        if not u or not v then return end
        id=api.MapAt(u,v)
        if not id then return end
        x,y=api.MapFromWorld(id,u,v)
    else
        -- Reject positions outside the host canvas before Blizzard clamps them.
        local canvas=map:GetCanvas()
        local s=canvas:GetEffectiveScale()
        local a,b=cx/s-canvas:GetLeft(),canvas:GetTop()-cy/s
        if a<0 or b<0 or a>canvas:GetWidth() or b>canvas:GetHeight() then return end
        id=map:GetMapID()
        x,y=map:GetNormalizedCursorPosition()
    end
    if not Personal.zonePoint(id,x,y) then return end
    return {id,x,y,view=signature,dx=dx,dy=dy}
end
local function reset(message)
    selected=nil
    mark:Hide()
    accept:Hide()
    caption:SetText(message or "Leyliner · Click a location")
end
local function valid()
    if not picker.active or not map:IsShown() or not main or main~=safeMain() then return false end
    if selected then
        local ok,signature=pcall(view)
        if not ok or signature~=selected.view then reset("View changed · Pick again") end
    end
    return true
end
local function pick()
    if not valid() or paused then return end
    local ok,p=pcall(read)
    if not ok or not p then return reset("Choose a spot on a zone map") end
    selected=p
    mark:ClearAllPoints()
    mark:SetPoint("CENTER",scroll,"TOPLEFT",p.dx,-p.dy)
    mark:Show()
    caption:SetText(("%s · %.2f, %.2f"):format(Directory.mapName(p[1]),p[2]*100,p[3]*100))
    accept:Show()
end
local function control(label,x,width,fn,primary)
    local b=CreateFrame("Button",nil,bar)
    b:SetSize(width,28)
    b:SetPoint("RIGHT",bar,"RIGHT",x,0)
    local bg=fill(b,.09,primary and .39 or .18,primary and .37 or .23)
    b.caption=text(b,label,0,width,{1,1,1})
    b:SetScript("OnEnter",function() bg:SetColorTexture(.13,.47,.46,1) end)
    b:SetScript("OnLeave",function() bg:SetColorTexture(.09,primary and .39 or .18,primary and .37 or .23,1) end)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick",function() if valid() then fn() end end)
    return b
end
local function controls()
    surface=CreateFrame("Button",nil,map)
    surface:Hide()
    surface:SetPoint("TOPLEFT",scroll,"TOPLEFT",0,0)
    surface:SetPoint("BOTTOMRIGHT",scroll,"BOTTOMRIGHT",0,0)
    surface:EnableMouse(true)
    surface:RegisterForClicks("LeftButtonUp")
    surface:SetScript("OnClick",pick)
    mark=CreateFrame("Frame",nil,surface)
    mark:SetSize(28,28)
    mark:EnableMouse(false)
    diamond(mark,18)
    bar=CreateFrame("Frame",nil,map)
    bar:Hide()
    bar:EnableMouse(true)
    -- Leave room for the coordinate strips and avoid the map's subzone title.
    bar:SetPoint("BOTTOM",scroll,"BOTTOM",0,48)
    fill(bar,.04,.09,.14)
    caption=text(bar,"",6,200,violet)
    mode=control("Pan",-74,64,function()
        paused=not paused
        if paused then surface:Hide() else surface:Show() end
        mode.caption:SetText(paused and "Pick" or "Pan")
        reset(paused and "Move the map, then choose Pick" or nil)
    end)
    control("Cancel",-6,64,function() finish(nil,true) end)
    accept=control("Use location",-142,98,function()
        if selected and not paused then finish(selected) end
    end,true)
end
local function begin()
    local id=safeMain()
    if not id or not Personal.writable() or picker.active then return false end
    focus.stop()
    local opening=not WorldMapFrame or not WorldMapFrame:IsShown()
    if opening then
        if not securecallfunction or not C_Map or not C_Map.OpenWorldMap then return false end
        securecallfunction(C_Map.OpenWorldMap,nil)
    end
    map=WorldMapFrame
    if not map or not map:IsShown() then return false end
    scroll=map.ScrollContainer
    if not scroll or scroll:GetWidth()<270 or scroll:GetHeight()<100 then return false end
    if not surface then controls() end
    local available=scroll:GetWidth()-12
    local width=math.max(420,math.min(520,available))
    bar:SetScale(math.min(1,available/width))
    bar:SetSize(width,44)
    caption:SetWidth(width-250)
    local level=math.max(map:GetFrameLevel(),scroll:GetFrameLevel())+80
    surface:SetFrameLevel(level)
    bar:SetFrameLevel(level+3)
    main,picker.active,paused,openedHere=id,true,false,opening
    mode.caption:SetText("Pan")
    reset()
    local prefs=getSkin().mapOptions()
    if prefs and prefs.mapButton then
        if not shortcut then makeShortcut(map) end
        showButton(true)
        hideShortcutTip(shortcut)
        -- Keep the shortcut clickable above the temporary picking surface.
        previousLevel=shortcut:GetFrameLevel()
        shortcut:SetFrameLevel(math.max(previousLevel,level+1))
        activeGlow:Show()
    else
        showButton(false)
    end
    surface:Show()
    bar:Show()
    getSkin().pickChanged()
    return true
end
function picker.begin()
    local ok,opened=pcall(begin)
    if not ok then picker.stop() end
    return ok and opened
end

local function shortcutArt()
    -- The stock 54-unit tracking border paints its ring in the top left.
    local function layer(kind,file,size,x,y)
        local t=shortcut:CreateTexture(nil,kind)
        t:SetSize(size,size)
        t:SetPoint("TOPLEFT",shortcut,"TOPLEFT",x,y)
        t:SetTexture(file)
        return t
    end
    layer("BACKGROUND","Interface\\Minimap\\UI-Minimap-Background",25,2,-4)
    local path=mediaRoot.."StarOrbit"
    local icon=layer("ARTWORK",path.."Emblem",22,6,-5)
    -- Only use the opaque minimap crop when its circular mask is available.
    if shortcut.CreateMaskTexture then
        pcall(function()
            local mask=shortcut:CreateMaskTexture()
            if mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask",
                "CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")==false or not mask:GetTexture() then return end
            mask:SetAllPoints(icon)
            icon:AddMaskTexture(mask)
            icon:SetTexture(path.."Minimap")
        end)
    end
    local glow="Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"
    activeGlow=layer("OVERLAY",glow,32,0,0)
    activeGlow:SetBlendMode("ADD")
    activeGlow:SetVertexColor(.15,1,.85,.75)
    activeGlow:Hide()
    layer("OVERLAY","Interface\\Minimap\\MiniMap-TrackingBorder",54,0,0)
    layer("HIGHLIGHT",glow,32,0,0):SetBlendMode("ADD")
end
makeShortcut=function(frame)
    -- Older Classic builds of Krowi reparent the world's tracking controls.
    -- Only join an already present Forever-aware stack. Never patch its rules.
    local lib=LibStub and LibStub("Krowi_WorldMapButtons-1.4",true)
    if lib and lib.IsForever and not lib.HasNoOverlay and lib.Add and lib.SetPoints then
        local ok,b=pcall(lib.Add,lib,nil,"Button")
        if ok and b then
            stack,shortcut=lib,b
            b.Refresh=function() end
        end
    end
    if not shortcut then
        shortcut=CreateFrame("Button",nil,frame)
        shortcut:SetPoint("LEFT",frame.ScrollContainer,"LEFT",6,0)
    end
    shortcut:SetSize(32,32)
    shortcut:SetFrameLevel(frame.ScrollContainer:GetFrameLevel()+40)
    shortcutArt()
    shortcut:SetScript("OnEnter",function(b)
        if not GameTooltip then return end
        GameTooltip:SetOwner(b,"ANCHOR_NONE")
        GameTooltip:SetPoint("TOPRIGHT",b,"BOTTOMRIGHT",0,0)
        GameTooltip:SetText("Leyliner",1,.82,0)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Left Click",picker.active and "Cancel picking" or "Pick a location",0,.8,1,1,1,1)
        GameTooltip:Show()
    end)
    shortcut:SetScript("OnLeave",hideShortcutTip)
    shortcut:HookScript("OnHide",hideShortcutTip)
    shortcut:RegisterForClicks("LeftButtonUp")
    shortcut:SetScript("OnClick",function()
        if picker.active then finish(nil,true) else picker.begin() end
    end)
end
local elapsed,revision,writable=0
local function tick(dt)
    focus.tick()
    if picker.active then
        if not valid() then finish() end
        return
    end
    if not WorldMapFrame or not WorldMapFrame.ScrollContainer or not WorldMapFrame:IsShown() then return end
    elapsed=elapsed-dt
    if elapsed>0 then return end
    elapsed=.2
    local prefs=getSkin().mapOptions()
    if revision~=Personal.revision then
        revision,writable=Personal.revision,Personal.writable()
    end
    local on=writable and prefs and prefs.mapButton and safeMain()
    if on and not shortcut then makeShortcut(WorldMapFrame) end
    showButton(not not on)
end
function picker.tick(dt)
    if not pcall(tick,dt) then
        if picker.active then picker.stop() pcall(getSkin().pickChanged) end
        pcall(showButton,false)
    end
end
return picker
