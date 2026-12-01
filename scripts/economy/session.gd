class_name Session
extends RefCounted
## Session state the panels share. For now just the coin total: the drop machine credits it,
## the right-side counter shows it. One instance per run, owned by Main.

signal coins_changed(coins: int)

var coins: int = 0:
	set(value):
		coins = value
		coins_changed.emit(coins)
