# Your own hero art

Some heroes can use pictures you make yourself (with an image generator, a drawing program, or anything else). A small tool turns them into Warcraft II-style sprites so they sit naturally next to the real units. Everything stays on your PC: the pictures and the files made from them are in `.gitignore`, so GitHub Desktop never uploads them.

## What to make, for each hero

Put two pictures in `ArtSource\Secret\<folder>\` inside the addon folder. Which folder belongs to which hero is in your private notes, not here.

- **stand.png:** the whole figure from the side, **facing right**, standing still. A plain, flat background in one colour (not white if the figure has white edges). Any size; taller than 200 pixels works best.
- **portrait.png:** head and shoulders, roughly square, on a plain background.

Save them as ordinary 8-bit PNGs (RGB or RGBA). 16-bit or palette PNGs give an error that says so.

## Making them game-ready

1. Run the Warcraft II converter first, if you haven't (the colours and sizes come from its files).
2. Double-click `tools\secretart.py`, or run `py tools\secretart.py` from the addon folder.
3. Open `Art\Secret\preview.tga` in any image viewer. Each hero stands next to the unit it replaces and a few others, with its portrait at the end. If a hero looks too dark, too busy or cut off, adjust the picture and run the tool again.
4. In game, type `/reload`.

The tool removes the background, shrinks the figure to Warcraft II unit size with hard pixel edges, uses only Warcraft II's own colours, and adds the dark outline the units have. A hero without pictures keeps its stand-in look.
