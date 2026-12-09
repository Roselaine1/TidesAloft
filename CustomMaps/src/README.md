# Campaign map layouts

Each `<id>.txt` here is one mission's map. `py tools/mapgen.py` turns them into `CustomMaps/<id>.pud`
(open it in Warcraft II's own map editor to touch it up) and `CustomMaps.lua`, which the addon loads.

```
# comments start with #
id: cc_internment_orc_01        the mission id (starts cc_)
name: Durnholde                 the map's title
tileset: summer                 summer | winter | wasteland | swamp
size: 64 64                     width height, in tiles (32 to 128)
player: 0 orc person gold=2000 wood=1000 oil=0 start=10,50
player: 1 human computer gold=5000 wood=2000 oil=0 start=50,10 ai=wc2-land-attack
unit: unit-great-hall 0 8 48            kind owner x y [value]  (x, y: the top-left tile)
unit: unit-gold-mine 15 14 52 4         a mine's value is its gold in 2500s; player 15 is neutral
terrain:
~~~~~~~~--,,......TTTT....
... one row per line, exactly `size` rows of `size` characters ...
```

Player types: `person` (you), `computer`, `neutral`, `rescue` (prisoners or allies who join you when
one of your fighting units reaches them; reaching their town hall brings them all). Teams (who is
allied with whom, a third side against everyone) are set in the mission, not the map.

Terrain characters: `~` deep water, `-` shallow water, `,` coast, `=` dark coast, `.` grass,
`:` dark grass, `T` forest, `^` rocks. (In winter, wasteland and swamp the same characters are
snow, dirt or mud, as Warcraft II's tilesets have them.)

Draw it plainly: the tool adds the edges itself (a coast between sea and grass, an edge between rock and
grass), as Warcraft II's editor does, moving the drawn line by a square where it has to.
Unit kinds are Warcraft II's (`unit-footman`, `unit-great-hall`, ... as in Rules.lua).
