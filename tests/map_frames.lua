-- Minimal MapCanvas contract for loading the shipped upstream library in
-- Lua 5.1. No map data, code or preferences from a game installation.
local f=...
strmatch=string.match
WOW_PROJECT_ID,WOW_PROJECT_CAMELOT=16,16
Enum={UIMapType={Zone=3,Continent=2}}
function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
C_Map={}
function C_Map.GetMapInfo(id)
    if id==2548 then return {name="Riverglades",mapID=id,mapType=3,parentMapID=1415} end
    if id==1415 then return {name="East",mapID=id,mapType=2} end
end
function C_Map.GetMapChildrenInfo() return {} end
function C_Map.GetMapWorldSize() return 1000,1000 end
function C_Map.GetWorldPosFromMapPos() return 0,CreateVector2D(500,500) end
function IsLoggedIn() return false end
function GetCVar() return "0" end
function Minimap:GetZoom() return 0 end
function CreateFramePool() return {} end
function CreateFromMixins() return {} end
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
local create=CreateFrame
function CreateFrame()
    local noop=function() end
    return {SetScript=noop,RegisterEvent=noop,UnregisterAllEvents=noop}
end
local map={pinPools={},pins={},id=2548,shown=true,adds=0}
WorldMapFrame=map
function map:GetMapID() return self.id end
function map:IsShown() return self.shown end
function map:GetCanvas() return self end
function map:AddDataProvider(provider)
    self.provider=provider
    function provider:GetMap() return map end
end
function map:AcquirePin(template,icon,x,y)
    assert(template=="HereBeDragonsPinsTemplate" and not self.pins[icon])
    self.adds=self.adds+1
    self.pins[icon]={icon=icon}
    function icon:IsVisible() return self.shown and map.shown end
    function icon:GetCenter() return x*(map.zoom or 1000),y*1000 end
    function icon:SetMouseMotionEnabled(on) self.motion=on end
    function icon:SetMouseClickEnabled(on) assert(not on) end
    icon:Show()
end
function map:EnumeratePinsByTemplate()
    local key
    return function()
        key=next(self.pins,key)
        if key then return self.pins[key] end
    end
end
function map:RemovePin(pin)
    pin.icon:Hide()
    self.pins[pin.icon]=nil
end
function map:RemoveAllPinsByTemplate()
    for _,pin in pairs(self.pins) do self:RemovePin(pin) end
end
function map:count()
    local total,shown,lead=0,0
    for icon in pairs(self.pins) do
        total=total+1
        if icon.motion then shown=shown+1 lead=icon end
    end
    return total,shown,lead
end
function map:expect(n,s)
    f.advance(.8)
    local total,shown,lead=self:count()
    assert(n==total and s==shown,("expected %d / %d, got %d / %d"):format(n,s,total,shown))
    return lead
end
function map:loaded() CreateFrame=create end
