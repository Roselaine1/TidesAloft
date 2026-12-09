# Lore campaigns, era 1: The Internment Years — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (Rose's rule: no subagents) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Internment Years playable from Lore Campaigns: the Alliance's *Day of the Dragon* (5 missions) and the Orcs' *Lord of the Clans* (6), on maps laid out like their WoW zones, with named heroes on stand-in sprites and a sprite spec list for Rose.

**Architecture:** A small mission kit in `CustomCampaigns.lua` (hero units built on Warcraft II ones, story events, place and hero checks, rescue, teams) hooks into the existing trigger loop in `Mechanics.lua`. Each campaign is one file (`Campaigns/InternmentAlliance.lua`, `Campaigns/InternmentHorde.lua`) of `DefineUnit`/`DefineMission`/`DefineCampaign` calls; each map is a layout in `CustomMaps/src/`, built by `tools/mapgen.py`.

**Tech Stack:** Lua 5.1 (WoW addon), Python 3 standard library (mapgen), the WoW mock tests.

**Spec:** `docs/superpowers/specs/2026-12-09-internment-years-design.md` (with `2026-12-09-custom-campaigns-design.md`)

## Global Constraints

- CLAUDE.md: nothing self-running or downloading; installable from a clone; Art/Data/Sounds/Movies gitignored; fetch and rebase before pushing, never force-push; don't edit `## Version`.
- Lore as it happened, both sides, our own words (no Blizzard script lines or wiki prose); no carry-over; missions in lore order.
- Lore rulings: Grom is never shown in a camp; the novel's version (Taretha helps Thrall; Thrall kills Blackmoore).
- Ids: campaigns `cc_iy_alliance`, `cc_iy_horde`; missions `cc_iy_a1`..`a5`, `cc_iy_h1`..`h6`; hero units `unit-cc-<name>`.
- Maps follow the WoW zones' layout (landmarks below); sizes 64–96.
- Every hero unit has a Warcraft II `standin`; campaign art in `CampaignArt/` when Rose draws it.
- UI.lua is at Lua's 200-local limit: no new top-level locals there.

## Review Focus

1. A named hero dying ends the mission in defeat with a line saying who fell — not a silent loss or a soft-lock. → Task 1 test.
2. A story event fires once, even across a save and load mid-mission. → Task 1 test (save/load).
3. A rescue player's units join you when reached, and a third side (Deathwing) attacks both you and the Dragonmaw. → Task 1 test.
4. A mission whose objective is a place: reaching it with the wrong unit doesn't win. → Task 1 test.
5. Every mission is winnable and every map legal. → Tasks 2–3 tests (bot or scripted play), `mapgen_test.py` over all layouts.

---

### Task 1: The mission kit

**Files:**
- Modify: `CustomCampaigns.lua` (kit), `Mechanics.lua` (run mission `setup` at start; evaluate `events` each step; hero-loss defeat), `tools/mapgen.py` (`player: n race rescue` → OWNR 6; `team=<n>`), `CustomMaps/src/README.md`
- Test: `/home/claude/tests/kit_test.lua` (args `/tmp/alldata.lua /tmp/empty.lua`), `mapgen_test.py` (rescue owner and team round-trip)

**Interfaces:**
- Produces:
  - `ns.DefineUnit(kind, def)`: `def = {base = <Warcraft II unit kind>, name, hp, dmg, armor, pierce, speed, sight, range, spells, file = "campaign/<name>", standin = <sprite key>, hero = true}`; copies `ns.R.units[base]`, applies the fields, registers `ns.R.units[kind]` (CustomCampaigns.lua loads before Core.lua builds `ns.T`).
  - `DefineMission` def gains: `setup = fn(G)` (once at start, not on load), `heroes = {<kind>...}` (any of these dying is defeat, with "<Name> has fallen." shown), `events = {{when = fn(api, G) -> bool, run = fn(G, api)}}` (each fires once; fired ids saved in `G.fired`), `teams = {[player] = team}`.
  - `ns.Kit` helpers (all take `G`): `Kit.Near(G, kind, x, y, r) -> bool` (a live unit of yours of that kind within r tiles), `Kit.Alive(G, kind) -> bool`, `Kit.Count(G, player, kind) -> int`, `Kit.Rescued(G) -> int`, `Kit.Say(G, text)`, `Kit.Kill(G, kind)` (scripted death, no defeat), `Kit.Give(G, kind, player)`, `Kit.Spawn(G, kind, player, x, y) -> unit`, `Kit.Time(G) -> seconds since start`.
  - mapgen layout: `player: 2 orc rescue` and `team=2`.
