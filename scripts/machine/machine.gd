class_name DropMachine
extends Node2D
## Drop machine (left panel). Hold "drop" to pull the lever, release to inject a ball at the
## top; it rattles down the peg field into one of the holes, which pays placeholder coins.
## Balls live only in BallSim and are drawn in this node's single _draw: no node per ball.
## All numbers come from data/machine.json and data/hole_rewards.json.

const CONFIG := "res://data/machine.json"
const REWARDS := "res://data/hole_rewards.json"
const WALL_COLOR := Color(0.35, 0.38, 0.5)
const PEG_COLOR := Color(0.75, 0.78, 0.9)
const BALL_COLOR := Color(1.0, 0.85, 0.4)
const TEXT_COLOR := Color(0.9, 0.9, 0.7)
const ABILITY_COLOR := Color(0.3, 0.9, 0.85)  # tower's TEAL

var sim: BallSim = GDBallSim.new()
## Session total that landings pay into. Main swaps in its shared one; standalone (tests) uses this.
var session: Session = Session.new()
## Read-through to the session total, so there is only one.
var coins: int:
	get:
		return session.coins
## Balls landed per hole since start (debug readout / tests).
var hole_hits := PackedInt32Array()
## Balls recycled without landing (non-finite). Costs nothing: the session just carries on.
var recycled: int = 0
## Drops refused because the sim was at its ball cap (lifetime count).
var overflow: int = 0
## Overflow funnel pile: balls refused at the cap, waiting in the funnel at the top of the machine (data/machine.json
## "swarm" home, "funnel"). Lives outside the sim, so it never counts against the live cap ("budget"). Every refused drop joins
## it; whenever the sim has a free slot, one waiting ball per tick drops from the funnel mouth (always on). The pay
## stand-in (swarm.pay, off in data) pays coins while it holds. Session-only, not saved.
## TODO(design): real pile rules: pay amount/rate, merge/split; budgets.
var swarm: int = 0
## Funnel mouth, where the pile draws and releases: the data home (swarm.x, swarm.y). Nothing moves it.
## TODO(design): a moving funnel (swarm.move no longer does anything).
var swarm_at: Vector2
## Funnel combo streak: balls that left the funnel since the last reset (lever drops under the cap don't count).
## Session-only, not saved.
var funnel_streak: int = 0
## Seconds left of the fade to 1x that starts when a leave empties the funnel; 0 = not fading. Session-only.
var funnel_fade: float = 0.0
## Placeholder backpack ball ability tag (Backpack.ball_ability), set by Main; "" = none (standalone).
## Its only hook is the ball tint: no physics change. TODO(design): real abilities and their sim effects.
var ball_ability: String = ""
## Particle stand-in (data/machine.json "particles", off in data): when on, _draw draws the live balls as this one
## instanced batch, refilled from sim.positions() each frame. Null until first drawn. Draw only, not saved.
var ball_batch: MultiMesh

## Read-only after _ready: data/machine.json, and the static circles (pegs, then divider pieces).
var cfg: Dictionary
var circle_pos := PackedVector2Array()
var circle_rad := PackedFloat32Array()

var _rewards := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _charge: float = 0.0
var _dt: float


func _ready() -> void:
	cfg = _load(CONFIG)
	_rewards = PackedInt32Array(_load(REWARDS).coins)
	var holes: int = cfg.holes.count
	if _rewards.size() != holes:
		push_error("hole_rewards.json has %d values for %d holes" % [_rewards.size(), holes])
		_rewards.resize(holes)
	hole_hits.resize(holes)
	_rng.seed = int(cfg.seed)
	swarm_at = Vector2(cfg.swarm.x, cfg.swarm.y)
	_dt = 1.0 / Engine.physics_ticks_per_second
	_build_circles()
	sim.setup(cfg, circle_pos, circle_rad)


