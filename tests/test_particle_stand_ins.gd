extends SceneTree
## Headless tests for the live-ball particle stand-in (data/machine.json "particles"). Exit code 0 = pass.
##   godot --headless --path . -s tests/test_particle_stand_ins.gd
## The stand-in is off in data. Checks that need it on set it on a machine's own in-memory cfg (collide, move, pay,
## drain, fusion, split, magnetism and type reactions left at their data defaults, off). It is draw only, so the
## checks compare an off and an on machine ticked in lockstep, and read the batch after real draw frames.

const HZ := 240
## Test-only cap, set on a machine's in-memory cfg. Not a design number; never written to data.
const TEST_CAP := 6
## Refused drops pushed into the swarm in the small-cap runs.
const HELD := 3
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_swarm_collide).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.get("particles") is Dictionary and data.particles.get("enabled") == false
			and data.particles.size() == 1 and not data.sim.has("particles") and not data.swarm.has("enabled"),
			"particles not off in its own top-level block: %s" % [data.get("particles")])
	# swarm.particles is a separate overflow-pile flag (default off), not this live-ball one.
	_check(data.swarm.get("particles") == false, "swarm.particles not a separate default-off flag: %s" % [data.swarm])
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.get("drain") == false and data.swarm.get("pay") == false
			and data.swarm.get("pay_coins") == 1.0 and data.swarm.get("move") == false and data.swarm.has("vx") and data.swarm.has("vy")
			and data.swarm.get("collide") == false and data.swarm.has("collide_radius"),
			"swarm block changed: %s" % [data.swarm])
	_check(data.fusion.enabled == false and data.split.enabled == false and data.magnetism.enabled == false
			and data.type_reactions.enabled == false, "a ball-to-ball stand-in is on in data")
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Off (data default) and on, in lockstep: the seeded burst gives the same sim every tick and matches the off
	# snapshot. After each drop's ticks a real draw frame runs: off never builds the batch; on, the batch holds one
	# instance per live ball at its sim position, with today's radius and tint, down to 0 once all have landed.
	var off: DropMachine = await _machine(false)
	var on: DropMachine = await _machine(true)
	var bad: PackedStringArray = []
	var peak: int = 0
	var drawn: int = 0
	for i: int in 50:
		off.drop(float(i % 2))
		on.drop(float(i % 2))
		for _k: int in 6:
			_lockstep(off, on, bad)
			peak = maxi(peak, on.sim.count())
		await _draw_frame([off, on])
		bad.append_array(_batch_bad(on, "drop %d" % i))
		drawn = maxi(drawn, on.ball_batch.instance_count if on.ball_batch else 0)
	for _i: int in HZ * 30:
		if on.sim.count() == 0 and off.sim.count() == 0:
			break
		_lockstep(off, on, bad)
	await _draw_frame([off, on])
	bad.append_array(_batch_bad(on, "drained"))
	_check(bad.is_empty(), "particles on/off diverged or batch wrong: %s" % ", ".join(bad.slice(0, 3)))
	_check(off.ball_batch == null and off.get_child_count() == 0 and on.get_child_count() == 0,
			"off built a batch, or the stand-in added nodes (%d / %d children)" % [off.get_child_count(), on.get_child_count()])
	_check(drawn > 1 and on.ball_batch != null and on.ball_batch.instance_count == 0,
			"on: batch peaked at %d instances, ends at %s" % [drawn, on.ball_batch.instance_count if on.ball_batch else -1])
	for m: DropMachine in [off, on]:
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and sim.fusions == 0 and sim.splits == 0
				and sim.reactions == 0 and m.overflow == 0 and m.swarm == 0 and m.swarm_at == HOME and peak <= int(m.cfg.sim.max_balls),
				"particles %s, burst: holes %s, %d bounces (want %s, %d), overflow %d, swarm %d at %s, peak %d"
				% [m.cfg.particles.enabled, m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, m.overflow, m.swarm, m.swarm_at, peak])
		_check(m.coins == _landing_pay(m, PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])),
				"particles %s, burst: coins %d not from landings only" % [m.cfg.particles.enabled, m.coins])
	_check(_state(off) == _state(on), "particles changed the burst: %s / %s" % [_state(off), _state(on)])
	print("  particles on: one batch of up to %d instances tracked the seeded burst; sim, coins and swarm match off" % drawn)
	off.free()
	on.free()

	# Small cap, held swarm, off and on: pay, move and collide still do nothing under their data defaults; the funnel
	# releases every waiting ball (always on).
	for p: bool in [false, true]:
		bad.clear()
		var m: DropMachine = await _held_machine(p, bad)
		for t: int in HZ * 5:
			bad.append_array(_tick_checked(m, t))
		await _draw_frame([m])
		_check(bad.is_empty() and m.swarm == 0 and m.overflow == HELD and m.sim.count() == 0 and m.swarm_at == HOME
				and (m.ball_batch != null) == p,
				"particles %s, held swarm: swarm %d, overflow %d, %d live, at %s, batch %s; %s"
				% [p, m.swarm, m.overflow, m.sim.count(), m.swarm_at, m.ball_batch, ", ".join(bad.slice(0, 3))])
		m.free()

	# Backpack glow is still tint only with the stand-in on: same drops give the same sim, swarm and coins, and
	# the batch carries the ability color.
	var tag: String = (JSON.parse_string(FileAccess.get_file_as_string("res://data/backpack.json")) as Dictionary).effects.ball_ability
	var runs: Array = []
	for ability: String in ["", tag]:
		var m: DropMachine = await _machine(true)
		m.ball_ability = ability
		for i: int in 8:
			m.drop(float(i % 2))
			for _k: int in 6:
				m.tick()
		await _draw_frame([m])
		var want: Color = DropMachine.BALL_COLOR if ability.is_empty() else DropMachine.ABILITY_COLOR
		_check(_batch_bad(m, "glow '%s'" % ability).is_empty() and m.sim.count() > 0 and _batch_color(m, 0) == want,
				"glow '%s': batch color %s, want %s" % [ability, _batch_color(m, 0), want])
		for _i: int in HZ * 30:
			if m.sim.count() == 0:
				break
			m.tick()
		runs.append(_state(m))
		m.free()
	_check(runs[0] == runs[1], "ball ability changed the sim with particles on: %s / %s" % runs)

	# Backpack item fusion is its own rule, untouched: edge-sharing items fuse, separated ones don't.
	var bp: Backpack = (load("res://scenes/backpack.tscn") as PackedScene).instantiate()
	root.add_child(bp)
	var a: Backpack.Item = bp.place("square", Vector2i(0, 0))
	var b: Backpack.Item = bp.place("square", Vector2i(4, 0))
	_check(not bp.can_fuse(a, b) and bp.fuse(a, b) == null, "separated backpack items fused")
	bp.move(b, Vector2i(2, 0))
	var r: Backpack.Item = bp.fuse(a, b) if bp.can_fuse(a, b) else null
	_check(r != null and r.shape == "square" and r.at == Vector2i(0, 0) and bp.items == [r], "backpack fuse: %s" % [r])
	bp.free()

	# In Main, stand-in off (data default): lever balls still draw as circles (no batch), the swarm hook sits at
	# home clear of the pegs, injector and right column, and the machine gains no nodes.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var mm: DropMachine = main.get_node("Machine/SubViewport/DropMachine")
	mm.set_physics_process(false)
	_check(mm.cfg.particles.enabled == false, "Main machine has particles on")
	Input.action_press(&"drop")
	for _i: int in 30:
		mm._physics_process(0.0)
	Input.action_release(&"drop")
	mm._physics_process(0.0)
	await _draw_frame([mm])
	_check(mm.sim.count() == 1 and mm.ball_batch == null and mm.swarm == 0 and mm.swarm_at == HOME,
			"Main lever, particles off: %d live, batch %s, swarm %d at %s" % [mm.sim.count(), mm.ball_batch, mm.swarm, mm.swarm_at])

	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"tower / wave readout": (main.get_node("Tower") as Control).get_global_rect(),
		"effects readout": (main.get_node("Effects") as Control).get_global_rect(),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	var sr: Rect2 = mm.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	var inj: Dictionary = mm.cfg.injector
	var rad: float = mm.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - rad, float(inj.y) - rad, 2.0 * (float(inj.jitter_x) + rad), 2.0 * rad)
	_check(slot.encloses(hook) and sr.end.y < float(mm.cfg.pegs.top) - float(mm.cfg.pegs.radius) and not sr.intersects(spawn_band),
			"swarm hook %s off the panel %s, or covers the pegs or the injector %s" % [hook, slot, spawn_band])
	for name: String in others:
		_check(not hook.intersects(others[name]), "swarm hook %s covers %s %s" % [hook, name, others[name]])

	# Same Main, stand-in turned on in memory: the batch is drawn by DropMachine inside the machine SubViewport,
	# follows the live ball, and adds no nodes.
	mm.cfg.particles.enabled = true
	await _draw_frame([mm])
	_check(_batch_bad(mm, "Main").is_empty() and mm.ball_batch.instance_count == 1
			and mm.get_viewport() == main.get_node("Machine/SubViewport") and mm.get_child_count() == 0,
			"Main, particles on: batch %s in %s, %d children" % [mm.ball_batch, mm.get_viewport(), mm.get_child_count()])
	mm.cfg.particles.enabled = false

	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	var text: String = JSON.stringify(saved)
	_check(keys == want_keys and not text.containsn("particle") and not text.containsn("batch"), "save keys changed: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits_for_key: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits_for_key == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits_for_key])
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("particle")),
			"a particle input action exists")

	print("  particles: placeholder, off in data; on, live balls draw as one instanced batch at the sim positions; not saved")
	print("particle stand-in tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it). Particles / cap only touch its own in-memory cfg.
func _machine(particles: bool, cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.particles.enabled = particles
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops plus HELD refused drops in the swarm, ticked (checked) until every live
## ball has landed.
func _held_machine(particles: bool, bad: PackedStringArray) -> DropMachine:
	var m: DropMachine = await _machine(particles, TEST_CAP)
	for i: int in TEST_CAP + HELD:
		m.drop(0.5)
	_check(m.swarm == HELD and m.overflow == HELD and m.sim.count() == TEST_CAP,
			"held: swarm %d, overflow %d, %d live" % [m.swarm, m.overflow, m.sim.count()])
	var t: int = 0
	while m.sim.count() > 0 and t < HZ * 20:
		if t % 60 == 0:
			await _draw_frame([m])
			bad.append_array(_batch_bad(m, "held tick %d" % t))
		bad.append_array(_tick_checked(m, t))
		t += 1
	_check(m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP + HELD, "particles %s: %d live after %d ticks" % [particles, m.sim.count(), t])
	return m


## One tick of each; their live balls must stay identical.
func _lockstep(off: DropMachine, on: DropMachine, bad: PackedStringArray) -> void:
	off.tick()
	on.tick()
	if off.sim.positions() != on.sim.positions() or off.sim.velocities() != on.sim.velocities() or off.coins != on.coins:
		bad.append("lockstep: %d / %d live, coins %d / %d" % [off.sim.count(), on.sim.count(), off.coins, on.coins])


## Lets one real frame run so each machine's _draw fires.
func _draw_frame(ms: Array) -> void:
	for m: DropMachine in ms:
		m.queue_redraw()
	await process_frame
	await process_frame


## With particles on: the batch holds exactly the live balls, each at its sim position with ball_color(), and its
## circle is today's ball size. With particles off: no batch. Empty = fine.
func _batch_bad(m: DropMachine, at: String) -> PackedStringArray:
	if not bool(m.cfg.particles.enabled):
		return PackedStringArray() if m.ball_batch == null else PackedStringArray(["%s: batch built with particles off" % at])
	var mb: MultiMesh = m.ball_batch
	var pos: PackedVector2Array = m.sim.positions()
	# The headless dummy renderer ignores an empty buffer (keeps the last one), so only compare it with live balls.
	if mb == null or mb.instance_count != pos.size() or (pos.size() > 0 and mb.buffer.size() != pos.size() * 12):
		return PackedStringArray(["%s: batch %s for %d live" % [at, mb.instance_count if mb else -1, pos.size()]])
	var size: Vector3 = mb.mesh.get_aabb().size
	var d: float = 2.0 * float(m.cfg.sim.ball_radius)
	if absf(size.x - d) > 0.01 or absf(size.y - d) > 0.01 or not mb.use_colors or mb.transform_format != MultiMesh.TRANSFORM_2D:
		return PackedStringArray(["%s: batch circle %s, want %f across" % [at, size, d]])
	var buf: PackedFloat32Array = mb.buffer
	for i: int in pos.size():
		var o: int = i * 12
		var xf := Transform2D(Vector2(buf[o], buf[o + 4]), Vector2(buf[o + 1], buf[o + 5]), Vector2(buf[o + 3], buf[o + 7]))
		if not xf.is_equal_approx(Transform2D(0.0, pos[i])) or not _batch_color(m, i).is_equal_approx(m.ball_color()):
			return PackedStringArray(["%s: instance %d at %s %s, ball at %s %s" % [at, i, xf.origin, _batch_color(m, i), pos[i], m.ball_color()]])
	return PackedStringArray()


func _batch_color(m: DropMachine, i: int) -> Color:
	var buf: PackedFloat32Array = m.ball_batch.buffer
	var o: int = i * 12 + 8
	return Color(buf[o], buf[o + 1], buf[o + 2], buf[o + 3]) if buf.size() >= o + 4 else Color.TRANSPARENT


## Everything the draw-only stand-in must not touch.
func _state(m: DropMachine) -> Array:
	var sim := m.sim as GDBallSim
	return [Array(m.hole_hits), m.recycled, m.coins, m.overflow, m.swarm, m.swarm_at, m.sim.count(),
			sim.static_bounces, sim.fusions, sim.splits, sim.reactions]


## One tick, then check: coins grew by exactly this tick's landing payouts; overflow and the funnel did not move; the
## pile only shrank by the funnel's release, the live sim only by landings, and it stays under the cap.
func _tick_checked(m: DropMachine, t: int) -> PackedStringArray:
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	var n0: int = m.sim.count()
	var held: Array = [m.swarm, m.overflow, m.swarm_at]
	var gone0: int = _sum(m.hole_hits) + m.recycled
	m.tick()
	var gone: int = _sum(m.hole_hits) + m.recycled - gone0
	var want: int = _landing_pay(m, hits)
	var now: Array = [m.swarm, m.overflow, m.swarm_at]
	# Funnel release (always on): one waiting ball drops in iff the pile held one and landings left room.
	var out: int = 1 if held[0] > 0 and n0 - gone < int(m.cfg.sim.max_balls) else 0
	held[0] -= out
	if m.coins - c0 != want or now != held or m.sim.count() != n0 - gone + out or m.sim.count() > int(m.cfg.sim.max_balls):
		return PackedStringArray(["tick %d: coins +%d (want +%d), swarm/overflow/at %s -> %s, live %d -> %d (%d gone)"
				% [t, m.coins - c0, want, held, now, n0, m.sim.count(), gone]])
	return PackedStringArray()


## What the landings since `before` pay under the machine's own hole table and bought upgrades.
func _landing_pay(m: DropMachine, before: PackedInt32Array) -> int:
	var total: int = 0
	for k: int in m.hole_hits.size():
		total += (m.hole_hits[k] - before[k]) * m.session.upgrades.payout(m._rewards[k])
	return total


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
