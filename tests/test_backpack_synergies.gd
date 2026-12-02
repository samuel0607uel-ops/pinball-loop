extends SceneTree
## Headless tests for the placeholder backpack adjacency synergies. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_backpack_synergies.gd

const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	await process_frame  # the root joins the tree here, so added nodes get _ready
	var bp: Backpack = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)

	# Empty, then separated and diagonal-only placements: nothing active.
	_check(bp.synergies().is_empty(), "empty grid has synergies %s" % [bp.synergies()])
	var a: Backpack.Item = bp.place("square", Vector2i(0, 0))  # cells (0..1, 0..1)
	var b: Backpack.Item = bp.place("square", Vector2i(4, 0))  # a two-column gap
	_check(bp.synergies().is_empty() and not bp.in_synergy(a) and not bp.in_synergy(b), "separated squares synergize")
	_check(bp.move(b, Vector2i(2, 2)) and bp.synergies().is_empty() and not bp.in_synergy(a),
			"squares touching only at a corner synergize")

	# Sharing an edge: one synergy with both items; moving apart clears it, moving back makes it again.
	_check(bp.move(b, Vector2i(2, 1)) and bp.synergies() == [[a, b]] and bp.in_synergy(a) and bp.in_synergy(b),
			"edge-sharing squares: %s" % [bp.synergies()])
	_check(bp.move(b, Vector2i(5, 5)) and bp.synergies().is_empty(), "moving apart left %s" % [bp.synergies()])
	_check(bp.move(b, Vector2i(0, 2)) and bp.synergies() == [[a, b]], "square under the other: %s" % [bp.synergies()])

	# One per touching pair: a chain a-b-c is two synergies; a and c don't touch.
	var c: Backpack.Item = bp.place("bar", Vector2i(0, 4))
	_check(bp.synergies() == [[a, b], [b, c]] and bp.in_synergy(c), "chain a-b-c: %s" % [bp.synergies()])
	bp.remove(b)
	_check(bp.synergies().is_empty() and not bp.in_synergy(a) and not bp.in_synergy(c), "removing the middle left %s" % [bp.synergies()])
	bp.free()

	# Main: a synergistic layout survives a save / relaunch, recomputed from the restored items.
	var main: Control = _launch()
	await process_frame
	bp = main.get_node("Backpack")
	bp.place("bar", Vector2i(0, 0))
	bp.place("tee", Vector2i(0, 1))
	_check(bp.synergies().size() == 1, "bar over tee: %s" % [bp.synergies()])
	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want: Array = SAVE_KEYS.duplicate()
	want.sort()
	_check(keys == want, "save keys changed: %s" % [keys])

	main = _launch()
	bp = main.get_node("Backpack")
	var pairs: Array[Array] = bp.synergies()
	_check(pairs.size() == 1 and pairs[0][0] == bp.items[0] and pairs[0][1] == bp.items[1],
			"relaunch synergies %s from items %s" % [pairs, bp.items])
	main.free()

	# Same save with the tee moved away: the relaunch has no synergy (nothing stale carried over).
	saved.backpack[1].at = [4, 5]
	SaveGame.write(saved)
	main = _launch()
	bp = main.get_node("Backpack")
	_check(bp.items.size() == 2 and bp.synergies().is_empty(), "apart after relaunch: %s" % [bp.synergies()])

	# The hook draws only on grid items: the grid clears Auto, StageSelect, coins, upgrades and the
	# wave readout, and stays inside the backpack panel.
	var grid := Rect2(bp.get_global_rect().position + bp.grid_rect().position, bp.grid_rect().size)
	var slot: Rect2 = (main.get_node("Tower") as Control).get_global_rect()
	_check(bp.get_global_rect().encloses(grid), "grid %s spills out of the backpack" % grid)
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"wave readout": Rect2(slot.position + Vector2(6, 6), Vector2(62, 27)),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	for name: String in others:
		_check(not grid.intersects(others[name]), "synergy hook (grid %s) covers %s %s" % [grid, name, others[name]])

	# No new input action, and Space / Down (the lever) leave the backpack alone.
	for action: StringName in InputMap.get_actions():
		_check(not String(action).containsn("synerg"), "input action %s" % action)
	bp.move(bp.items[1], Vector2i(0, 1))
	var before: Array[Array] = bp.synergies()
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = down
			root.push_input(ev)
	await process_frame
	_check(bp.synergies() == before and before.size() == 1, "Space/Down changed synergies: %s" % [bp.synergies()])
	main.free()
	SaveGame.wipe_for_tests()

	print("  synergies: placeholder, one per pair of placed items sharing an edge; derived, not saved")
	print("backpack synergy tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh Main in the tree: _ready has run, so the save (if any) is loaded.
func _launch() -> Control:
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	return main


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
