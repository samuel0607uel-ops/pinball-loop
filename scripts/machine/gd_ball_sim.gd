class_name GDBallSim
extends BallSim
## GDScript BallSim. Plain-data hot loop over packed arrays:
## - semi-implicit Euler at a fixed dt, linear damping, hard speed cap
## - box walls are half-planes (infinitely thick: nothing thin to tunnel through)
## - static circles (pegs, divider pieces) bucketed once into a uniform grid
## - ball-vs-ball through a grid rebuilt every step (equal masses, so mass cancels out), 3x3 cells around each
##   ball; with cfg.distant_collisions.enabled (stand-in, off in data) only its own cell, cross-cell pairs skipped;
##   with cfg.fusion.enabled (stand-in, off in data) touching balls fuse into one instead of bouncing
## - with cfg.split.enabled (stand-in, off in data) a ball's first static-circle bounce splits it in two
## - with cfg.magnetism.enabled (stand-in, off in data) live balls within range pull on each other
## - every ball carries a placeholder type; with cfg.type_reactions.enabled (stand-in, off in data)
##   two touching balls of different types consume each other instead of bouncing
## - bounce_off(): one extra moving circle outside the static grid (overflow-swarm collide stand-in)
## - pooled storage: live balls are slots 0.._n-1 of the per-ball arrays; a removed ball's slot stays allocated
##   and the next spawn reuses it, so the arrays only grow to the live high-water mark (never past max_balls)
## No tunneling by construction as long as max_speed * dt < ball_radius + smallest circle
## radius; tests/test_machine.gd asserts that against data/machine.json.

## Ball-vs-static bounces since setup. Debug/tests: does a drop actually rattle?
var static_bounces: int = 0
## Ball-to-ball fusions (data/machine.json "fusion" stand-in): each one removed one live ball.
var fusions: int = 0
## Ball-to-ball splits (data/machine.json "split" stand-in): each one added one live ball.
var splits: int = 0
## Ball-to-ball type reactions (data/machine.json "type_reactions" stand-in): each one removed two live balls.
var reactions: int = 0

var _n: int = 0  # live balls; per-ball array slots _n.. are pooled (dead, reused by the next spawn)
var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _landed := PackedInt32Array()
var _rng := RandomNumberGenerator.new()

var _gravity: float
var _damp: float
var _max_speed: float
var _max_balls: int
var _r: float
var _ball_bounce: float
var _ball_collisions: bool
var _peg_bounce: float
var _peg_keep: float  # 1 - friction: tangential speed kept per bounce
var _wall_bounce: float
var _wall_keep: float
var _rest_on_peg: bool
var _unstick: float
var _fuse: bool
var _blend: float
var _dead := PackedByteArray()  # per-step: balls fused into a lower index, removed after the pass
var _split: bool
var _kick: float
var _was_split := PackedByteArray()  # per ball, kept in step with _pos: 1 = already split (never again)
var _magnet: bool
var _magnet_range: float
var _magnet_strength: float
var _react: bool
var _default_type: int
var _type := PackedInt32Array()  # per ball, kept in step with _pos: placeholder type
var _own_cell: bool  # distant-collision stand-in: ball-vs-ball walks only each ball's own grid cell

var _min_x: float  # box walls, already pulled in by the ball radius
var _max_x: float
var _min_y: float
var _floor_y: float
var _hole_left: float
var _hole_w: float
var _holes: int

var _sc_pos: PackedVector2Array
var _sc_rad: PackedFloat32Array
var _cell: float  # one cell size (ball diameter) for both grids
var _gw: int
var _gh: int
# Static grid, CSR: circles a ball centered in cell c can touch are
# _cell_items[_cell_start[c] .. _cell_start[c + 1]].
var _cell_start := PackedInt32Array()
var _cell_items := PackedInt32Array()
# Ball grid: per-cell linked lists in flat arrays.
var _head := PackedInt32Array()
var _next := PackedInt32Array()


