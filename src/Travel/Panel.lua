-- Native controls are created and changed only outside combat. Packet data
-- never enters the secure attributes. Recheck the live route on every click.
local current, allowed, toggle, report, scroll, font, auto = ...
BINDING_HEADER_LEYLINER = "Leyliner"
_G["BINDING_NAME_CLICK FlowNavTravelCast:LeftButton"] = "Liminal Passage to registered Navigator"
local macros = {
    travel="/stopmacro [combat][group:raid][@party2,exists][@party1,noexists]\n/target party1\n/use Scroll of Liminal Passage",
    logout="/stopmacro [combat][group]\n/logout",
}
local panel, root, action, logout, mode, navigator, stock = {}
local mainWidth, compactWidth = 238, 206
local rowHeight, modeHeight, gap = 54, 32, 4
local textLeft, stockInset, iconSize = 50, 10, 17
local art = mediaRoot
local visible, travelReady, editing, moving, dragging, stockIcon, iconLoaded
local turquoise, amber = {.31,.93,.79}, {1,.77,.39}
local red, grey, white = {1,.52,.52}, {.68,.75,.81}, {1,1,1}

local locked,scale,grip = true,1,nil
local invite, ticket, pressed, directPress

local function place(db)
    root:SetScale(scale)
    root:ClearAllPoints()
    if db.settings.x and db.settings.y then
        root:SetPoint("CENTER",UIParent,"BOTTOMLEFT",
            db.settings.x*UIParent:GetWidth()/scale,db.settings.y*UIParent:GetHeight()/scale)
    else
        root:SetPoint("TOP",UIParent,"TOP",0,-115/scale)
    end
end

local deferredStop
local function stopDrag()
    if not dragging then return end
    if InCombatLockdown() then deferredStop = true return end
    deferredStop = nil
    root:StopMovingOrSizing()
    root:SetUserPlaced(false)
    local db = current()
    if db and db == dragging then
        local x,y = root:GetCenter()
        if x and y then
            db.settings.x = math.max(0,math.min(1,x*scale/UIParent:GetWidth()))
            db.settings.y = math.max(0,math.min(1,y*scale/UIParent:GetHeight()))
            place(db)
        end
    end
    dragging = nil
end

local function button(template,anchor,height,name)
    local b = CreateFrame("Button",name,root,template)
    b:SetSize(compactWidth,height)
    b:SetPoint(anchor,root,anchor,0,0)
    local outline = b:CreateTexture(nil,"BACKGROUND")
    outline:SetAllPoints(b)
    outline:SetColorTexture(.26,.36,.43,.85)
    local bg = b:CreateTexture(nil,"BORDER")
    bg:SetPoint("TOPLEFT",b,"TOPLEFT",1,-1)
    bg:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",-1,1)
    bg:SetColorTexture(.046,.069,.10,.98)
    local edge = b:CreateTexture(nil,"ARTWORK")
    b.stripe = edge
    edge:SetPoint("TOPLEFT",b,"TOPLEFT",0,0)
    edge:SetPoint("TOPRIGHT",b,"TOPRIGHT",0,0)
    edge:SetHeight(2)
    edge:SetColorTexture(.31,.93,.79)
    local hover = b:CreateTexture(nil,"HIGHLIGHT")
    hover:SetAllPoints(b)
    hover:SetColorTexture(.45,.8,1,.13)
    return b
end

local function label(b,x,y,style)
    local text = b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    font(text,style or "GameFontNormal")
    text:SetPoint("LEFT",b,"LEFT",x,y)
    text:SetWidth(b:GetWidth()-5-x)
    text:SetWordWrap(false)
    text:SetJustifyH("LEFT")
    return text
end

local function maskRune(b,icon)
    local mask = b:CreateMaskTexture()
    if mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE") == false
        or not mask:GetTexture() then return end
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
end

local function row(b)
    local sky = b:CreateTexture(nil,"BORDER",nil,1)
    sky:SetPoint("TOPLEFT",b,"TOPLEFT",1,-2)
    sky:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",-1,1)
    sky:SetTexture(art.."ScenicHeader")
    -- Crop away the left sky, retaining the moon to the right of the labels.
    sky:SetTexCoord(.31,1,0,1)
    sky:SetVertexColor(.75,.85,1,.34)
    local icon = b:CreateTexture(nil,"ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Rune_01")
    icon:SetTexCoord(.08,.92,.08,.92)
    icon:SetSize(32,32)
    icon:SetPoint("LEFT",b,"LEFT",10,0)
    -- Older clients may lack mask support. Keep the cropped rune usable.
    if b.CreateMaskTexture and icon.AddMaskTexture then pcall(maskRune,b,icon) end
    b.title,b.detail = label(b,textLeft,10,"travelTitle"),label(b,textLeft,-9)
    return b
