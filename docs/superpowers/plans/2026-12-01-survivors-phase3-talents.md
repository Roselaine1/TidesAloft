# Survivors, Phase 3: Talents, Challenges and New Heroes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gold now buys a permanent talent tree (three branches with keystones), and challenges tracked across runs unlock six more heroes, two more skills and new items — all shown in the town, with unlocks announced at the end of a run.

**Architecture:** Talents and challenges are data plus pure functions (`Survivors/Talents.lua`, `Survivors/Challenges.lua`) reading and writing the saved profile from phase 2. Talent effects reach the run the same way gear does — a stat table merged into `Recalc` — plus a few run rules (rerolls, banishes, second wind, loss gold). Heroes become data rows with a starting skill and a small passive. The town gets *Talents* and *Challenges* tabs and a hero picker that shows locked heroes.

**Tech Stack:** as phases 1–2 (WoW: Forever Lua 5.1; headless tests with `/home/claude/lua51`, `tests/wow_mock.lua`, `/tmp/alldata.lua`; `tests/render_ui.py`).

**Spec:** `docs/superpowers/specs/2026-12-01-survivors-design.md` (build-order step 3: "Talents, challenges and hero unlocks; more heroes and skills"). Earlier plans: phase 1 and phase 2 in this folder.

## Global Constraints

- Read `CLAUDE.md`: nothing that runs on its own or downloads code; fetch and rebase before pushing; never force-push; the release workflow bumps versions.
- Lua 5.1, ~200 locals per function, no `math.randomseed` in WoW.
- **Talents**: a permanent tree bought with gold, three branches **Might**, **Arcane**, **Survival**; nodes raise base stats, improve shop stock and rarity, add **rerolls/banishes** for level-up choices, and a few **keystones**; **refundable for a fee**.
- **Challenges**: goals that each unlock a **hero**, a **skill** (added to the level-up pool) or an **item** (added to the loot pool); shown in town with **progress bars**; completions **announced at the end of a run**.
- **Heroes** have stats, a starting skill and a **passive** favouring certain skills or item types. Starting heroes Footman and Grunt; unlocks begin with **archer / axethrower, knight / ogre, mage / death knight**. Sprites, voices and attack sounds are WC2's.
- **Gear slots stay at six** this phase (the spec allows talents to open extra gear or skill slots; that waits for a later phase, to keep this one testable).
- Saved data stays compact in `TidesAloftDB.surv`.

## Review Focus

1. **Refunding talents** → all spent gold minus the 10% fee comes back, every rank is cleared, and an equipped hero that needed nothing from talents is unaffected; refunding with nothing bought costs nothing. *Test in Task 2.*
2. **A challenge completes mid-run but the run is lost** → challenges count progress from every run, won or lost (the spec ties loot, not unlocks, to winning); the unlock is announced on the results screen either way. *Test in Task 1.*
3. **Rerolls and banishes at zero** → the buttons are disabled; a banished choice never appears again that run; banishing the last candidates falls back to gold/heal cards as in phase 1. *Test in Task 2.*
4. **Choosing a locked hero** (old profile with `hero = "mage"` before the unlock, or a click on a locked button) → falls back to the Footman; locked hero buttons show the challenge that unlocks them instead of starting a run. *Test in Task 4.*
5. **Profiles from phase 2** (no `stats`, `talents`, `unlocks`) → repaired with empty tables; nothing earned is lost. *Test in Task 1.*

---

## File Structure

| File | Responsibility |
|---|---|
| `Survivors/Challenges.lua` (create) | Career stats recorded from a finished run; the challenge list; progress and unlock evaluation. |
| `Survivors/Talents.lua` (create) | The talent tree; buying, refunding; the talent stat table and run rules. |
| `Survivors/Data.lua` (modify) | Six new heroes with starting skills and passives; skill and base-item unlock flags. |
| `Survivors/Skills.lua` (modify) | Two new skills: Chain Lightning and Blizzard. |
| `Survivors/Sim.lua` (modify) | Talent stats and hero passives in `Recalc`; rerolls/banishes; second wind; skill pool filtered by unlocks; per-run counters for challenges. |
| `Survivors/Profile.lua`, `Items.lua` (modify) | Repair new profile fields; loss-gold share from talents; shop size/rarity from talents; locked item bases. |
| `build/ui_town.lua` (modify) | *Talents* and *Challenges* tabs; hero picker with locked heroes. |
| `build/ui_survivors.lua` (modify) | Reroll / Banish on the level-up panel; unlock announcements on the results screen. |
| `tests/surv_challenge_test.lua`, `surv_talent_test.lua`, `surv_hero_test.lua`, `surv_town3_ui_test.lua` (create) | Tests per task. |

