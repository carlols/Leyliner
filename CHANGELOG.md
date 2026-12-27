# Leyliner changelog

## Unreleased

- Choose when linked characters can group automatically. Both resting
  remains the default. Navigator resting lets the Main keep adventuring,
  and Anywhere allows either character to be outside a rest area.
  The stricter account setting applies. Travel requirements are unchanged.
- Solo Navigators can click **Request invite** to ask the Main to lead
  without logging out. To lead as the Navigator, Shift-click that button
  or click **Invite Main** when shown, then accept on the Main.
- Kept **Invite pending** visible during temporary one-member parties
  and blocked overlapping invites after interrupted automatic grouping.
  Tooltips now sit above both rows. Failed invites and timed-out requests
  include guidance on how to retry.
- Fixed an interrupted travel click that could cause a later trip to go
  unrecorded and leave a One-shot party grouped. A fresh click after 12
  seconds without another eligible click now uses the current travel mode
  and linked character.
- Added offline performance baselines and eight trip scenarios covering
  early grouping and manual fallback in One-shot and Stay grouped modes.
- Added a manual release workflow with an offline preview, package checks
  and owner-controlled GitHub and CurseForge publishing.

## 1.0.1

- The addon manifest, license and credits now identify the author as flowgon.
- The installation guide links to the latest Forever release.

Gameplay and saved data are unchanged. Existing characters stay linked.

## 1.0.0

First release for the English WoW Forever client.

### Travel between your characters

- Link a Main to Navigators on a second account. Enable automatic grouping
  on both accounts to form a party when a linked Navigator logs in.
- Check your destination, scroll count and mode on the travel panel.
  Click **Liminal Passage** on your Main and accept the summon.
- In **One-shot** mode, the Navigator leaves the party after arrival and
  can log out with a separate click. Choose **Stay grouped** to keep playing together.

### Plan and review trips

- Search dungeon and raid entrances, save personal destinations and
  highlight locations on the world map.
- Compare saved positions and suggested resting locations. Coverage and
  Planning use straight-line distances. Terrain and transport can change travel times.
- Review your journeys and most-used Navigators in Statistics. Control
  position recording, resting location learning and history in Settings.

[Installation and setup](docs/PLAYER_GUIDE.md#first-installation) · [Credits](NOTICES.txt)
