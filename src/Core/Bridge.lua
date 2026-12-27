-- The public addon name and the persisted trial keys have separate lifetimes.
local slash, label = "/leycontrol", hostName
local dbKey, sessionKey, stateKey = "FlowNavTravelDB", "FlowNavTravelSessionDB", "FlowNavTravelState"
local auto, travel, skin, markers, picker
local Session = newSession()
local Adapter = newAdapter(Protocol,Session,Database)
local api = {
    C_ChatInfo=C_ChatInfo, issecretvalue=issecretvalue, timedOffers=true,
    GetTime=GetTime, GetServerTime=GetServerTime, GetTimePreciseSec=GetTimePreciseSec,
    random=math.random, UnitGUID=UnitGUID, GetUnitName=GetUnitName,
    GetNumGroupMembers=GetNumGroupMembers,
}
local function flag(fn, ...)
    local value = fn(...)
    if issecretvalue and issecretvalue(value) then error("restricted") end
    if value == true or value == 1 then return true end
    if value == false or value == 0 then return false end
    error("unknown flag")
end
function api.IsInRaid() return flag(IsInRaid) end
function api.UnitIsConnected(unit) return flag(UnitIsConnected,unit) end
function api.InCombatLockdown() return flag(InCombatLockdown) end

-- Optional aliases share the same handler, state and consent checks.
local preferred = slash
local aliases = {}
local function checkAliases(handler)
    if not newLeyliner then return end
    local taken = {}
    for key,value in pairs(_G) do
        if type(key)=="string" and key:match("^SLASH_.+%d+$")
            and not (issecretvalue and issecretvalue(value)) and type(value)=="string" then
            local name = value:lower()
            if aliases[name]~=key then taken[name] = true end
        end
    end
    preferred = slash
    for _,name in ipairs({"/ley","/leyliner"}) do
        local id = hostName:upper().."_"..name:sub(2):upper()
        local key = "SLASH_"..id.."1"
        if not taken[name] then
            if handler and not _G[key] and not SlashCmdList[id] then
                _G[key] = name
                SlashCmdList[id] = handler
                aliases[name] = key
            end
            if preferred==slash and aliases[name] and _G[key]==name then preferred = name end
        end
    end
end
local function report(text)
    if preferred~=slash then text = text:gsub(slash,preferred) end
    print((newLeyliner and "Leyliner" or hostName).."  "..text)
end
local ui, paint, binding
local loggedIn, inWorld, pending, state = false, false, nil, "loading"
local function empty()
    -- Preferences and launcher can be written before setup. Other stores
    -- indicate prior use, even if malformed or from a future version.
    return _G[dbKey] == nil and _G[sessionKey] == nil and _G[stateKey] == nil
        and FlowNavTravelDirectory == nil and FlowNavTravelHistory == nil
        and FlowNavTravelPlaces == nil and FlowNavTravelFlights == nil
        and FlowNavTravelLearning == nil
        and Preferences.supported(FlowNavTravelPreferences,FlowNavTravelLauncher)
end

local function currentDB(db)
    if type(db) ~= "table" or db.schema ~= Database.schema or db.legacyPair ~= nil then return false end
    local _, status = Database.open(db)
    return status == "current"
end

local function validRecovery(saved)
    if saved == nil then return true end
    if type(saved) ~= "table" then return false end
    for id,rows in pairs(saved) do
        if type(id) ~= "string" or type(rows) ~= "table" then return false end
        local count, highest = 0, 0
        for i,row in pairs(rows) do
            if type(i) ~= "number" or i < 1 or i%1 ~= 0 or type(row) ~= "table"
                or type(row.peer) ~= "string" or type(row.address) ~= "string"
                or row.address:find("%c") or (row.role ~= "main" and row.role ~= "navigator")
                or (row.operation ~= "REFRESH" and row.operation ~= "REGISTER") then return false end
            count = count+1
            if i > highest then highest = i end
        end
        -- Lua 5.1's # is ambiguous for sparse tables. Distinct positive
        -- integer keys cover 1..count exactly when the highest equals count.
        if highest ~= count then return false end
    end
    return true
