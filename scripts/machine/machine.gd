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
## Overflow swarm stand-in: balls refused at the cap, held in one cluster drawn by the injector
## (data/machine.json "swarm"). Lives outside the sim, so it never counts against sim.max_balls.
## Every refused drop joins it; only the drain stand-in (swarm.drain, off in data) takes balls out.
## The pay stand-in (swarm.pay, off in data) pays coins while it holds; the collide stand-in
## (swarm.collide, off in data) bounces live balls off it while it holds. Session-only, not saved.
## TODO(design): real swarm rules: pay amount/rate, move, collide, merge/split; budgets.
var swarm: int = 0
## Where the swarm cluster draws: starts at the data home (swarm.x, swarm.y); only the move stand-in
## (swarm.move, off in data) shifts it. Session-only, not saved. Drain still re-enters at the data home.
var swarm_at: Vector2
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
	# Overflow-swarm collide stand-in (swarm.collide, off in data): while the swarm holds balls, live balls that
	# overlap one swarm.collide_radius circle at swarm_at bounce off it like a peg, right after the step. Live balls
	# only: swarm, overflow, coins and swarm_at are untouched (no absorb, merge, payout or knockback).
	# TODO(design): real shape, radius, bounce, what else it hits, knockback; collide with move/pay/drain and the rest.
	# ponytail: GDBallSim-only hook (cast), add it to BallSim when a second sim port needs it.
	if swarm > 0 and bool(cfg.swarm.collide):
		(sim as GDBallSim).bounce_off(swarm_at, cfg.swarm.collide_radius)
	for hole: int in sim.take_landed():
		if hole < 0:
			recycled += 1
		else:
			hole_hits[hole] += 1
			session.coins += session.upgrades.payout(_rewards[hole])
	# Overflow-swarm drain stand-in (swarm.drain, off in data): once landings free room under the cap, one
	# held ball per tick re-enters at the cluster as a zero-charge pull. A plain spawn, not drop(): a full sim
	# just leaves it held (no new overflow), and overflow stays the lifetime refusal count.
	# TODO(design): real drain rate, re-entry spot and speed; drain with fusion/split/magnetism/type reactions.
	if swarm > 0 and bool(cfg.swarm.drain) \
			and sim.spawn(Vector2(cfg.swarm.x, cfg.swarm.y), Vector2(0.0, cfg.injector.min_speed)):
		swarm -= 1
	# Overflow-swarm pay stand-in (swarm.pay, off in data): while the swarm holds balls, each tick adds a raw
	# swarm.pay_coins (no hole reward, no upgrades). Swarm, overflow and the sim are untouched.
	# TODO(design): real amount, rate, scaling with how many are held, upgrades; pay together with drain.
	if swarm > 0 and bool(cfg.swarm.pay):
		session.coins += int(cfg.swarm.pay_coins)
	# Overflow-swarm move stand-in (swarm.move, off in data): while the swarm holds balls, the drawn cluster
	# drifts by (vx, vy) px/s, clamped so swarm_rect() stays inside the machine box. Draw position only: swarm,
	# overflow, coins and the sim are untouched. An empty swarm stops where it is (no reset home).
	# TODO(design): real speed, path, bounds (wrap/bounce/clamp/steer), empty-swarm reset; move with drain/pay.
	if swarm > 0 and bool(cfg.swarm.move):
		var sr: Rect2 = swarm_rect()
		var lo: Vector2 = swarm_at + Vector2(cfg.box.left, cfg.box.top) - sr.position
		var hi: Vector2 = swarm_at + Vector2(cfg.box.right, cfg.holes.floor) - sr.end
		swarm_at = (swarm_at + Vector2(cfg.swarm.vx, cfg.swarm.vy) * _dt).clamp(lo, hi)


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

	# Hole payouts under each hole (with bought upgrades).
	var w: float = (right - left) / int(holes.count)
	for k: int in _rewards.size():
		draw_string(ThemeDB.fallback_font, Vector2(left + k * w, floor_y + 12.0), str(session.upgrades.payout(_rewards[k])),
				HORIZONTAL_ALIGNMENT_CENTER, w, 8, TEXT_COLOR)

	var r: float = cfg.sim.ball_radius
	var color: Color = ball_color()
	# Particle stand-in (particles.enabled, off in data): every live ball in one instanced draw instead of a
	# draw_circle each; same spots, radius and tint. Draw only. TODO(design): real look, batching method, budgets.
	if bool(cfg.particles.enabled):
		draw_multimesh(_fill_ball_batch(r, color), null)
	else:
		for p: Vector2 in sim.positions():
			draw_circle(p, r, color)

	# Overflow swarm stand-in: up to 7 hex-packed dim balls, and how many it holds under them.
	# TODO(design): placement and look.
	if swarm > 0:
		for k: int in mini(swarm, 7):
			var off: Vector2 = Vector2.ZERO if k == 0 else Vector2.from_angle(k * TAU / 6.0) * 2.0 * r
			draw_circle(swarm_at + off, r, color.darkened(0.4))
		var sr: Rect2 = swarm_rect()
		draw_string(ThemeDB.fallback_font, Vector2(sr.position.x, sr.end.y - 2.0), "+%d" % swarm,
				HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 8, TEXT_COLOR)


## Where the swarm stand-in draws, in machine-panel px: the cluster (center ball + one ring)
## plus one 8 px count line under it, wide enough for "+9999".
func swarm_rect() -> Rect2:
	var e: float = 3.0 * float(cfg.sim.ball_radius)
	var w: float = maxf(2.0 * e, 40.0)
	return Rect2(swarm_at.x - w / 2.0, swarm_at.y - e, w, 2.0 * e + 10.0)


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
