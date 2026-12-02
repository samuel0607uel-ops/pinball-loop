extends SceneTree
## Headless tests for the backpack grid. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_backpack.gd

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	# In Main: the backpack fills the slot under the tower down to the bottom, its grid and tray fit
	# inside its frame, and the coin label (drawn over it) sits above the grid, not covered.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var bp: Backpack = main.get_node("Backpack")
	var panel: Rect2 = bp.get_global_rect()
	var tower: Rect2 = (main.get_node("Tower") as Control).get_global_rect()
	var coins: Control = main.get_node("Coins")
	var inner := Rect2(Vector2.ZERO, bp.size).grow(-Backpack.FRAME)
	_check(panel == Rect2(320, tower.end.y, 320, 360 - tower.end.y), "backpack at %s, expected flush under the tower to y 360" % panel)
	_check(bp.cell > 0 and bp.grid_size.x > 0 and bp.grid_size.y > 0, "backpack.json: grid %s, cell %d" % [bp.grid_size, bp.cell])
	_check(inner.encloses(bp.grid_rect()) and inner.encloses(bp.tray_rect()),
			"grid %s / tray %s spill out of the %s panel" % [bp.grid_rect(), bp.tray_rect(), bp.size])
	_check(coins.get_index() > bp.get_index() and coins.get_global_rect().end.y <= panel.position.y + bp.grid_rect().position.y,
			"coin label %s is covered by the grid (starts at y %s)" % [coins.get_global_rect(), panel.position.y + bp.grid_rect().position.y])
	main.free()

	bp = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)
	var w: int = bp.grid_size.x
	var h: int = bp.grid_size.y

	# Place: a known shape fits; overlapping or out-of-bounds placements are rejected and leave nothing.
	var sq: Backpack.Item = bp.place("square", Vector2i(0, 0))
	_check(sq != null and bp.item_at(Vector2i(1, 1)) == sq, "square didn't place at (0, 0)")
	_check(bp.place("bar", Vector2i(1, 1)) == null, "bar overlapping the square was accepted")
	_check(bp.place("bar", Vector2i(w - 2, 0)) == null, "bar past the right edge was accepted")
	_check(bp.place("square", Vector2i(0, h - 1)) == null, "square past the bottom was accepted")
	_check(bp.place("tee", Vector2i(-1, 3)) == null, "tee past the left edge was accepted")
	_check(bp.items.size() == 1, "rejected placements left %d items" % bp.items.size())
	var bar: Backpack.Item = bp.place("bar", Vector2i(2, 0))
	_check(bar != null, "bar touching the square (no overlap) was rejected")

	# Move: to a free cell (old cells freed), onto itself shifted by one; never onto another item or out.
	_check(bp.move(sq, Vector2i(3, 4)) and sq.at == Vector2i(3, 4) and bp.item_at(Vector2i(0, 0)) == null
			and bp.item_at(Vector2i(4, 5)) == sq, "square didn't move to (3, 4)")
	_check(bp.move(sq, Vector2i(4, 4)), "square couldn't shift one cell into its own space")
	_check(not bp.move(sq, Vector2i(2, 0)) and sq.at == Vector2i(4, 4), "square moved onto the bar")
	_check(not bp.move(sq, Vector2i(w - 1, 0)) and sq.at == Vector2i(4, 4), "square moved past the right edge")

	# Rotation: a bar only fits the last column standing up; four turns are the identity.
	var tall: Array[Vector2i] = Backpack.rotated(bp.shape_cells("bar"))
	_check(tall == [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)], "rotated bar is %s" % [tall])
	_check(bp.place("bar", Vector2i(w - 1, h - 3)) == null and bp.place("bar", Vector2i(w - 1, h - 3), tall) != null,
			"bar in the last column: flat must fail, upright must fit")
	var ell: Array[Vector2i] = bp.shape_cells("ell")
	var spun: Array[Vector2i] = ell
	for _i: int in 4:
		spun = Backpack.rotated(spun)
	spun.sort()
	ell.sort()
	_check(spun == ell, "ell after four turns is %s, expected %s" % [spun, ell])

	# The mouse path: drag the tray's first shape onto an empty cell, then back to the tray to throw it away.
	var n: int = bp.items.size()
	var first: String = bp.cfg.shapes.keys()[0]
	var grab := Vector2(bp.shape_cells(first)[0]) + Vector2(0.5, 0.5)
	_mouse(bp, bp._tray_shape_origin(0) + grab * bp.cell, true)
	_mouse(bp, Backpack.ORIGIN + (Vector2(0, h - 1) + grab) * bp.cell, false)
	var dropped: Backpack.Item = bp.item_at(Vector2i(0, h - 1) + bp.shape_cells(first)[0])
	_check(bp.items.size() == n + 1 and dropped != null and dropped.shape == first, "dragging %s from the tray didn't place it" % first)
	_mouse(bp, Backpack.ORIGIN + (Vector2(0, h - 1) + grab) * bp.cell, true)
	_mouse(bp, bp.tray_rect().get_center(), false)
	_check(bp.items.size() == n and not dropped in bp.items, "dragging an item onto the tray didn't remove it")
	bp.free()

	print("backpack tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


func _mouse(bp: Backpack, at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = at
	ev.pressed = pressed
	bp._gui_input(ev)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
