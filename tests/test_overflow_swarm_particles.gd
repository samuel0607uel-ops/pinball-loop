extends SceneTree
## Headless tests for the overflow-pile particle stand-in (data/machine.json swarm.particles / swarm.particle_cap):
## with it on, the funnel pile draws as min(particle_cap, swarm) dim dots at the funnel mouth instead of the V.
## Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_swarm_particles.gd
## Draw only, so the checks tick an off and an on machine in lockstep and read DropMachine.swarm_burst() (the dots
## _draw puts down) after real draw frames. Pay, move, collide, funnel combo tunables, fusion, split, magnetism, type
## reactions and distant collisions stay at their data defaults; the top-level live-ball particles flag stays off except
## in the both-on check.

const HZ := 240
## Test-only caps, set on a machine's in-memory cfg. Not design numbers; never written to data.
const TEST_CAP := 6
const TEST_PARTICLE_CAP := 5
## Refused drops held in the funnel: more than the data particle_cap, so the burst sits at the cap first.
const HELD := 20
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_funnel).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
const FUNNEL := {combo_step = 100.0, combo_amount = 0.1, combo_cap = 2.0, fade_seconds = 3.0}
const SWARM := {x = 120.0, y = 22.0, drain = false, pay = false, pay_coins = 1.0, move = false, vx = -20.0, vy = 0.0,
		collide = false, collide_radius = 12.0, particles = false, particle_cap = 16.0}
const TOP_KEYS := ["_notes", "seed", "sim", "budget", "swarm", "funnel", "fusion", "split", "magnetism", "type_reactions", "particles",
		"distant_collisions", "box", "pegs", "holes", "injector"]
## The other stand-in tests' off snapshot of the seeded 50-ball burst.
const BURST_HOLES := [6, 2, 4, 4, 7, 8, 6, 2, 6, 5]
const BURST_BOUNCES := 558
const SAVE_KEYS := ["stage", "reached", "wave", "cleared", "coins", "upgrades", "backpack", "auto_on", "auto_progress"]
const HOME := Vector2(120.0, 22.0)
## Dot radius _draw uses, and how far from the mouth the spiral reaches.
const DOT := 1.5
const SPREAD := 6.0

var _fails: PackedStringArray = []


