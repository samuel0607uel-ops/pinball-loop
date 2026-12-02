extends SceneTree
## Headless smoke test for the tower loop window. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_tower.gd

var _fails: PackedStringArray = []


func _initialize() -> void:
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

	# It runs on its own: a few real frames (which also run _draw) tick the cycle. It starts on a
	# level, so the shaft hasn't scrolled yet.
	for _i: int in 5:
		await process_frame
	_check(t.phase == TowerLoop.Phase.DWELL and t.phase_time > 0.0 and t.climbed == 0.0,
			"real frames: phase %s, %.3f s in, climbed %.1f px; expected a running dwell, no scroll" % [t.phase, t.phase_time, t.climbed])
	main.free()

	# Driven directly at 60 steps/s through three full cycles, recording each (phase, level) run.
	t = _fresh_tower()
	var dwell: float = t.cfg.dwell_time
	var climb: float = t.cfg.climb_time
	var speed: float = t.cfg.climb_speed
	var loop: int = t.cfg.loop_length
	_check(dwell > 0.0 and climb > 0.0 and speed > 0.0 and loop > 0 and loop % 16 == 0,
			"tower.json: dwell %s s, climb %s s, climb_speed %s, loop_length %s (all > 0, loop a multiple of 16)" % [dwell, climb, speed, loop])
	var runs: Array[Dictionary] = []
	var inside: bool = true
	_sample(t, runs)
	for _i: int in ceili(3.0 * (dwell + climb) * 60.0) + 1:
		t.advance(1.0 / 60.0)
		_sample(t, runs)
		var sprite := Rect2(t.hero_pos() + TowerLoop.HERO_EXTENT.position, TowerLoop.HERO_EXTENT.size)
		inside = inside and t.hero_bounds().encloses(sprite)
	_check(inside, "hero sprite left the shaft/frame %s" % t.hero_bounds())
	_check(runs.size() >= 6, "expected 3 dwell+climb cycles, got runs %s" % [runs.map(func(r: Dictionary) -> Vector2i: return r.key)])

	for i: int in runs.size():
		var r: Dictionary = runs[i]
		var want := Vector2i(TowerLoop.Phase.DWELL if i % 2 == 0 else TowerLoop.Phase.CLIMB, i / 2)
		_check(r.key == want, "run %d is (phase, level) %s, expected %s" % [i, r.key, want])
		var d: Vector2 = r.end - r.start
		if r.key.x == TowerLoop.Phase.DWELL:
			if i == runs.size() - 1:
				continue  # the last dwell has only just started
			# On a level: shaft frozen, hero crosses diagonally, reversing direction each level.
			_check(not r.scrolled, "level %d: the shaft scrolled during dwell" % r.key.y)
			_check(absf(d.x) >= 20.0 and absf(d.y) >= 10.0, "level %d: dwell moved the hero %s, expected a diagonal" % [r.key.y, d])
			if i >= 2:
				var prev: Vector2 = runs[i - 2].end - runs[i - 2].start
				_check(signf(d.x) == -signf(prev.x) and signf(d.y) == -signf(prev.y), "level %d crossed %s, same way as the level before (%s)" % [r.key.y, d, prev])
				_check(r.start.distance_to(runs[i - 1].end) <= 1.0, "level %d: hero jumped from %s to %s" % [r.key.y, runs[i - 1].end, r.start])
		else:
			# Transition: hero stays put, climbs hand over hand, and the shaft scrolls.
			_check(not r.hero_moved and r.start.distance_to(runs[i - 1].end) <= 1.0, "climb %d: the hero moved in the window" % r.key.y)
			_check(r.scrolled and r.end_climbed > r.climbed, "climb %d: the shaft didn't scroll" % r.key.y)
			_check(r.low > 0 and r.high > 0, "climb %d: the climber never switched hands" % r.key.y)
	t.free()

	# One big step lands exactly where the cycle says: mid-dwell on level 3, 3 climbs' worth up.
	t = _fresh_tower()
	t.advance(3.0 * (dwell + climb) + dwell * 0.5)
	_check(t.phase == TowerLoop.Phase.DWELL and t.level == 3 and is_equal_approx(t.phase_time, dwell * 0.5)
			and is_equal_approx(t.climbed, 3.0 * climb * speed),
			"big step: phase %s, level %d, %.3f s in, climbed %.2f px; expected dwell, 3, %.3f, %.2f" % [t.phase, t.level, t.phase_time, t.climbed, dwell * 0.5, 3.0 * climb * speed])
	print("  tower: dwell %.1f s crossing %s <-> %s, climb %.1f s at %.0f px/s (%.0f px/level)" % [
			dwell, runs[0].start, runs[0].end, climb, speed, climb * speed])
	t.free()

	print("tower tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A standalone tower in the tree (so _ready loads its data) that only moves when the test says.
func _fresh_tower() -> TowerLoop:
	var t: TowerLoop = (load("res://scenes/tower.tscn") as PackedScene).instantiate()
	root.add_child(t)
	t.set_process(false)
	return t


## Fold t's current state into the run for its (phase, level), starting a new run on a change.
func _sample(t: TowerLoop, runs: Array[Dictionary]) -> void:
	var key := Vector2i(t.phase, t.level)
	if runs.is_empty() or runs[-1].key != key:
		runs.append({key = key, start = t.hero_pos(), off = t.loop_offset(), climbed = t.climbed,
				hero_moved = false, scrolled = false, low = 0, high = 0})
	var r: Dictionary = runs[-1]
	r.end = t.hero_pos()
	r.end_climbed = t.climbed
	r.hero_moved = r.hero_moved or t.hero_pos() != r.start
	r.scrolled = r.scrolled or t.loop_offset() != r.off or t.climbed != r.climbed
	if t.step_phase() < 0.5:
		r.low += 1
	else:
		r.high += 1


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