end

-- Prepare only missing Travel switches. Keep the saved database intact
-- until the ordinary schema, session and recovery checks all succeed.
local function startupDB(db)
    if not newLeyliner or type(db)~="table" or type(db.settings)~="table" then return db end
    local s = db.settings
    if s.auto~=nil and s.sound~=nil then return db end
    local candidate = {}
    for k,v in pairs(db) do candidate[k]=v end
    candidate.settings = {auto=false,sound=false}
    for k,v in pairs(s) do candidate.settings[k]=v end
    return candidate
end

-- Reject partial saves, legacy layouts and other repairs. Never infer
-- first use from a missing counter.
local function inspect()
    if empty() then return "empty" end
    local db, slot, marker = _G[dbKey], _G[sessionKey], _G[stateKey]
    if not currentDB(startupDB(db))
        or type(slot) ~= "table" or type(marker) ~= "table" or marker.version ~= 1
        or type(marker.paused) ~= "boolean" or marker.generation ~= slot.generation
        or not Session.unclaimed({FlowNavigatorSessionDB=slot},"existing") then
        return "blocked"
    end
    for key in pairs(marker) do
        if key ~= "version" and key ~= "paused" and key ~= "generation" and key ~= "recovery" then return "blocked" end
    end
    if not validRecovery(marker.recovery) then return "blocked" end
    return marker.paused and "paused" or "existing"
end

local function owns(b)
    return b == binding and b.db == _G[dbKey] and b.slot == _G[sessionKey]
        and b.marker == _G[stateKey] and b.marker.version == 1 and b.marker.paused == false
        and b.marker.generation == b.generation and b.slot.generation == b.generation
        and validRecovery(b.marker.recovery) and currentDB(b.db)
end

local function stop(reason)
    if skin then skin.pendingVisibility = nil end
    if skin and reason == "conflict" then skin.disable() end
    if travel then travel:cancel() end
    if auto then auto:cancel() end
    binding, pending, state = nil, nil, reason
    if ui then
        ui.view, ui.handle, ui.selection = nil, nil, nil
        ui = nil
    end
    if paint then paint({open=false,controls={},rows={}}) end
end

-- Only persist the scope of unresolved warnings, never a prompt or decision.
local function saveWarnings()
    local b = binding
    if not b or not owns(b) then return end
    local saved = b.marker.recovery
    if #ui.warnings == 0 then
        if saved then saved[b.id] = nil end
        return
    end
    local rows = {}
    for i,w in ipairs(ui.warnings) do
        rows[i] = {peer=w.peer,address=w.address,operation=w.operation,role=w.role}
    end
    b.marker.recovery = saved or {}
    b.marker.recovery[b.id] = rows
end

local function render(view)
    saveWarnings()
    if not paint and not (view.open or view.prompt or view.warning or view.message) then return end
    if not paint then
        paint = NativeRenderer.new({
            title=skin and "Leyliner" or hostName, escapeName=hostName.."Escape",
            skin=skin,
            dismiss=function() if ui then ui:hideWindows() end end,
            scroll=function(delta) if ui then ui:scroll(delta) end end,
        })
    end
    local snapshot = {}
    for key,value in pairs(view) do snapshot[key]=value end
    if view.message then snapshot.message = view.message:gsub("/fnav settings",preferred) end
    snapshot.footer = (travel and "Registered travel   " or auto and "Registration and invites   " or "Registration only   ")..slash
    paint(snapshot)
end

