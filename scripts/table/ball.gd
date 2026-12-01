extends RigidBody2D
## Pinball. Body settings (CCD, material, layers, no sleep) live in table.tscn.
## CCD is Cast Ray on purpose: in Godot 2D physics, Cast Shape let the ball through the thin
## segment walls from ~1800 px/s and flung it after teleports (tests/test_table.gd covers both).
## This script: speed cap, out-of-bounds safety net, reset to the plunger lane, placeholder art.

## Hard cap in px/s. Keeps per-tick travel well under CCD's comfort zone after a monster hit.
@export var max_speed: float = 2000.0
## World-space rect. Leaving it (tunneled, glitched out) resets the ball. The Drain is the normal exit.
@export var bounds: Rect2 = Rect2(0, 0, 320, 360)
@export var color: Color = Color(0.85, 0.87, 0.92)

var _spawn: Transform2D
var _reset_pending: bool = false


func _ready() -> void:
	_spawn = global_transform


## Back to the plunger lane. Applied in _integrate_forces, the only safe place to teleport a RigidBody2D.
## No failure state: draining is just a respawn.
func reset() -> void:
	_reset_pending = true


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _reset_pending or not bounds.has_point(state.transform.origin):
		_reset_pending = false
		state.transform = _spawn
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0
	else:
		state.linear_velocity = state.linear_velocity.limit_length(max_speed)


func _draw() -> void:
	var r: float = (($CollisionShape2D as CollisionShape2D).shape as CircleShape2D).radius
	draw_circle(Vector2.ZERO, r, color)
	draw_circle(Vector2(-r, -r) * 0.35, r * 0.3, Color.WHITE)  # spins with the body, so you can see it roll