func _initialize() -> void:
	SaveGame.wipe_for_tests()  # Main auto-loads the save; start fresh, off the player's save file
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/machine.json"))
	_check(data.sim.size() == SIM.size(), "machine.json sim keys changed: %s" % [data.sim.keys()])
	for k: String in SIM:
		_check(data.sim.get(k) == SIM[k], "machine.json sim %s retuned to %s" % [k, data.sim.get(k)])
	_check(data.swarm.size() == SWARM.size(), "swarm keys changed: %s" % [data.swarm.keys()])
	for k: String in SWARM:
		_check(data.swarm.get(k) == SWARM[k] and not data.sim.has(k), "swarm %s is %s (want %s, outside sim)" % [k, data.swarm.get(k), SWARM[k]])
	_check(data.particles == {"enabled": false}, "top-level live-ball particles block changed: %s" % [data.particles])
	var top: Array = data.keys()
	top.sort()
	var want_top: Array = TOP_KEYS.duplicate()
	want_top.sort()
	_check(top == want_top, "machine.json top-level keys changed (performance / LOD / preset bundle?): %s" % [top])
	_check(data.funnel.size() == FUNNEL.size(), "funnel block reshaped: %s" % [data.funnel])
	for k: String in FUNNEL:
		_check(data.funnel.get(k) == FUNNEL[k], "funnel %s retuned to %s" % [k, data.funnel.get(k)])
	for block: String in ["distant_collisions", "fusion", "split", "magnetism", "type_reactions"]:
		_check(data[block].enabled == false, "%s on in data" % block)
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Seeded 50-ball burst under the data cap, off (data default) and on: the snapshot holds, nothing reaches the
	# funnel, and the empty pile draws no dots.
	for p: bool in [false, true]:
		var m: DropMachine = await _machine(p)
		_burst(m)
		await _draw_frame([m])
		var sim := m.sim as GDBallSim
		_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and m.overflow == 0 and m.swarm == 0
				and m.swarm_at == HOME and m.funnel_streak == 0 and m.swarm_burst().is_empty() and m.ball_batch == null,
				"swarm.particles %s, burst: holes %s, %d bounces, pile %d at %s, streak %d, %d dots"
				% [p, m.hole_hits, sim.static_bounces, m.swarm, m.swarm_at, m.funnel_streak, m.swarm_burst().size()])
		m.free()

	# Off vs on, in lockstep, with a held pile and the combo above 1x: the same drops and ticks give the same sim,
	# coins, overflow, pile, streak, fade and landings. Off draws no dots; on draws min(particle_cap, swarm) inside the
	# hook rect, following the pile down as release empties it.
	var twins: Array[DropMachine] = []
	for p: bool in [false, true]:
		var x: DropMachine = await _held(p)
		x.funnel_streak = 100  # combo readout path (1.1x) drawn with the flag on; same on both twins
		twins.append(x)
	var bad: PackedStringArray = []
	var seen: Dictionary = {}
	await _drain(twins, bad, seen)
	_check(bad.is_empty(), "swarm.particles on/off diverged or burst wrong: %s" % ", ".join(bad.slice(0, 3)))
	_check(seen.has(16) and seen.has(1) and seen.has(0) and not seen.keys().any(func(n: int) -> bool: return n > 16),
			"burst counts seen while draining: %s" % [seen.keys()])
	_check(twins[1].swarm == 0 and twins[1].overflow == HELD and twins[1].sim.count() == 0 and _sum(twins[1].hole_hits) == TEST_CAP + HELD
			and twins[0].ball_batch == null and twins[1].ball_batch == null and twins[1].get_child_count() == 0,
			"on twin: pile %d, overflow %d, %d live, %d landed, batch %s, %d children"
			% [twins[1].swarm, twins[1].overflow, twins[1].sim.count(), _sum(twins[1].hole_hits), twins[1].ball_batch, twins[1].get_child_count()])
	print("  swarm.particles on: burst tracked a %d-ball pile down to 0 (counts %s); sim, coins, pile and combo match off" % [HELD, seen.keys()])
	for x: DropMachine in twins:
		x.free()

	# Both flags on vs both off: the live-ball batch still holds exactly the live balls (one instance at each
	# sim position, today's radius and tint); the overflow dots are separate and never touch it. Gameplay matches.
	twins.clear()
	for p: bool in [false, true]:
		var x: DropMachine = await _held(p)
		x.cfg.particles.enabled = p
		twins.append(x)
	bad.clear()
	seen.clear()
	await _drain(twins, bad, seen)
	_check(bad.is_empty() and seen.has(16) and twins[0].ball_batch == null and twins[1].ball_batch != null,
			"both flags on: %s; counts %s" % [", ".join(bad.slice(0, 3)), seen.keys()])
	for x: DropMachine in twins:
		x.free()

	# An in-memory particle_cap other than the data default is honored (test hook, not a design number).
	bad.clear()
	seen.clear()
	twins.clear()
	for p: bool in [false, true]:
		var x: DropMachine = await _held(p)
		x.cfg.swarm.particle_cap = TEST_PARTICLE_CAP
		twins.append(x)
	await _drain(twins, bad, seen)
	_check(bad.is_empty() and seen.has(TEST_PARTICLE_CAP) and not seen.keys().any(func(n: int) -> bool: return n > TEST_PARTICLE_CAP),
			"particle_cap %d: %s; counts %s" % [TEST_PARTICLE_CAP, ", ".join(bad.slice(0, 3)), seen.keys()])
	for x: DropMachine in twins:
		x.free()

	# Missing swarm.particles is off: no dots with a held pile, and _draw falls back to the V.
	var miss: DropMachine = await _held(true)
	miss.cfg.swarm.erase("particles")
	await _draw_frame([miss])
	_check(miss.swarm == HELD and miss.swarm_burst().is_empty(), "missing swarm.particles drew %d dots" % miss.swarm_burst().size())
	miss.free()

	# In Main, data default: no dots; the hook rect sits at the top of the machine panel, clear of the injector, pegs
	# and right column. Turned on in memory with a held pile, the dots stay inside that rect; no nodes are added.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var mm: DropMachine = main.get_node("Machine/SubViewport/DropMachine")
	mm.set_physics_process(false)
	_check(mm.cfg.swarm.particles == false and mm.cfg.particles.enabled == false and mm.swarm_burst().is_empty(), "Main machine has a particles flag on")
	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var sr: Rect2 = mm.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	var inj: Dictionary = mm.cfg.injector
	var r: float = mm.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - r, float(inj.y) - r, 2.0 * (float(inj.jitter_x) + r), 2.0 * r)
	_check(slot.encloses(hook) and sr.position.y >= float(mm.cfg.box.top) and sr.end.y < float(mm.cfg.pegs.top) - float(mm.cfg.pegs.radius)
			and sr.end.x < float(inj.x) - 18.0 and not sr.intersects(spawn_band),
			"hook %s off the panel %s, or covers the pegs or the injector %s" % [hook, slot, spawn_band])
	var others: Dictionary = {
		"Auto": (main.get_node("AutoClimb") as Control).get_global_rect(),
		"StageSelect": (main.get_node("StageSelect") as Control).get_global_rect(),
		"coins": (main.get_node("Coins") as Control).get_global_rect(),
		"tower / wave readout": (main.get_node("Tower") as Control).get_global_rect(),
		"effects readout": (main.get_node("Effects") as Control).get_global_rect(),
	}
	for ub: Button in main.upgrade_buttons.values():
		others[ub.text] = ub.get_global_rect()
	for name: String in others:
		_check(not hook.intersects(others[name]), "hook %s covers %s %s" % [hook, name, others[name]])
	mm.cfg.swarm.particles = true
	mm.swarm = HELD
	await _draw_frame([mm])
	_check(_burst_bad(mm, "Main").is_empty() and mm.swarm_burst().size() == 16 and mm.get_child_count() == 0
			and mm.find_children("*", "Control").is_empty(), "Main, swarm.particles on: %s" % ", ".join(_burst_bad(mm, "Main")))
	mm.swarm = 0
	mm.cfg.swarm.particles = false

	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var keys: Array = saved.keys()
	keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	var text: String = JSON.stringify(saved)
	_check(keys == want_keys and not ["particle", "burst", "swarm"].any(func(w: String) -> bool: return text.containsn(w)),
			"save keys changed or hold the pile visual: %s" % [keys])
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])

	print("  swarm.particles: placeholder, off in data; on, the funnel pile draws as min(%d, pile) dots at %s; not saved" % [int(data.swarm.particle_cap), HOME])
	print("overflow swarm particle tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it); swarm.particles / cap only touch its own in-memory cfg.
func _machine(particles: bool, cap: int = 0) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	m.cfg.swarm.particles = particles
	if cap > 0:
		m.cfg.sim.max_balls = cap
		m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)
	return m


