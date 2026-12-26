-- Synthetic cross-continent trip. The world position resolves before
-- the destination's local map ID and area text.
local function vec(x,y)
    return {GetXY=function() return x,y end}
end
CreateVector2D=vec
here,there,offset,known,usable,runes=10,20,0,true,true,1
function UnitFactionGroup() return "Alliance" end
function GetUnitSpeed() return 0,12 end
function GetSubZoneText() return here==20 and "Booty Bay" or "Other" end
function GetBindLocation() return "Chapel" end
local count,cd=C_Item.GetItemCount,C_Item.GetItemCooldown
function C_Item.GetItemCount(id,...)
    if id==17031 then runeReads=(runeReads or 0)+1 return runes end
    if id==6948 then return hearth and 1 or 0 end
    return count(id,...)
end
function C_Item.GetItemCooldown(id)
    if id==6948 then return 0,hearthCD or 0,true end
    return cd(id)
end
C_SpellBook={IsSpellKnown=function(id)
    if id==1225503 then return economy==true end
    return known and (id==3562 or (stormwind==true and id==3561))
end}
C_Spell={IsSpellUsable=function() return usable end}
C_Spell.GetSpellCooldown=function() return {duration=portCD or 0,isEnabled=not disabled} end
C_Map.GetPlayerMapPosition=function(map,unit)
    return vec((unit=="party1" or map~=10) and .8 or .1+offset,.2)
end
C_Map.GetWorldPosFromMapPos=function(map,p)
    local x,y=p:GetXY()
    if map==1438 then return 1,vec(x*10000,y*10000) end
    return map==21 and 20 or map,vec(x*10000,y*10000)
end
taxiReads=0
C_TaxiMap={GetTaxiNodesForMap=function(map)
    taxiReads=taxiReads+1
    if map~=20 then return {} end
    if farholde then
        return {
            {nodeID=2,position=vec(.1,.2),name="Stormwind",faction=2,isUndiscovered=false},
            {nodeID=6,position=vec(.2,.2),name="Ironforge",faction=2,isUndiscovered=false},
            {nodeID=3276,position=vec((8000-farholde)/10000,.2),name="Farholde Keep",faction=2,isUndiscovered=false},
            -- Both have shorter Alliance timings if incorrectly accepted.
            {nodeID=5,position=vec(.8,.2),name="zzOLDLakeshire",faction=2,isUndiscovered=false},
            {nodeID=4,position=vec(.8,.2),name="Other faction",faction=1,isUndiscovered=false}
        }
    end
    return {
        {nodeID=6,position=vec(.1,.2),name="Ironforge",faction=2,isUndiscovered=false},
        {nodeID=67,position=vec(.79,.2),name="Chapel",faction=2,isUndiscovered=missing==true}
    }
end}

requests,cancels,answers=0,0,{}
function provider(fault)
    ShortestPathForever={API={version=2,minor=18,PlanRoute=function(owner,from,to,callback)
        requests=requests+1
        assert(owner=="Leyliner" and from=="player" and to.map==there and to.x==.8 and to.y==.2)
        if fault=="error" then error("provider failed") end
        if fault=="floor" or fault=="combat" or fault=="unavailable" then return nil,fault end
        if fault=="busy" then return nil,"busy" end
        answers[requests]=callback
        return function() cancels=cancels+1 end
    end,EstimateDetail=function(from,x,y,map,u,v)
        details=(details or 0)+1
        assert(from=="player" and x==nil and y==nil and map==there and u==.8 and v==.2)
        if detailError then error("failed") end
        return detailRoute,detailReason
    end}}
end
function reply(i,time,mode)
    answers[i]({seconds=time,legs={{mode=mode or "teleport",seconds=10},{mode="flight",seconds=time-10}}})
end