local function start(mode)
    local id = UnitGUID("player")
    if (issecretvalue and issecretvalue(id)) or type(id) ~= "string" or id == "" then
        state = "blocked"
        return
    end
    local oldDB, oldSlot, oldMarker = _G[dbKey], _G[sessionKey], _G[stateKey]
    local oldGeneration = oldSlot and oldSlot.generation
    local db = startupDB(oldDB) or Database.open(nil)
    -- Issue into a detached table. Only publish a successful allocation.
    local store = {FlowNavigatorDB=db, FlowNavigatorSessionDB=oldSlot}
    local adapter = Adapter.new(api,store,db,mode == "new" and "new" or "existing")
    local result = adapter:event("PLAYER_LOGIN")
    local offline = adapter.offline ~= nil and mode == "existing"
    if not result.available and not offline then
        state = result.reason == "prefix-unavailable" and "offline" or "blocked"
        if mode == "paused" then state = "paused" end
        return
    end
    if oldDB ~= _G[dbKey] or oldSlot ~= _G[sessionKey]
        or oldMarker ~= _G[stateKey] or (oldSlot and oldSlot.generation ~= oldGeneration)
        or inspect() ~= (mode == "new" and "empty" or mode) then
        state = "blocked"
        return
    end
    local slot = store.FlowNavigatorSessionDB
    local marker = oldMarker or {version=1,paused=false}
    marker.paused, marker.generation = false, slot.generation
    _G[dbKey], _G[sessionKey], _G[stateKey] = db, slot, marker
    local b = {id=id,db=db,slot=slot,marker=marker,generation=slot.generation}
    binding = b
    -- Recheck the live globals even inside a previously rendered click.
    -- These aliases belong only to the adapter's private table.
    store.FlowNavigatorDB, store.FlowNavigatorSessionDB = nil, nil
    setmetatable(store,{__index=function(_,key)
        if not owns(b) then return nil end
        if key == "FlowNavigatorDB" then return db end
        if key == "FlowNavigatorSessionDB" then return slot end
    end})
    state = offline and "offline" or "ready"
    ui = RegistrationUI.new(adapter,render,skin ~= nil,skin and skin.continuous,skin and skin.directory)
    local warnings = marker.recovery and marker.recovery[id] or {}
    -- Restore notices in settings without opening a window at login.
    if #warnings > 0 then ui.hidden = true end
    for i=#warnings,1,-1 do
        local w = warnings[i]
        ui:warn({id=id,peer=w.peer,address=w.address,operation=w.operation,role=w.role},
            "Previous change unconfirmed. Check both registrations before retrying.")
    end
end

if newAutomation then
    local function current()
        if loggedIn and inWorld and state == "ready" and binding and owns(binding)
            and ui and not ui.adapter.disabled and not ui.handle and #ui.warnings == 0 then
            return binding.db, binding.id, ui.adapter.protocol.session
        end
    end
    local identity = newIdentity(Database,Adapter)
    auto = newAutomation(Database,identity,api,current,report,flag,slash,
        function() return skin.groupRest() end)
    if newTravel then
        -- The skin is attached below, before any travel frames are created.
        local function travelFont(text,style) skin.font(text,style) end
        local function travelFeedback(...)
            if skin then skin.travelFeedback(...) end
        end
        travel = newTravel(identity,api,current,report,flag,newPanel,Database,travelFont,travelFeedback,
            function() return skin.readyPreferences() end,auto)
        markers = newNorthstar(current, function() return skin end)
        picker = newMapPicker(current, function() return skin end)
    end
end

local guidance = {
    conflict=travel and "Disable FlowNavigator, FlowNavTravel, FlowNavBridge and FlowNavInvite, then reload."
        or "Disable FlowNavBridge and reload before using this addon.",
    empty="No "..label.." registration found. Use "..slash.." init only on a first installation.",
    blocked="Registration blocked. Preserve the saves and verify the latest complete "..label.." data before reloading.",
    paused="Registration paused. Verify the latest saves and a single active client before "..slash.." resume.",
    offline="Messaging unavailable. Check the addon and reload.",
    ready="Registration enabled. Use "..slash.." to open settings.",
    loading="Wait for the character to enter the world.",
}
local function check()
    if travel and state ~= "conflict" and not travel:isolated() then
        stop("conflict")
        report(guidance.conflict)
        return false
    end
    if state=="empty" and not empty() then
        stop("blocked")
        report(guidance.blocked)
        return false
    end
    if binding and (not owns(binding) or ui.adapter.disabled) then
        stop("blocked")
        report(guidance.blocked)
        return false
    end
    return true
end

