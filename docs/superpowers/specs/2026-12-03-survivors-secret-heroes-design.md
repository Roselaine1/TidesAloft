# Survivors: Secret Heroes — design

Rose, 2026-12-03. Batch 1 of 4 (five heroes each), plus the system they all use.

## Why

Rose wants a moment of **shock and excitement**: she's deep in a hard run,
playing well, nothing has told her anything is coming, and when the run ends,
won or lost, a hero she has never seen walks in and speaks. The heroes are the
major characters of modern WoW (Thrall, Jaina, Sylvanas, Varian, Arthas...),
each with a look of their own in the Warcraft II style.

## Goals

- Secret heroes that **can't be earned by ordinary play**. Each needs its own
  hidden puzzle, and the puzzle only turns up now and then.
- Each hero's puzzle is **unique and themed to them** (Rose picked this over a
  shared puzzle with different solutions).
- A **dramatic reveal** with the hero's **own voice line** from the WoW client.
- **Their own sprites and portraits**, drawn in the Warcraft II style, made by
  Rose (she plans to use an AI image generator) and fitted to the game by a
  converter so they **stay consistent with the game**.
- Delivered in batches of five, each batch playable as soon as it ships.

## Non-goals

- No hints, arrows, quest text or "???" slots anywhere before a hero is found.
- Claude doesn't draw, prompt for or touch up images of these characters.
  The art is Rose's to make; Claude builds the tools that fit it to the game.
- No new arena or map. Survivors has one 96×96 arena, so "each map has a
  chance" means **each run** has a chance.

## Anti-goals (it fails if...)

- ...a secret hero can be ground out by playing a lot (kill counts, levels).
- ...the art looks pasted in: smooth, blurry, off-palette, or the wrong size
  next to the real units.
- ...a puzzle is announced, or is so loud no one could miss it.
- ...a puzzle can be solved by accident while just fighting.

## Constraints

- From CLAUDE.md: no automatic updater, nothing that runs on its own or runs
  downloaded code. Rose updates through GitHub Desktop.
- **The hero art stays on Rose's PC and out of GitHub**, the same as the
  converted Warcraft II folders. The converted files go in `Art/Secret/`
  (already ignored, since `Art/` is). Her source images go in `ArtSource/`,
  which **must be added to `.gitignore`** in the same change that adds the
  converter.
- The converter is a script Rose runs herself, alongside `tools/war2convert.py`.
- The voice lines are played from the WoW client's own files, by file ID.
  Nothing is copied or shipped.
- Saves: everything new goes in the existing Survivors profile, and old saves
  must keep loading.

## Approaches considered

1. **Secret heroes as ordinary heroes with a `secret` flag** (picked). They
   reuse the roster, skills, talents, save file, and the challenge check at
   the end of a run. The flag hides them everywhere until they're found.
2. **A separate secrets system** with its own save data and its own end-of-run
   hook. Rejected: it duplicates the challenge system, and the two could drift
   out of step.

For the puzzles, Rose chose **A: one themed puzzle per hero** over **B: one
shared rune-stone puzzle with different solutions**. B is cheaper, but once
you solve one you understand them all, which kills the shock.

## How it works

### 1. The puzzle roll

- When a run starts on **Veteran or above**, the game rolls once:
  **1 run in 8** (`S.SECRET_CHANCE = 0.125`) hides a puzzle.
- It picks one hero among those that are **still locked and allowed this run**
  (see the gates below). If none is allowed, there's no puzzle.
- Each hero can carry a **gate**: a minimum tier, a required hero, or both.
  A gated hero's puzzle can only appear when the gate is met.
- The puzzle spawns at a random point at least 20 tiles from the centre,
  **between 2:00 and 9:00** into the run, so it shows up mid-fight.
- No sound, no message, no minimap mark. It just appears.
- Tests can force it with `R.forceSecret = "<hero id>"`.

### 2. Solving

- Each puzzle is a small state machine in a new file,
  `Survivors/Secrets.lua`, driven by the sim's tick: `Spawn(R)`, `Tick(R, dt)`,
  and a `solved` flag. The view draws its pieces from what that state says.
