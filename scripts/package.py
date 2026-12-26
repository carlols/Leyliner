"""Create a local Leyliner ZIP. No client access or publishing."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from build import ROOT, VERSION, bundle, release_version


def package(*, release=False):
    files = bundle(release=release)
    directory = ROOT / "dist"
    if directory.resolve() != directory:
        raise ValueError("Redirected output folder")
    directory.mkdir(exist_ok=True)
    label = release_version() + "-forever" if release else VERSION
    target = directory / f"Leyliner-{label}.zip"
    with NamedTemporaryFile(dir=directory, delete=False) as temp:
        path = Path(temp.name)
    try:
        with ZipFile(path, "w") as archive:
            for name in sorted(files):
                info = ZipInfo("Leyliner/" + name)
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                archive.writestr(info, files[name], compress_type=ZIP_DEFLATED)
        path.replace(target)
    finally:
        path.unlink(missing_ok=True)
    return target


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--release", action="store_true", help="Build a local Forever candidate")
    target = package(release=parser.parse_args().release)
    print(sha256(target.read_bytes()).hexdigest(), target.name)
