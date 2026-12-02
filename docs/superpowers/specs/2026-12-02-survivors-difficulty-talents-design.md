# Survivors: Difficulty Ladder and Build Talents — Design

Date: 2026-12-02. Builds on `2026-12-01-survivors-design.md` (phases 1–3 shipped as 1.1.12).

## Why

Rose wants a selectable difficulty that "actually scales it up with unique
mechanics", and a talent system that is "super in depth" with "more choices",
while "I never want players to just run over the game at all times, I want
there to be challenge at every point, even if ur max talent with best gear."

Today there is one difficulty and 14 flat gold-bought talents; buying all of
them takes the scripted Footman from 8:45 to 13:24 of a 15:00 run, so a deeper
tree on its own would remove the challenge.

## Decisions Rose made

- **Approach 2:** player power grows freely; a ladder of difficulty tiers
  outgrows it. Low tiers may become comfortable at max power; the top tier
  never does.
- **Pick a build:** talents rule each other out and points only fill about half
  the tree, so no player owns everything.
- **One build per hero, points shared:** points are earned once per profile;
  every hero can spend the full total, laid out their own way.
- **No suggested builds.** Every hero starts with all points unspent; the player
  works each build out by playing that hero.
- **Order:** three releases — difficulty ladder, then talent rework, then a
  balance pass.
- More heroes: wanted, but a separate project after this one.

## Goals

- Six tiers, each adding a new mechanic and keeping the ones below.
- A ~40-talent tree in three branches with either/or pairs.
- Challenge at every point: each tier is tuned against a power range, and Doom
  beats a careless player at max talents with the best gear.

## Non-goals

- New heroes, bosses beyond the Doom finale, unique legendary effects
  (phase 4), original art beyond recolours of existing textures.

## Anti-goals (a failure even if it works)

- Any tier that a maxed player wins without paying attention, other than tiers
  two or more below their highest win (which pay less, see Rewards).
- A talent that is strictly best for every hero (no real choice).
- Grinding one hero to make another one playable.
- Anything that runs on its own or downloads code (CLAUDE.md).

## Part 1 — Difficulty ladder (release 1)

### Tiers

Each tier includes every mechanic of the tiers below it.

| # | Tier | New mechanic | Enemy HP × | Spawn rate × |
|---|------|--------------|-----------|--------------|
| 1 | Normal | today's game | 1.0 | 1.0 |
| 2 | Veteran | **Elite packs:** elites come three at a time; after each elite spawns, enemies move 4% faster (cumulative, capped at 95% of the hero's base speed so the hero can always outrun them) | 1.3 | 1.1 |
| 3 | Champion | **Cursed ground:** patches (purple-tinted telegraph circles, radius ~2) appear every ~20 s and drain HP while stood in, lasting ~12 s; catapult barrages every 22–30 s instead of 32–44 | 1.7 | 1.2 |
| 4 | Warlord | **Mini-bosses** at 3:00, 6:00, 9:00, 12:00: one large unit (elite ×4 HP, 1.5× size) with a charged ground slam; it drops a chest | 2.2 | 1.3 |
| 5 | Nightmare | **Withering:** all healing (regen, kill-heals, Shield Wall, Second Wind) halved; **death bursts:** 1 in 6 dying enemies leaves a 1 s telegraph and explodes | 2.8 | 1.4 |
| 6 | Doom | **Final boss** at 15:00: surviving is no longer a win, the boss must be killed; spawns continue during the fight at the last wave's rate, growing 10% per extra minute, until the boss or the hero dies | 3.5 | 1.5 |

The numbers are starting values; the balance pass (release 3) sets the final
ones. Mechanics reuse existing systems: dangers/telegraphs (cursed ground,
death bursts, slams), elites (packs, mini-bosses), barrages.

### Unlocks and picking

- Normal is open; each tier unlocks on the first win of the tier below (any hero).
- A tier picker in town sits next to Start Run: unlocked tiers selectable,
  locked ones show "Win <tier> to unlock". The last tier played is remembered.
- The HUD shows the tier name; the results screen shows tier and whether it was
  a first win.

### Rewards

- Gold from a run × tier multiplier: 1.0, 1.3, 1.6, 2.0, 2.5, 3.0.
- A run two or more tiers below your highest won tier pays half gold
  (farming low tiers is pointless).
- Chest and drop rarity shift up by tier.
- **Legendary** rarity above Epic: drops from Champion up only, more affixes and
  a higher multiplier. (Phase 4's unique legendary effects build on this.)
- Best gear therefore only comes from high tiers.

## Part 2 — Talent rework (release 2)

### Shape

- Three branches: **Might** (damage, crits, execute), **Bulwark** (armor,
  healing, thorns, Second Wind), **Cunning** (cooldowns, rerolls/banishes,
  magnet, gold).
- ~40 talents, most with 1–5 ranks, ~120 ranks in total.
- A row opens when the row above in that branch has enough points spent
  (e.g. 3 per row).
- **Either/or pairs** every few rows: taking one locks the other for that
  hero's build. Examples: Glass Cannon (+40% damage, −30% HP) vs Ironhide
  (+30% HP, −15% speed); Bloodthirst (kills heal) vs Fortitude (regen, doubled
  when standing still); Tactician (+1 reroll per level-up) vs Hoarder (+50% gold).
- Keystones at the bottom of each branch change how a hero plays (today's
  Berserker, Archmage, Second Wind carry over in some form).
- Some talents key off ability types (dash-style, area, summons) so different
  heroes want different picks; no talent names a specific hero.

### Points

- Earned per profile, never per hero:
  - 1 point for the first win of each (hero, tier) pair — up to 48.
  - 1 point per challenge completed — 10.
  - 3 starting points.
- Max ~61 points against ~120 ranks: about half the tree.
- Gold is for gear and the shop only.

### Builds

- Each hero has their own build using the full point total.
- New or never-built heroes start with every point unspent. **No suggested or
  copied builds.**
- Placing points is free; taking points back costs a small flat gold fee
  (~50) per rebuild, charged when leaving the talent screen with removals.
- The talent screen shows the hero being built, points spent/earned and locked
  pairs.

### Migration of existing saves

- All gold spent on old talents is refunded; old talent data is cleared.
- Existing wins count as Normal wins for the hero that got them where the save
  records it; otherwise one Normal win is credited to the Footman.
- Completed challenges grant their points.

## Part 3 — Balance pass (release 3)

The scripted player runs every tier for each hero at three power levels: no
talents and starter gear; half points and mid gear; max points (a few builds per
hero) with the best gear available.

Bars:

- Normal: max power wins comfortably; no talents survives at least 6:00.
- Each tier: the power level it's meant for survives into the last third but
  doesn't win easily.
- Doom at max power with the best gear: the scripted player (who dodges but
  doesn't play well) loses. A good human should be able to win.
- No single talent build is best for all heroes.

## Constraints

- Lua 5.1 in WoW, no goto, ~200 locals per function, no math.randomseed.
- All new art is original or a recolour of existing textures; Rose's converted
  Warcraft II files stay out of the repo.
- Saves repair themselves on load (existing pattern); old profiles must load.
- Fetch before push, rebase, no force-push; "[skip release]" for docs-only commits.

## Left to the builder

Exact talent list and numbers inside the shape above; exact mechanic timings;
the tier picker's look within the existing WC2 UI style; the Doom boss's moves
(reusing slams, barrages and summons).
