class_name Backpack
extends Control
## Lower-right backpack panel: a Backpack Battles-style grid. Items have cell shapes and must sit
## inside the grid without overlapping. Drag to place or move, R rotates the held shape, dropping a
## grid item on the tray throws it away; an illegal drop leaves things as they were.
## Grid size, cell size and shapes come from data/backpack.json. can_place / place / move / remove
## drive the grid without the mouse (tests use them). Placeholder art, all drawn in one _draw.
## TODO(design): the tray is a temporary debug source of shapes until items drop from holes/bosses.
## Placeholder adjacency synergies: synergies() / in_synergy() derive them from `items` on every
## call (never stored or saved), and synergizing items get a gold edge.
## Placeholder fusions: can_fuse / fuse turn two synergizing items into one stand-in item; in play,
## right-drag from one item onto a touching one. Only the placed result exists (and is saved).
## Placeholder effects: strength() / climb_scale() / ball_ability() derive from `items` on every call;
## Main feeds them to the tower's climb and the machine's balls.
## TODO(design): real item art; capacity UI and the rest of the inventory chrome.

const CONFIG := "res://data/backpack.json"
const FRAME := 3.0  # gold frame thickness, px (matches the tower window)
const ORIGIN := Vector2(9, 24)  # grid top-left; the strip above it is left to Main's coin label
const GAP := 6.0  # px between grid, tray and frame

const STONE := Color(0.09, 0.08, 0.1)
const SLOT := Color(0.16, 0.15, 0.18)
const GOLD := Color(0.66, 0.5, 0.22)
const GOLD_DARK := Color(0.3, 0.22, 0.1)
const BAD := Color(0.85, 0.2, 0.15, 0.6)


class Item:
	var shape: String
	## Cell offsets from `at` (already rotated, if it was).
	var cells: Array[Vector2i]
	## Grid cell of the shape's top-left.
	var at: Vector2i


var cfg: Dictionary
var grid_size: Vector2i
var cell: int
var items: Array[Item] = []

# Drag state: the held shape's cells, which of them is under the mouse, and the grid item it was
# lifted from (null = taken from the tray).
var _held_shape: String = ""
var _held_cells: Array[Vector2i] = []
var _grab: Vector2i
var _held_item: Item
var _mouse: Vector2
var _fuse_from: Item  # the item a right-drag (the placeholder fuse gesture) started on


func _ready() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	cfg = data if data is Dictionary else {}
	if cfg.is_empty():
		push_error("Can't read %s as a JSON object" % CONFIG)
		return
	grid_size = Vector2i(int(cfg.grid[0]), int(cfg.grid[1]))
	cell = int(cfg.cell)


## True if `cells` offset to `at` all land inside the grid on cells no item (except `ignore`) uses.
func can_place(cells: Array[Vector2i], at: Vector2i, ignore: Item = null) -> bool:
	for c: Vector2i in cells:
		var other: Item = item_at(at + c)
		if not Rect2i(Vector2i.ZERO, grid_size).has_point(at + c) or (other != null and other != ignore):
			return false
	return true


## Adds a new `shape` with its top-left at `at` (`cells` overrides its shape, e.g. rotated).
## Returns the item, or null if it doesn't fit.
func place(shape: String, at: Vector2i, cells: Array[Vector2i] = []) -> Item:
	if cells.is_empty():
		cells = shape_cells(shape)
	if not can_place(cells, at):
		return null
	var it := Item.new()
	it.shape = shape
	it.cells = cells.duplicate()
	it.at = at
	items.append(it)
	queue_redraw()
	return it


## Moves `it` to `at` (with new `cells` if given, e.g. rotated). False, and unchanged, if it doesn't fit.
func move(it: Item, at: Vector2i, cells: Array[Vector2i] = []) -> bool:
	if cells.is_empty():
		cells = it.cells
	if not can_place(cells, at, it):
		return false
	it.at = at
	it.cells = cells.duplicate()
	queue_redraw()
	return true


func remove(it: Item) -> void:
	items.erase(it)
	queue_redraw()


## Placeholder: one synergy per pair of placed items whose cells share an edge (a corner isn't
## enough). Computed from the current placement, so place / move / remove / a load can't leave it stale.
## TODO(design): the real rules (which items synergize, by what, any group/fusion rule) and any bonus.
func synergies() -> Array[Array]:
	var out: Array[Array] = []
	for i: int in items.size():
		for j: int in range(i + 1, items.size()):
			if _touching(items[i], items[j]):
				out.append([items[i], items[j]])
	return out


func in_synergy(it: Item) -> bool:
	return synergies().any(func(pair: Array) -> bool: return it in pair)


## Placeholder: two placed items can fuse when they form an adjacency synergy (cells share an edge).
## TODO(design): real fusion recipes: which items fuse, with what, and what they become.
func can_fuse(a: Item, b: Item) -> bool:
	return a != b and a in items and b in items and _touching(a, b)


