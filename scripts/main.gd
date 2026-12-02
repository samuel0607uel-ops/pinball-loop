extends Control
## Root layout: drop machine (left), tower (top right), backpack (right). Owns the run's Session
## and hands it to the machine, so the right-side counter and DropMachine.coins are one total.
## The coin strip also holds one placeholder buy button per machine upgrade (data/upgrades.json).
## The Auto toggle (top right of the tower slot, over the right wall) drives the session's AutoClimb.
## Under it, a compact stage select (< STAGE N >) jumps the tower's Stage among reached stages.
## Persistent save: _ready auto-loads the one local save (SaveGame) so play continues; save_game()
## writes it every AUTOSAVE_SECONDS and when Main leaves the tree (a normal close).
## TODO(design): no title / continue / new-game screen yet; launch always continues the save.
## Placeholder backpack effects: every frame the backpack's strength (from its current placement,
## never saved) sets the tower's climb_scale and the machine's ball ability tag, shown in a small
## readout at the tower's bottom left.

const BUTTON_COLOR := Color(0.3, 0.22, 0.1)  # backpack's GOLD_DARK
const BUTTON_HOVER := Color(0.45, 0.34, 0.15)
const BUTTON_OFF := Color(0.14, 0.13, 0.15)
const AUTO_ON := Color(0.66, 0.5, 0.22)  # tower's GOLD
const AUTO_ON_TEXT := Color(0.05, 0.05, 0.07)  # tower's MORTAR
const LABEL_BG := Color(0.05, 0.05, 0.07, 0.8)  # tower's wave readout backing
## TODO(design): exact autosave triggers. Stand-in: every few seconds of play, plus on exit.
const AUTOSAVE_SECONDS := 5.0

var session: Session = Session.new()
var auto_climb: AutoClimb = AutoClimb.new()
## Upgrade id -> its buy button.
var upgrade_buttons: Dictionary[String, Button] = {}
var _autosave_left: float = AUTOSAVE_SECONDS

@onready var _coins_label: Label = $Coins  # TODO(design): final counter placement/style in the right column
@onready var stage: Stage = ($Tower/SubViewport/TowerLoop as TowerLoop).stage
# TODO(design): final stage-select placement/style. Placeholder on the tower's right wall, under Auto.
@onready var _stage_label: Label = $StageSelect/Label
@onready var _stage_prev: Button = $StageSelect/Prev
@onready var _stage_next: Button = $StageSelect/Next
@onready var _auto_button: Button = $AutoClimb
@onready var _backpack: Backpack = $Backpack
@onready var _tower: TowerLoop = $Tower/SubViewport/TowerLoop
@onready var _machine: DropMachine = $Machine/SubViewport/DropMachine
# TODO(design): final effects readout placement/style. Placeholder over the tower's bottom-left wall.
@onready var _effects_label: Label = $Effects


func _ready() -> void:
	_machine.session = session
	# TODO(design): placeholder buttons, not an upgrade screen.
	for id: String in session.upgrades.defs:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE  # a focused button would take Space (ui_accept), the lever key
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override(&"font_size", 8)
		b.add_theme_stylebox_override(&"normal", _box(BUTTON_COLOR))
		b.add_theme_stylebox_override(&"hover", _box(BUTTON_HOVER))
		b.add_theme_stylebox_override(&"pressed", _box(BUTTON_HOVER))
		b.add_theme_stylebox_override(&"disabled", _box(BUTTON_OFF))
		b.pressed.connect(buy.bind(id))
		$Upgrades.add_child(b)
		upgrade_buttons[id] = b
	session.coins_changed.connect(_show_coins)
	_show_coins(session.coins)

	# Auto toggle: focus_mode is none in the scene, so Space/Down stay on the lever.
	var auto: Button = _auto_button
	auto.button_pressed = auto_climb.on
	auto.add_theme_stylebox_override(&"normal", _box(BUTTON_COLOR))
	auto.add_theme_stylebox_override(&"hover", _box(BUTTON_HOVER))
	auto.add_theme_stylebox_override(&"pressed", _box(AUTO_ON))
	auto.add_theme_stylebox_override(&"hover_pressed", _box(AUTO_ON))
	auto.add_theme_color_override(&"font_pressed_color", AUTO_ON_TEXT)
	auto.add_theme_color_override(&"font_hover_pressed_color", AUTO_ON_TEXT)
	auto.toggled.connect(func(on: bool) -> void: auto_climb.on = on)

	# Stage select: focus_mode is none in the scene, so Space/Down stay on the lever.
	for b: Button in [_stage_prev, _stage_next]:
		b.add_theme_stylebox_override(&"normal", _box(BUTTON_COLOR))
		b.add_theme_stylebox_override(&"hover", _box(BUTTON_HOVER))
		b.add_theme_stylebox_override(&"pressed", _box(BUTTON_HOVER))
		b.add_theme_stylebox_override(&"disabled", _box(BUTTON_OFF))
	_stage_label.add_theme_stylebox_override(&"normal", _box(LABEL_BG))
	_stage_prev.pressed.connect(func() -> void: select_stage(stage.number - 1))
	_stage_next.pressed.connect(func() -> void: select_stage(stage.number + 1))
	_show_stage()
	_effects_label.add_theme_stylebox_override(&"normal", _box(LABEL_BG))
	load_game()
	apply_effects()


