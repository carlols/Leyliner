-- A single transient, mouse-transparent marker. No map input hooks,
-- waypoint, saved pin, picker state or navigation request.
local safeMain,getSkin,diamond=...
local _,_,projectWorld=newWalkGeometry()
local focus={}
local target,marker,label,openedMap

function focus.stop()
    target,openedMap=nil,nil
    if marker then marker:Hide() label:SetText("") end
    getSkin().behindMap(false)
end

local function stitched()
    return OpenMapAPI and OpenMapAPI.major==1 and OpenMapAPI.IsStitched() and OpenMapAPI
end

local function draw(t)
    local map=t.map
    local scroll,canvas=map.ScrollContainer,map:GetCanvas()
    local api=stitched()
    if api~=t.api then return focus.stop() end
    local id=map:GetMapID()
    local x,y=t.point.x,t.point.y
    if api then
        -- OpenMap can switch host zones during its glide.
        x,y=api.MapFromWorld(id,t.u,t.v)
    elseif id~=t.point.map then return focus.stop() end
    if not marker or marker:GetParent()~=scroll then
        marker=CreateFrame("Frame",nil,scroll)
        marker:EnableMouse(false)
        marker:SetSize(22,22)
        diamond(marker,20)
        label=marker:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        getSkin().font(label,"name",true)
        label:SetPoint("BOTTOM",marker,"TOP",0,5)
        label:SetWidth(210)
    end
    if not x or not y or not canvas or not canvas:GetLeft() or not scroll:GetLeft() then return marker:Hide() end
    local scale=canvas:GetEffectiveScale()/scroll:GetEffectiveScale()
    local left=(canvas:GetLeft()+x*canvas:GetWidth())*scale-scroll:GetLeft()
    local down=scroll:GetTop()-(canvas:GetTop()-y*canvas:GetHeight())*scale
    if left<0 or down<0 or left>scroll:GetWidth() or down>scroll:GetHeight() then return marker:Hide() end
    local level=math.max(scroll:GetFrameLevel()+80,api and api.ArtTopLevel and api.ArtTopLevel() or 0)+1
    if t.left==left and t.down==down and t.level==level and marker:IsShown() then return end
    t.left,t.down,t.level=left,down,level
    marker:SetFrameLevel(level)
    marker:ClearAllPoints()
    marker:SetPoint("CENTER",scroll,"TOPLEFT",left,-down)
    label:SetText(t.name)
    marker:Show()
end

local function focusView(t)
    local map,p,api=t.map,t.point,stitched()
    t.api=api
    if api then
        t.u,t.v=api.WorldFromMap(p.map,p.x,p.y)
        if not t.u or not t.v or not api.ShowWorld(t.u,t.v,12) then return end
    else
        if map:GetMapID()~=p.map then map:SetMapID(p.map) end
        if map:GetMapID()~=p.map then return end
        if map.PanAndZoomTo then pcall(map.PanAndZoomTo,map,p.x,p.y) end
    end
    draw(t)
    return target==t
end

local function show(p,name,saved)
    local main=safeMain(true)
    if not main or saved and not Directory.isCollecting() then return end
    if not p.map then p=projectWorld({c=p.continent,x=p.x,y=p.y}) end
    if not p or not (p.x>=0 and p.x<=1 and p.y>=0 and p.y<=1)
        or (p.x==0 and p.y==0) or C_Map.GetMapInfo(p.map).mapID~=p.map then return end
    local opening=not WorldMapFrame or not WorldMapFrame:IsShown()
    if opening then
        securecallfunction(C_Map.OpenWorldMap,p.map)
    end
    local map=WorldMapFrame
    if not map or not map:IsShown() or not map.ScrollContainer then return end
    local t={main=main,map=map,point=p,name=name,saved=saved,expires=GetTime()+10}
    target,openedMap=t,map
    getSkin().behindMap(true)
    if map.Raise then pcall(map.Raise,map) end
    -- Opening can reset the canvas after ShowWorld starts its glide.
    -- Allow a full frame for layout, then issue one request for the
    -- current target. Already-open maps respond immediately.
    if opening and OpenMapAPI and OpenMapAPI.major==1 then
        t.pending=2
        return true
    end
    return focusView(t)
end

function focus.show(...)
    focus.stop()
    local ok,shown=pcall(show,...)
    if ok and shown then return true end
    focus.stop()
end

function focus.tick()
    local t=target
    if not openedMap then return end
    if not openedMap:IsShown() or openedMap~=WorldMapFrame then return focus.stop() end
    if not t then return end
    if safeMain(true)~=t.main or t.saved and not Directory.isCollecting() then
        focus.stop()
    elseif GetTime()>=t.expires then
        -- Leave the map in front until closed, but release all position data.
        target=nil
        if marker then marker:Hide() label:SetText("") end
    elseif t.pending then
        t.pending=t.pending-1
        if t.pending==0 then
            t.pending=nil
            local ok,shown=pcall(focusView,t)
            if not ok or not shown then focus.stop() end
        end
    elseif not pcall(draw,t) then focus.stop() end
end
return focus
