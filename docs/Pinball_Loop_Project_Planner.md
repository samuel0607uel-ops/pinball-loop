# Pinball Loop – Project Planner

**Updated:** 2026-12-03
**Working titles:** Pinball Loop / Tower Drop / Spire Drop
**Genre:** Roguelike tower climber / drop-machine hybrid
**Scope:** Small, focused standalone game
**Visual style:** High-resolution pixel art (crisp 16/32-bit)
**Engine:** Godot 4.7, 2D, GDScript. This repository is the live project.

This planner is the working breakdown of `Pinball_Loop_Core_Concepts.md`. It does not add new locked design decisions. Open questions stay open. Placeholder stand-ins in `data/` and the scripts are not final rules. Ideas 2 (Draw Roguelike) and 3 (Animal Powerhouse) stay out of this project.

Work proceeds one tight slice at a time. The snapshot at the bottom is what `main` already contains (through `894b5f9`, overflow-swarm move).

---

## Now (the single next slice)

**Particle / sprite stand-ins for excess visuals.**

Workstreams A, B, and C are committed. Most of D is committed too: ball-to-ball bounce, off-by-default fusion / split / magnetism / type-reaction stand-ins, the hard ball cap, the overflow-swarm cluster, and off-by-default swarm drain / pay / move. Live balls and that swarm are drawn in the machine's single `_draw` (circles, plus a small hex clump and a `+N` count).

The design's performance list, in order, is: hard cap, overflow swarm, particle / sprite stand-ins, then object pooling, simplified distant collisions, and an optional performance mode. The first two are in. The next tight slice is the particle / sprite stand-in for excess visuals.

This slice does not set a ball-count budget, add pooling, simplify distant collisions, or add a performance mode. What the stand-in draws, and when it appears, stay open.

---

## Later (one tight slice at a time)

Remaining D performance approach, in the order the design already lists them:

1. Object pooling.
2. Simplified distant collisions.
3. Optional performance mode.

Then E, presentation and closure. Do not rush every screen or UI.

4. High-res pixel-art framing of the machine, tower window, and backpack. Current art is placeholder, drawn in code.
5. Death / respawn presentation (animation, brief pause, machine reset). The no-failure rule is already locked. How death looks is not built.
6. Visual theme shifts by tower height.
7. Win condition (top of the tower?) and what happens after.

Echo / previous-run elements are optional and not a scheduled slice while that question is open.

---

## Parked

- Two-state dwell/climb motion lives at `refs/parked-tower-dwell-climb/`. Leave `refs/.gdignore` in place so the parked `TowerLoop` cannot shadow the live one. Restore it only if a later slice truly needs it.
- Ideas 2 and 3 stay out of this repo.
- Still not this project's work, and not to be invented here: unlock trees, a roster of unique stages, prestige, extra meta currencies, combat numbers, and retuned physics.

---

## Open questions (do not treat as decided)

A placeholder in the repo does not close the question.

Still open from the design:

- Exact reward tables for the 10 holes. The build uses a fake table: hole k pays k + 1 coins (`data/hole_rewards.json`).
- Peg physics and how layouts randomize by stage. `data/machine.json` holds first-pass constants and one fixed peg field.
- Upgrade trees and gear types. The spend sink is two payout stand-ins only: +1 Pay (max 3) and x2 Pay (one-shot).
- How death in the loop looks and feels.
- Item drop rates and what boss items do. The backpack tray is a debug source of shapes. Holes pay coins only.
- Precise backpack synergy rules, fusion recipes, the strength formula, and real ball abilities. The build has edge-adjacency with no bonus, a stand-in fusion that keeps the first item's shape, strength = one per placed item, a climb multiplier, and a ball tint named `glow`.
- Win condition and post-top loop.
- Whether Echo / previous-run elements are in or out.
- Concrete multi-ball rules and any fusion / split caps: which balls fuse and what the result is, real split triggers (doubling pegs, chains), magnetism range / strength / falloff / polarity, the type chart and what a reaction becomes, and how those systems combine. All four stand-ins are off in data. Usual lever drops never mix types.
- Swarm rules and budgets: real drain rate and re-entry, pay amount / rate / scaling, move speed / path / bounds, and whether the swarm collides or merges. Drain, pay, and move are off in data. The swarm is session-only and is not saved.
- Final performance budgets, and the still-unbuilt techniques (particle stand-ins, pooling, simplified distant collisions, optional performance mode). No ball-count number is locked. The cap in `data/machine.json` is a placeholder.
- Final title among Pinball Loop / Tower Drop / Spire Drop.

Also still open, because the commits that added them left them as `TODO(design)`:

