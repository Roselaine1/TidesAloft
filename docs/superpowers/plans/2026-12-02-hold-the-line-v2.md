# Hold the Line v2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn release 1 into a Bloons-style mode: four multi-lane maps, every
tower available, 24 towers with 4 paths × 5 tiers, wave traits, Start Wave.

**Architecture:**
- The sim (`TD/Sim.lua`) gains roads per map, flyer routes, an effect
  system that folds a tower's tiers and the auras around it into stats,
  summons, road objects, DoTs, traits and economy.
- Tower content is data in a new `TD/Towers.lua`.
- `build/ui_td.lua` gains map setup and a four-column upgrade panel.

**Tech Stack:** Lua 5.1, the WoW mock, `/home/claude/lua51 <test> /tmp/alldata.lua /tmp/empty.lua`.

**Spec:** `docs/superpowers/specs/2026-12-02-hold-the-line-v2-design.md`

## Global Constraints

- CLAUDE.md:
  - No auto-updaters or downloaded code.
  - Art stays out of the repo.
  - Fetch and rebase before every push.
  - Code commits release; docs commits carry `[skip release]`.
- Each tick ≤ 6 ms with 250 foes, 40 towers and their summons.
- Crosspath rule: one path may reach tier 5, a second tier 2, the others
  lock.
- Sell returns 75% (raised by Salvage, Scaffolding and Investment paths).
- 20 lives, 60 waves + endless, bosses every 10, Normal/Hard/Nightmare.
- Saved data: `TidesAloftDB.td.best[map][diff]`.
- `text_overlap.py` reports 0 problems on every TD screen state.

## Review Focus

1. **Selling a tower with live summons, mines, pools or auras.**
   Expected: all of them vanish, and buffs drop off the next tick.
2. **Auras stacking from two of the same tower.**
   Expected: the same aura kind from two towers doesn't stack (the
   strongest applies). Different kinds stack.
3. **Invisible foes, and towers whose detection comes only from an aura.**
   Expected: those towers target them while the aura source stands.
4. **A tower whose path is locked by the crosspath rule.**
   Expected: the upgrade is refused with "Locked", and the panel says
   why.
5. **Endless after wave 60.**
   Expected: waves keep coming, the best wave is recorded, and nothing
   errors past wave 100.

---

### Task 1: Maps, roads, flyers, Start Wave, removing picks

**Files:**
- Modify: `TD/Data.lua` (`TD.MAPS`)
- Modify: `TD/Sim.lua`
- Tests: `tests/td_sim_test.lua`, `tests/td_map_test.lua`

**Produces:**
- `TD.MAPS[id]`:
  - `{name, tiles, roads = {{{x,y},...},...}, hall = {x,y}, flyFrom = {{x,y},...}, desc}`
  - map ids: `long`, `fronts`, `cross`, `siege`; `TD.MAP_ORDER`
- `TD.NewRun(seed, diff, map)`
- `TD.StartWave(R)`, `R.auto`
- `TD.PathPos(R, road, d)`, `TD.NearestRoad(R, x, y)` (over all roads)
- `TD.CanPlace(R, x, y, line)`
- Foes carry `road`, or `fly = {x0, y0}` heading for the hall.

**Removed:** picks (`R.pending`, `TD.Choose`, `TD.BASIC`), the wave timer,
call-early gold.

**Tests:**
- Each map's roads end at its hall.
- Ground foes spread round-robin over roads.
- Flyers go straight to the hall.
- Waves only start on `StartWave` or when `R.auto` is on (after the last
  wave finished spawning).
- No placement on any road.
- Endless continues past 60 with the best wave recorded.

### Task 2: The effect system and the crosspath rule

**Files:**
- Create: `TD/Towers.lua` (the effect vocabulary, plus 3 towers to prove
  it: Archer, Cannon, Barracks)
- Modify: `TD/Sim.lua`
- Tests: `tests/td_effect_test.lua`, `tests/td_tower_test.lua`

