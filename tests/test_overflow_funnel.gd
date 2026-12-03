extends SceneTree
## Headless tests for the overflow funnel (data/machine.json "funnel"): drops refused at the cap wait in a funnel at
## the top, drop back in one per tick whenever the sim has room (always on), and each ball that leaves the funnel
## feeds a combo multiplier on hole payouts that fades to 1x once the funnel empties. Exit code 0 = pass.
##   godot --headless --path . -s tests/test_overflow_funnel.gd
## Pay, move, collide, particles, distant collisions, fusion, split, magnetism and type reactions stay at their data
## defaults (off) unless a check turns one on in a machine's own in-memory cfg.

const HZ := 240
## Test-only caps, set on a machine's in-memory cfg. Not design numbers; never written to data.
const TEST_CAP := 6
const BIG_CAP := 100
## Refused drops pushed into the funnel in the small-cap runs.
const HELD := 3
## Refused drops for the long combo run: exactly 1000 leaves end it at the 2x cap.
const PILE := 1000
## The playtested drop-machine feel this slice must not retune (same snapshot as test_overflow_swarm_drain).
const SIM := {gravity = 700.0, linear_damp = 0.2, max_speed = 500.0, max_balls = 1000.0, ball_radius = 4.0,
		ball_bounce = 0.5, ball_collisions = true, peg_bounce = 0.5, peg_friction = 0.05, wall_bounce = 0.4,
		wall_friction = 0.05, rest_on_peg = false, unstick_speed = 60.0}
