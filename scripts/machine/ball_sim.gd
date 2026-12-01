@abstract
class_name BallSim
extends RefCounted
## The port boundary for ball physics (CLAUDE.md: custom sim, not a RigidBody2D per ball).
## Everything the game knows about balls goes through these calls, so the hot loop can move
## to C# or GDExtension by writing another subclass. GDBallSim is the GDScript version.
##
## World: a box (half-plane walls left/right/top), static circles (pegs and hole dividers),
## and a row of holes along the bottom. A ball whose center reaches the hole floor has
## landed and is removed. Units are px, px/s, seconds, in machine-panel coordinates.


## Static world + tunables. cfg is data/machine.json; circles are pegs and divider pieces.
@abstract func setup(cfg: Dictionary, circle_pos: PackedVector2Array, circle_rad: PackedFloat32Array) -> void


## Add a ball. False when the sim is at its cap (the caller owns what happens to overflow).
@abstract func spawn(pos: Vector2, vel: Vector2) -> bool


## Advance one fixed step. Call with the same dt every time for reproducible runs.
@abstract func step(dt: float) -> void


## Number of live balls.
@abstract func count() -> int


## Live ball centers, for batched drawing. Read-only use.
@abstract func positions() -> PackedVector2Array


## Live ball velocities. Read-only use (tests, effects).
@abstract func velocities() -> PackedVector2Array


## Hole index (0..holes-1) of every ball that landed since the last call, or -1 for a ball
## recycled because it left the box or went non-finite. Clears the list.
@abstract func take_landed() -> PackedInt32Array
