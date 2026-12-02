extends SceneTree
## Headless smoke test for the tower loop window. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_tower.gd

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame

	# The window sits in the top-right 320x108 slot as its own SubViewport, drawn at that size,
	# with the backpack flush under it and the coin label below it (not covered).
	var box: SubViewportContainer = main.get_node("Tower")
	var view: SubViewport = box.get_node("SubViewport")
	var t: TowerLoop = view.get_node("TowerLoop")
	var rect: Rect2 = box.get_global_rect()
	_check(rect == Rect2(320, 0, 320, 108), "tower window at %s, expected the 320x108 slot at (320, 0)" % rect)
	_check(view.size == Vector2i(320, 108), "tower viewport is %s, expected 320x108" % view.size)
	_check(Vector2(view.size) == TowerLoop.SIZE, "TowerLoop.SIZE %s doesn't match its viewport %s" % [TowerLoop.SIZE, view.size])
	var backpack: Rect2 = (main.get_node("Backpack") as Control).get_global_rect()
	var coins: Rect2 = (main.get_node("Coins") as Control).get_global_rect()
	_check(backpack.position.y == rect.end.y, "backpack starts at y %s, tower ends at %s" % [backpack.position.y, rect.end.y])
	_check(coins.position.y >= rect.end.y, "coin label at %s is under the tower (ends at y %s)" % [coins, rect.end.y])

	# It climbs on its own: a few real frames (which also run _draw) move it up.
	for _i: int in 5:
		await process_frame
	_check(t.climbed > 0.0, "tower didn't climb during real frames")

	# Driven directly: the climb advances at climb_speed and the view loops every loop_length px.
	t.set_process(false)
	t.climbed = 0.0
	var speed: float = t.cfg.climb_speed
	var loop: int = t.cfg.loop_length
	_check(speed > 0.0 and loop > 0 and loop % 16 == 0, "tower.json: climb_speed %s, loop_length %s (must be > 0, a multiple of 16)" % [speed, loop])
	var offsets := PackedInt32Array()
	var phases := PackedFloat32Array()
	for _i: int in 60:  # one second at 60 fps
		t.advance(1.0 / 60.0)
		offsets.append(t.loop_offset())
		phases.append(t.step_phase())
	_check(is_equal_approx(t.climbed, speed), "1 s of climbing moved %.2f px, expected %.2f" % [t.climbed, speed])
	_check(offsets[-1] > offsets[0], "view didn't scroll: offsets %s" % offsets)
	var low: int = Array(phases).filter(func(p: float) -> bool: return p < 0.5).size()
	_check(low > 0 and low < phases.size(), "climber never switched hands in 1 s (step phases %s)" % phases)
	var before: int = t.loop_offset()
	t.advance(loop / speed)
	_check(t.loop_offset() == before, "after one loop the view is at %d, expected %d" % [t.loop_offset(), before])
	var ok: bool = true
	for _i: int in 600:
		t.advance(1.0 / 60.0)
		ok = ok and t.loop_offset() >= 0 and t.loop_offset() < loop
	_check(ok, "loop offset left 0..%d" % loop)
	print("  tower: %.0f px/s, loops every %d px (%.1f s), climbed %.0f px" % [speed, loop, loop / speed, t.climbed])
	main.free()

	print("tower tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
