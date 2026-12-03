extends SceneTree
## Headless tests for the overflow-swarm pay stand-in (data/machine.json "swarm.pay"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm_pay.gd
## Pay is off in data. Checks that need it on set it on a machine's own in-memory cfg (drain, fusion, split,
## magnetism and type reactions left at their data defaults, off), usually with a small in-memory cap.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap runs.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_swarm_drain).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## test_ball_fusion / split / magnetism / type_reactions / overflow_swarm_drain's off snapshot of the seeded 50-ball burst.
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
	_check(data.swarm.x == 120.0 and data.swarm.y == 22.0 and data.swarm.get("drain") == false,
			"swarm block changed or drain on: %s" % [data.swarm])
	_check(data.swarm.get("pay") == false and data.swarm.has("pay_coins") and not data.sim.has("pay"),
			"pay not off in the swarm block, or not outside sim: %s" % [data.swarm])
	_check(data.fusion.enabled == false and data.fusion.blend == 0.5, "fusion defaults changed: %s" % [data.fusion])
	_check(data.split.enabled == false and data.split.kick == 30.0, "split defaults changed: %s" % [data.split])
	_check(data.magnetism.enabled == false and data.magnetism.range == 24.0 and data.magnetism.strength == 200.0,
			"magnetism defaults changed: %s" % [data.magnetism])
	_check(data.type_reactions.enabled == false, "type reactions on in data: %s" % [data.type_reactions])
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default): landings free room under the cap, the funnel releases the pile, and coins move only on landings.
	var m: DropMachine = await _held_machine(false)
	var bad: PackedStringArray = []
	for t: int in HZ * 20:
		bad.append_array(_tick_checked(m, t, 0))
	_check(bad.is_empty() and m.swarm == 0 and m.overflow == HELD and m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP + HELD,
			"pay off: swarm %d, overflow %d, %d live, %d landed; %s" % [m.swarm, m.overflow, m.sim.count(), _sum(m.hole_hits), ", ".join(bad.slice(0, 3))])
	m.free()

	# Off and on (data cap, swarm empty): the burst matches the off snapshot and pays the same, so an empty swarm pays nothing.
	var burst_coins: Array = []
	for pay: bool in [false, true]:
		m = await _machine(0, pay)
		var peak: int = _burst(m)
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0
				and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and peak <= int(m.cfg.sim.max_balls),
				"pay %s, burst: holes %s, %d bounces (want %s, %d), peak %d" % [pay, m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, peak])
		_check(m.coins == _landing_pay(m, PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), "pay %s, burst coins %d not from landings only" % [pay, m.coins])
		burst_coins.append(m.coins)
		m.free()
	_check(burst_coins[0] == burst_coins[1], "empty swarm paid: burst coins %s" % [burst_coins])

	# On, small cap: every tick the pile still holds balls after the funnel's release pays pay_coins on top of landings
	# (raw: no hole table, upgrades or funnel combo); pay never touches the pile, overflow or the sim. While the sim is
	# full nothing lands or releases, so each tick pays exactly pay_coins.
	m = await _held_machine(true)
	var per: int = int(m.cfg.swarm.pay_coins)
	_check(per > 0, "swarm.pay_coins %d pays nothing" % per)
	bad.clear()
	var c0: int = m.coins
	for k: int in HZ:
		bad.append_array(_tick_checked(m, k, per))
	_check(m.coins == c0 + HZ * per and _sum(m.hole_hits) == 0 and m.sim.count() == TEST_CAP and m.swarm == HELD and m.overflow == HELD,
			"pay on, full sim: coins %d -> %d over %d ticks (want +%d), swarm %d, overflow %d" % [c0, m.coins, HZ, HZ * per, m.swarm, m.overflow])
	var t: int = HZ
	while (m.swarm > 0 or m.sim.count() > 0) and t < HZ * 30:
		bad.append_array(_tick_checked(m, t, per))
		t += 1
	_check(bad.is_empty() and m.swarm == 0 and m.overflow == HELD and m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP + HELD,
			"pay on: swarm %d, overflow %d, %d live, %d landed after %d ticks; %s" % [m.swarm, m.overflow, m.sim.count(), _sum(m.hole_hits), t, ", ".join(bad.slice(0, 3))])
	print("  pay on, cap %d: %d held balls pay %d coin(s) per tick until the funnel releases the last; overflow stays %d" % [TEST_CAP, HELD, per, HELD])
	m.free()

	# On, swarm empty: ticks pay nothing, and a drop below the cap still spawns a live ball that pays only its landing.
	m = await _machine(TEST_CAP, true)
	for _k: int in HZ:
		m.tick()
	_check(m.coins == 0 and m.swarm == 0, "empty swarm paid %d with pay on" % m.coins)
	_check(m.drop(0.5) and m.sim.count() == 1 and m.swarm == 0 and m.overflow == 0, "drop below the cap with pay on: %d live, swarm %d" % [m.sim.count(), m.swarm])
	bad.clear()
	for k: int in HZ * 10:
		if m.sim.count() == 0:
			break
		bad.append_array(_tick_checked(m, k, 0))
	_check(bad.is_empty() and m.sim.count() == 0 and _sum(m.hole_hits) == 1 and m.swarm == 0 and m.overflow == 0,
			"empty swarm, one drop: %s" % ", ".join(bad.slice(0, 3)))
	m.free()

	# Backpack glow is still tint only with pay on: same drops give the same sim, swarm and coins.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(TEST_CAP, true)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm, m.overflow, m.coins])
		m.free()
	_check(runs[0] == runs[1] and runs[0][3] > 0, "ball ability changed the pay sim: %s / %s" % [runs[0].slice(2), runs[1].slice(2)])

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

	# In Main: the funnel hook stays in the machine panel, clear of the pegs, injector and right column; with pay on
	# in memory the lever's refused ball pays into the shared coins until it drops from the funnel; not saved.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	m.cfg.swarm.pay = true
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
	_check(m.find_children("*", "Control").is_empty(), "pay added Control nodes to the machine")

	bad.clear()
	for k: int in HZ * 20:
		bad.append_array(_tick_checked(m, k, int(m.cfg.swarm.pay_coins), true))
		_check(m.sim.count() <= TEST_CAP, "Main pay passed the cap: %d live" % m.sim.count())
	_check(bad.is_empty() and m.swarm == 0 and m.overflow == 1 and m.sim.count() == 0, "Main pay: swarm %d, overflow %d, %d live; %s"
			% [m.swarm, m.overflow, m.sim.count(), ", ".join(bad.slice(0, 3))])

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
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("pay") or String(act).containsn("swarm")),
			"a pay / swarm input action exists")

	print("  swarm pay: placeholder, off in data; on, a held swarm pays %d coin(s) per tick (raw, no upgrades); swarm/overflow untouched; not saved" % per)
	print("overflow swarm pay tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Pay / cap only touch its own in-memory cfg.
func _machine(cap: int = 0, pay: bool = false) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.swarm.pay = pay
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops, plus HELD refused drops sitting in the swarm.
func _held_machine(pay: bool) -> DropMachine:
	var m: DropMachine = await _machine(TEST_CAP, pay)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	for i: int in HELD:
		_check(not m.drop(0.5) and m.swarm == i + 1 and m.overflow == i + 1 and m.sim.count() == TEST_CAP,
				"refused drop %d: swarm %d, overflow %d, %d live" % [i, m.swarm, m.overflow, m.sim.count()])
	return m


## One tick, then check: coins grew by exactly this tick's landing payouts plus `per` (only while the pile still held
## balls after the funnel's release); overflow did not move; the pile only shrank by that release (one ball, iff it
## held one and landings left room) and the live sim only by landings. Problems, if any.
## `physics` drives Main's _physics_process instead of tick() (lever released, so it is one tick).
func _tick_checked(m: DropMachine, t: int, per: int, physics: bool = false) -> PackedStringArray:
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	var n0: int = m.sim.count()
	var held := Vector2i(m.swarm, m.overflow)
	var gone0: int = _sum(m.hole_hits) + m.recycled
	if physics:
		m._physics_process(0.0)
	else:
		m.tick()
	var gone: int = _sum(m.hole_hits) + m.recycled - gone0
	var out: int = 1 if held.x > 0 and n0 - gone < int(m.cfg.sim.max_balls) else 0
	var want: int = _landing_pay(m, hits) + (per if held.x - out > 0 else 0)
	if m.coins - c0 != want or Vector2i(m.swarm, m.overflow) != held - Vector2i(out, 0) or m.sim.count() != n0 - gone + out:
		return PackedStringArray(["tick %d: coins +%d (want +%d), swarm/overflow %s -> %s, live %d -> %d (%d gone)"
				% [t, m.coins - c0, want, held, Vector2i(m.swarm, m.overflow), n0, m.sim.count(), gone]])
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
