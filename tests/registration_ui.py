"""Exercise the controls rendered by two isolated registration controllers."""
from adapter_clients import client, duo


def screens():
    main, nav = duo()
    for c in (main, nav):
        c.mount()
        assert not c.command("/fnav") and not c.command("/fnav invite")
        assert c.screen is None
    assert main.command("/fnav settings")
    return main, nav


def click(c, key):
    button = c.screen.controls[key]
    assert button is not None, key
    button.click()


def send(src, dst):
    return dst.forward("CHAT_MSG_ADDON", "FlowNav2", src.pop(), "PARTY", src.name)


def offer(m, n, action="register"):
    click(m, action)
    assert m.screen.prompt.main == m.name and m.screen.prompt.navigator == n.name
    assert m.screen.controls.approve.label == "Send request"
    assert not m.outbox
    click(m, "approve")
    assert send(m, n).code == "confirmation-required"
    assert n.screen.prompt.nonBlocking and n.screen.controls.approve.label == "Accept"
    assert n.screen.prompt.main == m.name and n.screen.prompt.navigator == n.name


def accept(m, n):
    click(n, "approve")
    assert send(n, m).code == "wait-ack"
    assert m.screen.controls.cancel.label == "Stop waiting"


def complete(m, n):
    accept(m, n)
    assert send(m, n).localSaved
    assert "locally" in n.screen.message
    assert send(n, m).localSaved
    assert m.link() == n.name and n.link() == m.name
    assert not m.screen.prompt and not n.screen.prompt


def registration():
    m, n = screens()
    assert m.screen.role == "Unregistered" and m.screen.intro
    offer(m, n)
    assert not n.screen.open
    n.key("ENTER")
    assert not n.outbox and not n.link()
    n.time = 10.1
    n.poll()
    assert n.screen.prompt.seconds == 20
    click(n, "decline")
    send(n, m)
    assert "declined" in m.screen.message and not n.link() and not m.link()
    offer(m, n)
    complete(m, n)
    assert m.screen.count == 1 and m.screen.role == "Main"
    assert m.screen.rows[1].name == n.name and not m.screen.controls.register
    n.command("/fnav settings")
    assert n.screen.role == "Navigator" and n.screen.rows[1].name == m.name
    assert not n.screen.controls.register
    click(n, "manage1")
    assert not n.screen.controls.refresh and not n.screen.controls.retry
    click(n, "back")
    old_m, old_n = m.name, n.name
    m.name = n.address = "Renamed Mage-Realm"
    n.name = m.address = "Renamed Traveler-Realm"
    m.poll()
    click(m, "manage1")
    assert not m.screen.controls.retry
    offer(m, n, "refresh")
    assert m.screen.prompt.previous == old_n and m.screen.prompt.current == n.name
    assert n.screen.prompt.previous == old_m and n.screen.prompt.current == m.name
    complete(m, n)
    assert "refreshed" in m.screen.message and m.screen.count == 1
    click(n, "manage1")
    click(n, "remove")
    assert "from this account?" in n.screen.manage.confirm
    assert "other account keeps its registration" in n.screen.manage.confirm
    n.key("ESCAPE")
    assert n.link()
    click(n, "manage1")
    click(n, "remove")
    click(n, "confirmRemove")
    assert n.screen.role == "Unregistered" and not n.link() and m.link()
    click(m, "manage1")
    offer(m, n, "retry")
    complete(m, n)
    assert m.screen.count == 1


def interruptions():
    m, n = screens()
    click(m, "register")
    stale = m.screen.controls.approve.click
    m.time = 30
    stale()
    assert not m.outbox and not m.screen.prompt and "expired" in m.screen.message
    offer(m, n)
    assert m.screen.prompt.seconds == 30
    stale = n.screen.controls.approve.click
    n.forward("GROUP_ROSTER_UPDATE")
    stale()
    assert not n.screen.prompt and not n.outbox
    m.key("ESCAPE")
    send(m, n)
    offer(m, n)
    stale()
    assert n.screen.prompt and not n.outbox
    n.time = 31
    n.poll()
    assert "expired" in n.screen.message and not n.screen.prompt
    m.time += 31
    m.poll()
    offer(m, n)
    accept(m, n)
    click(m, "cancel")
    assert m.screen.warning and not m.link()
    m, n = screens()
    offer(m, n)
    accept(m, n)
    n.throwSend = True
    assert send(m, n).uncertain
    assert "Saved locally" in n.screen.warning and n.link() and not m.link()
    m.time = 30
    m.poll()
    assert "Check both" in m.screen.warning
    click(m, "dismiss")
    n.throwSend = False
    offer(m, n)
    complete(m, n)
    assert m.screen.count == 1


