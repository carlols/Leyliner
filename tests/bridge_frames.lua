-- This fixture runs after native_frames.lua in a separate VM for each client.
local _, own, peer, addon = ...
assert(addon == "Leyliner")
local outgoing, messages = {}, {}
local connected, combat, size, restricted = true, false, 2, {}
local prefix, sendCode, registerCode = false, 0, 0
local function unit(u)
    if u=="player" or u==own then return own end
    if u=="party1" or u==peer then return peer end
end
function GetUnitName(u) return unit(u) end
function UnitGUID(u) if unit(u) then return "Player-"..unit(u) end end
function UnitIsConnected() return connected end
function GetNumGroupMembers() return size end
function IsInRaid() return false end
function InCombatLockdown() return combat end
function issecretvalue(v) return v==restricted end
function GetTimePreciseSec() return now end
function GetServerTime() return 1700000000+math.floor(now) end
function print(line) messages[#messages+1]=line end
local function forbidden() error("Unexpected travel action") end
InviteUnit, AcceptGroup, LeaveParty, Logout = forbidden,forbidden,forbidden,forbidden
C_ChatInfo = {
    RegisterAddonMessagePrefix=function(p)
        assert(p=="FlowNav2")
        prefix=registerCode==0 or registerCode==1
        return registerCode
    end,
    IsAddonMessagePrefixRegistered=function(p) return p=="FlowNav2" and prefix end,
    SendAddonMessage=function(p,body,route,target)
        assert(prefix and p=="FlowNav2" and #body<=220 and route=="PARTY" and not target)
        local _,_,main,nav = body:match("^%u+ %u+ (%S+) (%S+) (%S+) (%S+)$")
        assert(main=="Player-Aster" and nav=="Player-Lyra")
        if sendCode==0 then outgoing[#outgoing+1]=body end
        return sendCode
    end,
}
local function event(key,...)
    local count=0
    for _,obj in ipairs(objects) do
        if obj.events and obj.events[key] then
            obj:fire("OnEvent",key,...)
            count=count+1
        end
    end
    assert(count==1,key)
end
local function command(s) SlashCmdList[addon:upper()](s or "") end
return {
    objects=objects, button=button,
    event=event, click=click, seen=seen, advance=advance, cmd=command,
    has=function(s) return find(s)~=nil end,
    hasButton=function(s) return (pcall(button,s)) end,
    status=function() command("status") return messages[#messages] end,
    pop=function() return assert(table.remove(outgoing,1)) end,
    count=function() return #outgoing end,
    prefix=function() return prefix end,
    losePrefix=function() prefix=false end,
    secret=restricted,
    group=function(n) size=n event("GROUP_ROSTER_UPDATE") end,
    fight=function(active) combat=active event(active and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end,
    disconnect=function() connected=false event("UNIT_CONNECTION","party1") end,
    fail=function(reg,send) registerCode,sendCode=reg,send end,
    escape=function() _G[addon.."Escape"]:Hide() end,
    held=function(label)
        local b=button(label)
        b:fire("OnMouseDown","LeftButton")
        return function() release(b) end
    end,
    verify=function()
        local slash = "/leycontrol"
        assert(_G["SLASH_"..addon:upper().."1"]==slash)
        assert(SLASH_FLOWNAVIGATOR1=="/fnav" and SlashCmdList.FLOWNAVIGATOR==oldCommand)
        assert(not SlashCmdList.FLOWNAVPREVIEW)
        for _,line in ipairs(messages) do
            assert(not line:find(own,1,true) and not line:find(peer,1,true))
        end
    end,
}
