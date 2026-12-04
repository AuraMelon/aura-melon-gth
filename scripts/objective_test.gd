extends Node
## Headless test of the objectives and level 2:
##   godot --headless --path . --fixed-fps 60 -- --objtest
## 3 generators -> vent opens -> drop into level 2 -> reach EXIT -> back in the lobby.

const Config = preload("res://scripts/config.gd")
const Monster = preload("res://scripts/monster.gd")

var main = null
var _failed: bool = false


func _ready() -> void:
	await get_tree().process_frame
	await _run()
	if _failed:
		print("OBJTEST FAIL")
		get_tree().quit(1)
	else:
		print("OBJTEST PASS")
		get_tree().quit(0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("obj ok: ", msg)
	else:
		print("obj FAIL: ", msg)
		_failed = true


func _wait_phase(target: int, max_seconds: float) -> bool:
	var t: float = 0.0
	while main.phase != target and t < max_seconds:
		await get_tree().process_frame
		t += get_process_delta_time()
	return main.phase == target


func _run() -> void:
	var P = main.Phase
	var p = main.player
	var w = main.world
	main.enter_level()
	await get_tree().process_frame

	# --- 1. Layout: 3 generators spread out in the forest, a vent somewhere else.
	_check(w.generators.size() == 3, "there are 3 generators")
	var spots: Array[Vector2] = []
	for g: Dictionary in w.generators:
		var h: Node3D = g["holder"]
		spots.append(Vector2(h.position.x, h.position.z))
	for i in 3:
		_check(spots[i].length() > Config.SAFE_RADIUS + 20.0 and spots[i].length() < Config.MAP_RADIUS, "generator %d is out in the forest (%.0f m from camp)" % [i + 1, spots[i].length()])
		for j in range(i + 1, 3):
			_check(spots[i].distance_to(spots[j]) >= 40.0, "generators %d and %d are far apart (%.0f m)" % [i + 1, j + 1, spots[i].distance_to(spots[j])])
		_check(w.vent_pos.distance_to(spots[i]) >= 32.0, "vent is not next to generator %d" % (i + 1))
	_check(w.vent_pos.length() > Config.SAFE_RADIUS + 20.0, "vent is out in the forest (%.0f m from camp)" % w.vent_pos.length())
	_check(not w.vent_open and w.generators_on() == 0, "everything starts switched off")

	# --- 2. The layout is random from run to run.
	var first_vent: Vector2 = w.vent_pos
	var different: bool = false
	for k in 5:
		w.reset_objectives()
		if w.vent_pos.distance_to(first_vent) > 1.0:
			different = true
	_check(different, "the vent is placed somewhere new on each run")

	# --- 3. A fist far from a generator does nothing; a fist on the button switches it on.
	main._press_cooldown = 0.0
	main.check_buttons([w.generators[0]["button_pos"] + Vector3(1.5, 0.0, 0.0)])
	_check(w.generators_on() == 0, "a fist away from the button does nothing")
	main.check_buttons([w.generators[0]["button_pos"]])
	_check(w.generators_on() == 1 and not w.vent_open, "generator 1 switches on, vent stays shut")
	main.check_buttons([w.generators[0]["button_pos"]])
	_check(w.generators_on() == 1, "punching it again does not count twice")

	# --- 4. Stepping on the closed vent does nothing.
	p.teleport_to(w.vent_pos)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.phase == P.PLAYING and main.level_num == 1, "the closed vent does not take you anywhere")

	# --- 5. Third generator opens the vent.
	main.check_buttons([w.generators[1]["button_pos"]])
	_check(w.generators_on() == 2 and not w.vent_open, "two generators are not enough")
	main.check_buttons([w.generators[2]["button_pos"], Vector3(0, 50, 0)])
	_check(w.generators_on() == 3 and w.vent_open, "the third generator opens the vent")

	# --- 6. Walk into the open vent -> level 2.
	p.teleport_to(Vector2.ZERO)
	await get_tree().process_frame
	p.teleport_to(w.vent_pos)
	Engine.time_scale = 4.0
	var made_it: bool = await _wait_phase(P.TRANSITION, 3.0)
	_check(made_it, "stepping into the open vent starts the transition")
	var in2: bool = false
	var t: float = 0.0
	while t < 10.0 and not (main.phase == P.PLAYING and main.level_num == 2):
		await get_tree().process_frame
		t += get_process_delta_time()
	in2 = main.phase == P.PLAYING and main.level_num == 2
	Engine.time_scale = 1.0
	_check(in2, "we land in level 2")
	var l2 = main.level2
	var hp: Vector2 = p.head_pos2()
	_check(hp.distance_to(l2.center2) < Config.LEVEL2_SAFE_RADIUS, "player starts on the safe pad (%.1f m from centre)" % hp.distance_to(l2.center2))
	_check(l2.root.visible and not main.level_root.visible, "level 2 is shown and the forest hidden")
	_check(p.obstacles == l2.obstacles and main.monster.obstacles == l2.obstacles, "player and monster use level 2's walls")
	_check(main.player_safe, "player is safe on the pad")
	var ex: float = l2.exit_pos.distance_to(l2.center2)
	_check(ex > 40.0 and ex < Config.LEVEL2_RADIUS, "the EXIT is across the hall (%.0f m)" % ex)

	# --- 7. The monster in level 2 respects the pad and the hall, and stays calm while we are safe.
	Engine.time_scale = 8.0
	var min_d: float = 1000.0
	var worst_far: float = 0.0
	for i in 900:
		await get_tree().process_frame
		var md: float = main.monster.pos2.distance_to(l2.center2)
		min_d = minf(min_d, md)
		worst_far = maxf(worst_far, md)
	Engine.time_scale = 1.0
	_check(min_d >= Config.LEVEL2_KEEP_OUT - 0.01, "monster never enters the safe pad (closest %.1f m)" % min_d)
	_check(worst_far <= Config.LEVEL2_RADIUS, "monster stays inside the hall")
	_check(main.monster.state == Monster.State.LURK, "monster leaves a safe player alone")

	# --- 8. Getting caught in level 2 puts you back on the pad, still in level 2.
	p.teleport_to(l2.center2 + Vector2(20.0, 0.0))
	main._on_caught()
	Engine.time_scale = 8.0
	var respawned: bool = false
	t = 0.0
	while t < 20.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if not main.is_caught and main.player.enabled:
			respawned = true
			break
	Engine.time_scale = 1.0
	_check(respawned and main.level_num == 2, "caught in level 2 -> respawn on the pad")
	_check(p.head_pos2().distance_to(l2.center2) < Config.LEVEL2_SAFE_RADIUS, "respawned inside the safe pad")

	# --- 9. Walls hold the player in the hall.
	p.teleport_to(l2.center2 + Vector2(90.0, 0.0))
	p.gorilla_step(1.0 / 60.0, [Vector3(-0.3, 1.0, -0.3), Vector3(0.3, 1.0, -0.3)])
	_check(p.head_pos2().distance_to(l2.center2) <= Config.LEVEL2_RADIUS + 0.01, "hall wall keeps the player inside")

	# --- 10. Reach the EXIT -> back to the lobby with an escape on the board.
	var escapes_before: int = main.stats["escapes"]
	p.teleport_to(l2.exit_pos)
	Engine.time_scale = 8.0
	var back: bool = await _wait_phase(P.LOBBY, 20.0)
	Engine.time_scale = 1.0
	_check(back, "reaching the EXIT returns us to the lobby")
	_check(main.stats["escapes"] == escapes_before + 1, "the escape is counted")
	_check(not l2.root.visible and not main.level_root.visible and main.lobby.root.visible, "only the lobby is shown")

	# --- 11. Going back into level 1 resets the objectives.
	main.enter_level()
	_check(w.generators_on() == 0 and not w.vent_open and main.level_num == 1, "a new run starts with the generators off and the vent shut")