## Removes `a` and `b` and places one stand-in result: `a`'s shape and cells at `a`'s spot (free
## again once both are gone). Returns the result, or null and no change if they can't fuse.
## TODO(design): the real result item and where it goes.
func fuse(a: Item, b: Item) -> Item:
	if not can_fuse(a, b):
		return null
	remove(a)
	remove(b)
	return place(a.shape, a.at, a.cells)


## Placeholder backpack strength: strength_per_item (data/backpack.json effects) per placed item.
## Computed from `items` on every call (never stored or saved), so place / move / remove / fuse /
## a load can't leave it stale. Synergies and fusions add nothing beyond the items they leave.
## TODO(design): the real strength formula (item stats, synergy / fusion bonuses, ...).
func strength() -> int:
	return items.size() * int(cfg.effects.strength_per_item)


## Placeholder climb effectiveness: multiplier on tower.json climb_speed, exactly 1.0 at strength 0.
## TODO(design): the real climb bonus.
func climb_scale() -> float:
	return 1.0 + strength() * float(cfg.effects.climb_per_strength)


## Placeholder ball ability tag from data, "" (none) at strength 0.
## TODO(design): real ball abilities, which items grant them, and scaling "into absurd territory".
func ball_ability() -> String:
	return String(cfg.effects.ball_ability) if strength() > 0 else ""


func _touching(a: Item, b: Item) -> bool:
	for c: Vector2i in a.cells:
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if a.at + c + d - b.at in b.cells:
				return true
	return false


func item_at(p: Vector2i) -> Item:
	for it: Item in items:
		if p - it.at in it.cells:
			return it
	return null


