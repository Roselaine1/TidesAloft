# Hold the Line — Release 1 (Core) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable tower defense mode: one map, waves 1–60 with bosses, 12 tower
lines with upgrades, picks every 5 waves, lives, gold, call-early, 2×, three
difficulties, results and best wave.

**Architecture:**
- A pure-Lua rules module `TD/` (namespace `ns.TD`) runs a fixed 0.05 s step
  sim with no WoW API calls.
- A new UI part `build/ui_td.lua` draws it with the same sprite and panel
  helpers as Survivors, exported through `ns.SURVUI`.

**Tech Stack:** Lua 5.1 (WoW), mock tests in `/home/claude/tests` run with
`/home/claude/lua51 <test> /tmp/alldata.lua /tmp/empty.lua`.

**Spec:** `docs/superpowers/specs/2026-12-02-hold-the-line-td-design.md`

## Global Constraints

- Nothing that runs on its own or downloads code. Art from the player's
  converted files stays out of the repo.
- Fetch and rebase before every push. Code commits trigger a release; docs
  commits carry `[skip release]`.
- Sim tick ≤ 6 ms with 200 foes, 30 towers and 100 missiles.
- Saved data: only `TidesAloftDB.td.best[diff]` (highest wave cleared).
- Starting state:
  - 100 gold, 20 lives
  - a leak costs 1 life (a boss costs 5)
  - first wave after 30 s
  - waves every 30 s (waves 1–10), then every 35 s
- Payouts:
  - call-early bonus: 1 gold per remaining second
  - kill bounty: 1 + floor(wave/5)
  - wave clear: 10 + 2 × wave
- Wave HP scale: base × 1.12^(wave−1). Difficulty HP multiplier: Normal 1,
  Hard 1.5, Nightmare 2.2.
- Text never overlaps or leaves its panel. `text_overlap.py` must pass on
  every TD screen state.

## Scope of this release

**In:**
- Map and path
- 12 lines:
  - basics: Archer, Axethrower, Watch Tower (L2 branch Guard / Cannon),
    Footman Barracks
  - plus Gnomish Inventor, Ballista, Catapult, Knight, Ogre, Mage, Death
    Knight, Gryphon Aviary
- Waves 1–60, flyers from wave 13, bosses every 10
- Picks with the anti-air guarantee
- Difficulty and best wave

**Later releases:**
- Release 2: slot machine, bench, items
- Release 3: the other 12 lines, top-level branches other than the Watch
  Tower's, traits, invisible units and detection, endless

## Review Focus

1. Selling a tower whose blockers are holding foes. Expected: the foes walk on
   and the footmen vanish.
2. Two waves on the field at once (call-early spam). Expected: bounty and
   clear gold are paid per wave, and the timer restarts.
3. Flyers and ground-only towers. Expected: a ground-only tower never targets
   or splashes a flyer. Blockers ignore flyers.
4. A pick shown while foes are walking. Expected: the sim is paused (no
   movement, no timer) until a card is chosen.
5. Leaks that take lives below 0. Expected: the run ends at 0 lives, `R.over`
   is "defeat", and nothing ticks after.

---

### Task 1: Rules data, path, waves and the run loop

**Files:**
- Create: `TidesAloft/TD/Data.lua`
- Create: `TidesAloft/TD/Sim.lua`
- Test: `tests/td_sim_test.lua`

**Interfaces — produces:**
- `TD.STEP = 0.05`
- `TD.PATH`: a list of `{x, y}` tile points.
- `TD.PADS`: a list of `{x, y}`, 30 entries.
- `TD.FOES[kind]`: `{unit, hp, speed, armor, flying}`.
- `TD.DIFF[1..3]`: `{name, hpMul}`.
- `TD.Wave(n, diff)` → `{kind, count, hp, speed, armor, flying, boss, gap}`
- `TD.NewRun(seed, diff, lines)` → `R` with fields:
  - `R.gold, R.lives, R.wave, R.timer, R.foes, R.towers, R.shots, R.fx`
  - `R.owned` (set of line ids), `R.pending` (pick cards or nil)
  - `R.over` (nil, "defeat" or "victory"), `R.speed`
