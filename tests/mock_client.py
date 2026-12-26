"""Mock client primitives for isolated Leyliner sessions."""
from pathlib import Path
from lupa.lua51 import lua_type

HERE = Path(__file__).resolve().parent
EVENTS = ("PLAYER_LOGIN PLAYER_ENTERING_WORLD PLAYER_LEAVING_WORLD CHAT_MSG_ADDON "
          "GROUP_ROSTER_UPDATE UNIT_CONNECTION PLAYER_REGEN_DISABLED PLAYER_REGEN_ENABLED")
FRAMES = (HERE / "native_frames.lua").read_bytes() + (HERE / "bridge_frames.lua").read_bytes()


def snapshot(value):
    if lua_type(value) == "table":
        return {key: snapshot(v) for key, v in value.items()}
    return value


API = """
local peer, account, autoPrefix = ...
autoPrefix = autoPrefix or "FlowNavTI2"
local register, registered = C_ChatInfo.RegisterAddonMessagePrefix,C_ChatInfo.IsAddonMessagePrefixRegistered
function C_ChatInfo.RegisterAddonMessagePrefix(p)
    if p==autoPrefix then listening=true return 0 end
    return register(p)
end
function C_ChatInfo.IsAddonMessagePrefixRegistered(p)
    return p==autoPrefix and listening or registered(p)
end
Enum={SendAddonMessageResult={Success=0}}
loaded={}
C_AddOns={IsAddOnLoaded=function(name) return loaded[name] or false end}
rest,dead=true,false
function IsResting() return rest end
function UnitIsDeadOrGhost() return dead end
function AcceptGroup() accepts=accepts+1 end
hidden, otherHidden = 0, 0
function StaticPopup_Hide(which)
    if which=="PARTY_INVITE" then hidden=hidden+1 else otherHidden=otherHidden+1 end
end
accepts,invites,sends,result=0,0,0,0
forward={playerGuid=peer,gameAccountID=account,isOnline=true}
reverse={playerGuid=peer,gameAccountID=account,isOnline=true}
C_BattleNet={
    GetGameAccountInfoByGUID=function(guid) if guid==peer then return forward end end,
    GetGameAccountInfoByID=function(id) if id==account then return reverse end end,
    SendGameData=function(id,p,body)
        assert(id==account and p==autoPrefix)
        sends=sends+1
        packet=body
        return result
    end,
    InviteFriend=function(id) assert(id==account) invites=invites+1 end,
}
"""
