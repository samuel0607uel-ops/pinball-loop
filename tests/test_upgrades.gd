extends SceneTree
## Headless tests for the placeholder machine upgrades (the coin spend sink). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_upgrades.gd
## Uses whatever ids/costs/effects data/upgrades.json has, so placeholder numbers can change freely.

const HZ := 240

var _fails: PackedStringArray = []
var _rewards: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/hole_rewards.json")) as Dictionary).coins


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	# Session spend API: refuses what it can't afford (coins unchanged), deducts what it can.
	var s := Session.new()
	s.coins = 5
	_check(not s.try_spend(6) and s.coins == 5, "try_spend(6) with 5 coins: now %d" % s.coins)
	_check(s.try_spend(5) and s.coins == 0, "try_spend(5) with 5 coins: now %d" % s.coins)

	# Every upgrade: refused when short (nothing changes), bought when affordable (cost deducted),
	# refused again once at max_level. Nothing bought pays the hole table exactly.
	var ups: Upgrades = s.upgrades
	_check(not ups.defs.is_empty(), "upgrades.json has no upgrades")
	for k: int in _rewards.size():
		_check(ups.payout(int(_rewards[k])) == int(_rewards[k]), "unbought payout for hole %d isn't the table value" % k)
	for id: String in ups.defs:
		var cost: int = ups.cost(id)
		s.coins = cost - 1
		_check(not ups.can_buy(id, s) and not ups.buy(id, s) and s.coins == cost - 1 and ups.level(id) == 0,
				"%s: short by 1 coin it sold anyway (coins %d, level %d)" % [id, s.coins, ups.level(id)])
		var max_level: int = ups.defs[id].max_level
		for lv: int in max_level:
			s.coins = cost + 3
			_check(ups.can_buy(id, s) and ups.buy(id, s) and s.coins == 3 and ups.level(id) == lv + 1,
					"%s level %d: buy with %d coins left %d coins, level %d" % [id, lv + 1, cost + 3, s.coins, ups.level(id)])
		s.coins = cost * 10
		_check(not ups.can_buy(id, s) and not ups.buy(id, s) and s.coins == cost * 10 and ups.level(id) == max_level,
				"%s: bought past max_level %d (level %d, coins %d)" % [id, max_level, ups.level(id), s.coins])

	# A later landing pays the modified amount: buy everything on a fresh machine, drop one ball.
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	for id: String in m.session.upgrades.defs:
		m.session.coins = m.session.upgrades.cost(id)
		_check(m.session.upgrades.buy(id, m.session), "%s didn't sell at its cost" % id)
	_check(m.coins == 0, "spending everything left %d coins" % m.coins)
	m.drop(0.5)
	for _i: int in HZ * 10:
		m.tick()
	var hole: int = m.hole_hits.find(1)
	var want: int = _expected(m.session.upgrades, int(_rewards[hole]))
	print("  upgraded landing: hole %d table %s, paid %d" % [hole, _rewards[hole], m.coins])
	_check(hole >= 0 and m.coins == want and want != int(_rewards[hole]),
			"upgraded landing in hole %d paid %d, expected %d (table %s)" % [hole, m.coins, want, _rewards[hole]])
	m.free()

	# Main: one button per upgrade in the coin strip, beside the label, above the backpack grid;
	# Space can't reach it; disabled and inert when unaffordable; pressing it buys.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var session: Session = main.session
	var buttons: Dictionary[String, Button] = main.upgrade_buttons
	var row: Control = main.get_node("Upgrades")
	var coins: Rect2 = (main.get_node("Coins") as Control).get_global_rect()
	var bp: Backpack = main.get_node("Backpack")
	var grid_top: float = bp.get_global_rect().position.y + bp.grid_rect().position.y
	_check(buttons.size() == session.upgrades.defs.size(), "%d buttons for %d upgrades" % [buttons.size(), session.upgrades.defs.size()])
	for id: String in buttons:
		var r: Rect2 = buttons[id].get_global_rect()
		_check(r.position.x >= 320.0 and r.position.y >= 108.0 and r.end.y <= grid_top and r.end.x <= 637.0,
				"%s button at %s is outside the coin strip (below the tower, above the grid at y %s)" % [id, r, grid_top])
		_check(not r.intersects(coins), "%s button %s covers the coin label %s" % [id, r, coins])
		_check(buttons[id].focus_mode == Control.FOCUS_NONE, "%s button can take focus (Space would press it)" % id)
	_check(row.get_index() > bp.get_index(), "upgrade buttons are drawn under the backpack")

	var id0: String = buttons.keys()[0]
	var b: Button = buttons[id0]
	var cost0: int = session.upgrades.cost(id0)
	session.coins = cost0 - 1
	_check(b.disabled, "%s button enabled with %d coins (costs %d)" % [id0, session.coins, cost0])
	b.pressed.emit()
	_check(session.coins == cost0 - 1 and session.upgrades.level(id0) == 0, "unaffordable press changed coins to %d" % session.coins)
	session.coins = cost0
	_check(not b.disabled, "%s button disabled with exactly its cost" % id0)
	b.pressed.emit()
	var label: Label = main.get_node("Coins")
	print("  after pressing %s: \"%s\", button \"%s\"" % [id0, label.text, b.text])
	_check(session.coins == 0 and session.upgrades.level(id0) == 1 and label.text == "Coins 0",
			"pressing %s: coins %d, level %d, label \"%s\"" % [id0, session.coins, session.upgrades.level(id0), label.text])
	main.free()

	print("upgrade tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## Payout recomputed from the data, independent of Upgrades.payout.
func _expected(ups: Upgrades, base: int) -> int:
	var mult: float = 1.0
	var bonus: int = 0
	for id: String in ups.defs:
		mult *= pow(float(ups.defs[id].get("mult", 1.0)), ups.level(id))
		bonus += int(ups.defs[id].get("bonus", 0)) * ups.level(id)
	return roundi(base * mult) + bonus


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
