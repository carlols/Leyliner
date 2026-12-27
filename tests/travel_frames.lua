local create,register,registered,send = CreateFrame,C_ChatInfo.RegisterAddonMessagePrefix,
    C_ChatInfo.IsAddonMessagePrefixRegistered,C_ChatInfo.SendAddonMessage
local prefixes = {}
packets,leaves,sounds,violations = {},0,0,0
readyMessages,countReads,cooldownReads = 0,0,0
function checkBannerIcon(f,cell)
    for _,o in ipairs(f.objects) do
        if o:visible() and type(o.texture)=="string" and o.texture:find("FeedbackIcons") then
            assert(o.coords[1]==cell/4 and o.coords[2]==(cell+1)/4)
            return
        end
    end
    error("missing feedback glyph")
end

local chat = print
function print(line)
    if line:find(" is ready for Liminal Passage ",1,true) then
        assert(line:match("^Leyliner  "))
        readyMessages=readyMessages+1
    end
    chat(line)
end
near,visible,location = true,true,"Booty Bay"
local originalGUID=UnitGUID
function UnitGUID(unit)
    if unit=="party1" and replacement then return replacement end
    return originalGUID(unit)
end
function GetSubZoneText() return location end
function GetZoneText() return "Stranglethorn Vale" end
function IsInGroup() return GetNumGroupMembers()>0 end
function UnitIsVisible() return visible end
function CheckInteractDistance() return near end
function PlaySound(kit,channel)
    if soundError then error("sound unavailable") end
    if kit==unavailableKit then return false end
    sounds,lastKit,lastChannel=sounds+1,kit,channel
    return true
end
bagCount,coolStart,coolDuration,coolEnabled=12,0,0,true
C_Item={
    GetItemIconByID=function(item)
        iconItem=item
        if iconError then error("icon unavailable") end
        return iconID
    end,
    GetItemSpell=function() return "Liminal Passage",333 end,
    GetItemCount=function(item,bank,uses,reagents,account)
        countReads=countReads+1
        if item~=213548 or bank~=false or uses~=false or reagents~=false or account~=false then
            error("wrong inventory scope")
        end
        return bagCount
    end,
    GetItemCooldown=function(item)
        cooldownReads=cooldownReads+1
        assert(item==213548)
        return coolStart,coolDuration,coolEnabled
    end,
}
EventRegistry={RegisterCallback=function(_,key,fn) EventRegistry[key]=fn end}
GameTooltip={SetOwner=function(self,b,anchor) self.owner,self.anchor=b,anchor end,SetText=function(self,text) tooltip=text self.lines={text} end,
    IsOwned=function(self,b) return self.owner==b end,Hide=function(self) self.owner=nil end,
    ClearAllPoints=function(self) self.point=nil end,
    SetPoint=function(self,...) self.point={...} end,
    AddLine=function(self,line) tooltip=line table.insert(self.lines,line) end,Show=function() end}
function IsShiftKeyDown() return shiftHeld == true end
C_PartyInfo={LeaveParty=function() leaves=leaves+1 end}
function C_ChatInfo.RegisterAddonMessagePrefix(p)
    if p=="FlowNavT1" then prefixes[p]=true return 0 end
    return register(p)
end
function C_ChatInfo.IsAddonMessagePrefixRegistered(p) return prefixes[p] or registered(p) end
function C_ChatInfo.SendAddonMessage(p,body,channel,...)
    if p~="FlowNavT1" then return send(p,body,channel,...) end
    assert(prefixes[p] and channel=="PARTY" and #body<=220)
    table.insert(packets,body)
    return 0
end
function popTravel() return table.remove(packets,1) end
Minimap=create("Frame",nil,UIParent)
Minimap:SetSize(150,150)
function Minimap:GetCenter() return 100,100 end
function Minimap:GetEffectiveScale() return 1 end
function GetCursorPosition() return 100,200 end
function GetLocale() return testLocale or "enUS" end
function SetPortraitTexture(t,unit)
    if unit=="player" then
        playerPortrait=t
        t:SetTexture("self")
        return
    end
    assert(unit=="party1")
    portrait=t
    if portraitError then error("portrait unavailable") end
    if not portraitEmpty then t:SetTexture("live") end
end
function CreateFrame(kind,name,parent,template)
    if template then assert(template=="SecureActionButtonTemplate") end
    local f
    if name=="LeylinerMinimapButton" then
        assert(not _G[name] and parent==Minimap and not template)
        f=create(kind,nil,parent)
        _G[name]=f
    elseif template and name then
        assert(name=="FlowNavTravelCast" and not _G[name])
        f=create(kind,nil,parent)
        _G[name]=f
    else f=create(kind,name,parent) end
    function f:GetParent() return self.parent end
    function f:GetFrameLevel() return self.level or 1 end
    function f:SetFrameLevel(level) self.level=level end
    local enable=f.EnableMouse
    function f:EnableMouse(value)
        self.mouseEnabled=value
        enable(self,value)
    end
    if template then
        if name then secure=f else logoutButton=f end
    elseif kind=="Button" and secure and parent==secure.parent then
        if not modeButton then modeButton=f
        elseif not navButton then navButton=f
        else inviteButton=f end
    end
    f.IsVisible=f.visible
    if not noMasks then
        function f:CreateMaskTexture()
            local mask={}
            function mask:SetTexture(path)
                if maskError then error("mask unavailable") end
                if not missingMask then self.path=path end
            end
            function mask:GetTexture() return self.path end
            function mask:SetAllPoints(icon) self.target=icon end
            return mask
        end
    end
    local font=f.CreateFontString
    function f:CreateFontString(...)
        local label=font(self,...)
        function label:SetFont(file,size) self.font,self.fontSize=file,size return not fontError end
        function label:SetFontObject(style) self.fallback=style end
        function label:GetText() return self.text end
        function label:GetStringWidth() return #self.text*8 end
        if self==secure then stockLabel=label end
        return label
    end
    local tex=f.CreateTexture
    function f:CreateTexture(...)
        local t=tex(self,...)
        if self==secure and stockLabel then stockIcon=t end
        function t:SetAllPoints() end
        function t:SetTexture(id) self.texture=id end
        function t:SetBlendMode(mode) self.blend=mode end
        function t:GetTexture() return self.texture end
        function t:SetTexCoord(...) self.coords={...} end
        function t:SetVertexColor(...) self.tint={...} end
        function t:AddMaskTexture(mask)
            assert(mask.target==self and mask.path:find("TempPortraitAlphaMask"))
            f.roundRune=self
        end
        return t
    end
    if template then
        function f:RegisterForClicks(a,b) assert(a=="LeftButtonDown" and b=="LeftButtonUp") end
        function f:SetAttribute(key,val)
            if InCombatLockdown() then violations=violations+1 end
            self[key]=val
        end
    end
    return f
end
-- Examine the prepared attributes only. Never run macro text.
local function inspect(b)
    b:fire("PreClick","LeftButton")
    local text=b.macrotext1
    b:fire("PostClick","LeftButton")
    assert(not b.macrotext1)
    return text
end
function boundTravel() return inspect(FlowNavTravelCast) end
function prepared()
    if secure and secure:visible() then return inspect(secure) end
    if logoutButton and logoutButton:visible() then return inspect(logoutButton) end
end
