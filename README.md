# Pinball Loop

Small, focused roguelike tower climber / drop-machine hybrid (working titles: Pinball Loop, Tower Drop, Spire Drop).

High-resolution pixel art. Climb an endless tower by operating a vertical drop machine. You never truly lose. Inventory is a Backpack Battles-style grid.

## MVP scope (first month)
- Drop machine: lever drops a ball, ball bounces through a peg field into one of 10 holes.
- Each hole pays coins from a placeholder table in `data/` (real rewards TBD).
- Multi-ball stress check at 200 / 500 / 1000 balls.
- Tower window (top right): avatar looping upward, placeholder art.
- Bare backpack grid: place and move shaped items, no synergies yet.
- Coin counter plus one or two machine upgrades to spend on.

Controls (drop machine in the left panel): hold **Space** or **Down** to pull the lever, release to drop a ball in at the top. A longer pull drops it faster.

## Open and run
1. Install **Godot 4.7.2 stable** (standard build, not .NET).
2. Godot Project Manager → **Import** → pick this folder's `project.godot`.
3. Press **F5** (or the Play button) to run `scenes/main.tscn`.

Headless checks from the terminal:
```bash
godot --headless --path . --quit
godot --headless --path . -s tests/test_machine.gd
```

## Docs
- [Core concepts](docs/Pinball_Loop_Core_Concepts.md)
- [Project planner](docs/Pinball_Loop_Project_Planner.md)
- [CLAUDE.md](CLAUDE.md) — engine decisions and conventions for Claude Code

## Related ideas (not in this folder)
Draw Roguelike and Animal Powerhouse stay under the Game TBD umbrella until they have their own documents.
