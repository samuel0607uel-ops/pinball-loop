# Pinball Loop – Core Concepts

**Status:** Living design document. For what is committed, the single next slice, and the open questions, see `Pinball_Loop_Project_Planner.md` (updated 2026-12-03). Placeholders in the Godot 4.7 project are not locked rules.

**Working Title:** Pinball Loop (or Tower Drop / Spire Drop)

**Genre:** Roguelike Tower Climber / Drop Machine Hybrid
**Scope:** Small, focused standalone game.
**Visual Style:** High-resolution pixel art (crisp 16/32-bit style).
**Core Fantasy:** You climb an endless tower by operating a vertical drop machine (pachinko/Plinko-style) that generates resources. You never truly lose. The backpack is a Backpack Battles-style grid.

## Screen Layout
- **Left half:** Vertical drop machine (Playroom). Pull a stick/lever to inject a ball into the top. Ball bounces off pegs and lands in one of the bottom holes.
- **Top right (< quarter screen):** Ongoing tower loop window — character avatar continuously climbing/looping upward in the tower shaft. The current panel is 320×108 inside the 640×360 view.
- **Right side below tower window:** Backpack Battles-style inventory grid (items have shapes, adjacency synergies/fusions). Coin counter, upgrades, gear stats.

## Drop Machine Mechanics
- Pull stick → inject ball → ball falls and bounces → lands in one of **10 landing holes**.
- **10 holes** chosen as the starting optimal amount (research: classic Plinko often uses 9 slots / 8 rows; 10–13 is the balanced “sweet spot” for readability, variance, and engagement. 10 is clean, not crowded, and works well for pixel-art UI).
- Holes determine rewards (coins, items, temporary buffs, gear pieces, etc.). Exact rewards TBD. The build pays placeholder coins only.
- Peg layouts can randomize or change by tower stage. Higher stages add complexity. The build has one fixed peg field and first-pass physics constants.
- Coins and items feed the backpack system. Item drops from holes are not built yet. The backpack still uses a debug tray of shapes.
- “Death” in the tower loop does not end the run — machine resets and you continue. How that looks is still open. It is not built.

## Core Loop
- Your avatar is locked in a small top-right vertical loop inside a section of the tower.
- You operate the drop machine on the left to generate coins and items.
- Successful drops continuously generate resources.
- Resources are used in the backpack (arrange items for synergies) and spent on machine upgrades/gear that help climb higher. The build has placeholder synergies, a stand-in fusion, a strength hook, and two payout upgrades. Real gear and upgrade trees are still open.
- The drop machine is your vehicle for ascending the tower.
- Bosses (and very rarely regular mobs) drop items. The build shows the five-wave order with a placeholder timer. It has no encounter table and no item drops.

## No Failure State
- The player **never loses**.
- If the character in the loop “dies,” the run does not end.
- The save can always be continued. The build has one local auto-load save for that. There is no title screen, no extra slot, and no offline progress.
- The avatar keeps climbing (or you can resume climbing) until the top of the tower.
- You immediately respond and keep going — death is just a momentary interruption, not a reset.

## Tower Structure & Progression
- Player can choose which level / stage in the tower to start the loop in. The build's stage select jumps among stages already reached. Every stage currently runs the same five waves. There is no roster of unique stages and no unlock tree.
- There is a button for **auto climb up** (passive or automated ascent between active sessions). The button and a placeholder progress number exist and are saved. What that progress means, and between-session AFK climb, are still open. Nothing reads the progress number yet.
- Each tower stage consists of **five waves**:
  1. Common enemy
  2. Common enemy
  3. Elite
  4. Common enemy
  5. Level boss
- Regular mobs appear very rarely outside of these structured waves.
- Items, coins, and upgrades are collected continuously as you play.
- Meta / persistent progression exists so you can always pick up where you left off or jump to a preferred stage. The committed save covers stage position, coins, the two upgrade levels, placed backpack items, and auto-climb. It is not a prestige system or a second meta currency.

