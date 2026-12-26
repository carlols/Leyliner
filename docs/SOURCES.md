# Source provenance

Leyliner’s original software and documentation are covered by the
[MIT License](../LICENSE). See [NOTICES.txt](../NOTICES.txt) for artwork
permissions and third-party credits.

### Included in both addon ZIPs

- **HereBeDragons and Pins.** Core minor 35 and Pins minor 17 match the
  project inventory for [2.18-release](https://github.com/Nevcairiel/HereBeDragons/releases/tag/2.18-release).
  The previous import record identifies the four Lua files as extracted
  from that archive and records its SHA-256 as
  `095609a13af365bd2565fb2ad304482fcee4d92763940e0b24e44b8d772980b9`.
  The release review verified that digest and matched all four Lua
  files after normalizing line endings. The TOC names Nevcairiel as author
  and lists the BSD license. The archive has no standalone license file.
  [CurseForge](https://www.curseforge.com/wow/addons/herebedragons/license)
  shows a BSD template with placeholders. The local
  [combined notice](../src/Libraries/MapLibraries.txt) names Hendrik Leppkes
  (Nevcairiel). The import notes trace the completed notices to accompanying
  distributions of What's Training and Questie. Keep the conditions,
  disclaimer and non-endorsement terms.
- **CallbackHandler-1.0**, minor 8, revision 26. The combined notice credits
  the Ace3 Development Team. Preserve the [Ace3 terms](https://raw.githubusercontent.com/WoWUIDev/Ace3/master/LICENSE.txt),
  including restrictions on standalone redistribution and endorsement.
  Keep the library embedded with the addon.
- **LibStub**, minor 2. Its [source header](../src/Libraries/LibStub.lua)
  declares public domain and credits the contributors. The combined notice
  repeats that credit.
- **Barlow Semi Condensed** Medium, SemiBold and Bold. All three font name
  tables identify version 1.408 and the Barlow Project Authors. The included
  [OFL 1.1](../src/Media/BarlowSemiCondensed-OFL.txt) credits the same authors
  as [Google Fonts](https://raw.githubusercontent.com/google/fonts/main/ofl/barlowsemicondensed/OFL.txt).
  Keep the fonts bundled with their notice and outside the project license.
  See the [official terms](https://openfontlicense.org/open-font-license-official-text/).
- **OpenMap approaches.** [Approaches.lua](../src/Data/Approaches.lua)
  preserves the [pinned MIT notice](https://github.com/openmap-world/openmap/blob/cb40f458f81d3bf12d868185f23fa854596e1b80/LICENSE)
  for OpenMap contributors and its exclusion of game map art. The
  [generator](../scripts/destination_catalogue.py) pins both input hashes
  and selects approximate approaches from Places.lua. The assembled Lua
  includes the grant. No OpenMap map textures are in the package.
- **Inn references.** See the [landmark register](NETWORK.md) for the pinned
  Olympus and All The Things inputs (MIT) and the Efficient Games
  observations (CC BY 4.0). Their credits ship in NOTICES.txt.
- **Artwork.** The following six prepared textures ship. The authoring
  files stay outside the ZIP.

| Texture | Evidence and remaining work |
| --- | --- |
| FeedbackIcons.tga | Recreated byte for byte with [feedback_icons.py](../artwork/feedback_icons.py) in a temporary copy. |
| Northstar.tga | Recreated byte for byte with [northstar.py](../artwork/northstar.py) in a temporary copy. |
| ScenicHeader.tga | [ScenicHeader.svg](../artwork/ScenicHeader.svg) rendered at 1024 × 256 in Edge matched every shipped RGB value. All shape references are local. |
| OrbitIcons.tga | [OrbitIcons.svg](../artwork/OrbitIcons.svg) contains the editable shapes. The first 14 cells matched the original render at a threshold of 120. The final two cells use new project drawings described below. |
| StarOrbitEmblem.tga and StarOrbitMinimap.tga | The original Codex session records generation and export of the two Star Orbit variants. Both PNG inputs referenced by the export were located. |

The original Codex session records drawing the scenic header and the
first Orbit sheet. Leyliner redrew the dungeon gate and raid crown in
Codex for 1.0 using a pointed open arch and a separate crown band.
These shapes replace two later additions whose origins were unclear.

The 512 × 128 sheet has eight columns and two rows. Render the SVG in
Edge with a 512 × 128 viewBox at 8× on black. Average each 8 × 8 block
of grayscale samples into one alpha value. Replace only the alpha in
the last two 64 × 64 cells of the lower row, preserving white RGB and
the top-down 32-bit TGA layout. Check for clear margins and preview
both gold and violet at 16 pixels.

### Development dependencies

- **Test tooling.** Lupa 2.8 is a development dependency referenced by
  [requirements.txt](../tests/requirements.txt). The ZIP contains no Python
  interpreter, Lupa binaries, tests or artwork scripts.

### Documentation images

The [overview](../README.md) and [player guide](PLAYER_GUIDE.md) use
lossless crops of the owner’s in-game captures from Leyliner 1.0.0.
The UI examples include game item imagery. Blizzard retains its rights
to game content. The [artwork terms](../NOTICES.txt) apply to Leyliner’s
own artwork. The original SVG illustrations remain in `docs/illustrations`.
Neither the screenshots nor the illustrations ship in the addon ZIP.