def management():
    m, n = screens()
    for i in range(12):
        m.seed("Peer-"+str(i), "Partner %02d" % (11-i))
    m.seed("Peer-other", "Partner 00")
    m.size = 1
    m.poll()
    assert m.screen.count == 13 and len(m.screen.rows) == 6
    assert m.screen.pageSize == 6 and len(m.screen.roster) == 13
    assert not m.screen.roster[7].control and not m.screen.roster[7].peer
    assert "Group" in m.screen.rows[1].detail and "Group" in m.screen.rows[2].detail
    assert not m.screen.controls.register
    click(m, "manage1")
    assert not m.screen.controls.remove
    click(m, "back")
    m.scroll(-1)
    click(m, "next")
    assert len(m.screen.rows) == 1 and not m.screen.controls.next
    assert not m.screen.roster[1].control and m.screen.roster[13].control == "manage1"
    assert not m.screen.controls.manage2
    m.scroll(1)
    assert m.screen.rows[1].name == "Partner 05"
    click(m, "previous")
    m.size, m.peer = 2, "Peer-11"
    m.poll()
    assert m.screen.rows[1].detail != m.screen.rows[2].detail
    click(m, "manage1")
    click(m, "remove")
    assert m.screen.manage.detail == "Current party member"
    m.size = 1
    click(m, "confirmRemove")
    assert m.screen.count == 13
    m.size = 2
    m.poll()
    click(m, "manage1")
    click(m, "remove")
    click(m, "confirmRemove")
    assert m.screen.count == 12 and not m.db.characters[m.id].navigators["Peer-11"]
    assert m.db.characters[m.id].navigators["Peer-other"]
    click(m, "manage1")
    click(m, "remove")
    m.detach(True)
    click(m, "confirmRemove")
    assert m.db.characters[m.id].navigators["Peer-other"]
    assert not m.screen.controls.register and not m.screen.controls.confirmRemove


def failures():
    m, n = screens()
    m.seed("Former-peer", n.name)
    click(m, "register")
    assert "separate link" in m.screen.prompt.text
    click(m, "decline")
    assert not m.outbox and not m.link()
    for key, value, hint in [("size", 1, "two-person"), ("size", 3, "two-person"),
                             ("combat", True, "combat"), ("raid", True, "Raid groups aren't supported."),
                             ("online", False, "online"), ("extended", "Other", "verify")]:
        m, _ = screens()
        m[key] = value
        m.poll()
        assert hint in m.screen.hint and not m.screen.controls.register
    m, n = screens()
    m.peer = "Player-Changed"
    click(m, "register")
    assert not m.screen.prompt and not m.outbox and "party" in m.screen.message
    m, n = screens()
    click(m, "register")
    m.sendCode = 3
    click(m, "approve")
    assert "Too many" in m.screen.message and not m.screen.prompt
    m, n = screens()
    n.seed("Another", "Another Navigator")
    click(m, "register")
    click(m, "approve")
    send(m, n)
    assert "roles" in n.screen.message and not n.screen.prompt
    send(n, m)
    assert "Check both characters' registrations" in m.screen.message and not m.link()
    assert "roles" not in m.screen.message and "Another Navigator" not in m.screen.message
    m, n = screens()
    offer(m, n)
    n.throwSend = True
    click(n, "decline")
    assert "declined" in n.screen.message and "notified" in n.screen.message


