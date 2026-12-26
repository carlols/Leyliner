# Resting location references

[RestSites.lua](../src/Data/RestSites.lua) contains 54 approximate inn
locations for WoW Forever. Leyliner keeps stable keys, display names,
ordering and faction filters. The sources below supply the positions.
They do not guarantee that a character can reach or rest at a particular
point. Use the in-game resting indicator to confirm.

## Position sources

- **O · 45 positions.** [Olympus ArenaPlaces.lua](https://github.com/dnl-gentile/olympus-addon/blob/45fd172dafa06a2b5f07c72583c6a1f32dfc68ba/Olympus/ArenaPlaces.lua)
  (MIT) identifies inns and capital locations for build 1.60.1.70124.
  Use the 45 entries with an `inn_` key, convert normalized map points
  to percentages and translate neutral access to Both. An inn's resting
  area and the innkeeper can be some distance apart. For example, Aerie
  Peak uses the Wildhammer Keep inn reference.
- **T · 3 positions.** All The Things (MIT) lists the innkeepers for
  [Talrendis Point](https://github.com/ATTWoWAddon/AllTheThings/blob/4edd3e9aa79f610679efd709eb20e792df1f7fa1/.contrib/.db/forever/zones/kalimdor/azshara.lua)
  (240482) and [Elderwild](https://github.com/ATTWoWAddon/AllTheThings/blob/4edd3e9aa79f610679efd709eb20e792df1f7fa1/.contrib/.db/forever/zones/kalimdor/mount%20hyjal.lua)
  (258380 Alliance and 244512 Horde).
- **E · 6 positions.** Data from [Efficient Games](https://efficient.games),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  From [EG Link output for WoW Forever](https://github.com/JIVESCORP/eg-link-output-wowf/tree/d342e7acbd9e20495b244eaaf2feb331f4a72f53/data/wowf),
  select NPCs with a binding interaction or explicit inn binding option.
  Take each axis's median on the stated map within one build and round
  to tenths of a percentage point. Leyliner supplies labels and eligibility.
  The license covers the compilation and observations, excluding Blizzard
  game content.

| Location | Map | NPC | Build | Eligibility |
| --- | ---: | ---: | --- | --- |
| Farholde Keep | 2548 | 257595 | 1.60.1.71427 | Alliance |
| Rog'mar | 2548 | 256675 | 1.60.1.70959 | Horde |
| Powderfuse Port | 2548 | 255894 | 1.60.1.71139 | Both |
| Summit of Eternity | 2482 | 243815 | 1.60.1.71427 | Both |
| Shen'dar Village | 2521 | 254089 | 1.60.1.71619 | Excluded |
| Valanaar | 2521 | 255940 | 1.60.1.71346 | Excluded |

Both Zephras Isle rows remain outside rankings pending access and projection
checks. Shared access at Summit and Powderfuse is an assumption. Missing
faction data alone cannot verify access. Preserve [all notices](../NOTICES.txt).

## Offline source check

Place unmodified raw files in a private folder with a subfolder for each
full revision listed in [the checker](../scripts/check_landmarks.py).
Use the filenames ArenaPlaces.lua, azshara.lua and mount hyjal.lua from
the links above. For each distinct EG build, save its `npcs.json` as
`<build>.json` in the EG revision folder.

Run `python scripts/check_landmarks.py <folder>`. It verifies input hashes,
reads Lua as text, reconstructs the coordinates and compares the resulting
rows with the shipped catalogue. It never writes to the addon. The regular
test suite and release builder need no upstream downloads.