## A TEST_CAP machine filled by lever drops plus HELD refused drops waiting in the funnel.
func _held(particles: bool) -> DropMachine:
	var m: DropMachine = await _machine(particles, TEST_CAP)
	for _i: int in TEST_CAP + HELD:
		m.drop(0.5)
	_check(m.swarm == HELD and m.overflow == HELD and m.sim.count() == TEST_CAP, "held: pile %d, overflow %d, %d live" % [m.swarm, m.overflow, m.sim.count()])
	return m


## Ticks the off/on pair in lockstep until both are empty, drawing a real frame every 30 ticks. Records each burst
## count the on twin showed in `seen`; problems go in `bad`.
func _drain(pair: Array[DropMachine], bad: PackedStringArray, seen: Dictionary) -> void:
	var a: DropMachine = pair[0]
	var b: DropMachine = pair[1]
	for t: int in HZ * 30:
		if a.sim.count() == 0 and b.sim.count() == 0 and a.swarm == 0 and b.swarm == 0:
			break
		a.tick()
		b.tick()
		if _state(a) != _state(b):
			bad.append("tick %d: %s / %s" % [t, _state(a), _state(b)])
		if not a.swarm_burst().is_empty():
			bad.append("tick %d: off twin drew %d dots" % [t, a.swarm_burst().size()])
		bad.append_array(_burst_bad(b, "tick %d" % t))
		seen[b.swarm_burst().size()] = true
		if t % 30 == 0:
			await _draw_frame(pair)
			bad.append_array(_batch_bad(b, "tick %d" % t))
	await _draw_frame(pair)
	bad.append_array(_burst_bad(b, "drained"))


