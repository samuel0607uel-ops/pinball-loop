class_name TowerLoop
extends Node2D
## Tower loop window (top right, 320x108). A cloaked hero in a stone shaft cycles two states:
##   DWELL: on a level. The shaft is still; the hero crosses it diagonally (back and forth on
##          successive levels), always fully inside the shaft and the frame.
##   CLIMB: short transition to the next level. The hero stays put, climbs hand over hand, and
##          the shaft scrolls down (repeating every loop_length px). Then DWELL again.
## Timer-driven from data/tower.json until combat exists. Placeholder art, all drawn in one _draw,
## including the 3 px gold frame. SIZE must match the Tower SubViewport in main.tscn.
## TODO(design): real hero/shaft art; what ends a level (waves/kills instead of a timer).

enum Phase { DWELL, CLIMB }

const CONFIG := "res://data/tower.json"
const SIZE := Vector2(320, 108)
const FRAME := 3.0  # gold frame thickness, px
const EMBER_HEIGHT := 30.0  # bottom glow, px
const BRICK := Vector2(16, 8)
const SHAFT_LEFT := 104.0
const SHAFT_RIGHT := 216.0
const CLIMBER := Vector2(160, 65)  # center of the hero's crossing (waist); the chain hangs here
## Everything _draw_climber paints, relative to the hero's waist (sword, raised hand, bob, line widths).
const HERO_EXTENT := Rect2(-9, -21, 17, 34)

const MORTAR := Color(0.05, 0.05, 0.07)
const WALL_BRICK := Color(0.2, 0.19, 0.22)
const BACK_BRICK := Color(0.1, 0.1, 0.13)
const MOSS := Color(0.2, 0.32, 0.18)
const TEAL := Color(0.3, 0.9, 0.85)
const EMBER := Color(0.95, 0.45, 0.12)
const GOLD := Color(0.66, 0.5, 0.22)
const GOLD_DARK := Color(0.3, 0.22, 0.1)
const CHAIN := Color(0.45, 0.45, 0.5)
const CLOAK := Color(0.16, 0.24, 0.3)
const HOOD := Color(0.12, 0.16, 0.2)
const STEEL := Color(0.72, 0.76, 0.8)

var phase: Phase = Phase.DWELL
## Seconds into the current phase.
var phase_time: float = 0.0
## Levels reached so far (climbs finished).
var level: int = 0
## Total px climbed since start. Only grows during CLIMB; the view loops on it.
var climbed: float = 0.0
var cfg: Dictionary

## Ends of the dwell diagonal: lower-left and upper-right, clamped so the hero stays in view.
var _from: Vector2
var _to: Vector2


func _ready() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	cfg = data if data is Dictionary else {}
	if cfg.is_empty():
		push_error("Can't read %s as a JSON object" % CONFIG)
		return
	var half := Vector2(float(cfg.cross[0]), -float(cfg.cross[1])) * 0.5
	var safe: Rect2 = hero_bounds().grow_individual(HERO_EXTENT.position.x, HERO_EXTENT.position.y,
			-HERO_EXTENT.end.x, -HERO_EXTENT.end.y)
	_from = (CLIMBER - half).clamp(safe.position, safe.end).round()
	_to = (CLIMBER + half).clamp(safe.position, safe.end).round()


func _process(delta: float) -> void:
	advance(delta)


## Run the dwell/climb cycle for dt seconds (any size; crosses phase ends exactly).
## Public so tests can drive it without frames.
func advance(dt: float) -> void:
	while dt > 0.0:
		var left: float = maxf(_phase_length() - phase_time, 0.0)
		var step: float = minf(dt, left)
		if phase == Phase.CLIMB:
			climbed += float(cfg.climb_speed) * step
		dt -= step
		if step < left:
			phase_time += step
		else:
			phase_time = 0.0
			if phase == Phase.CLIMB:
				level += 1
			phase = Phase.CLIMB if phase == Phase.DWELL else Phase.DWELL
	queue_redraw()


## Where the hero's waist is now, in whole pixels. Moves only during DWELL.
func hero_pos() -> Vector2:
	var t: float = phase_time / _phase_length() if phase == Phase.DWELL else 1.0
	if level % 2 == 1:  # walk the diagonal back the other way on odd levels
		t = 1.0 - t
	return _from.lerp(_to, t).round()


## The area the whole hero sprite must stay in: the shaft, inside the gold frame.
func hero_bounds() -> Rect2:
	return Rect2(SHAFT_LEFT, FRAME, SHAFT_RIGHT - SHAFT_LEFT, SIZE.y - 2 * FRAME)


func _phase_length() -> float:
	return maxf(float(cfg.dwell_time if phase == Phase.DWELL else cfg.climb_time), 0.01)


## How far (px, 0..loop_length) the current loop has scrolled. Whole pixels keep the art crisp.
func loop_offset() -> int:
	return int(climbed) % int(cfg.loop_length)


