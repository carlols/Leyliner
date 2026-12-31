"""Registered travel using the assembled addon and independent synthetic clients."""
from copy import deepcopy
from pathlib import Path
import sys
from xml.etree import ElementTree

from lupa.lua51 import LuaRuntime
from mock_client import EVENTS, FRAMES, HERE, snapshot, API

sys.path.insert(0, str(HERE.parent / "scripts"))
try:
    import build as travel
finally:
    sys.path.pop(0)

EVENTS += (" UNIT_PORTRAIT_UPDATE PORTRAITS_UPDATED"
           " TAXIMAP_OPENED TAXIMAP_CLOSED TAXI_NODE_STATUS_CHANGED"
           " BN_CHAT_MSG_ADDON PARTY_INVITE_REQUEST UNIT_SPELLCAST_SUCCEEDED PLAYER_UPDATE_RESTING"
           " BAG_UPDATE_DELAYED BAG_UPDATE_COOLDOWN INCOMING_SUMMON_CHANGED"
           " ZONE_CHANGED ZONE_CHANGED_INDOORS ZONE_CHANGED_NEW_AREA PLAYER_DEAD PLAYER_ALIVE PLAYER_UNGHOST")
SAVES = ("FlowNavTravelDB", "FlowNavTravelSessionDB", "FlowNavTravelState", "FlowNavTravelPreferences",
         "FlowNavTravelDirectory", "FlowNavTravelHistory", "FlowNavTravelPlaces")


class Client:
    def __init__(self, source, nav=False, saved=None, conflict=None, solo=False, reload=False,
                 after_login=None):
        vm = self.vm = LuaRuntime()
        g = self.g = vm.globals()
        self.name, self.peer = ("Lyra", "Aster") if nav else ("Aster", "Lyra")
        self.f = f = vm.execute(FRAMES, vm.table_from(dict.fromkeys(EVENTS.split(), True)),
                                self.name, self.peer, "Leyliner")
        vm.execute(API, "Player-" + self.peer, 11 if nav else 22, "FlowNavTI2")
        vm.execute((HERE / "travel_frames.lua").read_bytes())
        if conflict:
            g.loaded[conflict] = True
        if saved:
            for key, value in saved.items():
                if value is not None:
                    g[key] = vm.table_from(value, recursive=True)
        vm.execute(source, "Leyliner", vm.table())
        f.event("PLAYER_LOGIN")
        if after_login:
            after_login(g)
        if solo:
            f.group(0)
        f.event("PLAYER_ENTERING_WORLD", not reload, reload)
        assert not g.prepared() and g.FlowNavigatorDB is None and g.FlowNavInviteDB is None
        f.verify()

    def save(self):
        return {k: snapshot(self.g[k]) for k in (*SAVES, "FlowNavTravelLauncher", "FlowNavTravelFlights",
                                                "FlowNavTravelLearning")}

    def receive(self, body, channel="PARTY", sender=None):
        self.f.event("CHAT_MSG_ADDON", "FlowNavT1", body, channel, sender or self.peer)

    def cast(self, unit="player", spell=333, guid="test-cast"):
        self.f.event("UNIT_SPELLCAST_SUCCEEDED", unit, guid, spell)


def exchange(a, b):
    for _ in range(20):
        for src, dst in [(a, b), (b, a)]:
            body = src.g.popTravel()
            if body:
                dst.receive(body)
        if not len(a.g.packets) and not len(b.g.packets):
            return
    raise AssertionError("Unexpected packet loop")


def register(source, info=True):
    prefs = {"FlowNavTravelPreferences": {"version": 1, "infoBanners": False}} if not info else None
    m, n = Client(source, saved=prefs), Client(source, True, saved=prefs)
    for c in m, n:
        c.f.cmd("init")
        c.f.cmd("confirm")
        c.f.cmd()
        assert not c.g.FlowNavTravelDB.settings.auto
    n.f.click("Close")
    m.f.click("Register Navigator")
    m.f.click("Send request")
    for src, dst in [(m, n), (n, m)] * 2:
        dst.f.event("CHAT_MSG_ADDON", "FlowNav2", src.f.pop(), "PARTY", src.name)
        if dst is n and n.f.hasButton("Accept"):
            n.f.click("Accept")
    m.f.seen("Registration complete")
    for c in (m, n):
        c.vm.execute("""
            local f,title=...
            local heading=f.seen(title)
            assert(f.has("Lyra is linked to Aster."))
            local banner=heading.parent
            checkBannerIcon(f,0)
            assert(heading.color[2]==230/255 and banner.alpha==0)
            f.advance(.115)
            assert(math.abs(banner.alpha-.5)<.01)
            f.advance(2)
            f.event("PORTRAITS_UPDATED")
            assert(banner.alpha==1)
            f.advance(2.77)
            assert(banner.alpha>0 and banner.alpha<1)
            f.advance(.13)
            assert(not banner:visible() and not banner.scripts.OnUpdate)
            assert(not f.has("Registration complete") and not f.has("Registration saved locally"))
        """, c.f, "Registration complete" if c is m else "Registration saved locally")
    return m.save(), n.save()


def manual_invitation(source, main, nav):
    def solo():
        return Client(source, True, nav, solo=True)

    m, n = Client(source, saved=main, solo=True), solo()
    m.g.rest = False
    assert not m.f.hasButton("Invite Main")
    b = n.f.button("Invite Main")
    assert n.vm.eval("inviteButton.parent == navButton.parent and not inviteButton.type1")
    assert b.width == n.g.navButton.width == 206 and b.height == 32 and b.anchor == "BOTTOM"
    assert b.caption.text == "Invite Main" and n.g.navButton.detail.text == "One-shot"
    b.fire(b, "OnEnter")
    assert n.g.GameTooltip.IsOwned(n.g.GameTooltip, b)
    tip = n.vm.eval("table.concat(GameTooltip.lines, ' ')")
    assert "Accept the invitation on your Main." in tip and "Shift-click" not in tip
    assert n.vm.eval("""GameTooltip.anchor == "ANCHOR_NONE" and GameTooltip.point[1]=="BOTTOM"
        and GameTooltip.point[2]==navButton.parent and GameTooltip.point[3]=="TOP"
        and GameTooltip.point[5]>0""")
    n.f.click("Invite Main")
    assert n.g.invites == 1 and not n.g.sends and not n.g.accepts
    assert n.f.hasButton("Invite requested") and not b.mouseEnabled
    assert not n.g.GameTooltip.IsOwned(n.g.GameTooltip, b)
    n.f.click("Invite requested")
    assert n.g.invites == 1 and not n.g.prepared()
    m.f.event("PARTY_INVITE_REQUEST", "Lyra", *([None]*6), "Player-Lyra")
    assert not m.g.accepts and not m.g.hidden
    # Model manual acceptance with a roster update. No live invite or cast.
    for c in (m, n):
        c.f.group(2)
    exchange(m, n)
    assert not b.IsVisible(b) and not m.g.prepared()
    m.g.rest = True
    m.f.event("PLAYER_UPDATE_RESTING")
    assert m.g.prepared()
    n.f.group(0)
    assert n.f.hasButton("Invite Main")

    n = solo()
    n.g.rest = False
    n.f.event("PLAYER_UPDATE_RESTING")
    n.f.click("Invite Main")
    n.f.advance(14)
    assert n.f.hasButton("Invite requested")
    n.f.advance(1)
    assert n.f.hasButton("Invite Main") and n.g.invites == 1
    n.f.click("Invite Main")
    assert n.g.invites == 2 and not n.g.sends

    # A direct invitation can temporarily make the sender a solo leader.
    for final_count in (0, 2):
        n = solo()
        n.f.click("Invite Main")
        n.f.advance(.5)
        n.f.group(1)
        n.f.advance(20)
        assert n.f.hasButton("Invite pending") and not n.g.inviteButton.mouseEnabled
        n.f.click("Invite pending")
        assert n.g.invites == 1
        n.f.group(final_count)
        assert n.f.hasButton("Invite Main") == (final_count == 0)
        assert not n.f.hasButton("Invite pending")
    n = solo()
    n.f.group(1)
    assert not n.g.inviteButton.IsVisible(n.g.inviteButton)

    for change in (
        "forward.isOnline=false", "reverse.playerGuid='Player-Other'",
        "forward.gameAccountID=99", "reverse.gameAccountID=99",
        "C_BattleNet.InviteFriend=nil", "C_BattleNet.GetGameAccountInfoByID=nil",
        "loaded.FlowNavigator=true", "dead=true", "function IsInRaid() return true end",
        "local d=FlowNavTravelDB.characters; d['Player-Lyra']={role='navigator',mainGUID='Player-Aster'}",
        "local d=FlowNavTravelDB.mainAddresses; d['Player-Aster']={name='Aster'}",
    ):
        n = solo()
        release = n.f.held("Invite Main")
        n.vm.execute(change)
        release()
        assert not n.g.invites and not n.g.accepts, change
    for interrupt in (lambda f: f.group(2), lambda f: f.fight(True),
                      lambda f: f.cmd("move"), lambda f: f.event("PLAYER_LEAVING_WORLD")):
        n = solo()
        release = n.f.held("Invite Main")
        interrupt(n.f)
        release()
        assert not n.g.invites and not n.g.violations

    n = solo()
    n.g.forward.isOnline = False
    n.f.advance(2)
    assert n.f.hasButton("Main unavailable")
    n.g.forward.isOnline = True
    n.f.advance(2)
    n.f.fight(True)
    assert n.f.hasButton("In combat")
    n.f.fight(False)
    assert n.f.hasButton("Invite Main") and not n.g.violations
    for failure in ("return false", "error('unavailable')"):
        n.vm.execute("lastReport=nil function print(line) lastReport=line end")
        n.vm.execute("function C_BattleNet.InviteFriend() " + failure + " end")
        n.f.click("Invite Main")
        assert "Use the game's party controls" in n.g.lastReport
        assert n.f.hasButton("Invite Main") and not n.g.invites

    # Display lookups are throttled, but even a recent result must be
    # rechecked before submitting. Auto-only APIs are optional here.
    n = solo()
    n.vm.execute("""
        local lookup = C_BattleNet.GetGameAccountInfoByGUID
        lookups = 0
        function C_BattleNet.GetGameAccountInfoByGUID(guid)
            lookups = lookups+1
            return lookup(guid)
        end
        C_BattleNet.SendGameData, AcceptGroup = nil,nil
    """)
    for _ in range(5):
        n.f.advance(.31)
    assert n.g.lookups == 0
    n.f.click("Invite Main")
    assert n.g.lookups == 1 and n.g.invites == 1
    n = solo()
    n.g.reverse.playerGuid = n.f.secret
    n.f.click("Invite Main")
    assert not n.g.invites

    saved = deepcopy(nav)
    saved["FlowNavTravelDB"]["settings"]["auto"] = True
    n = Client(source, True, saved, solo=True)
    n.f.click("Auto-grouping...")
    n.f.advance(.5)
    assert n.g.sends == 1 and not n.g.invites
    n.vm.execute("function print(line) lastReport=line end")
    n.f.advance(15)
    assert "Automatic grouping timed out. Use the travel panel" in n.g.lastReport
    b = n.f.button("Request invite")
    b.fire(b, "OnEnter")
    tip = n.vm.eval("table.concat(GameTooltip.lines, ' ')")
    assert "enabled on both accounts" in tip and "stricter rest rule" in tip
    assert "Shift-click for a direct invite. Accept on your Main." in tip
    assert "Both characters must be resting to travel." in tip
    n.g.shiftHeld = True
    n.f.click("Request invite")
    assert n.g.invites == 1 and not n.g.accepts


def grouping_requirements(source, main, nav):
    choices = {"both": "Both resting", "navigator": "Navigator resting", "anywhere": "Anywhere"}
    for is_nav, saved in enumerate((main, nav)):
        for invalid in (None, "future", True):
            data = deepcopy(saved)
            data["FlowNavTravelPreferences"]["groupRest"] = invalid
            c = Client(source, is_nav, data)
            assert c.g.FlowNavTravelPreferences.groupRest == "both"
        c.f.cmd()
        c.f.click("Settings")
        assert not c.f.has("Grouping requirements")
        c.f.click("Automatic grouping: Off")
        previous = "Both resting"
        for key in ("navigator", "anywhere", "both"):
            c.f.click("Grouping requirements: " + previous)
            c.f.click(choices[key])
            previous = choices[key]
            assert c.f.hasButton("Grouping requirements: " + previous)
            assert c.g.FlowNavTravelDB.settings.auto and not c.g.sends
            assert Client(source, is_nav, c.save()).g.FlowNavTravelPreferences.groupRest == key

    def pair(mp, np, mr, nr):
        clients = []
        for role, data, policy, resting in ((False, main, mp, mr), (True, nav, np, nr)):
            saved = deepcopy(data)
            saved["FlowNavTravelDB"]["settings"]["auto"] = True
            saved["FlowNavTravelPreferences"]["groupRest"] = policy
            clients.append(Client(source, role, saved, solo=True,
                                  after_login=lambda g: setattr(g, "rest", resting)))
        clients[1].f.advance(.5)
        return clients

    def deliver(dst, packet, sender):
        dst.f.event("BN_CHAT_MSG_ADDON", "FlowNavTI2", packet, "WHISPER", sender)

    def invite(n):
        n.f.event("PARTY_INVITE_REQUEST", "Aster", *([None]*6), "Player-Aster")

    # Let the login offer expire. A new click must start a fresh handshake
    # while still respecting both accounts' policy and the travel guards.
    for policy, enabled, expected in (("navigator", True, True), ("both", True, False),
                                      ("navigator", False, False)):
        m, n = pair(policy, "navigator", False, True)
        m.f.advance(16)
        n.f.advance(16)
        if not enabled:
            m.f.cmd("auto off")
        old = n.g.packet
        n.f.click("Request invite")
        assert n.f.hasButton("Requesting...") and not n.g.inviteButton.mouseEnabled
        n.f.click("Requesting...")
        n.f.advance(.5)
        assert n.g.packet.startswith("R ") and old != n.g.packet
        deliver(m, old, 22)
        assert not m.g.sends
        deliver(m, n.g.packet, 22)
        if expected:
            deliver(n, m.g.packet, 11)
            n.f.advance(.31)
            assert n.f.hasButton("Invite pending")
            deliver(m, n.g.packet, 22)
            invite(n)
            assert m.g.invites == n.g.accepts == 1 and not n.g.invites
            for c in (m, n):
                c.f.group(2)
            exchange(m, n)
            assert not m.g.prepared() and not n.g.inviteButton.IsVisible(n.g.inviteButton)
        else:
            assert not m.g.sends
            n.vm.execute("function print(line) lastReport=line end")
            n.f.advance(15)
            assert "Check grouping settings on both accounts" in n.g.lastReport
            assert "Shift-click for a direct invite" in n.g.lastReport
            invite(n)
            assert n.f.hasButton("Request invite")
            assert not n.g.accepts and not m.g.invites and not n.g.invites

    m, n = pair("anywhere", "anywhere", False, False)
    n.f.advance(16)
    release = n.f.held("Request invite")
    n.g.shiftHeld = True
    release()
    assert not n.g.invites and n.f.hasButton("Request invite")
    n.g.shiftHeld = False
    n.f.click("Request invite")
    n.vm.execute("forward.gameAccountID=99; reverse.gameAccountID=99")
    n.f.advance(.5)
    assert n.g.sends == 1 and not n.g.invites

    # A click must never silently become a direct invite if eligibility
    # changes between pressing and releasing the button.
    m, n = pair("both", "both", True, True)
    n.f.advance(16)
    release = n.f.held("Request invite")
    n.g.rest = False
    release()
    n.f.advance(.5)
    assert n.f.hasButton("Invite Main") and not n.g.invites and n.g.sends == 1
    n.g.rest = True
    n.f.event("PLAYER_UPDATE_RESTING")
    n.f.click("Request invite")
    n.f.advance(.5)
    offer = n.g.packet
    assert n.g.sends == 2
    n.f.fight(True)
    n.f.fight(False)
    m.f.advance(17)
    deliver(m, offer, 22)
    deliver(n, m.g.packet, 11)
    invite(n)
    assert n.g.sends == 2 and not n.g.accepts and not n.g.invites

    for mp in choices:
        for np in choices:
            for mr, nr in ((True, True), (False, True), (True, False), (False, False)):
                m, n = pair(mp, np, mr, nr)
                expected = (mr and nr or nr and "both" not in (mp, np)
                            or mp == np == "anywhere")
                for src, dst, sender, op in ((n, m, 22, "R"), (m, n, 11, "C"), (n, m, 22, "F")):
                    if not src.g.packet or not src.g.packet.startswith(op + " "):
                        break
                    assert len(src.g.packet) <= 80
                    deliver(dst, src.g.packet, sender)
                invite(n)
                assert m.g.invites == n.g.accepts == int(expected), (mp, np, mr, nr)
                if expected:
                    m.f.group(2)
                    n.f.group(2)
                    exchange(m, n)
                    assert bool(m.g.prepared()) == (mr and nr)
                    for c in (m, n):
                        c.g.rest = True
                        c.f.event("PLAYER_UPDATE_RESTING")
                    exchange(m, n)
                    assert m.g.prepared()

    # Carry each invitation path through a real pair of simulated panels.
    # Only the synthetic roster event represents manual acceptance.
    for path in ("manual", "timeout", "navigator", "anywhere"):
        for stay in (False, True):
            mp = "both" if path == "timeout" else "anywhere"
            np = "anywhere" if path == "anywhere" else "navigator"
            m, n = pair(mp, np, False, path != "anywhere")
            m.f.advance(.5)
            if path == "timeout":
                deliver(m, n.g.packet, 22)
                for delay in (1.5, 3, 4):
                    m.f.advance(delay)
                    n.f.advance(delay)
                    deliver(m, n.g.packet, 22)
                m.f.advance(6.1)
                n.f.advance(6.1)
                assert n.g.sends == 4 and not m.g.sends
            elif path == "manual":
                # Cancel before any challenge. A late challenge cannot rearm it.
                n.f.cmd("auto off")
                n.f.advance(.31)
                deliver(m, n.g.packet, 22)
                deliver(n, m.g.packet, 11)
                assert n.g.sends == 1
            if path in ("manual", "timeout"):
                n.g.shiftHeld = path == "timeout"
                n.f.click("Request invite" if path == "timeout" else "Invite Main")
                m.f.event("PARTY_INVITE_REQUEST", "Lyra", *([None]*6), "Player-Lyra")
                assert n.g.invites == 1 and not m.g.invites and not m.g.accepts
            else:
                deliver(m, n.g.packet, 22)
                deliver(n, m.g.packet, 11)
                deliver(m, n.g.packet, 22)
                invite(n)
                assert n.g.accepts == m.g.invites == 1 and not n.g.invites
            n.f.group(2)
            m.f.group(2)
            exchange(m, n)
            assert not n.g.inviteButton.IsVisible(n.g.inviteButton)
            assert not m.g.prepared() and not m.g.boundTravel()
            if stay:
                m.f.cmd("stay")
                exchange(m, n)
            m.g.rest = True
            m.f.event("PLAYER_UPDATE_RESTING")
            exchange(m, n)
            if path == "anywhere":
                assert not m.g.prepared() and not m.g.boundTravel()
                n.g.rest = True
                n.f.event("PLAYER_UPDATE_RESTING")
                exchange(m, n)
            assert m.g.boundTravel()
            m.cast()
            exchange(m, n)
            n.g.near = True
            n.f.advance(.5)
            assert not n.g.leaves
            n.f.advance(.5)
            assert n.g.leaves == int(not stay)
            if not stay:
                n.f.group(0)
                assert "/logout" in n.g.prepared() and not n.f.hasButton("Invite Main")
            totals = m.save()["FlowNavTravelHistory"]["mains"]["Player-Aster"]["total"]
            assert totals == dict(oneShot=int(not stay), stayGrouped=int(stay))

    # Hold F in transit. Cancelling consent must stop acceptance immediately
    # without letting a reverse invite race the Main's outstanding challenge.
    for reason in ("policy", "off", "combat"):
        m, n = pair("navigator", "navigator", False, True)
        m.f.advance(.5)
        deliver(m, n.g.packet, 22)
        deliver(n, m.g.packet, 11)
        reply = n.g.packet
        assert reply.startswith("F ")
        if reason == "policy":
            n.f.cmd()
            n.f.click("Settings")
            n.f.click("Grouping requirements: Navigator resting")
            n.f.click("Both resting")
        elif reason == "off":
            n.f.cmd("auto off")
        else:
            n.f.fight(True)
            n.f.fight(False)
        n.f.advance(.5)
        m.f.advance(.5)
        assert n.f.hasButton("Invite pending") and not n.g.inviteButton.mouseEnabled
        n.f.click("Invite pending")
        deliver(m, reply, 22)
        invite(n)
        assert m.g.invites == 1 and not n.g.invites and not n.g.accepts
        assert not n.g.hidden and not n.g.prepared()
        n.f.advance(13.5)
        assert n.f.hasButton("Invite pending")
        n.f.advance(.5)
        n.g.shiftHeld = reason != "off"
        n.f.click("Invite Main" if reason == "off" else "Request invite")
        assert n.g.invites == 1 and not n.g.accepts

    # A repeated confirmation does not restart the deadline. An unrelated
    # roster cannot clear the wait, but a completed linked duo can.
    for linked in (False, True):
        m, n = pair("anywhere", "anywhere", False, False)
        for delay in (0, 1.5):
            if delay:
                m.f.advance(delay)
                n.f.advance(delay)
            deliver(m, n.g.packet, 22)
            deliver(n, m.g.packet, 11)
            assert n.g.packet.startswith("F ")
        assert n.g.sends == 4
        n.f.cmd("auto off")
        if not linked:
            n.vm.execute("""
                local guid = UnitGUID
                function UnitGUID(unit)
                    if unit=="party1" then return "Player-Other" end
                    return guid(unit)
                end
            """)
        n.f.group(2)
        n.f.group(0)
        if not linked:
            n.f.advance(12.5)
            assert n.f.hasButton("Invite pending")
            n.f.advance(.5)
        assert n.f.hasButton("Invite Main") and not n.g.invites

    # A rejected transmission never gave the Main a usable confirmation.
    m, n = pair("anywhere", "anywhere", False, False)
    deliver(m, n.g.packet, 22)
    n.g.result = 1
    deliver(n, m.g.packet, 11)
    n.f.cmd("auto off")
    n.f.advance(.5)
    n.f.click("Invite Main")
    assert n.g.invites == 1

    # A successful Lua call can still explicitly reject the invitation.
    for result, success in (("return false", False), ("error('unavailable')", False),
                            ("return true", True), ("return", True)):
        m, n = pair("both", "both", True, True)
        m.vm.execute("function print(line) lastReport=line end")
        m.vm.execute("function C_BattleNet.InviteFriend() attempts=(attempts or 0)+1; " + result + " end")
        deliver(m, n.g.packet, 22)
        deliver(n, m.g.packet, 11)
        deliver(m, n.g.packet, 22)
        deliver(m, n.g.packet, 22)
        assert m.g.attempts == 1
        assert ("Invitation requested" in m.g.lastReport) == success
        assert ("Automatic invitation unavailable" in m.g.lastReport) != success

    # Late rest data lets the ordinary exchange recover on the next retry.
    for mp, np, mr, nr in (("navigator", "both", False, True), ("both", "anywhere", True, False)):
        m, n = pair(mp, np, mr, nr)
        deliver(m, n.g.packet, 22)
        if m.g.packet:
            deliver(n, m.g.packet, 11)
        assert not m.g.invites and n.g.sends == 1
        m.g.rest = n.g.rest = True
        m.f.advance(2)
        n.f.advance(1.5)
        deliver(m, n.g.packet, 22)
        deliver(n, m.g.packet, 11)
        deliver(m, n.g.packet, 22)
        invite(n)
        assert m.g.invites == n.g.accepts == 1

    # A reply stripped of the exception cannot satisfy a relaxed challenge.
    for nr, suffix in ((True, "M"), (False, "N")):
        m, n = pair("anywhere", "anywhere", False, nr)
        deliver(m, n.g.packet, 22)
        deliver(n, m.g.packet, 11)
        reply = n.g.packet
        assert reply.startswith("F ") and suffix in reply
        deliver(m, reply.replace(suffix, ""), 22)
        deliver(m, reply + suffix, 22)
        deliver(m, reply, 99)
        assert not m.g.invites
        deliver(m, reply, 22)
        deliver(m, reply, 22)
        assert m.g.invites == 1

    for side in ("main", "navigator"):
        m, n = pair("navigator", "navigator", False, True)
        deliver(m, n.g.packet, 22)
        deliver(n, m.g.packet, 11)
        c = m if side == "main" else n
        c.f.cmd()
        c.f.click("Settings")
        c.f.click("Grouping requirements: Navigator resting")
        c.f.click("Both resting")
        deliver(m, n.g.packet, 22)
        invite(n)
        assert not (m.g.invites if side == "main" else n.g.accepts)

    m, n = pair("anywhere", "navigator", False, True)
    deliver(m, n.g.packet, 22)
    n.g.rest = False
    deliver(n, m.g.packet, 11)
    assert n.g.sends == 1
    m, n = pair("anywhere", "anywhere", False, False)
    deliver(m, n.g.packet, 22)
    n.f.fight(True)
    deliver(n, m.g.packet, 11)
    assert n.g.sends == 1 and not n.g.accepts


def automatic_group(source, main, nav):
    m, n = Client(source, saved=main), Client(source, True, nav)
    for c, hint in [(m, "Invite linked Navigators"), (n, "Request and accept")]:
        c.f.cmd()
        c.f.click("Settings")
        assert c.f.has(hint) and c.f.has("Enable on both accounts")
        c.f.click("Automatic grouping: Off")
        assert c.f.hasButton("Automatic grouping: On") and c.g.FlowNavTravelDB.settings.auto
        assert not c.g.sends and not c.g.invites and not c.g.accepts
        release = c.f.held("Automatic grouping: On")
        c.f.cmd("auto off")
        release()
        assert c.f.hasButton("Automatic grouping: Off") and not c.g.FlowNavTravelDB.settings.auto
        c.f.cmd("auto on")
        assert c.f.hasButton("Automatic grouping: On")
    # Missing APIs cannot grant consent, even if they disappear mid-click.
    off = Client(source, saved=nav, solo=True)
    off.f.cmd()
    off.f.click("Settings")
    release = off.f.held("Automatic grouping: Off")
    off.g.C_BattleNet.InviteFriend = None
    release()
    assert not off.g.FlowNavTravelDB.settings.auto and not off.g.sends

    blocked = Client(source, saved=m.save())
    blocked.g.C_BattleNet.InviteFriend = None
    blocked.f.cmd()
    blocked.f.click("Settings")
    assert blocked.f.has("Automatic grouping unavailable")
    blocked.f.click("Automatic grouping: On")
    assert not blocked.g.FlowNavTravelDB.settings.auto and not blocked.f.hasButton("Automatic grouping: Off")
    m, n = Client(source, saved=m.save(), solo=True), Client(source, True, n.save(), solo=True)
    n.f.advance(.5)
    for src, dst, sender, op in [(n, m, 22, "R"), (m, n, 11, "C"), (n, m, 22, "F")]:
        assert src.g.packet.startswith(op + " ")
        dst.f.event("BN_CHAT_MSG_ADDON", "FlowNavTI2", src.g.packet, "WHISPER", sender)
    assert m.g.invites == 1
    n.f.event("PARTY_INVITE_REQUEST", "Aster", *([None]*6), "Player-Aster")
    assert n.g.accepts == 1
    n.f.group(2)
    m.f.group(2)
    exchange(m, n)
    assert n.g.hidden == 1 and m.g.prepared()
    m.f.group(0)
    n.f.group(0)
    assert not m.g.prepared()
    reload = Client(source, True, n.save(), solo=True, reload=True)
    reload.f.advance(2)
    assert not reload.g.sends


def timing_and_loading(pair):
    # Deliver the mode change before the resync query, so query ordering
    # alone cannot protect the Navigator. Test both directions.
    for mode, delay in [("stay", 4), ("once", 5)]:
        m, n = pair()
        if mode == "once":
            m.f.cmd("stay")
            exchange(m, n)
        original = "Stay grouped" if mode == "once" else "One-shot"
        m.f.cmd(mode)
        delayed = m.g.popTravel()
        m.f.advance(delay)
        n.f.advance(delay)
        assert not m.g.prepared()
        n.receive(delayed)
        assert n.f.has(original)
        exchange(m, n)
        assert m.f.has(original) and m.g.prepared()

    # Local uptime differs across clients. Only the server clock is shared.
    m, n = pair()
    n.vm.execute("""
        local clock=GetTime
        function GetTime() return clock()+900 end
    """)
    m.f.cmd("stay")
    n.f.advance(3)
    m.f.advance(3)
    exchange(m, n)
    assert n.f.has("Stay grouped") and m.f.has("Stay grouped")

    # A local observation cannot extend the remote notice's deadline.
    for observed, delay in [(True, 155), (False, 150), (False, 149.5)]:
        m, n = pair()
        m.cast()
        notice = m.g.popTravel()
        n.g.near = False
        if observed:
            n.cast("party1")
        n.f.advance(delay)
        n.g.near = True
        n.receive(notice)
        n.f.advance(.3)
        n.f.advance(.4)
        assert not n.g.leaves and not n.g.prepared()

    # The same notification must not restart departure after leave failed.
    m, n = pair()
    n.vm.execute("C_PartyInfo.LeaveParty=function() leaves=leaves+1 return false end")
    m.cast()
    notice = m.g.popTravel()
    n.cast("party1")
    n.receive(notice)
    n.f.advance(.5)
    n.f.advance(.5)
    assert n.g.leaves == 1
    n.receive(notice)
    n.f.advance(.5)
    n.f.advance(.5)
    assert n.g.leaves == 1 and not n.g.prepared()

    for delivered in [False, True]:
        m, n = pair()
        m.cast()
        first = m.g.popTravel()
        if delivered:
            n.receive(first)
        m.f.event("PLAYER_LEAVING_WORLD")
        m.f.advance(3)
        n.f.advance(3)
        assert not m.g.prepared() and not m.g.popTravel()
        m.f.event("PLAYER_ENTERING_WORLD", False, False)
        retry = m.g.popTravel()
        assert retry == first
        n.receive(retry)
        exchange(m, n)
        assert not m.g.prepared()
        m.f.event("PLAYER_LEAVING_WORLD")
        m.f.event("PLAYER_ENTERING_WORLD", False, False)
        assert m.g.popTravel().startswith("G ") and not m.g.popTravel()
        n.f.advance(.5)
        n.f.advance(.5)
        assert n.g.leaves == 1
        n.f.group(0)
        assert "/logout" in n.g.prepared()

    # Re-entry cannot extend the original deadline or reuse another link.
    for change in ["timeout", "replacement", "unregistered", "combat"]:
        m, n = pair()
        m.cast()
        assert m.g.popTravel().startswith("L ")
        m.f.event("PLAYER_LEAVING_WORLD")
        if change == "replacement":
            m.g.replacement = "Player-Other"
        elif change == "unregistered":
            m.vm.execute("FlowNavTravelDB.characters={}")
        elif change == "combat":
            m.f.fight(True)
        else:
            m.f.advance(150)
            n.f.advance(150)
        m.f.event("PLAYER_ENTERING_WORLD", False, False)
        assert not m.g.boundTravel()
        while len(m.g.packets):
            body = m.g.popTravel()
            assert not body.startswith("L ")
            n.receive(body)
        exchange(m, n)
        if change == "timeout":
            assert m.g.prepared()
        else:
            assert not m.g.prepared()


