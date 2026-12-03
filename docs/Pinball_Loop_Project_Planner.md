# Pinball Loop – Project Planner

**Status:** Organized from the current core concepts (2026-12-01). Workstream D closed 2026-12-04 (see 3.D).  
**Working titles:** Pinball Loop / Tower Drop / Spire Drop  
**Genre:** Roguelike tower climber / drop-machine hybrid  
**Scope:** Small, focused standalone game  
**Visual style:** High-resolution pixel art (crisp 16/32-bit)

This planner is the working breakdown of *Pinball_Loop_Core_Concepts.md*. It does not add new locked design decisions. Open questions stay open.

---

## 1. Project snapshot

**Core fantasy:** Climb an endless tower by operating a vertical drop machine (pachinko/Plinko-style) that generates resources. You never truly lose. Inventory is a Backpack Battles-style grid.

**Screen layout**
- Left half: drop machine (Playroom). Pull a stick/lever, ball bounces off pegs, lands in one of 10 holes.
- Top right (less than a quarter screen): tower loop window — avatar climbing in the shaft.
- Right side below that: backpack grid, coin counter, upgrades, gear stats.

**Non-negotiables already decided**
- No failure state: death is a brief interruption, not a run reset. Saves always continue.
- 10 landing holes is the starting number (balanced, readable, pixel-art friendly). Exact hole rewards are still TBD.
- Five waves per tower stage: common, common, elite, common, level boss.
- Stage select for previously reached/unlocked levels, plus an auto-climb button.
- Late-game multi-ball power fantasy, with performance kept smooth on typical consumer hardware.
- No specific ball-count numbers are locked; those stay design targets for implementation.

**Intentionally out of this project folder**
- Idea 2: Draw Roguelike
- Idea 3: Animal Powerhouse  
These remain tracked under the Game TBD umbrella and should get their own documents later.

---

## 2. Recommended folder layout

Use this layout on both the shared bot computer and the user's desktop project folder.

```
Pinball Loop/
  README.md
  docs/
    Pinball_Loop_Core_Concepts.md
    Pinball_Loop_Project_Planner.md
  art/          # style refs, mockups, prompt packs
  refs/         # research, comparable games, notes
  proto/        # added when a prototype exists
```

**Desktop target:** a folder named `Pinball Loop` on the user's desktop, used as the project folder.

**Naming note:** "Game TBD" (sometimes seen or heard as "game T V D") is the umbrella for several early ideas, not just this game. Do not blindly rename the whole Game TBD folder to Pinball Loop, or the other two ideas get mixed in. Pinball Loop materials should live in `Pinball Loop`. Game TBD can keep the placeholders for Ideas 2 and 3.

---

## 3. Workstreams

Work through these in order where later systems depend on earlier ones. Details stay flexible until they are decided.

### A. Foundation (playable core)
- Drop machine: pull stick, peg bounce, 10 holes, basic rewards.
- Tower loop window: avatar climbing in the top-right frame.
- First-pass backpack grid on the right (place items, even if synergies are simple).
- Coin counter and a minimal spend sink (one or two machine upgrades).

### B. Progression
- Five-wave stage structure (common / common / elite / common / boss).
- Auto-climb button.
- Stage selection for reached or unlocked levels.
- Persistent meta-progression so a session can always be continued.

### C. Backpack depth
- Item shapes, adjacency synergies, and fusions (Backpack Battles style).
- How backpack strength feeds climb effectiveness and ball abilities.

### D. Multi-ball and performance — closed (2026-12-04)
- Goal: cascades that *feel* huge while the simulation stays light. No locked ball-count numbers.
- Landed as data-tunable placeholders in `data/machine.json` (none locked):
  - Ball-to-ball: collision, plus fusion, split, magnetism and type-reaction stand-ins (off in data).
  - Physics cap: the live-ball budget. Live cap = min(`budget.live_balls`, `sim.max_balls`); 250 is a placeholder (retune after a weak-laptop run). It caps fully simulated balls only, not the funnel pile, and does not follow frame time.
  - Overflow: lever drops past the live cap wait in the overflow funnel (always-on release, funnel combo and fade). Swarm pay / move / collide stand-ins stay as built (pay off in data; move and collide inert since the funnel; `swarm.drain` superseded).
  - Particle stand-ins, already built and off in data: `particles.enabled` (live balls) and `swarm.particles` (funnel pile).
  - Object pooling and simplified distant collisions (off in data).
- Left open (see section 4): remaining swarm rules, split refusal at the budget, and a visible performance-mode settings toggle.

### E. Presentation and closure
- High-res pixel-art framing of machine + tower window + backpack.
- Death/respawn presentation (animation, brief pause, machine reset).
- Visual theme shifts by tower height.
- Win condition (top of the tower?) and what happens after.
- Optional Echo / previous-run elements — not core.
- May move here from D: a visible performance-mode settings toggle (still unspecified). The default-off `swarm.particles` hook is already built.

---

## 4. Open questions (do not treat as decided)

- Exact reward tables for the 10 holes.
- Peg physics and how layouts randomize by stage.
- Upgrade trees and gear types.
- How death in the loop looks and feels.
- Item drop rates and what boss items do.
- Precise backpack synergy rules.
- Win condition and post-top loop.
- Whether Echo / previous-run elements are in or out.
- Concrete multi-ball interaction rules and any fusion/split caps.
- Final performance budgets (the 250 live-ball budget is a placeholder; retune after a run on a weak laptop).
- Swarm pay, move, collide, merge, and drain rate. Reopen when something in normal play (a backpack ball ability, split, or an upgrade) can actually reach the live-ball budget.
- Whether a split refused at the live-ball budget sends its extra half to the funnel.
- A visible performance-mode settings toggle (may move to E; still unspecified). `swarm.particles` is already built.
- Final title among Pinball Loop / Tower Drop / Spire Drop.

---

## 5. Suggested next steps after the desktop folder exists

1. Keep this planner and the core concepts as the source of truth in `Pinball Loop/docs/`.
2. Decide the first prototype slice from Workstream A (drop + tower window + bare backpack).
3. When that slice is clearly specified, hand implementation to Builder / the Chief as appropriate.
4. Leave Ideas 2 and 3 parked in Game TBD until they get their own docs.

---

## 6. Source files

- Core concepts: `docs/Pinball_Loop_Core_Concepts.md`
- This planner: `docs/Pinball_Loop_Project_Planner.md`
- Shared-computer originals also live alongside the Game TBD umbrella folder.
