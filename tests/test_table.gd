extends SceneTree
## Headless tests for the pinball table. Exit code 0 = pass.
##   godot --headless --path . --fixed-fps 240 -s tests/test_table.gd
## Every wait is counted in physics ticks (240 Hz), so runs are deterministic.

const DRAIN_Y: float = 330.0  # just under the resting flipper tips: past this the ball is draining
const LANE_X: float = 292.0  # inner wall of the plunger lane
const GATE_Y: float = 140.0  # top of that wall, where the one-way lane gate starts
const BALL_R: float = 6.0

var _fails: PackedStringArray = []
var _ball: RigidBody2D


func _initialize() -> void:
	var scene := load("res://scenes/table.tscn") as PackedScene
	var table: Node = scene.instantiate()
	root.add_child(table)

	# Flippers are frozen kinematic in the scene file itself, not only via flipper.gd, so an
	# unscripted flipper can't fall. (Read from the file: at runtime the script masks it.)
	var state: SceneState = scene.get_state()
	for i: int in state.get_node_count():
		if String(state.get_node_name(i)).ends_with("Flipper"):
			var props: Dictionary = {}
			for j: int in state.get_node_property_count(i):
				props[state.get_node_property_name(i, j)] = state.get_node_property_value(i, j)
			_check(props.get(&"freeze") == true and props.get(&"freeze_mode") == RigidBody2D.FREEZE_MODE_KINEMATIC,
					"%s isn't frozen kinematic in table.tscn" % state.get_node_name(i))

	# Ball body flags are the intended prototype values. The editor drops default values from
	# .tscn on save, so this check is what keeps them pinned.
	var b := table.get_node("Ball") as RigidBody2D
	_check(b.mass == 1.0 and b.gravity_scale == 1.0 and not b.lock_rotation and not b.contact_monitor
			and b.max_contacts_reported == 0 and not b.can_sleep and b.continuous_cd == RigidBody2D.CCD_MODE_CAST_RAY
			and b.angular_damp_mode == RigidBody2D.DAMP_MODE_REPLACE and b.angular_damp == 1.0,
			"ball body flags differ from the intended prototype values")
	_ball = table.get_node("Ball") as RigidBody2D
	var left := table.get_node("LeftFlipper") as Node2D
	var right := table.get_node("RightFlipper") as Node2D
	var spawn: Vector2 = _ball.position
	var path: Array[Vector2]

	# Key map: each game key drives exactly one game action (built-in ui_* actions aside).
	for key: Array in [[KEY_SPACE, 0, &"launch"], [KEY_DOWN, 0, &"launch"], [KEY_Z, 0, &"flip_left"],
			[KEY_X, 0, &"flip_right"], [KEY_SHIFT, KEY_LOCATION_LEFT, &"flip_left"], [KEY_SHIFT, KEY_LOCATION_RIGHT, &"flip_right"]]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key[0]
		ev.location = key[1]
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(a: StringName) -> bool: return not String(a).begins_with("ui_") and InputMap.event_is_action(ev, a))
		_check(hits.size() == 1 and hits[0] == key[2], "%s (location %d) maps to %s, expected %s" % [OS.get_keycode_string(key[0]), key[1], hits, key[2]])

	# Ball settles in the plunger lane.
	await _ticks(240)
	_check(_ball.position.distance_to(spawn) < 12.0, "ball didn't settle in lane: %s" % _ball.position)

	# Weak plunge (a one-tick tap): can't reach the gate, stays in the lane, falls back to rest.
	path = await _plunge(1, 480)
	_check(_box(path).position.y > GATE_Y, "weak plunge rose past the lane top to y=%.0f" % _box(path).position.y)
	_check(_stayed_in_lane(path), "weak plunge left the lane (min x=%.0f)" % _box(path).position.x)
	_check(_ball.position.distance_to(spawn) < 12.0, "weak plunge didn't fall back to rest: %s" % _ball.position)

	# Full plunge: stays inside the zero-thickness lane wall on the way up, passes the one-way gate,
	# clears the top arc and comes down in the playfield.
	path = await _plunge(240, 480)
	_check(_stayed_in_lane(path), "full plunge crossed the lane wall on the way up")
	_check(_box(path).position.y < 40.0, "full plunge only reached y=%.0f" % _box(path).position.y)
	_check(_box(path).position.x < LANE_X - 20.0, "full plunge never reached the playfield")

	# Hands off: it drains through the resting-flipper gap and respawns in the lane.
	_check(await _respawns(spawn, 240 * 20), "ball never drained back to the lane, stuck at %s" % _ball.position)

	# Inlane guides feed the resting flippers and nothing wedges at the guide/flipper junctions.
	for x: float in [30.0, 80.0, 220.0, 270.0]:
		_place(Vector2(x, 230.0))
		_check(await _respawns(spawn, 240 * 5), "ball dropped on a guide at x=%.0f got stuck at %s" % [x, _ball.position])

	# One-way gate: a ball coming round the dome clockwise, or dropped onto the gate, must not
	# fall back into the lane; it rolls off into the playfield.
	for start: Array in [[Vector2(200, 20), Vector2(700, 0)], [Vector2(298, 118), Vector2.ZERO]]:
		_place(start[0], start[1])
		path = await _trace(240)
		_check(not path.any(func(q: Vector2) -> bool: return q.x > LANE_X + BALL_R - 2.0 and q.y > GATE_Y + BALL_R),
				"ball from %s fell into the lane through the gate" % start[0])
		_check(_ball.position.x < LANE_X, "ball from %s ended at %s, not in the playfield" % [start[0], _ball.position])

	# Zero-thickness walls at the 2000 px/s speed cap: the ball must bounce, never pass through.
	for hit: Array in [
			[Vector2(270, 200), Vector2(2000, 0), "lane wall from the playfield", func(q: Vector2) -> bool: return q.x < LANE_X],
			[Vector2(302, 250), Vector2(-2000, 0), "lane wall from the lane", func(q: Vector2) -> bool: return q.x > LANE_X],
			[Vector2(302, 200), Vector2(2000, 0), "right outer wall", func(q: Vector2) -> bool: return q.x < 312.0],
			[Vector2(40, 200), Vector2(-2000, 0), "left wall", func(q: Vector2) -> bool: return q.x > 8.0],
			[Vector2(160, 60), Vector2(0, -2000), "dome top", func(q: Vector2) -> bool: return q.y > 8.0],
			[Vector2(60, 200), Vector2(0, 2000), "left guide", func(q: Vector2) -> bool: return q.y < 240.0 + (q.x - 8.0) * 54.0 / 95.0]]:
		_place(hit[0], hit[1])
		path = await _trace(60)
		_check(path.all(hit[3]), "ball at the speed cap went through the %s" % hit[2])

	# Each flipper: ball resting 25 px out along it, flip, it should fly up the table.
	for side: Array in [[&"flip_left", left, 1.0], [&"flip_right", right, -1.0]]:
		_place((side[1] as Node2D).position + Vector2(25.0 * side[2], 0.0))
		await _ticks(40)
		Input.action_press(side[0])
		path = await _trace(240)
		Input.action_release(side[0])
		_check(_box(path).position.y < 150.0, "%s shot only reached y=%.0f" % [side[0], _box(path).position.y])
		await _ticks(60)

	# Both flippers held: a ball coming down the middle must not get through the raised tips.
	Input.action_press(&"flip_left")
	Input.action_press(&"flip_right")
	await _ticks(30)
	for x: float in [146.0, 150.0, 154.0]:
		_place(Vector2(x, 100.0))
		path = await _trace(480)
		var box: Rect2 = _box(path)
		_check(box.end.y < DRAIN_Y and box.end.x < LANE_X, "ball dropped at x=%.0f drained past both raised flippers" % x)
	Input.action_release(&"flip_left")
	Input.action_release(&"flip_right")

	print("table tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)


func _ticks(n: int) -> void:
	for _i: int in n:
		await physics_frame


## Ball positions over the next n ticks.
func _trace(n: int) -> Array[Vector2]:
	var path: Array[Vector2] = []
	for _i: int in n:
		await physics_frame
		path.append(_ball.position)
	return path


## Bounding box of a path: position = (min x, min y), end = (max x, max y).
func _box(path: Array[Vector2]) -> Rect2:
	var box := Rect2(path[0], Vector2.ZERO)
	for p: Vector2 in path:
		box = box.expand(p)
	return box


## True if the ball stayed fully inside the plunger lane until it rose past the gate.
func _stayed_in_lane(path: Array[Vector2]) -> bool:
	for q: Vector2 in path:
		if q.y < GATE_Y:
			return true
		if q.x < LANE_X + BALL_R - 2.0:
			return false
	return true


## True once the ball is back at its spawn in the lane (drained + reset) within n ticks,
## and still resting there a quarter second later (not knocked out of the lane by the teleport).
func _respawns(spawn: Vector2, n: int) -> bool:
	for _i: int in n:
		await physics_frame
		if _ball.position.distance_to(spawn) < 12.0:
			await _ticks(60)
			return _ball.position.distance_to(spawn) < 12.0
	return false


## Hold launch for hold ticks, release, return the ball's path for the next watch ticks.
func _plunge(hold: int, watch: int) -> Array[Vector2]:
	Input.action_press(&"launch")
	await _ticks(hold)
	Input.action_release(&"launch")
	return await _trace(watch)


## Teleport the ball (table coordinates) with a given velocity.
func _place(pos: Vector2, vel: Vector2 = Vector2.ZERO) -> void:
	var rid: RID = _ball.get_rid()
	PhysicsServer2D.body_set_state(rid, PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, pos))
	PhysicsServer2D.body_set_state(rid, PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, vel)
	PhysicsServer2D.body_set_state(rid, PhysicsServer2D.BODY_STATE_ANGULAR_VELOCITY, 0.0)