func _physics_process(_delta: float) -> void:
	if Input.is_action_pressed(&"drop"):
		_charge = minf(_charge + _dt / float(cfg.injector.charge_time), 1.0)
	elif _charge > 0.0:
		drop(_charge)
		_charge = 0.0
	tick()
	queue_redraw()


## Inject one ball at the top. charge 0..1 picks the downward speed. False at the ball cap.
func drop(charge: float) -> bool:
	var inj: Dictionary = cfg.injector
	var jx: float = inj.jitter_x
	var jv: float = inj.jitter_vx
	var pos := Vector2(float(inj.x) + _rng.randf_range(-jx, jx), inj.y)
	var vel := Vector2(_rng.randf_range(-jv, jv), lerpf(inj.min_speed, inj.max_speed, charge))
	if sim.spawn(pos, vel):
		return true
	overflow += 1
	swarm += 1
	return false


## One fixed sim step plus payouts. Public so tests can run the machine faster than real time.
func tick() -> void:
	sim.step(_dt)
	# Funnel combo fade, on machine time: once it runs out the streak resets (even if the pile refilled meanwhile).
	if funnel_fade > 0.0:
		funnel_fade = move_toward(funnel_fade, 0.0, _dt)
		if funnel_fade == 0.0:
			funnel_streak = 0
	for hole: int in sim.take_landed():
		if hole < 0:
			recycled += 1
		else:
			hole_hits[hole] += 1
			session.coins += hole_payout(hole)
	# Overflow funnel release (always on): whenever the sim has a free slot, one waiting ball per tick drops from the
	# funnel mouth as a zero-charge pull, default type. A plain spawn, not drop(): a full sim just leaves it waiting
	# (no new overflow), and overflow stays the lifetime refusal count. Each leave adds to the combo streak; the leave
	# that empties the funnel starts the fade, any other leave cancels it.
	# TODO(design): real release rate, spot and speed; release/combo with fusion/split/magnetism/type reactions,
	# particles or distant collisions; a funnel collide rule (swarm.collide no longer does anything).
	if swarm > 0 and sim.spawn(swarm_at, Vector2(0.0, cfg.injector.min_speed)):
		swarm -= 1
		funnel_streak += 1
		funnel_fade = float(cfg.funnel.fade_seconds) if swarm == 0 else 0.0
	# Overflow-swarm pay stand-in (swarm.pay, off in data): while the pile holds balls, each tick adds a raw
	# swarm.pay_coins (no hole reward, no upgrades, no funnel combo). Pile, overflow and the sim are untouched.
	# TODO(design): real amount, rate, scaling with how many are held, upgrades; pay together with release.
	if swarm > 0 and bool(cfg.swarm.pay):
		session.coins += int(cfg.swarm.pay_coins)


## Funnel combo multiplier on hole payouts: 1x plus combo_amount per combo_step continuous leaves, capped at
## combo_cap (2x, locked); while fading, linear from that stepped value down to 1x.
func funnel_multiplier() -> float:
	var f: Dictionary = cfg.funnel
	var stepped: float = minf(float(f.combo_cap), 1.0 + float(f.combo_amount) * floorf(funnel_streak / float(f.combo_step)))
	return lerpf(1.0, stepped, funnel_fade / float(f.fade_seconds)) if funnel_fade > 0.0 else stepped


## What a landing in hole k pays right now: the upgraded hole reward times the funnel combo, rounded to the
## nearest coin (roundi: halves away from zero). TODO(design): other pit types (health slots) on the same multiplier.
func hole_payout(k: int) -> int:
	return roundi(session.upgrades.payout(_rewards[k]) * funnel_multiplier())