## With swarm.particles on: min(particle_cap, swarm) dots, each within SPREAD of the mouth and (with its radius)
## inside swarm_rect(). Off or missing: none. Empty = fine.
func _burst_bad(m: DropMachine, at: String) -> PackedStringArray:
	var dots: PackedVector2Array = m.swarm_burst()
	var want: int = mini(int(m.cfg.swarm.particle_cap), m.swarm) if bool(m.cfg.swarm.get("particles", false)) else 0
	if dots.size() != want:
		return PackedStringArray(["%s: %d dots for a pile of %d (want %d)" % [at, dots.size(), m.swarm, want]])
	var sr: Rect2 = m.swarm_rect()
	for p: Vector2 in dots:
		if p.distance_to(m.swarm_at) > SPREAD + 0.001 or not sr.encloses(Rect2(p - Vector2(DOT, DOT), Vector2(2.0 * DOT, 2.0 * DOT))):
			return PackedStringArray(["%s: dot at %s outside %s" % [at, p, sr]])
	return PackedStringArray()


## With the live-ball particles flag on: the batch holds exactly the live balls, each at its sim position with
## ball_color(), at today's ball size. Off: no batch. Empty = fine.
func _batch_bad(m: DropMachine, at: String) -> PackedStringArray:
	if not bool(m.cfg.particles.enabled):
		return PackedStringArray() if m.ball_batch == null else PackedStringArray(["%s: batch built with particles off" % at])
	var mb: MultiMesh = m.ball_batch
	var pos: PackedVector2Array = m.sim.positions()
	# The headless dummy renderer ignores an empty buffer (keeps the last one), so only compare it with live balls.
	if mb == null or mb.instance_count != pos.size() or (pos.size() > 0 and mb.buffer.size() != pos.size() * 12):
		return PackedStringArray(["%s: batch %s for %d live" % [at, mb.instance_count if mb else -1, pos.size()]])
	var d: float = 2.0 * float(m.cfg.sim.ball_radius)
	if not mb.mesh.get_aabb().size.is_equal_approx(Vector3(d, d, 0.0)):
		return PackedStringArray(["%s: batch circle %s, want %f across" % [at, mb.mesh.get_aabb().size, d]])
	var buf: PackedFloat32Array = mb.buffer
	for i: int in pos.size():
		var o: int = i * 12
		var c := Color(buf[o + 8], buf[o + 9], buf[o + 10], buf[o + 11])
		if Vector2(buf[o + 3], buf[o + 7]) != pos[i] or buf[o] != 1.0 or buf[o + 5] != 1.0 or not c.is_equal_approx(m.ball_color()):
			return PackedStringArray(["%s: instance %d at %s, ball at %s" % [at, i, Vector2(buf[o + 3], buf[o + 7]), pos[i]]])
	return PackedStringArray()


## Everything the draw-only flag must not touch.
func _state(m: DropMachine) -> Array:
	var sim := m.sim as GDBallSim
	return [m.sim.positions(), m.sim.velocities(), Array(m.hole_hits), m.recycled, m.coins, m.overflow, m.swarm, m.swarm_at,
			m.funnel_streak, m.funnel_fade, m.funnel_multiplier(), sim.static_bounces]


## Lets one real frame run so each machine's _draw fires.
func _draw_frame(ms: Array) -> void:
	for m: DropMachine in ms:
		m.queue_redraw()
	await process_frame
	await process_frame


## test_machine's seeded 50-ball burst (one drop every 6 ticks, alternating pulls), drained.
func _burst(m: DropMachine) -> void:
	for i: int in 50:
		m.drop(float(i % 2))
		for _k: int in 6:
			m.tick()
	for _i: int in HZ * 30:
		if m.sim.count() == 0:
			break
		m.tick()


func _sum(a: PackedInt32Array) -> int:
	var total: int = 0
	for x: int in a:
		total += x
	return total


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)
		printerr("FAIL: ", msg)
