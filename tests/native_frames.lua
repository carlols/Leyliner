-- Shared Lua 5.1 frame mock. The scenario supplies its permitted events.
local bridgeEvents, _, _, host = ...
local objects, now = {}, 0
local methods = {}
local function make(kind,parent)
    local f = setmetatable({kind=kind,parent=parent,shown=true,scripts={}}, {__index=methods})
    objects[#objects+1] = f
    return f
end
UIParent = make("Frame")
UIParent.width, UIParent.height = 1200,800
UISpecialFrames = {}
-- Standalone runs use a sentinel. Combined runs keep the actual login handler.
if not SlashCmdList then
    SlashCmdList = {FLOWNAVIGATOR=function() error("production command") end}
    SLASH_FLOWNAVIGATOR1 = "/fnav"
end
local commands = SlashCmdList
local oldCommand = assert(commands.FLOWNAVIGATOR)
assert(SLASH_FLOWNAVIGATOR1=="/fnav")
function GetTime() return now end
function CreateFrame(kind,name,parent,template)
    assert((kind == "Frame" or kind == "Button" or kind == "Slider" or kind=="EditBox" or kind=="ScrollFrame") and not template)
    local f = make(kind,parent)
    if name then
        local expected = host or (bridgeEvents and "FlowNavBridge" or "FlowNavPreview")
        assert(name == expected.."Escape" and not rawget(_G,name))
        _G[name] = f
    end
    return f
end
function methods:CreateTexture(_,layer,_,sublevel)
    local texture = make(layer,self)
    texture.sublevel = sublevel or 0
    return texture
end
function methods:CreateFontString() return make("text",self) end
function methods:SetScript(event,fn)
    assert(event ~= "OnKeyDown" and event ~= "OnKeyUp")
    self.scripts[event] = fn
end
function methods:HookScript(event,fn)
    local prior=self.scripts[event]
    self:SetScript(event,function(...)
        if prior then prior(...) end
        fn(...)
    end)
end
function methods:RegisterEvent(event)
    assert(event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" or (bridgeEvents and bridgeEvents[event]))
    self.events = self.events or {}
    self.events[event] = true
end
function methods:fire(event,...)
    if self.scripts[event] then self.scripts[event](self,...) end
end
function methods:SetPoint(point,parent,relative,x,y)
    self.anchor,self.relative,self.relativePoint=point,parent,relative
    self.x,self.y=x,-y
end
function methods:SetSize(w,h) assert(w>0 and h>0) self.width,self.height=w,h end
function methods:SetWidth(w) self.width=w end
function methods:SetHeight(h) self.height=h end
function methods:SetAlpha(a) assert(a>=0 and a<=1) self.alpha=a end
function methods:SetScale(scale) self.scale=scale end
function methods:GetScale() return self.scale or 1 end
function methods:GetEffectiveScale()
    return self:GetScale()*(self.parent and self.parent:GetEffectiveScale() or 1)
end
function methods:GetCenter()
    assert(self.anchor=="CENTER" and self.relative==UIParent)
    return UIParent.width/(2*self:GetScale())+self.x,UIParent.height/(2*self:GetScale())-self.y
end
function methods:SetOrientation(value)
    assert(value=="HORIZONTAL" or value=="VERTICAL")
    self.orientation=value
end
function methods:SetScrollChild(child)
    assert(self.kind=="ScrollFrame" and child.parent==self)
    self.child=child
end
function methods:UpdateScrollChildRect()
    self.range=math.max(0,self.child.height-self.height)
end
function methods:SetVerticalScroll(value)
    assert(value>=0 and value<=self.range)
    self.scroll=value
end
function methods:SetMinMaxValues(low,high) self.low,self.high=low,high end
function methods:SetValueStep(step) self.step=step end
function methods:SetObeyStepOnDrag(value) assert(value) end
function methods:SetThumbTexture(texture) self.thumb=texture end
function methods:SetValue(value)
    assert(value>=self.low and value<=self.high)
    self.value=value
    self:fire("OnValueChanged",value)
end
function methods:GetValue() return self.value end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:Show() self.shown=true end
function methods:Hide()
    if self.shown then self.shown=false self:fire("OnHide") end
end
function methods:IsShown() return self.shown end
function methods:visible() return self.shown and (not self.parent or self.parent:visible()) end
function methods:SetText(text)
    self.text=text
    if self.kind=="EditBox" then self:fire("OnTextChanged",false) end
end
function methods:GetText() return self.text end
function methods:SetAutoFocus(auto) self.auto=auto end
function methods:SetMaxLetters(limit) self.maxLetters=limit end
function methods:ClearFocus() self.focused=false end
function methods:SetFocus()
    assert(self.kind=="EditBox" and self:visible())
    for _,obj in ipairs(objects) do
        if obj.kind=="EditBox" then obj.focused=obj==self end
    end
end
function methods:SetFont() return true end
function methods:SetFontObject(style) self.fallback=style end
function methods:SetRotation(angle) self.angle=angle end
function methods:SetColorTexture(...) self.color={...} end
function methods:SetTextColor(...) self.color={...} end
function methods:SetJustifyV(value) self.justifyV=value end
local wrappedName
function methods:GetStringWidth() return #self.text*8 end
function methods:GetStringHeight()
    if self.text == wrappedName then return 48 end
    local lines = 0
    for part in (self.text.."\n"):gmatch("(.-)\n") do
        lines = lines+math.max(1,math.ceil(#part*8/self.width))
    end
    return 16*lines
end
function methods:EnableMouse(enabled) self.mouse=enabled end
function methods:SetNonSpaceWrap(wrap) self.wrap=wrap end
function methods:StartMoving() self.moving=true end
function methods:StopMovingOrSizing() self.moving=false end
function methods:SetUserPlaced(placed) assert(not placed) end
function methods:RegisterForClicks(click) assert(click=="LeftButtonUp") end
function methods:RegisterForDrag(key) assert(key=="LeftButton") end
function methods:SetFrameStrata(strata) self.strata=strata end
for _,method in ipairs({"ClearAllPoints","SetClampedToScreen",
    "SetMovable","EnableMouseWheel","SetJustifyH","SetWordWrap"}) do
    methods[method] = function() end
end

local function find(fragment)
    for _,obj in ipairs(objects) do
        if obj:visible() and obj.text and obj.text:find(fragment,1,true) then return obj end
    end
end
local function seen(fragment) return assert(find(fragment),"missing visible text: "..fragment) end
local function button(text)
    for _,obj in ipairs(objects) do
        if obj:visible() and obj.caption then
            local label = obj.setting and (obj.setting..": "..obj.caption.text) or obj.caption.text
            if label==text then return obj end
        end
    end
    error("missing visible button: "..text)
end
local function release(b)
    b:fire("OnMouseUp","LeftButton")
    b:fire("OnClick","LeftButton")
end
local function click(text)
    local b = button(text)
    b:fire("OnMouseDown","LeftButton")
    release(b)
end
local function advance(dt)
    now = now+dt
    for _,f in ipairs(objects) do
        if f:visible() then f:fire("OnUpdate",dt) end
    end
end
local function resize(event,width,height)
    UIParent.width,UIParent.height = width,height
    local listeners = 0
    for _,obj in ipairs(objects) do
        if obj.events and obj.events[event] then
            listeners = listeners+1
            obj:fire("OnEvent",event)
        end
    end
    assert(listeners==1)
end
