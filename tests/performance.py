"""Deterministic Main-side work budgets and synthetic travel fault scenarios."""
from copy import deepcopy

from native_travel import Client, exchange, register, travel

# Each probe is inserted into a private copy of the assembled Lua. A moved or
# duplicated site must be reviewed, never silently reported as zero work.
PROBES = {
    "checks": "local function validateRecords(db)",
    "lists": "function Database.links(db, id)",
    "rows": "for peer, link in pairs(db.characters[id].navigators) do",
    "polls": "local function poll()",
    "queries": "local function query(r,want)",
    "draws": "function panel:draw(db,kind,name,line,once,count,tone)",
    "layouts": "stock:ClearAllPoints()",
}

# Baseline at 00b100b. Rows are per registered Navigator. The other
# counters are totals for each window, regardless of roster size.
#                 checks lists rows polls queries draws layouts
LIMITS = {
    "solo":       (66,     0,    0,   33,    0,    33,    0),
    "paired":     (241,   69,   69,   33,    1,    34,   34),
    "window":     (666,  154,  154,   33,    1,    34,   34),
    "malformed":  (400,  100,  100,    0,    0,   100,  100),
    "wrong-peer": (700,  200,  200,    0,    0,   100,  100),
    "lost":       (1433, 411,  411,  200,   11,   200,  200),
}


def instrument(source):
    text = source.decode("utf-8")
    for key, site in PROBES.items():
        assert text.count(site) == 1, ("Review performance probe", key, site)
        text = text.replace(site, site + f" leyWork.{key}=leyWork.{key}+1 ")
    return "leyWork = {" + ",".join(k + "=0" for k in PROBES) + "}\n" + text


def reset(client):
    for key in PROBES:
        client.g.leyWork[key] = 0


def check(client, scenario, size=1):
    counts = dict(client.g.leyWork)
    print(scenario, size, *(counts[k] for k in PROBES))
    for key, maximum in zip(PROBES, LIMITS[scenario], strict=True):
        if key == "rows":
            maximum *= size
        assert counts[key] <= maximum, (scenario, size, key, counts[key], maximum)
    if scenario == "window":
        assert all(counts[k] > 0 for k in PROBES), ("Inactive performance probe", counts)
    assert not client.g.violations


def pair(source, main, nav):
    m, n = Client(source, saved=main), Client(source, True, nav)
    exchange(m, n)
    assert m.f.has("Booty Bay") and m.f.has("One-shot")
    return m, n


def stationary(source, main, nav):
    for size in (1, 10, 40):
        saved = deepcopy(main)
        rows = saved["FlowNavTravelDB"]["characters"]["Player-Aster"]["navigators"]
        for i in range(size - 1):
            rows[f"Player-X{i}"] = {"name": f"X{i}"}
        assert len(rows) == size
        for scenario in ("solo", "paired", "window"):
            if scenario == "solo":
                m, n = Client(source, saved=saved, solo=True), None
            else:
                m, n = pair(source, saved, nav)
            if scenario == "window":
                m.f.cmd()
                assert m.f.hasButton("Close")
            reset(m)
            for _ in range(600):
                m.f.advance(1 / 60)
                if n:
                    n.f.advance(1 / 60)
                    exchange(m, n)
            check(m, scenario, size)
            # Inspect only after measurement. prepared() fires the mock PreClick.
            if n:
                assert m.f.has("Booty Bay") and m.g.prepared() and not n.g.leaves
                if scenario == "window":
                    assert m.f.hasButton("Close")
            else:
                assert not m.g.prepared() and not m.g.popTravel()


def traffic(source, main, nav):
    for scenario, body, sender in (("malformed", "noise", "Lyra"), ("wrong-peer", "H", "Other")):
        m, n = pair(source, main, nav)
        reset(m)
        for _ in range(100):
            m.receive(body, sender=sender)
        check(m, scenario)
        assert not m.g.popTravel() and not n.g.leaves and m.f.has("One-shot") and m.g.prepared()

    m, n = pair(source, main, nav)
    reset(m)
    for _ in range(200):
        m.f.advance(.3)  # No response for 60 simulated seconds.
    check(m, "lost")
    assert m.f.has("Waiting for Navigator") and not m.g.prepared()
    assert len(m.g.packets) > 0
    exchange(m, n)
    assert m.f.has("Booty Bay") and m.g.prepared() and not n.g.leaves


def travel_guards(source, main, nav):
    m, n = pair(source, main, nav)
    m.vm.execute('C_Item.GetItemCount=function() error("unknown") end')
    m.f.advance(.31)
    assert m.f.has("Count unavailable") and not m.g.prepared()
    assert not m.g.popTravel() and m.g.FlowNavTravelHistory is None

    # Statistics count a successful activation even when the summon is declined.
    m, n = pair(source, main, nav)
    n.vm.execute("C_IncomingSummon={IncomingSummonStatus=function() return 3 end}")
    assert m.g.prepared()
    m.cast(guid="declined")
    exchange(m, n)
    n.f.advance(.5)
    n.f.advance(.5)
    assert not n.g.leaves and not n.g.prepared()
    assert len(m.g.FlowNavTravelHistory.mains["Player-Aster"].rows) == 1


def unfinished_cast(source, main, nav):
    # No success after PreClick. Distinguish M-04 from a delayed original
    # success (covered by activation_races in native_travel).
    for prepared, combat in ((False, True), (True, False), (True, True)):
        m, n = pair(source, main, nav)
        if prepared:
            assert m.g.prepared()
        if combat:
            m.f.fight(True)
            m.f.fight(False)
            exchange(m, n)
        for _ in range(200):
            m.f.advance(1)
            n.f.advance(1)
            exchange(m, n)
        assert not n.g.leaves and m.g.FlowNavTravelHistory is None
        assert m.g.prepared()
        m.cast(guid="later")
        notice = m.g.popTravel()
        assert notice and notice.startswith("L ") and not m.g.popTravel()
        assert len(m.g.FlowNavTravelHistory.mains["Player-Aster"].rows) == 1
        n.receive(notice)
        n.f.advance(.5)
        assert not n.g.leaves
        n.f.advance(.5)
        assert n.g.leaves == 1


def run():
    source = travel.assemble()
    main, nav = register(source)
    measured = instrument(source)
    print("scenario size", *PROBES)
    stationary(measured, main, nav)
    traffic(measured, main, nav)
    travel_guards(source, main, nav)
    unfinished_cast(source, main, nav)


if __name__ == "__main__":
    run()
