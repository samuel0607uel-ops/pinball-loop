# CLAUDE.md — Pinball Loop

Guidance for Claude Code sessions in this repo. Read this first, then the docs.

## Source of truth
- `docs/Pinball_Loop_Core_Concepts.md` — game design (what the game is).
- `docs/Pinball_Loop_Project_Planner.md` — workstreams, order of work, open questions.
- Anything listed under "Open questions" in the planner is **not decided**. Don't invent final answers; use clearly marked placeholders (e.g. `# TODO(design): hole reward table`) and keep them easy to change (data files, exported vars).
- Ideas 2 and 3 (Draw Roguelike, Animal Powerhouse) are out of scope for this repo.

## Engine & tech decisions (locked)
- **Engine:** Godot 4.7.x stable (move to 4.8 once stable). 2D only.
- **Language:** GDScript, with static typing everywhere (`var x: int`, typed function signatures). Enable warnings for untyped declarations.
- **Rendering:** base resolution **640×360**, stretch mode `viewport`, scale mode `integer`, default texture filter **Nearest**, pixel snap on. Must look crisp at 1080p / 1440p / 4K.
- **Ball simulation:** custom, *not* one RigidBody2D per ball.
  - Pegs = static circles, balls = circles; integrate and resolve collisions in a plain-data loop (packed arrays / lightweight structs).
  - Lives behind one clean interface (`BallSim`) so the hot loop can later be ported to C# or GDExtension (C++/Rust) without touching the rest of the game.
    Interface: `scripts/machine/ball_sim.gd` (`@abstract`); GDScript implementation: `scripts/machine/gd_ball_sim.gd`; the machine that drives it: `scripts/machine/machine.gd` + `scenes/machine.tscn`, tunables in `data/machine.json`.
  - Render balls in a batched pass (MultiMeshInstance2D or a single `_draw`), not thousands of nodes.
  - Respect the design's plan: hard cap on fully simulated balls, overflow merged into "swarm/cluster" objects, particle stand-ins for excess visuals.
  - Use a seeded RNG for anything random in the machine so runs/tests are reproducible.

## Screen layout (from the design)
- Left half: drop machine (lever → ball → pegs → **10 holes**).
- Top right (< quarter screen): tower loop window (avatar climbing).
- Right, below tower: Backpack Battles-style grid inventory + coins, upgrades, gear stats.
- Prefer SubViewports for the machine and tower panels; Control nodes for the backpack/UI.

## Project structure (proposed — adjust if a better fit emerges, and update this file)
```
project.godot
scenes/        # .tscn scenes (main, machine, tower, backpack, ui)
scripts/       # GDScript, mirrored by feature: machine/, tower/, backpack/, economy/, save/
data/          # tunables as .tres/.json: hole rewards, peg layouts, waves, items
art/           # pixel art + style refs (existing folder)
refs/          # research notes (existing folder)
tests/         # headless tests (GUT or a minimal custom runner)
docs/          # design docs (existing)
```

## Design rules to never break
- **No failure state.** Avatar "death" is a brief interruption; the machine resets and play continues. Never wipe progress.
- Save is always continuable; stage select for reached/unlocked levels; auto-climb button.
- Stage = 5 waves: common, common, elite, common, boss.
- Balance numbers live in `data/`, not hard-coded in scripts.

## Working conventions
- Small, focused commits with clear messages; one feature or fix per commit.
- Godot files are text — keep `.tscn`/`.tres` diffs tidy; don't hand-edit UIDs unless necessary.
- Commit `.godot/`-excluded: use a standard Godot `.gitignore` (ignore `.godot/`, `*.import` caches as appropriate, export builds).
- Run the project/tests headless where possible to verify changes:
  - `godot --headless --path . --quit` (import/parse check)
  - `godot --headless --path . -s tests/test_machine.gd` (drop machine + BallSim tests and stress numbers)
  - `godot --headless --path . -s tests/test_tower.gd` (tower loop window smoke test)
- When adding a system, add at least a smoke test (e.g. BallSim: N balls dropped with a fixed seed all land in holes 0–9 within T steps).
- Performance matters: when touching BallSim, report FPS / sim-time numbers at ~200 / 500 / 1000 balls.

## First milestone (Workstream A)
1. Godot project scaffold + pixel-perfect settings + `.gitignore`.
2. Drop machine: lever input, peg field, 10 holes, basic coin reward per hole (placeholder table in `data/`).
3. Multi-ball stress spike: measure BallSim at 200 / 500 / 1000 balls on modest hardware.
4. Tower loop window: avatar looping upward (placeholder art fine).
5. Bare backpack grid: place/move shaped items, no synergies yet.
6. Coin counter + one or two machine upgrades as a spend sink.
