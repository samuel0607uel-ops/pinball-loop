extends RigidBody2D
## Flipper = RigidBody2D frozen in KINEMATIC mode, rotated by code every physics tick.
## The engine derives angular velocity from the rotation change, so the ball gets the real
## surface speed at the contact point (tip shots hit hardest), and a held flipper is a rock.
## Why not PinJoint2D + torque: Godot 2D joints are soft, so the flipper sags under the ball,
## wobbles at the stops, and stroke speed depends on mass ratios instead of one number.
## Pivot = this node's origin. Polygon points along +X (left) or -X (right).

@export var action: StringName = &"flip_left"
## Degrees, + is clockwise on screen. Left: rest 30, up -25. Right (mirrored polygon): rest -30, up 25.
## Set the node's rotation in the scene to rest_angle so the editor matches the game.
@export var rest_angle: float = 30.0
@export var up_angle: float = -25.0
## Rad/s. Rising is the "boost": a solenoid kick, ~2.5x faster than the spring return.
## 30 rad/s ~ a real flipper (55 deg stroke in ~32 ms).
@export var up_speed: float = 30.0
@export var down_speed: float = 12.0
@export var color: Color = Color(0.9, 0.45, 0.3)


func _ready() -> void:
	# The whole approach depends on this, so the script enforces it rather than the inspector.
	freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	freeze = true


func _physics_process(delta: float) -> void:
	var up: bool = Input.is_action_pressed(action)
	var target: float = deg_to_rad(up_angle if up else rest_angle)
	rotation = move_toward(rotation, target, (up_speed if up else down_speed) * delta)


func _draw() -> void:
	draw_colored_polygon(($CollisionPolygon2D as CollisionPolygon2D).polygon, color)