def summon_recovery(pair):
    # Keep the original deadline through the two-minute prompt and loading.
    m, n = pair()
    m.cast()
    first = m.g.popTravel()
    assert int(first.split()[-1]) == m.g.GetServerTime() + 150
    n.receive(first)
    n.g.near = False
    m.g.bagCount = 11
    m.f.event("BAG_UPDATE_DELAYED")
    assert m.f.has("Awaiting arrival...") and m.f.has("Booty Bay")
    assert m.g.stockLabel.text == "11" and not m.g.secure.mouseEnabled
    assert not m.g.modeButton.visible(m.g.modeButton)
    m.f.cmd("show")
    m.f.cmd("stay")
    assert not m.g.boundTravel() and not m.g.prepared() and not m.g.popTravel()
    m.f.advance(2)
    assert m.g.popTravel() == first
    n.f.advance(119)
    m.f.advance(117)
    exchange(m, n)
    assert m.f.has("Awaiting arrival...") and not m.g.boundTravel()
    m.f.event("PLAYER_LEAVING_WORLD")
    m.f.advance(25)
    n.f.advance(25)
    m.f.event("PLAYER_ENTERING_WORLD", False, False)
    assert m.g.popTravel() == first
    exchange(m, n)
    assert not m.g.boundTravel() and not n.g.leaves
    n.g.near = True
    n.f.advance(.5)
    assert not n.g.leaves
    n.f.advance(.5)
    assert n.g.leaves == 1

    # A cancellation or a lost arrival signal must not leave the Main stuck.
    # Even after a loading retry consumed the notice, recover only on fresh state.
    for loading, stock in [(False, 1), (True, 0)]:
        m, n = pair()
        n.g.near = False
        m.cast()
        exchange(m, n)
        if loading:
            m.f.event("PLAYER_LEAVING_WORLD")
            m.f.event("PLAYER_ENTERING_WORLD", False, False)
            exchange(m, n)
        n.f.advance(149)
        m.f.advance(149)
        exchange(m, n)
        assert m.f.has("Awaiting arrival...") and not m.g.boundTravel()
        m.g.bagCount = stock
        n.f.advance(1)
        m.f.advance(1)
        assert not n.g.leaves and not n.g.prepared()
        assert not m.g.prepared() and not m.g.boundTravel()
        exchange(m, n)
        assert not m.f.has("Awaiting arrival...")
        assert m.f.has("Liminal Passage" if stock else "No scrolls")
        assert bool(m.g.boundTravel()) == bool(stock)
        assert m.g.readyMessages == 1
        if stock:
            n.g.near = True
            m.cast(guid="next-trip")
            exchange(m, n)
            n.f.advance(.5)
            n.f.advance(.5)
            assert n.g.leaves == 1

    # A pending prompt blocks even a nearby pair. None after Pending cannot
    # distinguish cancellation from acceptance. Declined vetoes the whole wait.
    for final in (0, 2, 3):
        m, n = pair()
        n.vm.execute("""
            C_IncomingSummon = {IncomingSummonStatus=function(unit)
                assert(unit=="party1")
                return summonStatus
            end}
        """)
        n.g.summonStatus = 1
        m.cast()
        exchange(m, n)
        n.f.advance(.5)
        n.f.advance(.5)
        assert not n.g.leaves
        n.g.summonStatus = final
        n.g.near = False
        n.f.event("INCOMING_SUMMON_CHANGED", "party1")
        n.g.summonStatus = 0
        n.g.near = True
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == (1 if final == 2 else 0)
        if final != 2:
            if final == 3:
                # Even a later unrelated acceptance cannot undo a decline.
                n.g.summonStatus = 2
                n.f.advance(.5)
                n.f.advance(.5)
                assert not n.g.leaves
            n.f.advance(150)
            assert not n.g.leaves and not n.g.prepared()

    # Pending can interrupt two otherwise consecutive proximity checks.
    # A restricted API must neither authorize departure nor drop the route.
    m, n = pair()
    m.cast()
    exchange(m, n)
    n.f.advance(.5)
    n.vm.execute("C_IncomingSummon={IncomingSummonStatus=function() return value end}")
    n.g.value = 1
    n.f.event("INCOMING_SUMMON_CHANGED", "party1")
    n.g.value = 2
    n.f.event("INCOMING_SUMMON_CHANGED", "party1")
    n.f.advance(.5)
    assert not n.g.leaves
    n.g.value = n.f.secret
    n.f.advance(.5)
    n.g.value = 0
    n.f.advance(.5)
    assert not n.g.leaves
    n.f.advance(.5)
    assert n.g.leaves == 1


def mode_switch_races(pair):
    def stays(n):
        n.f.advance(.5)
        n.f.advance(.5)
        assert not n.g.leaves and not n.g.prepared()
        assert not n.f.has("Awaiting arrival...") and n.g.navButton.mouseEnabled

    # Stay -> One-shot, with the update either side of cast success.
    for before_success in (False, True):
        m, n = pair(activate=False)
        m.f.cmd("stay")
        exchange(m, n)
        assert m.f.has("Stay grouped") and m.g.boundTravel()
        n.f.cmd("once")
        if before_success:
            exchange(m, n)
        m.cast()
        assert not m.g.popTravel()
        n.cast("party1")
        exchange(m, n)
        stays(n)
        assert m.f.has("One-shot") and m.g.boundTravel()

    # One-shot -> Stay. The mode update can arrive after the rejected notice.
    m, n = pair()
    n.f.cmd("stay")
    m.cast()
    notice = m.g.popTravel()
    assert notice.startswith("L ") and not m.g.boundTravel()
    n.receive(notice)
    n.cast("party1")
    exchange(m, n)
    assert m.f.has("Stay grouped") and m.g.boundTravel()
    m.f.advance(2)
    assert not m.g.popTravel()
    stays(n)

    # Delayed/reordered state and both notice copies across a round trip.
    m, n = pair()
    m.cast()
    first = m.g.popTravel()
    m.f.advance(2)
    retry = m.g.popTravel()
    assert retry == first
    n.f.cmd("stay")
    stale = n.g.popTravel()
    n.f.cmd("once")
    m.receive(n.g.popTravel())
    m.receive(stale)
    assert m.f.has("One-shot") and m.g.boundTravel()
    n.receive(retry)
    n.cast("party1")
    n.receive(first)
    stays(n)
    # A fresh agreed trip still succeeds with only the retry delivered.
    m.cast(guid="fresh")
    fresh = m.g.popTravel()
    n.cast("party1", guid="fresh")
    stays(n)
    m.f.advance(2)
    assert m.g.popTravel() == fresh
    n.receive(fresh)
    n.f.advance(.5)
    assert not n.g.leaves
    n.f.advance(.5)
    assert n.g.leaves == 1


def diagnostic_summary(m, cmd="probe"):
    m.vm.execute("logs={} function print(s) logs[#logs+1]=s end")
    m.f.cmd(cmd)
    return m.vm.eval('table.concat(logs, " ")')


def journey_diagnostics(source, pair):
    def setup(stay=False):
        m, n = pair(activate=False)
        if stay:
            m.f.cmd("stay")
            exchange(m, n)
        m.vm.execute("""
            reads, here, there = 0, 10, 20
            C_Map = {
                GetBestMapForUnit=function(u)
                    reads=reads+1
                    if u=="party1" then return there end
                    return here
                end,
                GetPlayerMapPosition=function(map,u)
                    return {GetXY=function() return .1,.2 end}
                end,
                GetWorldPosFromMapPos=function(map,p)
                    return map,{GetXY=function() return 100,200 end}
                end
            }
            C_IncomingSummon={IncomingSummonStatus=function(unit)
                assert(unit=="player")
                return summon
            end}
        """)
        return m, n

    summary = diagnostic_summary

    no_route_savings(setup, summary)

    for stay in (False, True):
        m, n = setup(stay)
        before = m.save()
        assert "diagnostics off" in summary(m)
        assert m.g.reads == 0
        assert "map 10 to map 20 (cross-continent)" in summary(m, "probe on")
        assert m.save() == before and not m.g.popTravel()
        m.g.here = 11
        assert m.g.boundTravel()
        m.f.advance(.5)
        assert m.g.boundTravel()
        m.cast()
        m.cast()
        exchange(m, n)
        m.g.summon = 2
        m.f.event("INCOMING_SUMMON_CHANGED", "party1")
        m.f.event("PLAYER_LEAVING_WORLD")
        n.f.advance(.5)
        n.f.advance(.5)
        assert n.g.leaves == int(not stay)
        if not stay:
            m.f.group(0)
        m.f.advance(4)
        m.g.here = 20
        m.f.event("PLAYER_ENTERING_WORLD", False, False)
        assert "waiting for arrival" in summary(m)
        m.f.advance(.5)
        result = summary(m)
        assert ("Stay grouped" if stay else "One-shot") in result
        assert "First report: map 10" in result and "Click: map 11" in result
        assert "Destination match" in result and "summon: accepted" in result
        assert "world transition: 4.00s" in result and "sample 4.50s" in result, result
        saved = m.save()
        assert len(saved["FlowNavTravelHistory"]["mains"]["Player-Aster"]["rows"]) == 1
        assert "diagnostics off" in summary(Client(source, saved=saved, solo=True, reload=True))
        if stay:
            exchange(m, n)
            m.g.there = 30
            assert m.g.boundTravel()
            m.cast(guid="second")
            m.g.here = 30
            m.f.advance(.5)
            m.f.advance(.5)
            result = summary(m)
            assert "Click: map 20 to map 30" in result and "transition: unobserved" in result
        assert "cleared" in summary(m, "probe off")
        assert "Destination match" not in summary(m)

    for fault in ("restricted", "missing", "throw", "nearby", "declined", "timeout", "clock",
                  "combat", "off", "wrong", "multiple"):
        m, n = setup()
        if fault == "restricted":
            m.g.there = m.f.secret
        elif fault == "missing":
            m.g.C_Map = None
        elif fault == "throw":
            m.vm.execute('C_Map.GetWorldPosFromMapPos=function() error("blocked") end')
        elif fault == "nearby":
            m.g.here = 20
        m.f.cmd("probe on")
        assert m.g.boundTravel()
        m.cast()
        exchange(m, n)
        assert n.f.has("Awaiting arrival...")
        if fault == "declined":
            m.g.summon = 3
            m.f.event("INCOMING_SUMMON_CHANGED")
            assert "Summon declined" in summary(m)
        elif fault == "timeout":
            m.f.advance(151)
            assert "Timed out" in summary(m)
        elif fault == "combat":
            m.f.fight(True)
            m.f.fight(False)
            assert "Interrupted" in summary(m)
        elif fault == "off":
            assert "cleared" in summary(m, "probe off")
            reads = m.g.reads
            m.f.advance(1)
            assert m.g.reads > reads and "diagnostics off" in summary(m)  # Arrival still tracked.
        else:
            m.f.event("PLAYER_LEAVING_WORLD")
            m.g.here = 30 if fault == "wrong" else 20
            if fault == "clock":
                m.vm.execute("local s=GetServerTime; GetServerTime=function() return s()+6 end")
            m.f.event("PLAYER_ENTERING_WORLD", False, False)
            if fault == "multiple":
                m.f.event("PLAYER_LEAVING_WORLD")
                m.f.event("PLAYER_ENTERING_WORLD", False, False)
            m.f.advance(3.1)
            result = summary(m)
            if fault == "clock":
                assert "clock mismatch" in result
            elif fault == "multiple":
                assert "Multiple world transitions" in result
            else:
                assert "Destination match" not in result
                assert "inconclusive" in result or "Position unavailable" in result, result
        assert m.save()["FlowNavTravelHistory"]["mains"]["Player-Aster"]["total"]["oneShot"] == 1


def taxi_map(client, origin=6, target=3276, map_id=1415):
    client.vm.execute("""
        local origin,target,map=...
        scanReads=0
        kinds={"CURRENT","REACHABLE","DISTANT","NONE"}
        nodes={{slotIndex=2,nodeID=target},{slotIndex=1,nodeID=origin},
               {slotIndex=3,nodeID=67,state=1},{nodeID=19,state=1}}
        function GetTaxiMapID() return map end
        function NumTaxiNodes() return #kinds end
        function TaxiNodeGetType(slot) return kinds[slot] end
        C_TaxiMap=C_TaxiMap or {}
        function C_TaxiMap.GetAllTaxiNodes(id)
            assert(id==map)
            scanReads=scanReads+1
            return nodes
        end
    """, origin, target, map_id)


def flight_discovery(source, main, nav):
    key = "FlowNavTravelFlights"
    for client in (Client(source, True, nav, solo=True), Client(source, solo=True)):
        taxi_map(client)
        client.f.event("TAXIMAP_OPENED")
        assert client.g.scanReads == 0 and client.g[key] is None

    m = Client(source, saved=main, solo=True)
    taxi_map(m)
    before = m.save()
    m.f.event("TAXI_NODE_STATUS_CHANGED")
    assert m.g.scanReads == 0
    m.f.event("TAXIMAP_OPENED")
    m.f.event("TAXI_NODE_STATUS_CHANGED")
    m.f.event("TAXIMAP_CLOSED")
    expected = dict(version=1, points={6: 1415, 3276: 1415},
                    routes={6: {3276: True, 67: False}}, last=6)
    assert m.save() == {**before, key: expected}
    assert not m.g.sends and not m.g.invites
    for failure in ("nodes[1].slotIndex=nil", "nodes[1].slotIndex=1", "nodes[1].nodeID=27",
                    "kinds[2]='CURRENT'", "kinds[1]='NONE'", "nodes[1].nodeID=-1",
                    "function TaxiNodeGetType() error('unreadable') end"):
        taxi_map(m, 27, 38, 1414)
        m.vm.execute(failure)
        m.f.event("TAXIMAP_OPENED")
        m.f.event("TAXIMAP_CLOSED")
        m.f.advance(.5)
        assert m.g.scanReads == 1 and m.save()[key] == expected, (failure, m.g.scanReads, m.save()[key])

    taxi_map(m, 27, 38, 1414)
    m.vm.execute("kinds[1]='NONE'")
    m.f.event("TAXIMAP_OPENED")
    m.vm.execute("kinds[1]='CURRENT'")
    m.f.advance(.5)
    m.f.advance(.5)
    assert m.g.scanReads == 2
    saved = m.save()
    assert saved[key]["points"] == {6: 1415, 3276: 1415, 27: 1414, 38: 1414}
    assert saved[key]["routes"][6] == expected["routes"][6]
    restored = Client(source, saved=saved, solo=True, reload=True)
    assert restored.save()[key] == saved[key]
    saved[key]["points"].update({3276: 1463, 71: 1463, 99: 9999})
    restored = Client(source, saved=saved, solo=True, reload=True)
    assert "Kalimdor: 2 / Eastern Kingdoms: 3 / Other: 1" in diagnostic_summary(restored, "flights")
    assert restored.save()[key] == saved[key]
    del saved[key]
    assert Client(source, saved=saved, solo=True).g[key] is None
    saved[key] = {"version": 9}
    other = Client(source, saved=saved, solo=True)
    taxi_map(other)
    other.f.event("TAXIMAP_OPENED")
    assert other.save()[key] == saved[key]


def calibration(source, main, nav):
    key = "FlowNavTravelLearning"

    def client(saved=main, navigator=False):
        m = Client(source, navigator, saved=saved, solo=True)
        taxi_map(m)
        m.vm.execute("""
            function hooksecurefunc(name,fn)
                assert(name=="TakeTaxiNode" and not post)
                post=fn
            end
            function GetNumRoutes(slot) return direct and 1 or 2 end
            function TaxiGetNodeSlot(slot,i,start)
                if direct then return start and 1 or 2 end
                if i==1 then return start and 1 or 3 end
                return start and (broken and 1 or 3) or 2
            end
            C_SpellBook={IsSpellKnown=function(id) assert(id==1225490) return perk==true end}
            local function pos(x) return {GetXY=function() return x,.5 end} end
            C_TaxiMap.GetTaxiNodesForMap=function(map)
                assert(map==1415)
                return {{nodeID=3276,position=pos(.8)}}
            end
            C_Map={GetBestMapForUnit=function() return 2548 end,
                GetPlayerMapPosition=function() return pos(wrong and .1 or .8) end,
                GetWorldPosFromMapPos=function(map,p) return 0,pos(p:GetXY()*10000) end}
            function UnitOnTaxi() return taxi==true end
            function IsMounted() return mounted==true end
            function IsFlying() return flying==true end
            function IsSwimming() return swimming==true end
            function IsFalling() return falling==true end
            function UnitInVehicle() return vehicle==true end
            function GetUnitSpeed() return speed or 14,14 end
        """)
        return m

    def fly(m, seconds=12, cancel=None):
        m.f.event("TAXIMAP_OPENED")
        m.f.event("TAXIMAP_CLOSED")
        m.g.post(2)
        m.g.taxi = True
        m.f.advance(.5)
        if cancel:
            cancel(m)
        for _ in range(seconds-1):
            m.f.advance(1)
        m.g.taxi = False
        m.f.advance(1)
        for _ in range(3):
            m.f.advance(1)

    m = client()
    before = m.save()
    fly(m)
    assert "base / 1 sample " in diagnostic_summary(m, "flights")
    fly(m, 13)
    saved = m.save()
    assert saved[key]["times"]["6>3276"] == {"path": "6>67>3276", "base": {1: 12, 2: 13}}, saved[key]
    assert before["FlowNavTravelHistory"] == saved["FlowNavTravelHistory"]
    assert not m.g.sends and not m.g.invites
    m = client(saved)
    assert m.save()[key] == saved[key]
    assert "Timed itineraries: 1 / consistent at current speed: 1" in diagnostic_summary(m, "flights")
    m.g.perk = True
    fly(m, 10)
    assert m.save()[key]["times"]["6>3276"]["perk"] == {1: 10}
    m.g.direct = True
    fly(m, 11)
    assert m.save()[key]["times"]["6>3276"] == {"path": "6>3276", "perk": {1: 11}}
    for cancel in (lambda c: c.f.event("PLAYER_DEAD"), lambda c: c.f.event("PLAYER_LEAVING_WORLD"),
                   lambda c: c.f.advance(4), lambda c: setattr(c.g, "wrong", True),
                   lambda c: setattr(c.g, "perk", True)):
        m = client()
        fly(m, cancel=cancel)
        assert not m.save()[key]["times"]
    m = client()
    m.g.broken = True
    fly(m)
    assert not m.save()[key]["times"]
    m = client()
    m.f.event("TAXIMAP_OPENED")
    m.g.post(2)
    m.f.event("TAXIMAP_CLOSED")
    for _ in range(10):
        m.f.advance(1)
    assert not m.save()[key]["times"]
    for flag in ("flying", "swimming", "vehicle", "falling", "taxi"):
        m = client()
        m.g.mounted = True
        m.g[flag] = True
        for _ in range(7):
            m.f.advance(.5)
        assert m.g[key] is None
    m = client()
    m.g.mounted, m.g.speed = True, 0
    for _ in range(7):
        m.f.advance(.5)
    assert m.g[key] is None
    m.g.speed = 14
    for _ in range(7):
        m.g.mounted = True
        for _ in range(10):
            m.f.advance(.5)
        m.g.mounted = False
        m.f.advance(.5)
    assert m.save()[key]["samples"]["mount"] == dict.fromkeys(range(1, 6), 14)
    n = client(nav, True)
    n.g.mounted = True
    n.f.event("TAXIMAP_OPENED")
    for _ in range(6):
        n.f.advance(.5)
    assert n.g.post is None and n.g[key] is None


def no_route_savings(setup, summary):
    """A real cast still counts. Neither horizontal proximity nor SPF proves a route."""
    for provider in (False, True):
        for elevation in (0, 1000):
            m, n = setup(True)
            m.vm.execute((HERE / "estimate_frames.lua").read_bytes())
            m.g.there, m.g.offset = 10, .63  # 700 yd horizontally
            m.vm.execute("""
                local rise=...
                function UnitPosition(unit)
                    if unit=="party1" then return 8000,2000,rise,10 end
                    return 7300,2000,0,10
                end
                function GetUnitSpeed() return 0,7 end
            """, elevation)
            if provider:
                m.g.provider()
                m.vm.execute("""
                    local prior={peer="Player-Lyra",once=true,time=1700000000,
                        timing={source="spf",route=120000,elapsed=6000}}
                    FlowNavTravelHistory={version=1,mains={["Player-Aster"]={
                        rows={prior},limit=100,peers={["Player-Lyra"]={oneShot=1,stayGrouped=0}},
                        total={oneShot=1,stayGrouped=0},timing={n=1,route=120000,elapsed=6000}}}}
                """)
                old = m.save()["FlowNavTravelHistory"]["mains"]["Player-Aster"]
            m.f.advance(.5)
            mode = m.g.modeButton
            assert mode.detail.text == "Stay grouped" and mode.saving is None and mode.clock is None
            for cmd in ("estimate", "estimate detail", "estimate last", "estimate off"):
                assert "Time estimates unavailable. Terrain cannot be verified." in summary(m, cmd)
            assert m.g.boundTravel()
            m.cast()
            m.cast()
            m.g.summon = 2
            m.f.event("INCOMING_SUMMON_CHANGED")
            m.g.offset = .7
            m.f.advance(6)
            m.f.advance(.5)
            saved = m.save()
            h = saved["FlowNavTravelHistory"]["mains"]["Player-Aster"]
            assert h["total"] == dict(oneShot=int(provider), stayGrouped=1)
            assert "timing" not in h["rows"][1]
            if provider:
                assert h["timing"] == old["timing"] and h["rows"][2] == old["rows"][1]
            else:
                assert "timing" not in h
            assert saved["FlowNavTravelLearning"]["samples"]["localTrip"][1] == 6
            assert m.g.requests == 0 and m.g.details is None
            m.f.cmd()
            m.f.click("Settings")
            m.f.click("Travel")
            assert not m.f.has("Estimated time saved")


def cast_history(source, pair):
    key = "FlowNavTravelHistory"
    me, peer = "Player-Aster", "Player-Lyra"
    m, n = pair(activate=False)
    m.cast(guid="outside")
    assert m.g[key] is None
    m, n = pair()
    m.cast("party1")
    m.cast(spell=1)
    n.cast()
    assert m.g[key] is None and n.g[key] is None
    m.vm.execute('function GetZoneText() return "After loading" end')
    n.g.location = "New report"
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    m.cast()
    m.cast()
    saved = m.save()
    first = saved[key]["mains"][me]
    assert first["rows"] == {1: dict(time=m.g.GetServerTime(), peer=peer, once=True,
                                    origin="Stranglethorn Vale", destination="Booty Bay")}
    assert first["total"] == dict(oneShot=1, stayGrouped=0)
    assert first["peers"][peer] == dict(name="Lyra", oneShot=1, stayGrouped=0)
    exchange(m, n)
    assert n.f.has("Awaiting arrival...") and n.g[key] is None
    old = Client(source, saved=saved, solo=True, reload=True)
    assert old.save()[key] == saved[key]
    old.f.cmd()
    old.f.click("Manage")
    old.f.click("Remove registration")
    old.f.click("Remove")
    assert old.save()[key] == saved[key]

    m, n = pair(activate=False)
    m.g[key] = m.vm.table_from(saved[key], recursive=True)
    m.g[key].mains["other"] = m.vm.table_from(dict(untouched=True))
    m.f.cmd("stay")
    exchange(m, n)
    n.g.location = "A longer location than the panel can display"
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    m.vm.execute('function GetZoneText() error("unavailable") end')
    for i in range(102):
        assert m.g.boundTravel()
        m.cast(guid=f"cast-{i}")
    assert m.g.boundTravel()
    m.cast(guid="cast-0")
    assert not m.g.popTravel()
    history = m.save()[key]["mains"]
    assert history["other"] == dict(untouched=True)
    h = history[me]
    assert h["total"] == dict(oneShot=1, stayGrouped=102)
    assert h["peers"][peer]["stayGrouped"] == 102
    assert len(h["rows"]) == h["limit"] == 100
    assert h["rows"][1]["destination"] == n.g.location
    assert all(not row["once"] and "origin" not in row for row in h["rows"].values())
    n.g.location = "Everlook"
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    m.g[key].mains[me].limit = 50
    assert m.g.prepared()
    m.cast(guid="shorter")
    h = m.save()[key]["mains"][me]
    assert len(h["rows"]) == 50 and h["total"]["stayGrouped"] == 103
    assert h["rows"][1]["destination"] == "Everlook" and h["rows"][2] == history[me]["rows"][1]
    for limit in (250, 500):
        m.g[key].mains[me].limit = limit
        assert m.g.boundTravel()
        m.cast(guid=f"longer-{limit}")
    assert len(m.g[key].mains[me].rows) == 52
    m, n = pair()
    m.f.advance(13)
    m.cast()
    assert m.g[key] is None
    m, n = pair(activate=False)
    n.g.location = ""
    n.vm.execute('function GetZoneText() return "" end')
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    assert m.g.prepared()
    m.cast()
    assert "destination" not in m.save()[key]["mains"][me]["rows"][1]
    for bad in (dict(version=99, mains={}), dict(version=1, mains={me: dict(rows=False)})):
        m, n = pair()
        m.g[key] = m.vm.table_from(bad, recursive=True)
        m.cast()
        exchange(m, n)
        assert m.save()[key] == bad and n.f.has("Awaiting arrival...")
    m, n = pair()
    m.g.replacement = "Player-Other"
    m.cast()
    assert m.g[key] is None


def statistics_overview(source, pair):
    key = "FlowNavTravelHistory"
    me, peer = "Player-Aster", "Player-Lyra"
    m, n = pair(activate=False)
    m.f.cmd()
    n.f.cmd()
    assert not n.f.hasButton("Statistics")
    m.f.click("Statistics")
    assert m.f.has("Journeys") and m.f.has("No journeys recorded") and m.g[key] is None
    assert not m.f.hasButton("Estimated time saved")
    assert m.g.boundTravel()
    m.cast()
    m.f.advance(.2)
    assert m.f.has("Travel history") and m.f.has("Booty Bay")
    assert not m.f.has("0 of 1") and m.f.has("Journeys")
    assert not m.f.hasButton("Journey details 1")
    assert m.f.has("0%") and not m.f.has("No journeys recorded")
    save = m.save()
    removed = Client(source, saved=save, solo=True)
    removed.f.cmd()
    removed.f.click("Manage")
    removed.f.click("Remove registration")
    removed.f.click("Remove")
    removed.f.click("Statistics")
    assert removed.f.has("Lyra") and removed.f.has("Booty Bay")
    assert removed.save()[key] == save[key]

    h = save[key]["mains"][me]
    h.update(limit=500, total=dict(oneShot=600, stayGrouped=200))
    h["peers"] = {peer: dict(name="Oldname", oneShot=350, stayGrouped=50),
                  "former": dict(name="Alder", oneShot=200, stayGrouped=100),
                  "other": dict(name="Willow", oneShot=50, stayGrouped=50)}
    h["rows"] = {i: dict(peer=peer if i % 2 else "former", once=i % 4 != 0, time=1700000000-i,
                         origin="Long zone " * 9 if i == 1 else "Origin",
                         destination="Last place" if i == 500 else f"Place {i}")
                 for i in range(1, 501)}
    for width in ("narrow", "standard", "wide"):
        save[SAVES[3]]["windowWidth"] = width
        c = Client(source, saved=save, solo=True)
        c.vm.execute("""
            local f=...
            function date(fmt,t)
                assert(fmt=="%Y-%m-%d\\n%H:%M")
                return "2023-11-14\\n22:13"
            end
            f.cmd()
            local before=#f.objects
            local methods=getmetatable(f.button("Statistics")).__index
            local height,calls=methods.GetStringHeight,0
            methods.GetStringHeight=function(o)
                calls=calls+1
                return height(o)
            end
            f.click("Statistics")
            methods.GetStringHeight=height
            assert(calls<800,"500-row height calls: "..calls)
            assert(f.has("800") and f.has("600") and f.has("200"))
            assert(f.has("75%") and f.has("25%") and f.has("500"))
            local bars,split,frame={},{},f.seen("Top Navigators").parent
            for _,o in ipairs(f.objects) do
                if o.parent==frame and o:visible() and o.color and o.color[1]==.38 and o.height==7 then
                    bars[#bars+1]=o.width
                elseif o.parent==frame and o:visible() and o.color and o.height==9 then
                    if o.color[1]==.38 then split.once=o.width end
                    if o.color[1]==.94 then split.stay=o.width end
                end
            end
            assert(#bars==3 and bars[2]==bars[1]*.75 and bars[3]==bars[1]*.25,table.concat(bars,","))
            assert(split.stay>0 and split.once==split.stay*3)
            assert(f.has("Lyra") and not f.has("Oldname") and f.has("Alder") and f.has("Willow"))
            assert(f.has("2023-11-14") and f.has("Top Navigators"))
            local first=f.seen("Long zone")
            local page=first.parent.parent
            local last=f.seen("Place 1")
            assert(first.y==last.y and last.x+last.width<=page.width)
            assert(f.seen("Place 2").y>=first.y+first:GetStringHeight())
            assert(page.range>0 and not f.has("Last place"))
            page:fire("OnMouseWheel",-10000)
            assert(f.has("Last place") and not f.has("Long zone"))
            assert(f.has("Top Navigators") and page.scroll==page.range)
            assert(#f.objects-before<180)
            f.click("Settings")
            assert(not f.has("Last place") and not f.has("Top Navigators"))
            f.click("Statistics")
            assert(f.has("Last place"))
            page:fire("OnMouseWheel",10000)
            assert(f.has("Long zone") and page.scroll==0)
            f.click("Navigators")
            assert(f.hasButton("Manage") and not f.has("Travel history"))
        """, c.f)
        assert c.save()[key] == save[key]

    h["peers"]["former"].update(oneShot=300)
    h["total"]["oneShot"] = 700
    h["rows"][1]["origin"] = "|cffffffffinvalid"
    c = Client(source, saved=save, solo=True)
    c.f.cmd()
    c.f.click("Statistics")
    assert c.f.has("2 tied") and not c.f.has("invalid") and c.f.has("Unknown")
    for bad in (dict(version=99, mains={}), dict(version=1, mains={me: dict(rows=False)})):
        save[key] = bad
        c = Client(source, saved=save, solo=True)
        c.f.cmd()
        c.f.click("Statistics")
        assert c.f.has("Travel history unavailable") and c.save()[key] == bad


