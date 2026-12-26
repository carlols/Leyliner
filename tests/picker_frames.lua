-- Simulate both a stock zone and a stitched cursor over a neighbouring zone.
local f,shared=...
Enum={UIMapType={Zone=3}}
local map=CreateFrame("Frame",nil,UIParent)
WorldMapFrame=map
local scroll=CreateFrame("Frame",nil,map)
map.ScrollContainer=scroll
scroll:SetSize(800,500)
function scroll:GetLeft() return 20 end
function scroll:GetTop() return 600 end
function scroll:IsMouseOver() return true end
function map:GetMapID() return 2548 end
function map:GetCanvas() return scroll end
function map:GetNormalizedCursorPosition() return .31,.48 end
function GetCursorPosition() return 260,330 end
function HideUIPanel(frame) assert(frame==map) map:Hide() end
function securecallfunction(fn,...) return fn(...) end
C_Map={
    OpenWorldMap=function() map:Show() end,
    GetMapInfo=function(id)
        if id==2548 or id==2482 then
            return {mapID=id,mapType=3,name=id==2548 and "Riverglades" or "Mount Hyjal"}
        end
    end,
    GetBestMapForUnit=function() return 2548 end,
    GetPlayerMapPosition=function() return {GetXY=function() return .7,.4 end} end
}
local shortcut,stackCalls
local lib={IsForever=shared,SetPoints=function() stackCalls=true end}
function lib:Add(_,kind)
    assert(shared and kind=="Button")
    shortcut=CreateFrame(kind,nil,map)
    return shortcut
end
LibStub=setmetatable({},{__call=function(_,name) if name=="Krowi_WorldMapButtons-1.4" then return lib end end})
local function hit(label)
    for _,obj in ipairs(f.objects) do
        if obj:visible() and obj.text==label and obj.parent.kind=="Button" and obj.parent.parent.parent==map then
            return obj.parent:fire("OnClick","LeftButton")
        end
    end
    error("missing picker action "..label)
end
local function input(len,value)
    for _,obj in ipairs(f.objects) do
        if obj:visible() and obj.kind=="EditBox" and obj.maxLetters==len then
            if value then obj.text=value obj:fire("OnTextChanged",true) end
            return obj.text
        end
    end
    error("No input "..len)
end
missingMask=not shared
f.advance(.25)
missingMask=nil
if not shared then
    for _,obj in ipairs(f.objects) do
        if obj.parent==map and obj.kind=="Button" then shortcut=obj end
    end
end
assert(shortcut and shortcut:visible())
assert(shortcut.width==32 and shortcut.height==32)
local art,glow={},nil
local idleLevel=shortcut:GetFrameLevel()
for _,obj in ipairs(f.objects) do
    if obj.parent==shortcut and obj.texture then art[obj.kind]=obj end
    if obj.parent==shortcut and obj.kind=="OVERLAY" and obj.tint then glow=obj end
end
assert(glow and not glow:visible())
assert(art.OVERLAY.texture:find("MiniMap%-TrackingBorder") and art.OVERLAY.width==54)
assert(art.OVERLAY.anchor=="TOPLEFT" and art.OVERLAY.x==0 and art.OVERLAY.y==0)
assert(art.HIGHLIGHT.blend=="ADD" and art.HIGHLIGHT.width==32)
assert(art.ARTWORK.width==22 and art.ARTWORK.x==6 and art.ARTWORK.y==5)
assert(art.ARTWORK.texture:find(shared and "StarOrbitMinimap" or "StarOrbitEmblem"))
local tip=GameTooltip
function tip:SetPoint(a,b,c) self.below=a=="TOPRIGHT" and b==shortcut and c=="BOTTOMRIGHT" end
function tip:AddDoubleLine(left,right) self.left,self.right=left,right end
shortcut:fire("OnEnter")
assert(tip:IsOwned(shortcut) and tip.below and tip.left=="Left Click" and tip.right=="Pick a location")
shortcut:fire("OnLeave")
assert(not tip.owner)
tip:SetOwner(map,"ANCHOR_LEFT")
shortcut:fire("OnLeave")
assert(tip:IsOwned(map))
shortcut:fire("OnEnter")
shortcut:fire("OnClick","LeftButton")
assert(not tip.owner)
assert(f.has("Click a location") and not f.has("Use location"))
assert(not f.has("Quick save") and not f.has("Destinations"))
assert(not shared or shortcut.Refresh)
local surface
for _,obj in ipairs(f.objects) do
    if obj.kind=="Button" and obj.parent==map and obj.mouseEnabled then surface=obj end
