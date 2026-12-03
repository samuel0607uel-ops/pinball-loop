extends SceneTree
## Headless tests for the ball-to-ball fusion stand-in (data/machine.json "fusion"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_ball_fusion.gd
## The stand-in is off in data. Checks that need it on set it on a machine's own in-memory cfg;
## the fuse rule (blend) is read from data, never hard-coded here. No hook is drawn for it yet.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## The playtested drop-machine feel this slice must not retune (same snapshot as test_backpack_effects).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The seeded 50-ball burst (as in test_machine) recorded at f6a335f, before this slice:
## with fusion off it must land and rattle exactly the same.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558

var _fails: PackedStringArray = []


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("fusion") and not data.sim.has("fusion") and data.fusion.enabled == false,
			"fusion stand-in must sit outside sim and be off in data: %s" % [data.get("fusion")])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): a head-on pair bounces with the existing restitution and both stay live.
	var m: DropMachine = await _machine(false)
	var s: Dictionary = m.cfg.sim
	var keep: float = 1.0 - float(s.linear_damp) / HZ
	m.sim.spawn(Vector2(100, 30), Vector2(50, 0))
	m.sim.spawn(Vector2(106, 30), Vector2(-50, 0))
	m.tick()
	var v: PackedVector2Array = m.sim.velocities()
	_check(m.sim.count() == 2 and is_equal_approx(v[0].x, -float(s.ball_bounce) * 50.0 * keep) and is_equal_approx(v[1].x, -v[0].x),
			"fusion off, head-on pair: %d live, vx %s" % [m.sim.count(), v])
	m.free()

	# Off: the 50-ball burst lands and bounces exactly as before this slice; nothing fused.
	m = await _machine(false)
	var peak: int = _burst(m)
	var sim := m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and m.sim.count() == 0,
			"fusion off, burst: holes %s, %d bounces, %d fused (want %s, %d, 0)" % [m.hole_hits, sim.static_bounces, sim.fusions, BURST_HOLES, BURST_BOUNCES])
	m.free()

	# On: two touching balls become one, placed and moving per the data rule (one free-flight step first).
	m = await _machine(true)
	var blend: float = m.cfg.fusion.blend
	var g := Vector2(0, float(s.gravity) / HZ)
	var a_v: Vector2 = (Vector2(50, 0) + g) * keep
	var b_v: Vector2 = (Vector2(-50, -20) + g) * keep
	var a_p: Vector2 = Vector2(100, 30) + a_v / HZ
	var b_p: Vector2 = Vector2(106, 30) + b_v / HZ
	m.sim.spawn(Vector2(100, 30), Vector2(50, 0))
	m.sim.spawn(Vector2(106, 30), Vector2(-50, -20))
	m.tick()
	sim = m.sim as GDBallSim
	_check(m.sim.count() == 1 and sim.fusions == 1 and m.sim.positions()[0].is_equal_approx(a_p.lerp(b_p, blend))
			and m.sim.velocities()[0].is_equal_approx(a_v.lerp(b_v, blend)),
			"fusion on, pair: %d live, %d fused, at %s moving %s" % [m.sim.count(), sim.fusions, m.sim.positions(), m.sim.velocities()])
	_drain(m)
	_check(_sum(m.hole_hits) == 1 and m.recycled == 0, "fused ball didn't land: %s" % m.hole_hits)
	m.free()

	# On, data cap: the burst fuses, every ball is landed or fused away, live never passes the cap.
	m = await _machine(true)
	peak = _burst(m)
	sim = m.sim as GDBallSim
	_check(sim.fusions > 0 and _sum(m.hole_hits) + sim.fusions == 50 and m.sim.count() == 0 and m.recycled == 0
			and peak <= int(m.cfg.sim.max_balls) and m.overflow == 0 and m.swarm == 0,
			"fusion on, burst: %d fused, %d landed, %d live, peak %d" % [sim.fusions, _sum(m.hole_hits), m.sim.count(), peak])
	print("  fusion on, 50-ball burst: %d fused, %d landed, peak %d live" % [sim.fusions, _sum(m.hole_hits), peak])
	m.free()

	# On, small in-memory cap: drops below it spawn live balls; refused drops (and only those) join the
	# funnel pile, which releases at most one ball per tick until empty; live balls never pass the cap.
	m = await _machine(true, TEST_CAP)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	var spawned: int = TEST_CAP
	var refused: int = 0
	var worst: int = 0
	var bad_release: bool = false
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
		var held := Vector2i(m.swarm, m.overflow)
		m.tick()
		bad_release = bad_release or m.overflow != held.y or held.x - m.swarm not in [0, 1]
		worst = maxi(worst, m.sim.count())
	sim = m.sim as GDBallSim
	_check(worst <= TEST_CAP and not bad_release, "small cap %d: peak %d live, a tick released badly %s" % [TEST_CAP, worst, bad_release])
	_check(refused > 0 and m.swarm == 0 and m.overflow == refused, "swarm %d, overflow %d, refused %d" % [m.swarm, m.overflow, refused])
	_check(sim.fusions > 0 and _sum(m.hole_hits) + sim.fusions == spawned + refused and m.sim.count() == 0,
			"%d spawned, %d landed, %d fused, %d live" % [spawned, _sum(m.hole_hits), sim.fusions, m.sim.count()])
	m.free()

	# Backpack glow is still tint only with fusion on: same drops give the same sim, swarm and fusions.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(true, TEST_CAP)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm, (m.sim as GDBallSim).fusions])
		m.free()
	_check(runs[0] == runs[1] and runs[0][4] > 0, "ball ability changed the fused sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("fus")), "a fusion input action exists")

	print("  fusion: placeholder, off in data; on, touching balls become one at lerp(first, second, %s); session-only" % blend)
	print("ball fusion tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). fuse / cap only touch its own in-memory cfg.
func _machine(fuse: bool, cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if fuse or cap > 0:
		m.cfg.fusion.enabled = fuse
		if cap > 0:
			m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## test_machine's seeded 50-ball burst (one drop every 6 ticks, alternating pulls), drained. Peak live count.
func _burst(m: DropMachine) -> int:
	var peak: int = 0
	for i: int in 50:
		m.drop(float(i % 2))
		for _k: int in 6:
			m.tick()
			peak = maxi(peak, m.sim.count())
	_drain(m)
	return peak


func _drain(m: DropMachine) -> void:
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			return
		m.tick()


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