## Shared interfaces

- Profile additions: `P.stats` (career counters: `runs`, `wins`, `kills`, `killsByKind[kind]`, `bestTime[hero]`, `itemsFound`, `goldEarned`, `elites`, `maxLevel`), `P.talents` (`{[nodeId] = rank}`), `P.talentSpent` (gold), `P.unlocks` (`{[id] = true}`, ids like `"hero:archer"`, `"skill:lightning"`, `"item:hammer"`).
- `S.CHALLENGES` (array of `{id, name, desc, unlock, goal, value = function(P) -> number}`); `S.ChallengeProgress(P, c) -> current, goal`; `S.RecordRun(P, R) -> {completed challenge ids}` (adds the run to `P.stats`, then grants every newly met unlock).
- `S.TALENTS` (array of nodes `{id, branch, row, name, desc, ranks, cost = {..per rank..}, stat = {key = perRank} | nil, rule = string | nil, needs = nodeId | nil, keystone = bool}`); `S.TalentCost(P, id) -> gold|nil`; `S.BuyTalent(P, id) -> ok, why`; `S.RefundTalents(P) -> goldBack`; `S.TalentStats(P) -> {stat = total}`; `S.TalentRule(P, rule) -> rank`.
- Run additions: `R.talent` (stat table), `R.rerolls`, `R.banishes`, `R.banished` (`{[choiceKey] = true}`), `R.secondWind` (bool), `R.counts` (`{kills=, killsByKind=, elites=}`); `S.Reroll(R) -> ok`; `S.Banish(R, i) -> ok`.
- `S.Unlocked(P, id) -> bool` (starting heroes, the six phase-1 skills and the phase-2 item bases are always unlocked).

---

### Task 1: Career stats and challenges

**Files:** Create `Survivors/Challenges.lua`; modify `Survivors/Profile.lua` (repair `stats`, `unlocks`, `talents`), `Survivors/Sim.lua` (per-run counters `R.counts`, `R.counts.elites`), `TidesAloft.toc`; test `tests/surv_challenge_test.lua`.

**Interfaces:** Produces `S.CHALLENGES`, `S.ChallengeProgress`, `S.RecordRun`, `S.Unlocked`.

