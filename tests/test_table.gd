extends SceneTree
## Headless smoke test for the pinball table. Exit code 0 = pass.
##   godot --headless --path . --fixed-fps 240 -s tests/test_table.gd
## --fixed-fps 240 = one physics tick per frame, so it runs faster than real time.

var _fails: PackedStringArray = []


func _initialize() -> void:
	var table: Node = (load("res://scenes/table.tscn") as PackedScene).instantiate()
	root.add_child(table)
	var ball := table.get_node("Ball") as RigidBody2D
	var spawn: Vector2 = ball.position

	# 1. Ball settles in the plunger lane.
	await _ticks(240)
	_check(ball.position.distance_to(spawn) < 12.0, "ball didn't settle in lane: %s" % ball.position)

	# 2. A full-pull plunge loops the ball over the top arc.
	Input.action_press(&"launch")
	await _ticks(240)
	Input.action_release(&"launch")
	var top: float = await _highest(ball, 480)
	_check(top < 40.0, "full plunge only reached y=%.0f" % top)

	# 3. Hands off: it drains between the flippers and respawns in the lane.
	var back: bool = false
	for _i: int in 240 * 20:
		await physics_frame
		if ball.position.distance_to(spawn) < 12.0:
			back = true
			break
	_check(back, "ball never drained back to the lane, stuck at %s" % ball.position)

	# 4. Drop the ball on the left flipper near its tip, flip: it should fly up the table.
	PhysicsServer2D.body_set_state(ball.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, Vector2(125, 295)))
	PhysicsServer2D.body_set_state(ball.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
	await _ticks(40)
	Input.action_press(&"flip_left")
	top = await _highest(ball, 240)
	Input.action_release(&"flip_left")
	_check(top < 150.0, "left flipper shot only reached y=%.0f" % top)

	print("table smoke test: ", "PASS" if _fails.is_empty() else "FAIL")
	quit(0 if _fails.is_empty() else 1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)


func _ticks(n: int) -> void:
	for _i: int in n:
		await physics_frame


## Smallest y (highest point on screen) the ball reaches over n ticks.
func _highest(ball: Node2D, n: int) -> float:
	var top: float = INF
	for _i: int in n:
		await physics_frame
		top = minf(top, ball.position.y)
	return top
