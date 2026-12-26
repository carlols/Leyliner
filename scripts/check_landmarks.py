"""Verify the shipped inn coordinates against pinned local data. Never execute upstream Lua."""
from decimal import Decimal
from hashlib import sha256
import json
from pathlib import Path
import re
from statistics import median
import sys

OLYMPUS = "45fd172dafa06a2b5f07c72583c6a1f32dfc68ba"
ATT = "4edd3e9aa79f610679efd709eb20e792df1f7fa1"
EG = "d342e7acbd9e20495b244eaaf2feb331f4a72f53"
HASHES = {
    "ArenaPlaces.lua": "06cfd31b9498048d611ad9e23d445f9c350170129e73971798a6a9cb62d2bc45",
    "mount hyjal.lua": "785f10c96d7ccd1c4530f884deb65c7dd29fd31aefa1b06eabc8970214170527",
    "azshara.lua": "330711f160befada9150713f655bd8fd9b0333c251e072a39241272417ac11b2",
    "1.60.1.71427.json": "c1c0c90b7a85154df0921f643b6bb483276a7f23af5c09f1a9d22ac92d3a7bcd",
    "1.60.1.71139.json": "d8c5ffdd49b05845465b946d03072b5b1b8bf3f0247a89ac865804834460464e",
    "1.60.1.70959.json": "e6e0c78bdc6159efd17c83112497e3d7a562a722d4c2ed31256a4feb5abd1245",
    "1.60.1.71346.json": "f2630a15890d2d3f99dffbb692a12921be7ff4c58ffdc8eab76e92700d4da2d4",
    "1.60.1.71619.json": "eab8a112a3899a29f2f5ec07f5aa9db5a8e2fbded64b7ca4dcf78d178d82849c",
}


def read(folder, revision, file):
    data = (folder / revision / file).read_bytes()
    if sha256(data).hexdigest() != HASHES[file]:
        raise ValueError(f"Unreviewed source file {file}")
    return data.decode("utf-8")


def references(folder):
    points = {}
    text = read(folder, OLYMPUS, "ArenaPlaces.lua")
    pattern = (r'id = "inn_(\w+)", kind = "inn", faction = "([AHN])", '
               r'mapID = (\d+), x = ([\d.]+), y = ([\d.]+)')
    for key, faction, zone, x, y in re.findall(pattern, text):
        key = key.removeprefix("camp_").replace("_", "-")
        points[key] = (int(zone), Decimal(x)*100, Decimal(y)*100, faction.replace("N", "B"), "O")
    if len(points) != 45:
        raise ValueError("Unexpected Olympus inventory")

    for key, npc, zone, faction, name in (
        ("talrendis", 240482, 1447, "A", "azshara"),
        ("elderwild-alliance", 258380, 2482, "A", "mount hyjal"),
        ("elderwild-horde", 244512, 2482, "H", "mount hyjal"),
    ):
        text = read(folder, ATT, name + ".lua")
        pattern = (rf'(?:n\(|qg = ){npc},[^\n]*<Innkeeper>\s+'
                   r'coord = \{ ([\d.]+), ([\d.]+), MAP\.' + name.upper().replace(" ", "_") + r' \}')
        [(x, y)] = set(re.findall(pattern, text))
        points[key] = (zone, Decimal(x), Decimal(y), faction, "T")

    for key, npc, build, zone, faction in (
        ("farholde", 257595, 71427, 2548, "A"),
        ("rogmar", 256675, 70959, 2548, "H"),
        ("powderfuse", 255894, 71139, 2548, "B"),
        ("summit", 243815, 71427, 2482, "B"),
        ("shendar", 254089, 71619, 2521, "B"),
        ("valanaar", 255940, 71346, 2521, "B"),
    ):
        data = json.loads(read(folder, EG, f"1.60.1.{build}.json"), parse_float=Decimal)
        row = data["npcs"][str(npc)]
        if "Binder" not in row["interactions"] and not any(
            opt.get("name") == "Make this inn your home." for opt in row.get("options", {}).values()
        ):
            raise ValueError(f"No inn service for {key}")
        positions = [p for p in row["positions"] if p["uiMap"] == zone]
        x, y = (median(p[axis] for p in positions)*100 for axis in ("mapX", "mapY"))
        points[key] = (zone, x, y, faction, "E")
    return points


def rebuild(text, folder):
    points = references(folder)

    if len(points) != 54:
        raise ValueError('Expected 54 independent landmarks')

    def replace(match):
        key, name, suffix = match.groups()
        zone, x, y, faction, source = points.pop(key)
        if (zone == 2521) != bool(suffix):
            raise ValueError(f"Unexpected access for {key}")
        return f'    {{"{key}","{name}",{zone},{x:.1f},{y:.1f},{faction},{source}{suffix}}}'

    # Reject unparsed rows or remapped aliases, even if all expected keys exist.
    lines = [line.strip() for line in text.splitlines()
             if line.strip() and not line.lstrip().startswith("--")]
    if lines[:3] != ['local A,H,B="Alliance","Horde","Both"',
                     'local O,T,E="olympus","all-the-things","eg-link"', 'return {'] \
            or lines[-1] != "}" or len(lines[3:-1]) != len(points):
        raise ValueError("Unexpected landmark table structure")
    result = re.sub(r'(?m)^    \{"([^"]+)","([^"]+)",\d+,[\d.]+,[\d.]+,[AHB],[OTE]((?:,"conditional")?)\}(?=,[ \t]*$)',
                    replace, text)
    if points:
        raise ValueError(f"Missing landmarks {sorted(points)}")
    return result


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "src/Data/RestSites.lua"
    original = path.read_text(encoding="utf-8")
    if rebuild(original, Path(sys.argv[1])) != original:
        raise SystemExit("Landmark mismatch")
    print("54 LANDMARK REFERENCES PASS")