Challenges (builder's list; each counts from all runs):
1. *Archer's Eye* — survive 5:00 as the Footman → `hero:archer`
2. *Troll Blood* — survive 5:00 as the Grunt → `hero:axethrower`
3. *Steel and Spur* — reach level 15 in one run → `hero:knight`
4. *Ogre Strength* — slay 2,000 foes in total → `hero:ogre`
5. *The Violet Citadel* — win a run → `hero:mage`
6. *Necrolyte* — slay 500 skeletons in total → `hero:death-knight`
7. *Storm Caller* — slay 10 elites in total → `skill:lightning`
8. *Northrend Winter* — survive 10:00 with any hero → `skill:blizzard`
9. *Dwarven Craft* — find 15 items in total → `item:hammer` (*Dwarven Hammer*, weapon, dmg 0.12, `icon-battle-axe2`)
10. *Gnomish Ingenuity* — earn 3,000 gold in total → `item:gyro` (*Gnomish Gyrocopter Charm*, trinket, speed 0.08, `icon-gnomish-flying-machine`)

- [ ] **Step 1: Write the failing test** `tests/surv_challenge_test.lua`:
```lua
TidesAloftDB = {}
local ns, check = dofile("/home/claude/tests/surv_common.lua")
local S = ns.SURV
local P = S.Profile()
check(type(P.stats) == "table" and type(P.unlocks) == "table" and type(P.talents) == "table", "profiles get stats, unlocks and talents")
check(#S.CHALLENGES == 10, "ten challenges")
check(S.Unlocked(P, "hero:footman") and not S.Unlocked(P, "hero:archer") and S.Unlocked(P, "skill:sword") and not S.Unlocked(P, "skill:lightning"), "starting heroes and skills are unlocked, the rest not")
-- a lost 5:20 footman run unlocks the archer (losing still counts)
local R = S.NewRun("footman", 1); R.t = 320; R.over = "defeat"; R.level = 9
R.counts = {kills = 300, killsByKind = {skeleton = 40}, elites = 2}
local done = S.RecordRun(P, R)
check(S.Unlocked(P, "hero:archer") and done[1] == "archer-eye", "surviving 5 minutes as the footman unlocks the archer, even on a loss")
check(P.stats.runs == 1 and P.stats.kills == 300 and P.stats.killsByKind.skeleton == 40 and P.stats.bestTime.footman == 320, "the run is added to career stats")
local cur, goal = S.ChallengeProgress(P, S.CHALLENGES[4]); check(cur == 300 and goal == 2000, "progress toward 2,000 kills shows 300")
check(#S.RecordRun(P, R) == 0, "recording the same run twice does nothing")
-- old phase-2 profile
TidesAloftDB.surv = {gold = 70, stash = {}}
local Q = S.Profile(); check(Q.gold == 70 and Q.stats.runs == 0 and next(Q.unlocks) == nil, "a phase-2 profile is repaired")
print("ALL SURVIVORS CHALLENGE CHECKS PASSED")
```
- [ ] **Step 2: Run it** — `cd /home/claude/tests && /home/claude/lua51 surv_challenge_test.lua` → FAIL.
- [ ] **Step 3: Implement** `Challenges.lua` (load after `Profile.lua`; add to `surv_common.lua`), the profile repair, and `R.counts` in the sim (`Hurt` counts kills by kind and elites). `S.RecordRun` marks `R.recorded` so a second call does nothing; it is called by the results screen right after `S.Bank` (Task 4 wires the UI).
- [ ] **Step 4: Run it** → PASS; all earlier Survivors tests pass.
- [ ] **Step 5: Commit** — `feat(survivors): career stats and challenges`.

### Task 2: The talent tree, rerolls and banishes

**Files:** Create `Survivors/Talents.lua`; modify `Survivors/Sim.lua`, `Survivors/Profile.lua` (`S.Bank` loss share, shop restock), `TidesAloft.toc`; test `tests/surv_talent_test.lua`.

**Interfaces:** Consumes Task 1's profile fields. Produces everything under "talents" and "run additions" in Shared interfaces.

The tree (builder's numbers; costs per rank; each row needs at least one rank in the row above in the same branch):
- **Might** — row 1 *Sharpened Blades* (+4% damage, 5 ranks: 60/90/130/180/240); row 2 *Swift Strikes* (−3% cooldowns, 5 ranks: 80/120/170/230/300); row 3 *Battle Hardened* (+1 armor, 3 ranks: 150/250/400); keystone *Berserker* (+25% damage, −20% max health, 1 rank: 1200).
- **Arcane** — row 1 *Rune Reach* (+0.25 pickup range, 4 ranks: 50/80/120/170); row 2 *Wider Spells* (+4% area, 5 ranks: 80/120/170/230/300); row 3 *Second Thoughts* (+1 reroll per run, 3 ranks: 200/350/550) and *Banishment* (+1 banish per run, 3 ranks: 200/350/550); keystone *Archmage* (+1 projectile, +15% area, cooldowns +10%, 1 rank: 1500).
- **Survival** — row 1 *Toughness* (+8 max health, 5 ranks: 50/80/120/170/230); row 2 *Fleet Foot* (+3% move speed, 4 ranks: 70/110/160/220); row 3 *Salvage* (keep +10% more gold on a loss, 3 ranks: 120/200/320) and *Merchant's Favour* (shop: +1 item at 1 rank, rare slot becomes epic-capable at 2 ranks: 250/600); keystone *Second Wind* (once per run, at 0 health get back up with half health and a moment of invulnerability, 1 rank: 1300).
- Refund: all ranks cleared, `floor(P.talentSpent × 0.9)` back.
- Every run starts with `R.rerolls`, `R.banishes` from talents. `S.Reroll(R)` replaces `R.pending[1]` with a new offer (costs one reroll). `S.Banish(R, i)` removes that choice for the rest of the run (`R.banished[type..id] = true`), and replaces the card (costs one banish). `MakeOffer` skips banished choices.

- [ ] **Step 1: Write the failing test** `tests/surv_talent_test.lua`:
```lua
TidesAloftDB = {}
local ns, check = dofile("/home/claude/tests/surv_common.lua")
local S = ns.SURV
local P = S.Profile(); P.gold = 100000
check(S.TalentCost(P, "blades") == 60 and S.BuyTalent(P, "blades") and P.talents.blades == 1 and P.gold == 100000 - 60, "buying a talent costs its first rank")
local ok, why = S.BuyTalent(P, "hardened"); check(not ok and why == "locked", "a row needs a rank in the row above")
for _ = 1, 4 do S.BuyTalent(P, "blades") end
ok, why = S.BuyTalent(P, "blades"); check(not ok and why == "max", "talents stop at their last rank")
P.gold = 10; ok, why = S.BuyTalent(P, "strikes"); check(not ok and why == "gold", "can't buy without the gold")
P.gold = 100000
local R = S.NewRun("footman", 1)
check(math.abs(R.dmgMul - 1.20) < 1e-9, "five ranks of Sharpened Blades give +20% damage in a run")
-- refund
local spent = P.talentSpent; local g = P.gold
check(S.RefundTalents(P) == math.floor(spent * 0.9) and P.gold == g + math.floor(spent * 0.9) and next(P.talents) == nil, "refunding returns 90% and clears every rank")
check(S.RefundTalents(P) == 0, "refunding nothing costs nothing")
-- rerolls and banishes
S.BuyTalent(P, "reach"); S.BuyTalent(P, "wider"); S.BuyTalent(P, "rethink"); S.BuyTalent(P, "banish")
local R2 = S.NewRun("footman", 2)
check(R2.rerolls == 1 and R2.banishes == 1, "talents give rerolls and banishes")
S.GainXP(R2, 5); local first = R2.pending[1]
check(S.Reroll(R2) and R2.pending[1] ~= first and R2.rerolls == 0 and not S.Reroll(R2), "a reroll replaces the offer, once")
local key = R2.pending[1][1].type .. (R2.pending[1][1].id or "")
check(S.Banish(R2, 1) and R2.banished[key] and R2.banishes == 0, "a banish removes a choice")
for _ = 1, 30 do S.Choose(R2, 1); S.GainXP(R2, S.XPNEED(R2.level)) end
local seen = false; for _, offer in ipairs(R2.pending) do for _, ch in ipairs(offer) do if ch.type .. (ch.id or "") == key then seen = true end end end
check(not seen, "a banished choice never comes back that run")
-- second wind
S.RefundTalents(P); P.gold = 100000
for _, id in ipairs({"tough", "fleet", "salvage"}) do S.BuyTalent(P, id) end
check(S.BuyTalent(P, "secondwind"), "the Survival keystone can be bought once its rows have a rank")
local R3 = S.NewRun("grunt", 3); R3.hero.hp = 0; S.Tick(R3, 0.05)
check(not R3.over and R3.hero.hp > R3.hero.maxhp * 0.4, "Second Wind gets the hero back up once")
R3.hero.hp = 0; S.Tick(R3, 0.05); check(R3.over == "defeat", "but only once")
-- loss gold share
local R4 = S.NewRun("grunt", 4); R4.goldFound = 100; R4.over = "defeat"; local g4 = P.gold
S.Bank(P, R4); check(P.gold == g4 + 35, "Salvage keeps 35% instead of 25% on a loss")
print("ALL SURVIVORS TALENT CHECKS PASSED")
```
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `Talents.lua` and the run rules. Node ids: `blades`, `strikes`, `hardened`, `berserker`, `reach`, `wider`, `rethink`, `banish`, `archmage`, `tough`, `fleet`, `salvage`, `merchant`, `secondwind`.
- [ ] **Step 4: Run it** → PASS; earlier tests pass.
- [ ] **Step 5: Commit** — `feat(survivors): talent tree, rerolls, banishes, second wind`.

### Task 3: Eight distinct heroes — signature weapons, growing passives, own Space ability

*Revised 2026-12-01 at Rose's request ("every hero distinctly different, like Megabonk"); she approved the kits below. Each hero has a signature weapon, a passive that grows with level, and their own Space ability replacing the shared dash.*

**Files:** Modify `Survivors/Data.lua` (heroes), `Survivors/Skills.lua` (Cleave, Lance, Club, Chain Lightning, Blizzard), `Survivors/Sim.lua` (stuns, knockback, allies, per-level passives, abilities in place of dash), `Survivors/Items.lua` (`hammer`, `gyro`, locked); create `Survivors/Heroes.lua` (passives and abilities); test `tests/surv_hero_test.lua`.

**Interfaces:** `S.HEROES[id] = {name, race, unit, skill, foes, hp, passive, ability, icon}`; `S.ABILITIES[id] = {name, cd, use = function(R, tx, ty) -> ok}`; `S.Ability(R, tx, ty) -> ok` (Space; target = cursor spot or a point ahead); `R.abilityCD`; `R.allies` (skeletons); `e.stun`; `S.NewRun(hero, seed, gear, P)` (P optional — nil means everything unlocked).

| Hero | Starts with | Passive (grows) | Space |
|---|---|---|---|
| Footman | Sword | *Shield Wall*: blocks one hit every 6 s; +1 armor every 3 levels | *Shield Charge* (3 s): dash 3.5 tiles; foes along the way are pushed aside and stunned 1 s |
| Grunt | **Cleave** (wide 160° swing, slower, harder) | *Bloodlust*: each kill +1% attack speed for 5 s, up to +30% | *Leap Smash* (5 s): leap up to 5 tiles to the target, untouchable in the air; lands for 30 + 3/level in 1.6 tiles |
| Elven Archer | Arrows (+1 arrow at levels 5 and 10) | *Eagle Eye*: arrows +3% damage per tile to the target; 90 health | *Tumble* (3 s): roll 3 tiles and fire 5 arrows back where you came from |
| Troll Axethrower | Throwing Axes | *Ricochet*: axes bounce once more and each bounce hits 15% harder; regenerates 2/s below half health | *Berserk* (12 s): 4 s of +50% attack and move speed |
| Knight | **Lance** (thrust 3.2 tiles ahead, pierces) | *Momentum*: keep moving to build up to +50% damage over 3 s; stopping loses it | *Charge* (6 s): dash 6 tiles, untouchable, hurting all in the path 25 + 4/level |
| Ogre | **Club** (slow, big area, huge damage, knockback) | *Ogre Hide*: +60 health, +2 max health per level | *Ground Slam* (6 s): shockwave 2.5 tiles around, 40 + 4/level, knockback |
| Mage | Chain Lightning | *Arcane Power*: spells (fireball, lightning, blizzard, death coil) +2% damage per level; 80 health | *Blink* (2.5 s): teleport up to 6 tiles to the target |
| Death Knight | Death Coil | *Unholy*: heals 1 per kill; every 15 kills a skeleton rises and fights for 15 s | *Death and Decay* (8 s): rotting ground at the target, 2 tiles, 12 + 2/level every 0.4 s for 4 s |

Cleave, Lance and Club are signature weapons: only their hero is offered them. Chain Lightning and Blizzard join everyone's level-up pool once unlocked (the Mage always has Chain Lightning). Human heroes fight the Horde (the Footman's foes), orc heroes the Alliance (the Grunt's).

- [ ] **Step 1: Write the failing test** `tests/surv_hero_test.lua`: every hero exists with a WC2 unit and starts with its weapon; each signature weapon and the two spells hurt a grunt; each Space ability does its thing (Shield Charge stuns, Leap Smash lands and hurts, Tumble fires arrows, Berserk speeds up, Charge moves 6 tiles and hurts, Ground Slam hurts around, Blink teleports, Death and Decay hurts at the target) and then waits for its cooldown; each passive works (block, Bloodlust stacks, Eagle Eye range bonus, extra bounce, Momentum builds, Ogre health grows on level-up, Arcane Power, a skeleton rises after 15 kills); a locked skill is never offered and an unlocked one can be; locked item bases don't drop.
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it** → PASS; earlier tests pass (update `surv_data_test.lua`: the Grunt now starts with Cleave).
- [ ] **Step 5: Commit** — `feat(survivors): eight distinct heroes`.

### Task 4: Town tabs, level-up buttons, unlock announcements

**Files:** Modify `build/ui_town.lua`, `build/ui_survivors.lua`; test `tests/surv_town3_ui_test.lua`.

**Interfaces:** Consumes Tasks 1–3. Produces `ns.Debug.town()` additions: `tabs.talents`, `tabs.challenges`, `talentNodes[id]` (buttons with `.fn`), `refund`, `challengeRows`, `heroes[id]` for all eight (locked ones have `.locked = true`); `ns.Debug.surv()` additions: `levelup.reroll`, `levelup.banish[i]`, `ended.unlocks` (text).

- **Hero picker**: the two hero buttons become a row of eight small portrait buttons (WC2 unit icons in `IconSlot`s) across the top-left of the Equipment tab; locked ones are darkened with a lock badge; clicking a locked one shows its challenge in the tooltip area instead of selecting it.
- **Talents tab**: three columns (Might, Arcane, Survival), four rows each, every node an `IconSlot` with its rank (`2/5`) and cost under it; hover/click shows name, description, next rank's effect and cost; click buys (disabled with the reason — "Locked", "Max", "Not enough gold"); *Refund all (10% fee)* button with a confirm-on-second-click like the save dialog. Icons from the sheet (e.g. `icon-sword2`, `icon-human-shield1`, `icon-runes`, `icon-holy-vision`, `icon-heal`, ...).
- **Challenges tab**: ten rows — name, description, progress bar (WC2 status-bar look) with `cur / goal`, and the reward (hero icon / skill icon / item icon) with "Unlocked" when done.
- **Level-up panel**: *Reroll (n)* button and a small *Banish* button under each card, both disabled at 0 (keys: R, and Shift+1–3).
- **Results screen**: after banking, `S.RecordRun`; each completed challenge listed ("Unlocked: Elven Archer!") in the results body, with the reward's icon.

- [ ] **Step 1: Write the failing test** `tests/surv_town3_ui_test.lua` (same harness as `surv_town_ui_test.lua`):
```lua
open the town; check(count of town().heroes == 8, "eight hero buttons")
check(town().heroes.archer.locked, "the archer starts locked")
town().heroes.archer.fn(); check(S.Profile().hero ~= "archer", "a locked hero can't be picked")
S.Profile().hero = "mage"; reopen the town; check(S.Profile().hero == "footman", "a saved locked hero falls back to the footman")
town().tabs.talents.fn(); S.Profile().gold = 1000; town().talentNodes.blades.fn()
check(S.Profile().talents.blades == 1, "clicking a talent buys a rank")
town().refund.fn(); town().refund.fn(); check(next(S.Profile().talents) == nil, "Refund (clicked twice) clears the tree")
town().tabs.challenges.fn(); check(#town().challengeRows == 10, "ten challenges with progress")
-- level-up buttons
buy rethink and banish ranks; start a run; S.GainXP(run, 5); advance
check(surv().levelup.reroll:IsShown() and not surv().levelup.reroll.disabled, "Reroll is offered")
surv().levelup.reroll.fn(); check(surv().levelup.reroll.disabled, "and disabled once used")
-- results announce unlocks
run.t = 320; abandon; check(surv().ended.unlocks.text:find("Elven Archer"), "the results screen announces the archer")
back to town; check(not town().heroes.archer.locked, "and the archer is now unlocked in town")
mock.dump("/tmp/surv_talents.json") (taken on the talents tab before the run)
print("ALL SURVIVORS TOWN 3 UI CHECKS PASSED")
```
(Prose lines follow the existing UI tests' helpers: `D.town()`, `D.surv()`, the menu-item lookup, `mock.advance`.)
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement**; render the talents, challenges and hero-picker screens and the results with an unlock, and look at them.
- [ ] **Step 4: Run it** → PASS; `surv_town_ui_test.lua` and `surv_ui_test.lua` updated if the hero buttons moved, and PASS.
- [ ] **Step 5: Commit** — `feat(survivors): talents and challenges in town, rerolls and banishes, unlock announcements`.

### Task 5: Balance pass, README, release

**Files:** Modify `Survivors/Data.lua` / `Talents.lua` numbers if needed, `README.md`; test `tests/surv_run_test.lua`.

- [ ] **Step 1: Extend** `surv_run_test.lua`: add one run each for the six new heroes (scripted player), printing time survived; check each survives past 4:00 and none wins as an invulnerable-free simple player (no hero is broken in either direction). Add a run with a fully bought tree (all talents) for the Footman: check it survives longer than without talents.
- [ ] **Step 2: Run and tune** hero passives / talent numbers until it passes.
- [ ] **Step 3: Run** every Survivors test and the older suite (`/tmp/runall.sh`, compare with the last results) → identical.
- [ ] **Step 4: Document** talents, challenges and the new heroes in the README's Survivors section.
- [ ] **Step 5: Commit, fetch, rebase, push** — `feat(survivors): phase 3 — talents, challenges and new heroes`.