end

local function secureRow(kind,name)
    local b = row(button("SecureActionButtonTemplate","TOP",rowHeight,name))
    b:RegisterForClicks("LeftButtonDown","LeftButtonUp")
    b:SetAttribute("type1","macro")
    b:SetScript("PreClick",function(self)
        if InCombatLockdown() then return end
        self:SetAttribute("macrotext1",nil)
        -- A newly available scroll must wait for the visible status to catch up.
        -- Still recheck live eligibility in case the displayed state went stale.
        if kind == "travel" and not travelReady then return end
        if visible == kind and self:IsVisible() and not editing and not moving and allowed(kind) then
            self:SetAttribute("macrotext1",macros[kind])
        end
    end)
    b:SetScript("PostClick",function(self)
        if not InCombatLockdown() then self:SetAttribute("macrotext1",nil) end
    end)
    return b
end

local function clickMode()
    if not InCombatLockdown() and not editing and not moving then toggle() end
end

local function hideDestination(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function showDestination(self)
    local title = self.title
    if visible ~= "travel" or moving or editing or not title.IsTruncated or not title:IsTruncated() then
        hideDestination(self)
        return
    end
    GameTooltip:SetOwner(self,"ANCHOR_TOP")
    GameTooltip:SetText(title:GetText())
    GameTooltip:Show()
end

local function addPills(b)
    for i=1,2 do
        local pill = b:CreateTexture(nil,"OVERLAY")
        pill:SetSize(10,4)
        pill:SetPoint("RIGHT",b,"RIGHT",-11-(2-i)*13,0)
        b[i] = pill
    end
end

local function paintMode(b,once,color,text)
    b.detail:SetText(text)
    b.detail:SetTextColor(unpack(color))
    b.stripe:SetColorTexture(unpack(color))
    if b.star then b.star:SetVertexColor(unpack(color)) end
    for i=1,2 do
        b[i]:SetColorTexture(color[1],color[2],color[3],(i==1)==once and 1 or .18)
    end
end

-- The item texture may be unavailable while the client fills its cache.
-- Leave the number usable and retry on the next draw.
local function loadIcon()
    local id = C_Item.GetItemIconByID(scroll)
    if issecretvalue and issecretvalue(id) then return end
    if type(id) == "number" and id > 0 then
        stockIcon:SetTexture(id)
        iconLoaded = true
    end
end

local function inviteTip(b)
    if not ticket then hideDestination(b) return end
    GameTooltip:SetOwner(b,"ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("BOTTOM",root,"TOP",0,6)
    if ticket.request then
        GameTooltip:SetText("Ask "..ticket.name.." to invite you")
        GameTooltip:AddLine("Automatic grouping must be enabled on both accounts.")
        GameTooltip:AddLine("The stricter rest rule applies.")
        GameTooltip:AddLine("Shift-click for a direct invite. Accept on your Main.")
    else
        GameTooltip:SetText("Invite "..ticket.name.." to your party")
        GameTooltip:AddLine("Accept the invitation on your Main.")
    end
    GameTooltip:AddLine("Both characters must be resting to travel.")
    GameTooltip:Show()
end

local function paintInvite(text,nextTicket)
    if ticket ~= nextTicket then pressed = nil end
    ticket = nextTicket
    if not text then
        hideDestination(invite)
        invite:Hide()
        return
    end
    local waiting = text == "Invite requested" or text == "Auto-grouping..."
        or text == "Invite pending" or text == "Requesting..."
    local color = ticket and turquoise or waiting and amber or grey
    invite.caption:SetText(text)
    invite.caption:SetTextColor(unpack(color))
    local cell = ticket and 0 or waiting and 7 or 6
    invite.symbol:SetTexCoord(cell/8,(cell+1)/8,0,.5)
    invite.symbol:SetVertexColor(unpack(color))
    if ticket then invite.plus:Show() else invite.plus:Hide() end
    invite:EnableMouse(ticket ~= nil)
    invite:Show()
    if GameTooltip:IsOwned(invite) then inviteTip(invite) end
end

local function createInvite()
    invite = button(nil,"BOTTOM",modeHeight)
    invite.stripe:Hide()
    invite.caption = label(invite,34,0,"travelTitle")
    invite.caption:SetWidth(compactWidth-68)
    invite.caption:SetJustifyH("CENTER")
    invite.symbol = invite:CreateTexture(nil,"ARTWORK")
    invite.symbol:SetTexture(art.."OrbitIcons")
    invite.symbol:SetSize(16,16)
    invite.symbol:SetPoint("RIGHT",invite,"RIGHT",-15,0)
    invite.plus = label(invite,compactWidth-16,4)
    invite.plus:SetText("+")
    invite.plus:SetTextColor(unpack(amber))
    invite:SetScript("OnEnter",inviteTip)
    invite:SetScript("OnLeave",hideDestination)
    invite:SetScript("OnHide",function(b)
        pressed,ticket = nil,nil
        hideDestination(b)
    end)
    invite:SetScript("OnMouseDown",function(_,key)
        pressed = key == "LeftButton" and ticket or nil
        directPress = IsShiftKeyDown()
    end)
    invite:SetScript("OnClick",function(b,key)
        local target = pressed
        pressed = nil
        if not target or target ~= ticket or key ~= "LeftButton" or visible ~= "navigator"
            or editing or moving or dragging or InCombatLockdown() or not b:IsVisible() then return end
        local ok,db = pcall(current)
        if not ok or not db then return end
        if target.request and directPress ~= IsShiftKeyDown() then return end
        auto:inviteMain(target,directPress)
        paintInvite(auto:manualStatus())
    end)
    invite:Hide()
end

local function create(db)
    root = CreateFrame("Frame",nil,UIParent)
    root:SetSize(compactWidth,rowHeight+gap+modeHeight)
    root:SetMovable(true)
    root:SetClampedToScreen(true)
    place(db)
    action = secureRow("travel","FlowNavTravelCast")
    logout = secureRow("logout")
    logout.stripe:SetColorTexture(unpack(amber))
    action.divider = action:CreateTexture(nil,"ARTWORK")
    action.divider:SetSize(1,36)
    action.divider:SetColorTexture(.32,.40,.48)
    stock = action:CreateFontString(nil,"OVERLAY","GameFontNormal")
    font(stock,"GameFontNormal")
    stock:SetJustifyH("CENTER")
    stockIcon = action:CreateTexture(nil,"ARTWORK")
    stockIcon:SetSize(iconSize,iconSize)
    stockIcon:SetPoint("BOTTOM",stock,"TOP",0,1)
    stockIcon:SetTexCoord(.08,.92,.08,.92)
    action:SetScript("OnEnter",showDestination)
    action:SetScript("OnLeave",hideDestination)
    action:SetScript("OnHide",hideDestination)
    mode = button(nil,"BOTTOM",modeHeight)
    mode:SetWidth(mainWidth)
    mode.stripe:Hide()
    mode.star = mode:CreateTexture(nil,"ARTWORK")
    mode.star:SetTexture(art.."OrbitIcons")
    mode.star:SetTexCoord(1/8,2/8,1/2,1)
    mode.star:SetSize(16,16)
    mode.star:SetPoint("LEFT",mode,"LEFT",11,0)
    mode.detail = label(mode,36,0,"travelTitle")
    mode.detail:SetWidth(mainWidth-80)
    addPills(mode)
    mode:SetScript("OnClick",clickMode)
    navigator = row(button(nil,"TOP",rowHeight))
    navigator.title:SetWidth(compactWidth-textLeft-40)
    navigator.detail:SetWidth(compactWidth-textLeft-40)
    navigator:SetScript("OnClick",clickMode)
    addPills(navigator)
    -- Keep drag input off the secure cast and logout buttons, even on mouse-down.
    grip = CreateFrame("Frame",nil,root)
    grip:SetSize(42,44)
    grip:SetPoint("TOPLEFT",root,"TOPLEFT",5,-5)
    grip:SetFrameLevel(action:GetFrameLevel()+2)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    local face = grip:CreateTexture(nil,"BACKGROUND")
    face:SetAllPoints(grip)
    face:SetColorTexture(.05,.12,.16,.95)
    for i=0,5 do
        local dot = grip:CreateTexture(nil,"ARTWORK")
        dot:SetSize(4,4)
        dot:SetPoint("TOPLEFT",grip,"TOPLEFT",15+8*(i%2),-12-8*math.floor(i/2))
        dot:SetColorTexture(unpack(turquoise))
    end
    grip:SetScript("OnDragStart",function()
        if locked or InCombatLockdown() or not grip:IsVisible() then return end
        dragging = current()
        if dragging then root:StartMoving() end
    end)
    grip:SetScript("OnDragStop",stopDrag)
    grip:Hide()
    root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart",function()
        if not InCombatLockdown() and (moving or editing) then
            dragging = current()
            if dragging then root:StartMoving() end
        end
    end)
    root:SetScript("OnDragStop",stopDrag)
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter",function() editing=true end,root)
        EventRegistry:RegisterCallback("EditMode.Exit",function() editing=false end,root)
    end
end

function panel:layout(db,lock,percent)
    if root and InCombatLockdown() then return end
    if root then stopDrag() end
    locked,scale = lock,percent/100
    if root and db then place(db) end
end

function panel:move(db,reset)
    if InCombatLockdown() then return end
    if not root then create(db) end
    stopDrag()
    if reset then
        db.settings.x,db.settings.y = nil,nil
        place(db)
        moving = false
    else
        moving = not moving
        if moving then report("Drag the panel. Repeat /leycontrol move to finish.") end
    end
end

function panel:draw(db,kind,name,line,once,count,tone)
    visible,travelReady = nil,false
    if InCombatLockdown() then
        if dragging then deferredStop = true end
        pressed,ticket = nil,nil
        -- Only change the ordinary button's text during lockdown.
        if invite and invite:IsVisible() then
            invite.caption:SetText("In combat")
            invite.caption:SetTextColor(unpack(grey))
            hideDestination(invite)
        end
        return
    end
    if deferredStop then stopDrag() end
    if not root then
        if not db then return end
        create(db)
    end
    if not db then moving = false end
    local move = db and (editing or moving)
    root:EnableMouse(move == true)
    local movable = not locked and not move and (kind=="navigator" or kind=="travel")
    if not move and not movable then stopDrag() end
    if movable then grip:Show() else grip:Hide() end
    if kind == "navigator" and db and not move and not line then
        local text,target = auto:manualStatus()
        if text and not invite then createInvite() end
        if invite then paintInvite(text,target) end
    elseif invite then paintInvite(nil) end
    if not db or not (kind or move) then root:Hide() return end
    -- Clamp and drag the actual visible width, including in Edit Mode.
    local width = (kind == "navigator" or kind == "logout") and compactWidth or mainWidth
    if root:GetWidth() ~= width then root:SetWidth(width) end
    if move then kind,name,line = "move","Leyliner","Drag to move" end
    visible = kind
    local showTravel = kind == "travel"
    local color = once and turquoise or amber
    local modeText = once and "One-shot" or "Stay grouped"
    if kind == "navigator" then
        navigator.title:SetText(name)
        navigator.title:SetTextColor(unpack(tone == "blocked" and red or white))
        navigator:EnableMouse(line == nil)
        paintMode(navigator,once,line and grey or color,line or modeText)
        for i=1,2 do
            if line then navigator[i]:Hide() else navigator[i]:Show() end
        end
        navigator:Show()
    else navigator:Hide() end
    if kind == "logout" then
        logout.title:SetText(name)
        logout.detail:SetText(line)
        logout:Show()
    else logout:Hide() end
    local waiting = kind == "waiting"
    if showTravel or move or waiting then
        local qty = count and tostring(count) or "?"
        local accent = color
        if move then accent = turquoise
        elseif waiting or tone == "pending" or tone == "unknown" then accent = grey
        elseif line then accent = red end
        stock:SetText(move and "" or qty)
        stock:SetTextColor(unpack(count == 0 and red or not count and grey or white))
        if not move and not iconLoaded and C_Item and C_Item.GetItemIconByID then pcall(loadIcon) end
        if iconLoaded and not move then stockIcon:Show() else stockIcon:Hide() end
        if action:GetWidth() ~= width then action:SetWidth(width) end
        -- Stack the icon above the count. Leave room for wider bag totals
        -- even when the item texture is still loading.
        local column = math.max(iconSize,math.ceil(stock:GetStringWidth()))
        local reserved = stockInset+column+8
        stock:ClearAllPoints()
        stock:SetPoint("CENTER",action,"RIGHT",-stockInset-column/2,iconLoaded and -9 or 0)
        action.divider:ClearAllPoints()
        action.divider:SetPoint("RIGHT",action,"RIGHT",-reserved,0)
        if move then action.divider:Hide() else action.divider:Show() end
        local textWidth = math.max(32,width-textLeft-(move and 5 or reserved+6))
        action.title:SetWidth(textWidth)
        action.detail:SetWidth(textWidth)
        action.title:SetText(name)
        action.detail:SetText(line or "Liminal Passage")
        action.detail:SetTextColor(unpack(accent))
        action.stripe:SetColorTexture(unpack(accent))
        action:EnableMouse(showTravel)
        action:Show()
        if GameTooltip:IsOwned(action) then showDestination(action) end
    else action:Hide() end
    if showTravel then
        paintMode(mode,once,color,modeText)
        mode:Show()
    else mode:Hide() end
    root:Show()
    -- The same rendered state gates both activation and ready notifications.
    travelReady = showTravel and not line and action:IsVisible()
    return travelReady
end

return panel