func setup(cfg: Dictionary, circle_pos: PackedVector2Array, circle_rad: PackedFloat32Array) -> void:
	var s: Dictionary = cfg.sim
	var box: Dictionary = cfg.box
	var holes: Dictionary = cfg.holes
	_gravity = s.gravity
	_damp = s.linear_damp
	_max_speed = s.max_speed
	_max_balls = s.max_balls
	_r = s.ball_radius
	_ball_bounce = s.ball_bounce
	_ball_collisions = s.ball_collisions
	_peg_bounce = s.peg_bounce
	_peg_keep = 1.0 - float(s.peg_friction)
	_wall_bounce = s.wall_bounce
	_wall_keep = 1.0 - float(s.wall_friction)
	_rest_on_peg = s.rest_on_peg
	_unstick = s.unstick_speed
	# TODO(design): ball-to-ball fusion stand-in (off in data). Real recipes, results and caps are undecided.
	_fuse = cfg.fusion.enabled
	_blend = cfg.fusion.blend
	# TODO(design): ball-to-ball split stand-in (off in data). Real triggers, results, caps and chain rules are undecided.
	_split = cfg.split.enabled
	_kick = cfg.split.kick
	# TODO(design): ball-to-ball magnetism stand-in (off in data). Real range, strength, falloff, which balls
	# are magnetic, and magnetism together with fusion or split are undecided.
	_magnet = cfg.magnetism.enabled
	_magnet_range = cfg.magnetism.range
	_magnet_strength = cfg.magnetism.strength
	# TODO(design): ball-to-ball type-reaction stand-in (off in data). The real type chart, which types react,
	# what a reaction becomes (explode, transmute, leftover ball, payout), caps, visuals, and type reactions
	# together with fusion, split or magnetism are undecided. Placeholder rule: different types consume each other.
	_react = cfg.type_reactions.enabled
	_default_type = cfg.type_reactions.default_type
	# TODO(design): simplified distant-collision stand-in (off in data; off when the block is missing). The real
	# distance rule, coarseness, whether pegs or magnetism are included, budgets, and combos are undecided.
	_own_cell = (cfg.get("distant_collisions", {}) as Dictionary).get("enabled", false)
	_rng.seed = int(cfg.seed)

	_min_x = float(box.left) + _r
	_max_x = float(box.right) - _r
	_min_y = float(box.top) + _r
	_floor_y = holes.floor
	_holes = holes.count
	_hole_left = box.left
	_hole_w = (float(box.right) - float(box.left)) / _holes

	_sc_pos = circle_pos
	_sc_rad = circle_rad
	_cell = 2.0 * _r
	_gw = int((float(box.right) + _cell) / _cell) + 1
	_gh = int((_floor_y + _cell) / _cell) + 1
	_head.resize(_gw * _gh)

	# Bucket every circle into each cell its (radius + ball radius) box overlaps, so a ball
	# only checks the one cell its center is in.
	var buckets: Array[Array] = []
	buckets.resize(_gw * _gh)
	for c: int in buckets.size():
		buckets[c] = []
	for i: int in circle_pos.size():
		var p: Vector2 = circle_pos[i]
		var reach: float = circle_rad[i] + _r
		for gy: int in range(_cy(p.y - reach), _cy(p.y + reach) + 1):
			for gx: int in range(_cx(p.x - reach), _cx(p.x + reach) + 1):
				buckets[gy * _gw + gx].append(i)
	_cell_start.resize(buckets.size() + 1)
	_cell_items.clear()
	for c: int in buckets.size():
		_cell_start[c] = _cell_items.size()
		for i: int in buckets[c]:
			_cell_items.append(i)
	_cell_start[buckets.size()] = _cell_items.size()


## type: placeholder ball type; below 0 = cfg.type_reactions.default_type (every lever drop).
func spawn(pos: Vector2, vel: Vector2, type: int = -1) -> bool:
	if _n >= _max_balls:
		return false
	_put(pos, vel, 0, _default_type if type < 0 else type)
	return true


