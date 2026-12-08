# Survivors: build themes and skill-changing gear (design)

Date: 2026-12-07. Status: awaiting Rose's approval.

## Why

Rose's playtester picks the same build every run: Throwing Axes, Gryphon Hammer, Fireball, Ballista Bolt,
Holy Light or Polymorph; passives Sharpened Steel, Thick Hide, Haste, Regeneration, Keen Eye.

A probe (every skill at max level, 10 s against a ring of 16 foes) shows those picks are **not** the
strongest: Blizzard, Runes, Fireball, Sword and Goblin Sappers deal the most; Axes, Hammer and Bolt sit in
the bottom half. He picks the safe, self-aiming kit and flat stat bumps, and skips what needs set-up or
feels situational (area skills, melee, Bloodlust, Rune of Reach, Piercing Shots, Tome).

So the problem is not one overpowered option to nerf. The other options never give him a reason to take
them. Success: across several runs his skills, passives and gear differ, because the run he's in (what he
found, what he's already holding) makes something else the better pick.

## Goals

- Every skill belongs to a **school** and a **form**; holding several of one school pays off.
- Gear can **change how a skill works** ("axes come back to you"), so a lucky find makes you build around it.
- Level-up offers and gear lean toward the themes you've started, so a run grows an identity.
- The skipped passives become worth taking in some builds.

## Non-goals

- No nerfs to his favourites for their own sake (only where a theme bonus would push them too far).
- No new screens. Tags, set bonuses and skill powers show on the existing cards, tooltips and HUD.
- The secret heroes' kits don't change. Their skills get a school tag only (no names, no hints).

## Anti-goals (a failure even if it works)

- One school clearly best, so every run is "go Fire".
- Choices forced on the player: a theme pull must stay a pull, never a lock.
- Tooltip clutter: a card says at most one extra line about themes.

## The design

### 1. Schools and forms (tags on every skill)

| School | Skills |
|---|---|
| Steel | Sword, Throwing Axes, Arrows, Ballista Bolt, Cleave, Lance, Club |
| Fire | Fireball, Dragon Breath, Flame Shield, Goblin Sappers |
| Frost | Blizzard |
| Storm | Chain Lightning, Gryphon Hammer, Whirlwind |
| Arcane | Runes, Slow, Polymorph |
| Shadow | Death Coil |
| Holy | Holy Light |

Forms: **Missile** (Axes, Arrows, Bolt, Fireball, Death Coil, Hammer, Lightning), **Area** (Blizzard, Runes,
Breath, Whirlwind, Slow), **Melee** (Sword, Cleave, Lance, Club), **Aura** (Flame Shield, Holy Light),
**Summon** (Sappers), **Control** (Polymorph).

Frost, Shadow and Holy have one skill each. For them the school's own passive counts toward the set:
the skill plus the passive at rank 1 makes "2 held", and at rank 3 makes "3 held". *(My call: it keeps
those schools reachable without inventing filler skills, and it gives their passive a clear reason.)*

### 2. Set bonuses: holding a school pays

Holding 2 skills of one school (evolutions count) turns on its first bonus; 3 turns on the second.
Shown on the HUD beside the skill icons as a small school badge ("Fire 2/3").

| School | 2 held | 3 held |
|---|---|---|
| Steel | +15% Steel damage | Every 5th Steel hit strikes twice |
| Fire | Hits burn for 3 s | Burning foes explode when they die |
| Frost | Frost hits chill (slow 30%) | Chilled foes take +25% damage |
| Storm | Storm hits jump to 1 more foe | Every 8 s a bolt strikes the biggest crowd |
| Arcane | Arcane areas +25% size | Arcane skills recharge 20% faster |
| Shadow | Kills heal 1 | Shadow hits leave a curse: +15% damage taken |
| Holy | Healing also shields | Holy skills deal +30% damage to elites and bosses |

### 3. School passives (new level-up picks)

