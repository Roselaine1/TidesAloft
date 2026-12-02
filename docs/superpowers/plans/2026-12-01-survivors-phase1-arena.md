# Survivors, Phase 1: the Arena — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable Survivors run inside Tides Aloft: pick the footman or grunt, steer with WASD through escalating Warcraft II waves for 15 minutes, collect experience, choose skills and passives at each level-up, and see a victory/defeat screen.

**Architecture:** A headless arena simulation (`Survivors/Sim.lua`, data in `Survivors/Data.lua`, skill behaviours in `Survivors/Skills.lua`) with free (non-tile) movement, a spatial grid and pooled entities, ticked at 20 Hz. A view module assembled into `UI.lua` (`build/ui_survivors.lua`) draws it in the existing window with pooled textures and the existing sprite/frame helpers, reads WASD, and adds a "Survivors" entry to the main menu. The strategy game is untouched and idle while the arena runs.

**Tech Stack:** WoW 1.x-era Lua 5.1 (WoW: Forever), the addon's existing sprite (`SetFrame`), animation (`ns.SeqFrame`) and sound modules; headless tests with `/home/claude/lua51` and `tests/wow_mock.lua`.

**Spec:** `docs/superpowers/specs/2026-12-01-survivors-design.md`
(This plan covers the spec's build-order step 1. Steps 2–5 — town, gear and
shop; talents and challenges; evolutions, bosses and art; flight-end save and
resume — get their own plans.)

**Paths:** addon source `/home/claude/TidesAloft` (mirrored into the repo
`/home/claude/tidesaloft` for commits), UI parts `/home/claude/build`
(`python3 -I assemble_ui.py` writes `TidesAloft/UI.lua`), tests
`/home/claude/tests`. Tests that need real art/maps read the player's
converted data from `/home/claude/userdata` (never committed).

## Global Constraints

- Lua 5.1: no `goto`; at most ~200 active locals per function — wrap each new file's body in `do ... end` blocks or `; (function() ... end)()` as the existing files do.
- Runs of about **15 minutes**; reaching **15:00** alive is a victory (bosses arrive in a later phase).
- Swarms of **200–400 enemies** at a smooth frame rate: simulation tick budget **≤ 2 ms for 300 enemies** on the test machine; no frames or textures created per enemy during play (pools only).
- **WASD or arrow keys** move the hero while the window has focus; attacks and skills fire automatically; **Esc** pauses; **1–3** (or a click) picks a level-up choice.
- **Up to 6 active skills and 6 passives** per run; each level-up offers **3 choices**.
- Characters, projectiles and sounds are Warcraft II's own (the player's converted art); **no Blizzard art is added to the repository**.
- The strategy game, campaigns and saves are untouched; the arena does no work unless it is running.
- The mode is unavailable (menu entry hidden) without converted data, like the campaigns.

## Review Focus

1. **The window is closed or the flight ends mid-run** → the run freezes (no ticking while hidden) and continues where it was when the window reopens; a `/reload` may lose it in this phase (resume-after-reload is phase 5). *Test in Task 6.*
2. **A level-up arrives while another level-up panel is open** (several levels from one big XP pickup) → choices queue; each is offered in turn, none skipped. *Test in Task 4.*
3. **Every skill and passive is maxed** → the level-up offer falls back to "gold" / "heal" choices instead of an empty panel. *Test in Task 4.*
4. **Enemies pile onto the hero from all sides** → they never overlap into one blob or push the hero through obstacles; the hero is never stuck in place. *Test in Task 2.*
5. **Very low frame rate / a long hitch** (alt-tab, loading screen) → the simulation catches up in capped steps (no tunnelling of projectiles, no burst of 100 spawns). *Test in Task 3.*

---

## File Structure

