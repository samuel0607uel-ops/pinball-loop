extends SceneTree
## Headless tests for the live-ball budget (data/machine.json "budget"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_live_ball_budget.gd
## The live cap is min(budget.live_balls, sim.max_balls), or sim.max_balls when the block is missing. It caps fully
## simulated balls only: lever drops past it join overflow and the funnel pile, funnel release waits for a free slot,
## and a split that would pass it is refused inside the sim. Changes to the budget only touch a machine's in-memory cfg.

const HZ := 240
## The playtested drop-machine feel this slice must not retune (same snapshot as the other machine tests).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558

var _fails: PackedStringArray = []


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.get("budget") is Dictionary and data.budget.keys() == ["live_balls"] and data.budget.live_balls == 250.0
			and not data.sim.has("budget") and not data.sim.has("live_balls"),
			"budget must be a top-level { live_balls: 250 } outside sim: %s" % [data.get("budget")])
	_check(Array(data._notes).any(func(n: String) -> bool: return n.begins_with("TODO(design): budget")), "no TODO(design) note for the budget")
	_check(data.particles.enabled == false and data.swarm.particles == false and data.swarm.particle_cap == 16.0,
			"a particles setting changed: %s / %s" % [data.particles, data.swarm])
	_check(not FileAccess.get_file_as_string("res://scripts/save/save_game.gd").containsn("budget"), "the budget went into the save")
	var budget: int = int(data.budget.live_balls)
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# At the budget: a lever drop under it goes in, one at it is refused into overflow and the funnel pile; the pool
	# never grows past it.
	var m: DropMachine = await _machine()
	var sim := m.sim as GDBallSim
	_fill(m, budget - 1)
	_check(m.drop(0.0) and m.sim.count() == budget and m.overflow == 0 and m.swarm == 0, "drop under the budget: %d live, overflow %d" % [m.sim.count(), m.overflow])
	_check(not m.drop(0.0) and not m.sim.spawn(m.swarm_at, Vector2.ZERO) and m.sim.count() == budget and sim.capacity() == budget
			and m.overflow == 1 and m.swarm == 1 and m.funnel_streak == 0,
			"drop at the %d budget: %d live, capacity %d, overflow %d, pile %d, streak %d" % [budget, m.sim.count(), sim.capacity(), m.overflow, m.swarm, m.funnel_streak])
	# The funnel waits while the sim is full (no new overflow); the first tick that frees a slot releases the waiting
	# ball from the mouth as a plain spawn, which advances the streak and, emptying the funnel, starts the fade.
	var waited: int = 0
	var landed: int = 0
	for _t: int in HZ * 10:
		m.tick()
		landed = _sum(m.hole_hits)
		if landed > 0:
			break
		waited += 1
		if m.swarm != 1 or m.overflow != 1 or m.sim.count() != budget or m.funnel_streak != 0:
			break
	var n: int = m.sim.count()
	_check(waited > 0 and landed > 0 and m.swarm == 0 and m.overflow == 1 and n == budget - landed + 1
			and m.sim.positions()[n - 1] == m.swarm_at and m.sim.velocities()[n - 1] == Vector2(0.0, m.cfg.injector.min_speed)
			and m.funnel_streak == 1 and m.funnel_fade == float(m.cfg.funnel.fade_seconds),
			"funnel at the budget: waited %d ticks, %d landed, pile %d, overflow %d, %d live, streak %d, fade %.2f"
			% [waited, landed, m.swarm, m.overflow, n, m.funnel_streak, m.funnel_fade])
	m.free()

	# Split at the budget (in-memory budget 1, split on): refused exactly as at sim.max_balls, the ball goes on as if
	# split were off, no ball is added, and neither overflow nor the pile grows. Budget 2 lets the same split happen.
	for cap: int in [1, 2]:
		var off: DropMachine = await _machine()
		m = await _machine(cap, true)
		sim = m.sim as GDBallSim
		_onto_peg(off)
		_onto_peg(m)
		var same: bool = true
		for _t: int in HZ * 10:
			off.tick()
			m.tick()
			same = same and m.sim.count() == off.sim.count() and m.sim.positions() == off.sim.positions() and m.sim.velocities() == off.sim.velocities()
		var want_splits: int = cap - 1
		_check(same == (cap == 1) and sim.static_bounces > 0 and sim.splits == want_splits and _sum(m.hole_hits) == 1 + want_splits
				and m.overflow == 0 and m.swarm == 0 and int(m.cfg.sim.max_balls) == 1000,
				"split at budget %d: same as off %s, %d splits, %d landed, overflow %d, pile %d" % [cap, same, sim.splits, _sum(m.hole_hits), m.overflow, m.swarm])
		off.free()
		m.free()

	# No budget (block missing, or no live_balls): the cap is sim.max_balls (1000), as before the budget.
	# A budget above a smaller sim.max_balls is still capped by sim.max_balls.
	for missing: Variant in [null, {}]:
		m = await _machine()
		if missing is Dictionary:
			m.cfg.budget = missing
		else:
			m.cfg.erase("budget")
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
		_fill(m, budget)
		_check(m.drop(0.0) and m.sim.count() == budget + 1 and m.overflow == 0, "no budget (%s): drop at %d refused" % [missing, budget])
		_fill(m, int(m.cfg.sim.max_balls))
		_check(not m.drop(0.0) and m.sim.count() == 1000 and m.overflow == 1 and m.swarm == 1,
				"no budget (%s): %d live, overflow %d at sim.max_balls" % [missing, m.sim.count(), m.overflow])
		m.free()
	m = await _machine()
	m.cfg.sim.max_balls = 6
	m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	_fill(m, budget)
	_check(m.sim.count() == 6 and not m.drop(0.0), "budget %d over sim.max_balls 6: %d live" % [budget, m.sim.count()])
	m.free()

	# Budget on (data), every stand-in at its data default: the seeded 50-ball burst matches the snapshot.
	m = await _machine()
	var peak: int = _burst(m)
	sim = m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and m.overflow == 0 and m.swarm == 0
			and peak <= budget and sim.splits == 0 and sim.fusions == 0 and sim.reactions == 0,
			"burst with the budget on: holes %s, %d bounces (want %s, %d), overflow %d, peak %d" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, m.overflow, peak])
	m.free()

	print("  live-ball budget: placeholder %d (data), cap = min(budget.live_balls, sim.max_balls); live balls only, pile uncapped" % budget)
	print("live-ball budget tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). budget / split only touch its own in-memory cfg.
func _machine(budget: int = 0, split: bool = false) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if budget > 0 or split:
		m.cfg.split.enabled = split
		if budget > 0:
			m.cfg.budget.live_balls = budget
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## Spawn resting balls spread across the top of the box until n are live (or the sim refuses). Seeded.
func _fill(m: DropMachine, n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var r: float = m.cfg.sim.ball_radius
	while m.sim.count() < n:
		if not m.sim.spawn(Vector2(rng.randf_range(float(m.cfg.box.left) + r, float(m.cfg.box.right) - r), rng.randf_range(float(m.cfg.box.top) + r, 40.0)), Vector2.ZERO):
			return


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
