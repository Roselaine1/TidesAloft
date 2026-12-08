# Survivors Build Themes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every Survivors skill a school and a form, reward holding a school (set bonuses, school passives, weighted offers), and add gear that changes how one skill works, so runs grow different builds.

**Architecture:** Two new files hold the new systems: `Survivors/Themes.lua` (schools, counts, set bonuses, school passives, offer weights, the damage hook) and `Survivors/Powers.lua` (skill powers: rolling them on items and the per-skill changes). Existing files get small hooks: `S.Hurt` calls `S.ThemeHurt`, the kill and tick paths call `S.ThemeKill`/`S.ThemeTick`, `MakeOffer` draws by `S.OfferWeight`, items roll school stats and a power, and each skill's `fire` asks `S.PowerOn(R, id)`. UI.lua shows the school on cards, one theme note line, power lines in tooltips, and school badges on the HUD.

**Tech Stack:** Lua 5.1 (WoW: Forever addon), tests run with `/home/claude/lua51` against the mock in `/home/claude/tests`.

**Spec:** `docs/superpowers/specs/2026-12-07-survivors-build-themes-design.md`

## Global Constraints

- Lua 5.1, WoW: Forever client; no new libraries. Survivors files only, plus the cards, tooltips and HUD in UI.lua.
- Saves: old items without the new stats or powers keep working; new fields are optional.
- Secret heroes: their skills (`s01`–`s20`) get a school tag in plain data by their neutral ids only; no text that hints at them. `surv_codex_test.lua` must stay green.
- Text must fit the existing cards and tooltips (fit checks in the UI task; `surv_text_sweep_test.lua` runs clean).
- No nerfs to the playtester's favourites (Axes, Hammer, Fireball, Bolt, Holy Light, Polymorph; Sharpened Steel, Thick Hide, Haste, Regeneration, Keen Eye) except where the balance guard (Task 9) demands it.
- New files are listed in `TidesAloft.toc` after `Survivors\Events.lua` (Themes) and after `Survivors\Arsenal.lua` (Powers), and in the file lists of `surv_common.lua` and the UI tests' loaders.
- Release routine as in the repo's CLAUDE.md: fetch, rebase, push; never force-push; don't edit `## Version`.

## Review Focus

1. **Old saves:** items saved before this change (no `pw`, no school affixes) load, show and sum stats without errors. Test in Task 5.
2. **Evolutions and powers:** a skill power keeps working after its skill evolves (evolutions fire through the base skill). Test in Task 6.
3. **Banish and max level under weighting:** banished or maxed skills never appear in offers, however heavy their school's weight. Test in Task 4.
4. **A power for a skill you don't hold:** it does nothing, is shown greyed in the tooltip, and nothing errors. Test in Task 6.
5. **Two notes on one card:** a card that both completes a set and is powered by gear fits its box (the note line joins them or shows the more useful one). Test in Task 8.

---

### Task 1: Schools, forms and counting

**Files:**
- Create: `Survivors/Themes.lua`
- Modify: `TidesAloft.toc` (after `Survivors\Events.lua`), `/home/claude/tests/surv_common.lua` file list, the UI tests' loader lists that load `Survivors/Events.lua`
- Test: `/home/claude/tests/surv_themes_test.lua`

**Interfaces:**
- Produces:
  - `S.SCHOOLS = {steel=…, fire=…, frost=…, storm=…, arcane=…, shadow=…, holy=…}`, each `{name = "Fire", color = {r,g,b}, passive = "<passive id>"}`; `S.SCHOOL_ORDER` (that order).
  - `S.SkillSchool(id) -> schoolKey|nil`, `S.SkillForm(id) -> "missile"|"area"|"melee"|"aura"|"summon"|"control"|nil`. Evolutions answer with their base skill's school and form.
  - `S.ThemeCount(R, school) -> integer` (held skills of that school; for frost/shadow/holy also +1 when the school passive is at rank ≥1 and +1 more at rank ≥3, per the spec), `S.ThemeTier(R, school) -> 0|1|2` (count ≥2 → 1, ≥3 → 2).
