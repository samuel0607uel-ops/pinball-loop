extends Area2D
## Plunger: this Area2D covers the bottom of the launch lane. Hold "launch" to pull back,
## release to fire every ball inside. A velocity impulse (not a moving body) so the same
## pull always gives the same shot: skill plunges stay repeatable.
## Node origin = top of the plunger rod (the lane floor the ball rests on).

## px/s at a quick tap. Too weak to reach the arc: the ball falls back for another try.
@export var min_speed: float = 500.0
## px/s at full pull. Loops the ball over the top arc into the playfield.
@export var max_speed: float = 1300.0
## Seconds of holding to reach full pull.
@export var charge_time: float = 0.7
## Visual rod travel in px at full pull.
@export var pull_px: float = 10.0
@export var color: Color = Color(0.7, 0.7, 0.75)

var _charge: float = 0.0  # 0..1


func _physics_process(delta: float) -> void:
	if Input.is_action_pressed(&"launch"):
		_charge = minf(_charge + delta / charge_time, 1.0)
	elif _charge > 0.0:
		var speed: float = lerpf(min_speed, max_speed, _charge)
		for body: Node2D in get_overlapping_bodies():
			var ball := body as RigidBody2D
			if ball:
				ball.apply_central_impulse(Vector2.UP * speed * ball.mass)
		_charge = 0.0
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-7.0, 1.0 + _charge * pull_px, 14.0, 20.0), color.lerp(Color.ORANGE_RED, _charge))
