extends SceneTree
## Headless tests for the drop machine and BallSim. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_machine.gd
## Drives DropMachine.tick() directly (fixed 1/240 s steps, seeded RNG), so it runs faster than
## real time and every run is identical. Prints the hole histogram and stress timings.

const HZ := 240

var _fails: PackedStringArray = []
var _rewards: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/hole_rewards.json")) as Dictionary).coins


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var m: DropMachine = await _machine()
	var s: Dictionary = m.cfg.sim
	var budget: int = int(m.cfg.budget.live_balls)
	var r: float = s.ball_radius

	# Tunneling is impossible by construction if one step can't carry a ball past a circle's
	# edge (or two balls past each other). Guards the data, not just today's numbers.
	var step_px: float = float(s.max_speed) / HZ
	var reach: float = r + minf(m.cfg.pegs.radius, m.cfg.holes.divider_radius)
	_check(Engine.physics_ticks_per_second == HZ, "physics tick is %d Hz, expected %d" % [Engine.physics_ticks_per_second, HZ])
	_check(step_px < reach and 2.0 * step_px < 2.0 * r,
			"max_speed %.0f moves %.2f px/step, must stay under %.2f px" % [s.max_speed, step_px, minf(reach, r)])
	m.free()

	# Weak and charged lever pulls: both enter the pegs moving down, never sink into a peg or
	# divider, stay inside the walls, and land in a hole that pays its table value.
	var first_vy := PackedFloat32Array()
	for charge: float in [0.0, 1.0]:
		m = await _machine()
		m.drop(charge)
		first_vy.append(m.sim.velocities()[0].y)
		var box: Dictionary = m.cfg.box
		var worst: float = 0.0
		var inside: bool = true
		var ticks: int = 0
		while m.sim.count() > 0 and ticks < HZ * 10:
			m.tick()
			ticks += 1
			if m.sim.count() > 0:
				var p: Vector2 = m.sim.positions()[0]
				worst = maxf(worst, _overlap(m, p))
				inside = inside and p.x >= float(box.left) + r - 0.01 and p.x <= float(box.right) - r + 0.01
		var hole: int = m.hole_hits.find(1)
		print("  drop charge %.0f: %.2f s, %d peg bounces, hole %d, deepest overlap %.2f px" % [charge, ticks / float(HZ), (m.sim as GDBallSim).static_bounces, hole, worst])
		_check(m.sim.count() == 0 and hole >= 0 and m.recycled == 0, "charge %.0f drop didn't land in a hole within 10 s" % charge)
		_check(hole < 0 or m.coins == int(_rewards[hole]), "charge %.0f: hole %d paid %d coins" % [charge, hole, m.coins])
		_check(worst < 1.0, "charge %.0f ball sank %.2f px into a peg/divider" % [charge, worst])
		_check(inside, "charge %.0f ball left the walls" % charge)
		m.free()
	_check(first_vy[0] > 0.0 and first_vy[1] > first_vy[0], "injector must drop downward, charged faster than weak: %s" % first_vy)

	# Key map: Space and Down drive the lever and nothing else (built-in ui_* actions aside).
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(a: StringName) -> bool: return not String(a).begins_with("ui_") and InputMap.event_is_action(ev, a))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])

	# Lever through the real input path: holding only charges, releasing drops one ball, it pays.
	m = await _machine()
	Input.action_press(&"drop")
	for _i: int in 60:
		m._physics_process(0.0)
	var held_count: int = m.sim.count()
	Input.action_release(&"drop")
	m._physics_process(0.0)
	var released_count: int = m.sim.count()
	await_ticks(m, HZ * 10, true)
	_check(held_count == 0 and released_count == 1 and m.coins > 0,
			"lever: %d balls while held, %d after release, %d coins after landing" % [held_count, released_count, m.coins])
	m.free()

	# Smoke: 50 seeded drops in a burst all land in holes 0-9, nothing recycled, coins add up.
	m = await _machine()
	for i: int in 50:
		m.drop(float(i % 2))
		await_ticks(m, 6)
	await_ticks(m, HZ * 30, true)
	_check(m.sim.count() == 0 and _sum(m.hole_hits) == 50 and m.recycled == 0,
			"50-ball burst: %d still in play, %d landed, %d recycled" % [m.sim.count(), _sum(m.hole_hits), m.recycled])
	_check(m.coins == _paid(m.hole_hits), "50-ball burst paid %d coins, table says %d" % [m.coins, _paid(m.hole_hits)])
	m.free()

	# Session counter: in main.tscn the machine pays the shared Session and the one "Coins N"
	# lives in the right column; the machine no longer draws a total of its own.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	for i: int in 20:
		m.drop(float(i % 2))
		await_ticks(m, 6)
	await_ticks(m, HZ * 30, true)
	var label: Label = main.get_node("Coins")
	var want: String = "Coins %d" % _paid(m.hole_hits)
	print("  session counter after %d landings: \"%s\"" % [_sum(m.hole_hits), label.text])
	_check(_sum(m.hole_hits) == 20 and m.coins == _paid(m.hole_hits) and label.text == want,
			"session counter: %d landed, machine says %d, label says \"%s\", table says \"%s\"" % [_sum(m.hole_hits), m.coins, label.text, want])
	_check(label.get_global_rect().position.x >= 320.0, "coin counter isn't in the right column: %s" % label.get_global_rect())
	_check(m.find_children("*", "Label").is_empty(), "machine still shows its own coin label")
	main.free()

	# Histogram: 1000 seeded drops (mixed pulls) reach every hole.
	m = await _machine()
	for i: int in 1000:
		m.drop((i % 5) / 4.0)
		await_ticks(m, 24)
	await_ticks(m, HZ * 30, true)
	var line: PackedStringArray = []
	for k: int in m.hole_hits.size():
		line.append("%d:%d (%.1f%%)" % [k, m.hole_hits[k], 100.0 * m.hole_hits[k] / 1000.0])
	print("  hole histogram, 1000 drops, seed %d: %s" % [m.cfg.seed, "  ".join(line)])
	_check(_sum(m.hole_hits) == 1000 and m.recycled == 0, "1000 drops: only %d landed, %d recycled" % [_sum(m.hole_hits), m.recycled])
	_check(not m.hole_hits.has(0), "some holes are unreachable: %s" % m.hole_hits)
	m.free()

	# Stress spike: keep N balls in play for 2 s of game time, time every tick, then drain. The 200 / 500 / 1000 lines
	# lift the live-ball budget in memory to sim.max_balls (then re-setup); the last line runs at the data budget.
	for n: int in [200, 500, 1000, budget]:
		m = await _machine()
		if n != budget:
			m.cfg.budget.live_balls = s.max_balls
			m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
		var cap: int = mini(int(m.cfg.budget.live_balls), int(s.max_balls))
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var box: Dictionary = m.cfg.box
		var total_us: int = 0
		var worst_us: int = 0
		var worst_overlap: float = 0.0
		var measured: int = 0
		for t: int in HZ * 3:
			var added: int = 0
			while m.sim.count() < n and added < 25:
				m.sim.spawn(Vector2(rng.randf_range(float(box.left) + r, float(box.right) - r), rng.randf_range(float(box.top) + r, 40.0)), Vector2(0, 60))
				added += 1
			var t0: int = Time.get_ticks_usec()
			m.tick()
			var us: int = Time.get_ticks_usec() - t0
			if t >= HZ:  # first second fills the field; measure the next two
				total_us += us
				worst_us = maxi(worst_us, us)
				measured += 1
				if t % 48 == 0:
					for p: Vector2 in m.sim.positions():
						worst_overlap = maxf(worst_overlap, _overlap(m, p))
		var avg_us: float = total_us / float(measured)
		if n == cap:
			while m.sim.count() < n:  # refill what landed this tick, then one more drop must bounce off the live cap
				m.sim.spawn(Vector2(rng.randf_range(float(box.left) + r, float(box.right) - r), 30.0), Vector2.ZERO)
			_check(not m.drop(0.0) and m.overflow == 1, "drop at the %d-ball cap should be refused and counted as overflow" % n)
		await_ticks(m, HZ * 30, true)
		print("  stress %4d balls: %6.0f us/tick avg, %6d us max, %5.1f%% of a 240 Hz CPU budget, deepest overlap %.2f px, drained %s" % [
				n, avg_us, worst_us, avg_us * HZ / 1e4, worst_overlap, "ok" if m.sim.count() == 0 else "NO"])
		_check(m.sim.count() == 0 and m.recycled == 0, "%d-ball stress: %d stuck, %d recycled" % [n, m.sim.count(), m.recycled])
		_check(worst_overlap < r, "%d-ball stress pushed a ball %.2f px into a peg (tunneling risk)" % [n, worst_overlap])
		m.free()

	print("machine tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (new seeded RNG, empty sim) with its physics loop off: the test ticks it.
func _machine() -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	return m


## Tick n times, or (until_empty) until no balls are left, at most n ticks.
func await_ticks(m: DropMachine, n: int, until_empty: bool = false) -> void:
	for _i: int in n:
		if until_empty and m.sim.count() == 0:
			return
		m.tick()


## How deep (px) a ball at p sits inside the nearest static circle; <= 0 means no contact.
func _overlap(m: DropMachine, p: Vector2) -> float:
	var r: float = m.cfg.sim.ball_radius
	var worst: float = -INF
	for i: int in m.circle_pos.size():
		worst = maxf(worst, r + m.circle_rad[i] - p.distance_to(m.circle_pos[i]))
	return worst


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _paid(hits: PackedInt32Array) -> int:
	var total: int = 0
	for k: int in hits.size():
		total += hits[k] * int(_rewards[k])
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
