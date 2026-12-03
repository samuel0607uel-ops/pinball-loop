extends SceneTree
## Headless tests for BallSim object pooling (GDBallSim reuses per-ball packed-array slots). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_ball_pooling.gd
## Pooling is internal: count() / positions() / velocities() / types() must still be only the live balls, and play
## must not change. Every stand-in stays at its data default (off), except one block that turns particles on in
## memory to prove the batch still follows the live set. Prints sim-time at 200 / 500 / 1000 live balls.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap run.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_particle_stand_ins).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	var pooly: Array = data.keys().filter(func(k: String) -> bool: return k.containsn("pool") or k.containsn("capacity"))
	_check(pooly.is_empty(), "a pool size went into data: %s" % [pooly])
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.get("drain") == false and data.swarm.get("pay") == false
			and data.swarm.get("pay_coins") == 1.0 and data.swarm.get("move") == false and data.swarm.has("vx") and data.swarm.has("vy")
			and data.swarm.get("collide") == false and data.swarm.has("collide_radius") and data.swarm.get("particles") == false and data.swarm.size() == 12,
			"swarm block changed: %s" % [data.swarm])
	_check(data.particles.get("enabled") == false and data.fusion.enabled == false and data.split.enabled == false
			and data.magnetism.enabled == false and data.type_reactions.enabled == false, "a stand-in is on in data")
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Seeded burst, data defaults: same holes and bounces as before pooling, coins only from landings, no overflow.
	# Every tick the live arrays stay in step; capacity ends at the live high-water mark, not shrunk to 0.
	var m: DropMachine = await _machine()
	var sim := m.sim as GDBallSim
	var bad: PackedStringArray = []
	var peak: int = 0
	for i: int in 50:
		m.drop(float(i % 2))
		peak = maxi(peak, m.sim.count())
		for _k: int in 6:
			m.tick()
			peak = maxi(peak, m.sim.count())
			bad.append_array(_live_bad(m, "drop %d" % i))
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()
		bad.append_array(_live_bad(m, "drain"))
	_check(bad.is_empty(), "burst: live set out of step: %s" % ", ".join(bad.slice(0, 3)))
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and m.recycled == 0 and sim.fusions == 0
			and sim.splits == 0 and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and m.swarm_at == HOME,
			"burst: holes %s, %d bounces (want %s, %d), overflow %d, swarm %d" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, m.overflow, m.swarm])
	_check(m.coins == _landing_pay(m, PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), "burst: coins %d not from landings only" % m.coins)
	_check(m.sim.count() == 0 and m.sim.positions().is_empty() and sim.types().is_empty() and sim.capacity() == peak and peak > 1,
			"burst drained: %d live, capacity %d, peak %d" % [m.sim.count(), sim.capacity(), peak])
	# Later spawns reuse that capacity: refilling to the old peak allocates nothing; one more grows it by one.
	for i: int in peak:
		m.drop(0.5)
	_check(m.sim.count() == peak and sim.capacity() == peak, "refill to %d: %d live, capacity %d" % [peak, m.sim.count(), sim.capacity()])
	m.drop(0.5)
	_check(m.sim.count() == peak + 1 and sim.capacity() == peak + 1, "past the old peak: %d live, capacity %d" % [m.sim.count(), sim.capacity()])
	print("  burst: seeded 50 drops match the off snapshot; capacity held at the live peak %d, reused on refill" % peak)
	m.free()

	# Swap-remove and slot reset. Three typed, already-split balls; the middle one lands: the live set is the other
	# two, in step. Then all land and two plain spawns reuse pooled slots without the old type or split flag.
	m = await _machine()
	sim = m.sim as GDBallSim
	var floor_y: float = m.cfg.holes.floor
	var base: int = m.cfg.type_reactions.default_type
	sim.spawn(Vector2(25.0, 200.0), Vector2.ZERO, 5)
	sim.spawn(Vector2(55.0, floor_y - 0.1), Vector2(0.0, 200.0), 6)
	sim.spawn(Vector2(85.0, 200.0), Vector2.ZERO, 7)
	for i: int in 3:
		sim._was_split[i] = 1
	_check(sim._was_split == PackedByteArray([1, 1, 1]), "could not mark balls split: %s" % [sim._was_split])
	m.tick()
	_check(m.sim.count() == 2 and sim.types() == PackedInt32Array([5, 7]) and _live_bad(m, "swap").is_empty() and sim.capacity() == 3
			and m.hole_hits[1] == 1 and _sum(m.hole_hits) == 1,
			"middle landing: %d live, types %s, capacity %d, holes %s" % [m.sim.count(), sim.types(), sim.capacity(), m.hole_hits])
	for _i: int in HZ * 10:
		if m.sim.count() == 0:
			break
		m.tick()
	_check(m.sim.count() == 0 and sim.capacity() == 3 and _sum(m.hole_hits) == 3, "all landed: %d live, capacity %d" % [m.sim.count(), sim.capacity()])
	var p0 := PackedVector2Array([Vector2(100.0, 30.0), Vector2(200.0, 30.0)])
	var v0 := PackedVector2Array([Vector2(1.0, 30.0), Vector2(-1.0, 40.0)])
	for i: int in 2:
		sim.spawn(p0[i], v0[i])
	_check(m.sim.count() == 2 and sim.capacity() == 3 and m.sim.positions() == p0 and m.sim.velocities() == v0
			and sim.types() == PackedInt32Array([base, base]) and sim._was_split.slice(0, 2) == PackedByteArray([0, 0]),
			"reused slots: %d live, capacity %d, at %s moving %s, types %s, split %s"
			% [m.sim.count(), sim.capacity(), m.sim.positions(), m.sim.velocities(), sim.types(), sim._was_split.slice(0, 2)])
	m.free()

	# Cap: the live count and capacity never pass the live cap (min of budget.live_balls and the in-memory
	# sim.max_balls); a drop at the cap is refused into overflow/swarm as before,
	# also after landings (and the funnel's always-on release of the pile) freed pooled slots.
	m = await _machine(TEST_CAP)
	sim = m.sim as GDBallSim
	for i: int in TEST_CAP + HELD:
		m.drop(0.5)
	_check(m.sim.count() == TEST_CAP and sim.capacity() == TEST_CAP and m.overflow == HELD and m.swarm == HELD,
			"cap: %d live, capacity %d, overflow %d, swarm %d" % [m.sim.count(), sim.capacity(), m.overflow, m.swarm])
	for _i: int in HZ * 20:
		if m.sim.count() == 0:
			break
		m.tick()
	for i: int in TEST_CAP + 1:
		m.drop(0.5)
	_check(m.sim.count() == TEST_CAP and sim.capacity() == TEST_CAP and m.overflow == HELD + 1 and m.swarm == 1
			and _sum(m.hole_hits) == TEST_CAP + HELD and m.swarm_at == HOME,
			"cap refill: %d live, capacity %d, overflow %d, swarm %d" % [m.sim.count(), sim.capacity(), m.overflow, m.swarm])
	m.free()

	# Particles on (in memory only): the batch is the live set, never the pooled dead slots, down to 0 and back.
	m = await _machine()
	sim = m.sim as GDBallSim
	m.cfg.particles.enabled = true
	bad.clear()
	var partial: bool = false  # drawn while capacity held dead slots past the live balls
	for i: int in 16:  # 4 s of drops: early balls land while later ones are live, so the pool is partly dead
		m.drop(float(i % 2))
		for _k: int in 60:
			m.tick()
		await _draw_frame(m)
		partial = partial or (m.sim.count() > 0 and m.sim.count() < sim.capacity())
		bad.append_array(_batch_bad(m, "drop %d" % i))
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()
	await _draw_frame(m)
	bad.append_array(_batch_bad(m, "drained"))
	var empty_ok: bool = m.ball_batch.instance_count == 0 and sim.capacity() > 0
	for i: int in 3:
		m.drop(0.5)
	await _draw_frame(m)
	bad.append_array(_batch_bad(m, "refill"))
	_check(bad.is_empty() and partial and empty_ok and m.ball_batch.instance_count == 3,
			"particles: batch vs live set (pool partly dead %s, empty %s): %s" % [partial, empty_ok, ", ".join(bad.slice(0, 3))])
	m.free()

	# Backpack glow is still tint only: same drops give the same sim, swarm and coins.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine()
		m.ball_ability = ability
		for i: int in 8:
			m.drop(float(i % 2))
			for _k: int in 6:
				m.tick()
		for _i: int in HZ * 30:
			if m.sim.count() == 0:
				break
			m.tick()
		sim = m.sim as GDBallSim
		runs.append([Array(m.hole_hits), m.coins, m.overflow, m.swarm, sim.static_bounces, sim.capacity()])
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

	# Not saved: Main's save keys are unchanged and carry nothing about the pool.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	var text: String = JSON.stringify(saved)
	_check(keys == want_keys and not text.containsn("pool") and not text.containsn("capacity"), "save keys changed: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits_for_key: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits_for_key == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits_for_key])

	# Sim-time with the pool churning: hold N live balls for 3 s (refilling landed ones), time the last 2 s. Capacity
	# stays at N while far more balls than N pass through it. Not design numbers: TODO(design) performance budgets.
	# Each line lifts the live-ball budget in memory to sim.max_balls (then re-setup) so N live balls fit.
	for n: int in [200, 500, 1000]:
		m = await _machine()
		sim = m.sim as GDBallSim
		m.cfg.budget.live_balls = m.cfg.sim.max_balls
		sim.setup(m.cfg, m.circle_pos, m.circle_rad)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var box: Dictionary = m.cfg.box
		var rad: float = m.cfg.sim.ball_radius
		var spawned: int = 0
		var total_us: int = 0
		var worst_us: int = 0
		var measured: int = 0
		for t: int in HZ * 3:
			var added: int = 0
			while m.sim.count() < n and added < 25:
				sim.spawn(Vector2(rng.randf_range(float(box.left) + rad, float(box.right) - rad), rng.randf_range(float(box.top) + rad, 40.0)), Vector2(0, 60))
				added += 1
			spawned += added
			var t0: int = Time.get_ticks_usec()
			m.tick()
			var us: int = Time.get_ticks_usec() - t0
			if t >= HZ:
				total_us += us
				worst_us = maxi(worst_us, us)
				measured += 1
		for _i: int in HZ * 30:
			if m.sim.count() == 0:
				break
			m.tick()
		var avg_us: float = total_us / float(measured)
		print("  pooled %4d balls: %6.0f us/tick avg, %6d us max, %5.1f%% of a 240 Hz CPU budget; %d spawned through %d slots, drained %s" % [
				n, avg_us, worst_us, avg_us * HZ / 1e4, spawned, sim.capacity(), "ok" if m.sim.count() == 0 else "NO"])
		_check(sim.capacity() == n and spawned > n and m.sim.count() == 0 and m.recycled == 0 and n <= int(m.cfg.sim.max_balls),
				"%d-ball churn: capacity %d, %d spawned, %d stuck, %d recycled" % [n, sim.capacity(), spawned, m.sim.count(), m.recycled])
		m.free()

	print("  pooling: GDBallSim reuses per-ball slots up to the live high-water mark; no pool size in data; not saved")
	print("ball pooling tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). A cap only touches its own in-memory cfg.
func _machine(cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## The live views agree on the live count, which sits inside the capacity and under the cap. Empty = fine.
func _live_bad(m: DropMachine, at: String) -> PackedStringArray:
	var sim := m.sim as GDBallSim
	var n: int = sim.count()
	if sim.positions().size() != n or sim.velocities().size() != n or sim.types().size() != n \
			or n > sim.capacity() or sim.capacity() > int(m.cfg.sim.max_balls):
		return PackedStringArray(["%s: %d live, views %d/%d/%d, capacity %d" % [at, n, sim.positions().size(),
				sim.velocities().size(), sim.types().size(), sim.capacity()]])
	return PackedStringArray()


## Lets one real frame run so the machine's _draw fires.
func _draw_frame(m: DropMachine) -> void:
	m.queue_redraw()
	await process_frame
	await process_frame


## With particles on: one batch instance per live ball (not per allocated slot), each at its sim position.
func _batch_bad(m: DropMachine, at: String) -> PackedStringArray:
	var mb: MultiMesh = m.ball_batch
	var pos: PackedVector2Array = m.sim.positions()
	# The headless dummy renderer ignores an empty buffer (keeps the last one), so only compare it with live balls.
	if mb == null or mb.instance_count != m.sim.count() or (pos.size() > 0 and mb.buffer.size() != pos.size() * 12):
		return PackedStringArray(["%s: batch %s for %d live" % [at, mb.instance_count if mb else -1, m.sim.count()]])
	var buf: PackedFloat32Array = mb.buffer
	for i: int in pos.size():
		if not Vector2(buf[i * 12 + 3], buf[i * 12 + 7]).is_equal_approx(pos[i]):
			return PackedStringArray(["%s: instance %d at %s, ball at %s" % [at, i, Vector2(buf[i * 12 + 3], buf[i * 12 + 7]), pos[i]]])
	return PackedStringArray()


## What the landings since `before` pay under the machine's own hole table and bought upgrades.
func _landing_pay(m: DropMachine, before: PackedInt32Array) -> int:
	var total: int = 0
	for k: int in m.hole_hits.size():
		total += (m.hole_hits[k] - before[k]) * m.session.upgrades.payout(m._rewards[k])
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
