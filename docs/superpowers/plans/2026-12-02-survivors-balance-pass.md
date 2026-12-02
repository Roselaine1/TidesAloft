# Survivors: Balance Pass (Release 3 of 3) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tune tiers, heroes and talents so that every tier is a challenge for the power it's meant for, low tiers get comfortable only at full power, and Doom beats a careless player even at full talents with the best gear.

**Architecture:** A better scripted player (it uses its Space ability and dashes out of danger) and a balance harness that runs hero × tier × power level in parallel processes and prints medians. Tuning changes numbers only: tier multipliers and mechanic strengths in `Tiers.lua`/`Sim.lua`, boss health, hero kits in `Data.lua`/`Heroes.lua`/`Skills.lua`, and talent values in `Talents.lua`. A slow `surv_balance_test.lua` pins the bars so later changes can't silently break them.

**Tech Stack:** as releases 1–2 (`/home/claude/lua51`, `tests/surv_common.lua`, `/home/claude/mirror.sh`).

**Spec:** `docs/superpowers/specs/2026-12-02-survivors-difficulty-talents-design.md`, Part 3 and the anti-goals.

## Global Constraints

- Read `CLAUDE.md`: nothing that runs on its own or downloads code; fetch and rebase before pushing; never force-push.
- "Challenge at every point": "Any tier that a maxed player wins without paying attention, other than tiers two or more below their highest win" is a failure.
- "A talent that is strictly best for every hero" is a failure.
- "Doom at max power with the best gear: the scripted player (who dodges but doesn't play well) loses. A good human should be able to win."
- Numbers change; mechanics, talent names and the tree's shape don't (no new systems in this release).

## Power levels and bars

Power levels used everywhere below:

| Level | Talent points | Gear |
|---|---|---|
| P0 | 0 | none |
| P1 | 15 | 6 rare items |
| P2 | 35 | 6 epic items |
| P3 | 61 | 6 legendary items with the best affixes for the hero |

Each tier is *meant* for a power level: Normal P0, Veteran P1, Champion P1–P2, Warlord P2, Nightmare P2–P3, Doom P3.

Bars (median of 3 seeds, scripted player, every hero):

1. **Normal at P0:** survives at least 6:00. **Normal at P3:** wins.
2. **Each tier at its meant power:** median survival is at least 8:00 (the last third of a run starts at 10:00; 8:00 for the weakest hero allows for the bot) and the bot wins on at most 1 of 3 seeds.
3. **Ordering:** at the same power, each tier's median is at most the tier below's + 30 s.
4. **Doom at P3:** the bot never wins; median survival at least 12:00 (it gets close).
5. **Heroes:** at P0 Normal and at P3 Doom, no hero's median is more than 1.5× another's.
6. **Builds:** for three hero-fit builds per hero (damage, defence, utility), the best build differs between at least two heroes; no single talent is in every hero's best build.

## Review Focus

1. **The bot plays better, so old bars move** → `surv_run_test` and `surv_ladder_test` still pass with the new bot; their thresholds change only with a ledgered ruling. *Task 1.*
2. **A tuning change leaks into Normal at P0** (e.g. a tier multiplier applied on tier 1) → Normal P0 numbers are re-measured after every tuning round, not just at the end. *Task 3.*
3. **Legendary gear stats stack past the caps** (cooldown floor 0.4, speed) → P3 runs never show `cdMul < 0.4` or enemy speed above 95% of the hero. *Task 2.*
4. **The harness lies** (a crashed child process counts as a fast death) → the harness fails loudly when a run errors or a result line is missing. *Task 2.*
5. **The ability AI cheats** (uses abilities while on cooldown or paused) → the bot calls only `S.Ability`, which already refuses; a check counts uses ≤ run time / cooldown. *Task 1.*

---

### Task 1: A scripted player that uses its kit

**Files:** Modify `tests/surv_run_test.lua` (`Bot`); Test: same.

