# Leyliner maintainer handover

## Build and verification

Follow the [build instructions](../README.md#development). The development
ZIP has one Leyliner root and 20 files. Keep the two package inventories
in tests/native_travel.py and tests/tooling.py aligned with scripts/build.py.
Original code, tooling and documentation are MIT-licensed by flowgon.
Preserve [all notices](../NOTICES.txt) and the [component register](SOURCES.md).
The offline suite simulates two clients and storage recovery. It also
rehearses a file rename in disposable folders. Never load a save as Lua.

## Compatibility

- The retained FlowNavTravel account suffixes are DB, SessionDB, State,
  Preferences, Directory, History and Places. Character suffixes are
  Launcher, Flights and Learning. Preserve scopes and generation history.
- FlowNavigatorDB and FlowNavigatorSessionDB used by the adapter are
  local table fields. Never declare or import the legacy release globals.
- FlowNav2, FlowNavTI2 and FlowNavT1 retain registration, invitation
  and travel semantics. The invitation prefix is independent of aliases.
  Preserve CLICK FlowNavTravelCast:LeftButton for existing bindings.

Older development builds share saved globals. Keep them out of the active
addon path during a transition. A renamed folder cannot import previous
saves on its own. Preserve backups and bindings, verify both accounts and
all character scopes separately, and never rewind a session generation.
A new login may already have advanced the counter. Never initialize over
unexpected missing or blocked data.

## Release checks

For 1.0.1, the manifest adds the flowgon author field. Compared with 1.0.0,
only the version stamp should change in the generated Lua. Keep the download
links pointed at the latest published release so they work before a new tag
is published. The 1.0.0 screenshots still show the same gameplay.

Build from a clean source tree using the commands in the README.
Keep the independent expected version in tests/tooling.py aligned with
the version from scripts/build.py. The release builder stamps the manifest
and footer and normalizes text line endings. Verify the SHA-256 digest
and the single Leyliner folder in the final Forever ZIP.

The release checks exercise the archived Lua runtime and libraries with
synthetic clients and compare builds with LF and CRLF line endings.
They cannot verify client loading, protected actions or updater behaviour.
Check the installed version, existing links, one ordinary trip and persistence
after reload when testing changes to those features.

The AddOn List uses StarOrbitMinimap through IconTexture in the TOC.
Check it at character selection after a fresh start. Review future screenshots
for private information before publishing. Check the release asset,
player guide and support links at the destination repository.

Follow the [release checklist](RELEASING.md) for owner-approved publication.
For each UI or feature change and again before release, record which GitHub
and CurseForge images to keep, replace, add or retire. Check README and guide
screenshots, social preview, gallery, featured image, captions and pinned
description links. Verify the rendered pages after publishing.