def overlapping_requests():
    m, n = screens()
    offer(m, n)
    accept(m, n)
    m.pop()  # CONFIRM lost. The main cannot know whether it arrived.
    m.time = n.time = 31
    n.poll()
    n.command("/fnav settings")
    click(n, "register")
    click(n, "approve")
    send(n, m)
    assert not m.screen.warning and not m.screen.controls.dismiss
    assert m.screen.prompt.main == n.name
    assert m.screen.controls.approve.label == "Accept"
    assert not m.outbox
    m.key("ESCAPE")
    assert m.screen.warning and m.screen.controls.dismiss
    click(m, "dismiss")
    assert not m.screen.warning
    send(m, n)
    assert not m.link() and not n.link()
    m, n = screens()
    m.seed("Peer-1", "Old Name")
    m.poll()
    click(m, "manage1")
    click(m, "remove")
    stale = m.screen.controls.confirmRemove.click
    n.command("/fnav settings")
    click(n, "register")
    click(n, "approve")
    conflict = send(n, m)
    assert conflict.code == "review-required" and conflict.reason == "role-conflict"
    assert not m.screen.prompt
    stale()
    assert m.db.characters[m.id].navigators["Peer-1"]
    # A registered Navigator can receive a legitimate retry during removal.
    m, n = screens()
    offer(m, n)
    complete(m, n)
    n.command("/fnav settings")
    click(n, "manage1")
    click(n, "remove")
    stale = n.screen.controls.confirmRemove.click
    click(m, "manage1")
    offer(m, n, "retry")
    assert n.screen.prompt and not n.screen.manage and not n.screen.controls.confirmRemove
    stale()
    assert n.link() and not n.outbox and n.screen.controls.approve
    complete(m, n)


def removal_safety():
    for main in (True, False):
        m, n = screens()
        offer(m, n)
        complete(m, n)
        c = m if main else n
        c.command("/fnav settings")
        click(c, "manage1")
        click(c, "remove")
        c.replaceLink()
        click(c, "confirmRemove")
        assert c.link() and not c.screen.manage
        click(c, "manage1")
        click(c, "remove")
        stale = c.screen.controls.confirmRemove.click
        c.forward("LOCAL_REVOCATION")
        stale()
        assert c.link() and not c.screen.controls.confirmRemove
        click(c, "manage1")
        click(c, "remove")
        c.store.FlowNavigatorSessionDB.generation += 1
        click(c, "confirmRemove")
        assert c.link() and c.screen.count == 1
        click(c, "manage1")
        assert not c.screen.controls.remove


def messaging_outage():
    for initial in (False, True):
        c = client(True)
        c.registered = not initial
        assert c.login("new").code == ("transport-failed" if initial else "ready")
        c.mount()
        c.seed(c.peer, c.address)
        c.registered = False
        c.command("/fnav settings")
        assert c.screen.count == 1 and not c.screen.controls.register
        click(c, "manage1")
        assert not c.screen.controls.refresh and not c.screen.controls.retry
        click(c, "remove")
        click(c, "confirmRemove")
        assert not c.link() and not c.sends
        c.seed(c.peer, c.address)
        c.seed("Other-peer", c.address)
        c.poll()
        assert c.screen.rows[1].detail != c.screen.rows[2].detail
        assert not c.screen.controls.register
        click(c, "manage1" if c.screen.rows[1].detail == "Current party member" else "manage2")
        assert c.screen.controls.remove and not c.screen.controls.refresh
        click(c, "remove")
        c.size = 1
        click(c, "confirmRemove")
        assert c.link() and c.screen.count == 2 and not c.sends
    for field in ("FlowNavigatorSessionDB", "FlowNavigatorDB"):
        c = client(True)
        c.registered = False
        c.login("new")
        c.mount()
        c.seed(c.peer, c.address)
        c.command("/fnav settings")
        old = c.store[field]
        c.store[field] = False
        c.poll()
        c.store[field] = old
        c.poll()
        click(c, "manage1")
        assert not c.screen.controls.remove and c.link()
        assert c.forward("PLAYER_LOGIN").code == "not-ready"
    c = client(True)
    c.registered = False
    c.login("restored")
    c.mount()
    c.seed(c.peer, c.address)
    c.command("/fnav settings")
    click(c, "manage1")
    assert not c.screen.controls.remove


def stable_input():
    m, n = screens()
    m.poll()
    assert m.renders == 1
    offer(m, n)
    approve = n.screen.controls.approve.click
    renders = n.renders
    for _ in range(50):
        n.forward("CHAT_MSG_ADDON", "Other", "noise", "GUILD", "Other")
    assert n.renders == renders
    n.time = 7
    n.poll()
    assert n.screen.prompt.seconds == 23
    approve()
    assert n.sends == 1 and n.screen.controls.cancel
    approve()
    assert n.sends == 1
    n.time = 30
    n.forward("CHAT_MSG_ADDON", "Other", "noise", "GUILD", "Other")
    assert not n.screen.prompt and "expired" in n.screen.message


