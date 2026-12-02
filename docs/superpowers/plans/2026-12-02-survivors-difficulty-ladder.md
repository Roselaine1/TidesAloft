# Survivors: Difficulty Ladder (Release 1 of 3) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Six selectable difficulty tiers, each adding a mechanic on top of the ones below, unlocked by winning the tier below, paying more gold and better loot — up to a new Legendary rarity.

**Architecture:** Tier data and the profile-side rules (unlocks, gold multiplier, recording wins) live in a new `Survivors/Tiers.lua`. The run gets the tier as a fifth `NewRun` argument and every mechanic reads `R.tier` (a number 1–6) in the existing sim code: spawning, elites, dangers, healing and the end check. The town gets a tier picker next to Start Run; the arena draws cursed ground and a boss bar.

**Tech Stack:** WoW: Forever Lua 5.1; headless tests with `/home/claude/lua51`, `tests/surv_common.lua`, `tests/wow_mock.lua`, `/tmp/alldata.lua`; UI parts in `/home/claude/build` assembled by `assemble_ui.py`; `/home/claude/mirror.sh` copies source into the repo `/home/claude/tidesaloft`.

**Spec:** `docs/superpowers/specs/2026-12-02-survivors-difficulty-talents-design.md`, Part 1. Earlier plans: phases 1–3 in this folder.

## Global Constraints

- Read `CLAUDE.md`: nothing that runs on its own or downloads code; fetch and rebase before pushing; never force-push; the release workflow bumps versions; `[skip release]` for docs-only commits.
- Lua 5.1, no goto, ~200 locals per function, no `math.randomseed` in WoW.
- "Each tier includes every mechanic of the tiers below it."
- Tier table (Enemy HP ×, Spawn rate ×, Gold ×): Normal 1.0/1.0/1.0, Veteran 1.3/1.1/1.3, Champion 1.7/1.2/1.6, Warlord 2.2/1.3/2.0, Nightmare 2.8/1.4/2.5, Doom 3.5/1.5/3.0. Numbers are starting values; release 3 tunes them.
- "Normal is open; each tier unlocks on the first win of the tier below (any hero)."
- "A run two or more tiers below your highest won tier pays half gold."
- "Legendary rarity above Epic: drops from Champion up only." The shop never sells Legendary.
- The hero can always outrun enemies: enemy speed never exceeds 95% of the hero's base speed.
- New art is original or a recolour of existing textures (`telegraph.tga`); no converted WC2 files in the repo.
- Old profiles must load (repair on load, existing `S.Profile` pattern). Wins must be recorded per (hero, tier) now, because release 2 awards talent points from them.

## Review Focus