**Produces:**

| Function | Purpose |
|---|---|
| `TD.TOWERS[id]` = `{name, icon, unit, cost, base = {...}, paths = {{name, tiers = {{name, cost, text, fx = {...}}×5}}×4}}` | A tower's data. |
| `TD.CanUpgrade(tw, p)` → `ok, why` | Is tier `tw.tiers[p] + 1` of path `p` allowed? |
| `TD.Upgrade(R, tw, p)` | Upgrade path `p`. |
| `TD.Stats(R, tw)` | Folds base + tiers + auras, cached per tick. |

**Effect kinds** (fields of `fx`):
- `dmg, dmgMul, rate, range, splash, pierce, shots, bounce, chain`
- `crit = {chance, mul}`, `every = {n, mul}` (every nth hit)
- `armorPierce, shred, vs = {armored, flying, boss, undead, living}`
- `knock, stun = {chance|every, t}, slow = {pct, t}, freeze`
- `burn/bleed/poison = {dps, t, spread}`
- `mark, execute`
- `detect, detectAura, air, ground, minRange`
- `mine/rune/charge/stake = {...}, patch`
- `summon = {kind, count, ...}`, `skeletons`, `patrol = {...}`, `polymorph`
- `aura = {kind, value, range}`
- `goldWave, interest = {pct, cap}, bountyAdd, bountyMul, sellRate, discount`
- `periodic = {every, do = ...}`, `lifeGain`, `lifeCost`

**Tests:** each kind does what it says on a hand-placed foe; auras don't
stack with themselves; the crosspath rule (5/2/0/0, locked reasons); sell
clears summons and road objects.

### Task 3: All 24 towers

**Files:**
- Modify: `TD/Towers.lua`
- Test: `tests/td_data_test.lua`

The 24 towers from the spec, each 4 paths × 5 tiers, built only from Task 2's
effect kinds.

**`td_data_test` checks:**
- 24 towers, each with 4 paths of 5 tiers
- every tier has a name, a cost, text and known effects
- costs rise along each path
- every trait has at least 4 counters across towers

### Task 4: Traits

**Files:**
- Modify: `TD/Data.lua` (`TD.Wave` adds traits)
- Modify: `TD/Sim.lua`
- Test: `tests/td_trait_test.lua`

The traits are fast, swarm, armored, healer, splitter, invisible, shielded
and regen, at the waves in the spec, earlier on Hard and Nightmare.

**Tests:**
- Each trait's effect.
- Invisible foes can't be targeted without detection.
- Splitters spawn two skeletons on the same road.

### Task 5: Screens

**Files:**
- Modify: `build/ui_td.lua`
- Test: `tests/td_ui_test.lua`, `tests/td_text_sweep_test.lua`

**Screens:**
- **Setup:** 4 map cards with drawn roads and best waves; difficulty row.
- **Field:** each map's roads in its tile set, flyer lines.
- **Build bar:** 3 rows of 8 small icons.
- **Upgrade panel:** 4 columns of path name, pips and next-tier button,
  with tooltips and locked text.
- **Top bar:** Start Wave [Space], Auto [A].
- **Results:** per map.

**Tests:** the UI flow; the sweep over every tower's panel at path states
(0/0/0/0, 5/2/0/0 for each path); `text_overlap.py` reports 0 problems.

### Task 6: Bot and balance

**Files:**
- Test: `tests/td_bot_test.lua`

**The bot:**
- Picks random towers and random path plans per seed.
- Places them near roads.
- Starts waves when ready.

**Assertions:**
- Normal is won on ≥ 60% of the 4 maps × 5 seeds.
- Nightmare is never won.
- No tower is in more than 40% of winning bots' best towers.
- Each tick ≤ 6 ms.

Tune the numbers until all pass.

### Task 7: Ship

- Update the README.
- Mirror, commit, push, confirm the release.
- Delete `tests/td_pick_test.lua`.
