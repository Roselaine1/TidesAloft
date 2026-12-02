# Survivors, Phase 2: Town, Gear, Stash and Shop — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Between runs you're in a town: equip gear from a 60-slot stash into six slots, buy from a shop that restocks every run, sell what you don't want, then start a run; runs drop gold and items (from elites' chests) that come home in full on a win, and only a quarter of the gold on a loss.

**Architecture:** Item rules are data plus pure functions (`Survivors/Items.lua`); the saved profile (gold, stash, equipped gear, shop stock) lives in `TidesAloftDB.surv` behind `Survivors/Profile.lua`; the arena sim reads equipped gear into its stat multipliers and adds elites, chests and a per-run loot bag. A new town screen (`build/ui_town.lua`) replaces the hero-pick screen, and the end-of-run screen becomes a results screen that banks the loot.

**Tech Stack:** WoW: Forever Lua 5.1 addon (same as phase 1); headless tests with `/home/claude/lua51`, `tests/wow_mock.lua`, the player's converted data in `/tmp/alldata.lua`; `tests/render_ui.py` for visual checks.

**Spec:** `docs/superpowers/specs/2026-12-01-survivors-design.md` (build-order step 2). Phase 1 plan: `docs/superpowers/plans/2026-12-01-survivors-phase1-arena.md`. Approved town mockup: the equipment screen shown 2026-12-01 (paperdoll with six slots around the hero, stash grid, tooltip with compare, Equip / Sell).

## Global Constraints

