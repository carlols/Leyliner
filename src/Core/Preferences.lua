-- Travel preferences. Registration, automation consent,
-- chime enablement and the panel anchor stay in the existing database.
-- Keep picker order, persisted keys and the playback allowlist together.
-- A sound listed in SoundKitConstants may still fail on a particular client.
local Preferences = {sounds={},soundNames={},soundKits={}}
Preferences.groupRest = {both="Both resting", navigator="Navigator resting", anywhere="Anywhere"}
Preferences.navigatorSorts = {name="Name", favourites="Favourites first", recent="Recent reports"}
Preferences.widths = {narrow=760,standard=840,wide=900}
Preferences.windowBounds={minWidth=Preferences.widths.narrow,minHeight=624,maxWidth=1440,maxHeight=1100}
local function customSize(size)
    if type(size)~="table" then return end
    local b=Preferences.windowBounds
    local function valid(n,lo,hi)
        return type(n)=="number" and n>=lo and n<=hi and n==math.floor(n)
    end
    if valid(size.width,b.minWidth,b.maxWidth) and valid(size.height,b.minHeight,b.maxHeight) then
        return {width=size.width,height=size.height}
    end
end
Preferences.markers = {all="All Navigators", favourites="Favourites", off="Off"}
Preferences.placeMarkers = {all="All personal", favourites="Favourites", off="Off"}
local function sound(key,label,kit)
    table.insert(Preferences.sounds,key)
    Preferences.soundNames[key],Preferences.soundKits[key] = label,kit
end
sound("chime","Chime",278769)
sound("portal","Portal",168449)
sound("spellbook","Spellbook",829)
sound("rune","Rune",166308)
sound("ping","Map ping",3175)
sound("waypoint","Waypoint",170269)
sound("gems","Gems",1221)
sound("jewelcraft","Jewelcraft",10590)
sound("quest","Quest",878)
sound("reward","Reward",17316)
sound("epic","Epic loot",31578)
sound("clock","Clock",18871)

function Preferences.fraction(n)
    return type(n)=="number" and n>=0 and n<=1
end

local function validScale(n)
    return type(n)=="number" and n>=75 and n<=150
end

function Preferences.percent(n)
    if not validScale(n) then return 100 end
    return math.floor(n/5+.5)*5
end

local function supported(t,legacy)
    return t==nil or (type(t)=="table" and (t.version==1 or (legacy and t.version==nil)))
end

function Preferences.supported(shared,personal)
    return supported(shared,false) and supported(personal,true)
end

-- A character with no legacy value must not preempt a later import.
-- Nil means visible / 100% until imported or explicitly changed. In
-- particular, false is an explicit choice to show the minimap button.
function Preferences.open(shared,personal)
    local writable = Preferences.supported(shared,personal)
    if not writable then shared,personal = nil,nil end
    shared,personal = shared or {},personal or {}
    local account = {
        version=1,
        groupRest=Preferences.groupRest[shared.groupRest] and shared.groupRest or "both",
        windowSize=customSize(shared.windowSize),
        windowWidth=Preferences.widths[shared.windowWidth] and shared.windowWidth or "wide",
        detailed=shared.detailed==true,
        navigatorSort=Preferences.navigatorSorts[shared.navigatorSort] and shared.navigatorSort or "name",
        panelLocked=shared.panelLocked~=false,
        panelScale=Preferences.percent(shared.panelScale),
        rememberPositions=writable and (shared.rememberPositions==nil or shared.rememberPositions==true),
        learnRest=writable and (shared.learnRest==nil or shared.learnRest==true),
        markers=Preferences.markers[shared.markers] and shared.markers or "all",
        placeMarkers=Preferences.placeMarkers[shared.placeMarkers] and shared.placeMarkers or "all",
        markerSize=Preferences.percent(shared.markerSize),
        markerContinents=shared.markerContinents~=false,
        markerStars=shared.markerStars~=false,
        mapButton=shared.mapButton~=false,
        chime=Preferences.soundKits[shared.chime] and shared.chime or "chime",
        readinessChat=shared.readinessChat~=false,
        infoBanners=shared.infoBanners~=false,
    }
    local legacy = personal.version==nil and personal or {}
    -- Preserve an existing switch for backwards compatibility only.
    if type(shared.previewTime)=="boolean" then account.previewTime=shared.previewTime end
    local hidden,scale = shared.hidden,shared.windowScale
    if hidden==nil then hidden=legacy.hidden end
    if scale==nil then scale=legacy.windowScale end
    if type(hidden)=="boolean" then account.hidden=hidden end
    if validScale(scale) then account.windowScale=Preferences.percent(scale) end

    local angle = personal.angle
    local character = {
        version=1,
        angle=type(angle)=="number" and math.abs(angle)<=math.pi and angle or -2.35,
        defaultMode=personal.version==1 and personal.defaultMode=="stay" and "stay" or "once",
    }
    if Preferences.fraction(personal.windowX) and Preferences.fraction(personal.windowY) then
        character.windowX,character.windowY = personal.windowX,personal.windowY
    end
    return account,character,writable
end

return Preferences
