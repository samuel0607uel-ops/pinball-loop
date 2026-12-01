# Pinball Loop – Core Concepts

**Working Title:** Pinball Loop (or Tower Drop / Spire Drop)

**Genre:** Roguelike Tower Climber / Drop Machine Hybrid  
**Scope:** Small, focused standalone game.  
**Visual Style:** High-resolution pixel art (crisp 16/32-bit style).  
**Core Fantasy:** You climb an endless tower by operating a vertical drop machine (pachinko/Plinko-style) that generates resources. You never truly lose. The backpack is a Backpack Battles-style grid.

## Screen Layout
- **Left half:** Vertical drop machine (Playroom). Pull a stick/lever to inject a ball into the top. Ball bounces off pegs and lands in one of the bottom holes.
- **Top right (< quarter screen):** Ongoing tower loop window — character avatar continuously climbing/looping upward in the tower shaft.
- **Right side below tower window:** Backpack Battles-style inventory grid (items have shapes, adjacency synergies/fusions). Coin counter, upgrades, gear stats.

## Drop Machine Mechanics
- Pull stick → inject ball → ball falls and bounces → lands in one of **10 landing holes**.
- **10 holes** chosen as the starting optimal amount (research: classic Plinko often uses 9 slots / 8 rows; 10–13 is the balanced “sweet spot” for readability, variance, and engagement. 10 is clean, not crowded, and works well for pixel-art UI).
- Holes determine rewards (coins, items, temporary buffs, gear pieces, etc.). Exact rewards TBD.
- Peg layouts can randomize or change by tower stage. Higher stages add complexity.
- Coins and items feed the backpack system.
- “Death” in the tower loop does not end the run — machine resets and you continue.

## Core Loop
- Your avatar is locked in a small top-right vertical loop inside a section of the tower.
- You operate the drop machine on the left to generate coins and items.
- Successful drops continuously generate resources.
- Resources are used in the backpack (arrange items for synergies) and spent on machine upgrades/gear that help climb higher.
- The drop machine is your vehicle for ascending the tower.
- Bosses (and very rarely regular mobs) drop items.

## No Failure State
- The player **never loses**.
- If the character in the loop “dies,” the run does not end.
- The save can always be continued.
- The avatar keeps climbing (or you can resume climbing) until the top of the tower.
- You immediately respond and keep going — death is just a momentary interruption, not a reset.

## Tower Structure & Progression
- Player can choose which level / stage in the tower to start the loop in.
- There is a button for **auto climb up** (passive or automated ascent between active sessions).
- Each tower stage consists of **five waves**:
  1. Common enemy
  2. Common enemy
  3. Elite
  4. Common enemy
  5. Level boss
- Regular mobs appear very rarely outside of these structured waves.
- Items, coins, and upgrades are collected continuously as you play.
- Meta / persistent progression exists so you can always pick up where you left off or jump to a preferred stage.

## Key Systems
- **Coin Economy:** Earned from drop holes → spent on machine upgrades and gear.
- **Backpack (Backpack Battles style):** Grid inventory, item shapes, adjacency synergies and fusions. Strength of backpack influences climb effectiveness.
- **Drop Variety:** Peg layouts and hole reward tables change with height/stage.
- **Auto Climb Button:** Allows passive progress while you focus on the drop machine.
- **Stage Selection:** Freedom to start at any previously reached or unlocked level.

## Multi-ball & Performance

Multi-ball is a core late-game power fantasy. Balls interact with pegs, with each other, and with special effects. Extreme scaling is encouraged: characters, balls, and enemies all become ridiculously strong together.

### Multi-ball interactions (to be designed)
- Ball-to-ball collisions (momentum transfer, fusion, explosion, magnetic attraction, etc.).
- Splitting / doubling pegs and chain reactions.
- Material and type reactions between balls.
- Backpack-driven ball abilities that scale into absurd territory.
- Swarm / cluster behaviors when numbers get high.

### Performance requirements
- Must run smoothly on typical consumer hardware (most people’s computers).
- No specific ball-count numbers are locked; these are design targets to be determined during implementation.
- Techniques to explore:
  - Hard cap on fully simulated physics balls.
  - Overflow merging into single “swarm” or “cluster” objects that represent many balls visually and mechanically.
  - Particle / sprite stand-ins for excess visuals.
  - Object pooling, simplified distant collisions, and optional performance mode.
- Goal: late-game screen-filling cascades that *feel* enormous while the actual simulation stays light and stable.

## Notes / Loose Ends for Further Elaboration
- Exact hole reward tables (10 holes).
- Peg physics and randomization.
- Upgrade trees and gear types.
- How “death” in the loop is visually/mechanically handled.
- Item drop rates and boss items.
- Precise backpack synergy rules.
- Win condition (reaching the absolute top?) and what happens after.
- Any Echo / previous-run elements (optional, not core).
- Concrete multi-ball interaction rules and fusion/split caps.
- Final performance budgets and swarm implementation details.

## Related Concepts (Separate Documents)
These are tracked here only as placeholders and will get their own documents later:
- Idea 2: Draw Roguelike
- Idea 3: Animal Powerhouse
