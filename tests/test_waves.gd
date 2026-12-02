extends SceneTree
## Headless tests for the five-wave stage structure in the tower window. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_waves.gd
## Drives waves with clear_wave(); the placeholder timer gets one check of its own.

const ORDER: PackedStringArray = ["common", "common", "elite", "common", "boss"]  # locked by the design

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	# The data holds exactly the locked order, and every wave type has a readout label.
	var s := Stage.new()
	_check(s.waves == ORDER, "stage.json waves are %s, expected %s" % [s.waves, ORDER])
	for type: String in ORDER:
		_check(s.types.has(type) and str(s.types[type].get("label", "")) != "", "stage.json has no label for %s" % type)
	_check(s.wave == 1 and s.wave_type() == "common" and not s.cleared, "new stage at wave %d (%s), cleared %s" % [s.wave, s.wave_type(), s.cleared])

	# Two full stages: each clear moves exactly one wave on, in order; after the boss comes the
	# stage-clear beat, then wave 1 of the next stage.
	for n: int in [1, 2]:
		for i: int in ORDER.size():
			_check(s.number == n and not s.cleared and s.wave == i + 1 and s.wave_type() == ORDER[i],
					"stage %d step %d: at stage %d wave %d (%s), cleared %s" % [n, i + 1, s.number, s.wave, s.wave_type(), s.cleared])
			s.clear_wave()
		_check(s.cleared and s.number == n, "after stage %d's boss: cleared %s, stage %d" % [n, s.cleared, s.number])
		s.clear_wave()
	_check(s.number == 3 and s.wave == 1 and s.wave_type() == "common", "after two stages: stage %d wave %d" % [s.number, s.wave])

	# The placeholder timer clears one wave per wave_seconds, and leaves the stage-clear beat after clear_seconds.
	var timed := Stage.new()
	_check(timed.wave_seconds > 0.0 and timed.clear_seconds > 0.0, "stage.json timers %s / %s must be > 0" % [timed.wave_seconds, timed.clear_seconds])
	timed.tick(timed.wave_seconds * 0.9)
	_check(timed.wave == 1, "timer cleared wave 1 early")
	timed.tick(timed.wave_seconds * 0.2)
	_check(timed.wave == 2, "timer didn't clear wave 1 after wave_seconds (at wave %d)" % timed.wave)
	for _i: int in 4:
		timed.tick(timed.wave_seconds)
	_check(timed.cleared, "timer didn't reach the stage-clear beat after the boss")
	timed.tick(timed.clear_seconds)
	_check(not timed.cleared and timed.wave == 1 and timed.number == 2, "timer didn't loop back to wave 1 after clear_seconds")

	# In the game the tower window owns a stage, starts on wave 1, and draws every wave and the
	# stage-clear beat without errors (all inside its 320x108 viewport).
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	var t: TowerLoop = main.get_node("Tower/SubViewport/TowerLoop")
	_check(t.stage != null and t.stage.wave == 1 and t.stage.wave_type() == "common", "tower window doesn't start on wave 1 (common)")
	t.stage.wave_seconds = INF  # keep the timer out of the frame-by-frame walk below
	t.stage.clear_seconds = INF
	var seen := PackedStringArray()
	for _i: int in ORDER.size() + 1:
		await process_frame
		seen.append("clear" if t.stage.cleared else t.stage.wave_type())
		t.stage.clear_wave()
	_check(seen == ORDER + PackedStringArray(["clear"]), "tower window showed %s" % seen)
	_check(t.stage.wave == 1 and t.stage.number == 2, "tower window didn't loop to wave 1 of stage 2")
	print("  waves: %s, then stage clear (%.1f s) and loop; %.1f s per wave (placeholder timer)"
			% [" > ".join(ORDER), s.clear_seconds, s.wave_seconds])
	main.free()

	print("wave tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
