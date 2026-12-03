extends SceneTree
## Headless tests for the ball-to-ball magnetism stand-in (data/machine.json "magnetism"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_ball_magnetism.gd
## The stand-in is off in data. Checks that need it on set it on a machine's own in-memory cfg (fusion and
## split left at their data defaults, off); the pull rule (range, strength) is read from data, never
## hard-coded here. No hook is drawn.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## The playtested drop-machine feel this slice must not retune (same snapshot as test_ball_split).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion / test_ball_split's off snapshot of the seeded 50-ball burst: with magnetism off it must still match.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
## Open air above the first peg row (pegs start at y 56): nothing static near a ball here.
const AIR_Y := 30.0

var _fails: PackedStringArray = []


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("magnetism") and not data.sim.has("magnetism") and data.magnetism.enabled == false,
			"magnetism stand-in must sit outside sim and be off in data: %s" % [data.get("magnetism")])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.swarm.x == 120.0 and data.swarm.y == 22.0, "swarm block changed: %s" % [data.swarm])
	var reach: float = data.magnetism.range
	var accel: float = data.magnetism.strength
	var keep: float = 1.0 - float(data.sim.linear_damp) / HZ
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): two resting balls in range only fall; neither gains sideways speed.
	var m: DropMachine = await _machine(false)
	var near: float = reach - float(data.sim.ball_radius)  # inside range, not touching
	m.sim.spawn(Vector2(150, AIR_Y), Vector2.ZERO)
	m.sim.spawn(Vector2(150 + near, AIR_Y), Vector2.ZERO)
	for _t: int in 12:
		m.tick()
	var v: PackedVector2Array = m.sim.velocities()
	_check(m.sim.count() == 2 and v[0].x == 0.0 and v[1].x == 0.0 and v[0] == v[1],
			"magnetism off, pair in range: %d live moving %s" % [m.sim.count(), v])
	m.free()

	# Off: the 50-ball burst lands and bounces exactly as the fusion / split tests record.
	m = await _machine(false)
	_burst(m)
	var sim := m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0,
			"magnetism off, burst: holes %s, %d bounces (want %s, %d)" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES])
	m.free()

	# On: a pair in range gains strength px/s^2 toward each other on top of an off twin; a pair out of range
	# moves exactly like its off twin. The pull never changes the live count.
	for gap: float in [near, reach + 8.0]:
		var off: DropMachine = await _machine(false)
		m = await _machine(true)
		for x: DropMachine in [off, m]:
			x.sim.spawn(Vector2(150, AIR_Y), Vector2.ZERO)
			x.sim.spawn(Vector2(150 + gap, AIR_Y), Vector2.ZERO)
			x.tick()
		v = m.sim.velocities()
		var v0: PackedVector2Array = off.sim.velocities()
		var want: Vector2 = Vector2(accel / HZ * keep, 0.0) if gap < reach else Vector2.ZERO
		_check(m.sim.count() == 2 and (v[0] - v0[0]).is_equal_approx(want) and (v[1] - v0[1]).is_equal_approx(-want),
				"magnetism on, gap %s (range %s): %d live moving %s, off twin %s, want +/-%s" % [gap, reach, m.sim.count(), v, v0, want])
		for _t: int in 24:
			off.tick()
			m.tick()
		var d_on: float = m.sim.positions()[0].distance_to(m.sim.positions()[1])
		var d_off: float = off.sim.positions()[0].distance_to(off.sim.positions()[1])
		_check(m.sim.count() == 2 and (d_on < d_off if gap < reach else d_on == d_off),
				"magnetism on, gap %s after 25 ticks: %d live, %.2f apart (off twin %.2f)" % [gap, m.sim.count(), d_on, d_off])
		off.free()
		m.free()

	# On, cap 1: the funnel pile (outside the sim) is not pulled and pulls nothing; the one live ball moves exactly
	# as its magnetism-off twin, ticks never change overflow, and the waiting ball drops from the funnel in step.
	var off2: DropMachine = await _machine(false, 1)
	m = await _machine(true, 1)
	for x: DropMachine in [off2, m]:
		_check(x.drop(0.0) and not x.drop(0.0) and x.swarm == 1 and x.overflow == 1, "cap 1: one live drop, one refused")
	var same: bool = true
	for _t: int in HZ * 10:
		off2.tick()
		m.tick()
		same = same and m.sim.positions() == off2.sim.positions() and m.sim.velocities() == off2.sim.velocities()
	_check(same and m.swarm == 0 and off2.swarm == 0 and m.overflow == 1 and m.swarm_rect() == off2.swarm_rect() and m.hole_hits == off2.hole_hits,
			"swarm pulled: same as off %s, swarm %d, overflow %d" % [same, m.swarm, m.overflow])
	off2.free()
	m.free()

	# On, data cap: the burst still lands every ball; nothing fused, split, overflowed or was recycled.
	m = await _machine(true)
	var peak: int = _burst(m)
	sim = m.sim as GDBallSim
	_check(_sum(m.hole_hits) == 50 and m.sim.count() == 0 and m.recycled == 0 and peak <= int(m.cfg.sim.max_balls)
			and sim.fusions == 0 and sim.splits == 0 and m.overflow == 0 and m.swarm == 0,
			"magnetism on, burst: %d landed, %d live, peak %d, %d fused, %d split" % [_sum(m.hole_hits), m.sim.count(), peak, sim.fusions, sim.splits])
	print("  magnetism on, 50-ball burst: holes %s, peak %d live (off: %s)" % [m.hole_hits, peak, BURST_HOLES])
	m.free()

	# On, small in-memory cap: drops below it spawn live balls; refused drops (and only those) join the
	# funnel pile, which releases at most one ball per tick until empty; live balls never pass the cap.
	m = await _machine(true, TEST_CAP)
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
	_check(_sum(m.hole_hits) == spawned + refused and m.sim.count() == 0, "%d spawned, %d landed, %d live" % [spawned, _sum(m.hole_hits), m.sim.count()])
	m.free()

	# Backpack glow is still tint only with magnetism on: same drops give the same sim and swarm.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(true)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm])
		m.free()
	_check(runs[0] == runs[1], "ball ability changed the magnetism sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("magnet")), "a magnetism input action exists")

	print("  magnetism: placeholder, off in data; on, live balls closer than %s px pull %s px/s^2 toward each other; swarm not pulled; session-only" % [reach, accel])
	print("ball magnetism tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). magnetism / cap only touch its own in-memory cfg.
func _machine(magnet: bool, cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if magnet or cap > 0:
		m.cfg.magnetism.enabled = magnet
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