func _draw() -> void:
	var box: Dictionary = cfg.box
	var holes: Dictionary = cfg.holes
	var left: float = box.left
	var right: float = box.right
	var floor_y: float = holes.floor
	# The sim's walls are half-planes; draw them as 6 px slabs just outside the box.
	draw_rect(Rect2(left - 6.0, 0.0, 6.0, floor_y + 12.0), WALL_COLOR)
	draw_rect(Rect2(right, 0.0, 6.0, floor_y + 12.0), WALL_COLOR)
	draw_rect(Rect2(left - 6.0, float(box.top) - 6.0, right - left + 12.0, 6.0), WALL_COLOR)
	draw_rect(Rect2(left, floor_y + 4.0, right - left, 2.0), WALL_COLOR)
	for i: int in circle_pos.size():
		draw_circle(circle_pos[i], circle_rad[i], PEG_COLOR)

	# Injector funnel and lever (pulls down as it charges).
	var inj: Dictionary = cfg.injector
	var mouth := Vector2(inj.x, inj.y)
	draw_line(mouth + Vector2(-18, -10), mouth + Vector2(-7, 2), WALL_COLOR, 2.0)
	draw_line(mouth + Vector2(18, -10), mouth + Vector2(7, 2), WALL_COLOR, 2.0)
	var pivot: Vector2 = mouth + Vector2(26, -8)
	var knob: Vector2 = pivot + Vector2.from_angle(lerpf(-0.5, 1.0, _charge)) * 14.0
	draw_line(pivot, knob, PEG_COLOR, 2.0)
	draw_circle(knob, 3.0, BALL_COLOR.lerp(Color.ORANGE_RED, _charge))

	# Hole payouts under each hole: what a landing pays now (bought upgrades, funnel combo).
	var w: float = (right - left) / int(holes.count)
	for k: int in _rewards.size():
		draw_string(ThemeDB.fallback_font, Vector2(left + k * w, floor_y + 12.0), str(hole_payout(k)),
				HORIZONTAL_ALIGNMENT_CENTER, w, 8, TEXT_COLOR)

	# Overflow funnel: a placeholder V at the top (left of the injector) and, to its left (clear of the release
	# path under the mouth), how many balls are still waiting (0 when empty) over the combo multiplier while it is
	# above 1x. TODO(design): real funnel art, count and combo look.
	# Overflow-pile particle stand-in (swarm.particles, off in data): dim dots at the mouth instead of the V.
	var sr: Rect2 = swarm_rect()
	if bool(cfg.swarm.get("particles", false)):
		for p: Vector2 in swarm_burst():
			draw_circle(p, 1.5, Color(BALL_COLOR, 0.5))
	else:
		draw_line(swarm_at + Vector2(-12, -12), swarm_at + Vector2(-6, 0), WALL_COLOR, 2.0)
		draw_line(swarm_at + Vector2(12, -12), swarm_at + Vector2(6, 0), WALL_COLOR, 2.0)
	draw_string(ThemeDB.fallback_font, Vector2(sr.position.x, swarm_at.y - 4.0), str(swarm),
			HORIZONTAL_ALIGNMENT_RIGHT, 34.0, 8, TEXT_COLOR)
	var mult: float = funnel_multiplier()
	if mult > 1.0:
		draw_string(ThemeDB.fallback_font, Vector2(sr.position.x, swarm_at.y + 5.0), "x%.2f" % mult,
				HORIZONTAL_ALIGNMENT_RIGHT, 34.0, 8, ABILITY_COLOR)

	var r: float = cfg.sim.ball_radius
	var color: Color = ball_color()
	# Particle stand-in (particles.enabled, off in data): every live ball in one instanced draw instead of a
	# draw_circle each; same spots, radius and tint. Draw only. TODO(design): real look, batching method, budgets.
	if bool(cfg.particles.enabled):
		draw_multimesh(_fill_ball_batch(r, color), null)
	else:
		for p: Vector2 in sim.positions():
			draw_circle(p, r, color)


## Where the overflow funnel draws, in machine-panel px: the 24 px wide V (and its 2 px line) above the mouth, and
## left of it a 34 px column with two 8 px lines (balls left, combo multiplier) for "99999" / "x2.00". The
## swarm.particles burst (within 7.5 px of the mouth) fits inside it too.
func swarm_rect() -> Rect2:
	return Rect2(swarm_at.x - 48.0, swarm_at.y - 13.0, 61.0, 21.0)