1. **An old profile or a bad saved tier** (no `tierWins`, `tier = 9`, or `tier = 4` with only Normal won) → loads as tier 1 with an empty win table; nothing else changes. *Test in Task 1.*
2. **Doom at 15:00** → reaching 15:00 is not a win; the run continues until the boss dies (victory) or the hero dies (defeat), even when both happen in the same step (the hero's death wins: defeat). *Test in Task 3.*
3. **Legendary items through save, shop and UI** → an `r = 5` item survives profile repair in stash and equipment, sells for its price, describes itself, gets an orange border; restocking the shop never produces one, even with Merchant's Favour rank 2. *Test in Task 1 (data) and Task 4 (UI).*
4. **Healing on Nightmare** → every heal (regen, level-up heal card, Troll regen, Death Knight kill-heal, Second Wind) is halved, never negative, never above max HP; Second Wind still revives. *Test in Task 3.*
5. **Cursed ground with i-frames and god mode** → drain ignores i-frames (it's a slow drain, not a hit) but respects `R.god` and the dash's `safe` window; it can't drain below 0 or trigger twice the death handling. *Test in Task 2.*

---

### Task 1: Tier data, unlocks, rewards and Legendary rarity

**Files:**
- Create: `TidesAloft/Survivors/Tiers.lua`
- Modify: `TidesAloft/TidesAloft.toc` (load `Survivors\Tiers.lua` after `Talents.lua`, before `Sim.lua`), `tests/surv_common.lua` (same order), `Survivors/Items.lua` (`I.RARITY[5]`, `ChestRarity`), `Survivors/Profile.lua` (repair, `Bank`)
- Test: `tests/surv_tier_test.lua` (new)

**Interfaces:**
- Produces:
  - `S.TIERS` — array of `{id, name, hpMul, spawnMul, goldMul, desc}` for ids `normal, veteran, champion, warlord, nightmare, doom`; `S.TIER_COUNT = 6`.
  - `S.TierUnlocked(P, n) -> bool` — true for `n == 1`, or when any hero has won tier `n - 1`.
  - `S.BestTier(P) -> number` — highest tier won by any hero, 0 if none.
  - `S.TierGoldMul(P, n) -> number` — `S.TIERS[n].goldMul`, halved when `n <= S.BestTier(P) - 2`.
  - `S.RecordTierWin(P, heroKind, n) -> firstWin:bool, unlocked:number|nil` — sets `P.tierWins[heroKind][n] = true`; `unlocked` is the tier this win opened (if it was locked before).
  - `I.ChestRarity(minute, rng, tier) -> 1..5`.
  - Profile fields: `P.tierWins = {[heroKind] = {[n] = true}}`, `P.tier` (last picked, valid and unlocked, default 1).
  - `S.Bank(P, R)`: `rep.tierMul`, `rep.firstWin`, `rep.tierUnlocked`, gold kept × `S.TierGoldMul(P, R.tier or 1)` (computed *before* recording this run's win).

- [ ] **Step 1: Write the failing tests** in `tests/surv_tier_test.lua`

```lua
local ns, check = dofile("/home/claude/tests/surv_common.lua")
local S, I = ns.SURV, ns.SURV.ITEMS
TidesAloftDB = {surv = {gold = 50, tier = 9}}            -- old profile with a bad tier
local P = S.Profile()
check(P.tier == 1 and type(P.tierWins) == "table", "old profile: tier 1, empty wins")
check(#S.TIERS == 6 and S.TIERS[6].id == "doom" and S.TIERS[3].hpMul == 1.7, "six tiers with the spec's numbers")
check(S.TierUnlocked(P, 1) and not S.TierUnlocked(P, 2), "only Normal is open at first")
local first, opened = S.RecordTierWin(P, "grunt", 1)
check(first and opened == 2 and S.TierUnlocked(P, 2) and not S.TierUnlocked(P, 3), "a Normal win (any hero) opens Veteran")
check(not (S.RecordTierWin(P, "grunt", 1)), "the same win twice is not a first win")
P.tierWins.footman = {[4] = true}
check(S.BestTier(P) == 4 and S.TierGoldMul(P, 2) == 0.65 and S.TierGoldMul(P, 3) == 1.6, "two or more below best pays half")
TidesAloftDB = {surv = {tier = 4, tierWins = {grunt = {[1] = true}}}}
check(S.Profile().tier == 1, "a saved tier that is locked falls back to Normal")
-- Legendary
check(I.RARITY[5].name == "Legendary" and I.RARITY[5].affixes == 4, "Legendary rarity")
local seen = {}
for i = 1, 4000 do seen[I.ChestRarity(14, math.random, 2)] = true end
check(not seen[5], "no Legendary below Champion")
local n5 = 0
for i = 1, 4000 do if I.ChestRarity(14, math.random, 6) == 5 then n5 = n5 + 1 end end
check(n5 > 40, "Legendary drops on Doom (" .. n5 .. ")")
local avg = function(t) local s = 0 for i = 1, 2000 do s = s + I.ChestRarity(5, math.random, t) end return s / 2000 end
check(avg(4) > avg(1) + 0.4, "higher tiers drop rarer chests")
local leg = I.Roll("sword", 5, math.random)
TidesAloftDB = {surv = {stash = {leg}, equipped = {weapon = I.Roll("sword", 5, math.random)}}}
P = S.Profile()
check(#P.stash == 1 and P.equipped.weapon and I.Price(leg) >= 1000, "Legendary survives repair and has a price")
P.talents = {merchant = 2}
for i = 1, 50 do S.RestockShop(P); for _, it in ipairs(P.shop) do check(it.r <= 4, "the shop never sells Legendary") end end
-- banking
TidesAloftDB = {surv = {}}; P = S.Profile()
local R = S.NewRun("grunt", 1, nil, P, 1); R.over, R.goldFound = "victory", 100
local rep = S.Bank(P, R)
check(rep.goldKept == 100 and rep.firstWin and rep.tierUnlocked == 2 and P.tierWins.grunt[1], "a first Normal win banks and unlocks Veteran")
R = S.NewRun("grunt", 2, nil, P, 2); R.over, R.goldFound = "defeat", 100
rep = S.Bank(P, R)
check(rep.goldKept == math.floor(100 * 0.25 * 1.3) and not rep.firstWin, "a loss keeps its share times the tier multiplier")
print("ALL SURVIVORS TIER CHECKS PASSED")
```

- [ ] **Step 2: Run it to see it fail**
Run: `cd /home/claude/tests && /home/claude/lua51 surv_tier_test.lua`
Expected: FAIL (`S.TIERS` is nil / `S.Profile().tier` nil).

- [ ] **Step 3: Implement**
  - `Tiers.lua` with the table and functions above. `desc` (one line each, shown in the picker): Normal "The arena as you know it." / Veteran "Elites come in packs, and every pack makes the horde faster." / Champion "Cursed ground drains you; catapults fire more often." / Warlord "A warlord joins the fight every three minutes." / Nightmare "Healing is halved and the dead explode." / Doom "Survive to 15:00, then kill the final boss."
  - `I.RARITY[5] = {name = "Legendary", color = {1, 0.5, 0}, affixes = 4, price = 1000, mult = 2.6}`.
  - `ChestRarity(minute, rng, tier)`: tier defaults to 1; add `8 * (tier - 1)` to the existing shift (cap 54); the fifth weight is 0 below tier 3, else `1 + 1.5 * (tier - 3) + shift * 0.05`.
  - `Profile.lua` repair: `P.tierWins` (table of tables of `true`, drop anything else), `P.tier` (number 1–6 and `S.TierUnlocked`, else 1). `RestockShop` caps rarity at 4.
  - `NewRun(heroKind, seed, gearItems, P, tier)`: `R.tier = tier` clamped to 1–6 (default 1), `R.T = S.TIERS[R.tier]`. Nothing else in the sim yet.
  - `Bank`: `rep.tierMul = S.TierGoldMul(P, R.tier or 1)`; `goldKept` (won: goldFound; lost: share) multiplied by `tierMul` and floored; then on victory `rep.firstWin, rep.tierUnlocked = S.RecordTierWin(P, R.heroKind, R.tier or 1)`.

- [ ] **Step 4: Run the tier test and every Survivors test**
Run: `cd /home/claude/tests && for t in surv_tier surv_data surv_items surv_profile surv_loot surv_challenge surv_talent; do /home/claude/lua51 ${t}_test.lua | tail -1; done`
Expected: every line `ALL SURVIVORS ... CHECKS PASSED`.

- [ ] **Step 5: Commit** — `/home/claude/mirror.sh`, then in the repo: `git add -A Survivors TidesAloft.toc && git commit -m "feat(survivors): difficulty tiers, unlocks, tier gold and Legendary rarity"` (attribution lines).

---

### Task 2: Tier scaling, Veteran and Champion

**Files:**
- Modify: `Survivors/Sim.lua` (`SpawnWave`, `S.Spawn`, `S.SpawnElite`, `Step`, new zones)
- Test: `tests/surv_tier_test.lua` (append a "sim" section before the final print)

**Interfaces:**
- Consumes: `R.tier`, `R.T` (Task 1).
- Produces:
  - Every spawn's HP × `R.T.hpMul`; wave rate × `R.T.spawnMul`.
  - `R.foeSpeed` (starts 1): on tier ≥ 2, each elite *pack* adds 0.04. `S.Spawn` sets `e.speed = min(base * R.foeSpeed, R.hero.speed * 0.95)` where `base` is today's speed before its 0.8 cap; on a new pack, living enemies get the same rule.
  - Tier ≥ 2: `S.SpawnElite(R)` spawns 3 elites at angles 120° apart; returns the first.
  - `R.zones` — array of `{x, y, r = 2, t, life = 12, dps}`; tier ≥ 3: one every 20 s from 1:00, centred within 6 tiles of the hero, `dps = 4 + 0.5 * minute`; zones do no damage for their first 1.5 s (fade-in).
  - Tier ≥ 3: barrage gaps 22–30 s instead of `S.BARRAGE.gapMin/gapMax`.

- [ ] **Step 1: Write the failing tests**

```lua
local function run(R, sec) for _ = 1, math.floor(sec / 0.05 + 0.5) do S.Tick(R, 0.05) end end
local function maxhpOf(R) local e = S.Spawn(R, "peon", R.hero.x + 9, R.hero.y); return e.maxhp end
local n1, n3 = S.NewRun("grunt", 3, nil, nil, 1), S.NewRun("grunt", 3, nil, nil, 3)
check(math.abs(maxhpOf(n3) - maxhpOf(n1) * 1.7) <= 1, "Champion enemies have 1.7x health")
n1.god, n3.god = true, true; run(n1, 30); run(n3, 30)
check(n3.kills + #n3.ents > n1.kills + #n1.ents, "higher tiers spawn faster")
local v = S.NewRun("grunt", 4, nil, nil, 2); local c0 = #v.ents
S.SpawnElite(v)
local el = 0 for _, e in ipairs(v.ents) do if e.elite then el = el + 1 end end
check(el == 3 and math.abs(v.foeSpeed - 1.04) < 1e-9, "Veteran elites come in threes and speed the horde up")
for _ = 1, 40 do S.SpawnElite(v) end
local fast = 0 for _, e in ipairs(v.ents) do if e.speed > v.hero.speed * 0.95 + 1e-9 then fast = fast + 1 end end
check(fast == 0, "enemies never outrun the hero")
local c = S.NewRun("grunt", 5, nil, nil, 3); c.t = 59.9; run(c, 21)
check(#c.zones >= 1, "Champion: cursed ground appears")
local z = c.zones[1]; z.t = 2; c.hero.x, c.hero.y = z.x, z.y; local hp = c.hero.hp
c.hero.safe = 0; run(c, 1)
check(c.hero.hp < hp, "standing in cursed ground drains health, i-frames or not")
c.god = true; hp = c.hero.hp; run(c, 1); check(c.hero.hp >= hp, "god mode ignores cursed ground")
c.god = false; c.hero.hp = 0.1; c.hero.x, c.hero.y = z.x, z.y; run(c, 1)
check(c.hero.hp == 0 and c.over == "defeat", "drain can kill but not below zero")
local b = S.NewRun("grunt", 6, nil, nil, 3); b.nextBarrage = 0; run(b, 0.1)
check(b.nextBarrage - b.t <= 30 and b.nextBarrage - b.t >= 22 - 0.1, "Champion barrages come every 22-30 s")
```

- [ ] **Step 2: Run to see it fail** — `/home/claude/lua51 surv_tier_test.lua`; Expected: FAIL at "Champion enemies have 1.7x health".
- [ ] **Step 3: Implement** in `Sim.lua` as the Interfaces block says. Zone drain runs in `Step` after `MoveHero`: if not `R.god` and `(h.safe or 0) <= R.t` and the hero is inside an active zone, `h.hp = max(0, h.hp - dps * dt)`. Expired zones are removed. Normal (tier 1) behaviour must not change: every new rule is gated on `R.tier`.
- [ ] **Step 4: Run all Survivors sim tests** — `for t in surv_tier surv_data surv_move surv_combat surv_level surv_danger surv_loot surv_hero; do ...; done` and `surv_run_test.lua > /tmp/run_t2.txt` — Expected: all PASSED (the run test plays Normal, which must be unchanged).
- [ ] **Step 5: Commit** — `feat(survivors): tier scaling, Veteran elite packs, Champion cursed ground`.

---

### Task 3: Warlord, Nightmare and Doom

**Files:**
- Modify: `Survivors/Sim.lua` (new `S.SpawnBoss`, `S.Heal`, `Hurt`, `MoveEnemies`, `CheckEnd`, `SpawnWave`, `Step`), `Survivors/Heroes.lua` (heals go through `S.Heal`)
- Test: `tests/surv_tier_test.lua` (append)

**Interfaces:**
- Consumes: Task 1–2 fields.
- Produces:
  - `S.Heal(R, n)` — the only way HP goes up during a run: `n × (R.tier >= 5 and 0.5 or 1)`, ignored when `n <= 0` or the hero is dead, clamped to max HP. Used by: regen (both places in `MoveHero`), the heal card, Ricochet regen, Unholy kill-heal, Second Wind (half of max HP, then halved on Nightmare; still at least 1 HP).
  - `S.SpawnBoss(R, kind) -> e` with `kind` `"mini"` or `"final"`: the wave's toughest unit at the spawn ring, `e.elite = true`, `e.boss = kind`, `e.size = 1.5` (mini) / `2.0` (final). HP: mini = wave hpMul × `S.ELITE.hpMul` × 4 × `R.T.hpMul`; final = wave hpMul × `S.ELITE.hpMul` × 20 × `R.T.hpMul`. Bosses slam: every 5 s within 3 tiles, `S.Danger` radius 2.2, delay 1.2, damage `25 + 2 * minute`; the final boss also calls `S.Barrage(R)` every 15 s.
  - Tier ≥ 4: mini-bosses at 180, 360, 540, 720 s (`R.nextBoss`); a dead boss drops its chest as elites do.
  - Tier ≥ 5: when a non-boss enemy dies, 1 in 6 leaves `S.Danger(x, y, 1.2, 1.0, 8 + minute, 0, "burst")`.
  - Tier 6: at `S.RUNTIME` the final boss spawns once (`R.finalBoss`); `CheckEnd` gives victory on tier 6 only when `R.finalBoss` is dead; defeat is checked first. Past `S.RUNTIME`, `SpawnWave` uses the last wave with `perSecond` and `hpMul` × `1.1 ^ (minutes past 15)`.
  - `S.OnBoss(R, e)` hook (nil-safe), called when any boss spawns, for the UI toast.

- [ ] **Step 1: Write the failing tests**

```lua
local w = S.NewRun("grunt", 7, nil, nil, 4); w.god = true; w.t = 179; run(w, 1.5)
local boss; for _, e in ipairs(w.ents) do if e.boss == "mini" then boss = e end end
check(boss and boss.elite and boss.size == 1.5, "Warlord: a mini-boss at 3:00")
local wn = S.NewRun("grunt", 7, nil, nil, 3); wn.god = true; wn.t = 179; run(wn, 1.5)
local none = true for _, e in ipairs(wn.ents) do if e.boss then none = false end end
check(none, "no mini-bosses below Warlord")
S.Hurt(w, boss, 1e9); local chest = false
for _, p in ipairs(w.pickups) do if p.kind == "chest" then chest = true end end
check(chest, "a dead mini-boss drops a chest")
for _, tier in ipairs({1, 5}) do
  local h = S.NewRun("axethrower", 8, nil, nil, tier); h.hero.hp = 10
  S.Heal(h, 10); check(h.hero.hp == (tier == 5 and 15 or 20), "Nightmare halves healing (tier " .. tier .. ")")
  S.Heal(h, -5); check(h.hero.hp == (tier == 5 and 15 or 20), "negative heals do nothing")
  S.Heal(h, 1e6); check(h.hero.hp == h.hero.maxhp, "heals stop at max health")
end
local sw = S.NewRun("grunt", 9, nil, nil, 5); sw.secondWind = true; sw.hero.hp = 0; S.Tick(sw, 0.05)
check(not sw.over and sw.hero.hp == math.max(1, math.floor(sw.hero.maxhp * 0.5 * 0.5)), "Second Wind still revives on Nightmare, at a quarter")
local nb = S.NewRun("grunt", 10, nil, nil, 5); local d0 = #nb.dangers
for i = 1, 60 do S.Hurt(nb, S.Spawn(nb, "peon", nb.hero.x + 9, nb.hero.y + i * 0.05), 1e6) end
check(#nb.dangers - d0 >= 3, "Nightmare: some of the dead explode")
local dm = S.NewRun("grunt", 11, nil, nil, 6); dm.god = true; dm.t = S.RUNTIME - 0.5; run(dm, 1)
check(not dm.over and dm.finalBoss and dm.finalBoss.boss == "final", "Doom: 15:00 brings the final boss, not a win")
run(dm, 60); check(not dm.over, "Doom: the run goes on while the boss lives")
S.Hurt(dm, dm.finalBoss, 1e12); S.Tick(dm, 0.05)
check(dm.over == "victory", "Doom: killing the final boss wins")
local both = S.NewRun("grunt", 12, nil, nil, 6); both.t = S.RUNTIME + 1; both.finalBoss = S.SpawnBoss(both, "final")
both.finalBoss.dead = true; both.hero.hp = 0; S.Tick(both, 0.05)
check(both.over == "defeat", "Doom: dying in the same step as the boss is a defeat")
local nm = S.NewRun("grunt", 13, nil, nil, 1); nm.t = S.RUNTIME - 0.1; nm.god = true; run(nm, 0.5)
check(nm.over == "victory", "Normal still wins at 15:00")
print("ALL SURVIVORS TIER CHECKS PASSED")
```
(Remove the earlier final `print` so the file ends here.)

- [ ] **Step 2: Run to see it fail** — Expected: FAIL at "Warlord: a mini-boss at 3:00".
- [ ] **Step 3: Implement** as the Interfaces block says; replace every direct HP increase in `Sim.lua` and `Heroes.lua` with `S.Heal` (`grep -n "hp + \|hp = min" Sim.lua Heroes.lua` must then list only `S.Heal` itself and Ogre Hide's max-HP growth).
- [ ] **Step 4: Run every Survivors sim test plus the run test** — Expected: all PASSED, Normal run results unchanged.
- [ ] **Step 5: Commit** — `feat(survivors): Warlord mini-bosses, Nightmare withering and death bursts, Doom final boss`.

---

### Task 4: Tier picker, arena visuals and README

**Files:**
- Modify: `build/ui_town.lua` (picker next to Start Run), `build/ui_survivors.lua` (`S.Start`, HUD, zones, boss bar, toasts, results), `TidesAloft/README.md`; rebuild `UI.lua` with `python3 -I assemble_ui.py`
- Test: `tests/surv_town_ui_test.lua`, `tests/surv_ui_test.lua` (append)

**Interfaces:**
- Consumes: `S.TIERS`, `S.TierUnlocked`, `P.tier`, `R.zones`, `e.boss`, `S.OnBoss`, `rep.tierMul/firstWin/tierUnlocked`.
- Produces:
  - Town: `town.tierPrev`, `town.tierNext` (arrow buttons), `town.tierText` (tier name + desc), `town.tierLock` ("Win <name> to unlock <next>" when the next tier is locked). Arrows step through unlocked tiers only and save `P.tier`.
  - `S.Start(heroKind)` passes `P.tier` to `NewRun`.
  - HUD: `hud.lvltext` reads `Level N · <Tier>` above Normal (Normal shows just `Level N`); a boss bar (`hud.bossbar`, a stone-skinned bar at the top of the stage, the boss's name and HP) while a boss lives; toast "A warlord approaches!" / "The final boss!" on `S.OnBoss`.
  - Field: zones drawn with `telegraph.tga` tinted `(0.55, 0.15, 0.75, 0.45)`, alpha fading in over their first 1.5 s; bosses drawn at `e.size` like elites.
  - Results: a line "<Tier> · gold ×<mul>"; on a first win "First <Tier> win!"; on `tierUnlocked` "<Name> unlocked!".
  - Legendary items: orange name and border everywhere items show (existing code reads `I.RARITY[r].color`; check nothing assumes `r <= 4`).

- [ ] **Step 1: Write the failing UI checks** — in `surv_town_ui_test.lua`: with a profile that has won Normal and Veteran, `town.tierNext` moves `P.tier` 1 → 2 → 3 and stops at 3; `town.tierLock` text contains "Win Champion"; clicking Start Run creates a run with `R.tier == 3`. In `surv_ui_test.lua`: on a tier-3 run with a zone, the field shows a texture with the zone tint; a spawned mini-boss shows `hud.bossbar`; HUD text contains "Champion"; a Legendary item in a results list renders without error with colour `{1, 0.5, 0}`.
- [ ] **Step 2: Run to see them fail** — `/home/claude/lua51 surv_town_ui_test.lua /tmp/alldata.lua /tmp/empty.lua`; Expected: FAIL (no `town.tierNext`).
- [ ] **Step 3: Implement** in the WC2 style already used (Btn, NewText, stone panels; no plain boxes). README: a "Difficulty" section under Survivors with the six tiers and one line each, and Legendary in the items line.
- [ ] **Step 4: Run all three UI tests and the full Survivors suite; render** the town and a Champion arena with `tests/render_ui.py` and look at both PNGs.
Expected: all PASSED; picker and zone visible, nothing overlapping.
- [ ] **Step 5: Commit** — `feat(survivors): tier picker, cursed ground and boss bar visuals`.

---

### Task 5: Ladder check and release

**Files:**
- Modify: `tests/surv_run_test.lua` (tier section)
- Test: same

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Add the ladder checks** to `surv_run_test.lua`, using its `Play` bot with no talents and no gear, Footman, seeds 1–3, median survival per tier:
  - survival drops (or holds within 30 s) from each tier to the next;
  - Doom is not won by the bot on any seed;
  - no step exceeds 6 ms with a mini-boss and zones on the field (reuse the existing timing check on a Warlord run with `R.god`).
- [ ] **Step 2: Run them** — `/home/claude/lua51 surv_run_test.lua > /tmp/run_ladder.txt; tail -12 /tmp/run_ladder.txt`. Expected: `ALL SURVIVORS RUN CHECKS PASSED`. If a tier is easier than the one below, adjust that tier's starting numbers and ledger it as a ruling (release 3 does the real tuning).
- [ ] **Step 3: Commit, fetch, rebase, push** — `/home/claude/mirror.sh`; commit `feat(survivors): difficulty ladder — six tiers`; `git fetch origin main && git rebase FETCH_HEAD && git push` (never force); confirm the release with `gh api repos/Roselaine1/TidesAloft/releases/latest --jq .name`.