def partial_registration():
    m, n = screens()
    offer(m, n)
    accept(m, n)
    n.throwSend = True
    assert send(m, n).uncertain
    n.throwSend = False
    m.time = 31
    m.poll()
    assert n.name in m.screen.warning and m.name in n.screen.warning
    return m, n


def assert_refresh_first(message):
    assert message.index("both") < message.index("Refresh name") < message.index("Only remove")
    assert "can't refresh" in message and "confirmed it's obsolete" in message


def recovery_guidance():
    m, n = partial_registration()
    offer(m, n)
    complete(m, n)
    assert not m.screen.warning and not n.screen.warning
    m, n = partial_registration()
    m.name = n.address = "New Main"
    m.poll()
    click(m, "register")
    click(m, "approve")
    assert send(m, n).reason == "refresh-required"
    assert_refresh_first(n.screen.message)
    assert send(n, m).code == "review-required"
    assert "/fnav settings" in m.screen.message and not m.link() and n.link()
    m, n = screens()
    offer(m, n)
    complete(m, n)
    n.seedAlt("Player-Extra")
    m.name = n.address = "New Main"
    m.poll()
    click(m, "manage1")
    click(m, "refresh")
    assert "partner" in m.screen.prompt.text and not m.screen.prompt.previous
    click(m, "approve")
    send(m, n)
    assert "2 Navigators" in n.screen.prompt.text
    assert n.screen.prompt.current == m.name and n.screen.prompt.previous == "Test Mage-Realm"
    complete(m, n)
    assert n.db.mainAddresses[m.id].name == m.name

    # A second Navigator added before consent changes the scope of the refresh.
    m.name = n.address = "Newer Main"
    m.poll()
    click(m, "manage1")
    offer(m, n, "refresh")
    n.seedAlt("Player-Third")
    click(n, "approve")
    assert not n.outbox and not n.screen.prompt and "changed" in n.screen.message
    assert n.link() == "New Main"

    # A renamed Navigator missing its side cannot be repaired by REFRESH alone.
    m, n = screens()
    offer(m, n)
    complete(m, n)
    n.remove()
    n.name = m.address = "New Navigator"
    m.poll()
    click(m, "manage1")
    click(m, "refresh")
    click(m, "approve")
    assert send(m, n).reason == "unregistered"
    assert_refresh_first(n.screen.message)
    assert not n.link() and m.link()
    assert send(n, m).code == "review-required"
    assert_refresh_first(m.screen.message)


def warning_scope():
    m, n = partial_registration()
    other = client(False)
    other.id, other.name = "Player-Third", "Other Traveler"
    other.login("new")
    other.mount()
    m.peer, m.address = other.id, other.name
    m.poll()
    stale_dismiss = m.screen.controls.dismiss.click
    offer(m, other)
    stale_dismiss()
    assert m.screen.prompt and not m.screen.warning and not m.screen.controls.dismiss
    complete(m, other)
    assert n.name in m.screen.warning and other.name not in m.screen.warning
    m.peer, m.address = n.id, n.name
    m.poll()
    offer(m, n)
    complete(m, n)
    assert not m.screen.warning and not n.screen.warning
    # Uncertain refresh and registration have separate recovery outcomes.
    click(m, "manage2" if m.screen.rows[2].name == n.name else "manage1")
    offer(m, n, "refresh")
    accept(m, n)
    send(m, n)
    n.pop()
    m.time += 31
    m.poll()
    assert "Name refresh" in m.screen.warning
    click(m, "manage2" if m.screen.rows[2].name == n.name else "manage1")
    offer(m, n, "retry")
    complete(m, n)
    assert "Name refresh" in m.screen.warning
    click(m, "manage2" if m.screen.rows[2].name == n.name else "manage1")
    offer(m, n, "refresh")
    complete(m, n)
    assert not m.screen.warning


def run_ui_tests():
    registration()
    interruptions()
    management()
    failures()
    overlapping_requests()
    removal_safety()
    messaging_outage()
    stable_input()
    recovery_guidance()
    warning_scope()