func shape_cells(shape: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: Array in cfg.shapes[shape].cells:
		out.append(Vector2i(int(c[0]), int(c[1])))
	return out


## `cells` turned 90 degrees clockwise, still with its top-left at (0, 0).
static func rotated(cells: Array[Vector2i]) -> Array[Vector2i]:
	var h: int = _extent(cells).y
	var out: Array[Vector2i] = []
	for c: Vector2i in cells:
		out.append(Vector2i(h - 1 - c.y, c.x))
	return out


func grid_rect() -> Rect2:
	return Rect2(ORIGIN, Vector2(grid_size * cell))


func tray_rect() -> Rect2:
	var x: float = grid_rect().end.x + GAP
	return Rect2(x, ORIGIN.y, size.x - FRAME - GAP - x, grid_size.y * cell)


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		_mouse = button.position
		if button.pressed:
			_pick_up()
		else:
			_drop()
	elif button != null and button.button_index == MOUSE_BUTTON_RIGHT and _held_cells.is_empty():
		var it: Item = item_at(_cell_at(button.position))
		if button.pressed:
			_fuse_from = it
		elif _fuse_from != null:
			fuse(_fuse_from, it)  # refused (and nothing changes) unless they touch
			_fuse_from = null
	elif event is InputEventMouseMotion:
		_mouse = (event as InputEventMouseMotion).position
		if not _held_cells.is_empty():
			queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	# R, not Space/Down: those pull the machine's lever.
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_R and not _held_cells.is_empty():
		var turned: Array[Vector2i] = _held_cells.duplicate()
		turned.append(_grab)  # the grabbed cell turns with the shape, so it stays under the mouse
		turned = rotated(turned)
		_grab = turned.pop_back()
		_held_cells = turned
		queue_redraw()
		get_viewport().set_input_as_handled()


func _pick_up() -> void:
	var it: Item = item_at(_cell_at(_mouse))
	if it != null:
		_hold(it.shape, it.cells, _cell_at(_mouse) - it.at, it)
		return
	for i: int in cfg.shapes.size():
		var shape: String = cfg.shapes.keys()[i]
		var c := Vector2i(((_mouse - _tray_shape_origin(i)) / cell).floor())
		if c in shape_cells(shape):
			_hold(shape, shape_cells(shape), c, null)
			return


func _hold(shape: String, cells: Array[Vector2i], grab: Vector2i, from: Item) -> void:
	_held_shape = shape
	_held_cells = cells.duplicate()
	_grab = grab
	_held_item = from
	queue_redraw()


func _drop() -> void:
	if _held_cells.is_empty():
		return
	var at: Vector2i = _cell_at(_mouse) - _grab
	if tray_rect().has_point(_mouse):
		if _held_item != null:
			remove(_held_item)
	elif _held_item != null:
		move(_held_item, at, _held_cells)
	else:
		place(_held_shape, at, _held_cells)
	_held_cells = []
	_held_item = null
	queue_redraw()


func _cell_at(p: Vector2) -> Vector2i:
	return Vector2i(((p - ORIGIN) / cell).floor())


## Tray slot i: the tray split into equal rows, one per shape, drawn centered in its row.
func _tray_shape_origin(i: int) -> Vector2:
	var tray: Rect2 = tray_rect()
	var row: float = floorf(tray.size.y / cfg.shapes.size())
	var extent := Vector2(_extent(shape_cells(cfg.shapes.keys()[i])) * cell)
	return (tray.position + Vector2(tray.size.x, row) * 0.5 + Vector2(0, row * i) - extent * 0.5).floor()


static func _extent(cells: Array[Vector2i]) -> Vector2i:
	var e := Vector2i.ZERO
	for c: Vector2i in cells:
		e = Vector2i(maxi(e.x, c.x + 1), maxi(e.y, c.y + 1))
	return e


func _color(shape: String, alpha: float = 1.0) -> Color:
	return Color.html(cfg.shapes[shape].color) * Color(1, 1, 1, alpha)


func _draw() -> void:
	if cfg.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), STONE)
	draw_rect(Rect2(FRAME, ORIGIN.y - 5, size.x - 2 * FRAME, 1), GOLD_DARK)  # under the coin label

	var grid: Rect2 = grid_rect()
	draw_rect(grid.grow(1), GOLD_DARK)
	for y: int in grid_size.y:
		for x: int in grid_size.x:
			draw_rect(Rect2(ORIGIN + Vector2(x, y) * cell, Vector2(cell, cell)).grow(-1), SLOT)

	var tray: Rect2 = tray_rect()
	draw_rect(tray.grow(1), GOLD_DARK)
	draw_rect(tray, STONE.darkened(0.35))
	var font: Font = get_theme_default_font()
	draw_string(font, Vector2(tray.position.x, ORIGIN.y - 8), "R rotate", HORIZONTAL_ALIGNMENT_RIGHT,
			tray.size.x, 8, GOLD)
	# TODO(design): fuse control placement/style. Placeholder hint in the tray's empty top strip.
	draw_string(font, tray.position + Vector2(0, 10), "Right-drag fuse", HORIZONTAL_ALIGNMENT_CENTER, tray.size.x, 8, GOLD)
	for i: int in cfg.shapes.size():
		var shape: String = cfg.shapes.keys()[i]
		_draw_shape(shape_cells(shape), _tray_shape_origin(i), _color(shape))

	# TODO(design): synergy readout style/placement. Placeholder: a gold edge on synergizing items.
	var lit: Array = []
	for pair: Array in synergies():
		lit.append_array(pair)
	for it: Item in items:
		var color: Color = _color(it.shape, 0.35 if it == _held_item else 1.0)
		_draw_shape(it.cells, ORIGIN + Vector2(it.at * cell), color, GOLD if it in lit else color.darkened(0.45))

	# Held: where it would land (red if it can't), then the shape itself on the mouse.
	if not _held_cells.is_empty():
		var at: Vector2i = _cell_at(_mouse) - _grab
		if grid.has_point(_mouse):
			var tint: Color = _color(_held_shape, 0.5) if can_place(_held_cells, at, _held_item) else BAD
			for c: Vector2i in _held_cells:
				if Rect2i(Vector2i.ZERO, grid_size).has_point(at + c):
					draw_rect(Rect2(ORIGIN + Vector2((at + c) * cell), Vector2(cell, cell)).grow(-1), tint)
		_draw_shape(_held_cells, (_mouse - (Vector2(_grab) + Vector2(0.5, 0.5)) * cell).floor(), _color(_held_shape, 0.85))

	# Gold frame on top, same as the tower window.
	for r: Rect2 in [Rect2(0, 0, size.x, FRAME), Rect2(0, size.y - FRAME, size.x, FRAME),
			Rect2(0, 0, FRAME, size.y), Rect2(size.x - FRAME, 0, FRAME, size.y)]:
		draw_rect(r, GOLD)
	draw_rect(Rect2(FRAME + 0.5, FRAME + 0.5, size.x - 2 * FRAME - 1, size.y - 2 * FRAME - 1), GOLD_DARK, false, 1.0)


## One shape as joined tiles: each cell inset 2 px, bridged to its right/down neighbours.
func _draw_shape(cells: Array[Vector2i], top_left: Vector2, color: Color, edge: Color = color.darkened(0.45)) -> void:
	for c: Vector2i in cells:
		var r := Rect2(top_left + Vector2(c * cell), Vector2(cell, cell)).grow(-2)
		draw_rect(r, edge)
		draw_rect(r.grow(-1), color)
		if c + Vector2i.RIGHT in cells:
			draw_rect(Rect2(r.end.x - 1, r.position.y + 1, 6, r.size.y - 2), color)
		if c + Vector2i.DOWN in cells:
			draw_rect(Rect2(r.position.x + 1, r.end.y - 1, r.size.x - 2, 6), color)
		if c + Vector2i.ONE in cells and c + Vector2i.RIGHT in cells and c + Vector2i.DOWN in cells:
			draw_rect(Rect2(r.end - Vector2.ONE, Vector2(6, 6)), color)
