class_name Upgrades
extends RefCounted
## Placeholder machine upgrades bought with session coins (data/upgrades.json). Effects are payout
## modifiers only, applied by DropMachine when a ball lands. Nothing bought = the hole table as is.
## TODO(design): names, costs, effects and max levels are stand-ins, not an upgrade system.

const CONFIG := "res://data/upgrades.json"

## id -> { name, cost, max_level, optional mult / bonus }, in data order.
var defs: Dictionary
var levels: Dictionary[String, int] = {}


func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	if data is Dictionary and (data as Dictionary).get("upgrades") is Dictionary:
		defs = data.upgrades
	else:
		push_error("Can't read %s as {\"upgrades\": {...}}" % CONFIG)


func level(id: String) -> int:
	return levels.get(id, 0)


func cost(id: String) -> int:
	return int(defs[id].cost)


func maxed(id: String) -> bool:
	return level(id) >= int(defs[id].max_level)


func can_buy(id: String, session: Session) -> bool:
	return not maxed(id) and session.can_afford(cost(id))


## Spends the cost from `session` and adds a level. False, and nothing changes, if it's maxed or
## the session can't afford it.
func buy(id: String, session: Session) -> bool:
	if maxed(id) or not session.try_spend(cost(id)):
		return false
	levels[id] = level(id) + 1
	return true


## Coins a landing pays for a hole worth `base` with what's been bought.
func payout(base: int) -> int:
	var mult: float = 1.0
	var bonus: int = 0
	for id: String in levels:
		mult *= pow(float(defs[id].get("mult", 1.0)), levels[id])
		bonus += int(defs[id].get("bonus", 0)) * levels[id]
	return roundi(base * mult) + bonus
