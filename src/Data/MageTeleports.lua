-- Verification covers the horizontal spell landing only. It says nothing
-- about floors or paths. Taxi transfers are separate travel-model inputs.
local mage={}
local cities={
    Alliance={
        {name="Stormwind",spell=3561,map=1453,c=0,x=-8998.1,y=861.3,node=2,transfer=55,verified=true},
        {name="Ironforge",spell=3562,map=1455,c=0,x=-4614,y=-915,node=6,transfer=40,verified=true},
        -- A shared continent ID cannot establish access beyond the island.
        {name="Darnassus",spell=3565,map=1457,c=1,x=9656.5,y=2518.3,node=27,transfer=80,verified=true,cityOnly=true},
    },
    Horde={
        {name="Undercity",spell=3563,map=1458,c=0,x=1773,y=61,node=11,transfer=45},
        {name="Thunder Bluff",spell=3566,map=1456,c=1,x=-965,y=283,node=22,transfer=40},
        {name="Orgrimmar",spell=3567,map=1454,c=1,x=1470,y=-4222,node=23,transfer=50},
    },
}
local _,_,world=newProximity()

local function read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end
local function call(fn,...)
    if not fn then return end
    local ok,value=pcall(fn,...)
    if ok then return read(value) end
end
function mage.faction()
    return call(UnitFactionGroup,"player")
end
local function known(spell)
    local value=call(C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown,spell)
    if type(value)=="boolean" then return value end
end
function mage.reagent()
    local economy=known(1225503)
    if economy then return "Reagent Economy" end
    local n=call(C_Item and C_Item.GetItemCount or GetItemCount,17031)
    if type(n)=="number" and n>=0 and n%1==0 then
        if n>0 then return "rune" end
        if economy==false then return nil,"no rune" end
    end
    return nil,"reagent unknown"
end

local function cooldown(spell)
    local cd=read(C_Spell.GetSpellCooldown(spell))
    if type(cd)~="table" then return end
    local enabled,duration=read(cd.isEnabled),read(cd.duration)
    if enabled==false then return "disabled" end
    if enabled~=true or type(duration)~="number" or not (duration>=0 and duration<math.huge) then return end
    return duration==0 and "ready" or "on cooldown"
end
local function status(spell,learned,missing)
    if learned==nil then return "knowledge unknown" end
    if not learned then return "not known" end
    if missing then return missing end
    local usable=call(C_Spell and C_Spell.IsSpellUsable or IsUsableSpell,spell)
    if usable==false then return "not usable" end
    if usable~=true then return "usability unknown" end
    return call(cooldown,spell) or "cooldown unknown"
end

-- Require the exact city and a round trip, independent of the visible map.
local function project(city)
    local id,pos=C_Map.GetMapPosFromWorldPos(city.c,CreateVector2D(city.x,city.y),city.map)
    if read(id)~=city.map or not read(pos) then return end
    local x,y=pos:GetXY()
    local p={map=id,x=x,y=y}
    local w=world(p)
    if w and w.c==city.c and (w.x-city.x)^2+(w.y-city.y)^2<=4 then
        p.world=w
        return p
    end
end

-- Placement views use permanent knowledge only. Explore can restrict
-- projections to a single continent. Neither view checks current readiness.
function mage.placements(side,continent)
    if not cities[side] then return end
    local caps={faction=side,ports={}}
    for _,city in ipairs(cities[side]) do
        if not continent or city.c==continent then
            local learned=known(city.spell)
            caps.ports[#caps.ports+1]={name=city.name,c=city.c,map=city.map,cityOnly=city.cityOnly,
                learned=learned,verified=city.verified==true,landing=learned and call(project,city)}
        end
    end
    return caps
end

-- No position, taxi or SPF reads on the travel-profile path.
function mage.capabilities(side,includeLandings)
    if not cities[side] then return end
    local reagent,missing=mage.reagent()
    local result={faction=side,reagent=reagent,missing=missing,ports={},learned=0,ready=0,unknown=0}
    for _,city in ipairs(cities[side]) do
        local learned=known(city.spell)
        local state=status(city.spell,learned,missing)
        local row={name=city.name,c=city.c,spell=city.spell,node=city.node,transfer=city.transfer,
            map=city.map,cityOnly=city.cityOnly,learned=learned,state=state,ready=state=="ready",verified=city.verified==true}
        if includeLandings then row.landing=call(project,city) end
        if learned then result.learned=result.learned+1
        elseif learned==nil then result.unknown=result.unknown+1 end
        if row.ready then result.ready=result.ready+1 end
        table.insert(result.ports,row)
    end
    return result
end

local function playerPoint(map)
    local pos=read(C_Map.GetPlayerMapPosition(map,"player"))
    if not pos then return end
    local x,y=pos:GetXY()
    return world({map=map,x=x,y=y})
end
function mage.describe(here,report)
    local s=mage.capabilities(call(UnitFactionGroup,"player"),true)
    if not s then return report("Teleport faction unavailable.") end
    if here then
        local map=call(C_Map and C_Map.GetBestMapForUnit,"player")
        if not map then return report("Current map unavailable.") end
        for _,p in ipairs(s.ports) do
            if p.map==map then
                local w=call(playerPoint,map)
                local b=p.landing and p.landing.world
                if not w or not b or w.c~=b.c then return report("Landing comparison unavailable.") end
                local gap=math.sqrt((w.x-b.x)^2+(w.y-b.y)^2)
                return report(("%s / %.1f yd from %s landing (horizontal only)")
                    :format(p.name,gap,p.verified and "verified" or "provisional"))
            end
        end
        return report("Wait for a faction capital map after teleporting.")
    end
    report(("%s teleports: %d/3 learned / %d ready / %d unknown / %s")
        :format(s.faction,s.learned,s.ready,s.unknown,s.reagent or s.missing))
    for _,p in ipairs(s.ports) do
        report(("%s (%d): %s%s / %s"):format(p.name,p.spell,p.learned and "learned, " or "",
            p.state,p.landing and (p.verified and "verified horizontal landing" or "provisional landing") or "landing unavailable")
            ..(p.cityOnly and " / city-only planning" or ""))
    end
end
return mage
