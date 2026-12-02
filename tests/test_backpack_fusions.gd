extends SceneTree
## Headless tests for the placeholder backpack item fusions. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_backpack_fusions.gd

const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	await process_frame  # the root joins the tree here, so added nodes get _ready
	var bp: Backpack = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)

	# Separated, diagonal-only, and self: refused, and the grid and synergies stay as they were.
	var a: Backpack.Item = bp.place("square", Vector2i(0, 0))  # cells (0..1, 0..1)
	var b: Backpack.Item = bp.place("square", Vector2i(4, 0))
	for at: Vector2i in [Vector2i(4, 0), Vector2i(2, 2)]:  # a two-column gap, then corner to corner
		bp.move(b, at)
		var before: Array = _snap(bp)
		_check(not bp.can_fuse(a, b) and bp.fuse(a, b) == null and _snap(bp) == before
				and bp.items == [a, b] and bp.synergies().is_empty(), "squares at %s fused: %s" % [at, _snap(bp)])
	_check(not bp.can_fuse(a, a) and bp.fuse(a, a) == null and bp.items == [a, b], "an item fused with itself")

	# Edge-sharing a-b fuse. d touches only a, c only b (b and d meet at a corner).
	bp.move(b, Vector2i(2, 0))
	var c: Backpack.Item = bp.place("bar", Vector2i(4, 0))
	var d: Backpack.Item = bp.place("square", Vector2i(0, 2))
	_check(bp.synergies() == [[a, b], [a, d], [b, c]], "before fusing: %s" % [bp.synergies()])
	_check(bp.can_fuse(a, b) and bp.can_fuse(b, a) and not bp.can_fuse(b, d) and not bp.can_fuse(a, c), "can_fuse pairs")
	var r: Backpack.Item = bp.fuse(a, b)
	_check(r != null and r.shape == "square" and r.at == Vector2i(0, 0) and r.cells == a.cells,
			"result %s, items %s" % [r, _snap(bp)])
	_check(bp.items == [c, d, r] and bp.item_at(Vector2i(2, 0)) == null, "after fusing, items %s" % [_snap(bp)])
	_check(r != null and bp.can_place(r.cells, r.at, r) and bp.cfg.shapes.has(r.shape), "result isn't a placeable shape")
	# The a-b synergy is gone, d now synergizes with the result, c lost its only neighbour.
	_check(bp.synergies() == [[d, r]] and bp.in_synergy(r) and not bp.in_synergy(c), "after fusing: %s" % [bp.synergies()])

	# Refused afterwards: separated items, and ingredients that are no longer on the grid.
	var before: Array = _snap(bp)
	var pairs: Array[Array] = bp.synergies()
	for pair: Array in [[c, d], [a, d], [d, b]]:
		_check(bp.fuse(pair[0], pair[1]) == null and _snap(bp) == before and bp.synergies() == pairs, "refused fuse changed things")

	# The placeholder gesture: right-drag from one item onto a touching one; anywhere else does nothing.
	_right_drag(bp, Vector2i(4, 0), Vector2i(1, 3))  # c onto d: not touching
	_check(_snap(bp) == before, "right-drag between separated items changed %s" % [_snap(bp)])
	_right_drag(bp, Vector2i(0, 3), Vector2i(1, 1))  # d onto r
	_check(bp.items.size() == 2 and bp.items[0] == c and bp.items[1].shape == "square" and bp.items[1].at == Vector2i(0, 2)
			and bp.synergies().is_empty(), "right-drag d onto r: %s" % [_snap(bp)])
	bp.free()

	# Main: a fused layout survives a save / relaunch, synergies recomputed from the restored result.
	var main: Control = _launch()
	await process_frame
	bp = main.get_node("Backpack")
	var bar: Backpack.Item = bp.place("bar", Vector2i(0, 0))
	var tee: Backpack.Item = bp.place("tee", Vector2i(0, 1))
	var sq: Backpack.Item = bp.place("square", Vector2i(3, 0))  # touches both
	_check(bp.synergies().size() == 3, "bar / tee / square: %s" % [bp.synergies()])
	r = bp.fuse(bar, tee)
	_check(r != null and bp.synergies() == [[sq, r]], "fused bar+tee: %s" % [bp.synergies()])
	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want: Array = SAVE_KEYS.duplicate()
	want.sort()
	_check(keys == want, "save keys changed: %s" % [keys])
	_check(saved.backpack.size() == 2, "saved backpack %s" % [saved.backpack])

	main = _launch()
	bp = main.get_node("Backpack")
	pairs = bp.synergies()
	_check(_snap(bp) == [["square", Vector2i(3, 0), sq.cells], ["bar", Vector2i(0, 0), bar.cells]],
			"relaunch items %s" % [_snap(bp)])
	_check(pairs.size() == 1 and pairs[0] == [bp.items[0], bp.items[1]] and bp.item_at(Vector2i(1, 2)) == null,
			"relaunch synergies %s" % [pairs])

	# The hook (hint + gesture) lives in the tray / grid: it stays inside the backpack panel and clears
	# Auto, StageSelect, coins, upgrades and the wave readout.
	var panel: Rect2 = bp.get_global_rect()
	var slot: Rect2 = (main.get_node("Tower") as Control).get_global_rect()
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"wave readout": Rect2(slot.position + Vector2(6, 6), Vector2(62, 27)),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	for local: Rect2 in [bp.grid_rect(), bp.tray_rect()]:
		var hook := Rect2(panel.position + local.position, local.size)
		_check(panel.encloses(hook), "fuse hook %s spills out of the backpack" % hook)
		for name: String in others:
			_check(not hook.intersects(others[name]), "fuse hook %s covers %s %s" % [hook, name, others[name]])

	# No new input action, and Space / Down (the lever) don't fuse anything.
	for action: StringName in InputMap.get_actions():
		_check(not String(action).containsn("fus"), "input action %s" % action)
	before = _snap(bp)
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = down
			root.push_input(ev)
	await process_frame
	_check(_snap(bp) == before and bp.items.size() == 2, "Space/Down changed the backpack: %s" % [_snap(bp)])
	main.free()
	SaveGame.wipe_for_tests()

	print("  fusions: placeholder, any two items sharing an edge; result keeps the first's shape and spot; only the result is saved")
	print("backpack fusion tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## [shape, at, cells] per item, in order: compares placements across fuses and relaunches.
func _snap(bp: Backpack) -> Array:
	return bp.items.map(func(it: Backpack.Item) -> Array: return [it.shape, it.at, it.cells])


## Right mouse button down on grid cell `from`, up on `to`, through the backpack's own input path.
func _right_drag(bp: Backpack, from: Vector2i, to: Vector2i) -> void:
	for p: Array in [[from, true], [to, false]]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = p[1]
		ev.position = Backpack.ORIGIN + (Vector2(p[0]) + Vector2(0.5, 0.5)) * bp.cell
		bp._gui_input(ev)


## A fresh Main in the tree: _ready has run, so the save (if any) is loaded.
func _launch() -> Control:
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	return main


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
