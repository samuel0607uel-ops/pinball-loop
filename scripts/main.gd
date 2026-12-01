extends Control
## Root layout: drop machine (left), tower (top right), backpack (right). Owns the run's Session
## and hands it to the machine, so the right-side counter and DropMachine.coins are one total.

var session: Session = Session.new()

@onready var _coins_label: Label = $Coins  # TODO(design): final counter placement/style in the right column


func _ready() -> void:
	($Machine/SubViewport/DropMachine as DropMachine).session = session
	session.coins_changed.connect(_show_coins)
	_show_coins(session.coins)


func _show_coins(coins: int) -> void:
	_coins_label.text = "Coins %d" % coins