func count() -> int:
	return _n


func positions() -> PackedVector2Array:
	return _pos.slice(0, _n)


func velocities() -> PackedVector2Array:
	return _vel.slice(0, _n)


## Live ball placeholder types, in step with positions(). Read-only use (tests).
func types() -> PackedInt32Array:
	return _type.slice(0, _n)


## Per-ball slots allocated, live plus pooled: the live high-water mark, never shrunk. Tests/debug readout.
## TODO(design): a reserved pool size (pre-sizing) and performance budgets are undecided; it only grows to need.
func capacity() -> int:
	return _pos.size()


func take_landed() -> PackedInt32Array:
	var out: PackedInt32Array = _landed
	_landed = PackedInt32Array()
	return out


func step(dt: float) -> void:
	var g: float = _gravity * dt
	var keep: float = maxf(0.0, 1.0 - _damp * dt)
	var vmax2: float = _max_speed * _max_speed
	var r: float = _r
	var inv: float = 1.0 / _cell  # grid lookups are inlined: script calls dominate at 1000 balls
	var gw1: int = _gw - 1
	var gh1: int = _gh - 1
	var born_p := PackedVector2Array()  # split stand-in: new balls join after the pass, so none moves twice
	var born_v := PackedVector2Array()
	var born_t := PackedInt32Array()  # a split half keeps its parent's type
	if _magnet:
		_magnetize(dt)
	var i: int = 0
	while i < _n:
		var p: Vector2 = _pos[i]
		var v: Vector2 = _vel[i]
		v.y += g
		v *= keep
		var sp2: float = v.length_squared()
		if sp2 > vmax2:
			v *= _max_speed / sqrt(sp2)
		p += v * dt

		if p.x < _min_x:
			p.x = _min_x
			if v.x < 0.0:
				v.x *= -_wall_bounce
				v.y *= _wall_keep
		elif p.x > _max_x:
			p.x = _max_x
			if v.x > 0.0:
				v.x *= -_wall_bounce
				v.y *= _wall_keep
		if p.y < _min_y:
			p.y = _min_y
			if v.y < 0.0:
				v.y *= -_wall_bounce
				v.x *= _wall_keep

		var c: int = clampi(int(p.y * inv), 0, gh1) * _gw + clampi(int(p.x * inv), 0, gw1)
		var bounced: bool = false
		for k: int in range(_cell_start[c], _cell_start[c + 1]):
			var s: int = _cell_items[k]
			var d: Vector2 = p - _sc_pos[s]
			var rr: float = r + _sc_rad[s]
			var d2: float = d.length_squared()
			if d2 >= rr * rr or d2 == 0.0:
				continue
			var dist: float = sqrt(d2)
			var n: Vector2 = d / dist
			p += n * (rr - dist)
			var vn: float = v.dot(n)
			if vn < 0.0:
				static_bounces += 1
				bounced = true
				v = (v - n * vn) * _peg_keep - n * (vn * _peg_bounce)
			# TODO(design): may a ball rest on a peg? With rest_on_peg off, a ball parked on
			# top of a circle is rolled off sideways so the field never jams.
			if not _rest_on_peg and n.y < -0.7 and absf(v.x) < _unstick:
				var side: float = signf(n.x) if n.x != 0.0 else (1.0 if _rng.randi() % 2 == 0 else -1.0)
				v.x = side * _unstick

		var hole: int = -2
		if p.y >= _floor_y:
			hole = clampi(int((p.x - _hole_left) / _hole_w), 0, _holes - 1)
		elif not p.is_finite() or not v.is_finite():
			hole = -1  # broken ball: recycle it, the session carries on
		if hole != -2:
			_landed.append(hole)
			_remove(i)
			continue
		# Split stand-in: a live ball that just bounced, never split before, with room under the cap.
		# At the cap the split is refused and the ball goes on untouched (it may split at a later bounce).
		if _split and bounced and _was_split[i] == 0 and _n + born_p.size() < _max_balls:
			var kick := Vector2(_kick, 0.0)
			born_p.append(p)
			born_v.append(v + kick)
			born_t.append(_type[i])
			v -= kick
			_was_split[i] = 1
		_pos[i] = p
		_vel[i] = v
		i += 1
	for k: int in born_p.size():
		_put(born_p[k], born_v[k], 1, born_t[k])
	splits += born_p.size()

	if _ball_collisions:
		_collide_balls()


