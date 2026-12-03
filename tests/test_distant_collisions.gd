extends SceneTree
## Headless tests for the simplified distant-collision stand-in (data/machine.json "distant_collisions", off in data).
## Exit code 0 = pass.
##   godot --headless --path . -s tests/test_distant_collisions.gd
## Off: ball-vs-ball walks the 3x3 cells around each ball, play unchanged. On (in memory only): only the ball's own
## cell, so an overlap across a cell edge may be skipped. Every other stand-in stays at its data default (off).
## Prints sim-time off vs on at 200 / 500 / 1000 live balls.

const HZ := 240
## The playtested drop-machine feel this slice must not retune (same snapshot as test_ball_pooling).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)
## Constructed pairs, above the top peg row and clear of walls. Ball cells are 8 px (2 * ball_radius): x 96..104 is
## one cell, so SAME sits in one cell and CROSS straddles the x = 104 edge. Both overlap by 2 px.
const SAME := [Vector2(97.0, 44.0), Vector2(103.0, 44.0)]
const CROSS := [Vector2(101.0, 44.0), Vector2(107.0, 44.0)]
const CLOSING := [Vector2(50.0, 0.0), Vector2(-50.0, 0.0)]

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("distant_collisions") and data.distant_collisions == {"enabled": false},
			"distant_collisions must be a top-level { enabled: false } with no distance: %s" % [data.get("distant_collisions")])
	_check(not data.sim.has("distant_collisions") and not data.swarm.has("distant_collisions"), "distant_collisions nested under sim/swarm")
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.get("drain") == false and data.swarm.get("pay") == false
			and data.swarm.get("pay_coins") == 1.0 and data.swarm.get("move") == false and data.swarm.has("vx") and data.swarm.has("vy")
			and data.swarm.get("collide") == false and data.swarm.has("collide_radius") and data.swarm.get("particles") == false and data.swarm.size() == 12,
			"swarm block changed: %s" % [data.swarm])
	_check(data.particles.get("enabled") == false and data.fusion.enabled == false and data.split.enabled == false
			and data.magnetism.enabled == false and data.type_reactions.enabled == false, "a stand-in is on in data")
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Data default (off): seeded burst matches the off snapshot, coins only from landings, no overflow, pool held.
	var m: DropMachine = await _machine()
	var sim := m.sim as GDBallSim
	_check(not sim._own_cell, "stand-in on under the data default")
	var peak: int = _burst(m)
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and m.recycled == 0 and sim.fusions == 0
			and sim.splits == 0 and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and m.swarm_at == HOME,
			"off burst: holes %s, %d bounces (want %s, %d), overflow %d, swarm %d" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, m.overflow, m.swarm])
	_check(m.coins == _landing_pay(m), "off burst: coins %d not from landings only" % m.coins)
	_check(m.sim.count() == 0 and m.sim.positions().is_empty() and sim.capacity() == peak and peak > 1,
			"off burst drained: %d live, capacity %d, peak %d" % [m.sim.count(), sim.capacity(), peak])
	m.free()

	# A cfg without the block (older callers re-calling setup) reads as off: a cross-cell overlap still bounces.
	m = await _machine()
	var bare: Dictionary = m.cfg.duplicate(true)
	bare.erase("distant_collisions")
	m.sim.setup(bare, m.circle_pos, m.circle_rad)
	_check(not (m.sim as GDBallSim)._own_cell and _bounced(_pair(m, CROSS)), "missing block: not off, or cross-cell pair skipped")
	m.free()

	# Constructed pairs. Off: both bounce. On: same-cell still bounces, cross-cell is skipped (the approximation).
	for on: bool in [false, true]:
		m = await _machine(on)
		var same: Array = _pair(m, SAME)
		m.free()
		m = await _machine(on)
		var cross: Array = _pair(m, CROSS)
		m.free()
		_check(_bounced(same), "stand-in %s: same-cell overlap did not bounce: %s" % [on, same])
		if on:
			_check(_untouched(cross, CROSS), "stand-in on: cross-cell overlap was resolved: %s" % [cross])
		else:
			_check(_bounced(cross), "stand-in off: cross-cell overlap did not bounce: %s" % [cross])
	print("  pairs: same-cell bounces off and on; cross-cell bounces off, skipped on")

	# ball_collisions false: no ball-vs-ball at all, stand-in or not; this flag does not turn collisions on.
	for on: bool in [false, true]:
		for at: Array in [SAME, CROSS]:
			m = await _machine(on, false)
			_check(_untouched(_pair(m, at), at), "ball_collisions off, stand-in %s: pair at %s bounced" % [on, at])
			m.free()

	# On (in memory): the burst finishes, live set empties, coins only from landings. Not required to match 558.
	m = await _machine(true)
	sim = m.sim as GDBallSim
	peak = _burst(m)
	_check(m.sim.count() == 0 and m.sim.positions().is_empty() and _sum(m.hole_hits) == 50 and m.recycled == 0
			and sim.fusions == 0 and sim.splits == 0 and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0
			and m.swarm_at == HOME and sim.capacity() == peak,
			"on burst: %d live, holes %s, recycled %d, overflow %d, swarm %d, capacity %d/%d"
			% [m.sim.count(), m.hole_hits, m.recycled, m.overflow, m.swarm, sim.capacity(), peak])
	_check(m.coins == _landing_pay(m), "on burst: coins %d not from landings only" % m.coins)
	print("  on burst: holes %s, %d bounces (off snapshot %s, %d)" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES])
	m.free()

	# Backpack glow is still tint only: same drops give the same sim, swarm and coins.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine()
		m.ball_ability = ability
		_burst(m, 8)
		runs.append([Array(m.hole_hits), m.coins, m.overflow, m.swarm, (m.sim as GDBallSim).static_bounces])
		m.free()
	_check(runs[0] == runs[1], "ball ability changed the sim: %s / %s" % runs)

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

	# Main plays on the data default (stand-in off), and saves nothing about it.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var mm: DropMachine = main.get("_machine")
	_check(mm != null and not (mm.sim as GDBallSim)._own_cell, "Main's machine runs with the stand-in on")
	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	_check(keys == want_keys and not JSON.stringify(saved).containsn("distant"), "save keys changed: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits_for_key: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits_for_key == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits_for_key])

	# Sim-time off vs on: hold N live balls for 3 s (refilling landed ones), time the last 2 s, same seed both ways.
	# Not design numbers: TODO(design) performance budgets and a kick-in count. Each run lifts the live-ball budget in
	# memory to sim.max_balls (then re-setup) so N live balls fit.
	for n: int in [200, 500, 1000]:
		var line: String = "  %4d balls:" % n
		for on: bool in [false, true]:
			m = await _machine(on)
			m.cfg.budget.live_balls = m.cfg.sim.max_balls
			m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var box: Dictionary = m.cfg.box
			var rad: float = m.cfg.sim.ball_radius
			var total_us: int = 0
			for t: int in HZ * 3:
				var added: int = 0
				while m.sim.count() < n and added < 25:
					m.sim.spawn(Vector2(rng.randf_range(float(box.left) + rad, float(box.right) - rad), rng.randf_range(float(box.top) + rad, 40.0)), Vector2(0, 60))
					added += 1
				var t0: int = Time.get_ticks_usec()
				m.tick()
				if t >= HZ:
					total_us += Time.get_ticks_usec() - t0
			for _i: int in HZ * 30:
				if m.sim.count() == 0:
					break
				m.tick()
			_check(m.sim.count() == 0 and m.recycled == 0, "%d balls, stand-in %s: %d stuck, %d recycled" % [n, on, m.sim.count(), m.recycled])
			var avg_us: float = total_us / float(HZ * 2)
			line += "  %s %6.0f us/tick (%4.1f%% of 240 Hz)" % ["on " if on else "off", avg_us, avg_us * HZ / 1e4]
			m.free()
		print(line)

	print("  distant collisions: off in data; on = own-cell ball-vs-ball only; no distance in data; not saved")
	print("distant collision tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Flags only touch its own in-memory cfg.
func _machine(own_cell: bool = false, collisions: bool = true) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if own_cell or not collisions:
		m.cfg.distant_collisions.enabled = own_cell
		m.cfg.sim.ball_collisions = collisions
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## Seeded burst: `drops` lever pulls, 6 ticks apart, then tick until the sim is empty. Returns the live peak.
func _burst(m: DropMachine, drops: int = 50) -> int:
	var peak: int = 0
	for i: int in drops:
		m.drop(float(i % 2))
		peak = maxi(peak, m.sim.count())
		for _k: int in 6:
			m.tick()
			peak = maxi(peak, m.sim.count())
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()
	return peak


## Spawns the pair closing at CLOSING and runs one zero-length step: only the collision passes act.
## Returns [positions, velocities].
func _pair(m: DropMachine, at: Array) -> Array:
	for k: int in 2:
		m.sim.spawn(at[k], CLOSING[k])
	m.sim.step(0.0)
	return [m.sim.positions(), m.sim.velocities()]


## Pushed out to touching and now separating.
func _bounced(pv: Array) -> bool:
	var p: PackedVector2Array = pv[0]
	var v: PackedVector2Array = pv[1]
	return p.size() == 2 and is_equal_approx(p[0].distance_to(p[1]), 2.0 * float(SIM.ball_radius)) and (v[1] - v[0]).dot(p[1] - p[0]) > 0.0


func _untouched(pv: Array, at: Array) -> bool:
	return pv[0] == PackedVector2Array(at) and pv[1] == PackedVector2Array(CLOSING)


## What every landing pays under the machine's own hole table and bought upgrades.
func _landing_pay(m: DropMachine) -> int:
	var total: int = 0
	for k: int in m.hole_hits.size():
		total += m.hole_hits[k] * m.session.upgrades.payout(m._rewards[k])
	return total


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