def history_controls(source, pair):
    key, me, peer = "FlowNavTravelHistory", "Player-Aster", "Player-Lyra"
    m, n = pair(activate=False)
    n.f.cmd()
    n.f.click("Settings")
    assert not n.f.hasButton("Travel history")
    m.f.cmd()
    m.f.click("Settings")
    m.f.click("Travel history")
    assert m.f.has("No journeys yet") and m.g[key] is None
    m.f.click("History retention: 100 entries")
    m.f.click("500 entries")
    saved = m.save()
    assert saved[key]["mains"][me]["limit"] == 500
    saved[key]["mains"]["other"] = dict(untouched=True)
    h = saved[key]["mains"][me]
    h.update(total=dict(oneShot=130, stayGrouped=70), peers={
        peer: dict(name="Old", oneShot=90, stayGrouped=0),
        "two": dict(name="Alder", oneShot=0, stayGrouped=70),
        "three": dict(name="Willow", oneShot=30, stayGrouped=0),
        "four": dict(name="Delta", oneShot=10, stayGrouped=0)})
    h["rows"] = {i: dict(peer=peer if i % 2 else "two", once=i % 2 == 1, time=1700000000-i,
                         origin="Long zone", destination="Booty Bay" if i <= 8 else f"Place {i}")
                 for i in range(1, 121)}
    h["timing"] = dict(n=2,route=4000500,elapsed=10000)
    h["rows"][1]["timing"] = dict(source="spf",route=300500,elapsed=5000)
    h["rows"][120]["timing"] = dict(source="learned",route=3700000,elapsed=5000)
    for width in ("wide", "standard", "narrow"):
        saved[SAVES[3]]["windowWidth"] = width
        c = Client(source, saved=saved, solo=True)
        c.f.cmd()
        c.vm.execute("""
            local f=...
            local page=f.button("Manage").parent.parent
            f.click("Statistics")
            assert(f.has("200") and not f.has("~1h 06m"))
            assert(not f.hasButton("Estimated time saved") and not f.has("Est. saved"))
            assert(not f.hasButton("Journey details 1") and not f.has("~4m 56s"))
            local box
            for _,o in ipairs(f.objects) do if o.kind=="EditBox" and o:visible() then box=o end end
            local function search(q)
                box.text=q
                box:fire("OnTextChanged",true)
            end
            page:fire("OnMouseWheel",-4)
            local before=page.scroll
            search("BaY")
            assert(f.has("200") and not f.has("~1h 06m"))
            assert(page.scroll==0 and f.has("8/120") and f.has("Booty |cffffce80Bay|r"))
            f.click("Filter by Lyra")
            assert(f.has("4/120") and f.hasButton("Lyra") and f.has("200") and f.has("65%"))
            f.click("Filter by Lyra")
            assert(f.has("8/120") and f.hasButton("All Navigators"))
            f.click("All Navigators")
            f.click("Delta")
            assert(f.has("0/120") and f.has("No matching journeys"))
            f.click("Clear")
            assert(f.has("No saved journeys"))
            f.click("Delta")
            f.click("Alder")
            assert(f.has("60/120") and f.has("Stay grouped"))
            search("Lyra")
            assert(f.has("No matching journeys"))
            search("stay")
            assert(f.has("|cffffce80Stay|r grouped"))
            f.click("Guide")
            f.click("Statistics")
            assert(box.text=="stay" and f.hasButton("Alder"))
            f.click("Clear")
            f.click("Filter by Alder")
            assert(page.scroll==before)
            search("long zone")
            assert(f.has("|cffffce80Long zone|r"))
            search(".*")
            assert(f.has("No matching journeys"))
            f.click("Clear")
        """, c.f)
        assert c.save()[key] == saved[key]
    c.f.click("Settings")
    c.f.click("Travel history")
    c.f.click("History retention: 500 entries")
    c.f.click("250 entries")
    c.f.click("History retention: 250 entries")
    c.f.click("50 entries")
    assert c.f.has("remove 70 older") and c.g[key].mains[me].limit == 250
    c.f.click("Cancel")
    assert len(c.g[key].mains[me].rows) == 120
    c.f.click("History retention: 250 entries")
    c.f.click("50 entries")
    c.f.click("Remove older")
    result = c.save()
    new = result[key]["mains"][me]
    assert new["limit"] == 50 and new["rows"] == {i: h["rows"][i] for i in range(1, 51)}
    assert new["peers"] == h["peers"] and new["total"] == h["total"]
    assert new["timing"] == h["timing"]  # The second measured row was trimmed.
    c = Client(source, saved=result, solo=True, reload=True)
    c.f.cmd()
    c.f.click("Statistics")
    assert c.f.has("200") and not c.f.has("~1h 06m")
    c.f.click("Settings")
    c.f.click("Travel history")
    assert c.f.hasButton("History retention: 50 entries")
    c.f.click("Reset statistics")
    stale = c.f.held("Confirm reset")
    c.f.click("Cancel")
    c.f.click("Reset statistics")
    stale()
    assert c.f.has("clear all 200 journeys") and c.save()[key] == result[key]
    c.f.click("Guide")
    c.f.click("Settings")
    assert not c.f.hasButton("Confirm reset")
    before = c.save()
    c.f.click("Reset statistics")
    c.f.click("Confirm reset")
    after = c.save()
    assert after[key]["mains"][me] == dict(limit=50, rows={}, peers={}, total=dict(oneShot=0, stayGrouped=0))
    assert after[key]["mains"]["other"] == dict(untouched=True)
    assert all(after[k] == before[k] for k in before if k != key)
    c.f.click("Statistics")
    assert c.f.has("No journeys recorded")

    # A new cast between review and release invalidates the consent.
    m.g[key] = m.vm.table_from(saved[key], recursive=True)
    m.f.event("PORTRAITS_UPDATED")
    m.f.click("Reset statistics")
    release = m.f.held("Confirm reset")
    assert m.g.prepared()
    m.cast()
    release()
    assert m.g[key].mains[me].total.oneShot == 131
    assert not m.f.hasButton("Confirm reset")


def activation_races(pair):
    # Each successful prepared()/boundTravel() inspection fires PreClick.
    # A later click must not overwrite the Stay activation. Also rebuild
    # an unchanged One-shot route to isolate the Main's route token check.
    for scenario in ("second-click", "rebind", "rebind-click", "same-mode", "gap"):
        m, n = pair(activate=False)
        if scenario != "same-mode":
            m.f.cmd("stay")
            exchange(m, n)
            assert m.f.has("Stay grouped")
        assert m.g.boundTravel()
        n.f.cmd("once")
        exchange(m, n)
        assert m.f.has("One-shot")
        if scenario != "second-click":
            m.f.fight(True)
            if scenario == "gap":
                m.cast(guid="original")
            m.f.fight(False)
            exchange(m, n)
            assert m.f.has("Liminal Passage")
        if scenario in ("second-click", "rebind-click"):
            assert m.g.prepared()
        m.cast(spell=1, guid="unrelated")
        m.cast(guid="original")
        m.cast(guid="original")
        assert m.g.FlowNavTravelHistory is None
        assert not m.g.popTravel() and not m.f.has("Awaiting arrival...")
        n.cast("party1", guid="original")
        m.f.advance(2)
        assert not m.g.popTravel()
        n.f.advance(1)
        n.f.advance(1)
        assert not n.g.leaves and not n.g.prepared() and n.g.navButton.mouseEnabled

        # Equivalent presses on the fresh route must still allow one trip.
        assert m.g.boundTravel() and m.g.prepared()
        m.cast(guid="fresh")
        exchange(m, n)
        assert n.f.has("Awaiting arrival...")
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == 1


def unfinished_activation(pair):
    def wait(m, n, seconds):
        for _ in range(seconds):
            m.f.advance(1)
            n.f.advance(1)
            exchange(m, n)

    # A combat reset changes the Main token. A fresh click after a quiet
    # interval must use the new route and the new location exactly once.
    for delay in (12, 200):
        m, n = pair()
        m.f.fight(True)
        m.f.fight(False)
        n.g.location = "Everlook"
        exchange(m, n)
        wait(m, n, delay)
        assert not n.g.leaves and m.g.FlowNavTravelHistory is None
        assert m.g.boundTravel() and m.g.prepared()
        m.cast(guid="retry")
        m.cast(guid="retry")
        history = m.save()["FlowNavTravelHistory"]["mains"]["Player-Aster"]
        assert history["total"] == dict(oneShot=1, stayGrouped=0)
        assert history["rows"][1]["destination"] == "Everlook"
        notice = m.g.popTravel()
        assert notice and notice.startswith("L ") and not m.g.popTravel()
        n.receive(notice)
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == 1

    # A second press restarts the quiet interval. Delayed successes on a
    # different route must stay blocked, even after a state refresh.
    for clicks in ((), (11,), (11, 2)):
        m, n = pair()
        m.f.fight(True)
        m.f.fight(False)
        exchange(m, n)
        for seconds in clicks:
            wait(m, n, seconds)
            assert m.g.prepared()
        if not clicks:
            wait(m, n, 20)
        m.cast(guid="old")
        assert not m.g.popTravel() and m.g.FlowNavTravelHistory is None
        assert not n.g.leaves

    # An ambiguous click with no success also expires. Preserve the new
    # Navigator mode without sending a One-shot departure notice.
    m, n = pair()
    n.f.cmd("stay")
    exchange(m, n)
    assert m.g.prepared()
    wait(m, n, 12)
    assert m.g.prepared()
    m.cast(guid="stay")
    history = m.save()["FlowNavTravelHistory"]["mains"]["Player-Aster"]
    assert history["total"] == dict(oneShot=0, stayGrouped=1)
    assert not m.g.popTravel() and not n.g.leaves


def arrival_interleavings(pair):
    # Both clocks have passed expiry, but the Navigator's next poll has
    # not run. The next notice must start a separate trip.
    for local_first in (True, False):
        m, n = pair()
        n.g.near = False
        m.cast()
        exchange(m, n)
        n.f.advance(149.9)
        m.f.advance(150)
        exchange(m, n)
        n.f.advance(.2)
        assert m.g.boundTravel()
        m.cast(guid="second")
        if local_first:
            n.cast("party1", guid="second")
        exchange(m, n)
        n.g.near = True
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == 1

    # A native veto can arrive and disappear before either cast signal.
    for local_first, transitions, delay, blocked in [
        (False, [1, 3, 0], 2, True),
        (True, [3, 0], 2, True),
        (False, [1, 0], 1, True),
        (True, [1, 2, 0], 1, False),
        (False, [3, 0], 6, False),
    ]:
        m, n = pair()
        n.vm.execute("C_IncomingSummon={IncomingSummonStatus=function() return value end}")
        m.cast()
        for state in transitions:
            n.g.value = state
            n.f.event("INCOMING_SUMMON_CHANGED", "party1")
        n.f.advance(delay)
        assert not n.g.leaves
        if local_first:
            n.cast("party1")
        exchange(m, n)
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == (0 if blocked else 1)

    # A delayed remote mode change, UI click or slash command must not
    # discard an active arrival check. A timeout unlocks the control.
    for timeout in (True, False):
        m, n = pair()
        m.cast()
        notice = m.g.popTravel()
        _, main, peer, rev, _, _ = notice.split()
        delayed = f"M {main} 99 {peer} {rev} 0 {int(m.g.GetServerTime()) + 4}"
        n.receive(notice)
        nav = n.g.navButton
        assert not nav.mouseEnabled and n.f.has("Awaiting arrival...")
        n.receive(delayed)
        nav.fire(nav, "OnClick")
        n.f.cmd("stay")
        assert n.f.has("Awaiting arrival...") and not nav.mouseEnabled
        if timeout:
            n.f.advance(150)
            assert nav.mouseEnabled and n.f.has("One-shot")
            n.f.cmd("stay")
            assert n.f.has("Stay grouped")
        else:
            n.f.advance(.5)
            n.f.advance(.5)
            assert n.g.leaves == 1


def arrival_route_changes(source, pair):
    for transition in ("reload", "combat", "loading"):
        m, n = pair()
        m.cast()
        old_notice = m.g.popTravel()
        n.receive(old_notice)
        n.f.advance(.5)  # First of two consecutive close samples.
        assert not n.g.leaves and not m.g.prepared()

        if transition == "reload":
            m.f.event("PLAYER_LEAVING_WORLD")
            m = Client(source, saved=m.save(), reload=True)
        elif transition == "combat":
            m.f.fight(True)
            m.f.fight(False)
        else:
            m.f.event("PLAYER_LEAVING_WORLD")
            m.f.event("PLAYER_ENTERING_WORLD", False, False)
        exchange(m, n)

        if transition == "loading":
            # The original route survives. Its retry and query must retain
            # the first sample, so exactly one more sample completes arrival.
            assert not m.g.prepared()
            n.f.advance(.5)
        else:
            if transition == "combat":
                assert m.f.has("Awaiting arrival...") and not m.g.boundTravel()
                m.f.cmd("show")
                m.f.cmd("stay")
                assert not m.g.popTravel() and not m.g.prepared()
            else:
                assert m.g.prepared()
            n.receive(old_notice)
            n.f.advance(.5)
            n.f.advance(.5)
            assert not n.g.leaves and not n.g.prepared()
            if transition == "combat":
                m.f.advance(149)
                n.f.advance(147.5)
                exchange(m, n)
                assert not m.g.boundTravel() and not m.g.prepared()
                m.f.fight(True)
                m.f.fight(False)
                exchange(m, n)
                assert not m.g.boundTravel() and not m.g.violations
                m.f.advance(1)
                n.f.advance(1)
                assert not m.g.boundTravel()
                exchange(m, n)
                assert m.g.boundTravel() and m.g.prepared()
            # A fresh cast on the new route still requires two new samples.
            m.cast(guid="fresh-cast")
            exchange(m, n)
            n.f.advance(.5)
            assert not n.g.leaves
            n.f.advance(.5)
        assert n.g.leaves == 1 and not n.g.prepared()
        n.f.group(0)
        assert "/logout" in n.g.prepared()


def travel_preferences(pair, source):
    m, n = pair(activate=False)
    for c in (m, n):
        c.f.cmd()
        c.f.click("Settings")
        assert c.f.has("Default travel mode") == (c is n)
        assert c.f.hasButton("Lock travel panel: On") == (c is m)
        c.f.click("Travel")
        c.f.click("Lock travel panel: On")
        assert c.f.hasButton("Lock travel panel: Off")
        root = c.g.secure.parent
        window = c.f.seen("Leyliner")[0].parent
        for size in (75, 85, 100, 115, 150, 125):
            c.f.click(f"Travel panel scale: {round(root.GetScale(root)*100)}%")
            c.f.click(f"{size}%")
            assert root.scale == size/100 and window.GetScale(window) == 1
            assert c.g.FlowNavTravelPreferences.panelScale == size
        c.vm.execute("""
            local f=...
            local root=secure.parent
            for _,o in ipairs(f.objects) do
                if o.parent==root and o.scripts.OnDragStart then handle=o end
            end
            assert(handle:visible() and handle.mouse and not secure.scripts.OnDragStart)
            handle:fire("OnDragStart")
            assert(root.moving)
            root.GetCenter=function() return UIParent.width*.3/1.25,UIParent.height*.7/1.25 end
            handle:fire("OnDragStop")
            assert(not root.moving)
            local s=FlowNavTravelDB.settings
            assert(math.abs(s.x-.3)<.0001 and math.abs(s.y-.7)<.0001)
            f.click("Travel panel scale: 125%")
            f.click("75%")
            assert(math.abs(root.x*.75/UIParent.width-.3)<.0001)
            assert(math.abs(-root.y*.75/UIParent.height-.7)<.0001)
        """, c.f)
    assert m.g.prepared() and n.g.navButton.detail.text == "One-shot"
    n.vm.execute("""
        local f=...
        for _,box in ipairs(f.objects) do
            if box.kind=="EditBox" and box:visible() then
                box.text="character"
                box:fire("OnTextChanged",true)
                assert(f.has("2/12") and f.has("|cffffce80Character|r") and f.has("Default travel mode"))
                f.click("Clear")
                assert(f.hasButton("Lock travel panel: Off"))
                return
            end
        end
        error("Settings search missing")
    """, n.f)
    n.f.click("Default travel mode: One-shot")
    n.f.click("Stay grouped")
    assert n.g.navButton.detail.text == "One-shot" and not n.g.popTravel()
    assert n.g.FlowNavTravelLauncher.defaultMode == "stay"
    saved = n.save()
    other = Client(source, True, saved, solo=True, reload=True)
    assert other.g.navButton.detail.text == "Stay grouped"
    assert other.g.secure.parent.scale == .75 and not other.g.FlowNavTravelPreferences.panelLocked
    other.f.cmd("once")
    other.f.event("PLAYER_ENTERING_WORLD", False, False)
    assert other.g.navButton.detail.text == "One-shot" and other.save()["FlowNavTravelLauncher"]["defaultMode"] == "stay"
    del saved["FlowNavTravelLauncher"]
    sibling = Client(source, True, saved, solo=True, reload=True)
    assert sibling.g.navButton.detail.text == "One-shot" and sibling.g.secure.parent.scale == .75
    m.f.click("Lock travel panel: Off")
    assert not m.g.handle.visible(m.g.handle) and m.g.FlowNavTravelPreferences.panelLocked
    n.vm.execute('handle:fire("OnDragStart")')
    n.f.fight(True)
    n.vm.execute('handle:fire("OnDragStop")')
    n.f.fight(False)
    assert not n.g.secure.parent.moving and not n.g.violations


def travel_styling(pair, source):
    m, n = pair()
    g, nav = m.g, n.g.navButton
    action, mode = g.secure, g.modeButton
    aqua, amber = (.31, .93, .79), (1, .77, .39)
    red, grey = (1, .52, .52), (.68, .75, .81)

    def rgb(element):
        return tuple(element.color[i] for i in (1, 2, 3))

    def check_mode(color, active):
        assert tuple(mode.star.tint[i] for i in (1, 2, 3)) == color
        for b in (mode, nav):
            assert rgb(b.detail) == rgb(b.stripe) == color
            assert rgb(b[active]) == color
            assert b[active].color[4] == 1 and b[3-active].color[4] == .18

    check_mode(aqua, 1)
    assert action.parent.width == action.width == mode.width == 238
    assert action.parent.height == 90 and mode.height == 32
    assert action.height + 4 + mode.height == action.parent.height
    assert mode.star.texture.endswith("OrbitIcons") and mode.star.x + mode.star.width < mode.detail.x
    assert mode.detail.x + mode.detail.width < mode.width - 34
    assert action.stripe.height == nav.stripe.height == 2
    for row in (action, nav, n.g.logoutButton):
        assert row.roundRune.width == 32 and row.roundRune.texture.endswith("INV_Misc_Rune_01")
    assert not mode.stripe.visible(mode.stripe)
    m.vm.execute("""
        local f, skies, runes = ..., 0, 0
        for _,o in ipairs(f.objects) do
            if o.parent==secure and type(o.texture)=="string" and o.texture:find("INV_Misc_Rune_01") then
                assert(o.coords[1]==.08 and o.width==32 and o.height==32)
                runes=runes+1
            end
            if type(o.texture)=="string" and o.texture:find("ScenicHeader") and
               (o.parent==secure or o.parent==logoutButton or o.parent==navButton) then
                assert(o.coords[1]==.31 and o.tint[4]<.5 and o.sublevel==1)
                skies=skies+1
            end
        end
        assert(skies==3 and runes==1)
    """, m.f)
    assert nav.width == nav.parent.width == n.g.logoutButton.width == 206
    for selector in (mode, nav):
        assert (selector[1].x, selector[2].x) == (-24, -11)
    n.f.cmd("move")
    assert n.g.secure.width == nav.parent.width == 206
    n.f.cmd("move")
    assert nav.visible(nav)
    assert rgb(action.detail) == rgb(action.stripe) == aqua
    # Optional artwork must never block the counter, tooltip or secure action.
    assert g.iconItem == 213548 and not g.stockIcon.visible(g.stockIcon)
    g.bagCount = 999
    for icon, failed in [(None, True), (m.f.secret, False), (0, False)]:
        g.iconID, g.iconError = icon, failed
        m.f.event("BAG_UPDATE_DELAYED")
        assert not g.stockIcon.visible(g.stockIcon) and g.stockLabel.text == "999"
        assert action.title.width == action.detail.width == 140
        assert g.boundTravel()
    g.iconID = 123456
    m.f.event("BAG_UPDATE_DELAYED")
    assert g.stockIcon.visible(g.stockIcon) and g.stockIcon.texture == 123456
    assert g.stockIcon.width == g.stockIcon.height == 17
    assert g.stockLabel.y == 9 and g.stockIcon.anchor == "BOTTOM"
    assert g.stockLabel.x == -22 and g.stockIcon.x == 0 and g.stockIcon.relativePoint == "TOP"
    for label in (action.title, action.detail):
        assert label.x + label.width + 6 == action.width + action.divider.x
    m.f.cmd("move")
    assert not g.stockIcon.visible(g.stockIcon) and g.stockLabel.text == ""
    m.f.cmd("move")
    assert g.stockIcon.visible(g.stockIcon)

    m.f.cmd("stay")
    assert rgb(action.detail) == grey and not g.boundTravel()
    exchange(m, n)
    check_mode(amber, 2)
    assert rgb(action.detail) == rgb(action.stripe) == amber and g.boundTravel()
    m.cast(guid="stay-trip")
    assert not g.popTravel()
    n.g.rest = False
    n.f.event("PLAYER_UPDATE_RESTING")
    exchange(m, n)
    assert action.detail.text == "Navigator not resting" and not g.boundTravel()
    assert action.detail.width == action.title.width == 140
    assert nav.title.text == "Enter a rest area" and nav.mouseEnabled
    assert rgb(nav.title) == rgb(action.stripe) == rgb(action.detail) == red
    check_mode(amber, 2)
    nav.fire(nav, "OnClick")
    exchange(m, n)
    check_mode(aqua, 1)
    assert rgb(action.detail) == red
    n.g.dead = True
    m.vm.execute('function UnitIsDeadOrGhost(unit) if unit=="party1" then return peerDead end return dead end')
    g.peerDead = True
    n.f.event("PLAYER_DEAD")
    exchange(m, n)
    assert nav.title.text == "Revive" and action.detail.text == "Navigator is dead"
    n.g.dead, n.g.rest, g.peerDead = False, True, False
    n.f.event("PLAYER_ALIVE")
    exchange(m, n)
    assert nav.title.text == n.name and rgb(nav.title) == (1, 1, 1)
    g.rest = False
    m.f.event("PLAYER_UPDATE_RESTING")
    assert action.detail.text == "Enter a rest area" and not g.boundTravel()
    g.dead = True
    m.f.event("PLAYER_DEAD")
    assert action.detail.text == "Revive" and not g.boundTravel()
    g.dead, g.rest = False, True
    m.f.event("PLAYER_ALIVE")
    assert g.boundTravel() and rgb(action.detail) == aqua
    m.cast()
    exchange(m, n)
    assert rgb(action.detail) == rgb(action.stripe) == rgb(nav.detail) == rgb(nav.stripe) == grey
    assert not nav[1].visible(nav[1]) and not nav[2].visible(nav[2])
    assert rgb(nav[1]) == grey and not nav.mouseEnabled and not g.boundTravel()
    assert action.detail.width == action.title.width == 140 and g.stockLabel.y == 9
    assert action.parent.width == action.width == 238 and not mode.visible(mode)

    # Saved center coordinates survive a reload with either panel width.
    for client in (m, n):
        client.g.FlowNavTravelDB.settings.x = .25
        client.g.FlowNavTravelDB.settings.y = .75
    for flag in (b"noMasks", b"missingMask", b"maskError"):
        fallback = Client(flag + b"=true\n" + source, saved=m.save(), reload=True)
        assert fallback.g.secure.roundRune is None
        fallback.vm.execute("""
            for _,o in ipairs((...).objects) do
                if o.parent==secure and type(o.texture)=="string" and o.texture:find("INV_Misc_Rune_01") then
                    assert(o.coords[1]==.08 and o.width==32)
                    return
                end
            end
            error("missing fallback rune")
        """, fallback.f)
    main = Client(source, saved=m.save(), reload=True)
    peer = Client(source, True, n.save(), reload=True)
    exchange(main, peer)
    assert main.g.secure.roundRune.width == 32 and main.g.boundTravel()
    for client, width in ((main, 238), (peer, 206)):
        root = client.g.secure.parent
        assert (root.width, root.x, root.y) == (width, 300, -600)


def panel_and_inventory(pair):
    m, n = pair()
    g = m.g
    binding = "BINDING_NAME_CLICK FlowNavTravelCast:LeftButton"
    assert g[binding] == "Liminal Passage to registered Navigator"
    assert g.BINDING_HEADER_LEYLINER == "Leyliner"
    assert not g["BINDING_NAME_CLICK FlowNavigatorTravel:LeftButton"]
    assert g.boundTravel() == g.prepared() and "/logout" not in g.boundTravel()
    assert not n.g.boundTravel()
    assert g.stockLabel.text == "12" and g.secure.width == 238 and g.secure.height == 54
    g.secure.fire(g.secure, "OnEnter")
    assert not g.GameTooltip.owner
    m.vm.execute("""
        function secure.title:IsTruncated() return clipped end
        clipped=false
        secure:fire("OnEnter")
        assert(not GameTooltip.owner)
        clipped=true
        secure:fire("OnEnter")
        assert(GameTooltip:IsOwned(secure) and GameTooltip.anchor=="ANCHOR_TOP" and tooltip=="Booty Bay")
        GameTooltip:SetOwner(UIParent)
        secure:fire("OnLeave")
        assert(GameTooltip:IsOwned(UIParent))
        GameTooltip:Hide()
        secure:fire("OnEnter")
        clipped=false
    """)
    nav = n.g.navButton
    assert nav.visible(nav) and nav.title.text == n.name and nav.height == 54
    assert nav[1].color[4] == 1 and nav[2].color[4] == .18
    nav.fire(nav, "OnClick")
    exchange(m, n)
    assert nav.detail.text == "Stay grouped" and nav.stripe.color[1] == 1
    assert nav[1].color[4] == .18 and nav[2].color[4] == 1
    m.f.cmd("once")
    assert not g.boundTravel()
    exchange(m, n)
    assert nav.detail.text == "One-shot" and nav.stripe.color[1] == .31
    assert nav[1].color[4] == 1 and nav[2].color[4] == .18

    # Each activation rechecks the bags even before the next bag event.
    g.bagCount = 0
    assert not g.boundTravel() and not g.prepared()
    m.f.event("BAG_UPDATE_DELAYED")
    assert g.stockLabel.text == "0" and m.f.has("No scrolls")
    assert g.secure.detail.color[1] == 1 and g.secure.detail.color[2] == .52
    assert not g.GameTooltip.owner
    g.secure.fire(g.secure, "OnLeave")
    assert not g.GameTooltip.owner
    assert g.stockLabel.color[1] > g.stockLabel.color[2]
    m.f.cmd("sound")
    m.f.cmd("show")
    exchange(m, n)
    assert not g.sounds and not g.boundTravel()
    for bad in (None, -1, 1.5, "12", True, float("nan"), float("inf"), m.f.secret):
        g.bagCount = bad
        m.f.event("BAG_UPDATE_DELAYED")
        assert g.stockLabel.text == "?" and m.f.has("Count unavailable")
        assert not g.boundTravel() and not g.sounds
    m.vm.execute("savedCount=C_Item.GetItemCount; C_Item.GetItemCount=function() error('missing') end")
    m.f.event("BAG_UPDATE_DELAYED")
    assert not g.boundTravel() and m.f.has("Count unavailable")
    m.vm.execute("C_Item.GetItemCount=savedCount")
    g.bagCount = 1234
    for bad in (None, False, m.f.secret):
        g.coolEnabled = bad
        m.f.event("BAG_UPDATE_COOLDOWN")
        assert g.stockLabel.text == "1234" and m.f.has("Cooldown unknown")
        assert g.secure.title.width == g.secure.detail.width == 132
        assert not g.boundTravel() and not g.sounds
    g.coolEnabled = True
    for bad in (None, -1, float("nan"), m.f.secret):
        g.coolDuration = bad
        m.f.event("BAG_UPDATE_COOLDOWN")
        assert not g.boundTravel() and m.f.has("Cooldown unknown")
    g.coolDuration = 3
    m.f.event("BAG_UPDATE_COOLDOWN")
    assert m.f.has("Ready in 3s") and not g.boundTravel()
    m.f.advance(1.2)
    assert m.f.has("Ready in 2s") and not g.sounds
    m.f.advance(1.8)
    assert m.f.has("Liminal Passage") and g.boundTravel() and g.sounds == 1
    assert g.lastKit == 278769 and g.lastChannel == "Master"
    g.bagCount = 1
    m.f.event("BAG_UPDATE_DELAYED")
    assert g.stockLabel.text == "1" and g.sounds == 1
    g.coolDuration = 7
    assert not g.boundTravel()
    g.coolDuration = 0
    assert g.boundTravel()

    g.EventRegistry["EditMode.Enter"]()
    assert not g.boundTravel()
    m.f.advance(.5)
    assert not g.boundTravel() and m.f.has("Drag to move")
    g.EventRegistry["EditMode.Exit"]()
    m.f.advance(.5)
    assert g.boundTravel()
    m.f.cmd("move")
    assert not g.boundTravel()
    m.f.cmd("reset")
    m.f.fight(True)
    m.f.event("BAG_UPDATE_DELAYED")
    assert not g.boundTravel() and not g.violations
    m.cast(guid="interrupted-trip")
    m.f.fight(False)
    n.f.advance(g.GetTime() - n.g.GetTime())
    exchange(m, n)
    assert g.boundTravel()
    m.cast()
    g.bagCount = 0
    m.f.event("BAG_UPDATE_DELAYED")
    exchange(m, n)
    assert not g.boundTravel()
    n.g.bagCount = 0
    n.f.advance(.5)
    n.f.advance(.5)
    n.f.group(0)
    assert not n.g.boundTravel() and "/logout" in n.g.prepared()
    n.f.group(2)
    assert not n.g.boundTravel() and not n.g.prepared()


def displayed_readiness(pair):
    m, _ = pair()
    g = m.g
    # Stock returns before the game delivers its bag event.
    g.bagCount = 0
    m.f.event("BAG_UPDATE_DELAYED")
    g.bagCount = 1
    assert m.f.has("No scrolls") and not g.prepared() and not g.boundTravel()
    m.f.event("BAG_UPDATE_DELAYED")
    assert m.f.has("Liminal Passage") and g.prepared() and g.boundTravel()

    # Cross the cooldown deadline between the panel's 0.3-second updates.
    g.coolDuration = 1
    m.f.event("BAG_UPDATE_COOLDOWN")
    m.f.advance(.9)
    m.f.advance(.15)
    assert g.GetTime() > 1 and m.f.has("Ready in 1s")
    assert not g.prepared() and not g.boundTravel()
    m.f.advance(.2)
    assert m.f.has("Liminal Passage") and g.prepared() and g.boundTravel()
    # The opposite race still needs a fresh inventory check.
    g.bagCount = 0
    assert m.f.has("Liminal Passage") and not g.prepared() and not g.boundTravel()

    for edit in (False, True):
        m, n = pair()
        g = m.g
        m.f.cmd("sound")
        g.bagCount = 0
        m.f.cmd("show")
        exchange(m, n)
        before = g.readyMessages
        if edit:
            g.EventRegistry["EditMode.Enter"]()
        else:
            m.f.cmd("move")
        g.bagCount = 1
        m.f.event("BAG_UPDATE_DELAYED")
        m.f.advance(.5)
        assert m.f.has("Drag to move") and not g.boundTravel()
        assert g.readyMessages == before and not g.sounds
        if edit:
            g.EventRegistry["EditMode.Exit"]()
        else:
            m.f.cmd("move")
        m.f.advance(.5)
        assert m.f.has("Liminal Passage") and g.boundTravel()
        assert g.readyMessages == before + 1 and g.sounds == 1
        m.f.event("BAG_UPDATE_COOLDOWN")
        m.f.advance(.5)
        assert g.readyMessages == before + 1 and g.sounds == 1


