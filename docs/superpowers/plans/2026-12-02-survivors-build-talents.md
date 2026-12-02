# Survivors: Build Talents (Release 2 of 3) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the 14 gold-bought talents with a 35-talent tree in three branches, paid for with talent points earned across the profile, where each hero keeps their own build and either/or pairs force real choices.

**Architecture:** `Survivors/Talents.lua` is rewritten: the tree data, points (from `P.tierWins` and challenges), per-hero builds in `P.builds[hero]`, add/remove rules and the run-facing `S.TalentStats(P, hero)` / `S.TalentRule(P, rule, hero)`. The run reads new rules in the existing sim hooks (damage, hurt, heal, offers, chests). The town's Talents page is rebuilt for 5 rows × 3 branches and shows the chosen hero's build.

**Tech Stack:** WoW: Forever Lua 5.1; headless tests with `/home/claude/lua51`, `tests/surv_common.lua`, `tests/wow_mock.lua`, `/tmp/alldata.lua`; UI parts in `/home/claude/build` (`assemble_ui.py`); `/home/claude/mirror.sh` copies into the repo `/home/claude/tidesaloft`.

**Spec:** `docs/superpowers/specs/2026-12-02-survivors-difficulty-talents-design.md`, Part 2 (and "Migration of existing saves").

## Global Constraints

- Read `CLAUDE.md`: nothing that runs on its own or downloads code; fetch and rebase before pushing; never force-push; the release workflow bumps versions.
- Lua 5.1, no goto, ~200 locals per function, no `math.randomseed` in WoW.
- Branches **Might** (damage, crits, execute), **Bulwark** (armor, healing, thorns, Second Wind), **Cunning** (cooldowns, rerolls/banishes, magnet, gold).
- "Earned per profile, never per hero": 1 point per first win of each (hero, tier) pair (up to 48), 1 per challenge completed (10), 3 starting points.
- "Each hero has their own build using the full point total." "No suggested or copied builds." New heroes start with every point unspent.
- "Placing points is free; taking points back costs a small flat gold fee (~50)."
- "Gold is for gear and the shop only."
- Migration: "All gold spent on old talents is refunded; old talent data is cleared." "Completed challenges grant their points."
- Anti-goal: no talent strictly best for every hero.

## The tree

A row opens when the branch already has `3 × (row − 1)` points in the current hero's build. `pair` marks an either/or: taking either side locks the other for that build. Numbers are per rank.