func _collide_balls() -> void:
	var n: int = _n
	if n < 2:
		return
	_bucket_balls()
	var inv: float = 1.0 / _cell
	var gw1: int = _gw - 1
	var gh1: int = _gh - 1
	var d_min: float = 2.0 * _r
	var d_min2: float = d_min * d_min
	var half_e: float = (1.0 + _ball_bounce) * 0.5
	# Distant-collision stand-in: reach 0 = own cell only, so a pair overlapping across a cell edge is skipped.
	# ponytail: approximation, balls may sit inside each other near cell edges; real rule TODO(design).
	var reach: int = 0 if _own_cell else 1
	var fused: int = 0
	var reacted: int = 0
	var kill: bool = _fuse or _react
	if kill:
		_dead.resize(n)
		_dead.fill(0)
	for i: int in n:
		if kill and _dead[i] != 0:
			continue
		var p: Vector2 = _pos[i]
		var cx: int = clampi(int(p.x * inv), 0, gw1)
		var cy: int = clampi(int(p.y * inv), 0, gh1)
		for gy: int in range(maxi(cy - reach, 0), mini(cy + reach + 1, _gh)):
			for gx: int in range(maxi(cx - reach, 0), mini(cx + reach + 1, _gw)):
				var j: int = _head[gy * _gw + gx]
				while j != -1:
					if j > i:
						var d: Vector2 = _pos[j] - p
						var d2: float = d.length_squared()
						if d2 < d_min2 and _fuse:
							if _dead[j] == 0:  # i keeps the slot; j goes when the pass ends
								p = p.lerp(_pos[j], _blend)
								_vel[i] = _vel[i].lerp(_vel[j], _blend)
								_dead[j] = 1
								fused += 1
						elif d2 < d_min2 and _react and (_type[i] != _type[j] or _dead[i] != 0 or _dead[j] != 0):
							# Type-reaction stand-in: a different-type pair is consumed; a ball already
							# consumed this pass touches nothing more. TODO(design): what it becomes.
							if _dead[i] == 0 and _dead[j] == 0:
								_dead[i] = 1
								_dead[j] = 1
								reacted += 1
						elif d2 < d_min2 and d2 > 0.0:
							var dist: float = sqrt(d2)
							var nrm: Vector2 = d / dist
							var push: Vector2 = nrm * ((d_min - dist) * 0.5)
							p -= push
							_pos[j] += push
							var rel: float = (_vel[j] - _vel[i]).dot(nrm)
							if rel < 0.0:
								var imp: Vector2 = nrm * (rel * half_e)
								_vel[i] += imp
								_vel[j] -= imp
					j = _next[j]
		_pos[i] = p
	if fused == 0 and reacted == 0:
		return
	fusions += fused
	reactions += reacted
	for k: int in range(n - 1, -1, -1):  # back to front, so the swapped-in last ball is always live
		if _dead[k] != 0:
			_remove(k)