local function messagingReady()
    local registered = api.C_ChatInfo.IsAddonMessagePrefixRegistered("FlowNav2")
    return not (issecretvalue and issecretvalue(registered)) and registered == true
        and (not travel or travel:available())
end

local function openSettings(launcher)
    if not loggedIn or not inWorld then return report(guidance.loading) end
    if not check() then return end
    if not ui then return report(guidance[state]) end
    if skin then
        if not skin.safe() or (ui.handle and not ui.hidden)
            or (ui.selection and ui.selection.removing) then return end
        if launcher and ui.open then return ui:hideWindows() end
    end
    ui:command("/fnav settings")
end

if newLeyliner then
    skin = newLeyliner(openSettings, function()
        return loggedIn and inWorld and check() and ui and ui.open and not ui.handle and not ui.selection
    end, function() return binding and binding.db.settings.sound end,
    function() travel:command("sound") end, function() return preferred end,
    function() return binding and binding.db.settings.auto, binding and auto:available() end,
    function(enabled)
        if binding then auto:command(enabled and "auto on" or "auto off",binding.db) end
    end, function(...) travel:layout(...) end,
    function(chime) travel:command("preview "..chime) end,
    function() auto:cancel() end)
    skin.picker=picker
end

local function command(input)
    local cmd = input:lower():match("^%s*(.-)%s*$")
    if cmd == "" and skin then return openSettings(false) end
    if not loggedIn or not inWorld then return report(guidance.loading) end
    if not check() then return end
    local prior = pending
    pending = nil
    if state=="blocked" and (cmd=="init" or cmd=="confirm") then
        return report(guidance.blocked)
    end
    if travel and travel:command(cmd) then
        if cmd == "sound" then skin.refreshPreferences() end
        return
    end
    if auto and (cmd == "auto" or cmd == "auto on" or cmd == "auto off") then
        if not binding then return report(guidance[state]) end
        auto:command(cmd,binding.db)
        if skin and cmd ~= "auto" then skin.refreshPreferences() end
        return
    end
    if cmd == "pause" and binding then
        ui:consume(ui.adapter:event("PLAYER_LEAVING_WORLD"))
        saveWarnings()
        binding.marker.paused = true
        stop("paused")
    elseif cmd == "init" and state == "empty" and empty() then
        pending = {action="init",time=GetTime()}
        return report("First installation only. If any saves were lost or restored, stop. Otherwise type "..slash.." confirm within 30 seconds.")
    elseif cmd == "resume" and state == "paused" and inspect() == "paused" then
        pending = {action="resume",time=GetTime(),db=_G[dbKey],slot=_G[sessionKey],
            marker=_G[stateKey],generation=_G[sessionKey].generation}
        return report("Only resume with verified current saves and one client on this account. Type "..slash.." confirm within 30 seconds.")
    elseif cmd == "confirm" then
        local now = GetTime()
        if not prior or not (now >= prior.time and now < prior.time+30) then
            return report("No current setup confirmation.")
        end
        if prior.action == "init" and empty() then
            start("new")
        elseif prior.action == "resume" and inspect() == "paused" and prior.db == _G[dbKey]
            and prior.slot == _G[sessionKey] and prior.marker == _G[stateKey]
            and prior.generation == _G[sessionKey].generation then
            start("paused")
        else
            stop("blocked")
        end
    elseif cmd == "" and ui then
        return openSettings(false)
    elseif cmd ~= "" and cmd ~= "status" then
        local purpose = skin and " to open Leyliner" or " for settings"
        return report("Use "..slash..purpose.." or "..slash.." status. Setup commands: init, confirm, pause, resume.")
    end
    if state == "ready" then
        local ok, ready = pcall(messagingReady)
        if not ok or not ready then return report(guidance.offline) end
        if travel then
            report("Travel commands: /leycontrol show, once, stay, toggle, sound, move, reset.")
            report("Preview sounds in Settings or use /leycontrol preview chime.")
            report("Check learned flight points on your Main with /leycontrol flights.")
        end
    end
    report(guidance[state])
    if auto and binding then auto:command("auto",binding.db) end
end

