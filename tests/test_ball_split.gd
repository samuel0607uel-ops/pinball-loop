extends SceneTree
## Headless tests for the ball-to-ball split stand-in (data/machine.json "split"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_ball_split.gd
## The stand-in is off in data. Checks that need it on set it on a machine's own in-memory cfg (fusion left
## at its data default, off); the split rule (kick) is read from data, never hard-coded here. No hook is drawn.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## The playtested drop-machine feel this slice must not retune (same snapshot as test_ball_fusion).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion's fusion-off snapshot of the seeded 50-ball burst: with split off it must still match.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558

var _fails: PackedStringArray = []


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("split") and not data.sim.has("split") and data.split.enabled == false,
			"split stand-in must sit outside sim and be off in data: %s" % [data.get("split")])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): a ball dropped onto a peg bounces off it and stays one ball.
	var m: DropMachine = await _machine(false)
	var sim := m.sim as GDBallSim
	_onto_peg(m)
	var peak: int = _drain(m)
	_check(sim.static_bounces > 0 and peak == 1 and sim.splits == 0 and _sum(m.hole_hits) == 1,
			"split off, peg hit: %d bounces, peak %d live, %d splits, %d landed" % [sim.static_bounces, peak, sim.splits, _sum(m.hole_hits)])
	m.free()

	# Off: the 50-ball burst lands and bounces exactly as test_ball_fusion records; nothing split.
	m = await _machine(false)
	_burst(m)
	sim = m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.splits == 0 and sim.fusions == 0,
			"split off, burst: holes %s, %d bounces, %d splits (want %s, %d, 0)" % [m.hole_hits, sim.static_bounces, sim.splits, BURST_HOLES, BURST_BOUNCES])
	m.free()

	# On: at its first peg bounce one ball becomes two live balls at the contact point, moving as the
	# unsplit ball would, -/+ kick sideways (checked against a split-off twin in lockstep).
	var kick := Vector2(float(data.split.kick), 0.0)
	var off: DropMachine = await _machine(false)
	m = await _machine(true)
	sim = m.sim as GDBallSim
	_onto_peg(off)
	_onto_peg(m)
	for _t: int in HZ:
		off.tick()
		m.tick()
		if sim.splits > 0:
			break
	var p: PackedVector2Array = m.sim.positions()
	var v: PackedVector2Array = m.sim.velocities()
	var p0: Vector2 = off.sim.positions()[0]
	var v0: Vector2 = off.sim.velocities()[0]
	_check(sim.splits == 1 and m.sim.count() == 2 and p[0] == p0 and p[1] == p0
			and v[0].is_equal_approx(v0 - kick) and v[1].is_equal_approx(v0 + kick),
			"split on, peg hit: %d splits, %d live at %s moving %s (unsplit %s moving %s, kick %s)" % [sim.splits, m.sim.count(), p, v, p0, v0, kick])
	peak = _drain(m)
	_check(sim.splits == 1 and peak == 2 and _sum(m.hole_hits) == 2 and m.recycled == 0 and m.overflow == 0 and m.swarm == 0,
			"split on, after: %d splits, peak %d live, %d landed, overflow %d, swarm %d" % [sim.splits, peak, _sum(m.hole_hits), m.overflow, m.swarm])
	off.free()
	m.free()

	# On, cap full (in-memory cap 1): the split is refused, the ball goes on exactly as if split were off,
	# and neither overflow nor the swarm grows.
	off = await _machine(false)
	m = await _machine(true, 1)
	sim = m.sim as GDBallSim
	_onto_peg(off)
	_onto_peg(m)
	var same: bool = true
	for _t: int in HZ * 10:
		off.tick()
		m.tick()
		same = same and m.sim.count() == off.sim.count() and m.sim.positions() == off.sim.positions() and m.sim.velocities() == off.sim.velocities()
	_check(same and sim.static_bounces > 0 and sim.splits == 0 and m.hole_hits == off.hole_hits and m.overflow == 0 and m.swarm == 0,
			"split refused at the cap: same as off %s, %d bounces, %d splits, overflow %d, swarm %d" % [same, sim.static_bounces, sim.splits, m.overflow, m.swarm])
	off.free()
	m.free()

	# On, data cap: the burst splits, each dropped ball at most once; every ball lands; live never passes the cap.
	m = await _machine(true)
	peak = _burst(m)
	sim = m.sim as GDBallSim
	_check(sim.splits > 0 and sim.splits <= 50 and _sum(m.hole_hits) == 50 + sim.splits and m.sim.count() == 0 and m.recycled == 0
			and peak <= int(m.cfg.sim.max_balls) and m.overflow == 0 and m.swarm == 0 and sim.fusions == 0,
			"split on, burst: %d splits, %d landed, %d live, peak %d" % [sim.splits, _sum(m.hole_hits), m.sim.count(), peak])
	print("  split on, 50-ball burst: %d splits, %d landed, peak %d live" % [sim.splits, _sum(m.hole_hits), peak])
	m.free()

	# On, small in-memory cap: drops below it spawn live balls; refused drops (and only those) join the
	# funnel pile, which releases at most one ball per tick until empty; splits never touch overflow or the swarm; live balls never pass the cap.
	m = await _machine(true, TEST_CAP)
	sim = m.sim as GDBallSim
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	var spawned: int = TEST_CAP
	var refused: int = 0
	var worst: int = 0
	var tick_moved: bool = false
	for t: int in HZ * 300:
		if t >= HZ * 8 and m.swarm == 0 and m.sim.count() == 0:
			break
		if t % 6 == 0 and t < HZ * 8:
			var before: int = m.swarm
			if m.drop(float(t % 5) / 4.0):
				spawned += 1
				_check(m.swarm == before, "a live drop grew the swarm %d -> %d" % [before, m.swarm])
			else:
				refused += 1
		var held: Vector2i = Vector2i(m.swarm, m.overflow)
		m.tick()
		tick_moved = tick_moved or m.overflow != held.y or held.x - m.swarm not in [0, 1]
		worst = maxi(worst, m.sim.count())
	_check(worst <= TEST_CAP and not tick_moved, "small cap %d: peak %d live, a tick released badly %s" % [TEST_CAP, worst, tick_moved])
	_check(refused > 0 and m.swarm == 0 and m.overflow == refused, "swarm %d, overflow %d, refused %d" % [m.swarm, m.overflow, refused])
	_check(sim.splits > 0 and _sum(m.hole_hits) == spawned + refused + sim.splits and m.sim.count() == 0,
			"%d spawned, %d splits, %d landed, %d live" % [spawned, sim.splits, _sum(m.hole_hits), m.sim.count()])
	m.free()

	# Backpack glow is still tint only with split on: same drops give the same sim, swarm and splits.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(true)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm, (m.sim as GDBallSim).splits])
		m.free()
	_check(runs[0] == runs[1] and runs[0][4] > 0, "ball ability changed the split sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

	# Backpack item fusion is its own rule, untouched: edge-sharing items fuse, separated ones don't.
	var bp: Backpack = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)
	var a: Backpack.Item = bp.place("square", Vector2i(0, 0))
	var b: Backpack.Item = bp.place("square", Vector2i(4, 0))
	_check(not bp.can_fuse(a, b) and bp.fuse(a, b) == null, "separated backpack items fused")
	bp.move(b, Vector2i(2, 0))
	var r: Backpack.Item = bp.fuse(a, b) if bp.can_fuse(a, b) else null
	_check(r != null and r.shape == "square" and r.at == Vector2i(0, 0) and bp.items == [r], "backpack fuse: %s" % [r])
	bp.free()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("split")), "a split input action exists")

	print("  split: placeholder, off in data; on, a ball's first peg bounce makes two at the contact point, -/+ %s px/s sideways; refused at the cap; session-only" % kick.x)
	print("ball split tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). split / cap only touch its own in-memory cfg.
func _machine(split: bool, cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if split or cap > 0:
		m.cfg.split.enabled = split
		if cap > 0:
			m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## One ball at rest just above the first peg, a little off center, so it falls straight onto it.
func _onto_peg(m: DropMachine) -> void:
	var gap: float = m.circle_rad[0] + float(m.cfg.sim.ball_radius) + 2.0
	m.sim.spawn(m.circle_pos[0] + Vector2(1.0, -gap), Vector2.ZERO)


## test_machine's seeded 50-ball burst (one drop every 6 ticks, alternating pulls), drained. Peak live count.
func _burst(m: DropMachine) -> int:
	var peak: int = 0
	for i: int in 50:
		m.drop(float(i % 2))
		for _k: int in 6:
			m.tick()
			peak = maxi(peak, m.sim.count())
	return maxi(peak, _drain(m))


## Tick until no live balls remain (or 30 s). Peak live count seen.
func _drain(m: DropMachine) -> int:
	var peak: int = m.sim.count()
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()
		peak = maxi(peak, m.sim.count())
	return peak


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