| Branch | Row | Talent (id) | Ranks | Effect per rank |
|---|---|---|---|---|
| Might | 1 | Sharpened Blades (`blades`) | 5 | +4% damage |
| Might | 1 | Keen Edge (`keen`) | 5 | +4% crit chance (crits deal ×2) |
| Might | 2 | Swift Strikes (`strikes`) | 5 | −3% cooldowns |
| Might | 2 | Executioner (`execute`) | 5 | +8% damage to foes below 30% health |
| Might | 3 | Glass Cannon (`glass`, pair A) | 1 | +40% damage, −30% max health |
| Might | 3 | Ironhide (`ironhide`, pair A) | 1 | +30% max health, −15% move speed |
| Might | 3 | Giant Slayer (`slayer`) | 5 | +8% damage to elites and bosses |
| Might | 4 | Deadly Precision (`precision`) | 5 | crits deal +20% more |
| Might | 4 | Barrage (`barrage`) | 3 | +8% area; rank 3 also +1 projectile |
| Might | 5 | Berserker Rage (`rage`, pair B) | 1 | below half health: +40% damage, −25% cooldowns |
| Might | 5 | Archmage (`archmage`, pair B) | 1 | +1 projectile, +15% area, cooldowns 10% slower |
| Bulwark | 1 | Toughness (`tough`) | 5 | +8 max health |
| Bulwark | 1 | Plating (`plating`) | 5 | +1 armor |
| Bulwark | 2 | Regeneration (`regen`) | 5 | +0.15 health/s |
| Bulwark | 2 | Thorns (`thorns`) | 5 | foes that hit you in melee take 6 damage |
| Bulwark | 3 | Bloodthirst (`bloodthirst`, pair C) | 1 | every kill heals 0.5 |
| Bulwark | 3 | Fortitude (`fortitude`, pair C) | 1 | +1 health/s, doubled while standing still |
| Bulwark | 3 | Blast Ward (`ward`) | 5 | −6% damage from marked blasts and cursed ground |
| Bulwark | 4 | Last Stand (`laststand`) | 3 | below 25% health: +2 armor |
| Bulwark | 4 | Quick Recovery (`recovery`) | 3 | +0.1 s untouchable after a hit |
| Bulwark | 5 | Second Wind (`secondwind`, pair D) | 1 | once per run, get back up at half health |
| Bulwark | 5 | Unbreakable (`unbreakable`, pair D) | 1 | +50% max health, but no regeneration of any kind |
| Cunning | 1 | Rune Reach (`reach`) | 5 | +0.25 pickup range |
| Cunning | 1 | Fleet Foot (`fleet`) | 5 | +3% move speed |
| Cunning | 2 | Second Thoughts (`rethink`) | 3 | +1 reroll per run |
| Cunning | 2 | Banishment (`banish`) | 3 | +1 banish per run |
| Cunning | 2 | Quick Study (`study`) | 5 | +4% experience |
| Cunning | 3 | Tactician (`tactician`, pair E) | 1 | +1 reroll every level-up (holds at most 3) |
| Cunning | 3 | Hoarder (`hoarder`, pair E) | 1 | +50% gold found |
| Cunning | 3 | Escape Artist (`escape`) | 5 | −8% dash and Space-ability cooldowns |
| Cunning | 4 | Treasure Hunter (`treasure`) | 5 | 8% chance a chest's item is one rarity higher |
| Cunning | 4 | Salvage (`salvage`) | 3 | keep 10% more gold when you lose |
| Cunning | 4 | Merchant's Favour (`merchant`) | 2 | rank 1: one more shop item; rank 2: the shop's rare can be epic |
| Cunning | 5 | Prodigy (`prodigy`, pair F) | 1 | +25% experience; start with your weapon at level 2 |
| Cunning | 5 | Fortune (`fortune`, pair F) | 1 | elites drop two chests; magnets twice as likely |

35 talents, 112 ranks, at most 106 in one build (one side of each pair); a full 61 points fills ~58%.

## Review Focus

