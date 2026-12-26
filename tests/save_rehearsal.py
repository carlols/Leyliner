"""Synthetic rename rehearsal. No game paths, CLI, save parser or Lua file execution."""
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
import json
import os

from native_travel import Client, SAVES, exchange, register, travel

CHARACTER = ("FlowNavTravelLauncher", "FlowNavTravelFlights", "FlowNavTravelLearning")
OLD, NEW = "FlowNavTravel.lua", "Leyliner.lua"
BINDING = "CLICK FlowNavTravelCast:LeftButton"


def literal(value):
    """Emit only our own simple fixture values. Never read a file into Lua."""
    if isinstance(value, dict):
        return "{" + ",".join(f"[{literal(k)}]={literal(v)}" for k, v in value.items()) + "}"
    return json.dumps(value, ensure_ascii=False, allow_nan=False)


def encode(data, keys):
    return "".join(f"{key} = {literal(data[key])}\r\n" for key in keys
                   if data.get(key) is not None).encode("utf-8")


def fixtures(source):
    main, nav = register(source)
    main[SAVES[3]].update(windowSize={"width": 1000, "height": 810}, windowScale=100)
    main[SAVES[0]]["settings"].update(auto=True, x=.31, y=.73)
    location = {"label": "Pier", "place": "Booty Bay", "time": 1700000000,
                "point": {"map": 10, "x": .42, "y": .55, "place": "Booty Bay", "time": 1700000000}}
    main[SAVES[4]] = {"version": 1, "mains": {"Player-Aster": {"Player-Lyra": location}}}
    main[SAVES[5]] = {"version": 1, "mains": {"Player-Aster": {
        "limit": 100, "total": {"oneShot": 1, "stayGrouped": 0},
        "peers": {"Player-Lyra": {"oneShot": 1, "stayGrouped": 0, "name": "Lyra"}},
        "rows": {1: {"peer": "Player-Lyra", "once": True, "time": 1700000000,
                     "origin": "Town", "destination": "Pier"}}}}}
    main[SAVES[6]] = {"version": 1, "nextID": 2, "rows": {1: {
        "name": "Café", "note": "Fixture", "category": "General", "icon": "Pin",
        "map": 10, "x": .4, "y": .7, "favourite": True}}}
    main[CHARACTER[0]].update(windowX=.3, windowY=.4)
    main[CHARACTER[1]] = {"version": 1, "points": {6: 1415}, "routes": {}}
    main[CHARACTER[2]] = {"version": 1, "times": {}, "paths": {}, "samples": {"mount": {1: 14}}}
    # Distinct counters expose account swaps even with identical defaults.
    for saved, generation in ((main, 41), (nav, 85)):
        for key in SAVES[1:3]:
            saved[key]["generation"] = generation
    return main, nav


def scopes(pair):
    files = {}
    for account, name, data in zip(("Alpha", "Beta"), ("Aster", "Lyra"), pair):
        root = Path(account)
        files[root / "SavedVariables"] = encode(data, SAVES)
        files[root / "West" / name / "SavedVariables"] = encode(data, CHARACTER)
    # Same character name on a different realm. No inferred account merge.
    files[Path("Alpha/East/Aster/SavedVariables")] = encode({
        CHARACTER[0]: {"version": 1, "angle": 1, "defaultMode": "stay"}}, CHARACTER)
    return files


def snapshot(root):
    return {p.relative_to(root): p.read_bytes() for p in root.rglob("*") if p.is_file()}


@contextmanager
def refused(error=ValueError):
    try:
        yield
    except error:
        return
    raise AssertionError("Expected refusal")


