extends SceneTree
## Headless tests for the persistent save (SaveGame + Main.save_game / load_game). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_persistent_save.gd
## A "launch" is a fresh Main added to the tree: its _ready auto-loads the save, like opening the game.
## Checks run before any frame, so the wave timer and auto-climb tick can't move what was restored.
## Uses the test-only wipe, so it never touches the player's save file.

var _fails: PackedStringArray = []


func _initialize() -> void:
	var player_save: String = _file(SaveGame.PATH)
	SaveGame.wipe_for_tests()
	_check(SaveGame.PATH.begins_with("user://") and SaveGame.path != SaveGame.PATH and SaveGame.read().is_empty(),
			"wipe: path %s, read %s" % [SaveGame.path, SaveGame.read()])
	var defaults := AutoClimb.new()
	# The root joins the tree after _initialize yields. process_frame fires before any node's
	# _process, and nothing below awaits again, so no frame ever ticks the wave timer or auto-climb.
	await process_frame

	# First launch, no save: a fresh session.
	var main: Control = _launch()
	_check_fresh(main, defaults, "first launch")

	# Play: coins, buy an upgrade, place two items (one rotated), reach stage 3, go back to stage 2
	# and into wave 3 partway through its timer, turn auto-climb on and let it run.
	var s: Stage = main.stage
	var bp: Backpack = main.get_node("Backpack")
	var id: String = main.session.upgrades.defs.keys()[0]
	main.session.coins = main.session.upgrades.cost(id) + 7
	main.buy(id)
	_check(main.session.upgrades.level(id) == 1 and main.session.coins == 7, "buy %s: level %d, coins %d" % [id, main.session.upgrades.level(id), main.session.coins])
	bp.place("bar", Vector2i(0, 0))
	bp.place("ell", Vector2i(2, 3), Backpack.rotated(bp.shape_cells("ell")))
	_check(bp.items.size() == 2, "placed %d items, expected 2" % bp.items.size())
	_finish_stage(s)
	_finish_stage(s)
	_check(main.select_stage(2), "select_stage(2) at reached %d" % s.reached)
	s.clear_wave()
	s.clear_wave()
	s.tick(s.wave_seconds * 0.9)
	var auto: Button = main.get_node("AutoClimb")
	auto.button_pressed = true
	main.auto_climb.tick(1.25)
	var progress: float = main.auto_climb.progress
	_check(main.auto_climb.on and progress > 0.0, "auto-climb: on %s, progress %s" % [main.auto_climb.on, progress])
	var want_items: Array = _items(bp)
	var want_ui: Array = _ui(main)
	main.save_game()
	main.free()  # leaving the tree saves too (a normal close)

	# Relaunch (a moment later): everything comes back, with no AFK progress for the closed time.
	OS.delay_msec(50)
	main = _launch()
	s = main.stage
	bp = main.get_node("Backpack")
	auto = main.get_node("AutoClimb")
	_check(s.number == 2 and s.reached == 3 and s.wave == 3 and not s.cleared,
			"relaunch stage: number %d, reached %d, wave %d, cleared %s" % [s.number, s.reached, s.wave, s.cleared])
	_check(main.session.coins == 7 and main.session.upgrades.levels == {id: 1},
			"relaunch session: coins %d, levels %s" % [main.session.coins, main.session.upgrades.levels])
	_check(_items(bp) == want_items, "relaunch backpack: %s, expected %s" % [_items(bp), want_items])
	_check(main.auto_climb.on and main.auto_climb.progress == progress and main.auto_climb.rate == defaults.rate,
			"relaunch auto-climb: on %s, progress %s (saved %s), rate %s" % [main.auto_climb.on, main.auto_climb.progress, progress, main.auto_climb.rate])
	_check(_ui(main) == want_ui, "relaunch UI: %s, expected %s" % [_ui(main), want_ui])
	_check(want_ui.slice(0, 4) == ["STAGE 2", false, false, true], "UI before save: %s" % [want_ui])

	# The wave stand-in resumes at the start of the wave: a reload drops a partial timer.
	s.tick(s.wave_seconds * 0.9)
	_check(main.load_game() and s.wave == 3, "load_game: wave %d" % s.wave)
	s.tick(s.wave_seconds * 0.9)
	_check(s.wave == 3, "load kept a partial wave timer (now wave %d)" % s.wave)
	s.tick(s.wave_seconds * 0.2)
	_check(s.wave == 4, "after a full wave_seconds the wave didn't clear (wave %d)" % s.wave)

	# Stage select uses the persisted reached: jump to a reached stage at wave 1, refuse an
	# unreached one, never lower reached by jumping back.
	_check(main.select_stage(3) and s.number == 3 and s.wave == 1, "select 3 after load: stage %d wave %d" % [s.number, s.wave])
	_check(not main.select_stage(4) and s.number == 3, "select 4 after load wasn't refused")
	_check(main.select_stage(1) and s.number == 1 and s.reached == 3 and (main.get_node("StageSelect/Label") as Label).text == "STAGE 1",
			"select 1 after load: stage %d, reached %d" % [s.number, s.reached])

	# The stage-clear beat is saved too, and resumes at its start.
	main.select_stage(3)
	for _i: int in s.waves.size():
		s.clear_wave()
	main.save_game()
	main.free()
	main = _launch()
	s = main.stage
	_check(s.cleared and s.number == 3 and s.wave == s.waves.size(), "relaunch in stage clear: cleared %s, stage %d, wave %d" % [s.cleared, s.number, s.wave])
	s.tick(s.clear_seconds * 0.9)
	_check(s.cleared, "stage-clear beat kept a partial timer")
	s.clear_wave()
	_check(s.number == 4 and s.reached == 4 and s.wave == 1, "after stage clear: stage %d, reached %d" % [s.number, s.reached])
	main.free()

	# Bad values in the save (hand-edited, or data changed since) are clamped or skipped, not fatal.
	SaveGame.write({stage = 9, reached = 2, wave = 99, coins = -5, upgrades = {id: 99, "gone": 1},
			backpack = [{shape = "gone", cells = [[0, 0]], at = [0, 0]}, {shape = "bar", cells = [[0, 0]], at = [20, 0]}]})
	main = _launch()
	s = main.stage
	var max_level: int = main.session.upgrades.defs[id].max_level
	_check(s.number == 2 and s.reached == 2 and s.wave == s.waves.size() and main.session.coins == 0
			and main.session.upgrades.levels == {id: max_level} and (main.get_node("Backpack") as Backpack).items.is_empty(),
			"bad save: stage %d/%d wave %d, coins %d, levels %s" % [s.number, s.reached, s.wave, main.session.coins, main.session.upgrades.levels])
	main.free()

	# The test-only wipe puts the next launch back to a fresh session.
	SaveGame.wipe_for_tests()
	main = _launch()
	_check_fresh(main, defaults, "launch after wipe")
	main.free()
	SaveGame.wipe_for_tests()

	_check(_file(SaveGame.PATH) == player_save, "the tests touched the player's save %s" % SaveGame.PATH)
	print("  save: %s (tests use %s); persists stage/reached/wave stand-in, coins, upgrades, backpack, auto-climb on/progress" % [SaveGame.PATH, SaveGame.path])
	print("persistent save tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh Main in the tree: _ready has run, so the save (if any) is loaded.
func _launch() -> Control:
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	return main


func _check_fresh(main: Control, defaults: AutoClimb, when: String) -> void:
	var s: Stage = main.stage
	var bp: Backpack = main.get_node("Backpack")
	_check(s.number == 1 and s.reached == 1 and s.wave == 1 and not s.cleared, "%s stage: number %d, reached %d, wave %d" % [when, s.number, s.reached, s.wave])
	_check(main.session.coins == 0 and main.session.upgrades.levels.is_empty() and bp.items.is_empty(),
			"%s: coins %d, levels %s, %d items" % [when, main.session.coins, main.session.upgrades.levels, bp.items.size()])
	_check(main.auto_climb.on == defaults.on and main.auto_climb.progress == 0.0 and (main.get_node("AutoClimb") as Button).button_pressed == defaults.on,
			"%s auto-climb: on %s (data %s), progress %s" % [when, main.auto_climb.on, defaults.on, main.auto_climb.progress])
	_check(_ui(main).slice(0, 3) == ["STAGE 1", true, true], "%s stage select: %s" % [when, _ui(main)])


## Placed items as plain data, in placement order.
func _items(bp: Backpack) -> Array:
	var out: Array = []
	for it: Backpack.Item in bp.items:
		out.append([it.shape, it.cells, it.at])
	return out


## What the player sees: stage select, Auto, coin label, upgrade buttons.
func _ui(main: Control) -> Array:
	var out: Array = [(main.get_node("StageSelect/Label") as Label).text, (main.get_node("StageSelect/Prev") as Button).disabled,
			(main.get_node("StageSelect/Next") as Button).disabled, (main.get_node("AutoClimb") as Button).button_pressed,
			(main.get_node("Coins") as Label).text]
	for b: Button in main.upgrade_buttons.values():
		out.append_array([b.text, b.disabled])
	return out


## Clear every wave from wherever the stage is, through the stage-clear beat, into the next stage.
func _finish_stage(s: Stage) -> void:
	var n: int = s.number
	while s.number == n:
		s.clear_wave()


func _file(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
