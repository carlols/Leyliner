-- Real UI clicks from the straight-line starting points list, with fake maps.
local map=CreateFrame("Frame",nil,UIParent)
local scroll=CreateFrame("Frame",nil,map)
WorldMapFrame,map.ScrollContainer=map,scroll
scroll:SetSize(800,500)
function scroll:GetLeft() return 20 end
function scroll:GetTop() return 600 end
local id,opened,pan,glide=nil,0
function map:GetMapID() return id end
function map:GetCanvas() return scroll end
function map:SetMapID(zone) id=zone end
function map:PanAndZoomTo(x,y) pan={x,y} end
function securecallfunction(fn,...) return fn(...) end
map:Hide()
function C_Map.OpenWorldMap(zone)
    opened=opened+1
    id=zone
    map:Show()
end
local function show(name) f.click("Show on map: "..name) end
local combat=InCombatLockdown
InCombatLockdown=function() return true end
show("Camp")
InCombatLockdown=combat
assert(opened==0)
show("Camp")
assert(opened==1 and id==2548 and pan and pan[1]==.65 and pan[2]==.84)
local marker
for _,o in ipairs(f.objects) do
    if o.parent==scroll and o.kind=="Frame" then marker=o end
end
assert(marker and marker:visible() and marker.mouseEnabled==false and marker.x==520 and marker.y==420)
show("Lyra")
assert(opened==1 and pan[1]==.788 and pan[2]==.54 and f.has("Straight-line distances only"))
show("Ironforge")
assert(id==1455 and pan[1]==.5 and pan[2]==.5)
id=2548
f.advance(.1)
assert(not marker:visible())
OpenMapAPI={major=1,IsStitched=function() return true end,
    WorldFromMap=function(zone,x,y) return x/2,y/2 end,
    ShowWorld=function(u,v,z) glide={u,v,z} return true end,
    MapFromWorld=function(host,u,v) return u*2,v*2 end}
show("Powderfuse Port")
assert(glide and math.abs(glide[1]-.394)<.00001 and marker:visible())
show("Camp")
assert(glide[1]==.325 and glide[2]==.42 and marker.x==520)
f.advance(10.1)
assert(not marker:visible() and map:IsShown())
show("Camp")
map:Hide()
f.advance(.1)
map:Show()
assert(not marker:visible())
OpenMapAPI.WorldFromMap=function() error("unsupported") end
show("Camp")
assert(not marker:visible() and opened==1)
map:Hide()
-- A first-frame layout reset must not swallow the glide. The stitched
-- view may become available only after the opening frame.
local ready,requests=false,0
OpenMapAPI.IsStitched=function() return ready end
OpenMapAPI.WorldFromMap=function(zone,x,y) return x/2,y/2 end
OpenMapAPI.ShowWorld=function(u,v,z)
    requests=requests+1
    glide={u,v,z}
    return true
end
show("Camp")
f.advance(.016)
assert(requests==0 and not marker:visible())
ready=true
f.advance(.016)
assert(requests==1 and glide[1]==.325 and glide[3]==12 and marker:visible())
f.advance(.5)
assert(requests==1)
map:Hide()
f.advance(.016)
show("Camp")
map:Hide()
f.advance(.016)
f.advance(.016)
assert(requests==1)
show("Camp")
show("Lyra")
assert(requests==2 and glide[1]==.394)
f.advance(.016)
f.advance(.016)
assert(requests==2 and glide[1]==.394)
map:Hide()
f.advance(.016)
WorldMapFrame,OpenMapAPI=nil,nil