- Solving it sets `R.secretSolved = heroId` and plays one short, quiet effect
  (a flash and a faint chime) so the player knows **something** happened, but
  not what.
- Failing it (a timer runs out, or a step is missed) makes the puzzle fade
  away for this run. It can come back in a later run.
- **The run carries on.** Nothing about the run changes.

### 3. The reveal

- When the run ends, won or lost, and `R.secretSolved` is set, the reveal
  plays **before** the results screen:
  1. The screen dims and the music stops. Half a second of silence.
  2. The hero's sprite walks (or flies) in from the screen edge to the centre.
  3. As they arrive, their **voice line** plays.
  4. Their **portrait**, **name** and **title** stamp in, with
     "A new hero has joined you." underneath.
  5. A click (or 6 seconds) goes on to the normal results screen.
- The unlock is saved before the reveal plays, so closing WoW mid-reveal
  can't lose the hero.

```
 ┌──────────────────────────────────────────┐
 │                                          │
 │        [portrait]   ⟨ hero sprite ⟩      │
 │                                          │
 │               T H R A L L                │
 │          Warchief of the Horde           │
 │                                          │
 │        A new hero has joined you.        │
 │               [ continue ]               │
 └──────────────────────────────────────────┘
```

### 4. After the unlock

- The hero joins the hero picker, with a small "Secret" ribbon.
- A **"Secrets" section** appears on the challenge board once you have at
  least one. It lists only the heroes you've found, each with a one-line
  riddle about how you found them. Locked ones never appear, not even as a
  count.
