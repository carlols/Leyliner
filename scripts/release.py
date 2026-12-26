"""Preview locally. Publishing requires an owner dispatch on protected main."""
from hashlib import sha256
from http.client import HTTPException, HTTPSConnection
from io import BytesIO
import json
import os
import re
import secrets
import sys
from zipfile import ZipFile

from build import ROOT, release_version

REPO = "flowgon/Leyliner"
PROJECT = 1907004
FOREVER = 88568
GAME = "1.60.1"
GITHUB = "api.github.com"
CURSE = "wow.curseforge.com"
BASE = "/repos/" + REPO


def require(condition, message):
    if not condition:
        raise ValueError(message)


def version_tuple(version):
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version),
            "Expected a stable N.N.N version")
    return tuple(map(int, version.split(".")))


def notes_for(text, version):
    sections = re.split(r"^## +", text, flags=re.MULTILINE)[1:]
    entries = [part.partition("\n") for part in sections]
    versions = [title.strip() for title, _, _ in entries if title.strip() != "Unreleased"]
    require(versions and versions[0] == version and versions.count(version) == 1,
            "Expected one matching latest changelog entry")
    body = next(body.strip() for title, _, body in entries if title.strip() == version)
    require(body, "Empty release notes")
    return f"## Leyliner {version}\n\n{body}\n"


def candidate(version):
    version_tuple(version)
    require(version == release_version(), "Requested version differs from build")
    name = f"Leyliner-{version}-forever.zip"
    data = (ROOT / "dist" / name).read_bytes()
    with ZipFile(BytesIO(data)) as archive:
        toc = archive.read("Leyliner/Leyliner.toc").decode().splitlines()
        require("## Interface: 16001" in toc and f"## Version: {version}" in toc,
                "Unexpected Forever manifest")
    notes = notes_for((ROOT / "CHANGELOG.md").read_text(encoding="utf-8"), version)
    return name, data, notes


def request(host, path, *, body=None, content="application/json", missing=False, method=None):
    # Fixed hosts, no redirects or automatic retries. Never log response bodies.
    headers = {"User-Agent": "Leyliner-release", "Content-Type": content}
    if host == CURSE:
        headers["X-Api-Token"] = os.environ["CF_API_TOKEN"]
    else:
        require(host in (GITHUB, "uploads.github.com"), "Unexpected host")
        headers["Authorization"] = "Bearer " + os.environ["GH_TOKEN"]
    if isinstance(body, dict):
        body = json.dumps(body).encode()
    conn = HTTPSConnection(host, timeout=90)
    try:
        conn.request(method or ("GET" if body is None else "POST"), path, body, headers)
        response = conn.getresponse()
        if missing and response.status == 404:
            return None
        require(200 <= response.status < 300, f"{host} {path} HTTP {response.status}")
        return json.loads(response.read())
    except (OSError, HTTPException, json.JSONDecodeError, UnicodeError):
        raise RuntimeError(f"Check {host} before retrying. Request outcome uncertain") from None
    finally:
        conn.close()


def version_id(rows):
    matches = [row["id"] for row in rows
               if row.get("gameVersionTypeID") == FOREVER and row.get("name") == GAME]
    require(len(matches) == 1 and type(matches[0]) is int and matches[0] > 0,
            "Expected exactly one CurseForge Forever 1.60.1 ID")
    return matches[0]


def multipart(metadata, name, data):
    boundary = secrets.token_hex(24)
    prefix = (f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n'
              'Content-Type: application/json\r\n\r\n' + json.dumps(metadata) +
              f'\r\n--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
              'Content-Type: application/zip\r\n\r\n')
    return prefix.encode() + data + f"\r\n--{boundary}--\r\n".encode(), "multipart/form-data; boundary=" + boundary


def publish(version, name, data, notes, env, api=request):
    sha = env["GITHUB_SHA"]
    digest = sha256(data).hexdigest()
    require(env.get("GITHUB_REPOSITORY") == REPO and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and env.get("GITHUB_ACTOR") == env.get("GITHUB_TRIGGERING_ACTOR") == "flowgon"
            and env.get("VERSION_INPUT") == version
            and env.get("GITHUB_RUN_ATTEMPT") == "1" and env.get("MODE") == "publish"
            and env.get("EXPECTED_SHA256") == digest and env.get("CF_API_TOKEN")
            and env.get("GH_TOKEN"), "Publication guard failed")
    require(version_tuple(version) > (1, 0, 1), "Already released manually")
    tag = "v" + version
    title = f"Leyliner {version} — WoW Forever"
    game = version_id(api(CURSE, "/api/game/wow/versions"))
    latest = api(GITHUB, BASE + "/releases/latest")["tag_name"]
    require(latest.startswith("v") and version_tuple(latest[1:]) < version_tuple(version), "Version must increase")
    require(api(GITHUB, BASE + "/git/ref/tags/" + tag, missing=True) is None,
            "Existing tag. Inspect both platforms before recovery")
    require(api(GITHUB, BASE + "/git/ref/heads/main")["object"]["sha"] == sha, "Stale main")
    # Reserve the tag first. Any partial failure blocks automatic re-submission.
    api(GITHUB, BASE + "/git/refs", body={"ref": "refs/tags/" + tag, "sha": sha})
    draft = api(GITHUB, BASE + "/releases", body={
        "tag_name": tag, "target_commitish": sha, "name": title, "body": notes, "draft": True})
    path = BASE + "/releases/" + str(int(draft["id"]))
    asset = api("uploads.github.com", path + "/assets?name=" + name,
                body=data, content="application/zip")
    require(asset.get("digest") == "sha256:" + digest and asset.get("name") == name,
            "Unexpected GitHub asset. Inspect draft")
    release = api(GITHUB, path, body={"draft": False}, method="PATCH")
    require(release["tag_name"] == tag and release["draft"] is False, "Check GitHub release")
    print("Published GitHub", tag, digest, flush=True)
    metadata = dict(changelog=notes, changelogType="markdown", displayName=title,
                    gameVersions=[game], releaseType="release", isMarkedForManualRelease=False)
    payload, content = multipart(metadata, name, data)
    result = api(CURSE, f"/api/projects/{PROJECT}/upload-file", body=payload, content=content)
    require(type(result.get("id")) is int and result["id"] > 0, "Check CurseForge upload status")
    print("Submitted CurseForge file", result["id"])


if __name__ == "__main__":
    version = os.getenv("VERSION_INPUT") or release_version()
    name, data, notes = candidate(version)
    digest = sha256(data).hexdigest()
    print(name, digest, "Forever", GAME, "project", PROJECT)
    if sys.argv[1:] == ["--publish"]:
        publish(version, name, data, notes, os.environ)
    else:
        require(not sys.argv[1:], "Invalid arguments")
        print(notes)
        if os.getenv("GITHUB_OUTPUT"):
            with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
                print("digest=" + digest, file=output)