- What auto-climb progress means (waves, stages, height, or something else), and its rate. `progress` is saved and nothing reads it. It does not gate the tower's background climb or the wave timer.
- Between-session AFK / offline auto-climb. A relaunch restores the saved toggle and progress and adds nothing for time closed.
- Title / new-game / continue UI. Launch always continues the one save.
- Save path, format, and autosave triggers. Stand-in: one JSON file under `user://`, written every few seconds of play and when Main leaves the tree. One slot. No cloud. No player-facing wipe.
- Mid-wave resume. The save stores the wave and the stage-clear flag, and a reload starts that wave's timer over.
- Unlock rules, and how many stages exist. Stand-in: every stage runs the same five waves, there is no cap, and the post-boss loop reaches the next stage. Stage select can jump to any reached stage.
- Post-boss behavior beyond the current stage-clear beat, then the same five waves again.
- Combat numbers. Waves clear on a placeholder timer. There is no encounter table.
- Real item art, inventory chrome, and where fuse / synergy / effects readouts sit.

---

## Done (snapshot of `main`)

Placeholder numbers live in `data/`. Headless tests cover each slice under `tests/`.

### A. Foundation (playable core) — committed

- Drop machine: hold Space or Down to pull the lever, release to drop. Peg field, 10 holes, placeholder coin rewards. Custom `BallSim` (`scripts/machine/ball_sim.gd`, GDScript in `gd_ball_sim.gd`). Balls are circles in packed arrays, drawn in one `_draw`, not one node per ball. Seeded RNG.
- Tower loop window: 320×108 top-right panel. Placeholder climber, shaft scrolls, continuous climb. Two-state dwell/climb is parked (see above).
- Bare backpack grid, then the C hooks below: shaped items from `data/backpack.json`, drag to place or move, R rotates, drop on the tray to remove.
- Coin counter on the right, and the two placeholder payout upgrades as the spend sink.

### B. Progression — committed

- Five waves per stage, in the locked order: common, common, elite, common, boss. A placeholder timer clears a wave. After the boss, a stage-clear beat, then the same five waves on the next stage number.
- Auto-climb button. Opt-in. On/progress persist. No offline progress.
- Stage select: compact prev / STAGE N / next, for stages already reached. The reached stage persists, so a relaunch can jump back to it.
- One local auto-load save (`scripts/save/save_game.gd`). Persists current and reached stage, the wave stand-in, coins, upgrade levels, placed backpack items, and auto-climb on/progress. No title screen, no extra slots, no meta currency.

### C. Backpack depth — committed as placeholders

- Item shapes on the grid (debug-tray stand-ins, not real items).
- Adjacency synergies: one pair per two placed items whose cells share an edge. Gold edge. No bonus. Derived from placement, not saved.
- Fusions: right-drag one synergizing item onto the other. Both are removed. One stand-in item keeps the first item's shape and cells. Only the placed result is saved.
- Backpack strength feeds the tower and the balls: climb speed scales with strength (exactly the tower's base speed at strength 0), and any strength above 0 sets a ball-ability tag. The tag is a tint only. It does not change the sim. A small STR / BALL readout sits on the tower. Effects are derived, not saved.

Real recipes, tags, bonuses, and ball abilities stay open (see above).

### D. Multi-ball and performance — mostly committed, as stand-ins

Committed:

- Ball-to-ball bounce has been in the sim since the drop machine (`sim.ball_collisions`).
- Fusion, split, magnetism, and type-reaction stand-ins, each a block in `data/machine.json` outside `sim`, each **off** by default. With them off, the seeded sim matches the earlier behavior. With them on: touching balls can fuse into one, a ball's first peg bounce can split once, nearby balls pull toward each other, and different placeholder types consume each other. Splits that would pass the cap are refused. The swarm is not fused, split, pulled, or typed.
- Hard cap on live balls (`sim.max_balls` in data). Drops refused at the cap increment `overflow` and join one session-only swarm cluster outside the sim, so the live count stays at the cap.
- Swarm drain, pay, and move stand-ins, each **off** in data. On: one held ball per tick can re-enter when the sim has room, a held swarm can add a raw coin amount per tick, and the drawn cluster can drift inside the machine box. Drain still re-enters at the data home, not the drifted draw position.
- `tests/test_machine.gd` still stress-checks the sim at 200 / 500 / 1000 balls. That file prints timings. It does not lock a budget.

Not in the repo yet (Now, then Later): particle / sprite stand-ins, object pooling, simplified distant collisions, optional performance mode.

### E. Presentation and closure — not started

No pixel-art pass, death presentation, theme shifts, win condition, or Echo work is committed. The no-failure rule is the design constraint those slices have to keep.

---

## How work proceeds

One tight slice at a time. Specify it, implement it, verify it, then take the next slice from Later. This planner is the reference for that order and for the open questions. It does not lock a slice's design by naming the slice.

---

## Source files

- Core concepts: `docs/Pinball_Loop_Core_Concepts.md`
- This planner: `docs/Pinball_Loop_Project_Planner.md`
- Tunables: `data/`. Machine, tower, backpack, stage, upgrades, hole rewards, auto-climb.
- Parked motion: `refs/parked-tower-dwell-climb/`