class Rehearsal:
    """All paths belong to a fresh, disposable fixture tree."""
    def __init__(self, pair):
        self.temp = TemporaryDirectory(prefix="ley-synthetic-")
        root = Path(self.temp.name)
        self.live = root / "synthetic"
        self.backup = root / "snapshot"
        self.stage = root / "stage"
        self.recovery = root / "recovery"
        self.files = scopes(pair)
        for folder, data in self.files.items():
            parent = self.live / folder
            parent.mkdir(parents=True)
            (parent / OLD).write_bytes(data)
            (parent / (OLD + ".bak")).write_bytes(b"older fixture")
            (parent / "FlowNavigator.lua").write_bytes(b"unrelated sentinel")
            (parent.parent / "bindings-cache.wtf").write_bytes(("bind K " + BINDING).encode())
        self.original = snapshot(self.live)

    def verify_originals(self):
        for name, data in self.original.items():
            if not data or (self.live / name).read_bytes() != data:
                raise ValueError("Missing or changed input")

    def prepare(self):
        self.verify_originals()
        if snapshot(self.live) != self.original:
            raise ValueError("Unexpected file or destination conflict")
        for name, data in self.original.items():
            copy = self.backup / name
            copy.parent.mkdir(parents=True, exist_ok=True)
            with copy.open("xb") as out:
                out.write(data)
        if snapshot(self.backup) != self.original:
            raise ValueError("Incomplete backup")

    def publish(self, fail_at=None, short=False):
        self.verify_originals()
        if snapshot(self.backup) != self.original:
            raise ValueError("Backup changed")
        for i, (folder, data) in enumerate(self.files.items()):
            src = self.live / folder / OLD
            staged = self.stage / folder / NEW
            staged.parent.mkdir(parents=True, exist_ok=True)
            with staged.open("xb") as out:
                out.write(src.read_bytes()[:1] if short and i == fail_at else src.read_bytes())
            if staged.read_bytes() != data:
                raise ValueError("Short staging write")
        for i, folder in enumerate(self.files):
            if i == fail_at:
                raise OSError("Simulated interruption")
            # Exclusive publication. The link is to an independent staging
            # copy, never to the trial or backup. It also proves ownership.
            os.link(self.stage / folder / NEW, self.live / folder / NEW)
        self.verify_copy()

    def verify_copy(self):
        expected = self.original | {folder / NEW: data for folder, data in self.files.items()}
        if snapshot(self.live) != expected:
            raise ValueError("Copy set changed")

    def rollback(self, fail_at=None):
        self.verify_originals()
        if snapshot(self.backup) != self.original:
            raise ValueError("Backup changed")
        # Validate the entire set before undoing even the first addition.
        extras = snapshot(self.live).keys() - self.original.keys()
        for name in extras:
            if (name.name != NEW or name.parent not in self.files
                    or not (self.live / name).samefile(self.stage / name)
                    or (self.live / name).read_bytes() != self.files[name.parent]):
                raise ValueError("Unowned or advanced save")
        for i, name in enumerate(sorted(extras)):
            if i == fail_at:
                raise OSError("Simulated rollback interruption")
            (self.live / name).unlink()
        if snapshot(self.live) != self.original:
            raise ValueError("Incomplete rollback")

    def recover_current(self, advanced):
        # Never reinstate old generation counters after a simulated login.
        # Build a separate trial-named candidate from the latest whole set.
        self.verify_originals()
        current = scopes(advanced)
        expected = self.original | {folder / NEW: data for folder, data in current.items()}
        if snapshot(self.live) != expected or snapshot(self.backup) != self.original:
            raise ValueError("Current generation set incomplete")
        for folder in current:
            dest = self.recovery / folder / OLD
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open("xb") as out:
                out.write((self.live / folder / NEW).read_bytes())
        assert snapshot(self.recovery) == {folder / OLD: data for folder, data in current.items()}
        assert snapshot(self.live) == expected


@contextmanager
def sandbox(pair):
    case = Rehearsal(pair)
    with case.temp:
        yield case