local frame = CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD",
    "CHAT_MSG_ADDON","GROUP_ROSTER_UPDATE","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED",
    "UNIT_CONNECTION"}) do frame:RegisterEvent(event) end
local aliasesChecked = false
local function registrationEvent(_,event,...)
    if event == "PLAYER_LOGIN" then
        if loggedIn then return end
        loggedIn = true
        if (auto and not auto:standalone()) or (travel and not travel:isolated()) then
            state = "conflict"
            return
        end
        -- Wait for startup addons to declare their commands. Register each
        -- free name independently of the already imported host command.
        checkAliases(command)
        state = inspect()
        if state == "existing" then start(state) end
        if skin then skin.login() end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        inWorld = true
        if not aliasesChecked then
            checkAliases()
            aliasesChecked = true
        end
    elseif event == "PLAYER_LEAVING_WORLD" then inWorld, pending = false, nil
    elseif not inWorld then return end
    if skin and event == "PLAYER_ENTERING_WORLD" and state ~= "conflict" then skin.login() end
    if not ui then return end
    if event == "CHAT_MSG_ADDON" then
        local prefix = ...
        if (issecretvalue and issecretvalue(prefix)) or prefix ~= "FlowNav2" then return end
    end
    if not check() then return end
    ui:event(event,...)
    if event == "PLAYER_LEAVING_WORLD" then ui:hideWindows() end
    check()
end
if auto then
    frame:RegisterEvent("BN_CHAT_MSG_ADDON")
    frame:RegisterEvent("PARTY_INVITE_REQUEST")
end
local travelEvents = {"BAG_UPDATE_DELAYED","BAG_UPDATE_COOLDOWN",
    "TAXIMAP_OPENED","TAXIMAP_CLOSED","TAXI_NODE_STATUS_CHANGED",
    "UNIT_SPELLCAST_SUCCEEDED","INCOMING_SUMMON_CHANGED","PLAYER_UPDATE_RESTING","ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS","ZONE_CHANGED_NEW_AREA","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST"}
local travelOnly = {}
if travel then
    for _,key in ipairs({"UNIT_PORTRAIT_UPDATE","PORTRAITS_UPDATED"}) do
        frame:RegisterEvent(key)
    end
    for _,key in ipairs(travelEvents) do
        travelOnly[key] = true
        frame:RegisterEvent(key)
    end
end
frame:SetScript("OnEvent",function(self,event,...)
    if skin and (event == "UNIT_PORTRAIT_UPDATE" or event == "PORTRAITS_UPDATED") then
        local unit = ...
        if event == "UNIT_PORTRAIT_UPDATE" and ((issecretvalue and issecretvalue(unit))
            or (unit ~= "party1" and unit ~= "player")) then return end
        if inWorld and ui and (ui.open or ui.handle) and check() then
            -- Rebuild namesake distinctions and actions on a peer change. If
            -- the roster is unchanged, only the portrait may need new art.
            local previous = ui.view
            ui:draw(true)
            if ui.view == previous then skin.refreshPortraits() end
        end
        return
    end
    if not travelOnly[event] and event ~= "BN_CHAT_MSG_ADDON" and event ~= "PARTY_INVITE_REQUEST" then
        registrationEvent(self,event,...)
    end
    if travel and state == "conflict" then return end
    if auto then auto:event(event,...) end
    if travel then travel:event(event,...) end
end)
local elapsed = 0
frame:SetScript("OnUpdate",function(_,dt)
    if auto then auto:tick() end
    if travel and inWorld and state=="ready" then travel:tick(dt) end
    if markers then markers(dt) end
    if picker then picker.tick(dt) end
    if not inWorld or not ui or not (ui.open or ui.handle or (skin and skin.pendingVisibility)) then return end
    elapsed = elapsed+dt
    if elapsed < .1 then return end
    elapsed = 0
    if check() then
        if skin and skin.pendingVisibility then skin.applyVisibility() end
        ui:tick()
        if skin then skin.directoryTick() end
    end
end)
_G["SLASH_"..hostName:upper().."1"] = slash
SlashCmdList[hostName:upper()] = command
