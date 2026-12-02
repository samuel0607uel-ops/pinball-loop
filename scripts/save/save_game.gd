class_name SaveGame
extends RefCounted
## The one local save file: reads and writes a Dictionary under user://. What goes in it, and
## applying it to the live session, is Main's job (Main.save_game / load_game).
## TODO(design): final save path and format. JSON in user:// for now; one slot, no cloud.
## TODO(design): any player-facing new-game / wipe rule. There is none: no failure state, saves always continue.

const PATH := "user://save.json"

## Where saves go. wipe_for_tests() points it at a scratch file so tests never touch the player's save.
static var path: String = PATH


## The saved Dictionary, or {} if there's no save (or it can't be read).
static func read() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		return data
	push_error("Can't read save %s as a JSON object; starting fresh" % path)
	return {}


## Writes to a temp file, then renames it over the save, so a crash mid-write can't corrupt it.
static func write(data: Dictionary) -> void:
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Can't write save %s: %s" % [tmp, error_string(FileAccess.get_open_error())])
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	var err: Error = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_error("Can't write save %s: %s" % [path, error_string(err)])


## Test-only start-fresh: point saves at a scratch file and delete it, so the next Main is a fresh
## session. Never called in play.
static func wipe_for_tests() -> void:
	path = "user://test_save.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