## Overflow-swarm collide stand-in (swarm.collide, off in data): one circle that is not in the static grid,
## because it follows DropMachine.swarm_at. Every live ball overlapping it is pushed out and bounced with the
## peg feel (peg_bounce / peg_friction, and the rest_on_peg roll-off). Live position and velocity only: no
## spawn, landing or split, and not counted in static_bounces. DropMachine calls it right after step(), so
## it holds while max_speed * dt < ball_radius + radius.
## TODO(design): real collide shape, radius, bounce, what else it hits, cluster knockback.
func bounce_off(center: Vector2, radius: float) -> void:
	var rr: float = _r + radius
	for i: int in _n:
		var d: Vector2 = _pos[i] - center
		var d2: float = d.length_squared()
		if d2 >= rr * rr or d2 == 0.0:
			continue
		var dist: float = sqrt(d2)
		var n: Vector2 = d / dist
		var v: Vector2 = _vel[i]
		_pos[i] += n * (rr - dist)
		var vn: float = v.dot(n)
		if vn < 0.0:
			v = (v - n * vn) * _peg_keep - n * (vn * _peg_bounce)
		if not _rest_on_peg and n.y < -0.7 and absf(v.x) < _unstick:
			v.x = (signf(n.x) if n.x != 0.0 else (1.0 if _rng.randi() % 2 == 0 else -1.0)) * _unstick
		_vel[i] = v


## Magnetism stand-in: every pair of live balls closer than range (center to center) gets strength px/s^2
## toward each other, equal and opposite, from start-of-step positions. Velocity only: no spawn, fuse or split.
## ponytail: scans (2k+1)^2 ball cells, k = ceil(range / cell); fine for small counts, revisit before
## it runs at the cap (shorter range, coarser grid, or the native port).
func _magnetize(dt: float) -> void:
	var n: int = _n
	if n < 2:
		return
	_bucket_balls()
	var inv: float = 1.0 / _cell
	var reach: int = ceili(_magnet_range * inv)
	var r2: float = _magnet_range * _magnet_range
	var dv: float = _magnet_strength * dt
	for i: int in n:
		var p: Vector2 = _pos[i]
		var cx: int = clampi(int(p.x * inv), 0, _gw - 1)
		var cy: int = clampi(int(p.y * inv), 0, _gh - 1)
		for gy: int in range(maxi(cy - reach, 0), mini(cy + reach + 1, _gh)):
			for gx: int in range(maxi(cx - reach, 0), mini(cx + reach + 1, _gw)):
				var j: int = _head[gy * _gw + gx]
				while j != -1:
					if j > i:
						var d: Vector2 = _pos[j] - p
						var d2: float = d.length_squared()
						if d2 < r2 and d2 > 0.0:
							var pull: Vector2 = d * (dv / sqrt(d2))
							_vel[i] += pull
							_vel[j] -= pull
					j = _next[j]


## Ball grid: per-cell linked lists of live balls at their current positions.
func _bucket_balls() -> void:
	var n: int = _n
	_head.fill(-1)
	_next.resize(n)
	var inv: float = 1.0 / _cell
	var gw1: int = _gw - 1
	var gh1: int = _gh - 1
	for i: int in n:
		var q: Vector2 = _pos[i]
		var c: int = clampi(int(q.y * inv), 0, gh1) * _gw + clampi(int(q.x * inv), 0, gw1)
		_next[i] = _head[c]
		_head[c] = i


## Makes slot _n a live ball, every per-ball field written so nothing carries over from the slot's last
## occupant. Reuses a pooled slot; appends only past the high-water mark.
func _put(pos: Vector2, vel: Vector2, was_split: int, type: int) -> void:
	if _n == _pos.size():
		_pos.append(pos)
		_vel.append(vel)
		_was_split.append(was_split)
		_type.append(type)
	else:
		_pos[_n] = pos
		_vel[_n] = vel
		_was_split[_n] = was_split
		_type[_n] = type
	_n += 1


## Removes live ball i: the last live ball moves into its slot, and that last slot goes back to the pool
## (left allocated, not shrunk).
func _remove(i: int) -> void:
	_n -= 1
	_pos[i] = _pos[_n]
	_vel[i] = _vel[_n]
	_was_split[i] = _was_split[_n]
	_type[i] = _type[_n]


func _cx(x: float) -> int:
	return clampi(int(x / _cell), 0, _gw - 1)


func _cy(y: float) -> int:
	return clampi(int(y / _cell), 0, _gh - 1)
