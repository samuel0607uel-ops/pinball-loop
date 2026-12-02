extends SceneTree
## Headless tests for stage select (Stage.reached / select_stage + Main's < STAGE N > control). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_stage_select.gd
## Drives stages with clear_wave(), the same post-boss loop the timer uses in play.

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	# A fresh session: stage 1, and only stage 1 is selectable.
	var s := Stage.new()
	var wave_seconds: float = s.wave_seconds
	var clear_seconds: float = s.clear_seconds
	_check(s.number == 1 and s.reached == 1 and s.wave == 1, "fresh stage: number %d, reached %d, wave %d" % [s.number, s.reached, s.wave])
	_check(s.can_select(1) and not s.can_select(0) and not s.can_select(2), "fresh stage: only stage 1 should be selectable")

	# An unreached stage is refused and nothing moves, even mid-stage.
	s.clear_wave()
	s.clear_wave()
	_check(not s.select_stage(2) and s.number == 1 and s.wave == 3, "select_stage(2) at reached 1: number %d wave %d" % [s.number, s.wave])

	# The post-boss loop reaches stage 2, then 3; earlier stages stay selectable.
	_finish_stage(s)
	_check(s.number == 2 and s.reached == 2 and s.can_select(1) and s.can_select(2) and not s.can_select(3),
			"after stage 1: number %d, reached %d" % [s.number, s.reached])
	_finish_stage(s)
	_check(s.number == 3 and s.reached == 3 and s.can_select(1) and s.can_select(2) and not s.can_select(4),
			"after stage 2: number %d, reached %d" % [s.number, s.reached])

	# Selecting a reached stage starts it at wave 1 with a fresh timer: from mid-wave, and from the stage-clear beat.
	s.clear_wave()
	s.clear_wave()
	s.tick(wave_seconds * 0.9)
	_check(s.select_stage(1) and s.number == 1 and s.wave == 1 and not s.cleared, "select 1 mid-wave: stage %d wave %d" % [s.number, s.wave])
	s.tick(wave_seconds * 0.9)
	_check(s.wave == 1, "select didn't reset the wave timer (at wave %d)" % s.wave)
	for _i: int in s.waves.size():
		s.clear_wave()
	_check(s.cleared and s.select_stage(3) and s.number == 3 and s.wave == 1 and not s.cleared, "select 3 from stage-clear beat: stage %d wave %d cleared %s" % [s.number, s.wave, s.cleared])
	_check(s.wave_seconds == wave_seconds and s.clear_seconds == clear_seconds, "select changed the wave timers' data values")

	# Jumping back never forgets the highest stage reached; clearing an earlier stage doesn't lower it.
	s.select_stage(1)
	_finish_stage(s)
	_check(s.number == 2 and s.reached == 3 and s.can_select(3), "replayed stage 1: number %d, reached %d" % [s.number, s.reached])

	# Main: the compact control on the tower's right wall, under Auto.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var t: TowerLoop = main.get_node("Tower/SubViewport/TowerLoop")
	t.stage.wave_seconds = INF  # keep the timer out of the walk below
	t.stage.clear_seconds = INF
	var climb_speed: float = t.cfg.climb_speed
	var auto: AutoClimb = main.auto_climb
	var auto_on: bool = auto.on
	var auto_rate: float = auto.rate
	var box: Control = main.get_node("StageSelect")
	var label: Label = main.get_node("StageSelect/Label")
	var prev: Button = main.get_node("StageSelect/Prev")
	var next: Button = main.get_node("StageSelect/Next")
	_check(main.stage == t.stage, "Main's stage isn't the tower's Stage")
	_check(label.text == "STAGE 1" and prev.disabled and next.disabled, "fresh Main: %s, prev disabled %s, next disabled %s" % [label.text, prev.disabled, next.disabled])
	for b: Button in [prev, next]:
		_check(b.focus_mode == Control.FOCUS_NONE and b.shortcut == null, "%s button: focus_mode %s, shortcut %s (Space must stay on the lever)" % [b.text, b.focus_mode, b.shortcut])

	# Layout: inside the tower slot's right wall (outside the shaft, inside the frame), drawn over the
	# tower, clear of Auto, the coin strip, the upgrade buttons and the wave readout.
	var r: Rect2 = box.get_global_rect()
	var tower: Control = main.get_node("Tower")
	var slot: Rect2 = tower.get_global_rect()
	var wall := Rect2(slot.position.x + TowerLoop.SHAFT_RIGHT, slot.position.y + TowerLoop.FRAME,
			slot.size.x - TowerLoop.SHAFT_RIGHT - 2 * TowerLoop.FRAME, slot.size.y - 2 * TowerLoop.FRAME)
	_check(wall.encloses(r), "stage select %s isn't on the tower's right wall %s" % [r, wall])
	_check(box.get_index() > tower.get_index(), "stage select is drawn under the tower window")
	_check(not r.intersects((main.get_node("AutoClimb") as Control).get_global_rect()), "stage select covers the Auto button")
	_check(not r.intersects((main.get_node("Coins") as Control).get_global_rect()), "stage select covers the coin label")
	for ub: Button in main.upgrade_buttons.values():
		_check(not r.intersects(ub.get_global_rect()), "stage select covers the %s button" % ub.text)
	_check(not r.intersects(Rect2(slot.position + Vector2(6, 6), Vector2(62, 27))), "stage select covers the wave readout")

	# Reach stage 3 in play; the label follows on the next frame.
	_finish_stage(t.stage)
	_finish_stage(t.stage)
	await process_frame
	_check(label.text == "STAGE 3" and not prev.disabled and next.disabled, "at stage 3: %s, prev disabled %s, next disabled %s" % [label.text, prev.disabled, next.disabled])

	# Space / Down (the lever) never touch it.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = down
			root.push_input(ev)
	await process_frame
	_check(t.stage.number == 3 and label.text == "STAGE 3" and not prev.has_focus() and not next.has_focus(), "Space/Down changed the stage: %s" % label.text)

	# Clicks: < goes back a reached stage at wave 1, > comes forward, never past reached.
	t.stage.clear_wave()
	_click(prev.get_global_rect().get_center())
	_check(t.stage.number == 2 and t.stage.wave == 1 and label.text == "STAGE 2" and not next.disabled, "click <: stage %d wave %d, %s" % [t.stage.number, t.stage.wave, label.text])
	_click(prev.get_global_rect().get_center())
	_click(prev.get_global_rect().get_center())  # disabled at stage 1: no change
	_check(t.stage.number == 1 and prev.disabled and t.stage.reached == 3, "click < x2: stage %d, reached %d" % [t.stage.number, t.stage.reached])
	for _i: int in 3:
		_click(next.get_global_rect().get_center())
	_check(t.stage.number == 3 and next.disabled and label.text == "STAGE 3", "click > x3: stage %d, %s" % [t.stage.number, label.text])
	_check(not main.select_stage(4) and t.stage.number == 3, "Main.select_stage(4) wasn't refused")

	# Auto-climb and the tower's climb tunable are untouched.
	_check(auto.on == auto_on and auto.rate == auto_rate and t.cfg.climb_speed == climb_speed, "stage select changed auto-climb or climb_speed")
	print("  stage select: reached %d this test (persisted by the save); no cap (placeholder unlock rule)" % t.stage.reached)
	main.free()

	print("stage select tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## Clear every wave from wherever the stage is, through the stage-clear beat, into the next stage.
func _finish_stage(s: Stage) -> void:
	var n: int = s.number
	while s.number == n:
		s.clear_wave()


## Left click at `at` (Main's 640x360 coordinates).
func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = at
		ev.global_position = at
		ev.pressed = down
		root.push_input(ev, true)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