| File | Responsibility |
|---|---|
| `TidesAloft/Survivors/Data.lua` (create) | Content tables: heroes, skills, passives, enemies, wave table, XP curve. Pure data. |
| `TidesAloft/Survivors/Sim.lua` (create) | The arena simulation: run state, spawning, movement and separation, spatial grid, damage, pickups, XP and level-up offers, end of run. No frames. |
| `TidesAloft/Survivors/Skills.lua` (create) | Behaviour of each skill (when it fires, what it creates); registered into `ns.SURV.SKILLS`. |
| `build/ui_survivors.lua` (create) | Drawing the run in the window, HUD, level-up panel, end screen, hero pick, keyboard, main-menu entry. |
| `build/assemble_ui.py` (modify) | Add `ui_survivors.lua` to the parts list. |
| `build/ui_frames.lua` (modify) | Menu entry; hand the frame update to the arena while it runs. |
| `build/ui_input.lua` (modify) | Route keys to the arena while it runs. |
| `TidesAloft/Core.lua` (modify) | Export `ns.SeqFrame`. |
| `TidesAloft/Sound.lua` (modify) | Export `ns.PlaySfx(name)`. |
| `TidesAloft/TidesAloft.toc` (modify) | Load the three `Survivors\*.lua` files after `AIScripts.lua`, before `Sound.lua`. |
| `tests/surv_*_test.lua` (create) | Headless tests per task. |

## Shared interfaces (names every task uses)

- `ns.SURV` — module table. `ns.SURV.HEROES`, `.SKILLS`, `.PASSIVES`, `.ENEMIES`, `.WAVES`, `.XPNEED(level) -> number`.
- `ns.SURV.NewRun(heroKind: string, seed: number) -> R` — creates and returns the run; also stored as `ns.SURV.run`.
- `ns.SURV.Tick(R, dt: number)` — advances the run (fixed 0.05 s steps internally, at most 5 steps per call).
- Run `R` fields: `hero` (entity), `ents` (array of live enemies), `shots` (array), `pickups` (array), `t` (seconds), `level`, `xp`, `skills` (`{[id]=level}`), `passives` (`{[id]=level}`), `pending` (array of offers, each an array of 3 choices), `over` (`nil|"victory"|"defeat"`), `kills`, `gold`, `move` (`{x,y}` input vector).
- Entity: `x, y` (tiles, float), `vx, vy`, `hp, maxhp`, `kind`, `k` (data row), `dir` (0–7, WC2 facing), `animT`, `dead`, `deathT`.
- Choice: `{type = "skill"|"passive"|"gold"|"heal", id = string|nil, level = number}`.
- `ns.SURV.Choose(R, i: number)` — takes choice `i` (1–3) of `R.pending[1]`.

---

### Task 1: Data tables and run creation

**Files:**
- Create: `TidesAloft/Survivors/Data.lua`, `TidesAloft/Survivors/Sim.lua` (`NewRun` only)
- Modify: `TidesAloft/TidesAloft.toc`
- Test: `tests/surv_data_test.lua`

**Interfaces:**
- Produces: `ns.SURV.HEROES`, `.SKILLS`, `.PASSIVES`, `.ENEMIES`, `.WAVES`, `.XPNEED`, `ns.SURV.NewRun`.