## The specified combo (not retuned here): +0.1x per 100 continuous leaves, locked 2x cap, 3 s fade.
const FUNNEL := {combo_step = 100.0, combo_amount = 0.1, combo_cap = 2.0, fade_seconds = 3.0}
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
	_check(data.get("funnel") is Dictionary and data.funnel.size() == FUNNEL.size(), "funnel block missing or reshaped: %s" % [data.get("funnel")])
	for k: String in FUNNEL:
		_check(data.funnel.get(k) == FUNNEL[k] and not data.sim.has(k), "funnel %s is %s (want %s, outside sim)" % [k, data.funnel.get(k), FUNNEL[k]])
	var keys: Array = data.keys()
	_check(not keys.any(func(k: String) -> bool: return k.containsn("pit") or k.containsn("health") or k.containsn("funnels") or k.containsn("artifact")),
			"machine.json grew pit / health / multi-funnel keys: %s" % [keys])
	_check(not FileAccess.get_file_as_string("res://data/backpack.json").containsn("funnel"), "backpack.json has a funnel hook")
	var rewards: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/hole_rewards.json"))
	_check(rewards.keys() == ["_todo", "coins"] and rewards.coins == [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0],
			"hole_rewards.json changed: %s" % [rewards])
	_check(data.swarm.x == HOME.x and data.swarm.y == HOME.y and data.swarm.pay == false and data.swarm.move == false
			and data.swarm.collide == false, "swarm home moved or pay / move / collide on in data: %s" % [data.swarm])
	for block: String in ["particles", "distant_collisions", "fusion", "split", "magnetism", "type_reactions"]:
		_check(data[block].enabled == false, "%s on in data" % block)
	var src: String = FileAccess.get_file_as_string("res://scripts/machine/machine.gd")
	_check(not src.contains("\"+%d\"") and not src.contains("mini(swarm, 7)"), "the 7-ball +N cluster draw is still in machine.gd")
	await process_frame  # the root joins the tree here, so added nodes get _ready

	# Data cap (the live cap, min(budget.live_balls, sim.max_balls)): a drop at it is refused into overflow and the
	# pile; the live sim doesn't grow; nothing left the funnel.
	var m: DropMachine = await _machine()
	var cap: int = mini(int(m.cfg.budget.live_balls), int(m.cfg.sim.max_balls))
	while m.sim.count() < cap:
		m.sim.spawn(Vector2(160, 30), Vector2.ZERO)
	_check(not m.drop(0.0) and m.overflow == 1 and m.swarm == 1 and m.sim.count() == cap and m.funnel_streak == 0,
			"drop at the %d data cap: overflow %d, pile %d, %d live, streak %d" % [cap, m.overflow, m.swarm, m.sim.count(), m.funnel_streak])
	m.free()

	# Data cap, empty funnel: the seeded burst matches the snapshot, nothing leaves the funnel, coins are the 1x table.
	m = await _machine()
	_burst(m)
	var sim := m.sim as GDBallSim
	_check(Array(m.hole_hits) == BURST_HOLES and sim.static_bounces == BURST_BOUNCES and m.overflow == 0 and m.swarm == 0
			and m.funnel_streak == 0 and m.funnel_fade == 0.0 and m.coins == _table_pay(m.hole_hits),
			"burst: holes %s, %d bounces (want %s, %d), pile %d, streak %d, coins %d" % [m.hole_hits, sim.static_bounces, BURST_HOLES, BURST_BOUNCES, m.swarm, m.funnel_streak, m.coins])
	m.free()

	# Small cap: lever drops under the cap go straight in and never touch the combo; an empty funnel spawns nothing.
	m = await _machine(TEST_CAP)
	var bad: PackedStringArray = []
	for i: int in TEST_CAP:
		_check(m.drop(0.5) and m.sim.count() == i + 1 and m.swarm == 0, "drop %d below the cap: %d live, pile %d" % [i, m.sim.count(), m.swarm])
	for t: int in HZ * 10:
		bad.append_array(_tick_checked(m, TEST_CAP, t))
	_check(bad.is_empty() and m.sim.count() == 0 and _sum(m.hole_hits) == TEST_CAP and m.funnel_streak == 0 and m.funnel_multiplier() == 1.0
			and m.coins == _table_pay(m.hole_hits), "lever drops: %d live, %d landed, streak %d, coins %d; %s" % [m.sim.count(), _sum(m.hole_hits), m.funnel_streak, m.coins, ", ".join(bad.slice(0, 3))])
	m.free()

	# Long run (in-memory BIG_CAP, +1 Pay bought): lever drops fill the sim, PILE more are refused into the funnel,
	# and the test stops pulling. Every tick follows the specified rules (_tick_checked): one waiting ball leaves per
	# tick whenever landings leave room, from the funnel mouth, until the pile is empty; each leave adds 1 to the
	# streak; landings pay roundi(upgraded payout * multiplier), and the hole labels show that same number.
	m = await _machine(BIG_CAP)
	m.session.coins = 100
	_check(m.session.upgrades.buy("pay_plus", m.session), "couldn't buy +1 Pay")
	var lever: int = 0
	while m.drop(0.5):
		lever += 1
	for _i: int in PILE - 1:
		m.drop(0.5)
	_check(lever == BIG_CAP and m.swarm == PILE and m.overflow == PILE and m.funnel_streak == 0,
			"fill: %d lever drops, pile %d, overflow %d, streak %d" % [lever, m.swarm, m.overflow, m.funnel_streak])
	var at_step: Dictionary = {}
	var t0: int = 0
	while m.swarm > 0 and t0 < HZ * 120:
		bad.append_array(_tick_checked(m, BIG_CAP, t0))
		if m.funnel_streak in [99, 100, 999, 1000] and not at_step.has(m.funnel_streak):
			at_step[m.funnel_streak] = [m.funnel_multiplier(), _payouts(m)]
		t0 += 1
	_check(bad.is_empty() and m.swarm == 0 and m.overflow == PILE and m.funnel_streak == PILE and m.funnel_fade == FUNNEL.fade_seconds,
			"long run: pile %d, overflow %d, streak %d, fade %f after %d ticks; %s" % [m.swarm, m.overflow, m.funnel_streak, m.funnel_fade, t0, ", ".join(bad.slice(0, 3))])
	_check(at_step.size() == 4 and at_step[99][0] == 1.0 and is_equal_approx(at_step[100][0], 1.1) and is_equal_approx(at_step[999][0], 1.9)
			and at_step[1000][0] == 2.0, "combo steps: %s" % [at_step])
	# Rounding: roundi, halves away from zero. +1 Pay makes hole k worth k + 2.
	_check(at_step.size() == 4 and at_step[99][1] == [2, 3, 4, 5, 6, 7, 8, 9, 10, 11] and at_step[100][1] == [2, 3, 4, 6, 7, 8, 9, 10, 11, 12]
			and at_step[1000][1] == [4, 6, 8, 10, 12, 14, 16, 18, 20, 22], "hole payouts at 1.0x / 1.1x / 2.0x: %s" % [at_step])
	print("  long run, cap %d: %d balls left the funnel in %d ticks (%.1f s); combo %s" % [BIG_CAP, PILE, t0, t0 / float(HZ), at_step])

	# The last leave emptied the funnel: the multiplier fades linearly from 2x on machine time while the remaining live
	# balls land at the faded value; the empty funnel spawns nothing.
	var elapsed: float = 0.0
	var faded_landings: int = 0
	while elapsed < 1.0:
		var landed: int = _sum(m.hole_hits)
		bad.append_array(_tick_checked(m, BIG_CAP, -1))
		elapsed += m._dt
		var mult: float = m.funnel_multiplier()
		if not is_equal_approx(m.funnel_fade, FUNNEL.fade_seconds - elapsed) or not is_equal_approx(mult, 2.0 - elapsed / FUNNEL.fade_seconds):
			bad.append("fade at %f s: %f left, %fx" % [elapsed, m.funnel_fade, mult])
		if mult > 1.0 and mult < 2.0:
			faded_landings += _sum(m.hole_hits) - landed
	_check(bad.is_empty() and faded_landings > 0 and m.funnel_streak == PILE and m.swarm == 0 and m.funnel_multiplier() > 1.0 and m.funnel_multiplier() < 2.0,
			"fading: %d landings at a faded value, streak %d, %fx; %s" % [faded_landings, m.funnel_streak, m.funnel_multiplier(), ", ".join(bad.slice(0, 3))])

	# Refilling during the fade (lever drops fill the sim, two more are refused) doesn't cancel it; the next leave does:
	# the streak goes on and the multiplier snaps back to the stepped 2x, not the faded value. Pay (on in memory here)
	# adds raw pay_coins per tick while the pile holds, not multiplied by the combo (_tick_checked).
	m.cfg.swarm.pay = true
	var fade_at_refill: float = m.funnel_fade
	while m.drop(0.0):
		pass
	m.drop(0.0)
	_check(m.swarm == 2 and m.overflow == PILE + 2 and m.sim.count() == BIG_CAP and m.funnel_streak == PILE and m.funnel_fade == fade_at_refill,
			"refill: pile %d, overflow %d, %d live, streak %d, fade %f" % [m.swarm, m.overflow, m.sim.count(), m.funnel_streak, m.funnel_fade])
	var t: int = 0
	while m.funnel_streak == PILE and t < HZ:
		bad.append_array(_tick_checked(m, BIG_CAP, t))
		t += 1
	_check(bad.is_empty() and m.funnel_streak == PILE + 1 and m.swarm == 1 and m.funnel_fade == 0.0 and m.funnel_multiplier() == 2.0,
			"leave during the fade: streak %d, pile %d, fade %f, %fx; %s" % [m.funnel_streak, m.swarm, m.funnel_fade, m.funnel_multiplier(), ", ".join(bad.slice(0, 3))])
	while m.swarm > 0 and t < HZ * 2:
		bad.append_array(_tick_checked(m, BIG_CAP, t))
		t += 1
	_check(bad.is_empty() and m.funnel_streak == PILE + 2 and m.funnel_fade == FUNNEL.fade_seconds and m.funnel_multiplier() == 2.0,
			"funnel emptied again: streak %d, fade %f, %fx" % [m.funnel_streak, m.funnel_fade, m.funnel_multiplier()])
	m.cfg.swarm.pay = false

	# No further leave: after fade_seconds of machine time (summed _dt) the multiplier is 1x and the streak resets.
	elapsed = 0.0
	while m.funnel_streak > 0 and elapsed < 10.0:
		bad.append_array(_tick_checked(m, BIG_CAP, -1))
		elapsed += m._dt
	_check(bad.is_empty() and m.funnel_streak == 0 and m.funnel_fade == 0.0 and m.funnel_multiplier() == 1.0 and absf(elapsed - FUNNEL.fade_seconds) < m._dt / 2.0,
			"fade out: streak %d, fade %f, %fx after %f s" % [m.funnel_streak, m.funnel_fade, m.funnel_multiplier(), elapsed])
	while m.sim.count() > 0 and t < HZ * 30:
		bad.append_array(_tick_checked(m, BIG_CAP, t))
		t += 1
	_check(bad.is_empty() and m.sim.count() == 0 and m.overflow == PILE + 2 and m.recycled == 0, "after the fade: %d live, %d recycled; %s" % [m.sim.count(), m.recycled, ", ".join(bad.slice(0, 3))])
	print("  fade: 2x -> 1x over %.3f s of machine time once the funnel emptied; a leave during it kept the streak" % elapsed)
	m.free()

	# The 3 s run out with no leave reset the streak even though the pile was refilled meanwhile. An in-memory cap of 0
	# keeps the sim with no free slot, so nothing can leave; the fade is started by hand, as if a leave had just emptied
	# the funnel (the real leave -> fade start is checked above).
	m = await _machine(0)
	m.funnel_streak = PILE
	m.funnel_fade = FUNNEL.fade_seconds
	_check(not m.drop(0.5) and not m.drop(0.5) and m.swarm == 2, "cap 0: drops not refused into the pile")
	elapsed = 0.0
	while m.funnel_streak > 0 and elapsed < 10.0:
		bad.append_array(_tick_checked(m, 0, -1))
		elapsed += m._dt
	_check(bad.is_empty() and m.funnel_streak == 0 and m.funnel_multiplier() == 1.0 and m.swarm == 2 and absf(elapsed - FUNNEL.fade_seconds) < m._dt / 2.0,
			"refilled fade: streak %d, %fx, pile %d after %f s" % [m.funnel_streak, m.funnel_multiplier(), m.swarm, elapsed])
	m.free()

	# Move and collide on (in memory) change nothing: lockstep with a data-default twin, the funnel and its release point
	# stay home, nothing is absorbed, and released balls get no funnel hitbox to bounce off.
	var twins: Array[DropMachine] = []
	for on: bool in [false, true]:
		var x: DropMachine = await _machine(TEST_CAP)
		x.cfg.swarm.move = on
		x.cfg.swarm.collide = on
		for _i: int in TEST_CAP + HELD:
			x.drop(0.5)
		twins.append(x)
	var rect: Rect2 = twins[0].swarm_rect()
	bad.clear()
	for k: int in HZ * 20:
		for x: DropMachine in twins:
			bad.append_array(_tick_checked(x, TEST_CAP, k))
		var a: DropMachine = twins[0]
		var b: DropMachine = twins[1]
		if [a.sim.positions(), a.sim.velocities(), a.swarm, a.overflow, a.coins, a.funnel_streak] \
				!= [b.sim.positions(), b.sim.velocities(), b.swarm, b.overflow, b.coins, b.funnel_streak] \
				or b.swarm_at != HOME or b.swarm_rect() != rect:
			bad.append("tick %d: move / collide on left its twin, or the funnel moved to %s" % [k, b.swarm_rect()])
	# All HELD left (each leave checked above), then the fade ran out within the 20 s.
	_check(bad.is_empty() and twins[1].swarm == 0 and twins[1].overflow == HELD and twins[1].sim.count() == 0 and twins[1].funnel_streak == 0,
			"move / collide on: pile %d, %d live, streak %d; %s" % [twins[1].swarm, twins[1].sim.count(), twins[1].funnel_streak, ", ".join(bad.slice(0, 3))])
	for x: DropMachine in twins:
		x.free()

	# In Main: the lever at the cap feeds the funnel and the waiting ball drops back in with no further clicks. The
	# funnel hook (V, count, combo line) sits at the top of the machine panel, left of the injector V and lever, clear
	# of the pegs and every right-column control. Pile, streak and fade are not saved and start fresh on reload.
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	m.set_physics_process(false)
	_cap(m, TEST_CAP)
	while m.sim.count() < TEST_CAP:
		m.sim.spawn(Vector2(40.0 + 20.0 * m.sim.count(), 30.0), Vector2.ZERO)
	Input.action_press(&"drop")
	for _i: int in 30:
		m._physics_process(0.0)
	Input.action_release(&"drop")
	m._physics_process(0.0)
	_check(m.swarm == 1 and m.overflow == 1 and m.funnel_streak == 0, "lever at the cap: pile %d, overflow %d" % [m.swarm, m.overflow])
	t = 0
	while m.swarm > 0 and t < HZ * 20:
		m._physics_process(0.0)
		_check(m.sim.count() <= TEST_CAP, "Main release passed the cap: %d live" % m.sim.count())
		t += 1
	_check(m.swarm == 0 and m.overflow == 1 and m.funnel_streak == 1 and m.funnel_fade > 0.0, "Main release: pile %d, streak %d, fade %f" % [m.swarm, m.funnel_streak, m.funnel_fade])

	var slot: Rect2 = (main.get_node("Machine") as Control).get_global_rect()
	var sr: Rect2 = m.swarm_rect()
	var hook := Rect2(slot.position + sr.position, sr.size)
	var box: Dictionary = m.cfg.box
	var inj: Dictionary = m.cfg.injector
	var r: float = m.cfg.sim.ball_radius
	var spawn_band := Rect2(float(inj.x) - float(inj.jitter_x) - r, float(inj.y) - r, 2.0 * (float(inj.jitter_x) + r), 2.0 * r)
	_check(slot == Rect2(0, 0, 320, 360) and slot.encloses(hook) and sr.position.x >= float(box.left) and sr.position.y >= float(box.top),
			"funnel hook %s outside the machine panel / box" % hook)
	_check(sr.has_point(m.swarm_at) and sr.end.y < float(m.cfg.pegs.top) - float(m.cfg.pegs.radius), "funnel hook %s not at the top, above the pegs" % sr)
	_check(sr.end.x < float(inj.x) - 18.0 and not sr.intersects(spawn_band), "funnel hook %s covers the injector V / lever or its spawn band %s" % [sr, spawn_band])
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
		_check(not hook.intersects(others[name]), "funnel hook %s covers %s %s" % [hook, name, others[name]])
	_check(m.find_children("*", "Control").is_empty(), "the funnel added Control nodes to the machine")

	main.save_game()
	main.free()
	var saved: Dictionary = SaveGame.read()
	var saved_keys: Array = saved.keys()
	saved_keys.sort()
	var want_keys: Array = SAVE_KEYS.duplicate()
	want_keys.sort()
	var text: String = JSON.stringify(saved)
	_check(saved_keys == want_keys and not ["swarm", "funnel", "streak", "combo", "fade"].any(func(w: String) -> bool: return text.containsn(w)),
			"save keys changed or hold funnel state: %s" % [saved_keys])
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	m = main.get_node("Machine/SubViewport/DropMachine")
	_check(m.swarm == 0 and m.overflow == 0 and m.funnel_streak == 0 and m.funnel_fade == 0.0, "reloaded Main kept funnel state")
	main.free()
	SaveGame.wipe_for_tests()

	# No new input action; Space / Down only pull the lever.
	for key: Key in [KEY_SPACE, KEY_DOWN]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = true
		var hits: Array = InputMap.get_actions().filter(
				func(act: StringName) -> bool: return not String(act).begins_with("ui_") and InputMap.event_is_action(ev, act))
		_check(hits == [&"drop"], "%s maps to %s, expected only drop" % [OS.get_keycode_string(key), hits])
	_check(not InputMap.get_actions().any(func(act: StringName) -> bool: return String(act).containsn("funnel") or String(act).containsn("combo")),
			"a funnel / combo input action exists")

	print("  funnel: placeholder at %s; always-on release, one per tick; combo +0.1x per 100 leaves, 2x cap, 3 s fade; not saved" % sr.position)
	print("overflow funnel tests: ", "PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


## A fresh machine (physics loop off: the test ticks it), on the data cap or an in-memory test cap (>= 0).
func _machine(cap: int = -1) -> DropMachine:
	var m := (load("res://scenes/machine.tscn") as PackedScene).instantiate() as DropMachine
	root.add_child(m)
	await process_frame
	m.set_physics_process(false)
	if cap >= 0:
		_cap(m, cap)
	return m


## Re-set an empty machine's sim with another cap on its own in-memory cfg (data untouched).
func _cap(m: DropMachine, cap: int) -> void:
	m.cfg.sim.max_balls = cap
	m.sim.setup(m.cfg, m.circle_pos, m.circle_rad)


## The specified multiplier for a streak and fade time left.
func _want_mult(streak: int, fade: float) -> float:
	var stepped: float = minf(float(FUNNEL.combo_cap), 1.0 + float(FUNNEL.combo_amount) * floorf(streak / float(FUNNEL.combo_step)))
	return lerpf(1.0, stepped, fade / float(FUNNEL.fade_seconds)) if fade > 0.0 else stepped


## One tick, checked against the specified rules. The fade advances by _dt first (the streak resets when it runs out);
## landings pay roundi(upgraded payout * multiplier) at that state; then one waiting ball leaves iff the pile held one
## and landings left room under `cap`: it spawns at the funnel mouth moving down at injector.min_speed (default type),
## adds 1 to the streak, and starts the fade if it emptied the funnel or cancels it if not. Pay (if on) adds raw
## pay_coins while the pile still holds. Overflow never moves; the live sim only shrinks by landings. Problems, if any.
func _tick_checked(m: DropMachine, cap: int, t: int) -> PackedStringArray:
	var hits := m.hole_hits.duplicate()
	var c0: int = m.coins
	var n0: int = m.sim.count()
	var s0: int = m.swarm
	var o0: int = m.overflow
	var fade: float = maxf(m.funnel_fade - m._dt, 0.0)
	var streak: int = 0 if m.funnel_fade > 0.0 and fade == 0.0 else m.funnel_streak
	var mult: float = _want_mult(streak, fade)
	var gone0: int = _sum(m.hole_hits) + m.recycled
	m.tick()
	var gone: int = _sum(m.hole_hits) + m.recycled - gone0
	var out: int = 1 if s0 > 0 and n0 - gone < cap else 0
	var pays: Array = []
	var coins: int = 0
	for k: int in hits.size():
		pays.append(roundi(m.session.upgrades.payout(m._rewards[k]) * mult))
		coins += (m.hole_hits[k] - hits[k]) * int(pays[k])
	if out == 1:
		streak += 1
		fade = float(FUNNEL.fade_seconds) if s0 == 1 else 0.0
	if bool(m.cfg.swarm.pay) and s0 - out > 0:
		coins += int(m.cfg.swarm.pay_coins)
	var bad: PackedStringArray = []
	if m.coins - c0 != coins:
		bad.append("tick %d: coins +%d (want +%d at %fx)" % [t, m.coins - c0, coins, mult])
	if out == 0 and _payouts(m) != pays:
		bad.append("tick %d: hole labels %s, landings paid %s" % [t, _payouts(m), pays])
	if m.swarm != s0 - out or m.overflow != o0 or m.sim.count() != n0 - gone + out or m.sim.count() > cap:
		bad.append("tick %d: pile %d -> %d, overflow %d -> %d, live %d -> %d (%d gone)" % [t, s0, m.swarm, o0, m.overflow, n0, m.sim.count(), gone])
	if m.funnel_streak != streak or not is_equal_approx(m.funnel_fade, fade) or not is_equal_approx(m.funnel_multiplier(), _want_mult(streak, fade)):
		bad.append("tick %d: streak %d, fade %f, %fx (want %d, %f, %fx)" % [t, m.funnel_streak, m.funnel_fade, m.funnel_multiplier(), streak, fade, _want_mult(streak, fade)])
	if out == 1:
		var last: int = m.sim.count() - 1
		if m.sim.positions()[last] != HOME or m.sim.velocities()[last] != Vector2(0.0, m.cfg.injector.min_speed) \
				or (m.sim as GDBallSim).types()[last] != int(m.cfg.type_reactions.default_type):
			bad.append("tick %d: left the funnel at %s moving %s" % [t, m.sim.positions()[last], m.sim.velocities()[last]])
	return bad


## What each hole pays right now (the hole labels).
func _payouts(m: DropMachine) -> Array:
	var out: Array = []
	for k: int in m.hole_hits.size():
		out.append(m.hole_payout(k))
	return out


## Coins `hits` landings pay at 1x with nothing bought.
func _table_pay(hits: PackedInt32Array) -> int:
	var total: int = 0
	for k: int in hits.size():
		total += hits[k] * (k + 1)
	return total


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
