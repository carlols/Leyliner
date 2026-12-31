"""Assemble the Leyliner runtime in memory. Do not install or inspect game files."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
VERSION = "1.0.3-dev"


def release_version():
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-dev", VERSION):
        raise ValueError("Expected a development version in N.N.N-dev format")
    return VERSION.removesuffix("-dev")


def assemble(version=VERSION):
    # Order matters. Modules close over preceding locals in the same Lua chunk.
    code = ['-- Generated from src by scripts/build.py.',
            'local hostName = "Leyliner"',
            f'local productVersion = "{version}"',
            r'local mediaRoot = "Interface\\AddOns\\"..hostName.."\\"']

    def module(folder, name, args=None):
        body = (SRC / folder / (name + ".lua")).read_text(encoding="utf-8")
        if args is None:
            code.extend([f"local function new{name}(...)", body, "end"])
        else:
            params = "..." if args else ""
            code.extend([f"local {name} = (function({params})", body, f"end)({args})"])

    for name in ("Session", "Adapter"):
        module("Core", name)
    for name in ("Database", "Protocol", "RegistrationUI", "NativeRenderer"):
        module("Core", name, "Database" if name == "Protocol" else "")
    for name in ("Directory", "History", "Flights", "Learning", "Preferences", "Personal"):
        module("Core", name, "")
    for name in ("Identity", "Automation"):
        module("Core", name)
    for name in ("Approaches", "Proximity", "RestSites", "RestCatalogue", "RestLearning",
                 "MageTeleports", "Optimisation", "Coverage", "Planning", "Destinations"):
        module("Data", name)
    module("Travel", "Panel")
    module("Data", "WalkGeometry")
    # Keep route estimates and their flight-time dataset out of the runtime.
    for name in ("JourneyProbe", "Travel"):
        module("Travel", name)
    for name in ("Statistics", "PersonalEditor", "CoveragePage", "PlanningPage", "WalkPage",
                 "DestinationPage", "Northstar", "MapFocus", "MapPicker", "Leyliner"):
        module("Interface", name)
    code.append("Directory.rest = newRestLearning(Directory.links)")
    code.append((SRC / "Core/Bridge.lua").read_text(encoding="utf-8"))
    return "\n".join(code).encode("utf-8")


def bundle(*, release=False):
    version = release_version() if release else VERSION
    toc = (SRC / "Leyliner.toc").read_bytes()
    fields = [line for line in toc.decode().splitlines()
              if re.match(r"^\s*##\s*version\s*:", line, re.I)]
    if fields != ["## Version: " + VERSION]:
        raise ValueError("Build and manifest versions differ")
    if release:
        toc = toc.replace(fields[0].encode(), ("## Version: " + version).encode())
    files = {"Leyliner.lua": assemble(version), "Leyliner.toc": toc,
             "Bindings.xml": (SRC / "Bindings.xml").read_bytes()}
    for name in ("StarOrbitMinimap.tga", "StarOrbitEmblem.tga", "ScenicHeader.tga",
                 "OrbitIcons.tga", "FeedbackIcons.tga", "Northstar.tga"):
        files[name] = (SRC / "Media" / name).read_bytes()
    for name in ("LibStub.lua", "CallbackHandler-1.0.lua", "HereBeDragons-2.0.lua",
                 "HereBeDragons-Pins-2.0.lua", "MapLibraries.txt"):
        files[name] = (SRC / "Libraries" / name).read_bytes()
    for suffix in ("Medium.ttf", "SemiBold.ttf", "Bold.ttf", "OFL.txt"):
        name = "BarlowSemiCondensed-" + suffix
        files[name] = (SRC / "Media" / name).read_bytes()
    for source, target in (("LICENSE", "LICENSE.txt"), ("NOTICES.txt", "NOTICES.txt")):
        files[target] = (ROOT / source).read_bytes()
    if release:
        # Keep release bytes stable across checkouts with different line endings.
        for name, data in files.items():
            if name.endswith((".lua", ".toc", ".txt", ".xml")):
                files[name] = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    return files
