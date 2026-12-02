class_name Stage
extends RefCounted
## One tower stage: five waves in a fixed order (data/stage.json), owned by TowerLoop.
## Skeleton for later combat, not combat: in play a wave clears on a placeholder timer (tick);
## tests drive it with clear_wave().
## TODO(design): replace the timer with real combat / wave-clear rules.
## TODO(design): post-boss behavior. For now a "stage clear" beat, then the same five waves loop.

const CONFIG := "res://data/stage.json"

## Wave types in order (common, common, elite, common, boss).
var waves: PackedStringArray
## Wave type -> { label, color, size }.
var types: Dictionary
var wave_seconds: float
var clear_seconds: float
## 1-based wave in this stage (1..waves.size()).
var wave: int = 1
## True during the post-boss "stage clear" beat; the next clear_wave() starts wave 1 again.
var cleared: bool = false
## Stage count this session. Placeholder state only: not shown or used (no stage select).
var number: int = 1
var _timer: float = 0.0


func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	if not (data is Dictionary and (data as Dictionary).get("waves") is Array and (data as Dictionary).get("types") is Dictionary):
		push_error("Can't read %s as {\"waves\": [...], \"types\": {...}}" % CONFIG)
		return
	waves = PackedStringArray(data.waves)
	types = data.types
	wave_seconds = float(data.get("wave_seconds", 0.0))
	clear_seconds = float(data.get("clear_seconds", 0.0))


func wave_type() -> String:
	return waves[wave - 1]


## The current wave counts as cleared: move to the next one. After the boss, the stage-clear
## beat; after that, wave 1 of the next (identical) stage.
func clear_wave() -> void:
	_timer = 0.0
	if cleared:
		cleared = false
		wave = 1
		number += 1
	elif wave == waves.size():
		cleared = true
	else:
		wave += 1


## Placeholder timer that clears waves in play. Called from TowerLoop._process.
func tick(dt: float) -> void:
	_timer += dt
	if _timer >= (clear_seconds if cleared else wave_seconds):
		clear_wave()
