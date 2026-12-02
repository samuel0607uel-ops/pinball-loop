extends Control
## Root layout: drop machine (left), tower (top right), backpack (right). Owns the run's Session
## and hands it to the machine, so the right-side counter and DropMachine.coins are one total.
## The coin strip also holds one placeholder buy button per machine upgrade (data/upgrades.json).
## The Auto toggle (top right of the tower slot, over the right wall) drives the session's AutoClimb.
## Under it, a compact stage select (< STAGE N >) jumps the tower's Stage among stages reached this session.

const BUTTON_COLOR := Color(0.3, 0.22, 0.1)  # backpack's GOLD_DARK
const BUTTON_HOVER := Color(0.45, 0.34, 0.15)
const BUTTON_OFF := Color(0.14, 0.13, 0.15)
const AUTO_ON := Color(0.66, 0.5, 0.22)  # tower's GOLD
const AUTO_ON_TEXT := Color(0.05, 0.05, 0.07)  # tower's MORTAR
const LABEL_BG := Color(0.05, 0.05, 0.07, 0.8)  # tower's wave readout backing

var session: Session = Session.new()
var auto_climb: AutoClimb = AutoClimb.new()
## Upgrade id -> its buy button.
var upgrade_buttons: Dictionary[String, Button] = {}

@onready var _coins_label: Label = $Coins  # TODO(design): final counter placement/style in the right column
@onready var stage: Stage = ($Tower/SubViewport/TowerLoop as TowerLoop).stage
# TODO(design): final stage-select placement/style. Placeholder on the tower's right wall, under Auto.
@onready var _stage_label: Label = $StageSelect/Label
@onready var _stage_prev: Button = $StageSelect/Prev
@onready var _stage_next: Button = $StageSelect/Next


func _ready() -> void:
	($Machine/SubViewport/DropMachine as DropMachine).session = session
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
	var auto: Button = $AutoClimb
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


func _process(delta: float) -> void:
	auto_climb.tick(delta)
	_show_stage()  # the wave timer can move the stage on any frame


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