def spellcast_filter(pair):
    m, n = pair()
    g = m.g
    before = g.countReads, g.cooldownReads
    for index in range(50):
        m.cast("party2", guid=f"other-unit-{index}")
        m.cast(spell=1, guid=f"other-spell-{index}")
    assert (g.countReads, g.cooldownReads) == before
    assert not g.popTravel() and m.f.has("Liminal Passage")
    m.f.event("BAG_UPDATE_DELAYED")
    assert g.countReads > before[0] and g.cooldownReads > before[1]
    m.cast()
    assert not g.boundTravel() and not m.f.has("Liminal Passage")
    exchange(m, n)
    n.f.advance(.5)
    n.f.advance(.5)
    assert n.g.leaves == 1


def notification_preferences(source, main, nav):
    """Check independent outputs on simulated readiness transitions."""
    # Both inline and standalone success receipts survive muting blue updates.
    register(source, info=False)
    m = Client(source, saved=main, solo=True)
    f, g = m.f, m.g
    f.cmd()
    f.click("Settings")
    f.click("Sound & notifications")
    assert f.button("Sound & notifications").summary.text == "Chime  ·  Chat on"
    assert f.hasButton("Readiness in chat: On") and f.hasButton("Informational banners: On")
    previous = "Chime"
    choices = [("Chime", 278769), ("Portal", 168449), ("Rune", 166308), ("Map ping", 3175),
               ("Waypoint", 170269), ("Gems", 1221), ("Jewelcraft", 10590), ("Quest", 878),
               ("Reward", 17316), ("Epic loot", 31578), ("Clock", 18871), ("Spellbook", 829)]
    for index, (name, kit) in enumerate(choices):
        f.click(f"Chime sound: {previous}")
        if not index:
            f0, last = f.button("Chime"), f.button("Clock")
            assert last.y == f0.y + 76 and last.x+last.width <= last.parent.width
            assert last.y+last.height <= last.parent.parent.scroll+last.parent.parent.height
        f.click(name)
        assert g.sounds == index and not g.FlowNavTravelDB.settings.sound
        f.click("Preview")
        assert g.sounds == index+1 and g.lastKit == kit and g.lastChannel == "Master"
        assert not g.readyMessages and not g.FlowNavTravelDB.settings.sound
        previous = name
        if name == "Waypoint":
            other = Client(source, saved=m.save(), solo=True, reload=True)
            assert other.g.FlowNavTravelPreferences.chime == "waypoint"
    f.click("Ready chime: Off")
    f.click("Readiness in chat: On")
    f.click("Informational banners: On")
    assert f.button("Sound & notifications").summary.text == "Spellbook  ·  Chat off"
    saved = m.save()
    assert saved["FlowNavTravelPreferences"]["chime"] == "spellbook"
    assert not saved["FlowNavTravelPreferences"]["readinessChat"]
    assert not saved["FlowNavTravelPreferences"]["infoBanners"]
    del saved["FlowNavTravelLauncher"]
    m, n = Client(source, saved=saved, reload=True), Client(source, True, nav)
    f, g = m.f, m.g
    f.cmd()
    exchange(m, n)
    assert g.boundTravel() and g.sounds == 1 and g.lastKit == 829
    assert not g.readyMessages and not f.has("Liminal Passage is ready")
    f.click("Settings")
    f.click("Sound & notifications")
    f.click("Readiness in chat: Off")
    f.click("Informational banners: Off")
    f.click("Ready chime: On")
    f.click("Navigators")
    f.event("BAG_UPDATE_DELAYED")
    assert not g.readyMessages and g.sounds == 1 and not f.has("Liminal Passage is ready")
    g.bagCount = 0
    f.event("BAG_UPDATE_DELAYED")
    g.bagCount = 12
    f.event("BAG_UPDATE_DELAYED")
    assert f.has("Liminal Passage is ready") and g.sounds == 1 and not g.readyMessages
    f.click("Settings")
    f.click("Informational banners: On")
    f.click("Navigators")
    assert not f.has("Liminal Passage is ready")
    f.cmd("show")
    exchange(m, n)
    assert g.readyMessages == 1 and g.sounds == 1 and g.boundTravel()
    assert not f.has("Liminal Passage is ready")
    g.bagCount = 0
    f.event("BAG_UPDATE_DELAYED")
    assert f.has("Put a Scroll") and not g.boundTravel()
    g.bagCount = 12
    f.event("BAG_UPDATE_DELAYED")
    f.click("Manage")
    f.click("Retry registration")
    f.click("Cancel")
    assert not f.has("Request cancelled") and f.hasButton("Manage")
    f.click("Manage")
    f.click("Retry registration")
    f.advance(31)
    assert f.has("Request expired") and f.hasButton("Dismiss message")
    assert not n.g.sounds and not n.g.readyMessages


def sound_previews(pair):
    m, n = pair()
    m.g.unavailableKit = 168449
    m.vm.execute('print=function(line) previewLine=line end')
    m.f.cmd("preview portal")
    assert "Portal preview unavailable" in m.g.previewLine and not m.g.sounds
    m.g.FlowNavTravelPreferences.chime = "portal"
    m.f.cmd("sound")
    m.f.cmd("show")
    exchange(m, n)
    assert m.g.boundTravel() and m.g.sounds == 1 and m.g.lastKit == 278769
    assert m.g.FlowNavTravelPreferences.chime == "portal"
    m, n = pair()
    for name, kit in [("portal", 168449), ("chime", 278769), ("spellbook", 829)]:
        m.f.cmd("preview " + name)
        assert m.g.lastKit == kit and m.g.lastChannel == "Master"
    for invalid in ("preview", "preview 9999", "preview portal extra"):
        m.f.cmd(invalid)
    assert m.g.sounds == 3 and not m.g.FlowNavTravelDB.settings.sound
    m.g.soundError = True
    m.f.cmd("preview portal")
    m.f.cmd("sound")
    m.f.cmd("show")
    exchange(m, n)
    assert m.g.boundTravel() and m.g.sounds == 3
    m.f.group(0)
    m.f.cmd()
    assert m.f.has("Raid groups aren't supported") and not m.g.boundTravel()


def leyliner(source, main, nav):
    def launch(c):
        c.vm.execute('LeylinerMinimapButton:fire("OnClick","LeftButton")')

    c = Client(source)
    assert not c.f.has("Leyliner") and c.g.LeylinerMinimapButton.width == 32
    assert c.g.LeylinerMinimapButton.icon.texture.endswith("StarOrbitMinimap")
    c.f.cmd("init")
    launch(c)
    assert c.g.FlowNavTravelDB is None
    c.f.cmd("confirm")
    c.f.fight(True)
    launch(c)
    assert not c.f.has("Leyliner")
    c.f.fight(False)
    launch(c)
    c.f.click("Register Navigator")
    launch(c)
    assert c.f.hasButton("Send request") and c.f.count() == 0
    c.f.click("Cancel")
    c.f.click("Close")
    c.vm.execute("""
        local b=LeylinerMinimapButton
        b:fire("OnEnter")
        assert(GameTooltip:IsOwned(b))
        GameTooltip:SetOwner(UIParent)
        b:fire("OnLeave")
        assert(GameTooltip:IsOwned(UIParent))
        b:fire("OnDragStart")
        b:fire("OnUpdate")
        b:fire("OnDragStop")
        assert(math.abs(FlowNavTravelLauncher.angle-math.pi/2)<.001)
        b.parent=UIParent
        b:fire("OnDragStart")
        assert(not b.scripts.OnUpdate)
    """)
    launch(c)
    c.f.click("Settings")
    c.f.click("Ready chime: Off")
    assert c.g.FlowNavTravelDB.settings.sound and not c.g.FlowNavTravelDB.settings.auto
    c.f.click("Interface")
    c.f.click("Minimap button: On")
    c = Client(source, saved=c.save(), reload=True)
    assert not c.g.LeylinerMinimapButton.shown and abs(c.g.LeylinerMinimapButton.x) < .001
    c.g.fontError = True
    c.f.cmd()
    assert c.f.seen("Leyliner")[0].fallback
    c.f.click("Settings")
    c.f.click("Interface")
    c.f.click("Minimap button: Off")
    assert c.g.LeylinerMinimapButton.shown
    c.f.click("Registration")
    c.f.escape()
    assert not c.f.has("Leyliner")

    # A portrait repaint must preserve a valid press. A slash command
    # changing the action while held must invalidate that same press.
    c = Client(source, saved=main)
    launch(c)
    c.f.click("Settings")
    release = c.f.held("Ready chime: Off")
    c.f.event("UNIT_PORTRAIT_UPDATE", "party1")
    c.f.event("PORTRAITS_UPDATED")
    release()
    assert c.g.FlowNavTravelDB.settings.sound and c.f.hasButton("Ready chime: On")
    release = c.f.held("Ready chime: On")
    c.f.cmd("sound")
    assert c.f.hasButton("Ready chime: Off")
    release()
    assert not c.g.FlowNavTravelDB.settings.sound
    c.f.cmd("sound")
    assert c.f.hasButton("Ready chime: On")
    c.f.click("Ready chime: On")
    assert not c.g.FlowNavTravelDB.settings.sound

    # Simulate the drawer retaining ownership of grid visibility while open.
    c.vm.execute("""
        drawer = CreateFrame("Frame",nil,UIParent)
        local b = LeylinerMinimapButton
        b.parent = drawer
        local hide,show = b.Hide,b.Show
        writes = 0
        function b:Hide()
            writes = writes+1
            hide(self)
            if drawer:IsShown() then show(self) end
        end
        function b:Show()
            writes = writes+1
            if not drawer:IsShown() then show(self) end
        end
    """)
    c.f.click("Interface")
    c.f.click("Minimap button: On")
    c.f.advance(.2)
    assert c.g.writes == 0 and not c.g.FlowNavTravelPreferences.hidden
    assert c.f.has("Close the minimap drawer") and c.g.LeylinerMinimapButton.shown
    c.vm.execute("""
        local f=...
        local cancel=f.button("Cancel change")
        local desc=f.seen("Show the Leyliner shortcut")
        local note=f.seen("Close the minimap drawer")
        assert(not f.hasButton("Minimap button: On"))
        assert(desc.x+desc.width<cancel.x and cancel.y+cancel.height<note.y)
        assert(note.y+note:GetStringHeight()<f.seen("to open Leyliner").y)
    """, c.f)
    c.f.click("Cancel change")
    c.vm.execute("drawer:Hide()")
    c.f.advance(.2)
    assert c.g.writes == 0 and c.f.hasButton("Minimap button: On")
    c.vm.execute("drawer:Show()")
    c.f.click("Minimap button: On")
    c.f.escape()
    c.f.fight(True)
    c.vm.execute("drawer:Hide()")
    c.f.advance(.2)
    assert c.g.writes == 0
    c.f.fight(False)
    c.f.advance(.2)
    assert c.g.writes == 1 and not c.g.LeylinerMinimapButton.shown
    assert c.g.FlowNavTravelPreferences.hidden and not c.f.has("Leyliner")
    c.f.cmd()
    c.f.click("Settings")
    c.vm.execute("drawer:Show()")
    c.f.click("Minimap button: Off")
    assert c.g.writes == 1 and c.g.FlowNavTravelPreferences.hidden
    c.vm.execute("drawer:Hide()")
    c.f.advance(.2)
    c.f.advance(.2)
    assert c.g.writes == 2 and c.g.LeylinerMinimapButton.shown
    assert not c.g.FlowNavTravelPreferences.hidden and c.f.hasButton("Minimap button: On")

    for saved, is_nav in ((main, False), (nav, True)):
        c = Client(source, is_nav, saved)
        launch(c)
        assert c.f.has("In party") and c.g.portrait.texture == "live"
        for flag in ("portraitError", "portraitEmpty"):
            c.g[flag] = True
            c.f.event("UNIT_PORTRAIT_UPDATE", "party1")
            assert c.g.portrait.texture.endswith("StarOrbitEmblem")
            c.g[flag] = False
            c.f.event("PORTRAITS_UPDATED")
            assert c.g.portrait.texture == "live"
        for guid in (c.f.secret, "Player-Other"):
            c.g.replacement = guid
            c.f.event("PORTRAITS_UPDATED")
            assert c.g.portrait.texture.endswith("StarOrbitEmblem") and not c.f.has("In party")
        c.g.replacement = None
        c.f.group(0)
        assert c.g.portrait.texture.endswith("StarOrbitEmblem")
        launch(c)
        assert not c.f.has("Leyliner")

    saved = Client(source, saved=main).save()
    links = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
    links["Player-Other"] = {"name": "Lyra"}
    for i in range(8):
        links[f"Player-Z{i}"] = {"name": f"Zulu{i}"}
    c = Client(source, saved=saved)
    c.vm.execute("UIParent.width=900 UIParent.height=600")
    launch(c)
    current, other = "Current party member", "Other character with this name"
    first, second = c.f.seen(current)[0].y, c.f.seen(other)[0].y
    original = c.g.portrait
    assert c.g.portrait.texture == "live"
    c.g.replacement = "Player-Other"
    c.f.event("PORTRAITS_UPDATED")
    assert c.f.seen(current)[0].y == second and c.f.seen(other)[0].y == first
    assert original.texture.endswith("StarOrbitEmblem") and c.g.portrait.texture == "live"
    c.g.replacement = c.f.secret
    c.f.event("UNIT_PORTRAIT_UPDATE", "party1")
    assert not c.f.has(current) and not c.f.has(other)
    assert c.g.portrait.texture.endswith("StarOrbitEmblem")
    c.g.replacement = None
    c.f.event("UNIT_PORTRAIT_UPDATE", "party1")
    assert c.f.seen(current)[0].y == first and original.texture == "live"

    panel = c.f.seen("Leyliner")[0].parent
    size = panel.width, panel.height, panel.scale
    assert panel.scale < 1 and panel.height * panel.scale <= 600
    for action in ("Settings", "Navigators"):
        c.f.click(action)
        assert (panel.width, panel.height, panel.scale) == size
        if action == "Settings":
            assert original.texture.endswith("StarOrbitEmblem")
    assert c.g.portrait.texture == "live"
    c.vm.execute("UIParent.height=900")
    c.f.event("UI_SCALE_CHANGED")
    c.f.advance(.2)
    assert panel.scale == 900 / 912
    c.vm.execute("UIParent.width=1200")
    c.f.event("DISPLAY_SIZE_CHANGED")
    c.f.advance(.2)
    assert panel.scale == 1


def orbit_commands(source, main):
    """Alias declarations share the existing handler and respect other owners."""
    for short, long, preferred in ((False, False, "/ley"), (True, False, "/leyliner"),
                                   (False, True, "/ley"), (True, True, "/leycontrol")):
        before = b'SLASH_OTHER1="/LeY"\n' if short else b""
        after = b'\nSLASH_ANOTHER1="/LEYLINER"\n' if long else b""
        c = Client(before + source + after, saved=main)
        c.vm.execute("""
            local f,short,long,preferred=...
            local handler=SlashCmdList.LEYLINER
            assert(SLASH_LEYLINER1=="/leycontrol")
            for _,name in ipairs({"ley","leyliner"}) do
                local key="LEYLINER_"..name:upper()
                if (name=="ley" and short) or (name=="leyliner" and long) then
                    assert(not SlashCmdList[key] and not _G["SLASH_"..key.."1"])
                else
                    assert(SlashCmdList[key]==handler and _G["SLASH_"..key.."1"]=="/"..name)
                end
            end
            if short then assert(SLASH_OTHER1=="/LeY") end
            if long then assert(SLASH_ANOTHER1=="/LEYLINER") end
            local output={}
            print=function(line) output[#output+1]=line end
            handler("status")
            assert(table.concat(output," "):find(preferred.." show",1,true))
            handler("")
            assert(f.seen(preferred).text==preferred)
            f.click("Settings")
            f.click("Interface")
            assert(f.has("Use "..preferred.." to open Leyliner"))
        """, c.f, short, long, preferred)
    # Another login listener can publish a duplicate before entering the world.
    c = Client(source, saved=main, after_login=lambda g: setattr(g, "SLASH_OTHER1", "/LEY"))
    c.f.cmd()
    assert c.f.has("/leyliner") and c.g.SLASH_OTHER1 == "/LEY"


def interface_preferences(source, main):
    """Drive the Interface pickers, footer and header on the same simulated window."""
    c = Client(source, saved=main)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local frame=f.seen("Leyliner").parent
        local slider,bar,box
        f.click("Settings")
        for _,o in ipairs(f.objects) do
            if o.parent==frame and o.orientation=="HORIZONTAL" then slider=o end
            if o.parent==frame and o.scripts.OnDragStart and o.y==1 then bar=o end
            if o.kind=="EditBox" then box=o end
        end
        local function search(text)
            box.text=text
            box:fire("OnTextChanged",true)
        end
        search("window")
        assert(f.has("4/21") and f.has("|cffffce80Window|r position"))
        assert(f.hasButton("Window scale: 100%") and f.hasButton("Travel panel scale: 100%"))
        search("position")
        assert(f.has("3/21") and f.has("Window |cffffce80position|r"))
        assert(f.has("Remember Navigator |cffffce80position|rs"))
        f.click("Window position: Center")
        f.click("Upper left")
        local function corner(side)
            assert(math.abs(frame.x-side*(UIParent.width/frame.scale-frame.width)/2)<.01)
            assert(math.abs(frame.y+(UIParent.height/frame.scale-frame.height)/2)<.01)
        end
        corner(-1)
        f.click("Clear")
        assert(not f.hasButton("Window position: Upper left"))
        f.click("Interface")
        f.click("Window position: Upper left")
        f.click("Upper right")
        corner(1)
        UIParent.width,UIParent.height=2000,1200
        f.event("DISPLAY_SIZE_CHANGED")
        f.advance(.1)
        corner(1)
        for size=75,150,5 do
            f.click("Window scale: "..slider.value.."%")
            local first,last=f.button("75%"),f.button("150%")
            local page=first.parent.parent
            assert(last.y>first.y+first.height and last.x+last.width<page.width)
            assert(last.y+last.height<=page.scroll+page.height)
            f.click(size.."%")
            assert(slider.value==size and frame.scale==size/100)
            assert(f.button("Interface").summary.text=="Wide  ·  "..size.."%  ·  Minimap on")
            assert(FlowNavTravelPreferences.panelScale==100)
            corner(1)
        end
        f.click("Reset")
        assert(f.hasButton("Window scale: 100%"))
        corner(1)
        slider:fire("OnMouseDown","LeftButton")
        slider:SetValue(85)
        slider:fire("OnMouseUp","LeftButton")
        assert(f.hasButton("Window scale: 85%"))
        corner(1)
        f.click("Center")
        assert(frame.x==0 and frame.y==0 and f.hasButton("Window position: Center"))
        bar:fire("OnDragStart")
        frame:SetPoint("CENTER",UIParent,"CENTER",-100,70)
        bar:fire("OnDragStop")
        assert(f.hasButton("Window position: Custom"))
        f.click("Window position: Custom")
        f.click("Upper left")
        corner(-1)
    """, c.f)
    saved = c.save()
    assert saved["FlowNavTravelLauncher"]["windowX"] == 0 and saved["FlowNavTravelLauncher"]["windowY"] == 1
    c = Client(source, saved=saved, reload=True)
    c.f.cmd()
    c.f.click("Settings")
    c.f.click("Interface")
    assert c.f.hasButton("Window position: Upper left") and c.f.hasButton("Window scale: 85%")
    c.vm.execute("""
        local f=...
        f.click("Window position: Upper left")
        -- The footer also has a Center button. Exercise the inline option itself.
        for _,o in ipairs(f.objects) do
            if o.caption and o:visible() and o.caption.text=="Center" and o.parent==f.button("Upper right").parent then
                o:fire("OnMouseDown","LeftButton")
                o:fire("OnMouseUp","LeftButton")
                o:fire("OnClick","LeftButton")
                break
            end
        end
        assert(f.hasButton("Window position: Center") and not f.hasButton("Upper right"))
        f.click("Window scale: 85%")
        f.click("150%")
        assert(f.hasButton("Window scale: 150%") and f.has("126%"))
        assert(FlowNavTravelPreferences.windowScale==150)
    """, c.f)
    del saved["FlowNavTravelLauncher"]
    other = Client(source, saved=saved, reload=True)
    other.f.cmd()
    other.f.click("Settings")
    other.f.click("Interface")
    assert other.f.hasButton("Window position: Center") and other.f.hasButton("Window scale: 85%")


def orbit_window_preferences(source, main, version):
    """Simulate input on the footer and a scaled header drag, then reload."""
    c = Client(source, saved=main)
    c.f.cmd()
    c.vm.execute("""
        local f,version=...
        local frame=f.seen("Leyliner").parent
        local bar,slider
        for _,o in ipairs(f.objects) do
            if o.parent==frame and o.orientation=="HORIZONTAL" then slider=o end
            if o.parent==frame and o.scripts.OnDragStart and o.y==1 then bar=o end
        end
        assert(slider.low==75 and slider.high==150 and slider.step==5)
        assert(slider.value==100 and frame.x==0 and frame.y==0)
        assert(slider.y>589 and slider.y+slider.height<=624)
        local center=slider.y+slider.height/2
        for _,text in ipairs({version,"/ley","Window scale","100%"}) do
            local label=f.seen(text)
            assert(label.justifyV=="MIDDLE" and label.y+label.height/2==center)
        end
        for _,text in ipairs({"Reset","Center"}) do
            local b=f.button(text)
            assert(b.y+b.height/2==center)
        end
        slider:fire("OnEnter")
        assert(not tooltip:find("gold"))
        slider:fire("OnLeave")
        assert(slider.x+slider.width<f.button("Reset").x)
        local width,height=secure.width,secure.height
        slider:fire("OnMouseDown","LeftButton")
        slider:SetValue(80)
        assert(f.has("80%") and frame.scale==1)
        slider:fire("OnMouseUp","LeftButton")
        assert(frame.scale==.8 and secure.width==width and secure.height==height)
        bar:fire("OnDragStart")
        frame:SetPoint("CENTER",UIParent,"CENTER",225,-100)
        bar:fire("OnDragStop")
        f.click("Settings")
        assert(math.abs(frame.x-225)<.01 and math.abs(frame.y-100)<.01)
        assert(f.hasButton("Center") and f.has("80%"))
        f.click("Navigators")
        f.click("Manage")
        assert(f.hasButton("Reset"))
        f.click("Remove registration")
        assert(f.button("Remove").parent.scale==.8 and not slider.mouse)
        f.click("Cancel")
        assert(slider.mouse)
    """, c.f, version)
    saved = c.save()
    prefs = saved["FlowNavTravelLauncher"]
    assert saved[SAVES[3]]["windowScale"] == 80 and prefs["windowX"] == .65 and prefs["windowY"] == .4
    c = Client(source, saved=saved, reload=True)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local frame=f.seen("Leyliner").parent
        assert(frame.scale==.8 and math.abs(frame.x-225)<.01 and math.abs(frame.y-100)<.01)
        local slider
        for _,o in ipairs(f.objects) do
            if o.parent==frame and o.orientation=="HORIZONTAL" then slider=o end
        end
        assert(slider.value==80)
        slider:fire("OnMouseDown","LeftButton")
        slider:SetValue(150)
        slider:fire("OnMouseUp","LeftButton")
        assert(frame.scale<1.5 and slider.value==150)
        local fitted=f.seen("126%")
        assert(fitted.color[1]==.94 and fitted.color[2]==.77)
        slider:fire("OnEnter")
        assert(tooltip:find("gold percentage"))
        slider:fire("OnLeave")
        assert((math.abs(frame.y)+312)*frame.scale<=400.01)
        f.click("Manage")
        f.click("Remove registration")
        assert(f.button("Remove").parent.scale==frame.scale)
        f.click("Cancel")
        f.click("Back to Navigators")
        UIParent.width,UIParent.height=2000,1200
        f.event("DISPLAY_SIZE_CHANGED")
        f.advance(.1)
        assert(frame.scale==1.5 and f.has("150%"))
        assert(f.seen("150%").color[1]==.38)
        slider:fire("OnEnter")
        assert(not tooltip:find("gold"))
        slider:fire("OnLeave")
        assert(math.abs(frame.x-200)<.01 and math.abs(frame.y-80)<.01)
        f.click("Reset")
        assert(frame.scale==1 and math.abs(frame.x-300)<.01)
        slider:fire("OnMouseDown","LeftButton")
        slider:SetValue(75)
        slider:fire("OnMouseUp","LeftButton")
        f.click("Center")
        assert(frame.scale==.75 and frame.x==0 and frame.y==0)
        local b=f.button("Manage")
        local edges=b.edges
        local function checkEdges()
            local d=edges[1].height
            assert(d*frame.scale>=1 and edges[3].width==d)
            assert(edges[2].y+d==b.height and edges[4].x+d==b.width)
            local rule,fill
            for _,o in ipairs(f.objects) do
                if o.parent==frame and o.x==12 and o.width==146 then rule=o end
                if o.parent==b.parent and o.x==d and o.width==686-2*d then fill=o end
            end
            assert(rule.height==d and fill.height==56-2*d)
        end
        checkEdges()
        -- Physical display and parent UI coordinates need not be 1:1.
        GetPhysicalScreenSize=function() return 2400,1440 end
        f.event("UI_SCALE_CHANGED")
        f.advance(.1)
        assert(edges[1].height*.75*1440/UIParent.height>=1)
        assert(edges[1].height<1.2)
        f.click("Reset")
        assert(edges==b.edges and edges[1].height==1)
        checkEdges()
        slider:fire("OnMouseDown","LeftButton")
        slider:SetValue(75)
        slider:fire("OnMouseUp","LeftButton")
        assert(not FlowNavTravelLauncher.windowX and not FlowNavTravelLauncher.windowY)
    """, c.f)
    saved[SAVES[3]]["windowScale"] = "bad"
    prefs.update(windowX=-1, windowY=.8)
    c = Client(source, saved=saved)
    c.f.cmd()
    frame = c.f.seen("Leyliner")[0].parent
    assert frame.scale == 1 and frame.x == frame.y == 0