def interrupted(pair):
    for index in range(len(scopes(pair))):
        with sandbox(pair) as case:
            case.prepare()
            case.publish()
            with refused(OSError):
                case.rollback(fail_at=index)
            assert len(snapshot(case.live)) == len(case.original) + len(case.files) - index
            case.rollback()
            assert snapshot(case.live) == snapshot(case.backup) == case.original
        for short in (True, False):
            with sandbox(pair) as case:
                case.prepare()
                with refused(ValueError if short else OSError):
                    case.publish(index, short)
                assert len(snapshot(case.live)) == len(case.original) + (0 if short else index)
                case.rollback()
                assert snapshot(case.live) == snapshot(case.backup) == case.original


def conflicts(pair):
    last = list(scopes(pair))[-1]
    for name in (NEW, NEW + ".bak", OLD):
        with sandbox(pair) as case:
            (case.live / last / name).write_bytes(b"")
            before = snapshot(case.live)
            with refused():
                case.prepare()
            assert snapshot(case.live) == before and not case.backup.exists()
    with sandbox(pair) as case:
        (case.live / last / OLD).unlink()
        with refused(FileNotFoundError):
            case.prepare()
        assert not case.backup.exists()
    for changed in ("backup", "live"):
        with sandbox(pair) as case:
            case.prepare()
            (getattr(case, changed) / last / OLD).write_bytes(b"changed")
            before = snapshot(case.live)
            with refused():
                case.publish()
            assert snapshot(case.live) == before
    with sandbox(pair) as case:
        case.prepare()
        # Even a byte-identical competing writer owns its destination.
        foreign = case.live / last / NEW
        foreign.write_bytes(case.files[last])
        with refused(FileExistsError):
            case.publish()
        before = snapshot(case.live)
        with refused():
            case.rollback()
        assert snapshot(case.live) == before
        # Simulate the other writer withdrawing its own file.
        foreign.unlink()
        case.rollback()


def login(source, pair):
    # The bytes were checked against these exact in-memory mock tables.
    # Run only the assembled addon. No save content goes to a Lua loader.
    clients = [Client(source, nav=bool(i), saved=data) for i, data in enumerate(pair)]
    for client, before in zip(clients, pair):
        after = client.save()
        for key in SAVES[1:3]:
            assert after[key]["generation"] == before[key]["generation"] + 1
        for key in (*SAVES, *CHARACTER):
            if key not in SAVES[1:3]:
                assert after[key] == before[key], key
    exchange(*clients)
    assert clients[0].f.has("Booty Bay") and clients[0].f.has("One-shot")
    assert "/target party1\n/use Scroll of Liminal Passage" in clients[0].g.prepared()
    assert not clients[1].g.prepared()
    return tuple(client.save() for client in clients)


def run():
    source = travel.assemble()
    assert ElementTree.fromstring(travel.bundle()["Bindings.xml"])[0].get("name") == BINDING
    pair = fixtures(source)
    interrupted(pair)
    conflicts(pair)
    with sandbox(pair) as case:
        case.prepare()
        case.publish()
        case.rollback()
        case.rollback()  # A repeated rollback must leave the baseline intact.
    with sandbox(pair) as case:
        case.prepare()
        case.publish()
        advanced = login(source, pair)
        # A partial post-login write is neither the old nor the new set.
        first = next(iter(case.files))
        (case.live / first / NEW).write_bytes(scopes(advanced)[first])
        partial = snapshot(case.live)
        with refused():
            case.rollback()
        with refused():
            case.recover_current(advanced)
        assert snapshot(case.live) == partial and not case.recovery.exists()
        current = scopes(advanced)
        for folder, data in current.items():
            (case.live / folder / NEW).write_bytes(data)
        before = snapshot(case.live)
        with refused():
            case.rollback()
        assert snapshot(case.live) == before
        with refused():
            case.recover_current(pair)
        assert not case.recovery.exists()
        case.recover_current(advanced)
        login(source, advanced)
    print("SYNTHETIC TWO-ACCOUNT SAVE TRANSFER AND ROLLBACK PASS")


if __name__ == "__main__":
    run()
