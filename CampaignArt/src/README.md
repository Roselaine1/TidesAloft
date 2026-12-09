# Lore campaign sprites

These ship with the addon (fan art for a free addon; never sold). The secret Survivors heroes' sheets
do NOT go here: they stay in ArtSource/, which is private.

One folder per sprite: `CampaignArt/src/<name>/` with
- `sheet.png`: the frames in a grid, like Warcraft II's own unit sheets (one column per facing),
  on a transparent background;
- `sheet.json`: `{"fw": 72, "fh": 72, "cols": 5, "count": 45}` (frame width and height, columns, frames).

Then run `py tools/campaignart.py`: it writes `CampaignArt/<name>.tga` and `CampaignArt.lua`.
A unit uses it with `file = "campaign/<name>"`, plus `standin = "<a Warcraft II sprite>"`, which draws
until the sheet exists (or for anyone who hasn't pulled it yet).