def orbit_search(source, main, nav):
    """Filter the snapshot without rebinding a held click or losing the unfiltered offset."""
    saved = Client(source, saved=main).save()
    links = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
    for count in range(2, 13):
        links[f"Player-Z{count:02}"] = {"name": f"Zulu{count:02}"}
    c = Client(source, saved=saved)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local page=f.button("Manage").parent.parent
        local box
        for _,o in ipairs(f.objects) do
            if o.kind=="EditBox" then assert(not box) box=o end
        end
        local function typeQuery(text)
            assert(box:visible() and box.auto==false)
            box.focused,box.text=true,text
            box:fire("OnTextChanged",true)
        end
        page:fire("OnMouseWheel",-100)
        local bottom=page.scroll
        assert(bottom>0)
        local guide=f.button("Guide")
        assert(guide.parent==box.parent and guide.y>page.y)
        local release=f.held("Manage")
        typeQuery("  zULu1 ")
        release()
        assert(page.scroll==0 and f.has("3/12") and not f.hasButton("Back to Navigators"))
        assert(f.has("|cffffce80Zulu1|r2"))
        typeQuery("12")
        assert(f.has("1/12"))
        f.click("Manage")
        assert(f.has("Zulu12") and not box:visible() and not box.focused)
        f.click("Back to Navigators")
        assert(box.text=="12" and f.has("1/12"))
        f.click("Settings")
        assert(box.text=="" and f.has("Ready chime"))
        assert(f.has("ESSENTIALS") and f.has("MORE SETTINGS") and not f.has("Minimap button"))
        assert(f.button("Interface").summary.text=="Wide  ·  100%  ·  Minimap on")
        typeQuery("shortcut")
        assert(f.has("2/21") and f.has("|cffffce80shortcut|r") and f.has("Map picker button"))
        typeQuery("")
        assert(not f.has("Minimap button"))
        f.click("Interface")
        local first=f.button("Minimap button: On")
        local second=f.button("Ready chime: Off")
        local title,category=f.seen("Automatic grouping"),f.seen("Account")
        local desc=f.seen("Show the Leyliner shortcut")
        assert(title.x+title.width<category.x and category.y==title.y+1)
        assert(first.width>500 and second.y+second.height<first.y)
        assert(first.track.x==second.track.x and first.knob.x>second.knob.x)
        for _,b in ipairs({first,second}) do
            assert(b.caption:visible() and b.caption.anchor=="RIGHT" and b.caption.y==0)
            assert(b.width+b.caption.x<b.track.x)
            assert(b.track.y+b.track.height/2==b.height/2)
            assert(b.knob.y+b.knob.height/2==b.height/2)
            b:fire("OnEnter")
            assert(not GameTooltip:IsOwned(b))
        end
        assert(desc.x+desc.width<first.x+first.width+first.caption.x-first.caption:GetStringWidth())
        title.GetUnboundedStringWidth=function() return 530 end
        f.event("PORTRAITS_UPDATED")
        assert(category.x==title.x and category.y>=title.y+title:GetStringHeight())
        assert(f.seen("Invite linked Navigators").y>=category.y+category:GetStringHeight())
        title.GetUnboundedStringWidth=nil
        typeQuery("account")
        assert(f.has("18/21") and f.has("|cffffce80Account|r"))
        typeQuery("SoUnD")
        assert(f.has("|cffffce80sound|r"))
        assert(f.has("2/21") and f.has("Chime |cffffce80sound|r") and not f.has("Minimap button") and f.has("Ready chime"))
        local preview=f.button("Preview")
        local selectTone=f.button("Chime sound: Chime")
        local soundHelp=f.seen("Choose the |cffffce80sound|r")
        assert(soundHelp.x+soundHelp.width<preview.x and preview.x+preview.width<selectTone.x)
        assert(second.y<selectTone.y and not first:visible())
        assert(not f.hasButton("Readiness in chat: On") and not f.hasButton("Informational banners: On"))
        typeQuery("shortcut")
        assert(f.has("Minimap button") and not f.has("Ready chime"))
        typeQuery("%.[")
        assert(f.has("No matching settings"))
        f.click("Clear search")
        assert(box.text=="" and f.has("Ready chime") and first:visible())
        f.click("Interface")
        assert(not first:visible() and f.button("Interface").sign.text=="+")
        typeQuery("interface")
        box:fire("OnEnterPressed")
        assert(not box.focused and f.has("0/21") and f.has("No matching settings"))
        f.click("Guide")
        assert(box:visible() and box.text=="" and f.has("Travel on your Main") and not f.has("Host a trip"))
        f.click("Settings")
        assert(box.text=="interface")
        f.click("Navigators")
        assert(box.text=="12")
        typeQuery("|cffff0000")
        assert(f.has("0/12") and f.has("No matching Navigators") and not f.hasButton("Manage"))
        box:fire("OnEscapePressed")
        assert(box.text=="" and not box.focused and page.scroll==bottom)
        typeQuery("zulu")
        page:fire("OnMouseWheel",-1)
        local filtered=page.scroll
        assert(filtered>0)
        f.click("Guide")
        f.click("Travel modes")
        f.click("View Navigators")
        assert(page.scroll==filtered and box.text=="zulu")
        f.click("Clear")
        assert(page.scroll==bottom and box.text=="")
    """, c.f)
    fresh = Client(source, solo=True)
    fresh.f.cmd("init")
    fresh.f.cmd("confirm")
    for client, home in ((fresh, "Registration"), (Client(source, True, nav, reload=True), "My Main")):
        client.f.cmd()
        client.vm.execute("""
            local f,home=...
            assert(f.hasButton(home))
            f.click("Settings")
            f.click(home)
            for _,o in ipairs(f.objects) do
                assert(o.kind~="EditBox" or not o:visible())
            end
            f.click("Guide")
            assert(f.has(home=="Registration" and "Link your first pair" or "Host a trip"))
        """, client.f, home)


def orbit_guide(source, main, nav):
    """Exercise all onboarding paths without changing links, settings or party state."""
    fresh = Client(source)
    fresh.f.cmd("init")
    fresh.f.cmd("confirm")
    for client, home, title, action in (
        (fresh, "Registration", "Link your first pair", "Open Registration"),
        (Client(source, saved=main), "Navigators", "Travel on your Main", "View Navigators"),
        (Client(source, True, nav, reload=True), "My Main", "Host a trip", "View my Main"),
    ):
        client.f.cmd()
        before = client.save()
        client.vm.execute("""
            local f,home,title,action=...
            local fresh=home=="Registration"
            local first=fresh and "Take your first trip" or "Link two characters"
            assert(f.hasButton("Open Guide")==fresh and f.hasButton(home))
            if fresh then assert(f.hasButton("Register Navigator")) end
            f.click(fresh and "Open Guide" or "Guide")
            assert(f.has(title) and f.hasButton(action) and not f.hasButton("Register Navigator"))
            assert(not f.hasButton("Manage") and not f.hasButton("Open Guide"))
            local travel=f.button("Travel modes")
            local page=travel.parent.parent
            local jump=f.button(action)
            assert(jump.parent==page.parent and jump.y+jump.height<=page.y)
            assert(not travel.stripe:visible() and travel.sign.text=="+")
            assert(not f.has("Stay grouped") and not f.has("Travel unavailable?"))
            assert(f.hasButton("Using Destinations")==(home=="Navigators"))
            assert(not f.hasButton("Estimated time saved"))
            if home=="Navigators" then
                f.click("Using Destinations")
                assert(f.has("Each distinct entrance") and f.has("Learned teleports"))
            end
            f.click("Troubleshooting")
            assert(not f.has("Open a flight map"))
            local help=f.button("Troubleshooting")
            assert(help.stripe:visible() and f.has("Travel unavailable?"))
            assert(page.scroll>0 and help.y>=page.scroll and help.y<page.scroll+page.height)
            f.click("Travel modes")
            assert(not help.stripe:visible() and not f.has("Travel unavailable?"))
            assert(travel.stripe:visible() and travel.sign.text=="-" and f.has("Stay grouped"))
            local last=f.seen("Both characters stay")
            assert(last.y-page.scroll+last:GetStringHeight()<=page.height)
            local offset=page.scroll
            local box
            for _,o in ipairs(f.objects) do
                if o.kind=="EditBox" and o:visible() then box=o end
            end
            assert(box.x+box.width<jump.x and f.has("Search guide"))
            local function search(q)
                box:SetText(q)
                box:fire("OnTextChanged",true)
            end
            search("GaP")
            if home=="Navigators" then
                assert(f.has("Using Destinations") and f.has("|cffffce80gap|r"))
                assert(f.has("Starting points") and not f.has("Compare ground routes") and f.has("Each distinct entrance"))
            else assert(f.has("No matching guide topics")) end
            search("party")
            assert(f.has("Travel modes") and f.has("Troubleshooting") and f.has("Changed a name?"))
            search("[]%|")
            assert(f.has("No matching guide topics"))
            f.click("Clear search")
            assert(f.has("Stay grouped") and page.scroll==offset)
            f.click("Settings")
            assert(not f.hasButton(action) and not f.has("Stay grouped"))
            f.click("Guide")
            assert(f.has("Stay grouped") and page.scroll==offset)
            f.click(first)
            assert(not f.has("Stay grouped") and f.has("Form a two-person party"))
            assert(f.has(home=="My Main" and "Choose the destination" or "Start the trip"))
            f.click(first)
            assert(not f.button(first).stripe:visible() and page.scroll<=page.range)
            f.click(action)
            assert(f.hasButton(home) and not f.hasButton("Travel modes"))
            assert(f.hasButton("Register Navigator")==fresh and f.hasButton("Manage")==not fresh)
        """, client.f, home, title, action)
        assert before == client.save() and client.f.count() == 0


def resize_grip(source, main, nav):
    """Simulate a scaled cursor, safe limits, breakpoints and a second login."""
    saved=deepcopy(main)
    saved[SAVES[3]].update(windowScale=80, windowWidth="wide")
    c=Client(source,saved=saved,solo=True)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        UIParent:SetScale(.75)
        local frame=f.seen("Leyliner").parent
        local grip
        for _,o in ipairs(f.objects) do
            if o.parent==frame and o.scripts.OnDragStart and o.y>500 then grip=o end
        end
        assert(grip and grip.mouse and grip.x>=f.button("Center").x+f.button("Center").width)
        local x,y=700,200
        function GetCursorPosition() return x,y end
        local function drag(dx,dy)
            grip:fire("OnDragStart")
            assert(grip.scripts.OnUpdate)
            x,y=x+dx*.6,y-dy*.6
            f.advance(.05)
        end
        local function finish()
            grip:fire("OnDragStop")
            assert(not grip.scripts.OnUpdate)
        end
        local prefs=FlowNavTravelPreferences
        local panel=secure.parent.width
        drag(120,100)
        assert(f.has("1020 x 724") and not prefs.windowSize and frame.width==900)
        finish()
        assert(frame.width==1020 and frame.height==724 and frame.scale==.8)
        assert(math.abs(frame.x-60)<.01 and math.abs(frame.y-50)<.01)
        assert(prefs.windowSize.width==1020 and prefs.windowSize.height==724 and secure.parent.width==panel)
        assert(grip.x==999 and grip.y==700 and f.button("Close").x==981)
        drag(-1000,-1000)
        finish()
        assert(frame.width==760 and frame.height==624)
        f.click("Destinations")
        drag(79,20)
        finish()
        assert(frame.width==839 and f.button("Stratholme").parent.parent.width==625)
        drag(1,0)
        finish()
        assert(frame.width==840 and f.button("Stratholme").parent.parent.width==math.floor(626*.41))
        drag(5000,5000)
        finish()
        assert(frame.width==1200 and frame.height==812)
        drag(-180,-88)
        finish()
        drag(20,10)
        local oldCombat=InCombatLockdown
        InCombatLockdown=function() return true end
        f.advance(.1)
        finish()
        assert(prefs.windowSize.width==1020 and prefs.windowSize.height==724)
        InCombatLockdown=oldCombat
        drag(-20,10)
        UIParent.width=900
        f.event("DISPLAY_SIZE_CHANGED")
        f.advance(.1)
        assert(not grip.scripts.OnUpdate and prefs.windowSize.width==1020)
        drag(-10,0)
        f.click("Close")
        finish()
        assert(prefs.windowSize.width==1020 and prefs.windowSize.height==724)
    """,c.f)
    result=c.save()
    again=Client(source,saved=result,reload=True,solo=True)
    again.f.cmd()
    again.vm.execute("""
        local f=...
        local frame=f.seen("Leyliner").parent
        assert(frame.width==1020 and frame.height==724 and math.abs(frame.x-60)<.01)
        UIParent.width,UIParent.height=640,480
        f.event("UI_SCALE_CHANGED")
        f.advance(.1)
        assert(frame.scale<.8 and frame.width*frame.scale<=640 and frame.height*frame.scale<=480)
        assert(FlowNavTravelPreferences.windowSize.height==724)
        f.click("Settings")
        f.click("Interface")
        f.click("Window size: 1020 x 724")
        f.click("Standard")
        assert(frame.width==840 and frame.height==624 and not FlowNavTravelPreferences.windowSize)
        UIParent.width,UIParent.height=3200,2400
        f.event("DISPLAY_SIZE_CHANGED")
        f.advance(.05)
        local grip
        for _,o in ipairs(f.objects) do
            if o.parent==frame and o.scripts.OnDragStart and o.y>500 then grip=o end
        end
        GetCursorPosition=function() return 0,2000 end
        grip:fire("OnDragStart")
        GetCursorPosition=function() return 3000,0 end
        grip:fire("OnDragStop")
        assert(frame.width==1440 and frame.height==1100)
        for _,tab in ipairs({"Statistics","Guide","Navigators","Destinations","Coverage","Planning"}) do
            f.click(tab)
            assert(frame.height==1100 and f.button("Center").y>1065)
        end
    """,again.f)
    other=deepcopy(nav)
    other[SAVES[3]]=result[SAVES[3]]
    peer=Client(source,True,other,solo=True)
    peer.f.cmd()
    frame=peer.f.seen("Leyliner")[0].parent
    assert (frame.width,frame.height)==(1020,724)
    for bad in [True,dict(width=759,height=724),dict(width=840,height=99999),
                dict(width=840.5,height=624),dict(width=900,height=float("nan"))]:
        saved[SAVES[3]]["windowSize"]=bad
        invalid=Client(source,saved=saved,solo=True)
        assert "windowSize" not in invalid.save()[SAVES[3]]


def responsive_directory(source, main, nav):
    """Resize the same pooled controls and navigate all three fields in both directions."""
    saved = deepcopy(main)
    prefs = saved[SAVES[3]]
    prefs.pop("windowWidth")
    prefs.pop("detailed")
    prefs["windowScale"] = 85
    saved["FlowNavTravelLauncher"].update(windowX=1, windowY=1)
    saved[SAVES[4]] = dict(version=1, mains={"Player-Aster": {"Player-Lyra": dict(
        favourite=True, label="Summit of Eternity", nick="Summit", note="Parked at the summit inn",
        time=1699999990, place="Summit of Eternity",
        point=dict(map=2482, x=.482, y=.317, time=1699999990, place="Summit of Eternity"))}})
    c = Client(source, saved=saved, solo=True)
    c.vm.execute('C_Map={GetMapInfo=function(id) return {mapID=id,name="Mount Hyjal"} end}')
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local frame=f.seen("Leyliner").parent
        local panelWidth=secure.parent.width
        local box
        for _,o in ipairs(f.objects) do
            if o.kind=="EditBox" and o.maxLetters==60 then box=o end
        end
        assert(frame.width==900 and f.hasButton("Compact") and not f.has("Nickname"))
        f.click("Compact")
        local shift=false
        function IsShiftKeyDown() return shift end
        local current="Wide"
        for _,item in ipairs({{"Narrow",760},{"Wide",900},{"Standard",840}}) do
            local label,width=unpack(item)
            local span=width-214
            f.click("Settings")
            if not f.hasButton("Window size: "..current) then f.click("Interface") end
            local picker=f.button("Window size: "..current)
            assert(picker.chevron.coords[1]==0)
            f.click("Window size: "..current)
            assert(picker.chevron.coords[1]==1/8)
            f.click(label)
            assert(picker.chevron.coords[1]==0 and frame.width==width and frame.height==624)
            assert(f.button("Interface").sign.x==span-24)
            assert(f.button("Window size: "..label).x==span-164)
            assert(frame.scale==.85 and math.abs(frame.x-(1200/.85-width)/2)<.01)
            assert(secure.parent.width==panelWidth and f.button("Close").x==width-39)
            assert(box.x==width-224)
            local slices={}
            for _,o in ipairs(f.objects) do
                if o.parent==frame and type(o.texture)=="string" and o.texture:find("ScenicHeader") then
                    slices[o.x]=o.width
                end
            end
            assert(slices[0]==190 and slices[190]==width-630 and slices[width-440]==440)
            local subtitle=f.seen("A R C A N E")
            assert(subtitle.y==(width==900 and 66 or 47))
            assert(f.seen("Leyliner").y+36<=subtitle.y)
            f.click("Navigators")
            local page=f.button("Manage").parent.parent
            assert(page.width==span and page.child.width==span)
            local density,sort=f.button("Detailed"),f.button("Name")
            assert(sort.x-density.x-density.track.x-density.track.width==16)
            assert(f.seen("Nickname").x==f.seen("Note").x and f.has("under a minute ago"))
            local place,coords=f.seen("Summit of Eternity · Mount Hyjal"),f.seen("48.2, 31.7")
            assert(place and coords and coords.x==place.x+16)
            assert((place.x==f.seen("Nickname").x)==(label=="Narrow"))
            assert(place.x+place.width<=f.seen("Registered").x-22)
            assert(coords.y>=place.y+place:GetStringHeight())
            local stamp=f.seen("under a minute ago")
            assert(stamp.y>=coords.y and stamp~=place)
            if label~="Narrow" then
                local name=f.seen("Lyra")
                assert(name.x+name.width<place.x)
            end
            assert(f.seen("Nickname").y>=coords.y+coords:GetStringHeight())
            f.click("Detailed")
            assert(f.has("48.2, 31.7")== (label~="Narrow"))
            assert(f.has("under a minute ago"))
            box.text="hyjal"
            box:fire("OnTextChanged",true)
            assert(f.has("|cffffce80Hyjal|r"))
            f.click("Clear")
            f.click("Compact")
            assert(f.button("Manage").x==span-95)
            assert(f.seen("Registered").x==span-196)
            f.click("Manage")
            f.click("Edit details")
            local fields={}
            for _,o in ipairs(f.objects) do
                if o.kind=="EditBox" and o:visible() then
                    assert(o.width==span-166)
                    fields[o.maxLetters]=o
                end
            end
            local a,b,d=fields[42],fields[24],fields[120]
            a:SetFocus()
            b:SetText("Unsaved")
            for _,nextBox in ipairs({b,d,a}) do
                local from=nextBox==b and a or nextBox==d and b or d
                from:fire("OnTabPressed")
                assert(nextBox.focused and not from.focused)
            end
            shift=true
            a:fire("OnTabPressed")
            assert(d.focused)
            d:fire("OnTabPressed")
            assert(b.focused and b.text=="Unsaved")
            b:fire("OnTabPressed")
            assert(a.focused and a.text=="Summit of Eternity")
            shift=false
            f.click("Cancel")
            assert(not a.focused and not d:visible() and f.has("Nickname · Summit"))
            f.click("Remove registration")
            assert(f.button("Remove").parent.width==452 and f.button("Remove").parent.scale==.85)
            f.click("Cancel")
            f.click("Back to Navigators")
            current=label
        end
        f.click("Name")
        f.click("Recent reports")
        assert(f.hasButton("Recent reports") and not f.hasButton("Name"))
        f.click("Detailed")
        assert(not f.has("Nickname") and not f.has("Note ·"))
        box.text="parked"
        box:fire("OnTextChanged",true)
        assert(f.has("|cffffce80Parked|r") and not f.has("Nickname"))
        f.click("Compact")
        assert(f.has("Nickname") and box.text=="parked")
    """, c.f)
    result = c.save()
    assert result[SAVES[4]] == saved[SAVES[4]] and result[SAVES[0]] == saved[SAVES[0]]
    assert result[SAVES[3]]["windowWidth"] == "standard" and result[SAVES[3]]["detailed"]
    again = Client(source, saved=result, solo=True, reload=True)
    again.f.cmd()
    assert again.f.hasButton("Detailed") and again.f.has("Note · Parked")
    assert again.f.hasButton("Recent reports")
    assert again.f.seen("Leyliner")[0].parent.width == 840
    other = deepcopy(nav)
    other[SAVES[3]] = result[SAVES[3]]
    peer = Client(source, True, other, solo=True)
    peer.f.cmd()
    assert peer.f.seen("Leyliner")[0].parent.width == 840 and not peer.f.hasButton("Detailed")
    assert not c.g.popTravel() and not c.f.count()

    links = saved[SAVES[0]]["characters"]["Player-Aster"]["navigators"]
    for i in range(11):
        links[f"Player-Z{i:02}"] = {"name": f"Zulu{i:02}"}
    long_list = Client(source, saved=saved, solo=True)
    long_list.f.cmd()
    long_list.vm.execute("""
        local f=...
        f.click("Name")
        f.click("Favourites first")
        local page=f.button("Manage").parent.parent
        page:fire("OnMouseWheel",-3)
        local scroll=page.scroll
        local row
        for i=0,10 do
            local candidate=f.seen(("Zulu%02d"):format(i))
            if candidate.y<=scroll then row=candidate end
        end
        local top=row.y-scroll
        assert(top<=0 and top>-61 and scroll>0)
        f.click("Compact")
        assert(page.scroll>scroll and row.y-page.scroll==top)
        assert(f.hasButton("Favourites first") and f.has("Nickname"))
        f.click("Detailed")
        assert(page.scroll==scroll and row.y-scroll==top)
    """, long_list.f)


def location_storage(source, main, nav):
    """Only accepted reports can attach a locally observed point to a link."""
    key, me, peer = SAVES[4], "Player-Aster", "Player-Lyra"
    prefs = SAVES[3]
    saved = deepcopy(main)
    saved[prefs].pop("rememberPositions", None)
    saved[key] = dict(version=1, mains={me: {peer: dict(place="Old town", time=1699999900,
                                                        nick="Port", favourite=True)}})

    def pair(data):
        m, n = Client(source, saved=data), Client(source, True, nav)
        m.vm.execute("""
            Enum=Enum or {}
            Enum.UIMapType={Zone=3}
            pointMap,kind,px,py=1434,3,.456789,.871234
            function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
            C_Map={
                GetBestMapForUnit=function(u) if u=="party1" then return pointMap end end,
                GetPlayerMapPosition=function()
                    if blocked then error("unavailable") end
                    return CreateVector2D(px,py)
                end,
                GetMapInfo=function(id)
                    if swap then replacement="Player-Other" end
                    return {mapID=id,mapType=kind,name="Stranglethorn Vale"}
                end,
                GetWorldPosFromMapPos=function(id,p)
                    local x,y=p:GetXY()
                    return 0,CreateVector2D(x*10000,y*10000)
                end
            }
        """)
        exchange(m,n)
        return m,n

    def link(m):
        return m.save()[key]["mains"][me][peer]

    def refresh(m,n,dt=5.1):
        m.f.advance(dt)
        exchange(m,n)
        return link(m)

    def learning():
        m,n=pair(saved)
        m.vm.execute("""
            function UnitFactionGroup(unit)
                if unit=="party1" and other then return "Horde" end
                return "Alliance"
            end
            px,py=.27,.773
            C_Map.GetMapPosFromWorldPos=function(c,v,id)
                local x,y=v:GetXY()
                return id,CreateVector2D(x/10000,y/10000)
            end
            C_Map.GetBestMapForUnit=function() return pointMap end
            C_Map.GetPlayerMapPosition=function(id,u)
                if u=="player" and not arrived then return CreateVector2D(.1,.2) end
                return CreateVector2D(px,py)
            end
            C_IncomingSummon={IncomingSummonStatus=function() return 2 end}
        """)
        assert "restSite" not in refresh(m,n)
        return m,n

    for mode in ("nonrest","faction","expired","move","off"):
        m,n=learning()
        if mode=="nonrest":
            n.vm.execute("function IsResting() return false end")
        elif mode=="faction":
            m.g.other=True
        elif mode=="move":
            m.g.px=.4
        elif mode=="off":
            m.f.cmd()
            m.f.click("Settings")
            m.f.click("Travel")
            m.f.click("Rested location learning: On")
            assert m.save()[prefs]["learnRest"] is False
        assert "restSite" not in refresh(m,n,13 if mode=="expired" else 5.1), mode

    m,n=learning()
    m.g.px=.4
    assert "restSite" not in refresh(m,n)
    assert refresh(m,n)["restSite"]["x"]==.4
    assert "local only: 1" in diagnostic_summary(m,"inns")
    m.f.cmd()
    m.f.click("Settings")
    m.f.click("Travel")
    m.f.click("Remember Navigator positions: On")
    assert "learning paused" in diagnostic_summary(m,"inns")
    m.g.px=.27
    refresh(m,n)
    assert refresh(m,n)["restSite"]["x"]==.4

    for outcome in ("forget","wrong","match"):
        m,n=learning()
        learned=refresh(m,n)["restSite"]
        assert learned==dict(version=1,map=1434,x=.27,y=.773,time=1700000010,faction="Alliance",travel=False)
        assert "Rest confirmed: 1 / travel confirmed: 0 / local only: 0 / unresolved: 0" in diagnostic_summary(m,"inns")
        assert m.g.boundTravel()
        m.cast()
        exchange(m,n)
        m.f.event("INCOMING_SUMMON_CHANGED","party1")
        if outcome=="forget":
            m.f.cmd()
            m.f.click("Manage")
            m.f.click("Forget location")
        m.f.event("PLAYER_LEAVING_WORLD")
        m.f.group(0)
        m.f.advance(4)
        m.g.arrived=True
        if outcome=="wrong":
            m.g.px=.8
        m.f.event("PLAYER_ENTERING_WORLD",False,False)
        m.f.advance(.5)
        if outcome=="forget":
            assert "restSite" not in link(m)
        elif outcome=="wrong":
            m.f.advance(5)
            assert not link(m)["restSite"]["travel"]
        else:
            assert link(m)["restSite"]["travel"], link(m)
            restored=Client(source,saved=m.save(),solo=True,reload=True)
            assert link(restored)["restSite"]==link(m)["restSite"]

    m,n = pair(saved)
    assert link(m)["place"] == "Booty Bay" and "point" not in link(m)
    assert m.save()[prefs]["rememberPositions"] and n.g[key] is None
    n.f.event("ZONE_CHANGED")
    exchange(m,n)
    assert "point" not in link(m)
    point = dict(map=1434,x=.4568,y=.8712,time=1700000005,place="Booty Bay")
    m.f.cmd()
    assert not m.f.has("45.7, 87.1")
    assert refresh(m,n)["point"] == point, link(m)
    m.f.advance(.2)
    assert m.f.has("45.7, 87.1") and m.f.has("Booty Bay · Stranglethorn Vale")
    m.f.click("Manage")
    assert m.f.has("Saved position · Stranglethorn Vale · 45.7, 87.1")
    m.f.click("Edit details")
    m.f.click("Save changes")
    assert link(m)["nick"] == "Port" and link(m)["point"] == point
    m.f.click("Back to Navigators")
    m.f.click("Unfavourite")
    assert not link(m)["favourite"] and link(m)["point"] == point
    m.g.blocked = True
    row = refresh(m,n)
    assert row["point"] == point and row["time"] > point["time"]
    m.f.advance(.2)
    assert m.f.has("Saved under a minute ago") and m.f.has("Just reported")
    m.g.blocked = False
    stable = m.save()
    m.g.px = .49
    assert "point" not in refresh(m,n)
    m.f.advance(.2)
    assert not m.f.has("45.7, 87.1")
    assert refresh(m,n)["point"]["x"] == .49
    m.g.pointMap = 2548
    assert "point" not in refresh(m,n)
    assert refresh(m,n)["point"]["map"] == 2548
    n.g.location = "Stranglethorn Vale"
    assert "point" not in refresh(m,n)
    assert "point" in refresh(m,n)
    m.f.advance(.2)
    assert m.f.has("Stranglethorn Vale") and not m.f.has("Stranglethorn Vale · Stranglethorn Vale")
    n.g.location = "New place"
    m.g.kind = 2
    assert "point" not in refresh(m,n) and link(m)["place"] == "New place"
    assert not m.g.popTravel() and not n.g.popTravel()

    # A saved point has its own age. The switch preserves existing data and
    # cancels pending confirmation even if switched straight back on.
    m,n = pair(saved)
    m.f.cmd()
    m.f.click("Settings")
    m.f.click("Travel")
    m.f.click("Remember Navigator positions: On")
    m.f.click("Remember Navigator positions: Off")
    assert "point" not in refresh(m,n)
    assert "point" in refresh(m,n)
    m.f.click("Remember Navigator positions: On")
    hidden=m.save()
    assert hidden[prefs]["rememberPositions"] is False
    # The mock clock restarts at login. Start in the past so a future
    # timestamp cannot accidentally mask a broken preference.
    hidden[key]["mains"][me][peer]["point"]["time"]=1699999990
    m,n=pair(hidden)
    assert refresh(m,n)["point"]["time"]==1699999990
    m.f.cmd()
    assert not m.f.has("45.7, 87.1") and not m.f.has("Stranglethorn Vale")
    m.f.click("Manage")
    assert not m.f.has("Saved position") and m.f.has("Booty Bay")
    n.g.location="Tanaris"
    assert refresh(m,n)["place"]=="Tanaris" and "point" not in link(m)

    for pref in (dict(version=99),dict(version=1,rememberPositions="true")):
        data=deepcopy(saved)
        data[prefs]=pref
        m,n=pair(data)
        assert "point" not in refresh(m,n)
        if pref["version"]==99:
            assert m.save()[prefs]==pref

    m,n=pair(saved)
    m.f.cmd()
    m.f.click("Manage")
    m.f.click("Forget location")
    assert "point" not in refresh(m,n)
    assert "point" in refresh(m,n)

    # Malformed reports, transient map types, secret values, stale pairs
    # and party swaps must never confirm the first observation.
    for field,value in (("kind",2),("kind",4),("kind",None),("px",float("nan")),
                        ("py",1.01),("blocked",True),("swap",True),("px","secret"),
                        ("pointMap",None),("zero",True),("expired",True)):
        m,n=pair(saved)
        if field=="zero":
            m.g.px,m.g.py=0,0
        else:
            m.g[field]=m.f.secret if value=="secret" else value
        assert "point" not in refresh(m,n,13 if field=="expired" else 5.1), field
        m.g.px,m.g.py,m.g.kind,m.g.pointMap=.456789,.871234,3,1434
        m.g.blocked,m.g.swap,m.g.replacement=False,False,None
        if field!="expired":
            assert "point" not in refresh(m,n), field

    for bad in (None, dict(point,x=9),dict(point,place="Elsewhere"),dict(point,time=1800000000)):
        data=deepcopy(stable)
        if bad:
            data[key]["mains"][me][peer]["point"]=bad
        c=Client(source,saved=data,solo=True,reload=True)
        c.f.advance(70)
        c.f.cmd()
        assert c.f.has("45.7, 87.1")== (bad is None)
        c.f.click("Manage")
        assert c.f.has("Saved position")== (bad is None)
        if not bad:
            assert c.f.has("Map 1434")
            c.f.click("Forget location")
            assert "point" not in link(c) and "place" not in link(c) and link(c)["nick"]=="Port"
    c=Client(source,saved=stable,solo=True,reload=True)
    c.f.cmd()
    c.f.click("Manage")
    c.f.click("Remove registration")
    c.f.click("Remove")
    assert peer not in c.save()[key]["mains"][me]


def compact_directory(source, main, nav):
    """Use the assembled addon, real packet handlers and synthetic saves."""
    key = "FlowNavTravelDirectory"
    saved = deepcopy(main)
    links = saved[SAVES[0]]["characters"]["Player-Aster"]["navigators"]
    links["Player-Other"] = dict(name="Alder")
    m, n = Client(source, saved=saved), Client(source, True, nav)
    m.f.cmd()
    assert m.f.has("Waiting for location") and m.f.has("Location unknown")
    exchange(m, n)
    m.f.advance(.2)
    assert m.f.has("Booty Bay") and m.f.has("Just reported") and n.g.FlowNavTravelDirectory is None
    before = m.save()[key]
    n.g.location = "Gadgetzan"
    n.f.event("ZONE_CHANGED")
    packet = n.g.popTravel()
    m.receive(packet, sender="Alder")
    m.receive(packet.replace("Gadgetzan", "|Hitem"))
    assert m.save()[key] == before
    m.vm.execute("""
        local f=...
        function searchDirectory(s)
            for _,o in ipairs(f.objects) do
                if o.kind=="EditBox" and o:visible() and o.maxLetters==60 then
                    o.text=s
                    o:fire("OnTextChanged",true)
                    return
                end
            end
            error("missing search")
        end
        searchDirectory("booty")
        assert(f.has("1/2") and f.has("|cffffce80Booty|r"))
    """, m.f)
    release = m.f.held("Manage")
    m.receive(packet)
    m.f.advance(.2)
    release()
    assert m.f.has("No matching Navigators") and not m.f.hasButton("Back to Navigators")
    m.receive(packet.replace("Gadgetzan", "Rejected"))
    m.g.searchDirectory("gadget")
    assert m.f.has("|cffffce80Gadget|rzan")
    m.f.click("Favourite")
    m.f.click("Manage")
    m.f.click("Edit details")
    m.vm.execute("""
        local f=...
        for _,o in ipairs(f.objects) do
            if o.kind=="EditBox" and o:visible() then
                o:SetText(({[42]="Caverns run",[24]="Sands",[120]="Meet upstairs"})[o.maxLetters])
            end
        end
    """, m.f)
    m.f.click("Save changes")
    assert m.f.has("Destination label · Caverns run") and m.f.has("Private notes · Meet upstairs")
    m.f.click("Back to Navigators")
    for query in ("Caverns", "Sands", "upstairs"):
        m.g.searchDirectory(query.lower())
        assert m.f.has("|cffffce80" + query + "|r") and m.f.has("1/2")
    m.f.click("Clear")
    m.f.click("Name")
    m.f.click("Favourites first")
    assert m.f.seen("Lyra")[0].y < m.f.seen("Alder")[0].y
    m.f.click("Favourites")
    assert m.f.has("Lyra") and not m.f.has("Alder")
    assert not m.g.popTravel() and not m.f.count()
    m.f.advance(12)
    assert m.f.has("Gadgetzan") and m.f.has("under a minute ago") and not m.f.has("Just reported")
    exchange(m, n)
    m.f.advance(.2)
    assert m.f.has("Just reported")
    n.g.location = "  "
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    m.f.advance(.2)
    assert m.f.has("Gadgetzan") and m.f.has("under a minute ago")
    n.g.location = "The very long destination name beyond panel width"
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    m.f.advance(.2)
    assert m.f.has("beyond panel width") and m.f.has("Just reported")
    m.f.group(0)
    assert m.f.has("The very long") and m.f.has("under a minute ago") and not m.f.has("Just reported")
    saved = m.save()
    link = saved[key]["mains"]["Player-Aster"]["Player-Lyra"]
    assert link["time"] == 1700000012 and link["favourite"] and link["nick"] == "Sands"
    saved[key]["mains"]["Player-Else"] = {"Player-Lyra": dict(label="Unrelated")}
    saved[key]["mains"]["Player-Aster"]["Player-Other"] = dict(
        place="|Tunsafe", time=1, nick={}, label="bad|r", note="x"*121)
    other = Client(source, saved=saved, solo=True, reload=True)
    other.f.cmd()
    # The sort survives reload and login. The Favourites filter does not.
    assert other.f.hasButton("Favourites first")
    assert other.f.seen("Lyra")[0].y < other.f.seen("Alder")[0].y
    login = Client(source, saved=saved, solo=True)
    login.f.cmd()
    assert login.f.hasButton("Favourites first")
    assert login.f.seen("Lyra")[0].y < login.f.seen("Alder")[0].y
    login.f.click("Favourites first")
    login.f.click("Name")
    alphabetical = login.save()
    assert alphabetical[SAVES[3]]["navigatorSort"] == "name"
    for value in ("name", "unknown", 2, {}):
        alphabetical[SAVES[3]]["navigatorSort"] = value
        restored = Client(source, saved=alphabetical, solo=True, reload=True)
        restored.f.cmd()
        assert restored.f.hasButton("Name")
        assert restored.f.seen("Alder")[0].y < restored.f.seen("Lyra")[0].y
    # The mock clock starts at zero on reload. A future stamp cannot look fresh.
    assert not other.f.has("beyond panel width")
    other.f.advance(70)
    assert other.f.has("The very long") and other.f.has("under a minute ago") and other.f.has("Caverns run")
    assert not other.f.has("Unrelated") and other.f.has("Location unknown")
    other.f.click("Favourites")
    other.f.click("Manage")
    other.f.click("Forget location")
    assert other.f.has("Location unknown") and other.f.has("Caverns run")
    other.f.click("Remove registration")
    other.f.click("Remove")
    mains = other.save()[key]["mains"]
    assert "Player-Lyra" not in mains["Player-Aster"] and mains["Player-Else"]["Player-Lyra"]
    assert not other.g.popTravel() and not other.f.count()
    renamed = deepcopy(saved)
    renamed[SAVES[0]]["characters"]["Player-Aster"]["navigators"]["Player-Lyra"]["name"] = "Alder"
    twins = Client(source, saved=renamed, solo=True)
    twins.f.cmd()
    twins.f.click("Favourites")
    assert twins.f.has("Alder") and twins.f.has("Caverns run") and twins.f.has("1/2")
    assert not twins.f.has("Lyra")
    twins.f.click("Manage")
    assert not twins.f.hasButton("Edit details") and not twins.f.hasButton("Remove registration")
    saved[key] = {"version": 99, "mains": {"future": {}}}
    future = Client(source, saved=saved)
    exchange(future, Client(source, True, nav))
    future.f.cmd()
    assert future.save()[key] == saved[key] and future.f.hasButton("Manage")
    future.f.click("Manage")
    assert future.f.has("Directory data unavailable") and not future.f.hasButton("Edit details")


def orbit_extended_layout(source, main):
    """The directory toolbar leaves room for five ordinary rows and guidance."""
    saved = Client(source, saved=main).save()
    links = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
    for count in range(2, 13):
        links[f"Player-Z{count:02}"] = {"name": f"Zulu{count:02}"}
        c = Client(source, saved=saved)
        c.f.cmd()
        c.vm.execute("""
            local f,count=...
            local frame=f.seen("Leyliner").parent
            local page=f.button("Manage").parent.parent
            assert(frame.width==900 and frame.height==624 and frame.scale==1)
            assert(page.x==192 and page.y==204 and page.height==377)
            assert(not f.hasButton("Next") and not f.hasButton("Previous"))
            local cards,bar=0,nil
            for _,o in ipairs(f.objects) do
                if o.parent==page.child and o:visible() and o.kind=="ARTWORK"
                    and o.x==0 and o.width==686 and o.height==56 then cards=cards+1 end
                if o.parent==frame and o.kind=="Frame" and o.scripts.OnMouseWheel and o:visible() then
                    assert(not bar)
                    bar=o
                end
            end
            assert(cards==count and (bar~=nil)==(count>5))
            local hint=f.seen("Already linked")
            assert(hint.y+hint:GetStringHeight()<=page.child.height)
            page:fire("OnMouseWheel",-1)
            if count<=5 then assert(page.scroll==0) return end
            assert(page.scroll==math.min(48,page.range))
            local thumb
            for _,o in ipairs(f.objects) do
                if o.parent==bar and o.kind=="ARTWORK" then thumb=o end
            end
            assert(thumb.height<page.height and thumb.y>0)
            local oldCursor=GetCursorPosition
            if count==12 then frame:SetScale(.75)
            elseif count==11 then frame:SetScale(1.5) end
            local pointer=thumb.y+6
            bar.GetTop=function() return 600 end
            GetCursorPosition=function() return 0,(600-pointer)*bar:GetEffectiveScale() end
            bar:fire("OnEnter")
            assert(thumb.color[1]==.38)
            bar:fire("OnMouseDown","LeftButton")
            bar:fire("OnLeave")
            assert(thumb.color[1]==.38 and math.abs(page.scroll-math.min(48,page.range))<.01)
            pointer=page.height+40
            bar:fire("OnUpdate")
            assert(page.scroll==page.range)
            assert(hint.y+hint:GetStringHeight()-page.scroll<=page.height)
            pointer=6+(page.height-thumb.height)/2
            bar:fire("OnUpdate")
            assert(math.abs(page.scroll-page.range/2)<.01)
            bar:fire("OnMouseUp","LeftButton")
            assert(not bar.scripts.OnUpdate and thumb.color[1]==.66)
            bar:fire("OnEnter")
            bar:fire("OnMouseDown","LeftButton")
            pointer=-20
            bar:fire("OnMouseUp","LeftButton")
            assert(page.scroll==0 and thumb.color[1]==.38)
            bar:fire("OnLeave")
            assert(thumb.color[1]==.66)
            bar:fire("OnMouseDown","LeftButton")
            bar:fire("OnHide")
            assert(not bar.scripts.OnUpdate and thumb.color[1]==.66)
            frame:SetScale(1)
            GetCursorPosition=oldCursor
            page:fire("OnMouseWheel",-100)
            bar:fire("OnMouseWheel",100)
            assert(page.scroll==0)
        """, c.f, count)
    c.vm.execute("""
        local f=...
        local page=f.button("Manage").parent.parent
        local release=f.held("Manage")
        page:fire("OnMouseWheel",-100)
        release()
        assert(not f.hasButton("Back to Navigators"))
        local bottom=page.scroll
        local last=f.seen("Zulu12")
        assert(last.y-bottom>0 and last.y-bottom<page.height)
        for _,b in ipairs(f.objects) do
            if b.parent==page.child and b.caption and b.caption.text=="Manage"
                and math.abs(b.y-last.y)<16 then
                b:fire("OnMouseDown","LeftButton")
                b:fire("OnMouseUp","LeftButton")
                b:fire("OnClick","LeftButton")
                break
            end
        end
        assert(f.hasButton("Back to Navigators") and f.has("Zulu12") and page.scroll==0)
        f.click("Back to Navigators")
        assert(page.scroll==bottom)
        f.click("Settings")
        assert(page.scroll==0)
        -- Force both regions to overflow with mock font metrics only.
        local tabs=f.button("Settings").parent.parent
        local profile=f.seen("Aster")
        f.click("Interface")
        page:fire("OnMouseWheel",100)
        local description=f.seen("Show the Leyliner shortcut")
        profile.GetStringHeight=function() return 360 end
        description.GetStringHeight=function() return 450 end
        f.event("PORTRAITS_UPDATED")
        assert(tabs.range>0 and page.range>0)
        tabs:fire("OnMouseWheel",-1)
        local tabOffset=tabs.scroll
        assert(tabOffset>0 and page.scroll==0)
        page:fire("OnMouseWheel",-1)
        assert(tabs.scroll==tabOffset and page.scroll==48)
        f.click("Navigators")
        assert(page.scroll==bottom)
        f.click("Settings")
        assert(page.scroll==48 and tabs.scroll==tabOffset)
        profile.GetStringHeight=nil
        description.GetStringHeight=nil
        f.event("PORTRAITS_UPDATED")
        f.click("Interface")
        assert(tabs.range==0 and page.range==0 and tabs.scroll==0 and page.scroll==0)
        f.click("Navigators")
        assert(page.scroll==bottom)
        f.escape()
        f.cmd()
        assert(page.scroll==bottom)
        local stale=f.held("Manage")
        f.group(0)
        stale()
        assert(not f.hasButton("Back to Navigators"))
        local links=FlowNavTravelDB.characters["Player-Aster"].navigators
        for id in pairs(links) do
            if id:find("Player-Z",1,true) then links[id]=nil end
        end
        f.group(2)
        assert(page.scroll==0 and page.range==0 and not f.has("Zulu12"))
    """, c.f)
    # With a new peer the registration action stays outside the moving child.
    del links["Player-Lyra"]
    c = Client(source, saved=saved)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local register=f.button("Register Navigator")
        local page=f.button("Manage").parent.parent
        assert(register.parent==page.parent and register.y>page.y+page.height)
        page:fire("OnMouseWheel",-100)
        assert(page.scroll>0 and register:visible() and register.y+register.height<589)
        f.click("Register Navigator")
        assert(f.hasButton("Send request"))
        f.click("Cancel")
        assert(f.count()==0 and f.hasButton("Register Navigator"))
    """, c.f)


