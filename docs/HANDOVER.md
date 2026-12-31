# Leyliner maintainer handover

## Navigator sorting (1.0.3)

The account preference navigatorSort stores name, favourites or recent
alongside the directory density setting. Missing and unknown values use
name. Search and filter state remain transient. No new saved globals.
Offline checks cover reload, login, restored row order and invalid values.
Pending in game, use a favourite after a non-favourite alphabetically,
select Favourites first, reload and relog. Check both the label and rows,
then switch back to Name and verify a reload.

## Build and verification

Follow the [build instructions](../README.md#development). The development
ZIP has one Leyliner root and 20 files. Keep the two package inventories
in tests/native_travel.py and tests/tooling.py aligned with scripts/build.py.
Original code, tooling and documentation are MIT-licensed by flowgon.
Preserve [all notices](../NOTICES.txt) and the [component register](SOURCES.md).
The offline suite simulates two clients and storage recovery. It also
rehearses a file rename in disposable folders. Never load a save as Lua.
See [offline performance baselines](PERFORMANCE.md) for the work budgets,
measurement method and the interrupted activation regression (M-04).

Only a newly eligible panel or binding press can replace an unfinished
activation after 12 quiet seconds. Keep the original route through combat
and rapid retries. Do not clear the snapshot on a timer or on rebind.
A spell success does not identify its originating click, so a very late
success after a replacement press cannot be distinguished by timing alone.
The 12-second interval is a local policy based on the normal state freshness
window, independent of status refreshes and the 150-second arrival timeout.

Offline tests cover delayed events and retries. For a future isolated
client check, verify the first retry after an interrupted, unconsumed click
and 12 quiet seconds records one cast. Confirm One-shot leaves only after
arrival, Stay grouped remains grouped and logout still requires a click.
No GitHub or CurseForge image changes are expected.

## Manual Navigator invitations

The solo Navigator uses the existing 206-wide panel and the lower 32-unit
row. Only a left click can start either invitation path.
The display caches Battle.net identity for two seconds. Recheck the link,
session and both account lookups on click. Never use a name fallback.
The 15-second retry delay is local and does not establish delivery.
Automatic grouping and scroll eligibility retain their rest checks.

### Invitation refinement (18M-A6B)

Request invite starts a fresh 15-second FlowNavTI2 offer on click when
local automation, rest and API checks allow it. The Main still applies
its own policy. Pin the clicked account through the first send and never
reuse a same-second offer token. Shift-click explicitly sends a direct
invitation, as does Invite Main when automatic requests are unavailable.
The Main accepts direct invitations manually. Never reverse direction
on timeout. Neither path authorizes travel or logout.

The tooltip anchors above the entire panel. After a direct invitation,
a temporary one-member roster keeps a disabled pending row until the
roster resolves. This is a display hint, not proof of delivery. The
offline fixture simulates this roster. Verify the actual client count
and tooltip placement in-game. With both accounts on Navigator resting,
disband while resting, request a fresh Main-led party without relogging,
then disband and Shift-click to check direct invitation and decline.
Capture a sanitized example of the new row for the guide and gallery
only after live verification. Keep the existing travel and arrival images.

### Invitation review (18M-A6C)

An additional offline run against the packaged Lua tested all 36 rest
and policy combinations after reload. Twelve offered direct invites only,
nine blocked automatic grouping and fifteen formed the expected pair.
Three repeated request and disband cycles and Shift-click recovery after
a simulated one-member roster passed. The temporary development install
matched all 20 files after backup.

On the refined build, the owner verified automatic grouping on login
with both accounts set to Navigator resting and both characters resting.
The Main led the party, both panels showed One-shot and the Navigator
invitation row was hidden. The Main showed Liminal Passage with nine
scrolls. After disbanding, the owner verified that Request invite appeared
and its tooltip sat above both rows without overlap. The word "here" was
ambiguous to the owner.
With both characters still resting, one normal click on Request invite
formed a fresh Main-led party without relogging or manual acceptance.
The invitation row disappeared, both panels showed One-shot and the
Main showed Liminal Passage with nine scrolls.

Shift-click sent a direct invitation requiring a manual response on the
Main. The amber Invite pending row and clock remained visible alongside
the temporary one-person party frame. At the 20-second check after the
Main declined, Request invite was visible again and the party frame
had cleared. The exact recovery time was not measured.

With both accounts set to Navigator resting, the resting Navigator
clicked Request invite while the Main was outside a rest area. The party
formed automatically with the Main leading. The invitation row cleared,
both panels showed One-shot and the Main saw Enter a rest area with nine
scrolls. The owner heard no ready chime.

With the Main still outside and changed to Both resting, the resting
Navigator kept Navigator resting and requested another invite. The row
showed Requesting, then returned to Request invite after the timeout.
No party formed. Chat suggested Shift-click for a direct invitation.

After restoring Navigator resting on the Main, the owner retried from
the Navigator without relogging. The party formed automatically with
the Main leading. The invitation row disappeared, both panels showed
One-shot and the Main still saw Enter a rest area with nine scrolls.
This completes the seven planned 18M-A6C live checks.

### Invitation wording (18M-A6D)

The request tooltip names both accounts, explains the stricter rest rule
and directs players to accept direct invitations on the Main. Settings,
the Guide and timeout feedback now explain how to retry. Invitation
handling and timing are unchanged. Offline simulations check both
tooltip variants, login and request timeouts, and direct invite failures.

### Final invitation verification (18M-A6E)

The offline suite, development build and tooling checks passed. After
backup and approved deployment, all 20 installed files matched the ZIP.
The owner verified automatic grouping on login with the Main leading,
One-shot on both panels, the Navigator invitation row hidden and Liminal
Passage ready with nine scrolls. The owner reported no Lua errors.

After the Main left the party, the owner hovered over Request invite
and found the revised wording clearer. All five lines fit above both
panel rows without clipping or overlap at the tested scale.

With the Main outside and requiring Both resting, the resting Navigator
set to Navigator resting saw the amber Requesting... row. At the 20-second
check, Request invite was back and no party had formed. The revised chat
message suggested checking both accounts or using Shift-click for a direct
invite.

After restoring Navigator resting on the Main, the owner clicked Request
invite again. The party formed automatically with the Main leading. The
invitation row cleared and both panels showed One-shot. The Main was
still outside and saw Enter a rest area with nine scrolls. The owner
heard no ready chime.

When the Main returned to the rest area, the panel changed to Liminal
Passage and the owner heard one ready chime. The Main retained leadership,
One-shot remained selected and all nine scrolls remained. The owner did
not activate travel during this check.

After disbanding and disabling Automatic grouping only on the Navigator,
the owner verified the Invite Main tooltip. All three lines fit above
both panel rows. It specified acceptance on the Main and the requirement
that both characters rest to travel. No invitation was sent in this check.

With both characters resting, the owner clicked Invite Main. The Navigator
showed the amber Invite pending row and a one-member party frame. The Main
received the game prompt and accepted manually. The Navigator led the
two-person party and the invitation row cleared. Both panels showed
One-shot and the Main saw Liminal Passage ready with nine scrolls.

All seven 18M-A6E invitation checks passed. The owner stopped before
casting, so travel and arrival under Navigator leadership remain unverified
in this run.

### Consolidated review (18M-A6F)

The owner restored Automatic grouping and Navigator resting on both
accounts and closed both clients. The invitation checks above cover both
leaders through travel readiness. The earlier 18M-A6 run below covers
One-shot arrival on the earlier build. Keep that evidence separate from
the current build and the simulated travel scenarios.

### Forever 1.60.1 travel verification (18O)

The owner tested the merged development build before the 1.0.2 version
change. With the Navigator leading, Stay grouped retained the party without
a logout offer. One-shot kept the party through the summon prompt and
disbanded after arrival. Each trip consumed one scroll and added one
matching history entry. Only the Navigator's explicit logout click returned
that client to character selection. Automatic grouping worked on relog.

With the Main leading, the travel panel disappeared in combat, returned
outside rest with travel blocked and became ready on returning to rest.
The owner heard one chime with no repeat over 15 seconds and reported no
Lua errors. No scroll was consumed during this check. A separate loss of
all client audio cleared after switching output devices and switching back.
The cause is unknown.

Combat did not interrupt a travel press. M-04 retains offline coverage
only. Defer the live retry until an unconsumed interruption can be isolated.
Target interface 16001 only. Revisit 1.60.2 when available live.

The guide now includes a text example of the solo Navigator rows. For the
gallery, review a sanitized invitation example and the featured Travel
panel caption and description before publication.

## Automatic grouping requirements

The account preference groupRest defaults to both. The automatic grouping
switch remains independent. Changing the selection cancels local pending
automation. It cannot retract an invitation the game already received.

The original FlowNavTI2 exchange still requires both characters resting.
The optional N suffix on the offer requires Anywhere on both sides.
Otherwise an M suffix on the challenge permits only the Main away, with
Navigator resting or Anywhere required on both sides. Echo the complete
offer and challenge in the final reply. An older client ignores unfamiliar
suffixes. A retry may drop an exception as rest data becomes available.
Never extend the login window or relax scroll, summon or logout guards.

Offline coverage includes all 36 policy and rest combinations. For live
verification, compare mismatched rules, a travelling Main with a resting
Navigator, and both away. Confirm no scroll can fire until both rest.
Review Settings images and grouping copy on GitHub and CurseForge before
release. Keep the existing travel and arrival images where accurate.

## Combined invitation review (18M-A5)

The offline suite follows manual fallback, timeout, Navigator resting
and Anywhere through both travel modes, readiness and history. Roster
changes are simulated. No live invitation delivery is implied.

### Invitation hardening (18M-A5A)

After a successful F send, keep the manual action blocked through the
original login deadline, even when automatic acceptance is cancelled.
Only the intended two-person party clears the wait early. The guard is
local to this session. Retries do not extend it. A failed first send
does not create it. Invite pending does not imply server delivery.

Both invitation paths treat an exception or an explicit false from
InviteFriend as failure. A normal call returning no value remains valid.
Offline tests cover delayed replies, cancellation, retries, unrelated
rosters, prompt handling and the response messages. In a future client
check, interrupt grouping after confirmation and verify that a late prompt
needs manual acceptance and the button recovers after the original window.

## Live two-account verification (18M-A6)

On Forever 1.60.1 with the development build, the owner verified that
Invite Main delivered a native invitation with Main automation disabled.
After manual acceptance both clients showed the Navigator leading the
pair and One-shot selected. The Main showed a destination and scroll
count. The count dropped from 10 to 9 as the Main saw Awaiting arrival
and the native summon prompt. After accepting, the Main arrived at
Feathermoon Stronghold, the party disbanded automatically and the Main
panel cleared. The Navigator stayed online with Arrival confirmed and
Log out visible. Clicking Log out returned the Navigator to character
selection without Lua errors. The Main stayed online and ungrouped.

Before 18M-A6B the invitation tooltip covered the upper row. The lower row disappeared
before acceptance while the Navigator had a single-member party frame.
A repeat click after a fresh login showed the amber Invite requested
row and clock immediately, with no party frame yet visible. The previous
build suppressed the row for any nonzero group count.
The owner estimated that the row lasted only 0.5–1 second while the
invitation was unanswered. The actual roster event timing and count
remain unverified. At the 20-second check after a manual decline, Invite
Main was visible again and the clock and party frame were gone. The
owner sent another invitation and let it expire unanswered. The same
recovery was visible 20 seconds later. Both cases showed the same
decline message, so chat alone cannot distinguish them in this test.

With Automatic grouping on and Both resting selected on both accounts,
the owner verified that a resting Navigator logging in while the Main
was resting formed a party automatically. Both clients showed the Main
as leader and One-shot selected. The Navigator invitation row was hidden
and the Main showed Liminal Passage with nine scrolls. No travel was
initiated during this baseline check.

With both accounts still set to Both resting, the Main left the rest
area and the resting Navigator logged back in. After 20 seconds the
characters remained ungrouped and the Navigator showed Invite Main.
With the Main still outside and set to Both resting, the owner changed
only the resting Navigator to Navigator resting. After a fresh Navigator
login and 20 seconds, no party formed and Invite Main was visible.

With both accounts set to Navigator resting and the Main still outside,
the resting Navigator logged in and the party formed automatically with
the Main leading. The invitation row disappeared. The Main panel showed
Enter a rest area and nine scrolls. No activation was attempted, so this
check verifies the warning only, not rejection of a click.
When the Main walked back into the rest area, the panel changed to
Liminal Passage without regrouping or relogging. The owner heard one
ready chime. One-shot remained selected and all nine scrolls remained.

With Anywhere selected on both accounts and neither character resting,
the Navigator logged in and the party formed automatically with the Main
leading. Both panels showed Enter a rest area and One-shot. Invite Main
was hidden, the Main showed nine scrolls and the owner heard no ready
chime. No travel activation was attempted.
When only the Main returned to rest, the Main panel changed to Navigator
not resting while the Navigator still saw Enter a rest area. The party
stayed intact, the Main showed nine scrolls and the owner heard no chime.
When the Navigator returned to rest, its panel showed the character name
again and the Main showed Liminal Passage. The owner heard one ready
chime. Both panels showed One-shot, the Main still led the party and the
scroll count remained at nine.

The Main switched from One-shot to Stay grouped. Both panels showed
Stay grouped in amber, the Main retained leadership and Liminal Passage
remained available with nine scrolls. The Navigator invitation row stayed
hidden. Switching back on the Main restored turquoise One-shot on both
panels. The party remained intact with the Main leading, Liminal Passage
ready and nine scrolls remaining. This verified mode synchronization in
both directions. Stay grouped arrival behaviour remains untested in this
session.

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

For each release, compare packaged gameplay with the tested development
build, allowing only the version stamp to change. Keep download links
pointed at the latest published release. Keep the GitHub travel detail,
arrival, Explore, placement and planning examples. The guide illustrates
the solo invitation rows in text. Use only separately approved, sanitized
artwork for any future gallery addition. Check that grouping captions
distinguish the optional rest rule from the requirement to rest for travel.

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