- [ ] **Step 1: Failing checks** in `surv_run_test.lua`: on a 3-minute god-mode run per hero, the bot uses its Space ability at least `floor(150 / cd) / 2` times and never more than `ceil(180 / cd) + 1` (Review Focus 5); it dashes out of a telegraph at least once in the danger-heavy Champion run.
- [ ] **Step 2: Run** — Expected: FAIL (the bot never uses abilities).
- [ ] **Step 3: Implement** in `Bot`: when the ability is ready, aim it by kind — movement abilities (`shieldcharge`, `charge`, `tumble`, `blink`, `leapsmash`) away from the densest nearby crowd when health is below 50% or a telegraph covers the hero, otherwise at the densest crowd within 6 tiles (`leapsmash`, `groundslam`, `deathdecay`), and `berserk` when 8+ foes are within 4 tiles. Keep the existing dodging.
- [ ] **Step 4: Run** `surv_run_test` and `surv_ladder_test` — Expected: PASSED; ledger any bar the better bot invalidates as a ruling with the new numbers.
- [ ] **Step 5: Commit** — tests live outside the repo; record the bot version in the ledger.

### Task 2: Balance harness

**Files:** Create `tests/surv_balance.lua` (one run set: `lua51 surv_balance.lua <hero> <tier> <P0..P3> <seeds>` → one line `RESULT hero tier power t1 t2 t3 W/L…`), `tests/surv_balance_all.sh` (runs a matrix in parallel, collects lines, fails if any line is missing or a process errored).

- [ ] **Step 1: Failing check** — `surv_balance_all.sh footman 1 P0` prints one RESULT line; a deliberately broken run (`HERO=nope`) makes the script exit non-zero (Review Focus 4).
- [ ] **Step 2: Implement.** P1–P3 builds: three hero-fit priority lists (damage / defence / utility) spent to the level's points; the "meant" build is the hero's damage list for melee heroes and utility list for ranged ones. Gear: `I.Roll(base, rarity, rng)` for each slot's best base; P3 re-rolls each legendary 50 times and keeps the one with the most of the hero's preferred stats. Assert `cdMul >= 0.4` and enemy speed caps during P3 runs (Review Focus 3).
- [ ] **Step 3: Baseline** — run the full matrix (8 heroes × 6 tiers × P0–P3 × 3 seeds) and save it as `/tmp/balance_baseline.txt`; summarise per bar in the ledger.

### Task 3: Tuning rounds

**Files:** Modify `Survivors/Tiers.lua`, `Survivors/Sim.lua` (mechanic strengths, boss health), `Survivors/Data.lua`/`Heroes.lua`/`Skills.lua` (hero outliers), `Survivors/Talents.lua` (talent values).

- [ ] **Step 1:** For each failed bar, change the smallest set of numbers that fixes it, in this order: tier multipliers → tier mechanic strengths → boss health → hero kits → talent values. Re-run only the affected cells, then Normal P0 for every hero (Review Focus 2). Ledger each round: what changed, why, before/after medians.
- [ ] **Step 2:** Stop when every bar passes, or after 8 rounds; any bar still failing then becomes a ledgered ruling with its numbers.
- [ ] **Step 3:** Run every Survivors test; fix tests whose hard-coded numbers changed (each a ledgered ruling).
- [ ] **Step 4: Commit** each round that passes the suite: `balance(survivors): <what>`.

### Task 4: Pin the bars and release

**Files:** Create `tests/surv_balance_test.lua` (runs the matrix through `surv_balance_all.sh` and checks bars 1–6), update README's tier table if multipliers changed.

- [ ] **Step 1:** Write the bar checks; run — Expected: PASSED (they were met in Task 3).
- [ ] **Step 2:** Full Survivors suite, ladder test, older suite comparison — Expected: unchanged except the ledgered rulings.
- [ ] **Step 3:** `/home/claude/mirror.sh`; commit `balance(survivors): tiers, heroes and talents`; fetch, rebase, push; confirm the release.
