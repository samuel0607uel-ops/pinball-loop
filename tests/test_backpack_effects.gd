extends SceneTree
## Headless tests for the placeholder backpack effects (strength -> climb speed, ball ability). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_backpack_effects.gd
## Reads the placeholder modifiers from data/backpack.json, so they can change freely.

const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
## The playtested drop-machine feel and the tower defaults this slice must not retune.
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
const TOWER := {climb_speed = 24.0, loop_length = 96.0, step_length = 12.0}

var _fails: PackedStringArray = []
var _fx: Dictionary


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var tower_cfg: Dictionary = _json("res://data/tower.json")
	var sim_cfg: Dictionary = _json("res://data/machine.json").sim
	for k: String in TOWER:
		_check(tower_cfg[k] == TOWER[k], "tower.json %s retuned to %s" % [k, tower_cfg[k]])
	_check(sim_cfg.size() == SIM.size(), "machine.json sim keys changed: %s" % [sim_cfg.keys()])
	for k: String in SIM:
		_check(sim_cfg.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, sim_cfg.get(k)])
	_fx = _json("res://data/backpack.json").effects
	var per_item: int = _fx.strength_per_item
	var tag: String = _fx.ball_ability
	_check(per_item > 0 and float(_fx.climb_per_strength) > 0.0 and not tag.is_empty(), "backpack.json effects: %s" % [_fx])
	var base: float = TOWER.climb_speed
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Standalone: empty backpack is strength 0, scale exactly 1, no ability; a tower with no backpack
	# climbs exactly climb_speed.
	var bp: Backpack = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)
	_expect(bp, 0, "empty")
	var t: TowerLoop = (load("res://scenes/tower.tscn") as PackedScene).instantiate()
	root.add_child(t)
	t.set_process(false)
	_check(t.climb_scale == 1.0 and t.speed() == base, "no backpack: speed %s, expected %s" % [t.speed(), base])
	_check(is_equal_approx(_climb_1s(t), base), "no backpack: 1 s climbed %s, expected %s" % [t.climbed, base])

	# Place / remove / fuse: strength follows the items left; scale and ability follow strength.
	var a: Backpack.Item = bp.place("square", Vector2i(0, 0))
	_expect(bp, per_item, "one item")
	var b: Backpack.Item = bp.place("bar", Vector2i(2, 0))  # touches a
	var c: Backpack.Item = bp.place("tee", Vector2i(5, 5))
	_expect(bp, 3 * per_item, "three items")
	t.climb_scale = bp.climb_scale()
	var want: float = base * (1.0 + 3 * per_item * float(_fx.climb_per_strength))
	_check(is_equal_approx(_climb_1s(t), want), "strength 3: 1 s climbed %s, expected %s" % [t.climbed, want])
	bp.remove(c)
	_expect(bp, 2 * per_item, "after remove")
	_check(bp.fuse(a, b) != null, "a and b should fuse")
	_expect(bp, per_item, "after fuse (2 -> 1)")
	bp.remove(bp.items[0])
	_expect(bp, 0, "emptied")
	bp.free()
	t.free()

	# The ability tag never touches the sim: same seed, same drops, same balls with or without it.
	var runs: Array = []
	for ability: String in ["", tag]:
		var m: DropMachine = (load("res://scenes/machine.tscn") as PackedScene).instantiate()
		m.ball_ability = ability
		root.add_child(m)
		await process_frame
		m.set_physics_process(false)
		for i: int in 20:
			m.drop(i / 20.0)
			for _k: int in 10:
				m.tick()
		runs.append([m.sim.positions(), m.sim.velocities(), m.hole_hits, m.ball_color()])
		m.free()
	_check(runs[0][0] == runs[1][0] and runs[0][1] == runs[1][1] and runs[0][2] == runs[1][2], "ball ability changed the sim")
	_check(runs[0][3] == DropMachine.BALL_COLOR and runs[1][3] == DropMachine.ABILITY_COLOR, "ball tint %s / %s" % [runs[0][3], runs[1][3]])

	# Main, fresh: strength 0, the live tower climbs at exactly climb_speed, balls have no ability.
	var main: Control = _launch()
	bp = main.get_node("Backpack")
	t = main.get_node("Tower/SubViewport/TowerLoop")
	var m: DropMachine = main.get_node("Machine/SubViewport/DropMachine")
	await process_frame
	_check(t.climb_scale == 1.0 and t.speed() == base and m.ball_ability == "" and m.ball_color() == DropMachine.BALL_COLOR,
			"fresh Main: scale %s, ability '%s'" % [t.climb_scale, m.ball_ability])
	var auto_before: float = main.auto_climb.progress

	# Placing items feeds the live tower and machine on the next frame.
	bp.place("square", Vector2i(0, 0))
	bp.place("bar", Vector2i(2, 0))
	bp.place("ell", Vector2i(0, 4))
	await process_frame
	_check(t.climb_scale == bp.climb_scale() and t.climb_scale > 1.0 and m.ball_ability == tag
			and m.ball_color() == DropMachine.ABILITY_COLOR, "Main with 3 items: scale %s, ability '%s'" % [t.climb_scale, m.ball_ability])
	_check((main.get_node("Effects") as Label).text.begins_with("STR %d " % bp.strength()), "readout: %s" % (main.get_node("Effects") as Label).text)
	t.set_process(false)
	_check(is_equal_approx(_climb_1s(t), base * bp.climb_scale()), "live 1 s climbed %s" % t.climbed)

	# Auto-climb is untouched by strength: data default and rate, ticks only while on, at its own rate.
	var auto: AutoClimb = main.auto_climb
	var auto_data: Dictionary = _json("res://data/auto_climb.json")
	_check(auto.on == bool(auto_data.start_on) and auto.rate == float(auto_data.rate), "auto-climb: on %s, rate %s" % [auto.on, auto.rate])
	_check(auto.on or auto.progress == auto_before, "auto-climb moved while off: %s" % auto.progress)
	var was_on: bool = auto.on
	auto.on = false
	auto_before = auto.progress
	auto.tick(1.0)
	_check(auto.progress == auto_before, "off at strength %d: progress moved" % bp.strength())
	auto.on = true
	auto.tick(1.0)
	_check(is_equal_approx(auto.progress - auto_before, auto.rate), "on at strength %d: 1 s moved %s, rate %s" % [bp.strength(), auto.progress - auto_before, auto.rate])
	auto.on = was_on

	# Save / relaunch: same keys, no strength saved; effects recomputed from the restored items.
	var fused: Backpack.Item = bp.fuse(bp.items[0], bp.items[1])
	_check(fused != null, "square + bar should fuse")
	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var save_keys: Array = SAVE_KEYS.duplicate()
	save_keys.sort()
	_check(keys == save_keys, "save keys changed: %s" % [keys])
	_check(saved.backpack.size() == 2 and not JSON.stringify(saved).containsn("strength"), "saved %s" % [saved.backpack])
	main = _launch()  # _ready loads and applies effects before any frame
	bp = main.get_node("Backpack")
	t = main.get_node("Tower/SubViewport/TowerLoop")
	m = main.get_node("Machine/SubViewport/DropMachine")
	_expect(bp, 2 * per_item, "relaunch")
	_check(t.climb_scale == bp.climb_scale() and m.ball_ability == tag, "relaunch: scale %s, ability '%s'" % [t.climb_scale, m.ball_ability])
	bp.remove(bp.items[0])
	bp.remove(bp.items[0])
	await process_frame
	_check(t.climb_scale == 1.0 and m.ball_ability == "", "emptied after relaunch: scale %s, ability '%s'" % [t.climb_scale, m.ball_ability])

	# Readout: inside the tower window's frame, over it, clear of Auto, StageSelect, coins, upgrades and the wave readout.
	var label: Label = main.get_node("Effects")
	var r: Rect2 = label.get_global_rect()
	var slot: Rect2 = (main.get_node("Tower") as Control).get_global_rect()
	_check(slot == Rect2(320, 0, 320, 108), "tower window is %s" % slot)
	_check(slot.grow(-TowerLoop.FRAME).encloses(r) and label.get_index() > main.get_node("Tower").get_index(), "readout %s not inside the tower frame" % r)
	_check(label.mouse_filter == Control.MOUSE_FILTER_IGNORE and label.focus_mode == Control.FOCUS_NONE, "readout takes input")
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"wave readout": Rect2(slot.position + Vector2(6, 6), Vector2(62, 27)),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	for name: String in others:
		_check(not r.intersects(others[name]), "readout %s covers %s %s" % [r, name, others[name]])

	# No new input action; Space / Down only pull the lever and don't touch strength.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])
	bp.place("square", Vector2i(0, 0))
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = down
			root.push_input(ev)
	await process_frame
	_check(bp.strength() == per_item and bp.items.size() == 1, "Space/Down changed strength to %d" % bp.strength())
	main.free()
	SaveGame.wipe_for_tests()

	print("  effects: placeholder, strength %d per item; climb x(1 + %s per strength); ball ability '%s' (tint only) at strength > 0"
			% [per_item, _fx.climb_per_strength, tag])
	print("backpack effects tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## Strength, climb scale and ball ability all match `strength` by the data's stand-in rule.
func _expect(bp: Backpack, strength: int, what: String) -> void:
	var scale: float = 1.0 + strength * float(_fx.climb_per_strength)
	var ability: String = "" if strength == 0 else String(_fx.ball_ability)
	_check(bp.strength() == strength and bp.strength() == bp.items.size() * int(_fx.strength_per_item),
			"%s: strength %d, expected %d" % [what, bp.strength(), strength])
	_check(bp.climb_scale() == scale, "%s: climb scale %s, expected %s" % [what, bp.climb_scale(), scale])
	_check(bp.ball_ability() == ability, "%s: ball ability '%s', expected '%s'" % [what, bp.ball_ability(), ability])


## Resets the climb and advances 1 s in 60 frames; returns px climbed.
func _climb_1s(t: TowerLoop) -> float:
	t.climbed = 0.0
	for _i: int in 60:
		t.advance(1.0 / 60.0)
	return t.climbed


## A fresh Main in the tree: _ready has run, so the save (if any) is loaded.
func _launch() -> Control:
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	return main


func _json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
