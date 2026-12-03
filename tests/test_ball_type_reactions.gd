extends SceneTree
## Headless tests for the ball-to-ball type-reaction stand-in (data/machine.json "type_reactions"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_ball_type_reactions.gd
## The stand-in is off in data. Checks that need it on set it on a machine's own in-memory cfg (fusion, split
## and magnetism left at their data defaults, off). The second placeholder type exists only in these
## in-memory runs (GDBallSim.spawn's optional type). No hook is drawn.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## The playtested drop-machine feel this slice must not retune (same snapshot as test_ball_magnetism).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion / split / magnetism's off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
## Open air above the first peg row (pegs start at y 56): nothing static near a ball here.
const AIR_Y := 30.0

var _fails: PackedStringArray = []
var _in_step: bool = true  # types() stayed the same size as positions() on every burst tick


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("type_reactions") and not data.sim.has("type_reactions") and data.type_reactions.enabled == false,
			"type-reaction stand-in must sit outside sim and be off in data: %s" % [data.get("type_reactions")])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.magnetism.enabled == false and data.magnetism.range == 24.0 and data.magnetism.strength == 200.0,
			"magnetism defaults changed: %s" % [data.magnetism])
	_check(data.swarm.x == 120.0 and data.swarm.y == 22.0, "swarm block changed: %s" % [data.swarm])
	var base: int = data.type_reactions.default_type
	var other: int = base + 1  # test-only second type, in memory only
	var gap: float = float(data.sim.ball_radius)  # centers this far apart: touching from the first step
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): lever drops get the default type; a touching different-type pair bounces exactly
	# like a same-type twin, and nothing reacts.
	var m: DropMachine = await _machine(false)
	m.drop(0.5)
	_check((m.sim as GDBallSim).types() == PackedInt32Array([base]), "a lever drop got type %s, want %d" % [(m.sim as GDBallSim).types(), base])
	m.free()
	var twin: DropMachine = await _machine(false)
	m = await _machine(false)
	_pair(twin, base, base)
	_pair(m, base, other)
	for _t: int in 24:
		twin.tick()
		m.tick()
	var sim := m.sim as GDBallSim
	_check(m.sim.count() == 2 and sim.reactions == 0 and m.sim.positions() == twin.sim.positions()
			and m.sim.velocities() == twin.sim.velocities() and m.sim.positions()[0].distance_to(m.sim.positions()[1]) > gap,
			"reactions off, different types: %d live, %d reactions, %s vs same-type %s" % [m.sim.count(), sim.reactions, m.sim.positions(), twin.sim.positions()])
	twin.free()
	m.free()

	# Off: the 50-ball burst lands and bounces exactly as the fusion / split / magnetism tests record.
	m = await _machine(false)
	_burst(m)
	sim = m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0 and sim.reactions == 0,
			"reactions off, burst: holes %s, %d bounces (want %s, %d)" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES])
	m.free()

	# On: a touching different-type pair is consumed in one tick; one reaction, nothing lands, pays,
	# overflows or joins the swarm.
	m = await _machine(true)
	_pair(m, base, other)
	m.tick()
	sim = m.sim as GDBallSim
	_check(m.sim.count() == 0 and sim.reactions == 1 and sim.types().is_empty(), "reactions on, different types: %d live, %d reactions" % [m.sim.count(), sim.reactions])
	for _t: int in HZ:
		m.tick()
	_check(sim.reactions == 1 and _sum(m.hole_hits) == 0 and m.recycled == 0 and m.coins == 0 and m.overflow == 0 and m.swarm == 0,
			"after a reaction: %d reactions, %d landed, %d recycled, %d coins, overflow %d, swarm %d" % [sim.reactions, _sum(m.hole_hits), m.recycled, m.coins, m.overflow, m.swarm])
	m.free()

	# On: a same-type pair in the same setup (either type) bounces exactly like its off twin.
	for t: int in [base, other]:
		twin = await _machine(false)
		m = await _machine(true)
		_pair(twin, t, t)
		_pair(m, t, t)
		for _t: int in 24:
			twin.tick()
			m.tick()
		sim = m.sim as GDBallSim
		_check(m.sim.count() == 2 and sim.reactions == 0 and m.sim.positions() == twin.sim.positions() and m.sim.velocities() == twin.sim.velocities(),
				"reactions on, same type %d: %d live, %d reactions, %s vs off %s" % [t, m.sim.count(), sim.reactions, m.sim.positions(), twin.sim.positions()])
		twin.free()
		m.free()

	# On, data cap: default-type lever drops never react; the burst matches the off snapshot exactly.
	m = await _machine(true)
	var peak: int = _burst(m)
	sim = m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.reactions == 0
			and peak <= int(m.cfg.sim.max_balls) and m.overflow == 0 and m.swarm == 0,
			"reactions on, default-type burst: holes %s, %d bounces, %d reactions, peak %d" % [m.hole_hits, sim.static_bounces, sim.reactions, peak])
	m.free()

	# On, cap 2: a full sim refuses a drop into the funnel pile; the reaction frees the sim without touching
	# overflow (the pile is not typed, not consumed) and the waiting ball drops from the funnel into the freed
	# room; then a drop below the cap spawns a live ball.
	m = await _machine(true, 2)
	_pair(m, base, other)
	_check(not m.drop(0.0) and m.overflow == 1 and m.swarm == 1, "cap 2 full: drop not refused (overflow %d, swarm %d)" % [m.overflow, m.swarm])
	m.tick()
	_check(m.sim.count() == 1 and (m.sim as GDBallSim).reactions == 1 and m.overflow == 1 and m.swarm == 0,
			"cap 2 reaction: %d live, overflow %d, swarm %d" % [m.sim.count(), m.overflow, m.swarm])
	_check(m.drop(0.0) and m.sim.count() == 2 and m.overflow == 1 and m.swarm == 0, "drop below the cap after a reaction: %d live, swarm %d" % [m.sim.count(), m.swarm])
	m.free()

	# On, small in-memory cap: drops below it spawn live balls; refused drops (and only those) join the
	# funnel pile, which releases at most one ball per tick until empty; live balls never pass the cap; default-type drops never react.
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
			if m.drop(float(t % 5) / 4.0):
				spawned += 1
			else:
				refused += 1
		var held: Vector2i = Vector2i(m.swarm, m.overflow)
		m.tick()
		tick_moved = tick_moved or m.overflow != held.y or held.x - m.swarm not in [0, 1]
		worst = maxi(worst, m.sim.count())
	_check(worst <= TEST_CAP and not tick_moved and (m.sim as GDBallSim).reactions == 0,
			"small cap %d: peak %d live, a tick released badly %s, %d reactions" % [TEST_CAP, worst, tick_moved, (m.sim as GDBallSim).reactions])
	_check(refused > 0 and m.swarm == 0 and m.overflow == refused, "swarm %d, overflow %d, refused %d" % [m.swarm, m.overflow, refused])
	_check(_sum(m.hole_hits) == spawned + refused and m.sim.count() == 0, "%d spawned, %d landed, %d live" % [spawned, _sum(m.hole_hits), m.sim.count()])
	m.free()

	# Types stay in step with live balls through fusion removals and split births (reactions off; those
	# stand-ins only turned on in memory here). A split half keeps its parent's type.
	for block: String in ["fusion", "split"]:
		m = await _machine(false, 0, block)
		_burst(m, other)
		_check(_in_step and m.sim.count() == 0, "%s on: types out of step with live balls" % block)
		m.free()
	m = await _machine(false, 0, "split")
	(m.sim as GDBallSim).spawn(Vector2(m.cfg.injector.x, m.cfg.injector.y), Vector2(0.0, 100.0), other)
	while (m.sim as GDBallSim).splits == 0 and m.sim.count() > 0:
		m.tick()
	_check((m.sim as GDBallSim).types() == PackedInt32Array([other, other]), "split halves got types %s, want both %d" % [(m.sim as GDBallSim).types(), other])
	m.free()

	# Backpack glow is still tint only with reactions on: same drops give the same sim and swarm.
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
	_check(runs[0] == runs[1], "ball ability changed the type-reaction sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("react") or String(act).containsn("type")),
			"a type-reaction input action exists")

	print("  type reactions: placeholder, off in data; on, touching live balls of different types (default %d for every drop) consume each other; swarm not typed; session-only" % base)
	print("ball type-reaction tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Reactions / cap / one other stand-in only touch
## its own in-memory cfg.
func _machine(react: bool, cap: int = 0, also: String = "") -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if react or cap > 0 or not also.is_empty():
		m.cfg.type_reactions.enabled = react
		if cap > 0:
			m.cfg.sim.max_balls = cap
		if not also.is_empty():
			m.cfg[also].enabled = true
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## Two resting balls in open air, centers one radius apart (touching), with the given types.
func _pair(m: DropMachine, t0: int, t1: int) -> void:
	var sim := m.sim as GDBallSim
	sim.spawn(Vector2(150, AIR_Y), Vector2.ZERO, t0)
	sim.spawn(Vector2(150 + float(m.cfg.sim.ball_radius), AIR_Y), Vector2.ZERO, t1)


## test_machine's seeded 50-ball burst (one drop every 6 ticks, alternating pulls), drained. Peak live count.
## every_other >= 0: odd drops are re-spawned as that type instead (in-memory only).
func _burst(m: DropMachine, every_other: int = -1) -> int:
	var sim := m.sim as GDBallSim
	var peak: int = 0
	_in_step = true
	for i: int in 50:
		if every_other >= 0 and i % 2 == 1:
			sim.spawn(Vector2(m.cfg.injector.x, m.cfg.injector.y), Vector2(0.0, 100.0), every_other)
		else:
			m.drop(float(i % 2))
		for _k: int in 6:
			m.tick()
			peak = maxi(peak, m.sim.count())
			_in_step = _in_step and sim.types().size() == m.sim.count()
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()
		peak = maxi(peak, m.sim.count())
		_in_step = _in_step and sim.types().size() == m.sim.count()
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
