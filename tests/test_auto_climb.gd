extends SceneTree
## Headless tests for the auto-climb toggle (AutoClimb + Main's Auto button). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_auto_climb.gd
## Reads the default and rate from data/auto_climb.json, so the placeholder numbers can change freely.

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/auto_climb.json"))
	var start_on: bool = data.start_on

	# Controller: starts from the data default at 0; tick moves progress only while on.
	var a := AutoClimb.new()
	_check(a.on == start_on and a.progress == 0.0, "new AutoClimb: on %s (data %s), progress %s" % [a.on, start_on, a.progress])
	_check(a.rate > 0.0, "auto_climb.json rate %s must be > 0" % a.rate)
	a.on = false
	a.tick(10.0)
	_check(a.progress == 0.0, "off: 10 s of tick moved progress to %s" % a.progress)
	a.on = true
	a.tick(1.0)
	a.tick(0.5)
	_check(is_equal_approx(a.progress, a.rate * 1.5), "on: 1.5 s moved progress to %s, expected %s" % [a.progress, a.rate * 1.5])
	a.on = false
	var held: float = a.progress
	a.tick(10.0)
	_check(a.progress == held, "off again: progress moved %s -> %s" % [held, a.progress])

	# Main: a fresh session's toggle starts at the default with progress 0, and the button matches.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	var auto: AutoClimb = main.auto_climb
	_check(auto.on == start_on and auto.progress == 0.0, "Main's AutoClimb: on %s, progress %s" % [auto.on, auto.progress])
	root.add_child(main)
	await process_frame
	var b: Button = main.get_node("AutoClimb")
	_check(b.button_pressed == start_on, "Auto button pressed %s, data default %s" % [b.button_pressed, start_on])
	_check(b.toggle_mode and b.focus_mode == Control.FOCUS_NONE and b.shortcut == null,
			"Auto button: toggle_mode %s, focus_mode %s, shortcut %s (Space must stay on the lever)" % [b.toggle_mode, b.focus_mode, b.shortcut])

	# Layout: inside the tower slot's right wall (outside the shaft, inside the gold frame), drawn
	# over the tower, clear of the coin strip, the upgrade buttons and the wave readout.
	var r: Rect2 = b.get_global_rect()
	var tower: Control = main.get_node("Tower")
	var slot: Rect2 = tower.get_global_rect()
	var wall := Rect2(slot.position.x + TowerLoop.SHAFT_RIGHT, slot.position.y + TowerLoop.FRAME,
			slot.size.x - TowerLoop.SHAFT_RIGHT - 2 * TowerLoop.FRAME, slot.size.y - 2 * TowerLoop.FRAME)
	_check(wall.encloses(r), "Auto button %s isn't on the tower's right wall %s" % [r, wall])
	_check(b.get_index() > tower.get_index(), "Auto button is drawn under the tower window")
	_check(not r.intersects((main.get_node("Coins") as Control).get_global_rect()), "Auto button covers the coin label")
	for ub: Button in main.upgrade_buttons.values():
		_check(not r.intersects(ub.get_global_rect()), "Auto button covers the %s button" % ub.text)

	# Space / Down (the lever) never touch it.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = down
			root.push_input(ev)
	await process_frame
	_check(auto.on == start_on and b.button_pressed == start_on and not b.has_focus(),
			"Space/Down changed the toggle: on %s, pressed %s, focus %s" % [auto.on, b.button_pressed, b.has_focus()])

	# A mouse click toggles it, and a second click toggles it back.
	_click(r.get_center())
	_check(auto.on == not start_on and b.button_pressed == auto.on, "click 1: on %s, pressed %s" % [auto.on, b.button_pressed])
	_click(r.get_center())
	_check(auto.on == start_on and b.button_pressed == auto.on, "click 2: on %s, pressed %s" % [auto.on, b.button_pressed])

	# In play: frames advance progress only while on. The tower's background climb and the wave
	# timer run either way (timers zeroed on this instance so every frame clears one wave).
	var t: TowerLoop = main.get_node("Tower/SubViewport/TowerLoop")
	t.stage.wave_seconds = 0.0
	t.stage.clear_seconds = 0.0
	for on: bool in [false, true, false]:
		b.button_pressed = on
		var progress: float = auto.progress
		var climbed: float = t.climbed
		var step: int = _stage_step(t.stage)
		for _i: int in 3:
			await process_frame
		_check(auto.on == on and (auto.progress > progress if on else auto.progress == progress),
				"auto %s: progress %s -> %s over 3 frames" % [on, progress, auto.progress])
		_check(t.climbed > climbed, "auto %s: tower stopped climbing" % on)
		_check(_stage_step(t.stage) != step, "auto %s: wave timer stopped" % on)
	print("  auto climb: starts %s, %s progress/s while on (placeholder), %.3f after this test's frames"
			% ["on" if start_on else "off", auto.rate, auto.progress])
	main.free()

	print("auto-climb tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## Left click at `at` (Main's 640x360 coordinates).
func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = at
		ev.global_position = at
		ev.pressed = down
		root.push_input(ev, true)


func _stage_step(s: Stage) -> int:
	return s.number * 100 + s.wave * 2 + int(s.cleared)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