## Overflow-pile particle stand-in (swarm.particles; off or missing in data = off): the dot centers _draw puts at the
## funnel mouth instead of the V, min(swarm.particle_cap, swarm) of them (none while empty or off), on a golden-angle
## spiral that spreads to 6 px at the cap. Draw only, session-only, not saved; not the live-ball particles block.
## TODO(design): real burst look, intensity curve, budgets; use with fusion, split, magnetism or type reactions.
func swarm_burst() -> PackedVector2Array:
	var out := PackedVector2Array()
	if not bool(cfg.swarm.get("particles", false)):
		return out
	var cap: int = int(cfg.swarm.particle_cap)
	for i: int in mini(cap, swarm):
		out.append(swarm_at + Vector2.from_angle(i * 2.39996) * 6.0 * sqrt((i + 0.5) / cap))
	return out


## Refills ball_batch (built on first use: a radius-r circle mesh) with one instance per live ball, at its sim
## position, tinted `color`. Buffer per instance: x.x, y.x, 0, origin.x, x.y, y.y, 0, origin.y, r, g, b, a.
func _fill_ball_batch(r: float, color: Color) -> MultiMesh:
	if ball_batch == null:
		var ring := PackedVector2Array()
		for k: int in 16:
			ring.append(Vector2.from_angle(k * TAU / 16.0) * r)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = ring
		arrays[Mesh.ARRAY_INDEX] = Geometry2D.triangulate_polygon(ring)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		ball_batch = MultiMesh.new()
		ball_batch.transform_format = MultiMesh.TRANSFORM_2D
		ball_batch.use_colors = true
		ball_batch.mesh = mesh
	var pos: PackedVector2Array = sim.positions()
	var buf := PackedFloat32Array()
	buf.resize(pos.size() * 12)
	for i: int in pos.size():
		var o: int = i * 12
		buf[o] = 1.0
		buf[o + 3] = pos[i].x
		buf[o + 5] = 1.0
		buf[o + 7] = pos[i].y
		buf[o + 8] = color.r
		buf[o + 9] = color.g
		buf[o + 10] = color.b
		buf[o + 11] = color.a
	if ball_batch.instance_count != pos.size():
		ball_batch.instance_count = pos.size()
	ball_batch.buffer = buf
	return ball_batch


## Ball tint: BALL_COLOR, or ABILITY_COLOR while a backpack ball ability is on.
func ball_color() -> Color:
	return BALL_COLOR if ball_ability.is_empty() else ABILITY_COLOR


## Static circles for the sim: the peg field, then each hole divider as a stack of small circles.
func _build_circles() -> void:
	var box: Dictionary = cfg.box
	var pegs: Dictionary = cfg.pegs
	var holes: Dictionary = cfg.holes
	var left: float = box.left
	var count: int = holes.count
	var w: float = (float(box.right) - left) / count
	for row: int in int(pegs.rows):
		var y: float = float(pegs.top) + row * float(pegs.row_gap)
		if row % 2 == 0:
			for k: int in range(1, count):  # over the dividers
				_add_circle(Vector2(left + k * w, y), pegs.radius)
		else:
			for k: int in count:  # over the hole centers
				_add_circle(Vector2(left + (k + 0.5) * w, y), pegs.radius)
	var dr: float = holes.divider_radius
	for k: int in range(1, count):
		var y: float = holes.top
		while y <= float(holes.floor):
			_add_circle(Vector2(left + k * w, y), dr)
			y += dr


func _add_circle(pos: Vector2, radius: float) -> void:
	circle_pos.append(pos)
	circle_rad.append(radius)


func _load(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		return data
	push_error("Can't read %s as a JSON object" % path)
	return {}