Seven new passives, one per school, 5 ranks each: **+10% damage to that school's skills a rank**, and at
rank 3 a small twist (Fire burns longer, Steel crits more, Storm jumps once more...). Exact twists are
the builder's call, one line each on the card.

The skipped passives get a place in themes: Piercing Shots and Rune of Reach also add to **Missile** and
**Area** skills (Pierce: +10% Missile damage a rank; Reach: +8% Area size a rank). Bloodlust and Tome
stay as they are. *(My call: a smaller change than a rework, and testable.)*

### 4. Offers lean toward your themes

Level-up offers today are uniform. New: each offered card is drawn with extra weight for skills and
passives of schools you already hold (2x for one held, 3x for two or more), and **one card in every
offer stays unweighted**, so a fresh direction is always possible. Cards show the school in their
corner ("Fire") and, when it would complete a set bonus, one line: "Completes Fire 2/3".

### 5. Gear: school stats and skill powers

- **New item stats** (rolled like Crit or Haste): "+X% Fire damage" (one per school) and "+X% Area size",
  "+X% Missile speed", "+1 Melee reach". They appear on Uncommon and up.
- **Skill powers** (the new thing): Rare and better items can carry one power that changes one skill.
  One per base skill (17), for example:
  - Throwing Axes: axes come back to you, hitting again.
  - Fireball: splits into three on impact.
  - Ballista Bolt: explodes where it stops.
  - Gryphon Hammer: +2 bounces, and the last stuns.
  - Blizzard: follows you.
  - Holy Light: also shields you for the amount healed.
  - Polymorph: sheep explode when they wake.
  - Sword: the swing sends a short wave.
  - Arrows: fires two at once.
  - Chain Lightning: +3 jumps.
  - Runes: bursting runes set off their neighbours.
  - Dragon Breath: leaves burning ground.
  - Flame Shield: pulses outward every 4 s.
  - Goblin Sappers: come in pairs.
  - Death Coil: kills heal you.
  - Slow: also lowers armor.
  - Whirlwind: circles you.
  (Signature skills Cleave, Lance and Club get one each too.)
- A power only works while you hold that skill. The level-up card for that skill says "Your gear powers
  this" so the find pulls you toward it.
- Two new **legendaries** that reward themes: one weapon ("your set bonuses need one fewer skill") and one
  trinket ("your two most-held schools both get +20% damage"). Names and slots are the builder's call.

### 6. Balance guard

The bot runs that already measure the heroes (the ladder and run tests) get a theme sweep: for each
school, a bot that always builds it. No school may be more than ~25% above or below the average clear
time. If one is, tune its numbers before release.

## Approaches considered

1. **Build themes** (tags, set bonuses, school passives, weighted offers). Most variety; most work.
2. **Skill-changing gear** (skill powers, school item stats, theme legendaries). Variety from what drops.
3. **Reshape the skipped options** only. Cheapest; runs still blend together.

Rose chose **1 and 2 together** (2026-12-07): themes give a run an identity, gear powers give it a
surprise, and each pulls on the other ("I found a Fireball power, now Fire looks good").

## Constraints

- Lua 5.1, WoW: Forever client; no new libraries. Survivors files only, plus the cards, tooltips and HUD in UI.lua.
- Saves: old items without the new stats or powers keep working; new fields are optional.
- Secret heroes: their skills get a school tag in plain data by their neutral ids only; no text that
  hints at them. The codex guard test must stay green.
- Text must fit the existing cards and tooltips (the text sweep and fit checks).

## Left to the builder

- Exact numbers (set bonuses, passive twists, item stat ranges), within the balance guard.
- Passive slots stay at 6, so the seven school passives compete for them with the old nine
  (that's intended: committing to a theme costs a slot).
- The badge's look on the HUD, and where the school label sits on cards.
- Which secret-hero skills get which school.
- Whether the theme legendaries replace or join the current ones in the pools.