func _process(delta: float) -> void:
	apply_effects()  # placement can change on any frame (drag, fuse, load)
	auto_climb.tick(delta)
	_show_stage()  # the wave timer can move the stage on any frame
	_autosave_left -= delta
	if _autosave_left <= 0.0:
		save_game()


func _exit_tree() -> void:
	save_game()


## Writes the persist set: stage position, coins, upgrade levels, placed backpack items, and
## auto-climb on/progress. Not machine physics, climb tunables, or drag / tray state.
func save_game() -> void:
	_autosave_left = AUTOSAVE_SECONDS
	var items: Array[Dictionary] = []
	for it: Backpack.Item in _backpack.items:
		var cells: Array = it.cells.map(func(c: Vector2i) -> Array: return [c.x, c.y])
		items.append({shape = it.shape, cells = cells, at = [it.at.x, it.at.y]})
	SaveGame.write({
		stage = stage.number, reached = stage.reached, wave = stage.wave, cleared = stage.cleared,
		coins = session.coins,
		upgrades = session.upgrades.levels,
		backpack = items,
		auto_on = auto_climb.on, auto_progress = auto_climb.progress,
	})


## Applies the save (if there is one) to the live session, stage, backpack and auto-climb, and
## refreshes their UI. False, and nothing changes, if there's no save.
func load_game() -> bool:
	var d: Dictionary = SaveGame.read()
	if d.is_empty():
		return false
	stage.restore(int(d.get("stage", 1)), int(d.get("reached", 1)), int(d.get("wave", 1)), bool(d.get("cleared", false)))

	var ups: Upgrades = session.upgrades
	ups.levels.clear()
	var levels: Dictionary = d.get("upgrades", {})
	for id: String in levels:
		if ups.defs.has(id):  # skip upgrades the data no longer has
			ups.levels[id] = clampi(int(levels[id]), 0, int(ups.defs[id].max_level))
	session.coins = maxi(int(d.get("coins", 0)), 0)  # also refreshes the coin strip

	_backpack.items.clear()
	for item: Dictionary in d.get("backpack", []):
		if not _backpack.cfg.shapes.has(item.get("shape")):
			continue
		var cells: Array[Vector2i] = []
		for c: Array in item.cells:
			cells.append(Vector2i(int(c[0]), int(c[1])))
		_backpack.place(item.shape, Vector2i(int(item.at[0]), int(item.at[1])), cells)
	_backpack.queue_redraw()

	# Same toggle and number as when saved. TODO(design): between-session AFK / offline auto-climb
	# would add progress for the time the game was closed here. None for now.
	auto_climb.on = bool(d.get("auto_on", auto_climb.on))
	auto_climb.progress = float(d.get("auto_progress", 0.0))
	_auto_button.set_pressed_no_signal(auto_climb.on)
	_show_stage()
	return true


## Feeds the backpack's current placeholder effects to the tower climb, the machine's balls and the readout.
func apply_effects() -> void:
	_tower.climb_scale = _backpack.climb_scale()
	_machine.ball_ability = _backpack.ball_ability()
	var ability: String = _machine.ball_ability
	_effects_label.text = "STR %d x%.2f\nBALL %s" % [_backpack.strength(), _tower.climb_scale, "-" if ability.is_empty() else ability]


## What the stage buttons do; the Stage refuses unreached stages.
func select_stage(n: int) -> bool:
	var ok: bool = stage.select_stage(n)
	_show_stage()
	return ok


## What the buy buttons do; the session refuses it if maxed or unaffordable.
func buy(id: String) -> void:
	session.upgrades.buy(id, session)
	_show_coins(session.coins)


func _show_coins(coins: int) -> void:
	_coins_label.text = "Coins %d" % coins
	var ups: Upgrades = session.upgrades
	for id: String in upgrade_buttons:
		var b: Button = upgrade_buttons[id]
		var max_level: int = ups.defs[id].max_level
		var lv: String = " %d/%d" % [ups.level(id), max_level] if max_level > 1 else ""
		b.text = "%s%s %s" % [ups.defs[id].name, lv, "MAX" if ups.maxed(id) else "%dc" % ups.cost(id)]
		b.disabled = not ups.can_buy(id, session)


func _show_stage() -> void:
	_stage_label.text = "STAGE %d" % stage.number
	_stage_prev.disabled = not stage.can_select(stage.number - 1)
	_stage_next.disabled = not stage.can_select(stage.number + 1)


func _box(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.content_margin_left = 2.0
	s.content_margin_right = 2.0
	return s
