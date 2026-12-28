![Leyliner — Arcane Travel Network](docs/images/leyliner.png)

Travel to a character on your other account in **WoW Forever**. Once
you’ve linked the pair, Leyliner can **form the party automatically** when
your Navigator logs in. Click **Liminal Passage** on the travel panel and
accept the summon. In **One-shot** mode, Leyliner disbands the party
after you arrive.

| Main · Ready to travel | Navigator · After a One-shot trip |
| :---: | :---: |
| ![Liminal Passage to The Salty Sailor Tavern with 10 scrolls available](docs/images/travel.png) | ![Arrival confirmed with a separate Log out button](docs/images/arrival.png) |

**WoW Forever 1.60.1 · English client**

[Download the latest Forever ZIP](https://github.com/flowgon/Leyliner/releases/latest) · [Changelog](CHANGELOG.md)

Under **Assets**, choose the file ending in `-forever.zip`.

You’ll need two accounts online together and a **Scroll of Liminal Passage**.
With both clients closed, extract the ZIP into the Forever installation’s
`Interface/AddOns` folder. Enable Leyliner on both characters, then type
`/ley` on each account.

[Installation and setup](docs/PLAYER_GUIDE.md#first-installation) · [Player guide](docs/PLAYER_GUIDE.md) · [Troubleshooting](docs/PLAYER_GUIDE.md#troubleshooting)

## How a trip works

Your **Main** is the character you want to move. Your **Navigator** waits
in a resting area at the destination. You can link several Navigators to
the same Main and log in the one closest to where you want to go.

1. **Set up both accounts.** Enable Leyliner on both characters, log them
   in and type `/ley` on each. Follow the [first-time setup instructions](docs/PLAYER_GUIDE.md#set-up-each-new-account-once)
   once per new account.
2. **Link the pair.** Form a two-person party manually. On your Main,
   choose **Register Navigator**, check both names and click **Send request**.
   On your Navigator, review the request and click **Accept**.
3. **Use the travel panel.** With both characters resting and out of combat,
   check the destination, scroll count and travel mode on your Main’s panel.
   When ready, click **Liminal Passage** there to use a scroll from your bags.
   Accept the game’s summon to travel.

In **One-shot** mode, the default, your Navigator automatically leaves the
party once Leyliner confirms your arrival. You can then log out with a
separate click. Choose **Stay grouped** before travelling if you want to
keep playing together.

## Skip the invitations on future trips

[Automatic grouping](docs/PLAYER_GUIDE.md#automatic-grouping) is off by
default. Enable it in **Settings** on both accounts. With both characters
solo, log in your Main first, then your linked Navigator. Your Main sends
the invitation and your Navigator accepts it automatically. You still
choose when to use the scroll. By default, both characters must be resting
to group automatically. To group while your Main is adventuring, choose
**Navigator resting** under **Grouping requirements** on both accounts.
If you are already online and solo, click **Request invite** on the
Navigator to ask your Main to lead. For a direct invitation, Shift-click
and accept on your Main.
Both characters must still rest before travelling.

## Plan your next trip

- **Navigators** — See where each Navigator was last reported and how
  long ago the location was recorded.
- **Destinations** — Search for dungeon and raid entrances, save personal
  destinations and highlight them on the world map. Compare your existing
  Navigators with suggested resting spots for a new one.
- **Statistics** — Browse your journey history and see which Navigators
  you use most. You can [manage saved locations and history](docs/PLAYER_GUIDE.md#choose-what-to-keep)
  in Settings.

### Where could I station a Navigator for Stratholme?

In **Destinations → Explore**, search for **Stratholme**. The result
shows how close your nearest saved Navigator is to the entrance.

![Stratholme selected in Explore with the Starting points button on the right](docs/images/explore.png)

Open **Starting points** and click **Light’s Hope Chapel** to highlight
it on the map for ten seconds. In this example, a Navigator there would
be about 9,600 yards closer than the nearest saved Navigator.

![Light’s Hope Chapel is about 2,247 yards from Stratholme in this example](docs/images/placement.png)

Distances are measured in a straight line. Mountains and detours can make
the closest starting point a longer ride. See [how to compare locations](docs/PLAYER_GUIDE.md#find-a-destination).

## Need help?

Start with [troubleshooting](docs/PLAYER_GUIDE.md#troubleshooting). If you
expected existing links and see a setup prompt, stop before initializing
and check [missing or blocked saves](docs/PLAYER_GUIDE.md#missing-or-blocked-saves).

[Report a problem on GitHub](https://github.com/flowgon/Leyliner/issues) with your Leyliner version,
what you tried and what happened. Remove names and account details from
error messages. Keep your saved files private.

## License and credits

Leyliner’s original code, tools and documentation are available under the
[MIT License](LICENSE) © 2026 flowgon. You can redistribute the original
artwork with Leyliner. The logos, branding and third-party materials have
[separate terms](NOTICES.txt). See the [credits](docs/SOURCES.md) for
library, font and data sources.

## Development

<details>
<summary>Build instructions and project notes</summary>

Use Python 3.12 and a dedicated virtual environment. Install
`tests/requirements.txt` with pip. From the repository root, run these
commands with that interpreter.

```sh
python tests/run.py
python scripts/package.py
python tests/tooling.py
```

The tests use synthetic clients with Lua 5.1. The save transfer rehearsal
uses disposable fixtures on a temporary volume that supports hard links.
It accepts no game paths or real saves.

Packaging creates `dist/Leyliner-1.0.2-dev.zip` locally. Nothing is installed.
The ZIP contains one Leyliner directory with 20 files. Edit modules under
`src`. The build script at `scripts/build.py` assembles them into the
generated Lua file.

To prepare and verify a local 1.0.2 candidate, run these additional commands
after the development checks.

```sh
python scripts/package.py --release
python tests/tooling.py --release
python tests/release_pipeline.py
python scripts/release.py
```

Packaging and verification both report the SHA-256 of `dist/Leyliner-1.0.2-forever.zip`.
The release build sets the packaged manifest and footer to `1.0.2`.
It leaves the development sources and ZIP unchanged. The final two commands
test the release workflow with simulated services and preview the notes
locally. None of these commands installs or publishes the addon.

- [Maintainer handover](docs/HANDOVER.md)
- [Source and dependency notes](docs/SOURCES.md)
- [Changelog](CHANGELOG.md)

</details>