- [ ] **Step 1: Failing tests** (`kit_test.lua`, on a small test mission over the proof map):
  - `DefineUnit("unit-cc-test-hero", {base = "unit-grunt", name = "Test Hero", hp = 300, standin = "orc/units/grunt", hero = true})` → `ns.T["unit-cc-test-hero"].hp == 300`, name, and it draws the grunt stand-in.
  - a victory `Kit.Near(G, "unit-cc-test-hero", 40, 40, 2)`: a footman at (40,40) doesn't win; the hero does.
  - the hero killed by an enemy → `G.over == "defeat"` and a message containing "Test Hero has fallen".
  - an event `when = Kit.Time(G) > 5` with `run = Kit.Say(G, "Hello")`: fires once in 30 s; after `SaveToSlot`/`LoadFromSlot` at 10 s it does not fire again.
  - a rescue player's grunt joins you when your unit walks next to it (`e.rescued`).
  - `teams = {[1] = 1, [2] = 2}` → `ns.Enemies(1, 2)` and `ns.Enemies(0, 2)` and `ns.Enemies(0, 1)`.
  - `Kit.Kill` of the hero during an event does not count as defeat.
  - `mapgen_test.py`: a layout with `player: 2 orc rescue team=2` round-trips owner 6 and team.
- [ ] **Step 2: Run** — Expected: FAIL (`DefineUnit` nil).
- [ ] **Step 3: Implement** the kit and the Mechanics hooks (setup after the map's units are placed; events checked with the triggers; `G.fired` and `G.level` saved like `G.triggers`).
- [ ] **Step 4: Run** — Expected: PASS; `run_campaign.sh` and `/tmp/runall.sh` green.
- [ ] **Step 5: Ledger.**

### Task 2: The Alliance — *Day of the Dragon*

**Files:**
- Create: `Campaigns/InternmentAlliance.lua` (toc after `CustomCampaigns.lua`), `CustomMaps/src/cc_iy_a1.txt` .. `cc_iy_a5.txt`
- Test: `/home/claude/tests/iy_alliance_test.lua`

**Interfaces:**
- Consumes: Task 1's kit.
- Heroes: `unit-cc-rhonin` (base mage, standin `human/units/mage`), `unit-cc-vereesa` (base `unit-female-hero`), `unit-cc-falstad` (base `unit-flying-angel`), `unit-cc-krasus` (base mage), `unit-cc-nekros` (base death knight, enemy), `unit-cc-alexstrasza` (base dragon, red), `unit-cc-deathwing` (base `unit-fire-breeze`).
- Maps (WoW landmarks to draw):
  - a1 The New Camps — Hillsbrad/southern Alterac, summer, 64: the Lordamere lake west, Alterac foothills north, open plain for the camp; orc stragglers (rescue player) to bring in; objective: a camp (barracks + 2 farms + walls) and 8 prisoners inside it.
  - a2 The Road to Khaz Modan — Wetlands, swamp, 96: Menethil Harbor in the south-west by the sea, the road east through marsh, Dun Modr's bridge in the north, the mountains toward Grim Batol east; Rhonin from the harbor to the east road's end; Dragonmaw dragon patrols; Rhonin must live.
  - a3 Allies of the Air — Wetlands' eastern highlands, swamp, 64: Vereesa and Falstad as rescue allies; Dragonmaw dragon-rider roosts to destroy.
  - a4 The Black Wing — around Grim Batol, wasteland, 96: the fortress in the mountains east, the road to Dun Algaz south-west; Deathwing a third side hostile to all; objective: the Dragonmaw's outer works before the column returns.
  - a5 The Battle of Grim Batol — Grim Batol, wasteland, 96: the gate, the halls, the Demon Soul (a neutral building standing for it) at the heart; destroy it → Alexstrasza joins, a scripted ending burns the Dragonmaw.
- [ ] **Step 1: Failing tests:** the campaign lists 5 missions in order under Lore Campaigns; each loads with its title and objectives; each map is legal (`mapgen_test.py`); a2: Rhonin's death is defeat; each mission is won by bot or scripted play inside 30 game minutes (a2: Rhonin ordered along the road with escorts; a5: the Demon Soul destroyed → victory, Alexstrasza on your side).
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement** the layouts, heroes, missions and briefings (2–4 short paragraphs each, in our words).
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Ledger.**

### Task 3: The Orcs — *Lord of the Clans*

**Files:**
- Create: `Campaigns/InternmentHorde.lua` (toc after the Alliance file), `CustomMaps/src/cc_iy_h1.txt` .. `cc_iy_h6.txt`
- Test: `/home/claude/tests/iy_horde_test.lua`

**Interfaces:**
- Consumes: Task 1's kit.
- Heroes: `unit-cc-thrall` (base grunt, stronger, standin grunt), `unit-cc-grom` (base `unit-beast-cry`), `unit-cc-doomhammer` (base grunt), `unit-cc-drekthar` (base death knight), `unit-cc-blackmoore` (base knight, enemy), `unit-cc-taretha` (base peasant, ally).
- Maps:
  - h1 Escape from Durnholde — Hillsbrad, summer, 64: Durnholde Keep on its hill east of Tarren Mill, walls and gate, the cave in the hills beyond; Thrall alone; guards patrol; Taretha's diversion (an event drawing guards away); reach the cave.
  - h2 The Warsong — Hillsbrad hills, summer, 64: a camp in the foothills; Blackmoore's arrival (event) sends Thrall out; reach Grom's Warsong camp in the hills (Grom joins).
  - h3 The Frostwolves — Alterac Mountains, winter, 96: snow passes from the south, Frostwolf village in the valley; reach it; the stranger's duel (Doomhammer, enemy until beaten below a third of his health, then a scripted reveal: he joins).
  - h4 The Lethargic — Hillsbrad plains, summer, 96: three camps (rescue players) guarded by Alliance garrisons; free all three by reaching them with Thrall.
  - h5 Hammerfall — Arathi Highlands, wasteland, 96: the camp in the north-east highlands, knights from Durnholde; take the camp; when it falls, an event kills Doomhammer (scripted) and gives Thrall his place.
  - h6 The Fall of Durnholde — Hillsbrad, summer, 96: the keep, the walls, Tarren Mill west; parley event (Taretha's execution, told in a line, not shown); destroy the keep's defences and kill Blackmoore.
- [ ] **Step 1: Failing tests:** 6 missions in order; titles and objectives; maps legal; h1/h2: Thrall's death is defeat; h3: Doomhammer becomes yours after the duel; h4: three camps freed → victory; h5: Doomhammer dies in the event without defeat; h6: Blackmoore's death → victory; each won by bot or scripted play inside 30 game minutes.
- [ ] **Step 2: Run** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Ledger.**

### Task 4: Sprite specs for Rose, and release

**Files:**
- Create: `CampaignArt/src/INTERNMENT_YEARS.md` (each hero and building to draw: what it is, frame size, facings and poses, matching the Warcraft II sheet it stands in for)
- Release: the kit, the two campaign files, the 11 layouts and `.pud`s, `CustomMaps.lua`, toc lines.

- [ ] **Step 1:** Write the spec from each stand-in's sheet entry in the converted data (`fw`, `fh`, `cols`, `count`).
- [ ] **Step 2:** Run every suite (`run_campaign.sh`, `/tmp/runall.sh`, Survivors UI, TD, codex) — Expected: green.
- [ ] **Step 3:** Self-review of the whole change (no subagents); ledger.
- [ ] **Step 4:** Release as the routine says; tell Rose where to find the missions and the sprite list.