## Key Systems
- **Coin Economy:** Earned from drop holes → spent on machine upgrades and gear. Real upgrade trees and gear types are TBD. The spend sink in the build is two placeholder payout upgrades.
- **Backpack (Backpack Battles style):** Grid inventory, item shapes, adjacency synergies and fusions. Strength of backpack influences climb effectiveness and ball abilities. The build derives a placeholder strength from how many items are placed: it scales climb speed, and it tints balls. Real rules, recipes, and ball abilities are TBD.
- **Drop Variety:** Peg layouts and hole reward tables change with height/stage. Not built. One layout and one fake coin table are in data.
- **Auto Climb Button:** Allows passive progress while you focus on the drop machine. See above for what is still open.
- **Stage Selection:** Freedom to start at any previously reached or unlocked level. "Unlocked" beyond "already reached" is TBD.

## Multi-ball & Performance

Multi-ball is a core late-game power fantasy. Balls interact with pegs, with each other, and with special effects. Extreme scaling is encouraged: characters, balls, and enemies all become ridiculously strong together.

The build has the hooks below as stand-ins. They do not close the design. Fusion, split, magnetism, type reactions, and the swarm's drain / pay / move switches are off unless turned on in data. No ball-count number is locked.

### Multi-ball interactions (real rules still open)
- Ball-to-ball collisions (momentum transfer, fusion, explosion, magnetic attraction, etc.). Bounce between live balls is in the sim. Fusion, split, magnetism, and a type-reaction consume are separate off-by-default stand-ins. Recipes, caps, polarities, the type chart, and how the stand-ins combine are TBD.
- Splitting / doubling pegs and chain reactions. The split stand-in is a first peg bounce, once per ball, not a doubling peg and not a chain.
- Material and type reactions between balls. Every live ball carries a placeholder type. Lever drops all share one default type, so ordinary play does not mix types.
- Backpack-driven ball abilities that scale into absurd territory. The current hook is a tint when backpack strength is above zero. It does not change physics.
- Swarm / cluster behaviors when numbers get high. Drops refused at the live-ball cap join one cluster drawn beside the injector. Real swarm rules (pay, move, drain, collide, merge) and budgets are TBD. The drain, pay, and move stand-ins exist and are off.

### Performance requirements
- Must run smoothly on typical consumer hardware (most people’s computers).
- No specific ball-count numbers are locked; these are design targets to be determined during implementation. The cap in data is a placeholder. `tests/test_machine.gd` stress-checks 200 / 500 / 1000 balls and prints timings. Those prints are measurements, not a locked budget.
- Techniques, and where the build is:
  - Hard cap on fully simulated physics balls. In the build. Overflow never enters the live sim.
  - Overflow merging into single “swarm” or “cluster” objects that represent many balls visually and mechanically. The cluster stand-in is in the build (a few drawn circles plus a count). Mechanical rules are still the open questions above.
  - Particle / sprite stand-ins for excess visuals. **Not built. This is the next slice.** Live balls are still one circle each in the machine's single draw pass.
  - Object pooling, simplified distant collisions, and optional performance mode. Not built. They follow the particle stand-in, one slice at a time.
- Goal: late-game screen-filling cascades that *feel* enormous while the actual simulation stays light and stable.

## Notes / Loose Ends for Further Elaboration

These stay open. A placeholder in the repo does not decide them. The planner keeps the full list, including save, stage-count, AFK, and combat questions the code marks `TODO(design)`.

- Exact hole reward tables (10 holes).
- Peg physics and randomization.
- Upgrade trees and gear types.
- How “death” in the loop is visually/mechanically handled.
- Item drop rates and boss items.
- Precise backpack synergy rules, fusion recipes, and ball abilities.
- Win condition (reaching the absolute top?) and what happens after.
- Any Echo / previous-run elements (optional, not core).
- Concrete multi-ball interaction rules and fusion/split caps.
- Whether the overflow swarm collides or merges, and its real pay / move / drain rules.
- Final performance budgets. Particle stand-ins, pooling, simplified distant collisions, and an optional performance mode are still ahead.
- Final title among Pinball Loop / Tower Drop / Spire Drop.

## Related Concepts (Separate Documents)
These are tracked here only as placeholders and will get their own documents later. They are out of this repository:
- Idea 2: Draw Roguelike
- Idea 3: Animal Powerhouse