- Tags (spec table): steel = sword, axes, arrows, bolt, cleave, lance, club; fire = fireball, breath, flameshield, sappers; frost = blizzard; storm = lightning, hammer, whirlwind; arcane = runes, slow, polymorph; shadow = deathcoil; holy = holylight. Forms: missile = axes, arrows, bolt, fireball, deathcoil, hammer, lightning; area = blizzard, runes, breath, whirlwind, slow; melee = sword, cleave, lance, club; aura = flameshield, holylight; summon = sappers; control = polymorph.
- `s01`–`s20`: tag each with the school its own `desc`/kit already implies (implementer's call, by id only, in Themes.lua; no comments naming anyone).

- [ ] **Step 1: Write the failing test** `surv_themes_test.lua`:
  - every id in `S.SKILL_ORDER`, every signature skill and every `s01`–`s20` has `S.SkillSchool(id)` in `S.SCHOOLS`;
  - every evolution `ev.to` has the same school as `ev.from`;
  - `S.SkillSchool("axes") == "steel"`, `S.SkillForm("blizzard") == "area"`;
  - a run holding fireball + breath: `S.ThemeCount(R, "fire") == 2`, `S.ThemeTier(R, "fire") == 1`; + flameshield → tier 2;
  - holding blizzard only: frost count 1; with the frost passive at rank 1 → 2; at rank 3 → 3.
- [ ] **Step 2: Run, expect FAIL** — `cd /home/claude/tests && /home/claude/lua51 surv_themes_test.lua` → error "attempt to call field 'SkillSchool'".
- [ ] **Step 3: Implement** the tables and three functions in `Survivors/Themes.lua`; add the file to the toc and loaders. (The frost/shadow/holy passive ids are created in Task 2; until then `ThemeCount` reads `R.passives[S.SCHOOLS[k].passive]` and treats nil as 0.)
- [ ] **Step 4: Run, expect PASS**, then `/home/claude/lua51 surv_codex_test.lua` → `ALL CODEX CHECKS PASSED`.
- [ ] **Step 5: Commit** — `git add Survivors/Themes.lua TidesAloft.toc` + tests; message "Survivors: schools and forms for every skill".

### Task 2: School passives and the damage hook

**Files:**
- Modify: `Survivors/Themes.lua`, `Survivors/Data.lua` (`S.PASSIVES`, `S.PASSIVE_ORDER`), `Survivors/Sim.lua` (`S.Hurt`, after the crit roll and before `S.SpecHurt`), `Survivors/Stats.lua` (area size from Rune of Reach for area skills is read where `R.areaMul` is used: add `S.FormArea(R, id) -> number`)
- Test: `/home/claude/tests/surv_themes_test.lua` (extend)

**Interfaces:**
- Consumes: `S.SkillSchool`, `S.SkillForm`, `S.ThemeTier` (Task 1).
- Produces:
  - Passives (ids, all `max = 5`, `per = 0.10`): `weaponry` (Steel), `pyromancy` (Fire), `frostcraft` (Frost), `stormcalling` (Storm), `arcana` (Arcane), `necromancy` (Shadow), `devotion` (Holy). Names and one-line descs: implementer's, ≤ 34 characters, e.g. "+10% Fire skill damage". Rank-3 twist one line each (spec §3; implementer picks, e.g. Pyromancy burns +1 s).
  - `S.SchoolDamage(R, school) -> multiplier` = `1 + 0.10 * rank(school passive) + R.schoolDmg[school]` (gear, Task 5) `+ set bonus parts` (Task 3).
  - `S.ThemeHurt(R, e, dmg, src) -> dmg`: for `src` of form `"sk:<id>"`, multiply by `S.SchoolDamage(R, S.SkillSchool(id))`; Piercing Shots adds `+0.10 * rank` for `missile` form.
  - `S.FormArea(R, id) -> number`: `R.areaMul * (1 + 0.08 * rank(magnet))` for `area` form, else `R.areaMul`.
- [ ] **Step 1: Failing tests:** the seven passive ids exist in `S.PASSIVES` and `S.PASSIVE_ORDER`; with `pyromancy = 3`, a fireball hit via `S.Hurt(R, e, 100, "sk:fireball")` takes `130` (crit off: `R.crit = 0`); a `"sk:axes"` hit with `pierce = 2` takes `120`; `S.FormArea(R, "blizzard")` with `magnet = 5` is `R.areaMul * 1.4`, and for `"axes"` it is `R.areaMul`.
- [ ] **Step 2: Run, expect FAIL** (missing passives).
- [ ] **Step 3: Implement**; replace `(R.areaMul or 1)` with `S.FormArea(R, "<id>")` in the area skills (blizzard, runes, breath, whirlwind, slow) in `Skills.lua`/`Arsenal.lua`.
- [ ] **Step 4: Run** `surv_themes_test.lua`, then `bash /tmp/runall.sh` → only the known failures (`surv_run_test`, `save_slots_test`, timing-noisy `surv_ladder_test`/`surv_perf_test`).
- [ ] **Step 5: Commit** "Survivors: school passives; Piercing Shots and Rune of Reach join the themes".

### Task 3: Set bonuses

**Files:**
- Modify: `Survivors/Themes.lua`, `Survivors/Sim.lua` (call `S.ThemeTick(R, dt)` beside `S.ArsenalTick`; call `S.ThemeKill(R, e)` beside `S.ArsenalKill`)
- Test: `/home/claude/tests/surv_sets_test.lua`

**Interfaces:**
- Consumes: `S.ThemeTier`, `S.ThemeHurt` (Tasks 1–2).
- Produces: `S.ThemeTick(R, dt)`, `S.ThemeKill(R, e)`; set effects exactly as the spec table:

| School | Tier 1 | Tier 2 |
|---|---|---|
| steel | +15% Steel damage | every 5th Steel hit strikes twice (`R.steelN`) |
| fire | Fire hits burn 3 s (`e.burnT`, 10% of the hit a second) | burning foes explode on death (1.5 tiles, 50% of max burn hit) |
| frost | Frost hits chill: `e.chillT = 2`, foe speed ×0.7 | chilled foes take +25% |
| storm | Storm hits jump to 1 more foe (one extra `S.Hurt` on the nearest other foe within 3 tiles, 50% damage) | every 8 s a bolt strikes the densest spot (`S.Danger`, 1.5 tiles, `Spell(R, 30 + 4*level)`) |
| arcane | Arcane area +25% size (in `S.FormArea`) | Arcane skills recharge 20% faster (in `UpdateSkills`' cooldown) |
| shadow | kills by Shadow skills heal 1 | Shadow hits curse 4 s: +15% damage taken |
| holy | healing also shields (`R.mshield` += healed, cap 30% max health) | Holy skills +30% to elites and bosses |

- [ ] **Step 1: Failing tests**, one block per school, set up with the minimal held skills (e.g. fire: `R.skills = {fireball = 8, breath = 1}`), each asserting the observable: steel ×1.15 then a double hit on the 5th; burn ticks and death burst damages a neighbour; chill slows `e.speed`; storm's extra hit lands on a second foe and the 8 s bolt creates a `R.dangers` entry; arcane `S.FormArea` ×1.25 and a 20% shorter cooldown; shadow kill heals 1 and curse raises damage; holy heal raises `R.mshield` and elite hits ×1.3. Tier 0 runs assert none of these happen.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** in Themes.lua; foe-side timers (`burnT`, `chillT`, `curseT`) tick in `S.ThemeTick`.
- [ ] **Step 4: Run** the test, then `bash /tmp/runall.sh` (known failures only).
- [ ] **Step 5: Commit** "Survivors: set bonuses for the seven schools".

### Task 4: Offers lean toward your themes

**Files:**
- Modify: `Survivors/Sim.lua` (`MakeOffer`: build `cands` as today, then draw with weights), `Survivors/Themes.lua`
- Test: `/home/claude/tests/surv_offer_weight_test.lua`

**Interfaces:**
- Consumes: `S.SkillSchool`, `S.ThemeCount`.
- Produces:
  - `S.OfferWeight(R, cand) -> number`: for a skill or school passive of a school with `ThemeCount` 1 → 2, ≥2 → 3; otherwise 1. Gold/heal candidates 1.
  - `S.OfferNote(R, cand) -> string|nil`: `"Completes <School> 2/3"` or `"... 3/3"` when taking it would raise that school's tier; else nil (Task 6 adds the power note).
  - Drawing rule: the offer's last card is drawn uniformly from the remaining candidates; the others by weight, without repeats.
- [ ] **Step 1: Failing tests:** with `R.skills = {fireball = 3, breath = 2}` over 3000 offers, Fire candidates appear clearly more often than with an empty build (≥1.6× the empty-build rate); in every offer at least one card is drawn by the uniform rule (instrument via `S.OfferDebug` returning which slot was uniform, or assert that across 3000 offers every non-maxed candidate shows up at least once); banished (`R.banished["skillfireball"]`) and maxed skills never appear (Review Focus 3); `S.OfferNote` for breath with `fireball` held returns `"Completes Fire 2/3"`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test, `surv_evo_test.lua` and `bash /tmp/runall.sh`.
- [ ] **Step 5: Commit** "Survivors: offers lean toward the schools you hold".

### Task 5: School stats on gear

**Files:**
- Modify: `Survivors/Items.lua` (`I.AFFIX`, `I.AFFIX_ORDER`, `FMT`, `PCT`), `Survivors/Stats.lua` (`S.ApplyStats` fills `R.schoolDmg`, `R.missileSpeed`, `R.meleeReach`), missile/melee skills read them
- Test: `/home/claude/tests/surv_gear_schools_test.lua`

**Interfaces:**
- Produces: affix ids `dfire, dfrost, dstorm, darcane, dshadow, dholy, dsteel` (`min 0.06, max 0.15, step 0.01, minRarity 2`), `mspeed` (`0.10..0.25`, step 0.05, minRarity 2), `reach` (`0.2..0.5`, step 0.1, minRarity 2; tiles added to melee range). Tooltip text "+9% Fire damage", "+15% missile speed", "+0.3 melee reach". `R.schoolDmg = {fire = 0.09, ...}` summed from gear; read by `S.SchoolDamage` (Task 2).
- [ ] **Step 1: Failing tests:** an item with `a = {{"dfire", 0.09}}` gives `R.schoolDmg.fire == 0.09` and a fireball hit ×1.09 more; `I.StatText("dfire", 0.09) == "+9% Fire damage"`; Common items never roll these; **an old item table with no new fields and an old profile (`TidesAloftDB.surv` from `/home/claude/tests/save_fixture_*` if present, else a hand-built one) loads through `S.RepairProfile` and `I.Stats` without error** (Review Focus 1).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test, `surv_items_test.lua`, `surv_gear_test.lua`, `surv_legend_test.lua`.
- [ ] **Step 5: Commit** "Survivors: school damage, missile speed and melee reach on gear".

### Task 6: Skill powers

**Files:**
- Create: `Survivors/Powers.lua` (toc after `Survivors\Arsenal.lua`; loaders)
- Modify: `Survivors/Items.lua` (`I.Roll`: Rare+ items get `item.pw = <skill id>` with chance `0.30`; tooltip line), `Survivors/Sim.lua` + `Survivors/Rounds.lua` (where `R.uniq` is filled: also fill `R.pw[skillId] = true`), each listed skill's `fire` in `Survivors/Skills.lua` / `Survivors/Arsenal.lua`
- Test: `/home/claude/tests/surv_powers_test.lua`

**Interfaces:**
- Consumes: `S.SkillSchool` (tooltip colour), `S.OfferNote` (Task 4).
- Produces:
  - `S.POWERS[skillId] = {name = "...", desc = "..."}` for the 17 shared skills plus cleave, lance, club, with the spec's effects: axes return (a second pass back to the hero), fireball splits into 3 on impact (child blasts 40%), bolt explodes where it stops (1.5 tiles, 60%), hammer +2 bounces and the last stuns 1 s, blizzard follows the hero, holylight shields for the amount healed, polymorph sheep explode on waking (1.5 tiles), sword sends a wave (3 tiles, 50%), arrows fire two at once, lightning +3 jumps, runes set off neighbours within 1.5 tiles, breath leaves burning ground 3 s, flameshield pulses outward every 4 s, sappers come in pairs, deathcoil kills heal 2, slow lowers armor by 2, whirlwind circles the hero; cleave/lance/club: implementer's, one line each.
  - `S.PowerOn(R, id) -> boolean`: true when `R.pw[id]`, or when `id` is an evolution whose `from` has a power (Review Focus 2).
  - `S.OfferNote` returns `"Your gear powers this"` when `S.PowerOn(R, cand.id)` and no set note applies.
- [ ] **Step 1: Failing tests:** each of the 20 powers changes something observable versus the same seed without it (examples: axes — more hits on a line of foes; fireball — 3 extra blasts; blizzard — storm centre moves with the hero; arrows — shot count doubles); a power for a skill not held changes nothing and errors nothing (Review Focus 4); with `R.skills = {runeblade = 1}` (evolved sword) and a sword power, `S.PowerOn(R, "runeblade")` is true and the wave fires; ~30% of 2000 Rare rolls carry `pw`, Commons/Uncommons never.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** Powers.lua (data, `S.PowerOn`, shared helpers) and the `if S.PowerOn(R, "<id>") then ... end` branch inside each skill's `fire`.
- [ ] **Step 4: Run** the test, the skill tests (`surv_skills_test.lua`, `surv_evo_test.lua`) and `bash /tmp/runall.sh`.
- [ ] **Step 5: Commit** "Survivors: skill powers on gear".

### Task 7: Theme legendaries

**Files:**
- Modify: `Survivors/Items.lua` (`I.UNIQUES`, `I.UNIQUE_ORDER`), `Survivors/Themes.lua` (`S.ThemeTier` honours them)
- Test: `/home/claude/tests/surv_legend_test.lua` (extend)

**Interfaces:**
- Produces: `spellblade` (weapon, `bases = {"sword", "bow", "staff"}`, name "Spellblade of Many Schools", desc "Set bonuses need one fewer skill") and `focus` (trinket, `bases = {"vision", "token", "eye"}`, name "Prism of Focus", desc "Your two biggest schools: +20% damage"). Names may change if the codex guard objects.
- [ ] **Step 1: Failing tests:** with `R.uniq.spellblade`, fireball alone gives fire tier 1; with `R.uniq.focus` and fire 2 / storm 1 held, fire and storm hits are ×1.2 and steel hits are not; both roll on their bases (the existing "every legendary still rolls" loop covers it).
- [ ] **Step 2: Run, expect FAIL.**  **Step 3: Implement.**  **Step 4: Run** `surv_legend_test.lua`, `surv_text_sweep_test.lua` (long: run in background, expect `SWEEP DUMPED`).
- [ ] **Step 5: Commit** "Survivors: two legendaries that reward themes".

### Task 8: On screen — cards, tooltips, HUD badges

**Files:**
- Modify: `UI.lua` (level-up card text at the `ChoiceInfo`/`FillCards` path near line 4615; skill tooltip "Now/Next" near 4677; item tooltip lines; HUD skill row)
- Test: `/home/claude/tests/surv_themes_ui_test.lua` (loader like `surv_secret_map_ui_test.lua`, args `/tmp/alldata.lua /tmp/empty.lua`)

**Interfaces:**
- Consumes: `S.SkillSchool`, `S.SCHOOLS[k].name/color`, `S.OfferNote`, `S.POWERS`, `S.ThemeCount`, `S.ThemeTier`.
- Produces: each skill/passive card shows its school name in the school colour in the top-right corner (small font), and the note line (`S.OfferNote`) under the description; item tooltips list school stats and "Power: <name> — <desc>" (greyed with "(not held)" when the skill isn't held); the HUD shows one badge per school with `ThemeCount ≥ 1`: "<School> n/3", gold when tier ≥1. Debug access: `D.surv().hud.schools` (list of badge texts).
- [ ] **Step 1: Failing tests:** a card for breath with fireball held shows "Fire" and "Completes Fire 2/3"; with a fireball power and a set completion both, the card's text fits (`desc` + note heights ≤ the card's text area; Review Focus 5) and shows the set note; an item with `pw = "axes"` shows its power line, greyed when axes aren't held; HUD badges read "Fire 2/3" (gold) and "Storm 1/3" for that build; every school name, every passive name/desc and every power name/desc fits one card line (loop over all).
- [ ] **Step 2: Run, expect FAIL.**  **Step 3: Implement.**  **Step 4: Run** the test plus `surv_ui_test.lua`, `surv_tooltip_ui_test.lua`, `surv_camp_ui_test.lua`.
- [ ] **Step 5: Commit** "Survivors: schools, set notes, powers and badges on screen".

### Task 9: Balance guard and release

**Files:**
- Create: `/home/claude/tests/surv_theme_balance_test.lua`
- Modify (only if the test demands): set-bonus and passive numbers in `Survivors/Themes.lua`

**Interfaces:**
- Consumes: everything above; the bot helpers used by `surv_run_test.lua` (pick-from-offer and movement).
- Produces: a bot per school that, at each offer, takes a card of its school when offered (else the first card), on Champion (tier 3), 8 seeds each; metric = seconds survived × (1 + kills/1000), averaged per school.
- [ ] **Step 1: Write the test:** for each school, the metric is within ±25% of the mean of all seven; print the table.
- [ ] **Step 2: Run** (background; it is long). If a school is out of band, adjust that school's set or passive numbers in Themes.lua, rerun Tasks 2–3 tests, repeat.
- [ ] **Step 3: Full verification:** `bash /tmp/runall.sh` (known failures only), `surv_text_sweep_test.lua` (`SWEEP DUMPED`), `surv_codex_test.lua`, the UI tests from Task 8.
- [ ] **Step 4: Release** with the repo routine: copy only the changed files into `/home/claude/tidesaloft`, `git grep` for secret names, commit "Survivors: build themes — schools, set bonuses, school passives, skill powers on gear", fetch + rebase + push, wait for the release, sync `## Version` back.
