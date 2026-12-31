"""Independent archive contract for development and local release builds."""
from argparse import ArgumentParser
from hashlib import sha256
import shutil
import subprocess
from tempfile import TemporaryDirectory
from pathlib import Path
import sys
from zipfile import ZipFile
from lupa.lua51 import LuaRuntime

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "scripts"))
from build import VERSION, bundle

expected = {
    "Leyliner.toc", "Leyliner.lua", "Bindings.xml", "FeedbackIcons.tga",
    "Northstar.tga", "OrbitIcons.tga", "ScenicHeader.tga", "StarOrbitEmblem.tga",
    "StarOrbitMinimap.tga", "BarlowSemiCondensed-Bold.ttf", "BarlowSemiCondensed-Medium.ttf",
    "BarlowSemiCondensed-SemiBold.ttf", "BarlowSemiCondensed-OFL.txt",
    "LibStub.lua", "CallbackHandler-1.0.lua", "HereBeDragons-2.0.lua",
    "HereBeDragons-Pins-2.0.lua", "MapLibraries.txt", "LICENSE.txt", "NOTICES.txt",
}

parser = ArgumentParser(description=__doc__)
parser.add_argument("--release", action="store_true")
release = parser.parse_args().release
version = VERSION
built = bundle()
assert set(built) == expected
if release:
    # Derive the expected payload from development independently of release assembly.
    version = "1.0.3"
    assert VERSION == version + "-dev"
    for name in expected:
        if not name.endswith((".ttf", ".tga")):
            built[name] = built[name].replace(b"\r\n", b"\n").replace(b"\r", b"\n")
        if name in ("Leyliner.toc", "Leyliner.lua"):
            assert built[name].count(VERSION.encode()) == 1
            built[name] = built[name].replace(VERSION.encode(), version.encode())

label = version + "-forever" if release else version
target = root / "dist" / f"Leyliner-{label}.zip"
payload = {}
with ZipFile(target) as archive:
    assert archive.testzip() is None
    assert archive.namelist() == sorted("Leyliner/" + name for name in expected)
    for name in expected:
        data = archive.read("Leyliner/" + name)
        payload[name] = data
        assert data == built[name], name
        if release:
            assert VERSION.encode() not in data, name
        if name.endswith(".lua"):
            LuaRuntime(encoding=None).compile(data)
    license_text = archive.read("Leyliner/LICENSE.txt")
    assert license_text.splitlines() == (root / "LICENSE").read_bytes().splitlines()
    copyright_line = b"Copyright (c) 2026 flowgon"
    assert copyright_line in license_text.splitlines()
    assert b"Permission is hereby granted" in license_text and b"THE SOFTWARE IS PROVIDED" in license_text
    notices = archive.read("Leyliner/NOTICES.txt")
    assert notices.splitlines() == (root / "NOTICES.txt").read_bytes().splitlines()
    assert copyright_line in notices.splitlines()
    for credit in (b"StarOrbitEmblem", b"StarOrbitMinimap", b"MapLibraries.txt",
                   b"BarlowSemiCondensed-OFL.txt", b"OpenMap contributors",
                   b"Olympus addon contributors", b"AllTheThings WoW Addon",
                   b"Data from Efficient Games", b"creativecommons.org/licenses/by/4.0/"):
        assert credit in notices, credit
    toc = payload["Leyliner.toc"].decode().splitlines()
    assert "## Title: Leyliner" in toc and "## Interface: 16001" in toc
    assert [s for s in toc if s.startswith("## Version:")] == ["## Version: " + version]
    authors = [line for line in toc if line.lower().startswith("## author:")]
    assert authors == ["## Author: flowgon"]
    icons = [line for line in toc if line.lower().startswith("## icontexture:")]
    assert icons == [r"## IconTexture: Interface\AddOns\Leyliner\StarOrbitMinimap"]
    assert icons[0].rsplit("\\", 1)[1] + ".tga" in payload
    source = payload["Leyliner.lua"].decode()
    assert f'local productVersion = "{version}"' in source.splitlines()
    assert "Copyright (c) 2026 OpenMap contributors" in source
    assert "TotalPackage" not in source and "InFlight Defaults.lua" not in source
    assert r'local mediaRoot = "Interface\\AddOns\\"..hostName.."\\"' in source
    assert "FlowNavTravel\\" not in source and "/fnavtravel" not in source
    assert 'local prefix = "FlowNavTI2"' in source and 'local prefix = "FlowNavT1"' in source
    assert 'secureRow("travel","FlowNavTravelCast")' in source
print("LEYLINER ARCHIVE AND LUA 5.1 CHECKS PASS")

if release:
    from native_travel import run_travel_tests

    run_travel_tests(payload, version)
    print("PACKAGED TRAVEL AND INTERFACE PASS")
    with TemporaryDirectory() as folder:
        work = Path(folder)
        for name in ("LICENSE", "NOTICES.txt", "scripts/build.py", "scripts/package.py"):
            (work / name).parent.mkdir(exist_ok=True)
            shutil.copyfile(root / name, work / name)
        shutil.copytree(root / "src", work / "src")
        command = [sys.executable, "-B", "scripts/package.py", "--release"]
        for ending in (b"\n", b"\r\n"):
            for path in [work / "LICENSE", work / "NOTICES.txt", *(work / "src").rglob("*")]:
                if path.is_file() and path.suffix not in (".ttf", ".tga"):
                    path.write_bytes(path.read_text(encoding="utf-8").encode().replace(b"\n", ending))
            subprocess.run(command, cwd=work, check=True, stdout=subprocess.PIPE)
            rebuilt = work / "dist" / target.name
            assert rebuilt.read_bytes() == target.read_bytes()
            rebuilt.unlink()
        with (work / "src/Leyliner.toc").open("ab") as manifest:
            manifest.write(b"\n## Version: 9.9.9\n")
        bad = subprocess.run(command, cwd=work, capture_output=True)
        assert bad.returncode and b"manifest versions differ" in bad.stderr and not rebuilt.exists()
    print("REPRODUCIBLE RELEASE AND VERSION GUARDS PASS", sha256(target.read_bytes()).hexdigest())
