# Sprites for the Internment Years

Each sheet replaces a Warcraft II stand-in, so it uses that sheet's layout: the same frame size, 5 columns
(the five facings Warcraft II draws, north to south; the other three are mirrored), and the same rows of
animation (standing and walking first, then attacking, then dying). The easiest way is to open the stand-in
in SpriteMaker and draw over it.

Put each in `CampaignArt/src/<folder>/` as `sheet.png` (transparent background) with the `sheet.json`
below, then run `py tools/campaignart.py` (or send them to me and I'll do it). Until a sheet exists, the unit
uses its stand-in.

## The Alliance (Day of the Dragon)

| Folder | Who | Stand-in | Frame | sheet.json |
|---|---|---|---|---|
| `rhonin` | Rhonin, a young red-haired mage of the Kirin Tor | Mage | 72×72, 80 frames | `{"fw": 72, "fh": 72, "cols": 5, "count": 80}` |
| `vereesa` | Vereesa Windrunner, high elf ranger | Elven Archer | 72×72, 50 | `{"fw": 72, "fh": 72, "cols": 5, "count": 50}` |
| `falstad` | Falstad Wildhammer on his gryphon | Gryphon Rider | 80×80, 65 | `{"fw": 80, "fh": 80, "cols": 5, "count": 65}` |
| `krasus` | Krasus, a silver-haired elf mage (secretly a red dragon) | Mage | 72×72, 80 | `{"fw": 72, "fh": 72, "cols": 5, "count": 80}` |
| `nekros` | Nekros Skullcrusher, Dragonmaw warlock with a peg leg | Death Knight | 72×72, 65 | `{"fw": 72, "fh": 72, "cols": 5, "count": 65}` |
| `alexstrasza` | Alexstrasza, the red Dragonqueen | Dragon | 88×80, 50 | `{"fw": 88, "fh": 80, "cols": 5, "count": 50}` |
| `deathwing` | Deathwing, black dragon, armored, burning seams | Dragon | 88×80, 50 | `{"fw": 88, "fh": 80, "cols": 5, "count": 50}` |
| `demon_soul` | The Demon Soul: a dark golden disc on a pedestal | Runestone | 64×64, 1 | `{"fw": 64, "fh": 64, "cols": 1, "count": 1}` |

## The Orcs (Lord of the Clans)

| Folder | Who | Stand-in | Frame | sheet.json |
|---|---|---|---|---|
| `thrall` | Thrall, young orc in a gladiator's leathers | Grunt | 72×72, 60 | `{"fw": 72, "fh": 72, "cols": 5, "count": 60}` |
| `grom` | Grom Hellscream, black-jawed, with his axe | Grunt | 72×72, 60 | `{"fw": 72, "fh": 72, "cols": 5, "count": 60}` |
| `doomhammer` | Orgrim Doomhammer, black plate armor and the Doomhammer | Grunt | 72×72, 60 | `{"fw": 72, "fh": 72, "cols": 5, "count": 60}` |
| `drekthar` | Drek'Thar, old blind Frostwolf shaman | Death Knight | 72×72, 65 | `{"fw": 72, "fh": 72, "cols": 5, "count": 65}` |
| `blackmoore` | Aedelas Blackmoore, mounted lieutenant general | Knight | 72×72, 70 | `{"fw": 72, "fh": 72, "cols": 5, "count": 70}` |
| `taretha` | Taretha Foxton, a young woman of Durnholde | Peasant | 72×72, 65 | `{"fw": 72, "fh": 72, "cols": 5, "count": 65}` |

These are lore characters for the campaigns, so their sheets go in the repo (fan art, never sold), unlike
the secret Survivors heroes' sheets.
