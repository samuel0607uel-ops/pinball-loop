extends Control
## Root layout: drop machine (left), tower (top right), backpack (right). Owns the run's Session
## and hands it to the machine, so the right-side counter and DropMachine.coins are one total.
## The coin strip also holds one placeholder buy button per machine upgrade (data/upgrades.json).

const BUTTON_COLOR := Color(0.3, 0.22, 0.1)  # backpack's GOLD_DARK
const BUTTON_HOVER := Color(0.45, 0.34, 0.15)
const BUTTON_OFF := Color(0.14, 0.13, 0.15)

var session: Session = Session.new()
## Upgrade id -> its buy button.
var upgrade_buttons: Dictionary[String, Button] = {}

@onready var _coins_label: Label = $Coins  # TODO(design): final counter placement/style in the right column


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


func _box(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.content_margin_left = 2.0
	s.content_margin_right = 2.0
	return s
