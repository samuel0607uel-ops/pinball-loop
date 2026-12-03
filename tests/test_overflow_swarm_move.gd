extends SceneTree
## Headless tests for the overflow-swarm move stand-in (data/machine.json "swarm.move"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm_move.gd
## Move is off in data. Checks that need it on set it on a machine's own in-memory cfg (drain, pay, fusion,
## split, magnetism and type reactions left at their data defaults, off), usually with a small in-memory cap.
## Velocity is read from data (swarm.vx / swarm.vy), never hard-coded here.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap runs.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_swarm_pay).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion / split / magnetism / type_reactions / overflow_swarm_drain / pay's off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)
## The 320x360 machine panel.
const PANEL := Rect2(0.0, 0.0, 320.0, 360.0)

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.get("drain") == false
			and data.swarm.get("pay") == false and data.swarm.get("pay_coins") == 1.0, "swarm block changed: %s" % [data.swarm])
	_check(data.swarm.get("move") == false and data.swarm.has("vx") and data.swarm.has("vy") and not data.sim.has("move"),
			"move not off in the swarm block, or not outside sim: %s" % [data.swarm])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.magnetism.enabled == false and data.magnetism.range == 24.0 and data.magnetism.strength == 200.0,
			"magnetism defaults changed: %s" % [data.magnetism])
	_check(data.type_reactions.enabled == false, "type reactions on in data: %s" % [data.type_reactions])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): landings free room under the cap, but the swarm only holds, stays home, and coins move only on landings.
	var m: DropMachine = await _held_machine(false)
	var home_rect: Rect2 = m.swarm_rect()
	var bad: PackedStringArray = []
	for t: int in HZ * 20:
		bad.append_array(_tick_checked(m, t))
	_check(bad.is_empty() and m.swarm == HELD and m.overflow == HELD and m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP,
			"move off: swarm %d, overflow %d, %d live, %d landed; %s" % [m.swarm, m.overflow, m.sim.count(), _sum(m.hole_hits), ", ".join(bad.slice(0, 3))])
	_check(m.swarm_at == HOME and m.swarm_rect() == home_rect and home_rect.get_center().x == HOME.x,
			"move off: cluster left home: %s, rect %s -> %s" % [m.swarm_at, home_rect, m.swarm_rect()])
	m.free()

	# Off and on (data cap, swarm empty): the burst matches the off snapshot, pays only landings, and the cluster stays home.
	for move: bool in [false, true]:
		m = await _machine(0, move)
		var peak: int = _burst(m)
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0
				and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and peak <= int(m.cfg.sim.max_balls),
				"move %s, burst: holes %s, %d bounces (want %s, %d), peak %d" % [move, m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, peak])
		_check(m.coins == _landing_pay(m, PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])) and m.swarm_at == HOME,
				"move %s, burst: coins %d not from landings only, or cluster at %s" % [move, m.coins, m.swarm_at])
		m.free()

	# On, small cap: while the swarm holds, the cluster drifts by (vx, vy) px/s, clamped inside the machine box.
	# Swarm, overflow, coins and the live sim are untouched by move.
	m = await _held_machine(true)
	var v := Vector2(m.cfg.swarm.vx, m.cfg.swarm.vy)
	_check(v != Vector2.ZERO, "swarm.vx / vy %s never moves" % v)
	var box := Rect2(m.cfg.box.left, m.cfg.box.top, float(m.cfg.box.right) - float(m.cfg.box.left),
			float(m.cfg.holes.floor) - float(m.cfg.box.top))
	bad.clear()
	var t: int = 0
	for _k: int in HZ:  # first second from home: no bound is near
		bad.append_array(_tick_checked(m, t, box))
		t += 1
	_check(m.swarm_at.distance_to(HOME + v) < 0.01, "move on, 1 s from home: cluster at %s (want %s)" % [m.swarm_at, HOME + v])
	while m.sim.count() > 0 and t < HZ * 20:
		bad.append_array(_tick_checked(m, t, box))
		t += 1
	_check(m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP, "move on: %d live after %d ticks" % [m.sim.count(), t])
	var at0: Vector2 = m.swarm_at
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	for _k: int in HZ:
		bad.append_array(_tick_checked(m, t, box))
		t += 1
	var want: Vector2 = _clamped(m, at0 + v)
	_check(m.swarm_at.distance_to(want) < 0.01 and m.hole_hits == hits and m.coins == c0 and m.sim.count() == 0,
			"move on, held: cluster %s -> %s over 1 s (want %s), coins %d -> %d" % [at0, m.swarm_at, want, c0, m.coins])
	for _k: int in HZ * 30:  # long enough to reach a bound
		bad.append_array(_tick_checked(m, t, box))
		t += 1
	var sr: Rect2 = m.swarm_rect()
	var pinned: bool = (v.x == 0.0 or absf((sr.position.x - box.position.x) if v.x < 0.0 else (sr.end.x - box.end.x)) < 0.01) \
			and (v.y == 0.0 or absf((sr.position.y - box.position.y) if v.y < 0.0 else (sr.end.y - box.end.y)) < 0.01)
	_check(pinned, "move on, 30 s: rect %s not clamped at the box %s edge" % [sr, box])
	_check(bad.is_empty() and m.swarm == HELD and m.overflow == HELD and m.sim.count() == 0 and m.coins == c0,
			"move on: swarm %d, overflow %d, %d live, coins %d; %s" % [m.swarm, m.overflow, m.sim.count(), m.coins, ", ".join(bad.slice(0, 3))])
	print("  move on, cap %d: %d held balls drift %s px/s, pinned at %s inside the box; swarm and overflow stay %d" % [TEST_CAP, HELD, v, m.swarm_at, HELD])

	# On, swarm emptied (poked; no drain): ticks stop drifting and the cluster stays where it stopped (no reset home).
	m.swarm = 0
	var stop: Vector2 = m.swarm_at
	for _k: int in HZ:
		m.tick()
	_check(m.swarm_at == stop and stop != HOME, "empty swarm drifted %s -> %s (or reset home)" % [stop, m.swarm_at])
	_check(m.drop(0.5) and m.sim.count() == 1 and m.swarm == 0 and m.overflow == HELD,
			"drop below the cap with move on: %d live, swarm %d, overflow %d" % [m.sim.count(), m.swarm, m.overflow])
	m.free()

	# On, never held: the cluster sits at home.
	m = await _machine(TEST_CAP, true)
	for _k: int in HZ:
		m.tick()
	_check(m.swarm_at == HOME and m.swarm == 0, "empty swarm moved to %s with move on" % m.swarm_at)
	m.free()

	# Backpack glow is still tint only with move on: same drops give the same sim, swarm, coins and cluster.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(TEST_CAP, true)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm, m.overflow, m.coins, m.swarm_at])
		m.free()
	_check(runs[0] == runs[1] and runs[0][3] > 0 and runs[0][6] != HOME, "ball ability changed the move sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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

	# In Main, move off (data default): the lever's refused ball joins the swarm, and the hook sits at home in the
	# machine panel, clear of the pegs, injector and right column. Then, move on in memory, it stays on the panel.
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
	_check(m.swarm == 1 and m.overflow == 1 and m.swarm_at == HOME, "lever at the cap: swarm %d, overflow %d, at %s" % [m.swarm, m.overflow, m.swarm_at])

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
	sr = m.swarm_rect()
	var inj: Dictionary = m.cfg.injector
	var rad: float = m.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - rad, float(inj.y) - rad, 2.0 * (float(inj.jitter_x) + rad), 2.0 * rad)
	_check(sr.end.y < float(m.cfg.pegs.top) - float(m.cfg.pegs.radius) and not sr.intersects(spawn_band),
			"swarm hook %s covers the pegs or the injector %s" % [sr, spawn_band])
	bad.clear()
	for move: bool in [false, true]:
		m.cfg.swarm.move = move
		for k: int in HZ * 20:
			m._physics_process(0.0)
			if k % HZ == 0:
				sr = m.swarm_rect()
				var hook := Rect2(slot.position + sr.position, sr.size)
				if not (slot.encloses(hook) and box.grow(0.01).encloses(sr)):
					bad.append("move %s, t %d: hook %s off the machine panel %s" % [move, k, hook, slot])
				for name: String in others:
					if hook.intersects(others[name]):
						bad.append("move %s, t %d: hook %s covers %s %s" % [move, k, hook, name, others[name]])
		_check(m.swarm == 1 and m.overflow == 1 and m.sim.count() == 0 and (m.swarm_at == HOME) != move,
				"Main move %s: swarm %d, overflow %d, %d live, cluster %s" % [move, m.swarm, m.overflow, m.sim.count(), m.swarm_at])
	_check(bad.is_empty(), "Main: %s" % ", ".join(bad.slice(0, 3)))
	_check(m.find_children("*", "Control").is_empty(), "move added Control nodes to the machine")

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
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("swarm") or String(act).containsn("move")),
			"a swarm / move input action exists")

	print("  swarm move: placeholder, off in data; on, a held swarm's cluster drifts %s px/s, clamped in the box; stops when empty; not saved" % v)
	print("overflow swarm move tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Move / cap only touch its own in-memory cfg.
func _machine(cap: int = 0, move: bool = false) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.swarm.move = move
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops, plus HELD refused drops sitting in the swarm.
func _held_machine(move: bool) -> DropMachine:
	var m: DropMachine = await _machine(TEST_CAP, move)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	for i: int in HELD:
		_check(not m.drop(0.5) and m.swarm == i + 1 and m.overflow == i + 1 and m.sim.count() == TEST_CAP,
				"refused drop %d: swarm %d, overflow %d, %d live" % [i, m.swarm, m.overflow, m.sim.count()])
	return m


## One tick, then check: coins grew by exactly this tick's landing payouts; swarm and overflow did not move; the
## live sim only shrank by landings; and, if `box` is given, the cluster rect stays in it and on the panel.
func _tick_checked(m: DropMachine, t: int, box: Rect2 = Rect2()) -> PackedStringArray:
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	var n0: int = m.sim.count()
	var held := Vector2i(m.swarm, m.overflow)
	var gone0: int = _sum(m.hole_hits) + m.recycled
	m.tick()
	var gone: int = _sum(m.hole_hits) + m.recycled - gone0
	var want: int = _landing_pay(m, hits)
	var sr: Rect2 = m.swarm_rect()
	if m.coins - c0 != want or Vector2i(m.swarm, m.overflow) != held or m.sim.count() != n0 - gone \
			or (box.has_area() and not (box.grow(0.01).encloses(sr) and PANEL.encloses(sr))):
		return PackedStringArray(["tick %d: coins +%d (want +%d), swarm/overflow %s -> %s, live %d -> %d (%d gone), rect %s"
				% [t, m.coins - c0, want, held, Vector2i(m.swarm, m.overflow), n0, m.sim.count(), gone, sr]])
	return PackedStringArray()


## `at` clamped the way the stand-in clamps the cluster: its rect inside the machine box.
func _clamped(m: DropMachine, at: Vector2) -> Vector2:
	var sr: Rect2 = m.swarm_rect()
	var off: Vector2 = sr.position - m.swarm_at
	var lo: Vector2 = Vector2(m.cfg.box.left, m.cfg.box.top) - off
	var hi: Vector2 = Vector2(m.cfg.box.right, m.cfg.holes.floor) - (off + sr.size)
	return at.clamp(lo, hi)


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
