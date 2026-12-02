class_name Session
extends RefCounted
## Session state the panels share: the coin total (the drop machine credits it, the right-side
## counter shows it) and the placeholder machine upgrades bought with it. One per run, owned by Main.

signal coins_changed(coins: int)

var coins: int = 0:
	set(value):
		coins = value
		coins_changed.emit(coins)
var upgrades: Upgrades = Upgrades.new()


func can_afford(cost: int) -> bool:
	return cost <= coins


## Deducts `cost` if there's enough. False, and coins unchanged, if not.
func try_spend(cost: int) -> bool:
	if not can_afford(cost):
		return false
	coins -= cost
	return true