Data the spec pins for phase 1:
- Heroes: `footman` (human, sprite `human/units/footman`, anim `animations-footman`, start skill `sword`), `grunt` (orc, `orc/units/grunt`, `animations-grunt`, start skill `axes`). Base hero HP 120, armor from the WC2 unit, speed = the unit's WC2 walk speed (Move animation, as `Core.lua` `Speed`).
- Skills (max level 8): `sword` (melee arc in front), `axes` (thrown axe, bounces once), `arrows` (nearest enemy), `fireball` (explodes, splash), `deathcoil` (homing, pierces), `whirlwind` (moving storm that hurts what it passes).
- Passives (max level 5): `armor`, `damage`, `haste` (move speed), `frenzy` (attack speed / cooldown), `magnet` (pickup radius), `regen`.
- Enemies (the hero's opposite side plus undead): human hero fights `peon`, `grunt`, `axethrower`, `ogre`, `skeleton`; orc hero fights `peasant`, `footman`, `archer`, `knight`, `skeleton`. Stats from the WC2 units, scaled by the wave's `hpMul`.
- XP curve: `XPNEED(L) = 5 + 10 * (L - 1)` for L < 20, then `+13` per level.
- Waves: one row per minute 0–14: `{minute, kinds = {...}, perSecond, hpMul}`, rising from 1/s at minute 0 to about 12/s at minute 14 (exact numbers: builder's call, tuned in Task 7).

- [ ] **Step 1: Write the failing test** `tests/surv_data_test.lua`

```lua
-- loads Rules, Tiles, Core, Mechanics, Survivors/*.lua with a fresh ns (as other tests do)
check(ns.SURV.XPNEED(1) == 5 and ns.SURV.XPNEED(2) == 15 and ns.SURV.XPNEED(19) == 185 and ns.SURV.XPNEED(20) == 198, "xp curve")
check(ns.SURV.HEROES.footman.skill == "sword" and ns.SURV.HEROES.grunt.skill == "axes", "starting skills")
for _, id in ipairs({"sword","axes","arrows","fireball","deathcoil","whirlwind"}) do check(ns.SURV.SKILLS[id] and ns.SURV.SKILLS[id].max == 8, id) end
for _, id in ipairs({"armor","damage","haste","frenzy","magnet","regen"}) do check(ns.SURV.PASSIVES[id].max == 5, id) end
check(#ns.SURV.WAVES == 15, "a wave row per minute")
local R = ns.SURV.NewRun("footman", 1)
check(R.hero.hp == 120 and R.skills.sword == 1 and R.level == 1 and R.t == 0 and not R.over, "new run")
check(R.hero.x > 10 and R.hero.y > 10, "hero starts in the middle of the arena")
```

- [ ] **Step 2: Run it** — `cd /home/claude/tests && /home/claude/lua51 surv_data_test.lua` → FAIL (`ns.SURV` is nil).
- [ ] **Step 3: Write `Data.lua`; `NewRun(heroKind, seed)` in `Sim.lua`** — arena 96×96 tiles, open ground; hero at the centre; `math.randomseed(seed)`; add the three files to the `.toc` after `AIScripts.lua`.
- [ ] **Step 4: Run it** → `ALL SURVIVORS DATA CHECKS PASSED`.
- [ ] **Step 5: Commit** — `feat(survivors): data tables and run creation`.

### Task 2: Movement, spawning and crowding

**Files:**
- Modify: `TidesAloft/Survivors/Sim.lua`
- Test: `tests/surv_move_test.lua`

**Interfaces:**
- Consumes: Task 1.
- Produces: `ns.SURV.Tick(R, dt)`; `ns.SURV.Spawn(R, kind, x, y) -> entity`; `ns.SURV.Near(R, x, y, radius) -> array of entities` (spatial grid query, cell size 2 tiles).

Approach: hero velocity = `R.move` normalised × speed; enemies steer straight at the hero and push apart from neighbours found via the grid (separation radius 0.45 tiles); the arena edge clamps everything. Spawning follows `WAVES[minute]`, on a ring just outside the visible area (radius 14 tiles from the hero), with a cap of **400** live enemies.

- [ ] **Step 1: Write the failing test** `tests/surv_move_test.lua`

```lua
local R = ns.SURV.NewRun("footman", 1)
local x0 = R.hero.x
R.move = {x = 1, y = 0}; for _ = 1, 20 do ns.SURV.Tick(R, 0.05) end
check(R.hero.x - x0 > 1.5 and R.hero.x - x0 < 2.3, "walks about 1.9 tiles a second")
R.move = {x = 0, y = 0}
for i = 1, 60 do ns.SURV.Spawn(R, "grunt", R.hero.x + 6 + (i % 3) * 0.01, R.hero.y) end
for _ = 1, 200 do ns.SURV.Tick(R, 0.05) end
local close = 0
for i = 1, #R.ents do for j = i + 1, #R.ents do
  local a, b = R.ents[i], R.ents[j]
  if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 0.3 ^ 2 then close = close + 1 end end end
check(close < #R.ents * 0.1, "a crowd spreads out instead of stacking (" .. close .. " overlapping pairs)")
R.move = {x = -1, y = 0}; local hx = R.hero.x
for _ = 1, 20 do ns.SURV.Tick(R, 0.05) end
check(R.hero.x < hx - 1, "the hero can still walk away from a crowd")
local R2 = ns.SURV.NewRun("footman", 2); for _ = 1, 1200 do ns.SURV.Tick(R2, 0.05) end
check(#R2.ents > 20 and #R2.ents <= 400, "a minute of waves spawns enemies, never more than 400")
```

- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `Tick`, `Spawn`, `Near`, wave spawning in `Sim.lua`.
- [ ] **Step 4: Run it** → PASS.
- [ ] **Step 5: Commit** — `feat(survivors): movement, crowding and waves`.

### Task 3: Combat, skills, pickups, and the hitch guard

**Files:**
- Create: `TidesAloft/Survivors/Skills.lua`
- Modify: `TidesAloft/Survivors/Sim.lua`
- Test: `tests/surv_combat_test.lua`, `tests/surv_perf_test.lua`

**Interfaces:**
- Consumes: Tasks 1–2.
- Produces: `ns.SURV.SKILLS[id].fire(R, level)` (called when the skill's cooldown elapses); `ns.SURV.Shot(R, {x, y, vx, vy, dmg, radius, pierce, life, missile})` (`missile` names the WC2 missile to draw, e.g. `"missile-fireball"`); `ns.SURV.Hurt(R, ent, dmg)`; enemies touching the hero deal their WC2 damage minus armor once per 0.8 s; dead enemies drop an XP pickup (`value` 1 / 3 / 10 by enemy tier) and play their WC2 death animation (`deathT`, removed after it).

- [ ] **Step 1: Write the failing tests**

`tests/surv_combat_test.lua`:
```lua
local R = ns.SURV.NewRun("footman", 1)
local g = ns.SURV.Spawn(R, "grunt", R.hero.x + 1, R.hero.y)
for _ = 1, 40 do ns.SURV.Tick(R, 0.05) end
check(g.dead or g.hp < g.maxhp, "the sword swings on its own and hits a grunt in front")
R.skills.fireball = 1
local far = ns.SURV.Spawn(R, "grunt", R.hero.x + 6, R.hero.y + 2)
for _ = 1, 80 do ns.SURV.Tick(R, 0.05) end
check(far.hp < far.maxhp or far.dead, "the fireball finds a distant enemy")
check(#R.pickups > 0, "a dead enemy drops experience")
local hp = R.hero.hp
for i = 1, 6 do ns.SURV.Spawn(R, "grunt", R.hero.x + 0.4, R.hero.y + 0.4) end
for _ = 1, 40 do ns.SURV.Tick(R, 0.05) end
check(R.hero.hp < hp, "grunts in contact hurt the hero")
-- a long hitch is caught up in capped steps
local before, t1 = #R.ents, R.t
ns.SURV.Tick(R, 3.0)
check(R.t - t1 <= 0.25 + 1e-6 and #R.ents - before < 30, "a 3 s hitch advances at most 0.25 s of game time")
```

`tests/surv_perf_test.lua`:
```lua
local R = ns.SURV.NewRun("footman", 3)
for k, _ in pairs(ns.SURV.SKILLS) do R.skills[k] = 8 end   -- everything firing
for i = 1, 300 do local a = i * 0.7; ns.SURV.Spawn(R, "grunt", R.hero.x + math.cos(a) * 12, R.hero.y + math.sin(a) * 12) end
local t0 = os.clock(); for _ = 1, 200 do ns.SURV.Tick(R, 0.05) end
local ms = (os.clock() - t0) * 1000 / 200
print(("%.2f ms per tick with %d enemies"):format(ms, #R.ents))
check(ms <= 2.0, "300 enemies fit the tick budget")
```

- [ ] **Step 2: Run them** → FAIL.
- [ ] **Step 3: Implement** the six skills in `Skills.lua` (cooldowns, damage and area grow with level; numbers are the builder's call, in WC2 terms — e.g. fireball 40 damage, splash 1.5 tiles, 2.5 s at level 1) and contact damage, shots, pickups (magnet radius 1.5 tiles + passive), death animation timing, and the capped catch-up in `Sim.lua` (at most 5 fixed steps per `Tick` call).
- [ ] **Step 4: Run them** → both PASS.
- [ ] **Step 5: Commit** — `feat(survivors): skills, combat and pickups`.

### Task 4: Experience, level-ups and the end of a run

**Files:**
- Modify: `TidesAloft/Survivors/Sim.lua`
- Test: `tests/surv_level_test.lua`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces: `ns.SURV.GainXP(R, n: number)`; `ns.SURV.Choose(R, i)`; `R.pending` (queue of offers); `R.over`; `R.paused` (true while an offer is waiting — the simulation does not advance).

Rules: each level-up pushes one offer of 3 distinct choices drawn from new skills (if fewer than 6 owned), upgrades of owned skills below max, new or upgraded passives (fewer than 6 owned, below max). If fewer than 3 such choices remain, fill with `{type="gold", level=25}` and `{type="heal", level=30}`. Hero HP ≤ 0 → `over = "defeat"`; `t ≥ 900` → `over = "victory"`.

- [ ] **Step 1: Write the failing test** `tests/surv_level_test.lua`

```lua
local R = ns.SURV.NewRun("footman", 1)
ns.SURV.GainXP(R, 5)
check(R.level == 2 and #R.pending == 1 and #R.pending[1] == 3 and R.paused, "level 2 offers three choices and pauses")
local c = R.pending[1]; local seen = {}
for _, ch in ipairs(c) do local key = ch.type .. (ch.id or ""); check(not seen[key], "choices are distinct"); seen[key] = true end
ns.SURV.GainXP(R, 15 + 25)   -- two more levels while the first offer is open
check(#R.pending == 3, "offers queue up")
ns.SURV.Choose(R, 1); ns.SURV.Choose(R, 1); ns.SURV.Choose(R, 1)
check(#R.pending == 0 and not R.paused, "each queued offer was taken in turn")
-- everything maxed: fallback choices
for k, s in pairs(ns.SURV.SKILLS) do R.skills[k] = s.max end
for k, p in pairs(ns.SURV.PASSIVES) do R.passives[k] = p.max end
ns.SURV.GainXP(R, 1000)
local types = {}; for _, ch in ipairs(R.pending[1]) do types[ch.type] = true end
check(types.gold and types.heal and not types.skill, "maxed builds fall back to gold and healing")
local R2 = ns.SURV.NewRun("grunt", 1); R2.hero.hp = 0; ns.SURV.Tick(R2, 0.05)
check(R2.over == "defeat", "dying ends the run")
local R3 = ns.SURV.NewRun("grunt", 1); R3.t = 899.99; R3.hero.hp = 1e9; ns.SURV.Tick(R3, 0.05)
check(R3.over == "victory", "surviving 15 minutes wins")
```

- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `GainXP(R, n)`, offers, `Choose`, passive effects (armor +1, damage +10 %, haste +10 %, frenzy −8 % cooldowns, magnet +0.75 tiles, regen +0.3 HP/s per level), and the end conditions.
- [ ] **Step 4: Run it** → PASS.
- [ ] **Step 5: Commit** — `feat(survivors): experience, level-ups and run end`.

### Task 5: Drawing the arena

**Files:**
- Create: `build/ui_survivors.lua`
- Modify: `build/assemble_ui.py`, `TidesAloft/Core.lua` (export `ns.SeqFrame`), `build/ui_frames.lua` (frame update hand-off)
- Test: `tests/surv_view_test.lua`

**Interfaces:**
- Consumes: Tasks 1–4; UI locals `main`, `view`, `Sprite`, `SetFrame`, `DrawMissileSprite`, the texture pools in `ui_head.lua`; `ns.R.anims`.
- Produces: `ns.SURV.Show(R)` (start drawing a run in the window), `ns.SURV.Hide()`, `ns.SURV.Active() -> boolean`, `ns.SURV.Frame(elapsed)` (called from `OnFrameUpdateBody` before the strategy game; returns true when it handled the frame).

Drawing: ground from the summer tileset's grass tiles (a fixed pattern, drawn as the strategy view does, with the camera centred on the hero); enemies and hero with their WC2 sprites, facing and walk/attack/death frames (`ns.SeqFrame` on their anims, mirrored for west-facing as `ui_head.lua` does); shots with `DrawMissileSprite`; pickups drawn from the original `Media/Survivors/pickups.tga` (128×32, four 32-px cells: gold pile, small blue / medium green / large purple experience orb for values 1 / 3 / 10+), bobbing gently; generated by `tools/gen_pickups.py`; HUD on the monitor: HP bar under the hero, XP bar across the top, timer and level top-centre, owned skill and passive icons top-left (WC2 icons via the existing icon helper). Only on-screen entities get a texture; textures come from and return to a pool.

**Look (approved preview, 2026-12-01):** every screen is dressed in Warcraft II's own UI art from the player's converted files, never flat colour boxes:
- panels tile `ui_ui_human_panel_1` (orc hero: `ui_ui_orc_panel_1`), alternately mirrored so no seam shows, with the white/grey bevel and black outline of the strategy UI; important panels add a thin gold inner border;
- icons come from the tileset icon sheet in `IconSlot` frames (`ui_game.lua`), with a rarity-coloured border (magic blue, rare yellow, epic purple, legendary orange);
- buttons use `ui_ui_<race>_widgets_button_*` art; all text uses the WC2 bitmap fonts (`NewText`, `large` for titles, `game` for body, `~` for yellow highlights);
- the top bar is a stone strip with the XP bar, level, timer (large font) and gold (the `ui_ui_gold_wood_oil_mana` coin); the bottom-left stone strip shows skill icons with their level and passive icons; kills sit beside it.

- [ ] **Step 1: Write the failing test** `tests/surv_view_test.lua` (mock UI with the player's converted art, like `shots_real.lua`)

```lua
local R = ns.SURV.NewRun("footman", 1)
for i = 1, 50 do ns.SURV.Spawn(R, "grunt", R.hero.x + 4 + i % 5, R.hero.y + 3 + i % 7) end
for i = 1, 300 do ns.SURV.Spawn(R, "grunt", R.hero.x + 40, R.hero.y + 40) end   -- far off-screen
ns.SURV.Show(R)
for _ = 1, 30 do mock.advance(1 / 30) end
local shown = ns.SURV.DrawnCount()
check(shown >= 50 and shown < 120, "on-screen enemies are drawn, off-screen ones are not (" .. shown .. ")")
local made = mock.texturesCreated(); for _ = 1, 60 do mock.advance(1 / 30) end
check(mock.texturesCreated() == made, "no new textures once the pools are warm")
check(D.world():IsShown() == false and ns.SURV.Active(), "the strategy view is hidden while the arena runs")
mock.dump("/tmp/surv_view.json")   -- rendered with render_ui.py for a visual check
```

- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `ui_survivors.lua` (inside one `; (function() ... end)()` block), add it to `assemble_ui.py`, export `ns.SeqFrame` from `Core.lua`, and call `if ns.SURV.Active() and ns.SURV.Frame(elapsed) then return end` at the top of `OnFrameUpdateBody`. Add `mock.texturesCreated()` to `wow_mock.lua` if missing.
- [ ] **Step 4: Run it** → PASS; render `/tmp/surv_view.json` with `tests/render_ui.py` and look at it.
- [ ] **Step 5: Commit** — `feat(survivors): draw the arena`.

### Task 6: Playing it — menu, keys, level-up panel, end screen

**Files:**
- Modify: `build/ui_survivors.lua`, `build/ui_frames.lua` (main-menu entry), `build/ui_input.lua` (keys), `TidesAloft/Sound.lua` (`ns.PlaySfx`)
- Test: `tests/surv_play_test.lua`

**Interfaces:**
- Consumes: Tasks 1–5.
- Produces: main-menu entry `"~!Survivors"` (hotkey S, shown when converted data exists); hero-pick screen (footman / grunt, with portrait, name and starting skill); level-up panel as in the approved preview — a gold-trimmed orc/human stone panel titled "Level Up!", 3 stone cards each with a framed icon (rarity border), name in the large font coloured by rarity, "NEW" or "Lv 3 > 4", 8 level pips, a short effect with yellow highlights and its key [1]–[3], keys 1–3 or click; Esc pause menu (Resume / Abandon Run); end screen (Victory/Defeat, time survived, level, kills, gold — gold is shown but kept only from phase 2) with "Play Again" and "Main Menu"; `ns.PlaySfx(name)` for hits, deaths, level-ups (WC2 sounds).

- [ ] **Step 1: Write the failing test** `tests/surv_play_test.lua`

```lua
ns.ShowMenu()
check(D.menuItem("Survivors"):IsShown(), "Survivors is on the main menu")
D.click(D.menuItem("Survivors")); D.click(D.surv().pick.footman); D.click(D.surv().pick.go)
local R = ns.SURV.run
check(R and R.hero.kind == "footman" and ns.SURV.Active(), "a run starts as the footman")
D.keydown("D"); for _ = 1, 20 do mock.advance(0.05) end; D.keyup("D")
check(R.hero.x > 48.5, "D walks east")
ns.SURV.GainXP(R, 5); mock.advance(0.05)
check(D.surv().levelup:IsShown(), "the level-up panel opens")
D.keydown("2"); mock.advance(0.05)
check(not D.surv().levelup:IsShown() and not R.paused, "pressing 2 picks the second card")
local t = R.t; D.main():Hide(); for _ = 1, 40 do mock.advance(0.05) end
check(R.t == t, "a closed window freezes the run")
D.main():Show(); for _ = 1, 10 do mock.advance(0.05) end
check(R.t > t, "and it carries on when the window opens again")
D.keydown("ESCAPE"); mock.advance(0.05)
check(D.surv().pause:IsShown() and R.paused, "Esc pauses")
D.click(D.surv().pause.abandon)
check(D.surv().ended:IsShown() and R.over == "defeat", "abandoning ends the run as a defeat")
```

- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** the screens, the test hooks the test uses (`ns.Debug.menuItem(label)`, `ns.Debug.surv()` returning the screens' frames, `ns.Debug.click(button)`; add any that `ui_frames.lua`'s `ns.Debug` lacks), and key routing (in `OnKeyDown`/`OnKeyUp`: when `ns.SURV.Active()`, W/A/S/D and the arrows set `R.move`, Esc toggles pause, 1–3 choose), the menu entry in `BuildMainMenu`'s list after "Custom Game", and `ns.PlaySfx` (a thin export of `Sound.lua`'s local `Play`).
- [ ] **Step 4: Run it** → PASS.
- [ ] **Step 5: Commit** — `feat(survivors): menu, controls, level-ups and end screen`.

### Task 7: A full run, tuning, and release

**Files:**
- Modify: `TidesAloft/Survivors/Data.lua` (wave numbers), `TidesAloft/README.md`, `TidesAloft/TidesAloft.toc` (version 1.1.0)
- Test: `tests/surv_run_test.lua`; the existing suite

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Write the test** `tests/surv_run_test.lua` — a scripted player (circles the arena, takes the first offered skill each level) plays a full run for each hero; records time survived, level reached, peak enemies, and worst tick time.

```lua
for _, hero in ipairs({"footman", "grunt"}) do
  local R = ns.SURV.NewRun(hero, 7)
  local worst, peak = 0, 0
  while not R.over do
    local a = R.t * 0.4; R.move = {x = math.cos(a), y = math.sin(a)}
    if R.pending[1] then ns.SURV.Choose(R, 1) end
    local t0 = os.clock(); ns.SURV.Tick(R, 0.05); worst = math.max(worst, os.clock() - t0)
    peak = math.max(peak, #R.ents)
  end
  print(hero, R.over, ("%.0f s, level %d, peak %d enemies, worst tick %.1f ms"):format(R.t, R.level, peak, worst * 1000))
  check(R.t > 300, hero .. ": a simple circling player survives past 5 minutes")
  check(peak >= 200, hero .. ": late waves reach a real swarm")
  check(worst * 1000 <= 6, hero .. ": no tick over 6 ms")
end
```

- [ ] **Step 2: Run it**, tune the wave table and skill numbers until it passes and a scripted run isn't trivially won (the simple player should usually lose between 6 and 14 minutes).
- [ ] **Step 3: Run the whole existing suite** (engine and UI tests as in earlier releases) → all pass; the strategy game is unaffected.
- [ ] **Step 4: Document** the mode in the README (how to start it, controls), bump the version to **1.1.0**, package the zip (code only).
- [ ] **Step 5: Commit and push** — `feat(survivors): phase 1 — the arena`.