- Read `CLAUDE.md` first: no scheduled tasks or anything that downloads and runs code; fetch and rebase before pushing; never force-push; the release workflow bumps versions (don't edit `## Version`).
- Lua 5.1: no `goto`; ~200 active locals per function; WoW has no `math.randomseed`, `os`, `io` (guard or avoid).
- **Slots**: Weapon, Armor, Helm, two Trinkets, Relic (6).
- **Rarity**: common, uncommon, rare, epic (legendary is reserved for phase 4, where legendaries change how skills work).
- **Stash capped at 60 items**, items stored as short records in `TidesAloftDB` (SavedVariables).
- **Win**: all gold and items found come home. **Die** (or abandon): the run's items are lost and **25%** of its gold comes home. Gear equipped before the run is never lost.
- **Shop** stock refreshes each run.
- Art: item icons from the WC2 icon sheet for now (original item art is phase 4); any new pickup art is original, made by a script in `tools/` into `Media/Survivors/` and committed. UI dressed in WC2's own panels, buttons and fonts, like phase 1.

## Review Focus

1. **The stash is full when a won run comes home** → items that don't fit are sold automatically at their sell price, and the results screen says so; nothing is silently dropped. *Test in Task 3.*
2. **Buying with too little gold or a full stash** → the Buy button is disabled and says why; no gold is taken. *Test in Task 2 (rules) and Task 4 (button).*
3. **Selling or replacing equipped gear** → equipped items can't be sold directly; equipping over an occupied slot swaps the old item into the stash (or refuses if the stash is full). *Test in Task 2.*
4. **An old or damaged saved profile** (missing fields, unknown item kinds from a later version) → defaults fill in, unknown items are dropped rather than crashing the town screen. *Test in Task 2.*
5. **The window closes or WoW reloads in town** → gold, stash, gear and shop stock are exactly as they were (they live in SavedVariables); closing mid-run behaves as in phase 1. *Test in Task 4 (reload the addon over the same DB).*

---

## File Structure

| File | Responsibility |
|---|---|
| `Survivors/Items.lua` (create) | Item bases, rarities, affixes; rolling, prices, sell values, descriptions, summed gear stats. Pure functions, no saved state. |
| `Survivors/Profile.lua` (create) | The saved profile in `TidesAloftDB.surv`: defaults and repair, stash, equip/unequip, buy/sell, shop stock, banking a finished run. |
| `Survivors/Sim.lua` (modify) | Gear stats in `Recalc`; elites; chests and the run's loot bag (`R.found`); gold find. |
| `Survivors/Skills.lua` (modify) | Area and extra-projectile bonuses from gear. |
| `Survivors/Data.lua` (modify) | Elite and chest numbers; gold-drop tuning. |
| `build/ui_town.lua` (create) | The town screen: hero choice, equipment tab (paperdoll, stash, tooltip/compare, Equip/Unequip/Sell), shop tab, Start Run. |
| `build/ui_survivors.lua` (modify) | Results screen (gold kept, items found, Back to Town); chest pickups and elite tint in the arena. |
| `build/ui_frames.lua`, `build/assemble_ui.py` (modify) | Main-menu Survivors opens the town; add `ui_town.lua` to the build. |
| `tools/gen_pickups.py`, `Media/Survivors/pickups.tga` (modify) | Original chest pickup art (cell 5). |
| `TidesAloft.toc` (modify) | Load `Items.lua`, `Profile.lua` after `Data.lua`. |
| `tests/surv_items_test.lua`, `surv_profile_test.lua`, `surv_loot_test.lua`, `surv_town_ui_test.lua` (create) | Tests per task. |

## Shared interfaces

- Item record (saved): `{k = baseId, r = rarity (1-4), a = {{affixId, value}, ...}, id = number}`. `id` is unique within the profile.
- `S.ITEMS.BASES[baseId] = {slot, name, icon, stat, base}`; `S.ITEMS.RARITY[r] = {name, color, affixes, price}`; `S.ITEMS.AFFIX[affixId] = {name, stat, min, max, fmt}`.
- Gear stat keys (shared by items and the sim): `dmg` (fraction), `armor`, `hp`, `speed` (fraction), `cdr` (fraction), `magnet` (tiles), `regen` (HP/s), `area` (fraction), `proj` (count), `gold` (fraction).
- `S.ITEMS.Roll(baseId|nil, rarity|nil, rng) -> item`; `S.ITEMS.Stats(items) -> {stat = total}`; `S.ITEMS.Price(item) -> gold`; `S.ITEMS.SellValue(item) -> gold`; `S.ITEMS.Describe(item) -> name, lines (array of strings with ~< ~> highlights), color`.
- `S.Profile() -> P` with `P.gold`, `P.stash` (array, max 60), `P.equipped` (`{weapon=, armor=, helm=, trinket1=, trinket2=, relic=}`), `P.shop` (array of up to 6 items), `P.nextId`.
- `S.Equip(P, stashIndex) -> ok, why`; `S.Unequip(P, slotKey) -> ok, why`; `S.Sell(P, stashIndex) -> gold`; `S.Buy(P, shopIndex) -> ok, why`; `S.RestockShop(P, rng)`; `S.Bank(P, R) -> report` (`{won, goldFound, goldKept, items = {...}, autoSold = n, autoSoldGold}`).
- `S.NewRun(heroKind, seed, gear)` — `gear` is an array of equipped items (may be nil); `R.found` (array of items), `R.goldFound`.

---

### Task 1: Items — bases, rarities, affixes, prices

**Files:** Create `Survivors/Items.lua`; modify `TidesAloft.toc`; test `tests/surv_items_test.lua`.

**Interfaces:** Produces everything under `S.ITEMS` above.

Content (builder's numbers, in WC2 flavour, icons from the sheet):
- Bases (≥2 per slot; id — name, icon, base stat): weapon — `sword` *Footman's Blade* (`icon-sword1`, dmg 0.08), `axe` *Battle Axe* (`icon-battle-axe1`, dmg 0.10), `bow` *Elven Longbow* (`icon-longbow`, dmg 0.07); armor — `plate` *Iron Plate* (`icon-human-shield1`, armor 2), `mail` *Orcish Mail* (`icon-orc-shield1`, armor 2); helm — `helm` *Helm of Lordaeron* (`icon-human-shield2`, hp 15), `horned` *Horned Helm* (`icon-orc-shield2`, hp 15); trinket — `eye` *Eye of Kilrogg* (`icon-eye-of-kilrogg`, magnet 0.75), `vision` *Holy Vision Charm* (`icon-holy-vision`, speed 0.05), `token` *Gold Mine Token* (`icon-gold-mine`, gold 0.10); relic — `runestone` *Runestone* (`icon-runes`, cdr 0.05), `skull` *Skull of Gul'dan* (`icon-death-coil`, area 0.08).
- Rarities: common (white, 0 affixes, price 40), uncommon (green, 1, 90), rare (blue, 2, 200), epic (purple, 3, 450). Base stat ×1 / ×1.25 / ×1.5 / ×2 by rarity.
- Affixes (no repeats on one item): +damage 3–8%, +armor 1–3, +max HP 8–20, +move speed 3–7%, −cooldowns 3–7%, +pickup range 0.3–0.8, +regen 0.2–0.6 HP/s, +area 4–10%, +1 projectile (epic only), +gold find 5–15%.
- Price = rarity price × (1 + 0.1 × affix count); sell value = floor(price × 0.3).

- [ ] **Step 1: Write the failing test** `tests/surv_items_test.lua` (loads Rules, Survivors/Data, Items, Sim, Skills via a fresh `ns`):
```lua
local I = ns.SURV.ITEMS
local slots = {}
for id, b in pairs(I.BASES) do slots[b.slot] = (slots[b.slot] or 0) + 1; check(ns.R.icons[b.icon], id .. " has a WC2 icon") end
for _, s in ipairs({"weapon", "armor", "helm", "trinket", "relic"}) do check((slots[s] or 0) >= 2, s .. " has at least two bases") end
local rng = I.NewRng(5)
for r = 1, 4 do
  local it = I.Roll(nil, r, rng)
  check(#it.a == I.RARITY[r].affixes, I.RARITY[r].name .. " rolls " .. I.RARITY[r].affixes .. " affixes")
  local seen = {}; for _, a in ipairs(it.a) do check(not seen[a[1]], "no repeated affix"); seen[a[1]] = true
    local A = I.AFFIX[a[1]]; check(a[2] >= A.min and a[2] <= A.max, "affix value in range") end
  check(I.SellValue(it) == math.floor(I.Price(it) * 0.3), "sells for 30% of its price")
end
local a, b = I.Roll("sword", 3, I.NewRng(9)), I.Roll("sword", 3, I.NewRng(9))
check(a.a[1][1] == b.a[1][1] and a.a[1][2] == b.a[1][2], "the same seed rolls the same item")
local st = I.Stats({{k = "sword", r = 1, a = {}}, {k = "plate", r = 4, a = {{"armor", 2}}}})
check(math.abs(st.dmg - 0.08) < 1e-9 and st.armor == 2 * 2 + 2, "gear stats add up (base x rarity + affixes)")
local name, lines = I.Describe(a); check(type(name) == "string" and #lines >= 2, "items describe themselves")
print("ALL SURVIVORS ITEM CHECKS PASSED")
```
(`I.NewRng(seed)` returns a function behaving like `math.random` — a small LCG, because WoW has no `math.randomseed`.)
- [ ] **Step 2: Run it** — `cd /home/claude/tests && /home/claude/lua51 surv_items_test.lua` → FAIL (`ITEMS` nil).
- [ ] **Step 3: Implement** `Survivors/Items.lua`; add `Survivors\Items.lua` after `Survivors\Data.lua` in the `.toc`; add it to `tests/surv_common.lua`'s load list.
- [ ] **Step 4: Run it** → `ALL SURVIVORS ITEM CHECKS PASSED`; the phase-1 Survivors tests still pass.
- [ ] **Step 5: Commit** — `feat(survivors): items, rarities and affixes`.

### Task 2: The saved profile — stash, gear, shop

**Files:** Create `Survivors/Profile.lua`; modify `TidesAloft.toc`; test `tests/surv_profile_test.lua`.

**Interfaces:** Consumes Task 1. Produces `S.Profile`, `S.Equip`, `S.Unequip`, `S.Sell`, `S.Buy`, `S.RestockShop`, `S.EquippedList(P) -> array`, `S.SLOTS = {"weapon","armor","helm","trinket1","trinket2","relic"}` (trinket bases fit `trinket1` or `trinket2`; equipping picks the empty one, else `trinket1`).

New profile: 100 gold, empty stash, nothing equipped, a stocked shop (6 items: 3 common, 2 uncommon, 1 rare).

- [ ] **Step 1: Write the failing test** `tests/surv_profile_test.lua` (sets `TidesAloftDB = {}` first):
```lua
local S = ns.SURV
local P = S.Profile()
check(P.gold == 100 and #P.stash == 0 and #P.shop == 6, "a new profile starts with 100 gold and a stocked shop")
check(S.Profile() == P and TidesAloftDB.surv == P, "it is saved in TidesAloftDB.surv")
-- buy: gold and stash space
P.gold = 10; local ok, why = S.Buy(P, 1); check(not ok and why == "gold" and #P.stash == 0 and P.gold == 10, "can't buy without the gold")
P.gold = 5000; check(S.Buy(P, 1) and #P.stash == 1 and P.gold < 5000 and #P.shop == 5, "buying moves the item to the stash")
-- equip / swap / unequip
local slot = S.ITEMS.BASES[P.stash[1].k].slot
check(S.Equip(P, 1) and #P.stash == 0, "equipping takes it out of the stash")
P.stash[1] = S.ITEMS.Roll(P.equipped[slot == "trinket" and "trinket1" or slot].k, 2, S.ITEMS.NewRng(3)); P.stash[1].id = 999
check(S.Equip(P, 1) and #P.stash == 1 and P.stash[1].id ~= 999, "equipping over a slot swaps the old item into the stash")
-- selling: stash only
local g = P.gold; local v = S.ITEMS.SellValue(P.stash[1]); check(S.Sell(P, 1) == v and P.gold == g + v and #P.stash == 0, "selling pays the sell value")
-- full stash
for i = 1, 60 do P.stash[i] = S.ITEMS.Roll(nil, 1, S.ITEMS.NewRng(i)); P.stash[i].id = 1000 + i end
ok, why = S.Buy(P, 1); check(not ok and why == "full", "can't buy into a full stash")
local eqSlot = next(P.equipped); ok, why = S.Unequip(P, eqSlot); check(not ok and why == "full", "can't unequip into a full stash")
-- damaged / old profiles
TidesAloftDB.surv = {gold = 50, stash = {{k = "no-such-item", r = 2, a = {}}, {k = "sword", r = 1, a = {}}}}
local Q = S.Profile()
check(Q.gold == 50 and #Q.stash == 1 and Q.equipped and Q.shop and Q.nextId, "an old profile is repaired: unknown items dropped, missing parts filled in")
S.RestockShop(Q, S.ITEMS.NewRng(7)); check(#Q.shop == 6, "the shop restocks to six")
print("ALL SURVIVORS PROFILE CHECKS PASSED")
```
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `Survivors/Profile.lua` (load it after `Items.lua`; `S.Profile()` repairs on every call cheaply: missing tables created, items whose `k` isn't in `BASES` dropped, `id`s assigned).
- [ ] **Step 4: Run it** → PASS.
- [ ] **Step 5: Commit** — `feat(survivors): saved profile with stash, gear and shop`.

### Task 3: Gear in the run, elites, chests, banking

**Files:** Modify `Survivors/Sim.lua`, `Survivors/Skills.lua`, `Survivors/Data.lua`, `Survivors/Profile.lua` (`S.Bank`); test `tests/surv_loot_test.lua`.

**Interfaces:** Consumes Tasks 1–2. Produces `S.NewRun(heroKind, seed, gear)`, `R.gear` (summed stats), `R.found`, `R.goldFound`, `S.SpawnElite(R) -> entity` (`e.elite = true`), chest pickups (`kind = "chest"`), `S.Bank(P, R) -> report`.

Rules (builder's numbers, tuned in Task 5):
- `Recalc` adds gear: armor += `armor`; max HP = 120 + `hp` (start at full); damage × (1 + passives + `dmg`); speed × (1 + passives + `speed`); cooldowns × (1 − passives − `cdr`), floor 0.4; magnet += `magnet`; regen += `regen`; `R.areaMul = 1 + area`; `R.projBonus = proj`; `R.goldMul = 1 + gold`. Skills use `R.areaMul` for sword reach, fireball splash, whirlwind radius, and `R.projBonus` for extra axes/arrows.
- Elites: one every 50 s from 1:00, of the current wave's strongest kind: 8× health, tinted gold, drop a chest and 10 × tier gold.
- Chests: picked up like orbs (magnet pulls them too); each gives one item, rarity weighted by minute (common 60 / uncommon 28 / rare 10 / epic 2, shifting 3 points per minute from common toward the rarer three), into `R.found`. Banner "Chest: <item name>" in its rarity colour (Task 5 view).
- Gold piles: value × `R.goldMul`, counted into `R.goldFound` (the run's gold; `R.gold` stays the level-up bonus gold too and is added to `goldFound`).
- `S.Bank(P, R)`: won → all `goldFound` and all `found` (items that don't fit the 60-slot stash are sold at sell value, counted in `autoSold`); lost/abandoned → `floor(goldFound × 0.25)`, no items. Banking twice does nothing (`R.banked`). Then `S.RestockShop`.

- [ ] **Step 1: Write the failing test** `tests/surv_loot_test.lua`:
```lua
local S = ns.SURV
TidesAloftDB = {}
local P = S.Profile()
local gear = {S.ITEMS.Roll("sword", 4, S.ITEMS.NewRng(1)), S.ITEMS.Roll("plate", 1, S.ITEMS.NewRng(2))}
local R = S.NewRun("footman", 1, gear)
check(R.dmgMul > 1.1 and R.hero.armor >= 2 + 2, "equipped gear raises damage and armor")
local e = S.SpawnElite(R); check(e.elite and e.maxhp >= 8 * 60, "an elite has eight times the health")
S.Hurt(R, e, 1e6)
local chest; for _, p in ipairs(R.pickups) do if p.kind == "chest" then chest = p end end
check(chest, "a slain elite drops a chest")
chest.x, chest.y = R.hero.x, R.hero.y; S.Tick(R, 0.05)
check(#R.found == 1 and R.goldFound >= 10, "picking up the chest adds an item to the run's bag")
-- win: everything home
R.over = "victory"; local g0 = P.gold
local rep = S.Bank(P, R)
check(rep.won and P.gold == g0 + R.goldFound and #P.stash == 1, "a win banks all the gold and items")
check(S.Bank(P, R).goldKept == 0 and #P.stash == 1, "banking twice does nothing")
-- loss: 25% gold, no items
local R2 = S.NewRun("grunt", 2); R2.goldFound = 200; R2.found = {S.ITEMS.Roll(nil, 2, S.ITEMS.NewRng(4))}; R2.over = "defeat"
local g1 = P.gold; S.Bank(P, R2)
check(P.gold == g1 + 50 and #P.stash == 1, "a loss keeps a quarter of the gold and none of the items")
-- full stash on a win: extras are sold, not lost
for i = #P.stash + 1, 60 do P.stash[i] = S.ITEMS.Roll(nil, 1, S.ITEMS.NewRng(100 + i)) end
local R3 = S.NewRun("footman", 3); R3.found = {S.ITEMS.Roll(nil, 3, S.ITEMS.NewRng(5))}; R3.over = "victory"
local g2 = P.gold; local rep3 = S.Bank(P, R3)
check(rep3.autoSold == 1 and P.gold == g2 + S.ITEMS.SellValue(R3.found[1]) and #P.stash == 60, "a full stash sells what doesn't fit")
print("ALL SURVIVORS LOOT CHECKS PASSED")
```
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** the rules above.
- [ ] **Step 4: Run it** → PASS; phase-1 tests pass (`NewRun` without gear behaves as before).
- [ ] **Step 5: Commit** — `feat(survivors): gear in the run, elites, chests and banking`.

### Task 4: The town screen

**Files:** Create `build/ui_town.lua`; modify `build/assemble_ui.py`, `build/ui_frames.lua` (menu entry opens the town), `build/ui_survivors.lua` (Start uses equipped gear; remove the old pick screen or keep it only as the town's hero chooser); test `tests/surv_town_ui_test.lua`.

**Interfaces:** Consumes Tasks 1–3 and phase 1's `StonePanel`, `IconSlot`, `SlotBorder`, `WButton`, `NewText`, `Label`, `Screen` (move the shared Survivors UI helpers into `ns.SURVUI` so `ui_town.lua` can use them). Produces `ns.Debug.town()` returning `{screen, tabs, heroes, slots, stash, tip, equip, unequip, sell, shop, buy, start, gold}`.

Layout (the approved mockup, 640×480 stage, WC2 art):
- Top: tab buttons *Equipment* / *Shop* (thin-medium), gold (coin + value) top-right.
- Equipment tab: left gold-trimmed panel with the hero's big WC2 sprite, the six slots around it (labels under), the hero's resulting stats (damage, armor, max HP, speed, cooldowns, pickup, regen, area, gold find); two hero buttons (Footman / Grunt) above; right panel: 60-slot stash grid (10 × 6, icons at 30×25 with rarity borders); bottom: tooltip panel (selected item, rarity-coloured name, lines, sell value) and compare panel (what's equipped in that slot and the differences in green/red), with *Equip*, *Unequip*, *Sell*. Clicking an equipped slot selects it (Unequip shown); clicking a stash item selects it (Equip / Sell shown).
- Shop tab: six offers as cards (icon, name, lines, price), *Buy* under each — disabled with "Not enough gold" / "Stash full" when it can't; stash count shown.
- *Start Run* (large button) at the bottom of the town.

- [ ] **Step 1: Write the failing test** `tests/surv_town_ui_test.lua` (mock + real data, like `surv_ui_test.lua`; `math.randomseed = nil`):
```lua
-- main menu Survivors -> town
open Survivors from the main menu; check(D.town().screen:IsShown(), "Survivors opens the town")
check(D.town().gold.text:find("100"), "the town shows your gold")
-- buy, equip, sell
local P = S.Profile(); P.gold = 5000
D.town().tabs.shop.fn(); D.town().buy[1].fn(); check(#P.stash == 1, "Buy puts the item in the stash")
P.gold = 0; mock.advance(0.1); check(D.town().buy[1].disabled, "Buy is disabled without the gold")
D.town().tabs.equipment.fn(); D.town().stash[1].fn(); check(D.town().tip:IsShown(), "selecting an item shows its tooltip")
D.town().equip.fn(); check(#P.stash == 0 and next(P.equipped), "Equip puts it on the hero")
-- start a run with the gear; the run sees it
D.town().start.fn(); check(S.run and S.run.dmgMul >= 1 and S.Active(), "Start Run begins a run with your gear")
-- results -> back to town; reload keeps everything
S.run.goldFound = 80; S.run.over = "victory"; mock.advance(0.1)
check(D.surv().ended:IsShown() and D.surv().ended.text:find("80"), "the results screen shows the gold brought home")
D.surv().ended.town.fn(); check(D.town().screen:IsShown() and P.gold == 80, "Back to Town, with the gold banked")
-- simulate /reload: load the addon again over the same TidesAloftDB
reload the addon files with the same TidesAloftDB; check(S.Profile().gold == 80 and next(S.Profile().equipped), "gold and gear survive a reload")
mock.dump("/tmp/surv_town.json")
print("ALL SURVIVORS TOWN UI CHECKS PASSED")
```
(The two prose lines — opening from the main menu and reloading — follow `surv_ui_test.lua`'s menu-item lookup and the addon-loading loop at its top; `ended.text` is the results body text and `ended.town` its *Back to Town* button, both added in Task 5's results screen but stubbed here.)
- [ ] **Step 2: Run it** → FAIL.
- [ ] **Step 3: Implement** `ui_town.lua` and the hooks; render `/tmp/surv_town.json` with `render_ui.py` (root: the town screen's stage) and compare with the approved mockup.
- [ ] **Step 4: Run it** → PASS; `surv_ui_test.lua` updated to go through the town and still PASS.
- [ ] **Step 5: Commit** — `feat(survivors): the town — equipment, stash and shop`.

### Task 5: Results screen, chest art, economy tuning, release

**Files:** Modify `build/ui_survivors.lua` (results screen; chest pickups; elite tint; chest banner), `tools/gen_pickups.py` + `Media/Survivors/pickups.tga` (chest, cell 5), `Survivors/Data.lua` (gold numbers), `README.md`; test `tests/surv_run_test.lua` (report gold per run).

Results screen: Victory/Defeat; time, level, kills; "Gold found N — brought home M" (M = all or 25%); the items found as icons with rarity borders, crossed out on a defeat ("lost"); "Sold K items that didn't fit (+G gold)" when it applies; *Back to Town* (also Esc/Enter) and *Play Again* (straight into a new run with the same hero and gear; banks first).

Economy target (tune drop numbers until `surv_run_test.lua`'s scripted player shows it): a death at about 6 minutes brings home roughly the price of one common item (40–60 gold kept); a win brings home enough for an uncommon or two plus 4–6 items found.

- [ ] **Step 1: Extend** `surv_run_test.lua` to print `goldFound`, gold kept and items found per run, and check: losing runs keep 30–90 gold; the invulnerable full run finds ≥ 4 items and ≥ 300 gold.
- [ ] **Step 2: Run it** → tune `Data.lua` gold/elite/chest numbers until it passes.
- [ ] **Step 3: Implement** the results screen, chest art (original, generated), elite tint, chest banner; render a won and a lost results screen and look at them.
- [ ] **Step 4: Run** every Survivors test, and the older suite compared with the previous run (`/tmp/runall.sh`) → identical.
- [ ] **Step 5: Document** the town in the README's Survivors section; fetch, rebase, push (`feat(survivors): phase 2 — town, gear, stash and shop`); the workflow releases it.