end
assert(surface and surface:visible())
assert(shortcut:visible() and glow:visible() and shortcut:GetFrameLevel()>surface:GetFrameLevel())
shortcut:fire("OnEnter")
assert(tip:IsOwned(shortcut) and tip.right=="Cancel picking")
shortcut:fire("OnClick","LeftButton")
assert(not tip.owner and not surface:visible() and not glow:visible() and shortcut:visible())
assert(shortcut:GetFrameLevel()==idleLevel and not stackCalls and not FlowNavTravelPlaces)
shortcut:fire("OnEnter")
assert(tip.right=="Pick a location")
shortcut:fire("OnClick","LeftButton")
local function pick() surface:fire("OnClick","LeftButton") end
pick()
assert(f.has("Riverglades · 31.00, 48.00"))
hit("Pan")
assert(shortcut:visible() and glow:visible())
assert(not surface:visible() and not f.has("Use location"))
local bar
for _,obj in ipairs(f.objects) do
    if obj:visible() and obj.text=="Pick" then bar=obj.parent.parent end
end
assert(bar and bar.relative==scroll and bar.anchor=="BOTTOM" and bar.relativePoint=="BOTTOM")
assert(bar.x==0 and bar.y==-48)
hit("Pick")
pick()
hit("Use location")
assert(not glow:IsShown() and shortcut:GetFrameLevel()==idleLevel)
assert(not map:IsShown() and f.has("Quick save") and not FlowNavTravelPlaces)
input(54,"Market")
f.click("+  Map icon and note")
input(120,"Keep this draft")
local panel=f.seen("Leyliner").parent
f.click("Pick on map")
assert(surface:visible() and map:IsShown())
assert(panel:visible() and panel.strata=="LOW" and input(54)=="Market")
local shield
for _,obj in ipairs(f.objects) do
    if obj.parent==panel and obj.mouseEnabled and obj.scripts.OnMouseWheel and obj:visible()
        and obj:GetFrameLevel()>panel:GetFrameLevel()+10 then shield=obj end
end
assert(shield)
map:Hide()
f.advance(.1)
assert(not shield:visible() and panel.strata=="DIALOG")
assert(not surface:IsShown() and input(54)=="Market" and input(120)=="Keep this draft")
f.click("Pick on map")
local zoom=1
OpenMapAPI={
    major=1,version=7,IsStitched=function() return true end,
    GetView=function() return .55,.45,zoom end,
    CursorPosition=function() return .9,.1 end,
    MapAt=function(u,v) assert(u==.9 and v==.1) return 2482 end,
    MapFromWorld=function(id,u,v) assert(id==2482 and u==.9 and v==.1) return .22,.33 end
}
pick()
assert(f.has("Mount Hyjal · 22.00, 33.00"))
zoom=2
f.advance(.1)
assert(not f.has("Use location"))
local convert=OpenMapAPI.MapFromWorld
for _,bad in ipairs({function() error("unavailable") end,function() return 1.01,0 end,function() return 0,0 end}) do
    OpenMapAPI.MapFromWorld=bad
    pick()
    assert(not f.has("Use location"))
end
OpenMapAPI.MapFromWorld=convert
pick()
hit("Use location")
assert(input(54)=="Market" and input(120)=="Keep this draft" and not FlowNavTravelPlaces)
f.click("Save destination")
local row=FlowNavTravelPlaces.rows[1]
assert(row.map==2482 and row.x==.22 and row.y==.33 and row.note=="Keep this draft")
f.click("Edit destination")
input(54,"Unsaved")
f.click("Pick on map")
OpenMapAPI=nil
pick()
shortcut:fire("OnClick","LeftButton")
assert(not map:IsShown() and input(54)=="Unsaved")
f.click("Pick on map")
pick()
hit("Cancel")
assert(not shield:visible() and panel.strata=="DIALOG")
assert(not map:IsShown() and input(54)=="Unsaved" and input(48)=="22.0000, 33.0000")
map:Hide()
f.click("Pick on map")
pick()
hit("Use location")
f.click("Coordinates")
assert(input(48)=="31.0000, 48.0000")
f.click("Save changes")
assert(FlowNavTravelPlaces.rows[1].map==2548 and FlowNavTravelPlaces.nextID==2)
f.click("Settings")
f.click("Map")
f.click("Map picker button: On")
map:Show()
f.advance(.3)
assert(not shortcut:visible() and not surface:visible())
map:Hide()
f.click("Destinations")
f.click("Quick save")
input(54,"Temporary")
local opener=securecallfunction
securecallfunction=nil
f.click("Pick on map")
assert(f.has("Open the world map") and input(54)=="Temporary" and not surface:visible())
securecallfunction=opener
f.click("Pick on map")
assert(not shortcut:visible())
pick()
assert(f.has("Use location"))
f.fight(true)
f.advance(.25)
assert(not surface:IsShown() and not f.has("Use location"))
f.fight(false)
map:Hide()
assert(FlowNavTravelPlaces.nextID==2)
assert(not FlowNavTravelPreferences.mapButton)
assert(not scroll.scripts.OnMouseDown and not scroll.scripts.OnMouseUp)
