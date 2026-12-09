# Custom campaigns, step 0: Foundations — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (Rose's standing rule: no subagents) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Everything a lore campaign needs before its first real mission: a map generator that writes real Warcraft II `.pud` files, generated maps shipped with the addon, a custom-campaign table with its own menu and mission flow, a tracked campaign-art folder with stand-ins, and one hidden proof mission played end to end.

**Architecture:** `tools/mapgen.py` turns a text layout into a `.pud` (kept in `CustomMaps/` for Warcraft II's editor) and, with the converter's own `parse_pud`/`encode_map`, into `CustomMaps.lua`, which the addon loads after the converted data, so Rose never re-runs the converter for new missions. `CustomCampaigns.lua` registers missions into the same `ns.CAMPAIGNS` / texts tables the Warcraft II missions use, under ids that can't be mistaken for them (`cc_…`). `tools/campaignart.py` turns sheets in `CampaignArt/src/` into tracked textures plus `CampaignArt.lua`; units name their art and a Warcraft II stand-in.

**Tech Stack:** Lua 5.1 (WoW addon), Python 3 standard library (tools), the WoW mock tests in `/home/claude/tests`.

**Spec:** `docs/superpowers/specs/2026-12-09-custom-campaigns-design.md`

## Global Constraints

- CLAUDE.md: nothing self-running or downloading; installable from a GitHub Desktop clone; Art, Data, Sounds, Movies stay gitignored; fetch and rebase before pushing, never force-push; release workflow adds the version commit (don't edit `## Version`).
- Edit in `/home/claude/TidesAloft` (source), test in `/home/claude/tests`, release by copying changed files into `/home/claude/tidesaloft`.
- Campaign ids start `cc_` and never match `^level`.
- Briefings and texts in our own words; no Blizzard script lines or wiki prose.
- Campaign files may name lore characters; Survivors files never link a name to the hidden roster; the secret heroes' sheets stay private.
- The proof mission is hidden (slash command only): no lore content ships before Rose approves an era's mission list.
- Python tools: standard library only; run with `python3 -I`.

## Review Focus

1. A player with no converted data (or the stub `Data/*.lua`): `CustomMaps.lua`, `CustomCampaigns.lua`, `CampaignArt.lua` load without errors and the menu shows nothing broken. → Task 2 and Task 4 tests.
2. Custom ids leaking into the Human/Orc/Beyond the Dark Portal lists, their "next mission", or the Custom Game map list. → Task 3 test.
3. Saving and loading a custom mission (the map is found by name). → Task 5 test.
4. A generated map with an illegal tile edge (three terrains on one tile, or a pair Warcraft II has no tiles for). → Task 1 test over every map in `CustomMaps/src/`.
5. A `.pud` that Warcraft II's own editor can't open: not testable here. Task 1 writes every section the editor expects and round-trips through `parse_pud`; Rose opens the proof map in the editor once (noted in the hand-off).

---

### Task 1: Map generator (`tools/mapgen.py`)

**Files:**
- Create: `tools/mapgen.py`, `CustomMaps/src/README.md` (the layout format, short)
- Modify: `tools/war2convert.py` (`encode_map(name, m, need_art=True)`: skip the swamp-art check when `need_art` is false)
- Test: `/home/claude/tests/mapgen_test.py`

**Interfaces:**
- Produces: `python3 -I tools/mapgen.py [layout.txt ...]` (no args = every `CustomMaps/src/*.txt`) → `CustomMaps/<id>.pud` per layout and `CustomMaps.lua` (all of them). Python API: `read_layout(path) -> dict`, `build_tiles(layout) -> list[int]` (PUD tile values, row-major), `write_pud(layout, tiles) -> bytes`, `QUAD` (pattern index 0–13 → corner mask).
- Layout file: header lines `id:`, `name:` (shown title), `tileset:` (summer|winter|wasteland|swamp), `size: W H`; `player: <n> <race human|orc> <person|computer|neutral> gold=<g> wood=<w> oil=<o> start=<x>,<y> [ai=<name>]`; `unit: <unit-kind> <player> <x> <y> [value]`; then `terrain:` and H rows of W characters: `~` deep water, `-` shallow water, `,` coast, `=` dark coast, `.` grass, `:` dark grass, `T` forest, `^` rocks.

- [ ] **Step 1: Write the failing tests** in `mapgen_test.py`:
  - `test_quad_table_matches_real_maps`: from `/tmp/alldata.lua` (parse with a small Lua-table reader, or run `lua51` to dump gfx/terr as JSON) and `tools/wc2tables.json`, find each mixed tile's (slot, pattern) by its graphic index, read its 4 corners' terrain from the neighbouring tiles, and assert `QUAD[pattern]` agrees for ≥ 95% of mixed tiles in the summer and winter maps.
  - `test_every_layout_is_legal`: for each `CustomMaps/src/*.txt`, `build_tiles` gives tiles whose corners hold ≤ 2 terrains, and every pair is one Warcraft II has tiles for: deep–shallow water, shallow water–coast, coast–dark coast, coast–rocks, coast–grass, grass–dark grass, grass–forest.
  - `test_pud_round_trip`: `parse_pud(write_pud(...))` gives back size, tileset, tiles, players (race, gold, wood, start) and units; the file holds the sections TYPE, VER, DESC, OWNR, ERA, DIM, UDTA, UGRD, SIDE, SGLD, SLBR, SOIL, AIPL, MTXM, SQM, OILM, REGM, UNIT.
  - `test_shapes_survive`: a layout's own characters come back as the same terrain codes (`encode_map` terr string: W for water, L/C for land and coast, F forest, R rock) except on the transition ring.
- [ ] **Step 2: Run** `cd /home/claude/tests && python3 -I mapgen_test.py` — Expected: FAIL (no module `mapgen`).
- [ ] **Step 3: Implement `tools/mapgen.py`.** Approach: terrain onto the (W+1)×(H+1) corner grid (each tile's character on its four corners, the higher-priority terrain winning where tiles disagree), then a legalising pass that inserts the bridging terrain (water next to grass gets a coast ring, and so on) until every tile is legal; solid tiles `slot << 4 | variant`, mixed `(slot+1) << 8 | pattern << 4 | variant` (variants spread by a hash of x,y, only from lists with entries). Derive `QUAD` once with the Step 1 method and write it in as a constant, with a comment saying how. SQM/REGM/OILM from the terrain as Warcraft II defines them (passable land, water, unpassable).
- [ ] **Step 4: Run** the tests — Expected: PASS.
- [ ] **Step 5: Commit** (source): `feat(tools): mapgen - text layouts to Warcraft II maps`.

### Task 2: Generated maps in the addon (`CustomMaps.lua`)

**Files:**
- Create: `CustomMaps.lua` (generated by Task 1's tool; header comment says so), toc line after `Data\Movies.lua`
- Test: `/home/claude/tests/custom_maps_test.lua` (args: `/tmp/alldata.lua`)

**Interfaces:**
- Consumes: Task 1's `CustomMaps.lua` output.
- Produces: each generated map appended to `TidesAloftData.maps` as `{name = "Campaign: <id>", desc = <name:>, w, h, tileset, gfx, terr, players, units}`, once (a map of that name already present is skipped).

- [ ] **Step 1: Failing test:** loading `/tmp/alldata.lua` then `CustomMaps.lua` adds `Campaign: cc_proof_01` exactly once (load it twice); `ns.NewGame` on it gives the layout's size and the player's start units; loading `CustomMaps.lua` with `TidesAloftData = nil` and with the stub `Data/Maps.lua` raises nothing and leaves a `maps` table.
- [ ] **Step 2: Run** — Expected: FAIL (no map).
- [ ] **Step 3: Implement** the loader body the tool writes (create `TidesAloftData`/`.maps` if missing; skip known names) and add the toc line.
- [ ] **Step 4: Run** — Expected: PASS. Run `bash run_campaign.sh` — Expected: `DONE` only.
- [ ] **Step 5: Commit**: `feat: generated campaign maps ship with the addon`.

### Task 3: Custom campaigns: table, menu, mission flow

**Files:**
- Create: `CustomCampaigns.lua` (toc after `Campaigns.lua`)
- Modify: `UI.lua` (`MissionList` only `^level` ids; `SkirmishList` leaves out `cc_` maps; main menu item "Lore Campaigns"; a pick screen for custom campaigns; the campaign screen runs a custom campaign; `ns.NextLevelIndex` follows a custom campaign's order)
- Test: `/home/claude/tests/custom_campaign_ui_test.lua` (args: `/tmp/alldata.lua /tmp/empty.lua`)

**Interfaces:**
- Produces: `ns.CUSTOM = {order = {<key>...}, campaigns = {[key] = {title, side, race (0|1), missions = {<id>...}}}}`; `ns.DefineMission(id, def)` with `def = {title, objectives = {...}, briefing, units = {<allowed kinds>}, victory = fn(api) -> fn() -> bool, defeat = fn(api) -> fn() -> bool}` → fills `ns.CAMPAIGNS[id]` (allow list in the Wargus `{"one", kind, "A"}` form, triggers in the existing `{action=, build=}` form) and `TidesAloftData.texts[id] = {title, objectives, briefing}`; `ns.DefineCampaign(key, def)` appends to `ns.CUSTOM`. A campaign shows in the menu only when at least one of its missions has a map.

- [ ] **Step 1: Failing test:** the test defines a campaign `cc_test` with two missions on the proof map (victory: player has ≥ 1 farm; defeat: no units). Assert: the main menu shows "Lore Campaigns" only when such a campaign exists, with a free hotkey; it lists "cc_test"; Continue starts mission 1 with its briefing text; forcing victory then Continue on the results screen starts mission 2; `DB().done` marks mission 1; the Human, Orc and Dark Portal lists, their next-mission and `SkirmishList` contain no `cc_` id.
- [ ] **Step 2: Run** — Expected: FAIL (no menu item).
- [ ] **Step 3: Implement** `CustomCampaigns.lua` (`DefineMission`, `DefineCampaign`, the allow-list helper) and the `UI.lua` changes. The briefing, act card and music paths already treat a non-`level` id as having no act card or narration: check, don't add.
- [ ] **Step 4: Run** this test, the UI suite and `run_campaign.sh` — Expected: PASS / `DONE`.
- [ ] **Step 5: Commit**: `feat: custom campaigns - table, menu, mission order`.

### Task 4: Campaign art folder and stand-ins

**Files:**
- Create: `tools/campaignart.py`, `CampaignArt/src/README.md` (how to add a sheet), `CampaignArt.lua` (generated; toc after `Data\Assets.lua`)
- Modify: `UI.lua` unit sprite lookup (a unit's `file`, then its `standin`); `.gitignore` only if it would hide `CampaignArt/`
- Test: `/home/claude/tests/campaign_art_test.py` and `/home/claude/tests/campaign_art_test.lua`

**Interfaces:**
- Produces: `CampaignArt/src/<name>/sheet.png` + `sheet.json` `{fw, fh, cols, count}` → `CampaignArt/<name>_<page>.tga` (32-bit, power-of-two pages) and `CampaignArt.lua` registering `TidesAloftData.assets.sprites["campaign/<name>"]` in the converter's sprite-entry form (`{cols, count, fw, fh, pages = {{path, row0, rows, tw, th}}}`). Unit definitions may carry `file = "campaign/<name>"` and `standin = "<Warcraft II sprite key>"`.

- [ ] **Step 1: Failing tests:** Python: a generated 2×2-frame sheet in a temp dir converts to a TGA whose header has the right size and alpha, and a `CampaignArt.lua` entry with those numbers; `git check-ignore CampaignArt/x.tga` says not ignored. Lua: a unit with `file = "campaign/none"` and `standin = "human/units/footman"` draws the footman's sprite; with the entry registered, it draws the campaign one; `CampaignArt.lua` loads with no `TidesAloftData`.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement** the tool (PNG reading as `secretart.read_png` does; `war2convert.write_tga` with `bgra`) and the lookup.
- [ ] **Step 4: Run** — Expected: PASS; UI suite unchanged.
- [ ] **Step 5: Commit**: `feat: campaign art folder with stand-ins`.

### Task 5: Proof mission, end to end (hidden)

**Files:**
- Create: `CustomMaps/src/cc_proof_01.txt` (48×48 summer: a coastline, a forest edge, a gold mine, your town hall and peasants, a small enemy camp with a barracks), regenerate `CustomMaps.lua`, `CustomMaps/cc_proof_01.pud`
- Modify: `CustomCampaigns.lua` (the mission, in no campaign), `UI.lua` (`/tides proof` starts it)
- Test: `/home/claude/tests/custom_proof_test.lua` (args: `/tmp/alldata.lua /tmp/empty.lua`)

**Interfaces:**
- Consumes: Tasks 1–4.

- [ ] **Step 1: Failing test:** `/tides proof` opens the briefing for `cc_proof_01` (title, objective "Destroy the enemy barracks"); the menu shows no "Lore Campaigns" (the proof belongs to no campaign); with the human side bot-played, the enemy barracks falls and the game ends in victory within 20 game minutes; save mid-mission, load, and the loaded game is on the same map with the same level id; victory sets `DB().done.cc_proof_01`.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement** the layout, mission and slash command.
- [ ] **Step 4: Run** this test, `mapgen_test.py`, `run_campaign.sh`, `/tmp/runall.sh`, the Survivors UI tests — Expected: all pass.
- [ ] **Step 5: Commit**: `feat: a hidden proof mission for the campaign tools`.

### Task 6: Secrets guard scoped to Survivors, and release

**Files:**
- Modify: `/home/claude/tests/surv_codex_test.lua` (the plain-text search skips `CustomCampaigns.lua`, `CustomMaps.lua`, `CustomMaps/`, `CampaignArt/`, `docs/`); `run_campaign.sh` (the new tests)
- Release: copy `tools/mapgen.py`, `tools/war2convert.py`, `CustomMaps/`, `CustomMaps.lua`, `CustomCampaigns.lua`, `CampaignArt/`, `CampaignArt.lua`, `UI.lua`, toc lines into the repo; fetch, rebase, push; check the release.

- [ ] **Step 1: Failing test:** a vault name written into a temp copy of `CustomCampaigns.lua` is not flagged; the same name in a temp `Survivors/zz.lua` is (then both are removed).
- [ ] **Step 2: Run** — Expected: FAIL (the campaign copy is flagged).
- [ ] **Step 3: Implement** the exclusions.
- [ ] **Step 4: Run** the codex test and every suite — Expected: PASS.
- [ ] **Step 5: Release** as the routine says, with `git grep` for vault names over the Survivors files; tell Rose `/tides proof` and to open `CustomMaps/cc_proof_01.pud` in Warcraft II's editor once.