1. **Taking back a point other points depend on** (a Might row-1 rank when row 3 has ranks and the branch would drop below 6) → refused with "needed by a higher row"; nothing changes, no fee. *Test in Task 1.*
2. **A saved build that no longer fits** (edited save, both sides of a pair, unknown ids, more ranks than earned points, a talent above its max) → repair drops unknown ids, caps ranks, keeps the first-listed side of a pair, then removes ranks from the highest rows until it fits the points and row rules. *Test in Task 1.*
3. **The rebuild fee** → the first removal in a visit to the Talents page costs 50 gold; later removals that visit are free; with less than 50 gold the removal is refused ("50 gold to rebuild"). *Test in Task 1 (rules) and Task 3 (visit reset).*
4. **Switching heroes** → each hero's build is separate: points placed for the Archer never show or count for the Ogre; a hero with no build gets the full point total unspent. *Test in Task 1.*
5. **Unbreakable with healing sources** (Bloodthirst can't be taken with it, but Death Knight kill-heals, the heal card, Troll regen, Second Wind are separate) → with Unbreakable no healing of any kind happens; the heal card is replaced by gold. *Test in Task 2.*

---

### Task 1: Tree data, points, builds and migration

**Files:**
- Rewrite: `TidesAloft/Survivors/Talents.lua`
- Modify: `Survivors/Profile.lua` (repair + migration), `Survivors/Sim.lua:161-166` (pass the hero)
- Test: rewrite `tests/surv_talent_test.lua`

**Interfaces:**
- Produces:
  - `S.TALENT_BRANCHES = {"might", "bulwark", "cunning"}`, `S.TALENT_BRANCH_NAMES`, `S.TALENTS` (rows as in the table: `{id, branch, row, name, icon, ranks, desc, pair = "A".."F" or nil, stat = {...} or nil, rule = "<id>" or nil}`), `S.TALENT_BY_ID`, `S.TALENT_ROW_GATE = 3`, `S.REBUILD_FEE = 50`.
  - `S.TalentPoints(P) -> earned` (3 + (hero, tier) first wins + completed challenges).
  - `S.Build(P, hero) -> table` (creates `P.builds[hero]` on demand), `S.TalentRank(P, id, hero)`, `S.PointsSpent(P, hero)`, `S.PointsFree(P, hero)`.
  - `S.CanAddTalent(P, id, hero) -> ok, why` with why `"points" | "row" | "pair" | "max" | "none"`; `S.AddTalent(P, id, hero) -> ok, why`.
  - `S.CanRemoveTalent(P, id, hero) -> ok, why` with why `"none" | "empty" | "needed" | "gold"`; `S.RemoveTalent(P, id, hero) -> ok, why` — charges `S.REBUILD_FEE` once per visit (`P.rebuildPaid[hero] = true`), refused with `"gold"` when it can't pay.
  - `S.TalentVisitEnd(P)` — clears `P.rebuildPaid` (the UI calls it when the Talents page hides).
  - `S.TalentStats(P, hero) -> stats` (gear keys plus `hpMul`, `speedMul`), `S.TalentRule(P, rule, hero) -> rank sum` — `hero` defaults to `P.hero`.
  - `S.RepairBuilds(P)` — called from `S.Profile` repair (Review Focus 2).
  - Migration in `S.Profile`: if `P.talentsV ~= 2`: `P.gold += P.talentSpent`, `P.talents, P.talentSpent = nil`, if `P.wins > 0` and no `P.tierWins` entries then `P.tierWins.footman = {[1] = true}`; `P.talentsV = 2`.
  - `S.NewRun` reads `S.TalentStats(P, heroKind)` and `S.TalentRule(P, …, heroKind)`.

- [ ] **Step 1: Write the failing tests** (replace the file):

```lua
local ns, check = dofile("/home/claude/tests/surv_common.lua")
local S = ns.SURV
check(#S.TALENTS == 35, "35 talents")
local ranks = 0 for _, t in ipairs(S.TALENTS) do ranks = ranks + t.ranks end
check(ranks == 112, "112 ranks in the tree")
-- migration from the gold talents
TidesAloftDB = {surv = {gold = 100, talents = {blades = 2}, talentSpent = 150, wins = 2}}
local P = S.Profile()
check(P.gold == 250 and P.talents == nil and P.talentsV == 2, "old talent gold comes back in full")
check(P.tierWins.footman and P.tierWins.footman[1], "an old win counts as a Normal win for the Footman")
check(S.TalentPoints(P) == 3 + 1, "3 starting points plus one for that win")
-- points, rows, pairs, separate builds
P.tierWins = {footman = {[1] = true, [2] = true}, archer = {[1] = true}}
for _, c in ipairs(S.CHALLENGES) do P.unlocks[c.unlock] = true end
P.challengesDone = nil
local earned = S.TalentPoints(P)
check(earned == 3 + 3 + #S.CHALLENGES, "points: starting + (hero, tier) wins + challenges (" .. earned .. ")")
check(S.PointsFree(P, "ogre") == earned, "a hero with no build has every point free")
check(not S.CanAddTalent(P, "glass", "footman") and select(2, S.CanAddTalent(P, "glass", "footman")) == "row", "row 3 needs 6 points in the branch")
for _ = 1, 5 do check(S.AddTalent(P, "blades", "footman"), "blades") end
check(select(2, S.AddTalent(P, "blades", "footman")) == "max", "ranks stop at the max")
S.AddTalent(P, "keen", "footman")
check(S.AddTalent(P, "glass", "footman"), "6 points open row 3")
check(select(2, S.CanAddTalent(P, "ironhide", "footman")) == "pair", "Glass Cannon locks Ironhide")
check(S.PointsFree(P, "archer") == earned and S.TalentRank(P, "blades", "archer") == 0, "the Archer's build is separate")
-- removing
P.gold = 40
check(select(2, S.RemoveTalent(P, "glass", "footman")) == "gold", "removing needs 50 gold")
P.gold = 120
check(select(2, S.CanRemoveTalent(P, "blades", "footman")) == "needed", "a point that opens a higher row can't come out")
check(S.RemoveTalent(P, "glass", "footman") and P.gold == 70, "the first removal of a visit costs 50")
check(S.RemoveTalent(P, "keen", "footman") and P.gold == 70, "later removals that visit are free")
S.TalentVisitEnd(P); check(S.RemoveTalent(P, "blades", "footman") and P.gold == 20, "a new visit pays again")
check(select(2, S.CanRemoveTalent(P, "glass", "footman")) == "empty", "nothing to remove")
-- run-facing numbers
S.AddTalent(P, "tough", "ogre"); S.AddTalent(P, "tough", "ogre")
check(S.TalentStats(P, "ogre").hp == 16 and (S.TalentStats(P, "footman").hp or 0) == 0, "stats come from that hero's build")
P.hero = "ogre"; local R = S.NewRun("ogre", 1, nil, P)
check(R.hero.maxhp == 180 + 16, "a run uses the chosen hero's build")
-- repair of a broken build
TidesAloftDB = {surv = {talentsV = 2, builds = {footman = {blades = 9, glass = 1, ironhide = 1, nope = 3, slayer = 5}}}}
P = S.Profile(); local B = P.builds.footman
check(B.nope == nil and B.blades <= 5 and not (B.glass and B.ironhide), "repair drops unknown talents, caps ranks, keeps one side of a pair")
check(S.PointsSpent(P, "footman") <= S.TalentPoints(P), "repair trims a build to the points earned")
for _, t in ipairs(S.TALENTS) do
  if (B[t.id] or 0) > 0 and t.row > 1 then
    local n = 0 for _, o in ipairs(S.TALENTS) do if o.branch == t.branch and o.row < t.row then n = n + (B[o.id] or 0) end end
    check(n >= 3 * (t.row - 1), "repaired rows are still open: " .. t.id)
  end
end
print("ALL SURVIVORS TALENT CHECKS PASSED")
```

- [ ] **Step 2: Run it** — `cd /home/claude/tests && /home/claude/lua51 surv_talent_test.lua` — Expected: FAIL at "35 talents".
- [ ] **Step 3: Implement** the interfaces above. Challenges count through the existing `S.ChallengeDone(P, c)`. Row rule: a talent in row r needs `3 × (r − 1)` points spent in the *rows above it* in its branch (the test's repair check uses that reading). Removal is "needed" when, after taking the rank, any talent with ranks in that branch would fail its row rule. Icons: reuse existing WC2 icon names (the Phase 3 list plus e.g. `icon-flame-shield`, `icon-unholy-armor`, `icon-gnomish-flying-machine`); each id gets one.
- [ ] **Step 4: Run** `surv_talent_test`, `surv_profile_test`, `surv_tier_test`, `surv_challenge_test`, `surv_data_test` — Expected: all PASSED. (`surv_run_test`'s full-talent section and the town UI tests are updated in Tasks 3–4; note any that fail on the old API and fix them there.)
- [ ] **Step 5: Commit** — `feat(survivors): build talents — tree, points, per-hero builds, migration`.

---

### Task 2: Talent effects in the run

**Files:**
- Modify: `Survivors/Sim.lua` (`Recalc`, `NewRun`, `S.Hurt`, `S.HurtHero`, `S.Heal`, `GainXP`, `Apply`, `OpenChest`, `DropPickup` magnet roll, elite chest drop, `CheckEnd`), `Survivors/Skills.lua` (`Dmg`, `Spell`), `Survivors/Heroes.lua` (ability cooldown)
- Test: `tests/surv_talent_sim_test.lua` (new)

**Interfaces:**
- Consumes: `S.TalentStats(P, hero)`, `S.TalentRule(P, rule, hero)` (Task 1).
- Produces (run fields set in `NewRun`/`Recalc`): `R.crit` (chance), `R.critMul` (2 + 0.2 × precision), `R.execute`, `R.slayer`, `R.rageOn` (bool), `R.thorns`, `R.killHeal`, `R.fortitude`, `R.ward`, `R.lastStand`, `R.iframes` (`S.IFRAMES + 0.1 × recovery`), `R.noHeal` (Unbreakable), `R.xpMul`, `R.escape`, `R.treasure`, `R.fortune`, `R.tactician`. `S.Hit(R, e, base) -> dmg` in `Skills.lua` applies crit, execute and slayer for every skill hit (Dmg/Spell route through it at hit time where the target is known; where a skill computes damage before choosing targets, the crit roll happens per target in `S.Hurt` via a `fromHero` flag — the implementer picks one place and uses it for all skills).

- [ ] **Step 1: Write the failing tests** — one check per talent, each on a fresh profile with only that talent in the Footman's build (helper `with(id, rank)` builds `P` and returns `S.NewRun("footman", 1, nil, P)`):
  - `blades 5` → `R.dmgMul` ≈ base × 1.20; `keen 5` + 2000 hits on a dummy: crit share between 15% and 25%; `precision 5` with `keen 5`: a crit deals ×3.0.
  - `execute 5`: a hit on a foe at 20% health deals ×1.4 compared with full health.
  - `slayer 5`: ×1.4 against an elite.
  - `glass` → max health ×0.7 and damage ×1.4; `ironhide` → max health ×1.3 and speed ×0.85.
  - `rage`: at 40% health damage ×1.4 and `cdMul` ×0.75, at 60% neither.
  - `archmage` → `projBonus` +1, area ×1.15, cooldowns ×1.10.
  - `thorns 5`: a melee foe that hits the hero loses 30 health.
  - `bloodthirst`: a kill heals 0.5; `fortitude`: regen +1/s moving, +2/s standing.
  - `ward 5`: a marked blast of 100 deals 70.
  - `laststand 3`: at 20% health armor +6; `recovery 3`: i-frames 0.65 s.
  - `unbreakable`: max health ×1.5; regen, the heal card, kill-heals and Death Knight heals do nothing (Review Focus 5); the heal card is offered as gold instead.
  - `study 5` +20% xp; `prodigy`: +25% xp and the weapon starts at level 2.
  - `escape 5`: dash and ability cooldowns ×0.6.
  - `tactician`: rerolls +1 per level-up, capped at 3.
  - `hoarder`: `goldMul` +0.5.
  - `treasure 5`: over 4000 chests, at least 30% roll one rarity higher than the same seeds without it.
  - `fortune`: a dead elite drops two chests.
  - `secondwind`, `rethink`, `banish`, `salvage`, `merchant` keep their Phase 3 behaviour under the new ids.
- [ ] **Step 2: Run** `surv_talent_sim_test.lua` — Expected: FAIL on the first new rule.
- [ ] **Step 3: Implement**. Glass/Ironhide/Unbreakable health changes go through `hpMul` at `NewRun`; speed through `R.speedMul`. Thorns apply in the melee-contact branch of `MoveEnemies` only. Ward multiplies `Blast` hero damage and cursed-ground drain. Unbreakable sets `R.noHeal`; `S.Heal` returns early on it; `MakeOffer` swaps the heal card for gold.
- [ ] **Step 4: Run every Survivors test** (`surv_*` sim tests, plus `surv_run_test.lua`) — Expected: all PASSED except the run test's full-talent section if it still uses old ids; update that section to build the Footman a full 61-point build (Might 21 + Bulwark 21 + Cunning 19, choosing `glass`, `rage`, `bloodthirst`, `secondwind`, `hoarder`, `prodigy`) and keep its check that the full build outlives no talents.
- [ ] **Step 5: Commit** — `feat(survivors): talent effects — crits, execute, thorns, pairs and keystones`.

---

### Task 3: The Talents page

**Files:**
- Modify: `build/ui_town.lua` (`BuildPhase3` talents part, `RefreshExtra`, `TalentInfo`, the town signature), `TidesAloft/README.md`; rebuild `UI.lua`
- Test: `tests/surv_town3_ui_test.lua` (replace its talent section)

**Interfaces:**
- Consumes: Task 1's API.
- Produces: `town.talentNodes[id]` (left-click adds a rank, right-click removes one), `town.talentHero` (text: "Talents — <hero name>"), `town.talentPoints` (text: "Points: <free> free of <earned>"), `town.talentInfo` (name, ranks, effect, and the reason a click would fail: "Needs 6 points in Might above this row", "Ironhide is taken (one or the other)", "No points left", "Needed by a higher row", "50 gold to rebuild"), a small "or" label between the two nodes of a pair. Hiding the page calls `S.TalentVisitEnd(P)`. No reset-all button and no suggested build.
- Layout: three branch panels as today (196 wide), five rows at 52 px, up to three nodes a row; info panel below; nodes dim when locked by row or pair, green border when ranked, gold border when maxed.

- [ ] **Step 1: Write the failing UI checks** in `surv_town3_ui_test.lua`: with 10 points earned and the Footman chosen, left-clicking `blades` five times then `keen` once shows "Points: 4 free of 10"; `glass` is clickable and then `ironhide` shows the pair reason and stays at rank 0; choosing the Archer on the Heroes tab and returning shows "Talents — Elven Archer" and "Points: 10 free of 10"; with 100 gold a right-click on `glass` (Footman) takes 50 gold, a second right-click on `keen` takes none; leaving the page and coming back, a right-click charges again. Dump `/tmp/surv_talents2.json`.
- [ ] **Step 2: Run** — `/home/claude/lua51 surv_town3_ui_test.lua /tmp/alldata.lua /tmp/empty.lua` — Expected: FAIL (old page).
- [ ] **Step 3: Implement** in the WC2 style already used. README: rewrite the Talents paragraph (points, branches, pairs, one build per hero, 50-gold rebuild, no reset).
- [ ] **Step 4: Run all three UI tests; render the page** with `tests/render_ui.py` (art `/tmp/artall`) and look at it. Expected: all PASSED; 35 nodes readable, no overlaps.
- [ ] **Step 5: Commit** — `feat(survivors): talents page for build talents`.

---

### Task 4: Check and release

- [ ] **Step 1:** Run the whole Survivors suite, `surv_ladder_test.lua`, and the older suite comparison (`bash /tmp/runall.sh`) — Expected: Survivors all PASSED; the older suite unchanged.
- [ ] **Step 2:** With the scripted player, compare each hero with no talents and with a full 61-point build (one build per hero, chosen to fit the hero): every hero lasts longer with talents on Normal; Doom is still not won. Record the numbers in the ledger; release 3 tunes.
- [ ] **Step 3:** `/home/claude/mirror.sh`; commit `feat(survivors): build talents`; fetch, rebase, push (never force); confirm the release name with `gh api repos/Roselaine1/TidesAloft/releases/latest --jq .name`.