- Each secret hero gives one **talent point**, like a challenge does.
- **"Reset challenges" does not take secret heroes away.** They were hard won.
  *(Claude's call.)*

### 5. Voice lines

- Each hero has `voice = {fileID, ...}`: one or more file IDs from the WoW
  client, picked from that character's recorded lines. The builder looks
  them up and checks them in-game before shipping.
- Played with `PlaySoundFile(fileID, "Dialog")`. If the client can't find the
  file, the reveal goes on silently. No error.

### 6. Art: sprites and portraits

**What Rose provides for each hero** (a short guide goes in
`tools/SECRET_ART.md`):

- `portrait.png`: head and shoulders, any size, plain background.
- `stand.png`: the full figure from the side, facing right, plain background.
- Optional, if she ever gets them: proper sprite sheets in the Warcraft II
  layout (5 directions × walk/attack/death). These are used instead of the
  single pose.

**The converter** is `tools/secretart.py`, which Rose runs herself, next to
`war2convert.py`. It reads `ArtSource/Secret/<hero>/` and writes
`Art/Secret/<hero>/`. Like `war2convert.py`, it uses only Python's standard
library: it reads PNG with `zlib`, so there's nothing to install.

- Removes the background (flat colour or alpha).
- Shrinks to Warcraft II unit size with **nearest-neighbour** scaling. The
  figure's height matches the unit the hero is built on: a footman-sized hero
  stands as tall as a footman, an ogre-sized one as tall as an ogre.
- **Snaps every pixel to the Warcraft II palette**, read from the converted
  `Data/` folder, and adds the 1-pixel dark outline Warcraft II units have.
- Makes the portrait at the game's icon size, with the same bevelled frame.
- Writes `preview.png`: each new hero next to a real footman, grunt, mage
  and ogre, and their portrait next to real icons, so Rose can judge the fit
  before she loads the game.

**How the game animates a single pose:** it walks with a two-pixel bob and a
slight lean, flips to face left or right, lunges a few pixels and flashes
white on an attack, and sinks and fades on death. Hard pixel steps, no
smooth tweening, so it moves like the rest of the game.

**Stand-in look** for heroes whose art isn't there yet: the Warcraft II
unit named in the table below, recoloured, with the hero's own skill
effects. That way a batch can ship and be found before the art is ready.

## Batch 1: the heroes

| Hero | Built on / stand-in | Gate | Signature skill (new) | Ability | Passive |
|---|---|---|---|---|---|
| **Thrall**, Warchief of the Horde | grunt, storm blue | Warlord+ | *Doomhammer*: a slam that calls down chain lightning | *Earthquake*: the ground shakes and slows foes | *Elemental bond*: every 4th hit sends out a random element |
| **Jaina Proudmoore**, Lord Admiral | mage, frost white | Champion+ | *Frost Comet*: icy comets fall where foes gather | *Ice Block*: brief invulnerability, then a freezing burst | *Arcane mastery*: spells cool down faster |
| **Sylvanas Windrunner**, the Banshee Queen | archer, shadow | Champion+ | *Black Arrow*: foes it kills rise as banshees for 6 s | *Withering Wail*: a wail that makes foes flee | *Undying*: once a run, a fatal blow leaves you at 1 HP |
| **Varian Wrynn**, High King | footman, gold | Champion+ | *Shalamayne*: a twin-blade whirl | *Heroic Leap*: leap to a spot and smash | *Lo'Gosh*: faster the lower your health |
| **Arthas Menethil**, the Lich King | death knight, ice | Doom, and only when playing **Uther** | *Frostmourne*: hits drain life; foes it kills rise to fight for you | *Army of the Dead* | *Remorseless winter*: an aura that chills nearby foes |

Numbers (damage, cooldowns, HP) follow the existing heroes' balance and get
tuned with the Survivors balance tests, like every hero before them.

## Batch 1: the puzzles

None of them is marked or explained.

- **Thrall: the four elements.** Four small stone circles appear in a rough
  square, about 12 tiles apart, each faintly tinted (red, blue, brown,
  white). Stand inside each one for 2 s **in the order fire, water, earth,
  air**. Each circle glows when it's taken. The order is hinted only by how
  bright the tint is: fire brightest, air faintest. The wrong order resets
  all four. They fade after 3 minutes.
- **Jaina: the thawing pillars.** Five ice pillars appear around the arena.
  Each one melts over 40 s. Touching a pillar refreezes it (resets its
  timer), but only if **another** pillar has been touched in the last 15 s.
  Keep all five frozen at once for 10 s. It's a route-planning puzzle in the
  middle of a horde.
- **Sylvanas: the banshee wisp.** A pale wisp appears for a moment and
  drifts away. Stay within 6 tiles of it for 60 s while it wanders, pausing
  over corpses. Lose it for more than 3 s and it's gone.
- **Varian: the gladiator's challenge.** A ring of broken weapons appears.
  Step inside it and the horde pulls back from the ring's edge, and three
  arena champions (an elite footman, grunt and ogre) come in one at a time.
  Beat all three **without leaving the ring**. Leave it and they despawn.
- **Arthas: the frozen throne.** On Doom, as Uther, an ice-bound sword
  appears in a stone. Walking up to it does nothing. You have to let your
  health fall **below 20%** while standing at the sword, and then **not
  heal** for 20 s. (Uther is a healer, so this goes against how he plays.)
  Survive that and the sword is gone and the ice spreads. Arthas comes at the
  end of the run.

**Why these can't happen by accident:** each needs an order, a held
position, a deliberate risk, or going against your own build, and all of
them happen on top of a random roll on a hard tier.

## Later batches (proposals, to be designed per batch)

- **Batch 2:** Garrosh, Vol'jin, Tyrande, Malfurion, Genn
- **Batch 3:** Anduin, Velen, Baine, Lor'themar, Muradin
- **Batch 4:** Gul'dan, Tirion, Illidan, Alexstrasza, Medivh. Medivh only
  appears once every other secret hero is found.

## What's left to the builder

- The exact file IDs of the voice lines, checked in-game on Forever's client.
- Skill and ability numbers, balanced with the existing tests.
- How each puzzle piece is drawn, in Warcraft II terms (doodad sprites,
  tints, the small glow effect).
- Tests:
  - every puzzle can be solved by a scripted bot, and can be failed
  - the roll respects the gates and never picks an unlocked hero
  - the reveal plays on both a win and a death, and the save keeps the hero
  - a reset keeps secret heroes
  - old saves still load
  - the converter turns a test image into Warcraft II palette colours at
    the right size
