"""Pass only wire text and event metadata between independent Lua 5.1 clients."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

HERE = Path(__file__).resolve().parent
MODULES = HERE.parent / "src/Core"


def client(main):
    vm = LuaRuntime()

    def load(name, *args):
        return vm.execute((MODULES / (name + ".lua")).read_text(encoding="utf-8"), *args)

    database = load("Database")
    adapter = load("Adapter", load("Protocol", database), load("Session"), database)
    c = vm.execute((HERE / "adapter.lua").read_text(encoding="utf-8"), database, adapter, main)
    c.uiModule = load("RegistrationUI")
    return c


def expect(out, code, reason=None):
    assert out.transport in ("none", "sent", "failed", "unknown")
    assert isinstance(out.localSaved, bool) and isinstance(out.uncertain, bool)
    assert out.uncertain == (out.code == "completion-uncertain")
    assert out.code == code, (code, out.code, out.reason)
    if reason is not None:
        assert out.reason == reason, (reason, out.reason)
    return out


def duo():
    m, n = client(True), client(False)
    for c in (m, n):
        ready = expect(c.login("new"), "ready")
        assert ready.initialized and ready.available and ready.eligible
        expect(c.event("PLAYER_LOGIN"), "ignored", "already-ready")
        assert 1 <= c.store.FlowNavigatorSessionDB.generation <= 2**31
    return m, n


def deliver(src, dst, verb, code):
    body = src.pop()
    assert body.split()[1] == verb
    expect(src.receive(body, src.name), "ignored", "self")
    return expect(dst.receive(body, src.name), code)


def start(m, n, op="REGISTER"):
    left = expect(m.preview(op), "confirmation-required").prompt
    expect(m.decide(left, True), "wait-accept")
    right = deliver(m, n, "OFFER", "confirmation-required").prompt
    assert left.address == n.name and right.address == m.name
    return left, right


def agree(m, n, right):
    expect(n.decide(right, True), "wait-confirm")
    deliver(n, m, "ACCEPT", "wait-ack")


def finish(m, n):
    saved = deliver(m, n, "CONFIRM", "registration-saved-local")
    assert saved.localSaved and saved.transport == "sent"
    done = deliver(n, m, "ACK", "registration-complete")
    assert done.localSaved and done.transport == "none"
    assert m.link() == n.name and n.link() == m.name


def identity_checks():
    m, n = duo()
    left = m.preview("REGISTER").prompt
    m.decide(left, True)
    offer = m.pop()
    for sender in ("", "restricted", "Test Mage", "Test Mage-Other", "party1"):
        expect(n.receive(offer, sender), "identity-unavailable")
    for key, bad in [
        ("lookup", "Player-X"), ("lookup", n.id), ("lookup", "restricted"),
        ("missing", True), ("lookupError", True), ("extended", n.name),
        ("extended", "Test Mage-Other"), ("extended", "restricted"),
        ("address", "party1"), ("address", "Player"), ("address", "Raid2target"),
        ("address", "party1pet"), ("address", "Party1PetTarget"), ("address", "raid1pet"),
        ("address", "Arena2PetTarget-Realm"), ("address", "targettargetpet"),
        ("address", n.name), ("peer", n.id), ("size", 3), ("raid", True),
        ("online", False), ("combat", True),
    ]:
        previous = n[key]
        n[key] = bad
        expect(n.receive(offer), "identity-unavailable")
        n[key] = previous
    expect(n.receive(offer, m.name, "WHISPER"), "ignored", "wrong-route")
    expect(n.receive(offer, m.name, "PARTY", "FlowNav1"), "ignored", "wrong-route")
    expect(n.receive("restricted"), "identity-unavailable")
    expect(n.receive("x"*221), "invalid-packet")
    expect(n.receive("x"*220), "rejected", "malformed")
    expect(n.receive(offer.replace(n.id, "Player-X")), "rejected", "wrong-pair")
    assert n.sends == 0 and not n.link()
    right = expect(n.receive(offer), "confirmation-required").prompt
    expect(n.receive(offer), "ignored", "duplicate")
    expect(n.decide(right, False), "registration-declined")
    deliver(n, m, "DECLINE", "registration-declined")
    assert not m.link() and not n.link()


def interruptions():
    for event in ("GROUP_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "UNIT_CONNECTION",
                  "PLAYER_LEAVING_WORLD", "LOCAL_REVOCATION"):
        m, n = duo()
        left, right = start(m, n)
        expect(n.event(event), "registration-interrupted")
        if event == "PLAYER_LEAVING_WORLD":
            expect(n.receive("REGISTER OFFER next - Player-M Player-N"), "not-ready")
            expect(n.preview("REGISTER"), "not-ready")
            expect(n.event("PLAYER_ENTERING_WORLD"), "ready")
        expect(n.decide(right, True), "ignored", "idle")
        expect(m.cancel(left), "registration-cancelled")
        assert not m.link() and not n.link() and n.sends == 0
    m, n = duo()
    _, right = start(m, n)
    n.peer = "Player-Other"
    expect(n.decide(right, True), "registration-interrupted", "duo-changed")
    assert not n.sends
    m, n = duo()
    _, right = start(m, n)
    m.time = n.time = 29
    agree(m, n, right)
    expect(m.tick(), "pending", "wait-ack")
    m.time = n.time = 30
    out = expect(m.receive("unrelated", n.name, "WHISPER"), "completion-uncertain", "timeout")
    assert out.interruption.uncertain
    expect(n.tick(), "registration-interrupted", "timeout")
    expect(n.receive(m.pop()), "ignored", "idle")
    assert not m.link() and not n.link()
    m, n = duo()
    left = m.preview("REGISTER").prompt
    expect(m.advance(20), "pending", "prompt")
    expect(m.decide(left, True), "wait-accept")
    expect(m.advance(29), "pending", "wait-accept")
    expect(m.advance(1), "registration-interrupted", "timeout")
    assert m.sends == 1
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    initial = m.store.FlowNavigatorSessionDB.generation
    expect(m.replace(), "completion-uncertain", "counter-changed")
    assert m.store.FlowNavigatorSessionDB.generation == initial + 1
    expect(m.tick(), "ignored", "idle")


def transport_checks():
    m = client(True)
    m.prefixCode = 2
    expect(m.login("new"), "transport-failed", "prefix-unavailable")
    assert not m.store.FlowNavigatorSessionDB
    m.prefixCode, m.registered = 1, False
    expect(m.login("new"), "transport-failed")
    m.registered = True
    expect(m.login("new"), "ready")
    # All seven outgoing verbs under each of eight transport failures.
    for verb in ("OFFER", "ACCEPT", "CONFIRM", "ACK", "CANCEL", "DECLINE", "REVIEW"):
        for fault, transport, why in [
            (None, "unknown", "send-unconfirmed"), (False, "unknown", "send-unconfirmed"),
            (3, "failed", "throttled"), (8, "failed", "throttled"),
            (9, "unknown", "send-unconfirmed"), ("restricted", "unknown", "send-error"),
            ("throws", "unknown", "send-error"), ("prefix", "failed", "prefix-unavailable"),
        ]:
            transport_failure(verb, fault, transport, why)
    transport_failure("CONFIRM", 5, "failed", "send-rejected")


def transport_failure(verb, fault, transport, why):
    m, n = duo()
    c = m if verb in ("OFFER", "CONFIRM", "CANCEL") else n
    if verb == "OFFER":
        left = m.preview("REGISTER").prompt
    elif verb != "REVIEW":
        left, right = start(m, n)
        if verb == "CONFIRM":
            expect(n.decide(right, True), "wait-confirm")
        elif verb in ("CANCEL", "ACK"):
            agree(m, n, right)
            if verb == "CANCEL":
                m.pop()  # CONFIRM already in flight
    if fault == "prefix":
        c.registered = False
    elif fault == "throws":
        c.throwSend = True
    else:
        c.sendCode = fault
    before = c.sends
    if verb == "OFFER":
        out = m.decide(left, True)
    elif verb in ("ACCEPT", "DECLINE"):
        out = n.decide(right, verb == "ACCEPT")
    elif verb == "CANCEL":
        out = m.cancel(left)
    elif verb == "CONFIRM":
        out = m.receive(n.pop())
    elif verb == "ACK":
        out = n.receive(m.pop())
    else:
        out = n.receive("REFRESH OFFER test - Player-M Player-N")

    if fault == "prefix" and verb in ("REVIEW", "CONFIRM", "ACK"):
        # A missing prefix blocks the incoming packet before a local save or reply.
        expect(out, "transport-failed" if verb == "REVIEW" else "registration-interrupted",
               "prefix-unavailable")
        assert out.transport == "none" and not out.localSaved and not out.uncertain
        assert c.sends == before and not m.link() and not n.link()
        assert not m.outbox and not n.outbox
        expect(c.tick(), "ignored", "idle")
        return
    if verb == "DECLINE":
        expect(out, "registration-declined")
    elif verb == "REVIEW":
        expect(out, "review-required", "unregistered")
    elif verb in ("ACK", "CANCEL") or (verb == "CONFIRM" and transport == "unknown"):
        expect(out, "completion-uncertain")
    else:
        expect(out, "transport-failed", why)
    assert (out.transport, out.transportReason) == (transport, why)
    assert out.localSaved == (verb == "ACK")
    if out.interruption:
        assert out.interruption.uncertain == out.uncertain
    expect(c.tick(), "ignored", "idle")
    assert c.sends == before + (fault != "prefix")
    assert not m.link() and bool(n.link()) == (verb == "ACK")
    assert not m.outbox and not n.outbox


def recovery():
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    old_confirm = m.pop()
    expect(n.receive(old_confirm), "registration-saved-local")
    lost_ack = n.pop()
    assert n.link() and not m.link()
    m.time = 31
    expect(m.tick(), "completion-uncertain", "timeout")
    for c in (m, n):
        expect(c.login("existing"), "ready")
    _, right = start(m, n)
    agree(m, n, right)
    expect(n.receive(old_confirm), "rejected", "unmatched")
    expect(m.receive(lost_ack), "rejected", "unmatched")
    finish(m, n)
    old_main, old_nav = m.name, n.name
    m.name = n.address = "Renamed Mage-Realm"
    n.name = m.address = "Renamed Traveler-Realm"
    expect(m.preview("REGISTER"), "rejected", "refresh-required")
    left, right = start(m, n, "REFRESH")
    assert left.previous == old_nav and right.previous == old_main
    agree(m, n, right)
    finish(m, n)
    _, right = start(m, n)
    agree(m, n, right)
    n.remove()
    expect(n.receive(m.pop()), "ignored", "idle")
    assert not n.link()
    expect(m.event("UNIT_CONNECTION"), "completion-uncertain")


def conflicts():
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    finish(m, n)
    n.remove()
    left = m.preview("REFRESH").prompt
    expect(m.decide(left, True), "wait-accept")
    out = deliver(m, n, "OFFER", "review-required")
    assert out.reason == "unregistered" and "unregistered" not in n.outbox
    deliver(n, m, "REVIEW", "review-required")
    assert m.link() and not n.link()
    left, right = start(m, n)
    agree(m, n, right)
    confirm = m.pop()
    expect(m.cancel(left), "completion-uncertain")
    deliver(m, n, "CANCEL", "registration-cancelled")
    expect(n.receive(confirm), "ignored", "idle")
    assert not n.link()


def database_binding():
    for replace in (False, True):
        broken = client(True)
        broken.detach(replace)
        expect(broken.login("new"), "database-unavailable", "database-changed")
        assert not broken.store.FlowNavigatorSessionDB
        for stage in ("CONFIRM", "ACK"):
            m, n = duo()
            _, right = start(m, n)
            agree(m, n, right)
            if stage == "CONFIRM":
                c, packet = n, m.pop()
                code = "registration-interrupted"
            else:
                deliver(m, n, "CONFIRM", "registration-saved-local")
                c, packet = m, n.pop()
                code = "completion-uncertain"
            c.detach(replace)
            before = c.sends
            out = expect(c.receive(packet), code, "database-changed")
            assert out.interruption.uncertain == (stage == "ACK")
            assert not c.link() and not c.activeLink() and not out.localSaved
            assert not c.outbox and c.sends == before
            expect(c.event("PLAYER_LOGIN"), "not-ready", "database-changed")
            expect(c.preview("REGISTER"), "not-ready")
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    n.detachOnLookup = True
    expect(n.receive(m.pop()), "registration-interrupted", "database-changed")
    assert not n.link() and not n.outbox


def readiness():
    m, n = duo()
    _, right = start(m, n)
    n.size = 1
    solo = expect(n.status(), "registration-interrupted", "duo-changed")
    assert solo.initialized and not solo.eligible
    n.size = 2
    assert n.status().eligible
    expect(n.decide(right, True), "ignored", "idle")
    assert not n.sends
    m.time = 30
    expect(m.status(), "registration-interrupted", "timeout")
    assert m.status().eligible
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    m.peer = "Player-Other"
    changed = expect(m.status(), "completion-uncertain", "duo-changed")
    assert changed.interruption.uncertain
    m.peer = n.id
    deliver(m, n, "CONFIRM", "registration-saved-local")
    deliver(n, m, "ACK", "ignored")
    assert n.link() and not m.link()
    for bad in ("", "bad guid", "x"*65, 123):
        m.peer = bad
        assert not m.status().eligible
        expect(m.preview("REGISTER"), "identity-unavailable")
    for reason in ("database-changed", "counter-changed", "invalid-clock", "prefix-unavailable"):
        m, _ = duo()
        expect(m.event("PLAYER_LEAVING_WORLD"), "ignored")
        away = expect(m.status(), "not-ready", "leaving-world")
        assert away.initialized and not away.available and not away.eligible
        if reason == "database-changed":
            m.detach(True)
            code = "database-unavailable"
        elif reason == "prefix-unavailable":
            m.registered = False
            code = "transport-failed"
        else:
            if reason == "counter-changed":
                m.store.FlowNavigatorSessionDB.generation += 1
            else:
                m.time = -1
            code = "session-unavailable"
        out = expect(m.event("PLAYER_ENTERING_WORLD"), code, reason)
        assert not out.available and not out.eligible
    m, _ = duo()
    m.size = 1
    solo = expect(m.status(), "ready")
    assert solo.initialized and solo.available and not solo.eligible
    expect(m.preview("REGISTER"), "identity-unavailable")
    m.size = 2
    assert m.status().eligible


def connections():
    m, n = duo()
    _, right = start(m, n)
    n.target = "Player-Other"
    expect(n.event("UNIT_CONNECTION", "target", False), "ignored", "unrelated-unit")
    agree(m, n, right)
    finish(m, n)
    for unit, target in [("player", None), ("party1", None), ("target", "Player-M"),
                         ("target", None), ("target", "restricted"), ("restricted", None)]:
        m, n = duo()
        start(m, n)
        n.target = target
        expect(n.event("UNIT_CONNECTION", unit, False), "registration-interrupted")
    m, n = duo()
    start(m, n)
    n.peer, n.target = "Player-Changed", "Player-Other"
    expect(n.event("UNIT_CONNECTION", "target", False), "registration-interrupted", "duo-changed")


def run_adapter_tests():
    m, n = duo()
    _, right = start(m, n)
    agree(m, n, right)
    assert not m.link() and not n.link()
    finish(m, n)
    assert m.sends == n.sends == 2
    identity_checks()
    interruptions()
    transport_checks()
    recovery()
    conflicts()
    database_binding()
    readiness()
    connections()
    m, n = duo()
    start(m, n)
    m.store.FlowNavigatorSessionDB.generation = 2
    expect(m.tick(), "registration-interrupted", "counter-changed")
    expect(m.preview("REGISTER"), "not-ready")
    n.time = -1
    expect(n.tick(), "registration-interrupted", "invalid-clock")
    expect(client(True).login("existing"), "session-unavailable", "invalid-counter")
    m, n = duo()
    _, right = start(m, n)
    n.time = 8
    expect(n.tick(), "pending", "prompt")
    n.time = 7
    expect(n.decide(right, True), "registration-interrupted", "invalid-clock")
    assert n.sends == 0
