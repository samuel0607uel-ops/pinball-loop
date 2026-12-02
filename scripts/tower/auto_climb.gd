class_name AutoClimb
extends RefCounted
## Auto-climb toggle: the player's opt-in "passive ascent", so they can keep their eyes on the drop
## machine. Owned by Main, ticked from Main._process; the Auto button flips `on`. A first launch
## starts from the data default (data/auto_climb.json) with progress 0; after that Main's save
## keeps `on` and `progress` across relaunches.
## Not the tower's always-on background climb (TowerLoop.advance) or the wave timer (Stage.tick):
## those run the same whether this is on or off.
## TODO(design): what auto-climb actually advances (waves? stages? height?) and at what rate.
## For now `progress` is a placeholder number nothing reads.
## TODO(design): between-session AFK climb. Hook point is Main.load_game; no offline progress yet.

const CONFIG := "res://data/auto_climb.json"

## Toggled by the player; starts at the data default.
var on: bool = false
## Placeholder progress units per second while on.
var rate: float = 0.0
## Placeholder passive-ascent progress this session. Only changes while on.
var progress: float = 0.0


func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	if data is Dictionary:
		on = bool((data as Dictionary).get("start_on", false))
		rate = float((data as Dictionary).get("rate", 0.0))
	else:
		push_error("Can't read %s as a JSON object" % CONFIG)


## dt seconds of auto-climb. Public so tests can drive it without frames or clicks.
func tick(dt: float) -> void:
	if on:
		progress += rate * dt
