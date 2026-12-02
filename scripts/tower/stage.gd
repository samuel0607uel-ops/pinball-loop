class_name Stage
extends RefCounted
## One tower stage: five waves in a fixed order (data/stage.json), owned by TowerLoop.
## Skeleton for later combat, not combat: in play a wave clears on a placeholder timer (tick);
## tests drive it with clear_wave().
## TODO(design): replace the timer with real combat / wave-clear rules.
## TODO(design): post-boss behavior. For now a "stage clear" beat, then the same five waves loop.
## Stage select: the player can jump to any stage reached this session (select_stage). Every stage
## runs the same five waves; there is no roster of unique stages.
## TODO(design): real unlock rule. Stand-in: a stage is reached once the post-boss loop gets to it.
## TODO(design): how many stages exist. No cap for now; the counter is open-ended.
## The current and highest reached stage (and the wave stand-in) persist in the save (Main.save_game / restore).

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
## Current stage (1-based). Every stage runs the same five waves.
var number: int = 1
## Highest stage reached (kept by the save). Jumping back to an earlier stage never lowers it.
var reached: int = 1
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
		reached = maxi(reached, number)
	elif wave == waves.size():
		cleared = true
	else:
		wave += 1


## Placeholder timer that clears waves in play. Called from TowerLoop._process.
func tick(dt: float) -> void:
	_timer += dt
	if _timer >= (clear_seconds if cleared else wave_seconds):
		clear_wave()


func can_select(n: int) -> bool:
	return n >= 1 and n <= reached


## Jump to a reached stage, starting it at wave 1 with a fresh wave timer. Unreached stages are
## refused (returns false, no change). TODO(design): a mid-wave jump simply drops the current wave.
func select_stage(n: int) -> bool:
	if not can_select(n):
		return false
	number = n
	wave = 1
	cleared = false
	_timer = 0.0
	return true


## Puts back a saved position at the start of wave `w` (timer 0), or the stage-clear beat if
## `c`. Values from the save file are clamped into range.
## TODO(design): real mid-wave resume (partial timer, balls in flight, exact resume point).
func restore(n: int, r: int, w: int, c: bool) -> void:
	reached = maxi(r, 1)
	number = clampi(n, 1, reached)
	wave = clampi(w, 1, waves.size())
	cleared = c
	_timer = 0.0