def orbit_sidebar_layers(source, main, nav):
    """Keep the profile rule and active stripe above the sidebar on both roles."""
    fresh = Client(source, solo=True)
    fresh.f.cmd("init")
    fresh.f.cmd("confirm")
    fresh.vm.execute("""
        local f=...
        local methods=getmetatable(UIParent).__index
        methods.GetUnboundedStringWidth=function() return 115 end
        f.cmd()
        local name,role=f.seen("Aster"),f.seen("Unregistered")
        assert(name:GetStringHeight()==16 and role.y>=name.y+32)
    """, fresh.f)
    for saved, is_nav in ((main, False), (nav, True)):
        c = Client(source, is_nav, saved, reload=True)
        c.f.cmd()
        c.vm.execute("""
            local f=...
            local panel=f.seen("Leyliner").parent
            local home=f.hasButton("My Main") and "My Main" or "Navigators"
            local function check(tab)
                local rail,rule,stripe
                local tabs=f.button(tab).parent
                for _,o in ipairs(f.objects) do
                    if (o.parent==panel or o.parent==tabs) and o.kind=="ARTWORK" and o:visible() then
                        if o.x==1 and o.width==169 then rail=o end
                        if o.x==12 and o.width==146 and o.height==1 then rule=o end
                        if o.x==12 and o.width==3 then
                            assert(not stripe,"duplicate sidebar stripe")
                            stripe=o
                        end
                    end
                end
                assert(rail and rule and stripe,"missing sidebar artwork")
                assert(panel.width==900 and panel.height==624 and rail.y==109)
                assert(rule.y==184 and stripe.height==36)
                assert(rail.sublevel<rule.sublevel,"profile rule must draw above sidebar")
                assert(rail.sublevel<stripe.sublevel,"selection must draw above sidebar")
                local b=f.button(tab)
                assert(stripe.y==b.y and stripe.height==b.height and stripe.x+stripe.width==b.x)
                assert(rule.y>rail.y and rule.y<tabs.parent.y+f.button(home).y)
            end
            check(home)
            local name=f.seen(FlowNavTravelDB.characters["Player-Aster"] and "Aster" or "Lyra")
            local role=f.seen(FlowNavTravelDB.characters["Player-Aster"] and "Main" or "Navigator")
            name.GetUnboundedStringWidth=function() return 110 end
            f.event("PORTRAITS_UPDATED")
            assert(role.y>=name.y+32)
            name.GetStringHeight=function() return 48 end
            panel:fire("OnShow")
            panel:fire("OnUpdate")
            assert(role.y>=name.y+48 and not panel.scripts.OnUpdate)
            name.GetUnboundedStringWidth,name.GetStringHeight=nil,nil
            f.event("PORTRAITS_UPDATED")
            f.click("Settings")
            check("Settings")
            f.click(home)
            check(home)
            f.escape()
            f.cmd()
            check(home)
            f.group(0)
            check(home)
        """, c.f)


def orbit_roster_layers(source, main):
    """Verify layer ownership and reuse. Actual compositing needs the client."""
    saved = Client(source, saved=main).save()
    links = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
    links["Player-Other"] = {"name": "Alder"}
    c = Client(source, saved=saved)
    c.f.cmd()
    c.vm.execute("""
        local f=...
        local panel=f.button("Manage").parent
        assert(panel.parent.x==192 and panel.parent.y==204)
        local function check(active)
            local cards, fills, stripes, buttons = {}, {}, {}, {}
            for _,o in ipairs(f.objects) do
                if o.parent==panel and o:visible() then
                    if o.caption and o.caption.text=="Manage" then
                        buttons[#buttons+1]=o
                    elseif o.kind=="ARTWORK" then
                        if o.width==686 and o.height>=56 then cards[#cards+1]=o end
                        if o.width==684 and o.height>=54 then fills[o.y-1]=o end
                        if o.width==3 and o.x==0 then stripes[#stripes+1]=o end
                    end
                end
            end
            assert(#cards==2 and #buttons==2 and #stripes==(active and 1 or 0))
            table.sort(cards,function(a,b) return a.y<b.y end)
            table.sort(buttons,function(a,b) return a.y<b.y end)
            for i,card in ipairs(cards) do
                assert(card.height==56 and card.x==0 and card.y==(i-1)*61)
                local fill=assert(fills[card.y])
                assert(fill.x==card.x+1 and fill.height==card.height-2)
                assert(card.sublevel<fill.sublevel)
                if i==active then
                    local stripe=stripes[1]
                    assert(stripe.y==card.y and stripe.height==card.height)
                    assert(fill.sublevel<stripe.sublevel)
                end
                local b=buttons[i]
                assert(b.width==80 and b.height==28 and b.x+b.width==card.x+card.width-15)
                assert(b.y+b.height/2==card.y+card.height/2)
                assert(#b.edges==4 and b.surface.kind=="BACKGROUND")
                for _,edge in ipairs(b.edges) do
                    assert(edge.parent==b and edge.kind=="BORDER" and edge:visible())
                end
            end
            return buttons[2].edges
        end
        local edges=check(2)
        f.group(0)
        check(nil)
        f.group(2)
        assert(check(2)==edges)
        f.click("Settings")
        assert(not edges[1]:visible())
        f.click("Navigators")
        assert(check(2)==edges)
        replacement="Player-Other"
        f.event("PORTRAITS_UPDATED")
        check(1)
        f.escape()
        assert(not edges[1]:visible())
        f.cmd()
        assert(check(1)==edges)
    """, c.f)


def orbit_feedback(source, main, nav):
    """Run banner deadlines, dismissals and route changes on the virtual clock."""
    m = Client(source, saved=main)
    m.f.cmd()
    m.vm.execute("""
        local f=...
        local manage=f.button("Manage")
        assert(f.seen("Window scale").fontSize==13)
        local edge=manage.edges[1]
        assert(edge.color[1]==84/255)
        manage:fire("OnEnter")
        f.advance(.06)
        assert(manage.surface.color[4]>.49 and manage.surface.color[4]<.51)
        f.advance(.061)
        assert(edge.color[1]==.38 and not manage.scripts.OnUpdate)
        manage:fire("OnLeave")
        f.advance(.121)
        assert(manage.surface.color[4]==0 and not manage.scripts.OnUpdate)
        f.click("Manage")
        local remove=f.button("Remove registration")
        remove:fire("OnEnter")
        f.advance(.121)
        assert(remove.surface.color[1]>.24 and remove.edges[1].color[1]==1)
        remove:fire("OnMouseDown","LeftButton")
        assert(remove.surface.color[1]>.38 and remove.surface.color[2]<.2)
        remove:fire("OnLeave")
        remove:fire("OnMouseUp","LeftButton")
        f.click("Retry registration")
        local reset=f.button("Reset")
        reset:fire("OnEnter")
        reset:fire("OnMouseDown","LeftButton")
        assert(not reset.action and not reset.down and not reset.scripts.OnUpdate)
        reset:fire("OnMouseUp","LeftButton")
        reset:fire("OnLeave")
        local send=f.button("Send request")
        send:fire("OnEnter")
        f.advance(.121)
        assert(send.surface.color[2]>send.restColor[2])
        send:fire("OnMouseDown","LeftButton")
        assert(send.surface.color[2]<send.restColor[2])
        send:fire("OnMouseUp","LeftButton")
        send:fire("OnLeave")
        f.advance(31)
        checkBannerIcon(f,2)
        local errorTitle=f.seen("Request expired")
        assert(errorTitle.color[2]==145/255 and f.has("then Retry registration"))
        f.advance(12)
        assert(errorTitle:visible() and errorTitle.parent.alpha==1)
        f.click("Dismiss message")
        f.advance(.115)
        assert(math.abs(errorTitle.parent.alpha-.5)<.01)
        f.event("PORTRAITS_UPDATED")
        assert(math.abs(errorTitle.parent.alpha-.5)<.01)
        f.advance(.13)
        assert(not errorTitle:visible() and f.hasButton("Manage"))
        f.click("Manage")
        f.click("Retry registration")
        f.click("Cancel")
        checkBannerIcon(f,3)
        local info=f.seen("Request cancelled")
        assert(info.color[1]==115/255)
        f.advance(4)
        f.click("Guide")
        f.click("Navigators")
        f.advance(3.9)
        assert(info:visible() and info.parent.alpha>0 and info.parent.alpha<1)
        f.advance(.11)
        assert(not info:visible())
    """, m.f)
    saved = m.save()
    saved[SAVES[2]]["recovery"] = {"Player-Aster": {1: dict(
        peer="Player-Lyra", address="Lyra", operation="REGISTER", role="main")}}
    c = Client(source, saved=saved)
    c.f.cmd()
    c.f.advance(15)
    assert c.f.has("Previous change unconfirmed") and c.save()[SAVES[2]]["recovery"]
    c.g.checkBannerIcon(c.f, 1)
    c.f.click("Dismiss warning")
    c.f.advance(.25)
    assert not c.f.has("Previous change unconfirmed") and not c.save()[SAVES[2]]["recovery"]

    m, n = Client(source, saved=main), Client(source, True, nav)
    m.f.cmd()
    exchange(m, n)
    assert m.f.has("Liminal Passage is ready") and m.g.boundTravel()
    release = m.f.held("Dismiss notification")
    m.g.bagCount = 0
    m.f.event("BAG_UPDATE_DELAYED")
    release()
    m.f.advance(.3)
    assert not m.f.has("Liminal Passage is ready") and not m.g.boundTravel()
    assert m.f.has("Put a Scroll") and m.f.seen("No scrolls")[0].color[1] == 1
    m.f.click("Dismiss notification")
    m.f.advance(.25)
    m.f.event("BAG_UPDATE_DELAYED")
    assert not m.f.has("Put a Scroll") and m.f.has("No scrolls")
    m.g.bagCount = 12
    m.f.event("BAG_UPDATE_DELAYED")
    assert m.f.has("Liminal Passage is ready")
    n.g.rest = False
    n.f.event("PLAYER_UPDATE_RESTING")
    exchange(m, n)
    assert m.f.has("Lyra needs to rest") and not m.g.boundTravel()
    assert m.f.seen("Lyra needs to rest")[0].color[2] == 202/255
    n.g.rest = True
    n.f.event("PLAYER_UPDATE_RESTING")
    exchange(m, n)
    assert not m.f.has("Lyra needs to rest") and m.g.boundTravel()
    m.f.group(0)
    assert not m.f.has("Liminal Passage is ready") and not m.g.boundTravel()


def orbit_countdown(source, main):
    """Sample the popup between polls and through both urgency transitions."""
    c = Client(source, saved=main)
    c.f.cmd()
    before = c.save()
    c.vm.execute("""
        local f=...
        f.click("Manage")
        f.click("Retry registration")
        local send=f.button("Send request")
        local popup=send.parent
        local label=f.seen("30s left")
        assert(send.restColor[1]<.1 and send.caption.color[1]>.95)
        assert(playerPortrait.x<portrait.x and portrait.y==playerPortrait.y)
        assert(portrait.width==52 and f.seen("NAVIGATOR").y>=portrait.y+52)
        assert(label.x+label.width<f.button("Cancel").x and label.y>=send.y)
        local bar
        for _,o in ipairs(f.objects) do
            if o.parent==popup and o.height==4 and o.width==404 and o:visible() and o.color[2]>.85 then
                bar=o
            end
        end
        assert(bar and bar.y<send.y and popup.scripts.OnUpdate)
        local function sample(dt,left)
            f.advance(dt)
            assert(math.abs(bar.width-404*left/30)<.001)
            assert(label.text==math.ceil(left).."s left")
            assert(label.color[1]==bar.color[1] and label.color[2]==bar.color[2])
            assert(f.count()==0)
        end
        local held=f.held("Send request")
        sample(.125,29.875)
        local width=bar.width
        sample(.03125,29.84375)
        assert(bar.width<width and send:visible())
        sample(19.84375,10)
        assert(bar.color[1]==.38)
        sample(.5,9.5)
        assert(bar.color[1]>.38 and bar.color[1]<.94)
        sample(.5,9)
        assert(bar.color[1]==.94)
        sample(4,5)
        sample(.5,4.5)
        assert(bar.color[2]<.77 and bar.color[2]>.53)
        sample(.5,4)
        assert(bar.color[2]==.53)
        sample(3.75,.25)
        f.advance(.5)
        held()
        assert(not popup.scripts.OnUpdate and not bar:visible() and f.count()==0)
        f.click("Manage")
        f.click("Retry registration")
        assert(bar:visible() and bar.width==404 and bar.color[1]==.38)
        f.click("Cancel")
        assert(not popup.scripts.OnUpdate and not bar:visible())
        f.click("Manage")
        f.click("Remove registration")
        assert(not bar:visible() and not popup.scripts.OnUpdate)
        f.click("Cancel")
    """, c.f)
    assert c.save() == before and c.f.count() == 0