- `TD.Tick(R, dt)`
- `TD.CallWave(R)`
- `TD.PathPos(d)` → `x, y, dirIndex`
- Callbacks: `TD.OnLeak, TD.OnWave, TD.OnKill, TD.OnBoss` (nil-safe).

**Steps:**

- [ ] **Step 1: Write `td_sim_test.lua`**, asserting:
  - A new Normal run has 100 gold, 20 lives and wave 0, and `R.timer` is 30.
  - After 30 s of ticks, wave 1 is spawning.
  - Foes advance along the path, and one reaching the end costs 1 life
    (a boss costs 5).
  - Killing a foe pays `1 + floor(wave/5)`.
  - Clearing wave n pays `10 + 2n`.
  - `CallWave` with 12 s left pays 12 gold and starts the next wave.
  - Lives at 0 → `R.over == "defeat"`, and further ticks change nothing.
  - Clearing wave 60 → `R.over == "victory"`.
  - `TD.Wave(13).flying == true`, `TD.Wave(10).boss`, `TD.Wave(50).flying`.
  - Nightmare wave HP is 2.2× Normal's.
- [ ] **Step 2: Run it.** Expected: FAIL (`TD` missing).
- [ ] **Step 3: Implement.**
  - Foes hold `d` (distance along the path), `hp`, `maxhp`, `speed`, `armor`,
    `slow` (multiplier with a timer) and `flying`.
  - Flyers use the same path. That's the spec's "same loop"; it's simple,
    and Release 3 can add shortcuts.
  - A wave spawns its count at `gap` second intervals.
  - Track `R.alive[waveN]` to pay the clear bonus once a wave's last foe is
    gone.
- [ ] **Step 4: Run it.** Expected: `ALL TD SIM CHECKS PASSED`.
- [ ] **Step 5: Commit** with the TOC entries (`TD\Data.lua`, `TD\Sim.lua`
  after `Survivors\Arsenal.lua`).

### Task 2: Towers

**Files:**
- Modify: `TD/Data.lua` (`TD.LINES`, `TD.LINE_ORDER`, `TD.BASIC`)
- Modify: `TD/Sim.lua`
- Test: `tests/td_tower_test.lua`

**Interfaces — produces:**
- `TD.LINES[id]` = `{name, icon, role, air, levels = {{cost, dmg, rate, range, unit, ...}}, branch = {a = ..., b = ...}}`
- `TD.Build(R, padIndex, lineId)` → `tower | nil, err`
- `TD.Upgrade(R, tower, branch)` → `ok, err`
- `TD.Sell(R, tower)` → refund. The refund is 75% of the tower's `spent`.
- `TD.CycleTarget(tower)`: First → Strongest → Fastest → Flying.
- `TD.TowerStats(tower)` → `{dmg, rate, range, air, ...}`

**Kinds of attack:**

| Kind | Used by |
|---|---|
| `shot` (single) | Archer, Axe, Guard, Inventor, Gryphon |
| `splash` | Cannon, Catapult (minimum range 2) |
| `pierce` (line) | Ballista |
| `melee` (cleave arc) | Knight, Ogre (stun on every 4th hit) |
| `slow` | Mage |
| `decay` (area damage over time) | Death Knight |
| `blockers` | Barracks: up to 2/3/4 footmen holding foes; respawn 8 s |

Armor reduces each hit, to a minimum of 1.

**Steps:**

- [ ] **Step 1: Write `td_tower_test.lua`**, asserting:
  - Build costs gold and fails on a used pad or when gold is short.
  - Upgrade raises stats and costs the next price. The Watch Tower's L2
    needs a branch "guard" or "cannon".
  - Sell refunds 75%.
  - A ground-only tower never hits a flyer.
  - Splash hits 3 bunched foes.
  - The ballista hits foes in a line.
  - The Mage slows a foe's speed.
  - Barracks footmen hold a ground foe in place. Selling them releases it
    (Review Focus 1). Flyers pass.
  - The ogre stuns on the 4th hit.
  - Targeting "Strongest" picks the highest HP.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: `ALL TD TOWER CHECKS PASSED`.
- [ ] **Step 5: Commit.**

### Task 3: Picks

**Files:**
- Modify: `TD/Sim.lua`
- Test: `tests/td_pick_test.lua`

