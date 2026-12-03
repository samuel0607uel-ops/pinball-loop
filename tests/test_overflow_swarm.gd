extends SceneTree
## Headless tests for the overflow swarm stand-in (DropMachine.swarm). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm.gd
## Most checks run on a machine whose in-memory cfg has a small cap (TEST_CAP) so they don't have
## to fill the data cap; the data cap is read from data/machine.json, never hard-coded here.

## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## The playtested drop-machine feel this slice must not retune (same snapshot as test_backpack_effects).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.has("swarm") and not data.sim.has("swarm"), "swarm tunables belong outside sim")
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Data cap (the live cap, min(budget.live_balls, sim.max_balls)): empty below it; a drop at the cap is refused,
	# counted, and joins the swarm.
	var m: DropMachine = await _machine()
	var cap: int = mini(int(m.cfg.budget.live_balls), int(m.cfg.sim.max_balls))
	_check(m.swarm == 0 and m.overflow == 0, "fresh machine: swarm %d, overflow %d" % [m.swarm, m.overflow])
	while m.sim.count() < cap:
		m.sim.spawn(Vector2(160, 30), Vector2.ZERO)
	_check(m.swarm == 0, "filling to the %d cap grew the swarm to %d" % [cap, m.swarm])
	_check(not m.drop(0.0) and m.overflow == 1 and m.swarm == 1 and m.sim.count() == cap,
			"drop at the %d data cap: overflow %d, swarm %d, %d live" % [cap, m.overflow, m.swarm, m.sim.count()])
	m.free()

	# Small in-memory cap: drops below it spawn live balls and leave the swarm empty; drops at it don't spawn.
	m = await _machine(TEST_CAP)
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0 and m.overflow == 0,
				"drop %d below the cap: %d live, swarm %d" % [i, m.sim.count(), m.swarm])
	for i: int in 3:
		_check(not m.drop(0.5) and m.swarm == i + 1 and m.overflow == i + 1 and m.sim.count() == TEST_CAP,
				"refused drop %d: swarm %d, overflow %d, %d live" % [i, m.swarm, m.overflow, m.sim.count()])

	# Keep pulling while it plays out: live balls never pass the cap, every refusal joins the pile, and the
	# funnel's always-on release drops at most one waiting ball per tick into freed room until the pile is empty.
	var refused: int = m.overflow
	var spawned: int = TEST_CAP
	var worst: int = 0
	var bad_release: bool = false
	for t: int in 240 * 300:
		if t >= 240 * 8 and m.swarm == 0 and m.sim.count() == 0:
			break
		if t % 12 == 0 and t < 240 * 8:
			var before: int = m.swarm
			if m.drop(float(t % 5) / 4.0):
				spawned += 1
				_check(m.swarm == before, "a live drop grew the swarm %d -> %d" % [before, m.swarm])
			else:
				refused += 1
		var held := Vector2i(m.swarm, m.overflow)
		m.tick()
		bad_release = bad_release or m.overflow != held.y or held.x - m.swarm not in [0, 1]
		worst = maxi(worst, m.sim.count())
	_check(worst <= TEST_CAP and not bad_release, "live balls reached %d over the %d cap, or a tick released badly %s" % [worst, TEST_CAP, bad_release])
	_check(m.swarm == 0 and m.overflow == refused and refused > 3, "swarm %d, overflow %d, refused %d" % [m.swarm, m.overflow, refused])
	_check(m.sim.count() == 0 and _sum(m.hole_hits) == spawned + refused and m.recycled == 0,
			"%d spawned, %d refused, %d landed, %d still live, %d recycled" % [spawned, refused, _sum(m.hole_hits), m.sim.count(), m.recycled])
	print("  small cap %d: %d live drops and %d refused (funnel-released) balls landed" % [TEST_CAP, spawned, refused])
	m.free()

	# Glow is still tint only: same drops (live and refused) give the same sim and swarm with or without it.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		m = await _machine(TEST_CAP)
		m.ball_ability = ability
		for i: int in 40:
			m.drop(i / 40.0)
			for _k: int in 6:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.swarm])
		m.free()
	_check(runs[0] == runs[1] and runs[0][3] > 0, "ball ability changed the sim or swarm: swarm %d / %d" % [runs[0][3], runs[1][3]])

	# In Main: the lever at the cap feeds the swarm; the hook sits in the machine panel, clear of the
	# peg field, the injector, and every right-column control; the swarm isn't saved.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	_cap(m, TEST_CAP)
	_check(m.swarm == 0, "fresh Main: swarm %d" % m.swarm)
	while m.sim.count() < TEST_CAP:
		m.sim.spawn(Vector2(40.0 + 20.0 * m.sim.count(), 30.0), Vector2.ZERO)
	Input.action_press(&"drop")
	for _i: int in 30:
		m._physics_process(0.0)
	Input.action_release(&"drop")
	m._physics_process(0.0)
	_check(m.swarm == 1 and m.overflow == 1 and m.sim.count() <= TEST_CAP, "lever at the cap: swarm %d, overflow %d" % [m.swarm, m.overflow])
	var drawn: Array[bool] = [false]
	m.draw.connect(func() -> void: drawn[0] = true)
	await process_frame
	_check(drawn[0], "machine didn't redraw with a swarm")

	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var sr: Rect2 = m.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	_check(slot == Rect2(0, 0, 320, 360) and slot.encloses(hook), "swarm hook %s outside the machine panel %s" % [hook, slot])
	var box: Dictionary = m.cfg.box
	var inj: Dictionary = m.cfg.injector
	var r: float = m.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - r, float(inj.y) - r, 2.0 * (float(inj.jitter_x) + r), 2.0 * r)
	_check(sr.position.x >= float(box.left) and sr.end.x <= float(box.right) and sr.position.y >= float(box.top),
			"swarm hook %s outside the box walls" % sr)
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
	_check(m.find_children("*", "Control").is_empty(), "the swarm hook added Control nodes to the machine")

	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want: Array = SAVE_KEYS.duplicate()
	want.sort()
	_check(keys == want and not JSON.stringify(saved).containsn("swarm"), "save keys changed: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(a: StringName) -> bool: return not String(a).begins_with("ui_") and InputMap.event_is_action(ev, a))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])
	_check(not InputMap.get_actions().any(func(a: StringName) -> bool: return String(a).containsn("swarm")), "a swarm input action exists")

	print("  swarm: placeholder, refused drops at the cap wait in the funnel at %s and drop back in, one per tick, when there's room; not saved" % sr.position)
	print("overflow swarm tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it), on the data cap or an in-memory test cap.
func _machine(cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if cap > 0:
		_cap(m, cap)
	return m


## Re-set an empty machine's sim with a smaller cap on its own in-memory cfg (data untouched).
func _cap(m: DropMachine, cap: int) -> void:
	m.cfg.sim.max_balls = cap
	m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
