# Custom campaigns: the road to the Third War — design

Status: approved in conversation with Rose, 2026-12-09 (this document writes it down).

## Intent

New campaigns for Tides Aloft's Warcraft II engine that tell Warcraft's own history, in order, from the
years after the Second War up to the Third War. The story follows the lore as it happened: real events,
characters, places and the order they happened in, nothing invented that contradicts canon. Both sides of
each era get a campaign, and neither side is written as the good one: the Alliance ran the internment
camps and Proudmoore's hatred ends in an attack on Durotar; the Dragonmaw enslaved a dragon queen.

Alongside them, an optional **flight-path mode**: the destination you pick at a flight master gives you a
mission about that place's history, briefed as "before" (what happened there then, which you play) and
"now" (how it stands in World of Warcraft, where you're about to land).

Maps are laid out like the World of Warcraft zones they stand for, so a player recognises Durnholde's
hills, Southshore's coast or the Grim Batol mountains at once.

## Goals

- Eras, in build order, each with both sides:
  1. **The Internment Years** — the orcs breaking the camps open; the Alliance holding them, and the
     Dragonmaw and the captive red dragonflight at Grim Batol.
  2. **Kul Tiras** — Proudmoore's fleet; the trolls and pirates who fight it.
  3. **Flight-path missions** (an option, off until turned on).
  4. **The Third War** — human, orc, undead and night elf, as in Warcraft III.
- Campaign length **builds up**: the early eras are short (5–6 missions per side), the Third War is
  full-size (Warcraft III's 8–10 per side or more). Every mission is a documented event; no filler.
- Maps that match the WoW zones' layout.
- Briefings and dialogue in our own words, faithful to the events.
- Flight-path missions that fit the flight: sized to the route's flying time, and either ended by the
  landing (stands and sieges, scored) or paused on landing and resumed next flight (raids, rescues).

## Non-goals

- Copying Blizzard's text: no game script lines, novel passages or wiki prose word for word. Facts and
  events are followed exactly; the wording is ours. (The repo is public.)
- An in-addon map editor (considered: approach C below). Maybe later, once campaigns exist.
- Narrated voice briefings at first: text. Rose may add voices later, as with the secret heroes.
- Carrying heroes or units over between missions (Rose, 2026-12-09: no carry-over). Every mission starts
  with what the lore puts there, as in Warcraft II.
- Choosing the next mission: missions run in the lore's order, one after another (builder's call, Rose
  may change it).

## Anti-goals (a failure even if it works)

- A mission that contradicts the lore, or invents an event to fill a gap.
- A map a WoW player can't place.
- A flight-path mission you can't finish: cut off by the landing with no way back to it.
- Anything that runs on its own or downloads code (CLAUDE.md).

## Constraints

- CLAUDE.md: updates through GitHub Desktop only; nothing self-running; the addon stays installable from
  a clone; converted Warcraft II folders (Art, Data, Sounds, Movies) stay gitignored; fetch and rebase
  before pushing, never force-push.
- Warcraft II's own art, sounds and map data come only from the player's copy through the converter.
- **Campaign sprites go in the repo** (Rose, 2026-12-09: fan art, never sold): the sheets Rose draws for
  the campaigns are tracked in their own folder and ship with the addon. The secret Survivors heroes'
  sheets stay private (ArtSource/, Art/ stay gitignored), since the pictures would show the hidden
  roster. Rose's other pictures and voices stay private too. **Builder's call:** every new unit also has
  a stand-in from the converted Warcraft II sprites, for players who haven't updated yet and for testing.
- **Secret characters (relaxed by Rose):** campaign files may name lore characters in plain text, secret
  heroes included ("it makes players hope they are in Survivors"). The Survivors side is unchanged: the
  codex stays encoded, and nothing in Survivors code, data, docs or commits links a name to the hidden
  roster. The codex guard test is narrowed to the Survivors files so campaign text doesn't trip it.

## Approaches considered

- **A. Generated maps (chosen).** A tool turns a text layout (coast, forest, hills, mines, bases) into a
  real Warcraft II `.pud` map, with proper tile edges; the existing converter imports it like any map.
  Claude also writes the story, briefings and mission scripts, and bot games check each map is winnable
  and fits its flight time. Maps look tidy rather than hand-made, but being real `.pud` files, any of
  them can be opened and touched up in Warcraft II's own editor.
- **B. Rose builds maps in Warcraft II's editor.** Most authentic; moves most of 45+ maps' work onto
  her.
- **C. A map editor inside the addon.** A project of its own that makes no mission by itself.

Rose picked A, adding that maps follow the WoW zones' layout.

## How it works

### Maps

- `tools/mapgen.py` (new): text layout + unit list → `.pud`, choosing transition tiles for every
  terrain boundary (grass/water/coast/forest/rock, per tileset) the way Warcraft II's editor does.
- Generated maps live in the repo (e.g. `CustomMaps/<era>/<mission>.pud`): their layouts are ours; the
  tile graphics still come from the player's copy at conversion. The converter is extended to pick that
  folder up. Each layout is drawn from the WoW zone it stands for (landmarks, roads, coastlines, where
  the towns sit), scaled to Warcraft II's 32–128 tile maps.
- Tests: every map converts, has each player's start, mines and paths, and a bot can win it.

### Missions

- A custom-campaign table beside `ns.CAMPAIGNS` (same victory/defeat trigger style the Wargus missions
  use), with briefing text, objectives, allowed units/upgrades, and the map.
- Each era's mission list is drafted from the lore sources (Warcraft III, *Lord of the Clans*, *Day of
  the Dragon*, *Tides of Darkness*/*Beyond the Dark Portal* background, WoW zone history), with the
  sources listed, and **shown to Rose for approval before its maps are built**.
- The campaign menu gains the new eras and sides beside the original two wars.

### New units and races

- Per era, a list of the new units needed (stats, abilities, sprite sheet spec) goes to Rose when that
  era starts, so she can draw them. Internment Years: mostly existing units, plus camp buildings, named
  heroes and the captive dragon queen. Kul Tiras: trolls, pirates, ships, harbour buildings. Third War:
  two full races, undead and night elf (workers, soldiers, casters, buildings, upgrades, AI).
- Sprites go through the existing art pipeline (`tools/secretart.py` route) into a tracked campaign art
  folder, with stand-ins.

### Flight-path missions

- An option in the settings; off by default.
- The addon notes the destination when a flight is taken (WoW reports the node picked at the flight
  master); zones flown over don't matter.
- Briefing in two parts: **Before** (the history you'll play) and **Now** (the place in WoW today).
- **Fitting the flight:** each route's flying time is recorded the first time it's flown; until then
  it's estimated from the flight-map distance (flight speed is constant). The destination's mission is
  sized to that time.
- **Two kinds of mission:** where the history was a stand or a siege, the landing ends the mission and
  it's scored (full, partial or failed hold). Raids, rescues and other clear-win missions pause on
  landing and resume on the next flight (builder's call: whatever the next destination is; the
  briefing screen offers to drop it instead).
- Destinations are added over time, each with its own map; the "before" era is whichever era of this
  timeline the place's history belongs to.

## Build order

0. Foundations: map generator, custom-campaign table and menu entries, one proof mission end to end.
1. The Internment Years, both sides (short).
2. Kul Tiras, both sides.
3. Flight-path mode, with a first set of destinations.
4. The Third War, four sides (full size), with the undead and night elf races.

Each step gets its own plan; each era's mission list is approved by Rose before building.

## Left to the builder

- The mission lists themselves (from the sources, for Rose's approval), map layouts, unit stats.
- Exact size tiers for flight times, the score bands for timed stands.
- The `.pud` writer's details (tile numbering per tileset, transition rules).