**Interfaces — produces:**
- `R.pending` = a list of up to 3 line ids, set after waves 5, 10, …
- `TD.Choose(R, i)`
- `R.owned`

The sim does not step while `R.pending` is set.

**Steps:**

- [ ] **Step 1: Write `td_pick_test.lua`**, asserting:
  - A new run owns exactly 2 of `TD.BASIC`.
  - Clearing wave 5 sets 3 unowned cards.
  - While the cards are up, ticks move nothing (Review Focus 4).
  - Choosing adds the line.
  - Over 200 seeds, the offer after wave 10 holds an Air line whenever the
    player owns none.
  - With no unowned lines left, the cards are gold: 50 × wave / 5.
- [ ] **Steps 2–5:** fail, implement, pass, commit.

### Task 4: Bot, balance shape and speed

**Files:**
- Test: `tests/td_bot_test.lua` (bot lives in the test)

**Steps:**

- [ ] **Step 1: Write the bot.** Each second it:
  - takes pick 1 (preferring Air lines when it has none)
  - builds on free pads nearest the path start
  - upgrades the cheapest tower when gold allows

  Assertions:
  - On Normal it reaches wave 60 on at least 3 of 5 seeds.
  - On Nightmare it dies before wave 60 on all 5.
  - The worst tick with 200 foes and 30 towers is ≤ 6 ms.
- [ ] **Step 2: Run it.** Tune `TD/Data.lua` numbers until it passes. Record
  the final numbers in the commit.
- [ ] **Step 3: Commit.**

### Task 5: Screens

**Files:**
- Create: `build/ui_td.lua`
- Modify: `build/assemble_ui.py` (part after `ui_town.lua`)
- Modify: `build/ui_frames.lua` (main menu entry "Hold the ~!Line", key T,
  shown when `ns.TD` exists)
- Modify: `build/ui_input.lua` (route keys to `ns.TD.Key`, like `ns.SURV.Key`)
- Modify: `build/ui_survivors.lua`: export `NewPool, Use, Finish, SeqFrame,
  Hover, ShowTip, HideTip, TipTo(stage)` on `ns.SURVUI`. Behaviour unchanged.
- Test: `tests/td_ui_test.lua`; text sweep additions in
  `tests/td_text_sweep_test.lua`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  - `screens.tdSetup`, `screens.td`
  - `ns.TD.Start(diff)`, `ns.TD.Key(key, down)`, `ns.TD.Frame(dt)`
  - `ns.Debug.td()` → `{setup, screen, hud, panel, cards, ended, pads, tip}`

**Layout (640×480 stage):**
- **Top bar (0–28):** wave, timer, lives, gold, Call wave [Space], 2× [F].
- **Field (28–384):** grass tiles, the path drawn with road tiles, pads,
  towers, foes, missiles, range circle of the selected tower.
- **Bottom panel (384–480):**
  - *Empty pad selected:* build buttons for owned lines, with icon, price and
    hotkeys 1–9.
  - *Tower selected:* stats, targeting, Upgrade (or two branch buttons),
    Sell.
  - *Nothing selected:* the next wave's preview.
- **Cards overlay** for picks.
- **Results overlay:** wave, kills, best, Play Again, Menu.
- **Setup screen:** three difficulty buttons with each one's best wave,
  Start, Back.

**Steps:**

- [ ] **Step 1: Write `td_ui_test.lua`**, asserting:
  - The main menu shows "Hold the Line".
  - Setup → Start shows `screens.td`.
  - Clicking a pad then a build button builds (gold drops).
  - Clicking the tower shows Upgrade and Sell.
  - Space calls the wave.
  - F toggles `R.speed` 1 ↔ 2.
  - A pick shows 3 cards, and key 1 chooses.
  - Defeat shows results and saves `TidesAloftDB.td.best[diff]`.
  - Esc closes panels, then leaves to the menu.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: pass. Also run:
  - every Survivors test (unchanged behaviour)
  - the TD text sweep, then `text_overlap.py` → 0 problems
  - a render of each screen, checked by eye
- [ ] **Step 5: Commit.**

### Task 6: Ship

- [ ] Add a README section for "Hold the Line": how to play, the keys, and
  what's coming in Releases 2–3.
- [ ] Mirror to the repo. Commit, fetch, rebase, push. Confirm the release
  name.