## 0..1 through the climber's current hand-over-hand step.
func step_phase() -> float:
	return fmod(climbed, float(cfg.step_length)) / float(cfg.step_length)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), MORTAR)
	var loop: int = cfg.loop_length
	var off: int = loop_offset()
	var top: int = off - loop
	while top < SIZE.y:
		_draw_stretch(float(top))
		top += loop

	# Shadowed shaft edges, the chain, and the climber.
	draw_rect(Rect2(SHAFT_LEFT, 0, 3, SIZE.y), Color(0, 0, 0, 0.5))
	draw_rect(Rect2(SHAFT_RIGHT - 3, 0, 3, SIZE.y), Color(0, 0, 0, 0.5))
	var y: float = float(off % 6) - 6.0
	while y < SIZE.y:
		draw_rect(Rect2(CLIMBER.x - 1, y, 2, 4), CHAIN)
		y += 6.0
	_draw_climber()

	# Ember glow rising from below, then the frame.
	var glow: float = SIZE.y - EMBER_HEIGHT
	draw_polygon(PackedVector2Array([Vector2(0, glow), Vector2(SIZE.x, glow), SIZE, Vector2(0, SIZE.y)]),
			PackedColorArray([Color(EMBER, 0.0), Color(EMBER, 0.0), Color(EMBER, 0.3), Color(EMBER, 0.3)]))
	for r: Rect2 in [Rect2(0, 0, SIZE.x, FRAME), Rect2(0, SIZE.y - FRAME, SIZE.x, FRAME),
			Rect2(0, 0, FRAME, SIZE.y), Rect2(SIZE.x - FRAME, 0, FRAME, SIZE.y)]:
		draw_rect(r, GOLD)
	# 1 px stroke just inside the frame. Strokes are centered on the rect edge, hence the +0.5:
	# it lands on pixel FRAME on every side instead of eating the gold on the left/top.
	draw_rect(Rect2(FRAME + 0.5, FRAME + 0.5, SIZE.x - 2 * FRAME - 1, SIZE.y - 2 * FRAME - 1), GOLD_DARK, false, 1.0)


## One loop_length stretch of shaft starting at y = top: brick rows, an arch, a moss patch.
func _draw_stretch(top: float) -> void:
	var rows: int = int(float(cfg.loop_length) / BRICK.y)
	for row: int in rows:
		var y: float = top + row * BRICK.y
		if y + BRICK.y < 0 or y > SIZE.y:
			continue
		var x: float = -BRICK.x * 0.5 * (row % 2)
		while x < SIZE.x:
			var mid: float = x + BRICK.x * 0.5
			var color: Color = BACK_BRICK if mid > SHAFT_LEFT and mid < SHAFT_RIGHT else WALL_BRICK
			draw_rect(Rect2(x, y, BRICK.x - 1, BRICK.y - 1), color)
			x += BRICK.x

	# A dark arch on the back wall with a teal glow inside; the climber passes in front of it.
	var arch := Vector2(CLIMBER.x, top + 30)
	draw_rect(Rect2(arch.x - 16, arch.y, 32, 28), MORTAR)
	draw_circle(arch, 16, MORTAR)
	draw_circle(arch + Vector2(0, 8), 10, Color(TEAL, 0.18))
	draw_arc(arch, 17, PI, TAU, 16, WALL_BRICK, 2.0)
	draw_rect(Rect2(arch.x - 18, arch.y, 2, 28), WALL_BRICK)
	draw_rect(Rect2(arch.x + 16, arch.y, 2, 28), WALL_BRICK)

	# Moss hanging off the left wall, then the right, so the loop has something to track.
	for i: int in 5:
		draw_rect(Rect2(SHAFT_LEFT - 10 + i * 2, top + 6, 2, 6 + (i * 7) % 9), MOSS)
		draw_rect(Rect2(SHAFT_RIGHT + i * 2, top + 60, 2, 5 + (i * 5) % 8), MOSS)


func _draw_climber() -> void:
	var p := hero_pos() + Vector2(0, -1 if step_phase() < 0.5 else 0)
	var up: float = -1.0 if step_phase() < 0.5 else 1.0  # which hand/foot is high this half-step
	# Sword on the back, glowing teal edge.
	draw_line(p + Vector2(-7, -15), p + Vector2(6, 4), Color(TEAL, 0.4), 3.0)
	draw_line(p + Vector2(-7, -15), p + Vector2(6, 4), STEEL, 1.0)
	draw_line(p + Vector2(-8, -11), p + Vector2(-4, -13), GOLD, 1.0)
	# Cloak and hood (seen from behind).
	draw_colored_polygon(PackedVector2Array([p + Vector2(-4, -8), p + Vector2(4, -8), p + Vector2(6, 6), p + Vector2(-6, 6)]), CLOAK)
	draw_circle(p + Vector2(0, -11), 3.5, HOOD)
	# Arms and legs on top, hand over hand: one hand high while the other pulls.
	var limb: Color = CLOAK.lightened(0.35)
	draw_line(p + Vector2(-4, -7), p + Vector2(-3, -15 + 4 * up), limb, 2.0)
	draw_line(p + Vector2(4, -7), p + Vector2(3, -15 - 4 * up), limb, 2.0)
	draw_line(p + Vector2(-2, 5), p + Vector2(-3, 10 - 2 * up), limb, 2.0)
	draw_line(p + Vector2(2, 5), p + Vector2(3, 10 + 2 * up), limb, 2.0)