def orbit_linked_pair(source, main, nav):
    """Measure each action separately and preserve both roles and their permissions."""
    for is_nav, saved in ((False, main), (True, nav)):
        c = Client(source, is_nav, saved, reload=True)
        c.f.cmd()
        before = c.save()
        c.vm.execute("""
            local f,nav=...
            local back=nav and "Back to my Main" or "Back to Navigators"
            f.click("Manage")
            local left,right=f.seen("MAIN"),f.seen("NAVIGATOR")
            assert(left.x<right.x and left.y==right.y)
            assert((playerPortrait.x<portrait.x)==(not nav))
            assert(playerPortrait.texture=="self" and portrait.texture=="live")
            assert(f.has("In party") and f.hasButton(back))
            assert(f.hasButton("Refresh name")==not nav and f.hasButton("Retry registration")==not nav)
            local function hover(label,expected)
                local b=f.button(label)
                b:fire("OnEnter")
                assert(GameTooltip:IsOwned(b)==expected,label)
                b:fire("OnLeave")
                assert(not GameTooltip:IsOwned(b))
            end
            hover("Remove registration",false)
            assert(f.has("Only your account loses this link."))
            if nav then
                assert(f.has("On your Main, choose Manage") and not f.has("group together"))
                f.group(0)
                assert(f.has("group together") and not f.has("On your Main, choose Manage"))
                f.group(2)
                assert(f.has("On your Main, choose Manage") and not f.has("group together"))
                assert(not f.hasButton("Refresh name") and not f.hasButton("Retry registration"))
            end
            if not nav then
                hover("Refresh name",false)
                hover("Retry registration",false)
                local refresh,retry=f.button("Refresh name"),f.button("Retry registration")
                local function check(b)
                    assert(b.icon.x+b.icon.width<b.caption.x and b.help.x==b.caption.x)
                    assert(b.help.x+b.help.width<b.arrow.x)
                    assert(b.icon.y+b.icon.height/2==b.height/2)
                    assert(b.arrow.y+b.arrow.height/2==b.height/2)
                    assert(b.help.y==b.caption.y+b.caption:GetStringHeight()+4)
                    assert(b.help.y+b.help:GetStringHeight()==b.height-b.caption.y)
                    assert(f.button("Remove registration").y>b.y+b.height)
                end
                assert(refresh.x+refresh.width+12==retry.x and refresh.y==retry.y)
                check(refresh)
                check(retry)
                local old=retry.height
                refresh.help.GetStringHeight=function() return 128 end
                f.event("PORTRAITS_UPDATED")
                assert(refresh.height>retry.height and retry.height==old)
                check(refresh)
                check(retry)
                refresh.help.GetStringHeight=nil
            end
            f.click("Remove registration")
            assert(not f.hasButton(back) and not f.hasButton("Retry registration"))
            hover("Remove",true)
            f.click("Cancel")
            f.click(back)
            assert(f.hasButton("Manage") and not f.hasButton(back) and not f.has("MAIN"))
        """, c.f, is_nav)
        assert before == c.save() and c.f.count() == 0

    renamed = Client(source, saved=main).save()
    renamed["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]["Player-Lyra"]["name"] = "Former"
    c = Client(source, saved=renamed)
    c.f.cmd()
    c.f.click("Manage")
    assert c.f.button("Refresh name").width == 686 and not c.f.hasButton("Retry registration")


def orbit_removal(source, main):
    """Distinguish two identical names even when neither portrait is available."""
    saved = Client(source, saved=main).save()
    links = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
    links["Player-Other"] = {"name": "Lyra"}
    c = Client(source, saved=saved)
    c.g.portraitEmpty = True
    c.f.cmd()
    before = c.save()
    for detail in ("Current party member", "Other character with this name"):
        # Pick the button beside the intended status, independent of sort order.
        c.vm.execute("""
            local f,detail=...
            local status=f.seen(detail)
            for _,b in ipairs(f.objects) do
                if b:visible() and b.caption and b.caption.text=="Manage"
                    and math.abs(b.y-status.y)<40 then
                    b:fire("OnMouseDown","LeftButton")
                    b:fire("OnMouseUp","LeftButton")
                    b:fire("OnClick","LeftButton")
                    return
                end
            end
            error("Missing Manage next to "..detail)
        """, c.f, detail)
        assert c.f.has(detail)
        c.f.click("Remove registration")
        c.vm.execute("""
            local f,detail=...
            local popup=f.button("Remove").parent
            local label=f.seen("Navigator - "..detail)
            assert(label.parent==popup and label.y+label:GetStringHeight()<f.button("Remove").y)
            for _,o in ipairs(f.objects) do
                if o.parent==popup and o:visible() and o.width==36 and o.portraitFallback then
                    assert(o.texture:find("StarOrbitEmblem",1,true))
                    return
                end
            end
            error("Missing fallback portrait in removal dialog")
        """, c.f, detail)
        c.f.click("Cancel")
        assert c.f.hasButton("Back to Navigators") and c.f.has(detail)
        c.f.click("Back to Navigators")
        assert c.f.hasButton("Manage")
    assert c.save() == before and c.f.count() == 0


def orbit(source, main, nav):
    """Exercise the Travel-only skin through native controls and actual protocol packets."""
    m, n = Client(source, saved=main), Client(source, True, nav)
    exchange(m, n)
    m.f.cmd()
    m.vm.execute("""
        local f=...
        orbitFrame=f.seen("Leyliner").parent
        assert(orbitFrame.width==900 and orbitFrame.height==624 and playerPortrait.texture=="self")
        assert(playerPortrait.width==34 and portrait.width==32)
        assert(f.seen("Leyliner").fontSize==32 and f.seen("In party").fontSize==13)
        assert(f.seen("Leyliner").font:find("Bold.ttf",1,true))
        assert(f.seen("In party").font:find("Medium.ttf",1,true))
        assert(f.button("Manage").caption.font:find("SemiBold.ttf",1,true))
        local count
        assert(secure.title.fontSize==15 and stockLabel.fontSize==14)
        local header,icons,edges=0,0,0
        for _,o in ipairs(f.objects) do
            if o.parent==orbitFrame and o.text=="1" then count=o end
            if o.parent==orbitFrame and o.scripts.OnDragStart and o.y==1 then
                assert(o.width==898 and o.height==107)
                local close=f.button("Close")
                assert(close:GetFrameLevel()>o:GetFrameLevel())
                assert(close.x==861 and close.y==13 and close.width==26 and close.height==26)
                assert(close.x+close.width<orbitFrame.width)
                o:fire("OnDragStart")
                assert(orbitFrame.moving)
                o:fire("OnDragStop")
                assert(not orbitFrame.moving)
                header=header+1
            elseif o.parent==orbitFrame and o.mouseEnabled and o.level then
                shade=o
            end
            if o.texture and type(o.texture)=="string" and o.texture:find("OrbitIcons") then
                assert(o.coords and o.tint)
                icons=icons+1
            end
            if o.kind=="BACKGROUND" and o.color and o.color[1]==.26 and o.color[4]==.85 then
                edges=edges+1
            end
        end
        local title=f.seen("Navigators")
        assert(count and count.x==title.x+title:GetStringWidth()+10 and count.color[2]>.85)
        assert(header==1 and shade and not shade.shown and icons>=5 and edges==4)
    """, m.f)
    m.f.click("Manage")
    assert m.f.hasButton("Back to Navigators") and m.g.portrait.texture == "live"
    m.f.click("Settings")
    m.f.click("Interface")
    assert m.f.hasButton("Minimap button: On") and m.f.hasButton("Ready chime: Off")
    m.f.click("Navigators")
    m.f.click("Manage")
    m.f.click("Remove registration")
    m.vm.execute("""
        local f=...
        local popup=f.button("Remove").parent
        assert(shade.shown and popup.width==452 and popup.relative==orbitFrame)
        assert(popup.anchor=="CENTER" and portrait.parent==popup and portrait.texture=="live")
        assert(not f.hasButton("Back to Navigators") and not f.hasButton("Settings"))
    """, m.f)
    before = m.save()
    m.vm.execute('LeylinerMinimapButton:fire("OnClick","LeftButton")')
    assert m.g.shade.shown and m.f.hasButton("Remove")
    m.f.cmd()
    assert m.g.shade.shown and m.f.hasButton("Remove")
    stale = m.f.held("Remove")
    m.f.click("Cancel")
    stale()
    assert not m.g.shade.shown and m.f.hasButton("Back to Navigators")
    assert m.f.hasButton("Remove registration") and not m.f.hasButton("Remove")
    assert m.f.hasButton("Retry registration") and m.g.portrait.texture == "live"
    assert m.save() == before and m.f.count() == 0
    m.f.click("Remove registration")
    m.f.escape()
    assert not m.f.has("Leyliner") and not m.f.hasButton("Remove")
    assert m.save() == before and m.f.count() == 0
    m.f.cmd()
    m.f.click("Manage")
    m.f.click("Refresh name")
    assert m.f.hasButton("Send request") and m.f.has("unchanged")
    m.f.click("Cancel")
    m.f.click("Manage")
    m.f.click("Retry registration")
    assert m.g.shade.shown and m.f.count() == 0
    send = m.f.held("Send request")
    m.f.advance(2)
    n.f.advance(2)
    m.f.event("UNIT_PORTRAIT_UPDATE", "player")
    assert m.f.has("28s left")
    send()
    assert m.f.has("Waiting for the Navigator") and m.f.count() == 1
    n.f.event("CHAT_MSG_ADDON", "FlowNav2", m.f.pop(), "PARTY", m.name)
    n.vm.execute("""
        local f=...
        local popup=f.button("Accept").parent
        assert(popup.relative==UIParent and portrait.parent==popup and playerPortrait.parent==popup)
        assert(portrait.x<playerPortrait.x and f.hasButton("Decline"))
    """, n.f)
    n.f.advance(2)
    n.f.event("PORTRAITS_UPDATED")
    assert n.f.has("28s left") and n.f.count() == 0
    accept = n.f.held("Accept")
    n.f.advance(31)
    accept()
    assert not n.f.hasButton("Accept") and n.f.count() == 0
    m.f.advance(31)
    assert not m.g.shade.shown and m.f.hasButton("Manage")
    m.f.click("Manage")
    m.f.click("Remove registration")
    m.f.click("Remove")
    assert m.f.has("Registration removed") and not m.f.hasButton("Manage")
    n.f.cmd()
    assert n.f.hasButton("Manage") and n.f.has("My Main")
    c = Client(source, saved=main, solo=True)
    c.g.testLocale = "koKR"
    c.f.cmd()
    assert c.f.seen("Leyliner")[0].fallback == "GameFontNormalHuge"
    c.f.click("Manage")
    assert not c.f.hasButton("Retry registration") and not c.f.hasButton("Refresh name")
    c.f.click("Back to Navigators")
    assert c.f.hasButton("Manage")


def preference_migration(source, main, nav):
    """Simulate separate per-character files sharing one account save."""
    db, session, state, account = SAVES[:4]
    character = "FlowNavTravelLauncher"
    defaults = dict(version=1, groupRest="both", windowWidth="wide", detailed=False,
                    navigatorSort="name", panelLocked=True, panelScale=100, chime="chime",
                    readinessChat=True, infoBanners=True, rememberPositions=True, learnRest=True,
                    markers="all", placeMarkers="all", markerSize=100, markerContinents=True, markerStars=True, mapButton=True)
    assert main[account] == defaults and nav[account] == defaults
    previous_build = deepcopy(main)
    del previous_build[account]["navigatorSort"]
    assert Client(source, saved=previous_build, solo=True).save()[account] == defaults
    assert nav[character] == dict(version=1, angle=-2.35, defaultMode="once")
    for previous in (False, True):
        legacy = deepcopy(main)
        legacy[account]["previewTime"] = previous
        restored = Client(source, saved=legacy, solo=True, reload=True)
        assert restored.save()[account] == legacy[account]

    # A new character with no legacy preferences must not pin the defaults.
    old = deepcopy(nav)
    del old[account], old[character]
    del old[db]["settings"]["auto"]
    old[db]["settings"].update(sound=True, x=.31, y=.73)
    first = Client(source, True, old, solo=True)
    for _ in range(32):
        first.f.advance(.5)
    saved = first.save()
    assert not first.g.sends and not first.g.invites and not first.g.accepts
    assert saved[account] == defaults
    assert saved[db]["settings"] == dict(auto=False, sound=True, x=.31, y=.73)
    assert saved[db]["characters"] == old[db]["characters"]
    assert saved[db]["mainAddresses"] == old[db]["mainAddresses"]
    assert saved[session]["generation"] == old[session]["generation"] + 1
    assert saved[state]["generation"] == saved[session]["generation"]

    saved[character] = dict(windowScale=85, hidden=True, windowX=.2, windowY=.8, angle=1)
    c = Client(source, True, saved, reload=True)
    c.f.cmd()
    assert c.f.seen("Leyliner")[0].parent.scale == .85 and not c.g.LeylinerMinimapButton.shown
    assert c.save()[account] == dict(defaults, windowScale=85, hidden=True)
    assert c.save()[character] == dict(version=1, windowX=.2, windowY=.8, angle=1, defaultMode="once")
    c.f.cmd("stay")
    assert c.save()[character]["defaultMode"] == "once"
    c.f.click("Settings")
    c.f.click("Interface")
    c.f.click("Minimap button: Off")
    c.f.click("Reset")
    saved = c.save()
    assert saved[account] == dict(defaults, windowScale=100, hidden=False)
    saved[character] = dict(windowScale=150, hidden=True, windowX=.9, windowY=.1, angle=-1)
    second = Client(source, True, saved, reload=True)
    second.f.cmd()
    assert second.f.seen("Leyliner")[0].parent.scale == 1 and second.g.LeylinerMinimapButton.shown
    again = second.save()
    assert again[account] == saved[account]
    assert again[character] == dict(version=1, windowX=.9, windowY=.1, angle=-1, defaultMode="once")
    again[character]["defaultMode"] = "stay"
    again[account].update(chime="portal", panelLocked=False, panelScale=125,
                          readinessChat=False, infoBanners=False)
    again[db]["settings"]["auto"] = True
    del again[db]["settings"]["sound"]
    repeated = Client(source, True, again, reload=True).save()
    assert repeated[account] == again[account] and repeated[character] == again[character]
    assert repeated[db]["settings"] == dict(auto=True, sound=False, x=.31, y=.73)
    repeated[character] = dict(windowScale=75, hidden=True, windowX=0, windowY=1)
    other = Client(source, True, repeated, reload=True).save()
    assert other[account] == again[account]
    assert other[character]["defaultMode"] == "once"
    assert (other[character]["windowX"], other[character]["windowY"]) == (0, 1)

    # Each account field can be seeded independently, including explicit false.
    partial = deepcopy(old)
    partial[character] = dict(hidden=False, windowScale="invalid")
    partial = Client(source, True, partial).save()
    assert partial[account] == dict(defaults, hidden=False)
    partial[character] = dict(hidden=True, windowScale=75)
    assert Client(source, True, partial).save()[account] == dict(defaults, hidden=False, windowScale=75)

    malformed = deepcopy(main)
    malformed[account].update(hidden=1, windowWidth="invalid", detailed="true", chime="bad", panelLocked=0, panelScale=float("nan"),
                              markers="bad",markerSize=10000,markerStars=0,markerContinents="yes",
                              readinessChat="false", infoBanners=0, windowScale=200)
    malformed[character].update(angle=float("inf"), windowX=0, windowY=-1, defaultMode="bad")
    fixed = Client(source, saved=malformed).save()
    assert fixed[account] == defaults and fixed[character] == main[character]
    for key in (account, character):
        future = deepcopy(main)
        future[key] = dict(version=99, unknown="keep")
        c = Client(source, saved=future)
        c.f.cmd()
        c.f.click("Reset")
        assert c.save()[key] == future[key]

    # No preference repair is permission to repair a damaged registration.
    for key, field, value in ((state, "generation", -1), (db, "schema", 99),
                              (db, "characters", False), (db, "settings", {"auto": 1}),
                              (db, "settings", {"x": .5}), (db, "settings", {"unknown": True})):
        broken = deepcopy(old)
        broken[key][field] = value
        c = Client(source, True, broken, solo=True)
        assert "blocked" in c.f.status().lower()
        assert all(c.save()[k] == broken[k] for k in (db, session, state))


def personal_places(source, main):
    key = "FlowNavTravelPlaces"
    setup = """
        Enum={UIMapType={Zone=3}}
        function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
        local x=.788
        function move() x=.73 end
        C_Map={
            GetMapInfo=function(id)
                return {mapID=id,mapType=id==2548 and 3 or 2,name="Riverglades"}
            end,
            GetMapChildrenInfo=function() return {{mapID=2548,name="Riverglades"}} end,
            GetBestMapForUnit=function(unit) assert(unit=="player") return 2548 end,
            GetPlayerMapPosition=function() return CreateVector2D(x,.544) end,
            GetWorldPosFromMapPos=function(id,v) return 0,v end,
            GetMapPosFromWorldPos=function(c,v,id) return id,v end
        }
        local f=...
        function box(n)
            for _,b in ipairs(f.objects) do
                if b.kind=="EditBox" and b:visible() and b.maxLetters==n then return b end
            end
            error("missing edit box "..n)
        end
        function typeIn(n,s)
            local b=box(n)
            b.text=s
            b:fire("OnTextChanged",true)
        end
        f.cmd()
        f.click("Destinations")
        f.click("Filters")
    """
    m=Client(source,saved=main,solo=True)
    before=m.save()
    m.vm.execute(setup,m.f)
    m.vm.execute("""
        local f=...
        f.click("Personal")
        assert(f.has("first personal destination"))
        f.click("Quick save")
        assert(box(54).focused and f.has("78.80, 54.40"))
        move()
        typeIn(54,"|bad")
        f.click("Save destination")
        assert(f.has("plain text") and not FlowNavTravelPlaces)
        typeIn(54,"Night market")
        f.click("Favourite")
        f.click("General  +")
        f.click("Trading")
        f.click("+  Map icon and note")
        assert(box(54).text=="Night market")
        typeIn(120,"Look for bargains")
        function IsShiftKeyDown() return true end
        box(54):fire("OnTabPressed")
        assert(box(120).focused)
        box(120):fire("OnEnterPressed")
        local db=FlowNavTravelPlaces
        local p=db.rows[1]
        assert(p.name=="Night market" and p.favourite and p.icon=="Star" and p.category=="Trading")
        assert(p.x==.788 and p.y==.544 and f.has("1/43") and f.has("Look for bargains"))
        typeIn(60,"bargains")
        assert(f.hasButton("Night market"))
        f.click("Edit destination")
        typeIn(54,"New market")
        typeIn(100,"1415")
        f.click("Save changes")
        assert(f.has("exact zone") and db.rows[1]==p)
        typeIn(100,"riverglades")
        typeIn(48,"101, 22")
        f.click("Save changes")
        assert(f.has("two coordinates") and db.rows[1]==p)
        typeIn(48,"/way 55.5 22")
        f.click("Save changes")
        assert(math.abs(db.rows[1].x-.555)<.00001 and db.rows[1].y==.22 and db.nextID==2)
        f.click("Edit destination")
        assert(box(54).text=="New market")
        f.click("Delete")
        f.click("Keep editing")
        box(54):fire("OnEscapePressed")
        assert(f.hasButton("New market"))
    """,m.f)
    saved=m.save()
    assert all(saved[k]==before[k] for k in before if k!=key)
    assert not m.g.popTravel() and not m.f.count()
    destination_filters(source,saved,setup)
    many=deepcopy(saved)
    store=many[key]
    for i in range(2,32):
        store["rows"][i]=dict(store["rows"][1],name=f"Place {i:02}")
    store["nextID"]=32
    c=Client(source,saved=many,solo=True,reload=True)
    c.vm.execute(setup,c.f)
    c.vm.execute("""
        local f=...
        f.click("Personal")
        f.click("Place 31")
        f.click("Edit destination")
        local list=f.button("Place 30").parent.parent
        assert(list.scroll>0 and box(54).parent.parent.scroll==0)
        typeIn(54,"Unsaved rename")
        f.click("Place 30")
        f.click("Keep editing")
        assert(box(54).text=="Unsaved rename")
        f.click("Place 30")
        f.click("Discard changes")
        assert(box(54).text=="Place 30")
        f.click("Cancel")
        f.click("Navigators")
    """,c.f)
    assert c.save()[key]==store
    for width in ("wide","standard","narrow"):
        data=deepcopy(saved)
        data[SAVES[3]]["windowWidth"]=width
        c=Client(source,saved=data,solo=True,reload=True)
        c.vm.execute(setup,c.f)
        c.vm.execute("""
            local f=...
            f.click("Personal")
            f.click("Edit destination")
            assert(box(54).text=="New market")
            f.click("Delete")
            assert(FlowNavTravelPlaces.rows[1])
            f.click("Confirm delete")
            assert(not next(FlowNavTravelPlaces.rows) and f.has("first personal destination"))
            C_Map.GetBestMapForUnit=nil
            f.click("Quick save")
            typeIn(54,"Another")
            typeIn(100,"2548")
            typeIn(48,"30, 40")
            f.click("Save destination")
            assert(FlowNavTravelPlaces.rows[2].name=="Another")
        """,c.f)
    for bad in ({"version":2}, {"version":1,"nextID":1,"rows":{1:False}}):
        c=Client(source,saved={**main,key:bad},solo=True)
        c.vm.execute(setup,c.f)
        c.f.click("Personal")
        assert c.f.has("unavailable") and not c.f.hasButton("Quick save") and c.save()[key]==bad


def destination_filters(source,saved,setup):
    key="FlowNavTravelPlaces"
    for width in ("wide","standard","narrow"):
        data=deepcopy(saved)
        data[SAVES[3]]["windowWidth"]=width
        store=data[key]
        store["nextID"]=3
        store["rows"][2]=dict(store["rows"][1],name="Pond",category="Fishing",favourite=False)
        c=Client(source,saved=data,solo=True)
        before=c.save()
        c.vm.execute(setup,c.f)
        c.vm.execute("""
            local f=...
            local function star(name)
                local b=f.button("Favourite "..name)
                local row=f.button(name)
                assert(b.x+b.width<=row.x)
                f.click("Favourite "..name)
            end
            star("Stratholme")
            star("Molten Core")
            f.click("Favourites")
            assert(f.has("3/44") and not f.hasButton("Pond"))
            f.click("Raids")
            assert(f.has("1/44") and f.hasButton("Molten Core"))
            f.click("Unfavourite Molten Core")
            assert(f.has("No matching favourites"))
            f.click("Personal")
            f.click("All categories")
            f.click("Fishing")
            assert(f.has("No matching favourites"))
            f.click("Favourites")
            assert(f.hasButton("Pond") and not f.hasButton("New market"))
            star("Pond")
            f.click("Favourites")
            typeIn(60,"pond")
            assert(f.has("1/44") and f.hasButton("Pond"))
            f.click("Clear")
            f.click("Fishing")
            f.click("All categories")
            assert(f.has("2/44"))
            f.click("Dungeons")
            assert(f.has("1/44") and f.hasButton("Unfavourite Stratholme"))
            f.click("All")
            assert(f.has("3/44"))
        """,c.f)
        after=c.save()
        assert all(after[k]==before[k] for k in before if k!=key)
        assert after[key]["favourites"]=={"329/Stratholme":True}
        assert after[key]["rows"][2]["favourite"]
        fresh=Client(source,saved=after,solo=True,reload=True)
        fresh.vm.execute(setup,fresh.f)
        fresh.f.click("Favourites")
        assert fresh.f.has("3/44") and fresh.f.hasButton("Pond") and fresh.f.hasButton("Stratholme")


def proximity(source, main, nav):
    personal_places(source,main)
    """Run real link and preference reads, including the read-only chat entry point."""
    data=deepcopy(main)
    links=data[SAVES[0]]["characters"]["Player-Aster"]["navigators"]
    entries={}
    data[SAVES[4]]=dict(version=1,mains={"Player-Aster":entries})

    def add(peer,name,zone=None,x=.503,age=100):
        links[peer]=dict(name=name)
        row=dict(place="Inn",time=1699999999)
        if zone:
            row["point"]=dict(place="Inn",map=zone,x=x,y=.504,time=1700000000-age)
        entries[peer]=row

    add("Player-Lyra","Lyra",2548,age=500)
    add("Player-B","Bryn",2548)
    add("Player-A","Bryn",2548)
    add("Player-C","Cora",1234,age=7200)
    add("Player-D","Dara",2482)
    add("Player-E","Ella")
    add("Player-F","Faye",2222)
    add("Player-G","Gale",2548,x=.510,age=10)
    entries["Player-Unlinked"]=dict(place="Inn",time=1699999999,
        point=dict(place="Inn",map=2548,x=.5,y=.5,time=1699999999))
    m=Client(source+b"\nmakeBook=newDestinations\n",saved=data,solo=True)
    before=m.save()
    m.vm.execute("""
        Enum={UIMapType={Zone=3}}
        function CreateVector2D(x,y) return {GetXY=function() return x,y end} end
        local function offset(id) return id==1234 and 1000 or 0 end
        C_Map={
            GetMapInfo=function(id)
                return {mapID=id,mapType=id==2222 and 4 or 3,name="Area "..id}
            end,
            GetWorldPosFromMapPos=function(id,v)
                local u,w=v:GetXY()
                return id==2482 and 1 or 0,CreateVector2D(3392.3+(u-.5)*1000+offset(id),-3378.5+(w-.5)*1000)
            end,
            GetMapPosFromWorldPos=function(c,v,id)
                local x,y=v:GetXY()
                return id,CreateVector2D(.5+(x-3392.3-offset(id))/1000,.5+(y+3378.5)/1000)
            end
        }
        local b=makeBook()
        local strat=b.search("strat")[1].destination
        function rank(age) return b.closest(FlowNavTravelDB,"Player-Aster",strat.key,nil,age) end
        local r=rank()
        assert(r.total==8 and #r.ranked==5 and #r.other==3)
        local a=r.ranked
        assert(a[1].peer=="Player-A" and a[1].namesake and a[1].yards==5 and a[1].seconds==100)
        assert(a[2].peer=="Player-B" and a[3].peer=="Player-Lyra" and a[3].seconds==500)
        assert(a[4].peer=="Player-G" and a[5].peer=="Player-C" and a[5].yards>1000)
        assert(r.other[1].reason=="continent" and r.other[2].reason=="text" and r.other[3].reason=="projection")
        for _,p in ipairs(r.other) do assert(not p.yards) end
        assert(#rank(100).ranked==3 and #rank(99).ranked==1 and #rank(0).ranked==0)
        assert(not rank(-1) and not rank(0/0))
        local barrow=b.search("Barrow")[1].destination
        local function pick(key) return b.closest(FlowNavTravelDB,"Player-Aster",barrow.key,key) end
        assert(select(2,pick())=="ambiguous" and select(2,pick(strat.approaches[1].key))=="selection")
        assert(pick(barrow.approaches[1].key).ranked[1].peer=="Player-D")
        assert(pick(barrow.approaches[2].key).target.c==0)
    """)
    destination_page(m)
    baseline=diagnostic_summary(m,"closest STRAT")
    assert "5/8 comparable" in baseline and "Bryn (shared name)" in baseline and "~5 yd" in baseline
    assert "1 minute ago" in baseline and "Player-" not in baseline
    assert "Multiple approaches" in diagnostic_summary(m,"closest barrow")
    assert "4 destinations" in diagnostic_summary(m,"closest Scarlet Monastery")
    assert "No matching" in diagnostic_summary(m,"closest [")
    assert "Krol'dok Stronghold" in diagnostic_summary(m,"closest krol")
    m.vm.execute('function UnitFactionGroup() return "Alliance" end')
    assert "Inn references: 54 / Alliance candidates:" in diagnostic_summary(m, "inns")
    m.vm.execute((HERE / "coverage.lua").read_bytes())
    m.vm.execute((HERE / "planning.lua").read_bytes())
    m.vm.execute((HERE / "optimisation.lua").read_bytes())
    m.vm.execute("""
        externalCalls=0
        local function unexpected()
            externalCalls=externalCalls+1
            error("display or navigation access")
        end
        WorldMapFrame={GetMapID=unexpected,SetMapID=unexpected,GetCanvas=unexpected}
        OpenMapAPI={major=1,version=7,IsStitched=function() return true end,
            Showing=function() return "stitched" end,WorldFromMap=unexpected,MapFromWorld=unexpected,
            CanvasFromWorldPos=unexpected,ShowWorld=unexpected}
        ShortestPathForever={API={version=2,minor=18,PlanRoute=unexpected,EstimateDetail=unexpected}}
    """)
    assert diagnostic_summary(m,"closest strat")==baseline
    result=diagnostic_summary(m,"coverage")
    assert "/42 (" in result and "Best known coverage" in result and "Unknown:" in result, result
    assert "Network optimisation" in result
    summary = diagnostic_summary(m, "optimisation")
    assert "Destinations: 42" in summary and "Network optimisation" in summary
    assert diagnostic_summary(m, "optimization") == summary
    wings = diagnostic_summary(m, "optimisation scarlet monastery")
    assert "Destinations: 4 / distinct locations: 1" in wings and "Selection optimisation" in wings
    assert "avoidable" in diagnostic_summary(m, "optimization strat")
    assert "choose an approach" in diagnostic_summary(m, "optimisation barrow")
    assert "No matching" in diagnostic_summary(m, "optimisation unmatched!")
    for mode in ("plan", "plan favourites", "plan gaps"):
        result=diagnostic_summary(m,mode)
        assert "Add one new Navigator" in result and "Partial catalogue" in result, result
        assert " / optimisation " in result
        assert "Player-" not in result and m.g.externalCalls==0
    assert "Try /ley plan" in diagnostic_summary(m,"plan invalid")
    for mode in ("plan mage", "plan mage favorites", "plan mage gaps"):
        result=diagnostic_summary(m,mode)
        assert "Mage preview only" in result and "locations:" in result and m.g.externalCalls==0
        assert "Player-" not in result
    m.vm.execute("""
        OpenMapAPI.IsStitched=function() return false end
        OpenMapAPI.Showing=function() return "pad" end
        OpenMapAPI.GetPadMap=OpenMapAPI.ShowWorld
    """)
    assert diagnostic_summary(m,"closest strat")==baseline and m.g.externalCalls==0
    m.vm.execute("""
        local back=C_Map.GetMapPosFromWorldPos
        local forward=C_Map.GetWorldPosFromMapPos
        for _,fn in ipairs({
            function() error("blocked") end,
            function() return 1415,CreateVector2D(.503,.504) end,
            function(c,v,id) return id,CreateVector2D(.1,.2) end,
            function(c,v,id) return id,CreateVector2D(0/0,.5) end
        }) do
            C_Map.GetMapPosFromWorldPos=fn
            assert(#rank().ranked==0)
        end
        C_Map.GetMapPosFromWorldPos=back
        for _,x in ipairs({math.huge,0/0,...}) do
            C_Map.GetWorldPosFromMapPos=function() return 0,CreateVector2D(x,1) end
            assert(#rank().ranked==0)
        end
        C_Map.GetWorldPosFromMapPos=forward
        assert(#rank().ranked==5)
        local records=FlowNavTravelDirectory.mains["Player-Aster"]
        local p=records["Player-Lyra"].point
        local x,y=p.x,p.y
        p.x,p.y=.5,.5
        assert(rank().ranked[1].yards==0 and rank().ranked[1].peer=="Player-Lyra")
        p.x,p.y=x,y
        C_Map.GetMapPosFromWorldPos=nil
    """,m.f.secret)
    assert "No comparable" in diagnostic_summary(m,"closest strat")
    assert "Cannot verify" in diagnostic_summary(m,"closest krol")
    assert m.save()==before and not m.g.popTravel() and not m.f.count()
    empty=Client(source,saved=data,solo=True)
    empty.f.cmd()
    empty.f.click("Destinations")
    empty.f.click("Stratholme")
    assert empty.f.has("Group with a linked Navigator")
    data[SAVES[3]]["rememberPositions"]=False
    hidden=Client(source,saved=data,solo=True)
    assert "0/8 comparable" in diagnostic_summary(hidden,"closest strat")
    hidden.vm.execute('function UnitFactionGroup() return "Alliance" end')
    result=diagnostic_summary(hidden,"coverage")
    assert "Unknown: 42" in result and "score: unavailable" in result and "disabled" in result
    assert "requires Remember" in diagnostic_summary(hidden,"plan")
    assert "requires Remember" in diagnostic_summary(hidden,"optimisation")
    assert "Ground routes unavailable" in diagnostic_summary(hidden,"walks krol")
    hidden.f.cmd()
    hidden.f.click("Destinations")
    hidden.f.click("Stratholme")
    assert hidden.f.has("0 of 8 with usable positions") and not hidden.f.has("CLOSEST EXISTING NAVIGATOR")
    assert hidden.f.has("Turn on Remember Navigator positions")
    hidden.f.click("Coverage")
    assert hidden.f.has("Turn on Remember Navigator positions") and not hidden.f.has("Network optimisation")
    hidden.f.click("Planning")
    assert hidden.f.has("Turn on Remember Navigator positions") and not hidden.f.hasButton("Explore destination")
    peer=Client(source,True,nav,solo=True)
    assert "registered Main" in diagnostic_summary(peer,"closest strat")
    assert "registered Main" in diagnostic_summary(peer, "inns")
    assert "registered Main" in diagnostic_summary(peer, "coverage")
    assert "registered Main" in diagnostic_summary(peer, "plan")
    assert "registered Main" in diagnostic_summary(peer, "optimisation")
    assert "registered Main" in diagnostic_summary(peer, "walks krol")
    peer.f.cmd()
    assert not peer.f.hasButton("Destinations")


def destination_page(m):
    m.f.cmd()
    m.vm.execute("""
        local f=...
        local forward=C_Map.GetWorldPosFromMapPos
        local calls=0
        C_Map.GetWorldPosFromMapPos=function(...)
            calls=calls+1
            return forward(...)
        end
        f.click("Destinations")
        assert(calls<=18 and f.has("42") and f.has("Search destinations"))
        function UnitFactionGroup() return "Alliance" end
        local box
        for _,o in ipairs(f.objects) do
            if o.kind=="EditBox" and o:visible() then box=o end
        end
        local function search(q)
            box.text=q
            box:fire("OnTextChanged",true)
        end
        f.click("Stratholme")
        assert(f.has("Bryn (shared name)") and f.has("5 of 8 with usable positions") and f.has("~5 yd"))
        assert(f.seen("under a minute ago").width>=130)
        assert(f.has("Inn · Area 2548") and f.has("Excellent · Best known"))
        assert(f.has("BEST KNOWN PLACEMENT") and not f.has("SUGGESTED NEW NAVIGATOR"))
        local map=CreateFrame("Frame",nil,UIParent)
        WorldMapFrame=map
        map.ScrollContainer=map
        map:SetSize(800,500)
        function map:GetCanvas() return self end
        function map:GetLeft() return 0 end
        function map:GetTop() return 500 end
        function map:GetMapID() return self.zone end
        function map:SetMapID(zone) self.zone=zone end
        function map:PanAndZoomTo(x,y) self.focus={x,y} end
        local row=f.button("Stratholme")
        local pin
        for _,o in ipairs(f.objects) do
            if o:visible() and o.parent==row.parent and o.caption
                and o.caption.text=="Show on map: Stratholme" then pin=o end
        end
        assert(pin and row.x+row.width==pin.x)
        assert(pin.width==22 and pin.x+pin.width+6==row.parent.parent.width)
        f.click("Show on map: Stratholme")
        assert(map.zone==1415 and map.focus[1]==.5 and map.focus[2]==.5)
        map:Hide()
        f.advance(.1)
        WorldMapFrame=nil
        local reverse=C_Map.GetMapPosFromWorldPos
        C_Map.GetMapPosFromWorldPos=function(c,v,id)
            if id~=2548 and id~=1234 then return reverse(c,v,id) end
        end
        f.click("Stratholme")
        assert(f.has("0 of 8 with usable positions") and f.has("CLOSEST INN BY DISTANCE"))
        assert(not f.has("BEST KNOWN PLACEMENT") and not f.has("closer than"))
        C_Map.GetMapPosFromWorldPos=reverse
        f.click("Stratholme")
        local list=f.button("Stratholme").parent.parent
        local ranks=f.seen("CLOSEST EXISTING NAVIGATOR").parent.parent
        assert(list~=ranks and list.width==281 and ranks.x>list.x+list.width)
        local function checkPlanning()
            local book=makeBook()
            local s=book.coverage.snapshot(FlowNavTravelDB,"Player-Aster","Alliance")
            f.click("Planning")
            assert(not ranks:visible() and f.has("Add one new Navigator"))
            for _,mode in ipairs({{"Prioritise favourites","favourites"},{"Expand coverage","gaps"},{"Balanced","balanced"}}) do
                f.click(mode[1])
                local plan=book.planning.rank(s,mode[2])
                local first=plan.ranked[1]
                assert(f.hasButton(first.site.name) and f.has("SUGGESTED PLACEMENT 1"))
                assert(f.hasButton("Show on map: "..first.site.name))
                assert(f.hasButton("Show on map: "..first.example.name))
                assert(f.has(("%.1f / 100"):format(first.optimisation.score)))
                assert(f.has(first.example.name) and f.has("Newly covered"))
                if mode[2]=="gaps" then
                    assert(f.has("+"..first.newlyCovered.." covered") and not f.has("1 gaps"))
                end
                if plan.ranked[2] then
                    f.click(plan.ranked[2].site.name)
                    assert(f.has("SUGGESTED PLACEMENT 2") and f.has(plan.ranked[2].example.name))
                    if list.width==546 then assert(list.scroll>0) end
                end
            end
            f.click("Explore destination")
            assert(f.hasButton("Filters") and not f.has("Add one new Navigator"))
        end
        checkPlanning()
        f.click("Planning")
        search("barrow")
        assert(f.has("Choose an approach in Explore") and not f.hasButton("Explore destination"))
        search("no such destination")
        assert(f.has("No matching destinations"))
        search("strat")
        assert(f.has("No meaningful placement") and not f.hasButton("Explore destination"))
        search("")
        f.click("Explore")
        f.click("Stratholme")
        f.click("Coverage")
        assert(not f.hasButton("Quick save") and not f.hasButton("All"))
        assert(not ranks:visible() and list.width==686 and f.has("Network optimisation"))
        assert(f.has("Within 1,000 yd") and f.has("Choose approach") and f.has("Placement quality"))
        local score=f.seen("assessed").text
        f.click("All rows")
        f.click("Unknown")
        assert(f.hasButton("The Barrow Deeps") and not f.hasButton("Stratholme") and f.has(score))
        f.click("Unknown")
        f.click("Improvement available")
        assert(not f.hasButton("Stratholme") and not f.hasButton("The Barrow Deeps"))
        f.click("Improvement available")
        f.click("All rows")
        search("Scarlet Monastery")
        assert(f.has("Selection optimisation") and f.has("4/42") and f.has("1 distinct location"))
        search("")
        f.click("Stratholme")
        assert(ranks:visible() and f.has("CLOSEST EXISTING NAVIGATOR") and list.width==281)
        ranks:fire("OnMouseWheel",-4)
        assert(ranks.scroll>0)
        local previous=ranks.scroll
        list:fire("OnMouseWheel",-4)
        assert(list.scroll>0 and ranks.scroll==previous)
        f.click("Filters")
        f.click("All saved positions")
        f.click("Last hour")
        assert(f.has("4 of 8 with usable positions") and not f.has("Cora") and ranks.scroll==0)
        f.click("Last hour")
        f.click("All saved positions")
        f.click("Raids")
        assert(f.has("8/42") and not f.hasButton("Stratholme") and list.scroll==0)
        f.click("The Barrow Deeps")
        assert(f.has("Choose an approach") and f.hasButton("Area 2482"))
        assert(not f.hasButton("Show on map: The Barrow Deeps"))
        local function checkApproaches()
            for _,label in ipairs({"Area 2482","Area 1452"}) do
                local b=f.button(label)
                assert(b.caption:visible() and b.caption.parent==b and b.caption.text==label,
                    "missing approach caption: "..label)
            end
        end
        checkApproaches()
        f.click("Area 2482")
        assert(f.hasButton("Show on map: The Barrow Deeps"))
        checkApproaches()
        assert(f.has("Dara") and f.has("1 of 8 with usable positions"))
        f.click("Coverage")
        assert(not f.has("Choose approach") and f.has("8/42"))
        assert(f.hasButton("Show on map: The Barrow Deeps"))
        f.click("The Barrow Deeps")
        assert(f.has("Dara") and f.has("1 of 8 with usable positions"))
        f.click("Area 1452")
        assert(f.has("5 of 8 with usable positions"))
        search("Area 2482")
        f.click("The Barrow Deeps")
        assert(f.has("1 of 8 with usable positions"))
        f.click("Area 1452")
        f.event("PORTRAITS_UPDATED")
        assert(f.has("5 of 8 with usable positions"))
        f.click("Clear")
        f.click("Filters (1)")
        f.click("Dungeons")
        assert(f.has("34/42") and not f.hasButton("Molten Core"))
        assert(f.hasButton("Filters (1)"))
        f.click("Clear filters")
        assert(f.hasButton("Filters"))
        local held=f.button("Blackwing Lair")
        held:fire("OnMouseDown","LeftButton")
        search("sm cath")
        held:fire("OnClick","LeftButton")
        assert(f.has("|cffffce80SM Cath|r") and f.has("1/42") and f.hasButton("Scarlet Monastery - Cathedral"))
        search("not a destination")
        assert(f.has("No matching destinations") and not ranks:visible())
        search("Eastern Plaguelands")
        assert(f.has("|cffffce80Eastern Plaguelands|r") and ranks:visible())
        f.click("Settings")
        assert(not f.hasButton("Quick save") and not f.hasButton("All"))
        assert(not ranks:visible() and list.width==686)
        f.click("Interface")
        local current="Wide"
        for _,width in ipairs({"Standard","Narrow","Wide"}) do
            f.click("Window size: "..current)
            f.click(width)
            f.click("Destinations")
            assert(box.text=="Eastern Plaguelands" and f.has("5 of 8 with usable positions"))
            f.click("Coverage")
            assert(f.has("Selection optimisation") and f.hasButton("Stratholme"))
            f.click("Explore")
            assert(f.has("5 of 8 with usable positions"))
            search("")
            checkPlanning()
            search("barrow")
            checkApproaches()
            f.click("Area 2482")
            checkApproaches()
            search("Eastern Plaguelands")
            if width=="Narrow" then
                assert(not ranks:visible() and list.width==546)
                assert(f.seen("CLOSEST EXISTING NAVIGATOR").parent.parent==list)
                f.click("Clear")
                f.click("Stratholme")
                assert(list.scroll>0 and f.seen("CLOSEST EXISTING NAVIGATOR").y>f.button("Stratholme").y)
                search("Eastern Plaguelands")
            else
                assert(ranks:visible() and list.width==math.floor((width=="Wide" and 686 or 626)*.41))
            end
            f.click("Settings")
            current=width
        end
        f.click("Navigators")
        assert(list.width==686 and not ranks:visible() and box.text=="")
        C_Map.GetWorldPosFromMapPos=forward
    """,m.f)
    m.f.click("Close")


def northstar(source, main, nav, bundle):
    data = deepcopy(main)
    data[SAVES[0]]["characters"]["Player-Aster"]["navigators"]["Player-Sky"] = dict(name="Sky")
    def row(x, star):
        return dict(place="Inn", time=1699999999, favourite=star, label="Market",
                    point=dict(place="Inn", map=2548, x=x, y=.55, time=1699999900))
    data[SAVES[4]]=dict(version=1, mains={"Player-Aster":{
        "Player-Lyra":row(.5,False), "Player-Sky":row(.51,True)}})
    def load(m):
        m.vm.execute((HERE / "map_frames.lua").read_bytes(),m.f)
        m.g.WorldMapFrame.expect(m.g.WorldMapFrame,0,0)
        libraries=("LibStub.lua","CallbackHandler-1.0.lua","HereBeDragons-2.0.lua","HereBeDragons-Pins-2.0.lua")
        for name in libraries:
            m.vm.execute(bundle[name])
        m.vm.execute("originalProvider=WorldMapFrame.provider")
        for name in libraries:
            m.vm.execute(bundle[name])
        m.vm.execute("assert(originalProvider and originalProvider==WorldMapFrame.provider)")
        m.g.WorldMapFrame.loaded()
    n=Client(source, True, nav,solo=True)
    load(n)
    n.g.WorldMapFrame.expect(n.g.WorldMapFrame,0,0)
    mixed=deepcopy(data)
    first=dict(name="Harbour",category="Trading",note="Auction stall",icon="Star",
               map=2548,x=.5,y=.55,favourite=True)
    mixed["FlowNavTravelPlaces"]=dict(version=1,nextID=3,rows={
        1:first,2:dict(first,name="Dock",favourite=False,icon="Pin")})
    c=Client(source,saved=mixed,solo=True)
    load(c)
    c.vm.execute("""
        local f=...
        local map=WorldMapFrame
        local group=map:expect(4,1)
        group:fire("OnEnter")
        assert(f.has("Nearby markers") and f.has("Harbour") and f.has("Dock") and f.has("Lyra"))
        group:fire("OnLeave")
        f.cmd()
        f.click("Settings")
        f.click("Map")
        f.click("Personal markers: All personal")
        f.click("Favourites")
        map:expect(3,1)
        f.click("Navigator markers: All Navigators")
        f.click("Off")
        local single=map:expect(1,1)
        single:fire("OnEnter")
        assert(f.has("Auction stall") and f.has("Harbour") and f.has("50.0, 55.0"))
        single:fire("OnLeave")
        f.click("Travel")
        f.click("Remember Navigator positions: On")
        map:expect(1,1)
        f.click("Destinations")
        f.click("Filters")
        f.click("Personal")
        f.click("Unfavourite Harbour")
        map:expect(0,0)
        f.click("Favourite Dock")
        map:expect(1,1)
        f.click("Dock")
        f.click("Edit destination")
        f.click("Delete")
        f.click("Confirm delete")
        map:expect(0,0)
        f.click("Settings")
        if not f.hasButton("Personal markers: Favourites") then f.click("Map") end
        f.click("Personal markers: Favourites")
        f.click("All personal")
        map:expect(1,1)
        f.click("Personal markers: All personal")
        f.click("Off")
        map:expect(0,0)
    """,c.f)
    assert not c.g.sends and not c.g.invites
    m=Client(source,saved=main)
    companion=Client(source, True, nav)
    load(m)
    m.vm.execute("""
        function C_Map.GetBestMapForUnit(u) if u=="party1" then return 2548 end end
        function C_Map.GetPlayerMapPosition() return CreateVector2D(.5,.55) end
    """)
    exchange(m,companion)
    m.f.advance(5.1)
    exchange(m,companion)
    m.vm.execute("""
        local f=...
        local map=WorldMapFrame
        local pin=map:expect(1,1)
        pin:fire("OnEnter")
        assert(f.has("In party") and f.has("Just reported"))
        f.fight(true)
        f.advance(.8)
        assert(not f.has("L E Y L I N E R"))
        f.fight(false)
        f.group(0)
        pin=map:expect(1,1)
        pin:fire("OnEnter")
        assert(f.has("Saved position") and not f.has("In party"))
        f.cmd()
        f.click("Manage")
        f.click("Forget location")
        map:expect(0,0)
        assert(not f.has("L E Y L I N E R"))
    """,m.f)
    m=Client(source,saved=data,solo=True)
    load(m)
    m.vm.execute("""
        local f=...
        local map=WorldMapFrame
        local lib=LibStub("HereBeDragons-Pins-2.0")
        local add=lib.AddWorldMapIconMap
        local calls=0
        -- Simulate OpenMap observing registrations after the libraries load.
        function lib:AddWorldMapIconMap(owner,icon,id,x,y,flag)
            assert(id==2548 and x>=.5 and x<=.8 and y==.55)
            calls=calls+1
            return add(self,owner,icon,id,x,y,flag)
        end
        local first=map:expect(2,1)
        assert(lib.worldmapPins[first].worldMapShowFlag==2)
        first:fire("OnEnter")
        assert(f.has("L E Y L I N E R") and f.has("Sky") and f.has("Lyra") and f.has("1 minute ago"))
        first:fire("OnLeave")
        assert(not f.has("L E Y L I N E R"))
        local registry=LibStub.libs
        local key="HereBeDragons-Pins-2.0"
        registry[key]={}
        map:expect(0,0)
        registry[key]=lib
        map:expect(2,1)
        calls=0
        map.zoom=4000
        local one=map:expect(2,2)
        one:fire("OnEnter")
        assert(f.has("Market") and f.has("Riverglades"))
        one:fire("OnLeave")
        assert(calls==0)
        map.shown=false
        map:expect(0,0)
        map.shown=true
        map.zoom=1000
        map:expect(2,1)
        assert(calls==2)
        f.cmd()
        f.click("Settings")
        f.click("Map")
        f.click("Navigator markers: All Navigators")
        f.click("Favourites")
        local fav=map:expect(1,1)
        assert(lib.worldmapPins[fav].x==490)
        f.click("Marker size: 100%")
        f.click("125%")
        f.click("Highlight favourites: On")
        f.click("Show on continent maps: On")
        fav=map:expect(1,1)
        assert(fav.width==35 and lib.worldmapPins[fav].worldMapShowFlag==0)
        f.click("Navigator markers: Favourites")
        f.click("Off")
        map:expect(0,0)
        f.click("Navigator markers: Off")
        f.click("All Navigators")
        map:expect(2,1)
        f.click("Travel")
        f.click("Remember Navigator positions: On")
        map:expect(0,0)
        f.click("Remember Navigator positions: Off")
        map:expect(2,1)
        f.escape()
        local links=FlowNavTravelDirectory.mains["Player-Aster"]
        links["Player-Sky"].point.x=.5
        local merged=map:expect(2,1)
        merged:fire("OnEnter")
        assert(f.has("50.0, 55.0"))
        merged:fire("OnLeave")
        local previous=#f.objects
        for i=1,6 do
            map:expect(2,1)
            merged:fire("OnEnter")
            merged:fire("OnLeave")
        end
        assert(#f.objects==previous)
        links["Player-Sky"].point.x=.8
        map:expect(2,2)
        links["Player-Sky"].point=nil
        map:expect(1,1)
        links["Player-Lyra"].point.map=3001
        map:expect(0,0)
        assert(next(lib.worldmapPins)==nil)
        -- A foreign pin must survive our close and logout paths.
        local foreign=CreateFrame("Frame",nil,UIParent)
        assert(add(lib,"foreign",foreign,2548,.6,.5,2))
        local wrapped=lib.AddWorldMapIconMap
        function lib:AddWorldMapIconMap(...) error("unavailable") end
        links["Player-Lyra"].point.map=2548
        map:expect(1,0)
        lib.AddWorldMapIconMap=wrapped
        map:expect(2,1)
        map.shown=false
        map:expect(1,0)
        assert(lib.worldmapPins[foreign])
        map.shown=true
        map:expect(2,1)
        f.event("PLAYER_LEAVING_WORLD")
        map:expect(1,0)
        assert(lib.worldmapPins[foreign])
    """,m.f)
    assert not m.g.sends and not m.g.invites


def storage_guards(source, main):
    """The host name changes, but the paired store and generation still travel together."""
    db, session, state = SAVES[:3]
    # Login can write these two preferences before first registration.
    fresh = Client(source, solo=True)
    assert "No Leyliner registration found" in fresh.f.status()
    defaults = fresh.save()
    assert defaults[SAVES[3]] and defaults["FlowNavTravelLauncher"]
    resumed = Client(source, saved=defaults, solo=True, reload=True)
    resumed.f.cmd("init")
    resumed.f.cmd("confirm")
    assert resumed.g[db].settings.auto is False

    interrupted = Client(source, solo=True)
    interrupted.f.cmd("init")
    interrupted.f.advance(31)
    interrupted.f.cmd("confirm")
    assert interrupted.g[db] is None
    interrupted.f.cmd("init")
    interrupted.f.cmd("confirm")
    assert interrupted.g[db].settings.auto is False

    # Missing registration state must never hide an orphaned account or
    # character store. Verify preservation across both setup commands.
    for key in (*SAVES[4:], "FlowNavTravelFlights", "FlowNavTravelLearning",
                SAVES[3], "FlowNavTravelLauncher"):
        for value in ({"version": 99}, {"version": 1, "rows": {1: "keep"}}):
            if key in (SAVES[3], "FlowNavTravelLauncher") and value["version"] == 1:
                continue
            client = Client(source, saved={key: value}, solo=True)
            assert "blocked" in client.f.status(), key
            for cmd in ("init", "confirm"):
                assert "Preserve the saves" in diagnostic_summary(client, cmd)
            saved = client.save()
            assert saved[key] == value and all(saved[k] is None for k in SAVES[:3])
            assert not client.g.sends

    late = Client(source, solo=True)
    late.f.cmd("init")
    late.vm.execute("FlowNavTravelHistory={version=1,mains={}}")
    late.f.cmd("confirm")
    assert "blocked" in late.f.status() and late.g[db] is None
    assert late.save()["FlowNavTravelHistory"] == {"version": 1, "mains": {}}

    for missing in (session, db, state):
        partial = deepcopy(main)
        del partial[missing]
        client = Client(source, saved=partial, solo=True)
        client.f.cmd("init")
        client.f.cmd("confirm")
        assert "blocked" in client.f.status()
        assert client.g[missing] is None and not client.g.sends
    bad = deepcopy(main)
    bad[state]["generation"] += 1
    blocked = Client(source, saved=bad, solo=True)
    assert "blocked" in blocked.f.status() and not blocked.g.sends
    paused = deepcopy(main)
    paused[state]["paused"] = True
    client = Client(source, saved=paused, solo=True)
    assert "paused" in client.f.status() and not client.g.sends
    assert client.save()[session] == paused[session]
    client.f.cmd("resume")
    assert client.save()[state]["paused"]
    client.f.cmd("confirm")
    after = client.save()
    assert not after[state]["paused"]
    assert after[session]["generation"] == paused[session]["generation"] + 1
    assert after[session]["generation"] == after[state]["generation"]


def exercise(bundle, version):
    source = bundle["Leyliner.lua"]
    main, nav = register(source)
    storage_guards(source, main)
    mage = Client(source+b"\nmakeMage=newMageTeleports\n", saved=deepcopy(main), solo=True)
    before = mage.save()
    mage.vm.execute((HERE / "mage_teleports.lua").read_bytes(), mage.f)
    assert mage.save() == before and not mage.g.sends and not mage.g.invites
    assert "registered Main" in diagnostic_summary(Client(source, True, nav, solo=True), "teleports")
    pilot = Client(source, saved=deepcopy(main), solo=True)
    before = pilot.save()
    pilot.vm.execute((HERE / "walk_pilot.lua").read_bytes(), pilot.f)
    assert pilot.save() == before and not pilot.g.sends and not pilot.g.invites
    assert "registered Main" in diagnostic_summary(Client(source, True, nav, solo=True), "walks")
    saved=deepcopy(main)
    point=dict(map=2548,x=.788,y=.54,time=1699999990,place="Port")
    saved[SAVES[4]]=dict(version=1,mains={"Player-Aster":{"Player-Lyra":dict(
        point=point,time=point["time"],place="Port")}})
    saved["FlowNavTravelPlaces"]=dict(version=1,nextID=2,rows={1:dict(
        name="Camp",map=2548,x=.65,y=.84,icon="Pin",category="General",note="",favourite=True)})
    for width in ("wide", "narrow"):
        data=deepcopy(saved)
        data[SAVES[3]]["windowWidth"]=width
        walker=Client(source,saved=data,solo=True)
        before=walker.save()
        walker.vm.execute((HERE / "destination_walks.lua").read_bytes(),walker.f,
                          walker.vm.eval(b"function(f)\n"+(HERE / "map_focus.lua").read_bytes()+b"\nend"))
        assert walker.save()==before and not walker.g.sends and not walker.g.invites
    planner=Client(source,saved=saved,solo=True)
    before=planner.save()
    planner.vm.execute((HERE / "placement_walks.lua").read_bytes(),planner.f)
    assert planner.save()==before and not planner.g.sends and not planner.g.invites
    for shared in (False, True):
        c=Client(source,saved=main,solo=True)
        c.vm.execute((HERE / "picker_frames.lua").read_bytes(),c.f,shared)
        assert not c.g.popTravel() and not c.f.count() and not c.g.violations
    northstar(source, main, nav, bundle)
    proximity(source,main,nav)
    flight_discovery(source, main, nav)
    calibration(source, main, nav)
    compact_directory(source, main, nav)
    location_storage(source, main, nav)
    resize_grip(source, main, nav)
    responsive_directory(source, main, nav)
    preference_migration(source, main, nav)
    orbit_commands(source, main)
    orbit_search(source, main, nav)
    orbit_guide(source, main, nav)
    orbit_extended_layout(source, main)
    interface_preferences(source, main)
    orbit_window_preferences(source, main, version)
    orbit_sidebar_layers(source, main, nav)
    orbit_roster_layers(source, main)
    orbit_countdown(source, main)
    orbit_feedback(source, main, nav)
    orbit_linked_pair(source, main, nav)
    orbit_removal(source, main)
    orbit(source, main, nav)
    leyliner(source, main, nav)
    manual_invitation(source, main, nav)
    grouping_requirements(source, main, nav)
    automatic_group(source, main, nav)
    for addon in ("FlowNavigator", "FlowNavInvite", "FlowNavBridge", "FlowNavTravel"):
        c = Client(source, saved=main, conflict=addon)
        assert c.g.LeylinerMinimapButton is None
        assert "Disable" in c.f.status() and not c.g.popTravel()

    def pair(activate=True):
        m, n = Client(source, saved=main), Client(source, True, nav)
        exchange(m, n)
        assert m.f.has("Booty Bay") and m.f.has("One-shot")
        if activate:
            assert "/target party1\n/use Scroll of Liminal Passage" in m.g.prepared()
        assert not n.g.prepared()
        return m, n

    timing_and_loading(pair)
    journey_diagnostics(source, pair)
    cast_history(source, pair)
    statistics_overview(source, pair)
    history_controls(source, pair)
    mode_switch_races(pair)
    activation_races(pair)
    unfinished_activation(pair)
    summon_recovery(pair)
    arrival_interleavings(pair)
    arrival_route_changes(source, pair)
    travel_preferences(pair, source)
    travel_styling(pair, source)
    panel_and_inventory(pair)
    displayed_readiness(pair)
    spellcast_filter(pair)
    notification_preferences(source, main, nav)
    sound_previews(pair)
    m, n = pair()
    n.g.navButton.fire(n.g.navButton, "OnClick")
    exchange(m, n)
    assert m.f.has("Stay grouped") and n.f.has("Stay grouped")
    m.g.modeButton.fire(m.g.modeButton, "OnClick")
    exchange(m, n)
    assert m.f.has("One-shot") and n.f.has("One-shot")
    m.f.cmd("move")
    assert not m.g.prepared() and m.g.secure.parent.mouseEnabled
    m.f.cmd("reset")
    assert m.g.prepared() and not m.g.secure.parent.mouseEnabled
    m.f.cmd("sound")
    m.f.cmd("show")
    exchange(m, n)
    assert m.g.sounds == 1

    m, n = pair()
    m.f.cmd("stay")
    assert not m.g.prepared()
    exchange(m, n)
    assert m.f.has("Stay grouped") and m.g.prepared()
    n.g.location = "The Great Sea"
    n.f.event("ZONE_CHANGED")
    exchange(m, n)
    assert m.f.has("The Great Sea")
    m.cast()
    exchange(m, n)
    n.cast("party1")
    n.f.advance(1)
    assert not n.g.leaves and m.f.has("Liminal Passage")
    m.f.cmd("once")
    exchange(m, n)
    assert m.f.has("One-shot")
    m.cast(spell=1)
    assert not m.g.popTravel()
    # Activate the new mode after the completed Stay trip.
    assert m.g.boundTravel()
    m.cast(guid="trip")
    notice = m.g.popTravel()
    assert notice.startswith("L ") and not m.g.prepared()
    n.receive(notice, "WHISPER")
    n.receive(notice, sender="Stranger")
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves
    n.receive(notice)
    n.g.near = False
    n.f.advance(.5)
    n.g.near = True
    n.f.advance(.5)
    n.receive(notice)
    assert not n.g.leaves
    n.f.advance(.5)
    assert n.g.leaves == 1 and not n.g.prepared()
    n.f.group(0)
    assert "/logout" in n.g.prepared()
    n.f.group(2)
    assert not n.g.prepared()

    m, n = pair()
    m.g.rest = False
    assert not m.g.prepared()
    m.g.rest = True
    n.g.rest = False
    n.f.event("PLAYER_UPDATE_RESTING")
    exchange(m, n)
    assert not m.g.prepared()
    n.g.rest = True
    n.f.event("PLAYER_UPDATE_RESTING")
    exchange(m, n)
    assert m.g.prepared()
    m.f.cmd("stay")
    dropped = m.g.popTravel()
    m.f.advance(4)
    assert not m.g.prepared()
    exchange(m, n)
    n.receive(dropped)
    exchange(m, n)
    assert m.f.has("One-shot")
    m.f.advance(13)
    assert not m.g.prepared()

    # A delayed Main request must respect newer Navigator choices.
    m, n = pair()
    m.f.cmd("stay")
    delayed = m.g.popTravel()
    n.f.cmd("stay")
    n.f.cmd("once")
    n.receive(delayed)
    assert n.f.has("One-shot")

    # A previous cast cannot authorize departure after a round trip through Stay.
    m, n = pair()
    m.cast()
    old_cast = m.g.popTravel()
    n.f.cmd("stay")
    n.f.cmd("once")
    n.receive(old_cast)
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves
    exchange(m, n)
    assert m.g.boundTravel()
    m.cast(guid="distance-check")
    exchange(m, n)
    assert n.f.has("Awaiting arrival...")
    n.g.near = 0
    n.cast("party1")
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves

    # Ignore stale responses after a disband and regroup with the same peer.
    m, n = pair()
    n.f.event("ZONE_CHANGED")
    old_state = n.g.popTravel()
    m.cast()
    old_cast = m.g.popTravel()
    for c in m, n:
        c.f.group(0)
        c.f.group(2)
    m.receive(old_state)
    assert not m.g.prepared()
    exchange(m, n)
    n.receive(old_cast)
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves
    n.cast("party1")
    m.cast(guid="regrouped")
    exchange(m, n)
    n.f.advance(.5)
    n.f.advance(.5)
    assert n.g.leaves == 1
    n.f.advance(6)
    n.f.group(0)
    assert not n.g.prepared()

    m, n = pair()
    n.g.visible = False
    m.cast()
    exchange(m, n)
    n.cast("party1")
    n.f.advance(.5)
    n.f.advance(150)
    n.g.visible = True
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves
    # The Main also started a real One-shot wait. Advance both clocks.
    m.f.advance(151.5)
    exchange(m, n)
    assert m.g.prepared()
    m.f.fight(True)
    assert not m.g.prepared()
    m.f.fight(False)
    exchange(m, n)
    assert m.g.prepared()

    for interrupt in [lambda c: c.f.fight(True), lambda c: c.f.group(3),
                      lambda c: c.f.cmd("pause"), lambda c: c.f.disconnect(),
                      lambda c: c.vm.execute("FlowNavTravelDB.characters={}"),
                      lambda c: c.vm.execute("loaded.FlowNavigator=true"),
                      lambda c: c.vm.execute("replacement='Player-Other'")]:
        m, n = pair()
        m.cast()
        exchange(m, n)
        n.cast("party1")
        n.f.advance(.5)
        interrupt(m)
        interrupt(n)
        assert not m.g.prepared()
        n.f.advance(.5)
        assert not n.g.leaves and not n.g.prepared() and not m.g.violations


def destination_catalogue(source):
    """Run the actual local factories without loading any game or third-party addon."""
    assert b"Copyright (c) 2026 OpenMap contributors" in source
    assert b"cb40f458f81d3bf12d868185f23fa854596e1b80" in source
    vm = LuaRuntime()
    directory = (HERE.parent / "src/Core/Directory.lua").read_bytes()
    factories = source[source.index(b"local Personal = (function()"):source.index(b"local function newPanel(")]
    LuaRuntime().execute(b"local Directory=(function()\n" + directory + b"\nend)()\n"
                         + factories + (HERE / "rest_catalogue.lua").read_bytes())
    vm.execute(b"local Directory=(function()\n" + directory + b"\nend)()\n" + factories + rb"""
        local fallback=newDestinations()
        assert(#fallback.search("Map 2548")==1)
        local calls=0
        C_Map={GetMapInfo=function(id)
            calls=calls+1
            if id==1452 then return {mapID=id,name="Winterspring"} end
            if id==2548 then return {mapID=id,name="Riverglades"} end
            if id==2482 then return {mapID=id,name="Mount Hyjal"} end
            if id==1416 then return {mapID=id,name="|invalid"} end
            if id==1434 then return {mapID=id,name="Baie d'\195\137t\195\169"} end
            error("unavailable")
        end}
        local book=newDestinations()
        local search=book.search
        local all=search("")
        assert(#all==42 and #search("","raid")==8 and #search("","dungeon")==34)
        local seen,ids,world,maps,refs={},{},0,0,0
        for i,r in ipairs(all) do
            local d=r.destination
            assert(book.resolve(d.key)==d and (i==1 or all[i-1].destination.name<d.name))
            ids[d.instance]=true
            for _,p in ipairs(d.approaches) do
                refs=refs+1
                assert(p.area and p.area~="" and select(2,book.resolve(d.key,p.key))==p)
                if not seen[p.key] then
                    if p.map then
                        assert(not p.continent and p.map~=d.instance and p.x>0 and p.x<=1 and p.y>0 and p.y<=1)
                        maps=maps+1
                    else
                        assert(p.continent==0 or p.continent==1)
                        world=world+1
                    end
                end
                assert(not seen[p.key] or seen[p.key]==p)
                seen[p.key]=p
            end
        end
        local n=0
        for _ in pairs(ids) do n=n+1 end
        assert(n==36 and world==22 and maps==12 and refs==43)
        local wings=search("scarlet monastery")
        assert(#wings==4)
        for _,r in ipairs(wings) do
            assert(r.destination.instance==189 and r.destination.approaches[1]==wings[1].destination.approaches[1])
        end
        local hit=search("  sM cAth ")[1]
        assert(hit.field=="alias" and hit.text=="SM Cath" and hit.destination.name:find("Cathedral"))
        assert(#search("blackrock mountain","raid")==2 and #search("blackrock mountain","dungeon")==3)
        local barrow=search("Winterspring")[1]
        assert(barrow.field=="area" and barrow.approach.map==1452 and #barrow.destination.approaches==2)
        assert(#search("barrow")==1 and #search("barrow","dungeon")==0)
        local port=search("riverglades")[1]
        assert(port.destination.name=="Krol'dok Stronghold" and port.approach.x==.375 and port.approach.y==.373)
        assert(not book.resolve(barrow.destination.key,port.approach.key))
        local strat=search("eastern plaguelands")[1].approach
        assert(strat.continent==0 and strat.x==3392.3 and strat.y==-3378.5)
        assert(#search("Map 1416")==1 and #search("invalid")==0)
        assert(#search("\195\137t\195\169")==1 and #search("\195")==0)
        assert(#search("[")==0 and #search(".*")==0 and #search("|r")==0 and #search(nil)==0)
        assert(calls==12)
    """)


def run_travel_tests(bundle=None, version=travel.VERSION):
    if bundle is None:
        bundle = travel.bundle()
    art = {"StarOrbitMinimap.tga": (128, 128), "StarOrbitEmblem.tga": (256, 256),
           "ScenicHeader.tga": (1024, 256), "OrbitIcons.tga": (512, 128),
           "FeedbackIcons.tga": (128, 32), "Northstar.tga": (256, 64)}
    libraries = ["LibStub.lua", "CallbackHandler-1.0.lua", "HereBeDragons-2.0.lua", "HereBeDragons-Pins-2.0.lua"]
    fonts = {f"BarlowSemiCondensed-{weight}.ttf" for weight in ("Bold", "Medium", "SemiBold")}
    license_file = "BarlowSemiCondensed-OFL.txt"
    assert set(bundle) == {"Bindings.xml", "Leyliner.toc", "Leyliner.lua",
                           *art, *fonts, license_file, *libraries, "MapLibraries.txt", "LICENSE.txt", "NOTICES.txt"}
    for credit in (b"Nevcairiel", b"Ace3 Development Team", b"Public Domain"):
        assert credit in bundle["MapLibraries.txt"]
    assert b"SIL OPEN FONT LICENSE" in bundle[license_file]
    for font in fonts:
        assert bundle[font][:4] == b"\x00\x01\x00\x00"
    for file, (width, height) in art.items():
        data = bundle[file]
        assert data[2] == 2 and data[16:18] == bytes([32, 40])
        assert data[12:16] == width.to_bytes(2, "little") + height.to_bytes(2, "little")
        assert len(data) == 18 + width * height * 4
        assert data[21] == (255 if file in ("StarOrbitMinimap.tga", "ScenicHeader.tga") else 0)
    xml = ElementTree.fromstring(bundle["Bindings.xml"])
    assert xml.tag == "Bindings" and len(xml) == 1
    assert xml[0].tag == "Binding" and xml[0].attrib == {
        "name": "CLICK FlowNavTravelCast:LeftButton",
        "category": "BINDING_HEADER_LEYLINER"}
    assert not xml[0].text and not len(xml[0])
    toc = bundle["Leyliner.toc"].decode().splitlines()
    # Forever discovers root Bindings.xml automatically. Avoid a second load.
    assert [line.strip() for line in toc if line.strip() and not line.lstrip().startswith("#")] == [
        *libraries, "Leyliner.lua"]
    assert "## SavedVariables: " + ", ".join(SAVES) in toc
    assert ("## SavedVariablesPerCharacter: FlowNavTravelLauncher, FlowNavTravelFlights, "
            "FlowNavTravelLearning") in toc
    assert "## Interface: 16001" in toc and toc[-1] == "Leyliner.lua"
    # No fixed-origin terrain queries or legacy route rankings in the addon.
    for marker in (b"newEstimates", b"newFlightTimes", b"newNativeRoutes", b"newComparison", b"History.credit",
                   b"Estimated time saved", b"newWalkPilot", b"newWalkComparison", b"newPlacementWalks",
                   b"newDestinationWalks", b"Compare ground routes", b"EstimateWalks", b"WalkPath"):
        assert marker not in bundle["Leyliner.lua"], marker
    destination_catalogue(bundle["Leyliner.lua"])
    exercise(bundle, version)


if __name__ == "__main__":
    run_travel_tests()
