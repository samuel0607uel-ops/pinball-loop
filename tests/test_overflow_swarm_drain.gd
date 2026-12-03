extends SceneTree
## Headless tests for the overflow-swarm drain, now the funnel's always-on release (data/machine.json "swarm.drain"
## is superseded and no longer read). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm_drain.gd
## Checks run with swarm.drain both off (data) and on (in-memory cfg) to show the flag changes nothing (fusion, split,
## magnetism and type reactions left at their data defaults, off), usually with a small in-memory cap.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap runs.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_ball_type_reactions).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion / split / magnetism / type_reactions' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.swarm.x == 120.0 and data.swarm.y == 22.0 and data.swarm.get("drain") == false and not data.sim.has("drain"),
			"swarm block changed or drain not off outside sim: %s" % [data.swarm])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.magnetism.enabled == false and data.magnetism.range == 24.0 and data.magnetism.strength == 200.0,
			"magnetism defaults changed: %s" % [data.magnetism])
	_check(data.type_reactions.enabled == false, "type reactions on in data: %s" % [data.type_reactions])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off and on (data cap, swarm empty): the burst matches the off snapshot, so an empty swarm spawns nothing.
	var m: DropMachine
	for drain: bool in [false, true]:
		m = await _machine(0, drain)
		var peak: int = _burst(m)
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0
				and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and peak <= int(m.cfg.sim.max_balls),
				"drain %s, burst: holes %s, %d bounces (want %s, %d), peak %d" % [drain, m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, peak])
		m.free()

	# Off (data default) and on, small cap: always-on release, the flag changes nothing (no pause, no double release).
	# Each tick, one held ball re-enters iff the swarm is non-empty and landings left room. It spawns at the funnel
	# mouth moving down at a zero-charge pull, default type; overflow never shrinks or grows.
	var at := Vector2.ZERO
	for drain: bool in [false, true]:
		m = await _held_machine(drain)
		at = Vector2(m.cfg.swarm.x, m.cfg.swarm.y)
		var first_drain: int = _check_release(m, "drain %s" % drain)
		print("  drain %s, cap %d: %d held balls re-entered from tick %d; overflow stays %d" % [drain, TEST_CAP, HELD, first_drain, m.overflow])

		# A drop below the cap still spawns a live ball, and with the swarm empty ticks spawn nothing extra.
		_check(m.drop(0.5) and m.sim.count() == 1 and m.swarm == 0 and m.overflow == HELD, "drop below the cap, drain %s: %d live, swarm %d" % [drain, m.sim.count(), m.swarm])
		var landed: int = _sum(m.hole_hits)
		var worst: int = 0
		while m.sim.count() > 0 and _sum(m.hole_hits) == landed:
			m.tick()
			worst = maxi(worst, m.sim.count())
		_check(worst <= 1 and m.sim.count() == 0 and _sum(m.hole_hits) == landed + 1 and m.swarm == 0, "empty swarm spawned extras: peak %d" % worst)
		m.free()

	# Backpack glow is still tint only with drain on: same drops give the same sim and swarm.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(TEST_CAP, true)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm, m.overflow])
		m.free()
	_check(runs[0] == runs[1] and runs[0][4] > 0, "ball ability changed the drain sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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

	# In Main: the funnel hook stays in the machine panel, clear of the pegs, injector and right column; with drain
	# at its data default (off, no longer read) the lever's refused ball drops back from the funnel once room frees;
	# nothing is saved.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	m.cfg.sim.max_balls = TEST_CAP
	m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	while m.sim.count() < TEST_CAP:
		m.sim.spawn(Vector2(40.0 + 20.0 * m.sim.count(), 30.0), Vector2.ZERO)
	Input.action_press(&"drop")
	for _i: int in 30:
		m._physics_process(0.0)
	Input.action_release(&"drop")
	m._physics_process(0.0)
	_check(m.swarm == 1 and m.overflow == 1, "lever at the cap: swarm %d, overflow %d" % [m.swarm, m.overflow])

	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var sr: Rect2 = m.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	var box: Dictionary = m.cfg.box
	var inj: Dictionary = m.cfg.injector
	var rad: float = m.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - rad, float(inj.y) - rad, 2.0 * (float(inj.jitter_x) + rad), 2.0 * rad)
	_check(slot.encloses(hook) and sr.position.x >= float(box.left) and sr.end.x <= float(box.right) and sr.position.y >= float(box.top),
			"swarm hook %s outside the machine panel / box" % hook)
	_check(sr.end.y < float(m.cfg.pegs.top) - float(m.cfg.pegs.radius) and not sr.intersects(spawn_band),
			"swarm hook %s covers the pegs or the injector %s" % [sr, spawn_band])
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"tower / wave readout": (main.get_node("Tower") as Control).get_global_rect(),
		"effects readout": (main.get_node("Effects") as Control).get_global_rect(),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	for name: String in others:
		_check(not hook.intersects(others[name]), "swarm hook %s covers %s %s" % [hook, name, others[name]])
	_check(m.find_children("*", "Control").is_empty(), "the drain added Control nodes to the machine")

	for _t: int in HZ * 20:
		if m.swarm == 0:
			break
		m._physics_process(0.0)
		_check(m.sim.count() <= TEST_CAP, "Main drain passed the cap: %d live" % m.sim.count())
	_check(m.swarm == 0 and m.overflow == 1, "Main drain: swarm %d, overflow %d" % [m.swarm, m.overflow])

	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	_check(keys == want_keys and not JSON.stringify(saved).containsn("swarm"), "save keys changed: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("drain") or String(act).containsn("swarm")),
			"a drain / swarm input action exists")

	print("  swarm drain: superseded by the funnel's always-on release; one held ball per tick re-enters at %s when there's room, swarm.drain off or on; overflow untouched; not saved" % at)
	print("overflow swarm drain tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Drain / cap only touch its own in-memory cfg.
func _machine(cap: int = 0, drain: bool = false) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.swarm.drain = drain
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops, plus HELD refused drops sitting in the swarm.
func _held_machine(drain: bool) -> DropMachine:
	var m: DropMachine = await _machine(TEST_CAP, drain)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	for i: int in HELD:
		_check(not m.drop(0.5) and m.swarm == i + 1 and m.overflow == i + 1 and m.sim.count() == TEST_CAP,
				"refused drop %d: swarm %d, overflow %d, %d live" % [i, m.swarm, m.overflow, m.sim.count()])
	return m


## Ticks a _held_machine until its swarm and sim are empty, checking every tick: one held ball re-enters iff the
## swarm held one and landings left room, at the funnel mouth moving down at a zero-charge pull, default type;
## overflow never moves. Returns the first release tick.
func _check_release(m: DropMachine, label: String) -> int:
	var at := Vector2(m.cfg.swarm.x, m.cfg.swarm.y)
	var vel := Vector2(0.0, m.cfg.injector.min_speed)
	var base: int = m.cfg.type_reactions.default_type
	var first_drain: int = -1
	var bad: PackedStringArray = []
	for t: int in HZ * 30:
		var n0: int = m.sim.count()
		var s0: int = m.swarm
		var gone0: int = _sum(m.hole_hits) + m.recycled
		m.tick()
		var gone: int = _sum(m.hole_hits) + m.recycled - gone0
		var want: int = 1 if s0 > 0 and n0 - gone < TEST_CAP else 0
		if s0 - m.swarm != want or m.overflow != HELD or m.sim.count() != n0 - gone + want or m.sim.count() > TEST_CAP:
			bad.append("tick %d: live %d->%d (%d gone), swarm %d->%d, overflow %d" % [t, n0, m.sim.count(), gone, s0, m.swarm, m.overflow])
		if want == 1:
			var last: int = m.sim.count() - 1
			if m.sim.positions()[last] != at or m.sim.velocities()[last] != vel or (m.sim as GDBallSim).types()[last] != base:
				bad.append("tick %d: re-entered at %s moving %s" % [t, m.sim.positions()[last], m.sim.velocities()[last]])
			if first_drain < 0:
				first_drain = t
				_check(gone > 0 and n0 == TEST_CAP, "%s: first drain at tick %d without a landing freeing the full sim (%d gone, %d live)" % [label, t, gone, n0])
		if m.swarm == 0 and m.sim.count() == 0:
			break
	_check(bad.is_empty(), "%s: %s" % [label, ", ".join(bad.slice(0, 3))])
	_check(first_drain >= 0 and m.swarm == 0 and m.overflow == HELD and m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP + HELD and m.recycled == 0,
			"%s: swarm %d, overflow %d, %d live, %d landed of %d" % [label, m.swarm, m.overflow, m.sim.count(), _sum(m.hole_hits), TEST_CAP + HELD])
	return first_drain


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
