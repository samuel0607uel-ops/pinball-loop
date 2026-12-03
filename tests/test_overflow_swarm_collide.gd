extends SceneTree
## Headless tests for the overflow-swarm collide stand-in (data/machine.json "swarm.collide"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm_collide.gd
## Collide is off in data. Checks that need it on set it on a machine's own in-memory cfg (drain, pay, move, fusion,
## split, magnetism and type reactions left at their data defaults, off), usually with a small in-memory cap.
## The collider radius is read from data (swarm.collide_radius), never hard-coded here.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap runs.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_swarm_move).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)
## One live ball shot sideways through the cluster, relative to the point it aims at: clear of pegs and walls.
const SHOT_FROM := Vector2(-24.0, -4.0)
const SHOT_V := Vector2(240.0, 0.0)
const SHOT_TICKS := 48
## Where a poked, emptied swarm's cluster was "left" (as if a past move stopped there).
const LEFT_AT := Vector2(80.0, 22.0)

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.get("drain") == false and data.swarm.get("pay") == false
			and data.swarm.get("pay_coins") == 1.0 and data.swarm.get("move") == false and data.swarm.has("vx") and data.swarm.has("vy"),
			"swarm block changed: %s" % [data.swarm])
	_check(data.swarm.get("collide") == false and float(data.swarm.get("collide_radius", 0.0)) > 0.0
			and not data.sim.has("collide") and not data.sim.has("collide_radius"),
			"collide not off in the swarm block, or not outside sim: %s" % [data.swarm])
	var rr: float = float(data.sim.ball_radius) + float(data.swarm.collide_radius)
	_check(float(data.sim.max_speed) / HZ < rr, "collider tunnels: max_speed / %d >= %f" % [HZ, rr])
	_check(SHOT_FROM.length() > rr, "test shot starts inside the collider")
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.magnetism.enabled == false and data.magnetism.range == 24.0 and data.magnetism.strength == 200.0,
			"magnetism defaults changed: %s" % [data.magnetism])
	_check(data.type_reactions.enabled == false, "type reactions on in data: %s" % [data.type_reactions])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default), held swarm: a ball shot through the cluster passes through; the swarm only holds at home.
	var bad: PackedStringArray = []
	var m: DropMachine = await _held_machine(false, bad)
	var off_path: PackedVector2Array = _shot(m, HOME, bad)
	var closest: float = INF
	for p: Vector2 in off_path:
		closest = minf(closest, p.length())
	_check(closest < rr and off_path[-1].x > rr, "collide off: shot did not pass through (closest %f, end %s)" % [closest, off_path[-1]])
	for t: int in HZ * 20:
		bad.append_array(_tick_checked(m, t))
	_check(bad.is_empty() and m.swarm == HELD and m.overflow == HELD and m.sim.count() == 0 and m.swarm_at == HOME,
			"collide off: swarm %d, overflow %d, %d live, at %s; %s" % [m.swarm, m.overflow, m.sim.count(), m.swarm_at, ", ".join(bad.slice(0, 3))])
	m.free()

	# Off and on (data cap, swarm empty): the burst matches the off snapshot, pays only landings, and the cluster stays home.
	for collide: bool in [false, true]:
		m = await _machine(0, collide)
		var peak: int = _burst(m)
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0
				and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and peak <= int(m.cfg.sim.max_balls),
				"collide %s, burst: holes %s, %d bounces (want %s, %d), peak %d" % [collide, m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, peak])
		_check(m.coins == _landing_pay(m, PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])) and m.swarm_at == HOME,
				"collide %s, burst: coins %d not from landings only, or cluster at %s" % [collide, m.coins, m.swarm_at])
		m.free()

	# On, held swarm: the same shot bounces off the cluster and never ends a tick inside the collider. Swarm, overflow,
	# coins, swarm_at, the live count and static_bounces are untouched by the bounce (_shot checks every tick).
	bad.clear()
	m = await _held_machine(true, bad)
	var on_path: PackedVector2Array = _shot(m, HOME, bad)
	var inside: int = 0
	for p: Vector2 in on_path:
		if p.length() < rr - 0.01:
			inside += 1
	_check(on_path != off_path and inside == 0 and on_path[-1].x < -rr and m.sim.velocities()[0].x < 0.0,
			"collide on: shot not bounced (%d ticks inside, end %s, v %s)" % [inside, on_path[-1], m.sim.velocities()[0]])
	for t: int in HZ * 20:
		bad.append_array(_tick_checked(m, t))
	_check(bad.is_empty() and m.swarm == HELD and m.overflow == HELD and m.sim.count() == 0 and m.swarm_at == HOME,
			"collide on: swarm %d, overflow %d, %d live, at %s; %s" % [m.swarm, m.overflow, m.sim.count(), m.swarm_at, ", ".join(bad.slice(0, 3))])
	print("  collide on, cap %d: a shot through the held cluster bounces back to %s; swarm and overflow stay %d" % [TEST_CAP, on_path[-1] + HOME, HELD])

	# On, swarm emptied (poked; no drain), cluster left away from home: a shot through that point is not bounced.
	m.swarm = 0
	m.swarm_at = LEFT_AT
	var empty_path: PackedVector2Array = _shot(m, LEFT_AT, bad)
	var dev: float = 0.0
	for k: int in off_path.size():
		dev = maxf(dev, empty_path[k].distance_to(off_path[k]))
	_check(dev < 0.01 and bad.is_empty() and m.swarm == 0 and m.overflow == HELD,
			"empty swarm still collides: path off by %f; %s" % [dev, ", ".join(bad.slice(0, 3))])
	m.free()

	# Backpack glow is still tint only with collide on: same drops and shot give the same sim, swarm, coins and cluster.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		bad.clear()
		m = await _held_machine(true, bad)
		m.ball_ability = ability
		var path: PackedVector2Array = _shot(m, HOME, bad)
		runs.append([path, m.sim.velocities(), m.hole_hits, m.swarm, m.overflow, m.coins, m.swarm_at, bad.is_empty()])
		m.free()
	_check(runs[0] == runs[1] and runs[0][0] == on_path, "ball ability changed the collide sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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

	# In Main, collide off (data default): the lever's refused ball joins the swarm, and the hook sits at home in the
	# machine panel, clear of the pegs, injector and right column.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	_check(m.cfg.swarm.collide == false, "Main machine has collide on")
	m.cfg.sim.max_balls = TEST_CAP
	m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	while m.sim.count() < TEST_CAP:
		m.sim.spawn(Vector2(40.0 + 20.0 * m.sim.count(), 30.0), Vector2.ZERO)
	Input.action_press(&"drop")
	for _i: int in 30:
		m._physics_process(0.0)
	Input.action_release(&"drop")
	m._physics_process(0.0)
	for _k: int in HZ * 20:
		m._physics_process(0.0)
	_check(m.swarm == 1 and m.overflow == 1 and m.sim.count() == 0 and m.swarm_at == HOME,
			"Main lever at the cap: swarm %d, overflow %d, %d live, at %s" % [m.swarm, m.overflow, m.sim.count(), m.swarm_at])

	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"tower / wave readout": (main.get_node("Tower") as Control).get_global_rect(),
		"effects readout": (main.get_node("Effects") as Control).get_global_rect(),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	var sr: Rect2 = m.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	var inj: Dictionary = m.cfg.injector
	var rad: float = m.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - rad, float(inj.y) - rad, 2.0 * (float(inj.jitter_x) + rad), 2.0 * rad)
	_check(slot.encloses(hook) and sr.end.y < float(m.cfg.pegs.top) - float(m.cfg.pegs.radius) and not sr.intersects(spawn_band),
			"swarm hook %s off the panel %s, or covers the pegs or the injector %s" % [hook, slot, spawn_band])
	for name: String in others:
		_check(not hook.intersects(others[name]), "swarm hook %s covers %s %s" % [hook, name, others[name]])
	_check(m.find_children("*", "Control").is_empty(), "collide added Control nodes to the machine")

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
		var hits_for_key: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits_for_key == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits_for_key])
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("swarm") or String(act).containsn("collide")),
			"a swarm / collide input action exists")

	print("  swarm collide: placeholder, off in data; on, a held swarm bounces live balls off a %s px circle; empty swarm doesn't; not saved" % data.swarm.collide_radius)
	print("overflow swarm collide tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Collide / cap only touch its own in-memory cfg.
func _machine(cap: int = 0, collide: bool = false) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.swarm.collide = collide
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops plus HELD refused drops in the swarm, ticked (checked) until every live
## ball has landed.
func _held_machine(collide: bool, bad: PackedStringArray) -> DropMachine:
	var m: DropMachine = await _machine(TEST_CAP, collide)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	for i: int in HELD:
		_check(not m.drop(0.5) and m.swarm == i + 1 and m.overflow == i + 1 and m.sim.count() == TEST_CAP,
				"refused drop %d: swarm %d, overflow %d, %d live" % [i, m.swarm, m.overflow, m.sim.count()])
	var t: int = 0
	while m.sim.count() > 0 and t < HZ * 20:
		bad.append_array(_tick_checked(m, t))
		t += 1
	_check(m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP, "collide %s: %d live after %d ticks" % [collide, m.sim.count(), t])
	return m


## Spawns one live ball (the sim must be empty) at `at` + SHOT_FROM moving SHOT_V, ticks SHOT_TICKS, and returns its
## path relative to `at`. Every tick: swarm, overflow, coins, swarm_at, the live count and static_bounces must not move.
func _shot(m: DropMachine, at: Vector2, bad: PackedStringArray) -> PackedVector2Array:
	var sim := m.sim as GDBallSim
	_check(m.sim.count() == 0 and m.sim.spawn(at + SHOT_FROM, SHOT_V), "shot: sim not empty or spawn refused")
	var held: Array = [m.swarm, m.overflow, m.coins, m.swarm_at, 1, sim.static_bounces]
	var path := PackedVector2Array()
	for t: int in SHOT_TICKS:
		m.tick()
		var now: Array = [m.swarm, m.overflow, m.coins, m.swarm_at, m.sim.count(), sim.static_bounces]
		if now != held:
			bad.append("shot tick %d: swarm, overflow, coins, at, live, static bounces %s -> %s" % [t, held, now])
			break
		path.append(m.sim.positions()[0] - at)
	return path


## One tick, then check: coins grew by exactly this tick's landing payouts; swarm, overflow and the cluster did not
## move; the live sim only shrank by landings and stays under the cap.
func _tick_checked(m: DropMachine, t: int) -> PackedStringArray:
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	var n0: int = m.sim.count()
	var held: Array = [m.swarm, m.overflow, m.swarm_at]
	var gone0: int = _sum(m.hole_hits) + m.recycled
	m.tick()
	var gone: int = _sum(m.hole_hits) + m.recycled - gone0
	var want: int = _landing_pay(m, hits)
	var now: Array = [m.swarm, m.overflow, m.swarm_at]
	if m.coins - c0 != want or now != held or m.sim.count() != n0 - gone or m.sim.count() > int(m.cfg.sim.max_balls):
		return PackedStringArray(["tick %d: coins +%d (want +%d), swarm/overflow/at %s -> %s, live %d -> %d (%d gone)"
				% [t, m.coins - c0, want, held, now, n0, m.sim.count(), gone]])
	return PackedStringArray()


## What the landings since `before` pay under the machine's own hole table and bought upgrades.
func _landing_pay(m: DropMachine, before: PackedInt32Array) -> int:
	var total: int = 0
	for k: int in m.hole_hits.size():
		total += (m.hole_hits[k] - before[k]) * m.session.upgrades.payout(m._rewards[k])
	return total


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
