extends Node
## Headless test of the lobby flow:  LOBBY -> punch START -> countdown -> level -> punch LEAVE -> LOBBY.
##   godot --headless --path . --fixed-fps 60 -- --lobbytest

const Config = preload("res://scripts/config.gd")

var main = null
var _failed: bool = false


func _ready() -> void:
	await get_tree().process_frame
	await _run()
	if _failed:
		print("LOBBYTEST FAIL")
		get_tree().quit(1)
	else:
		print("LOBBYTEST PASS")
		get_tree().quit(0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("lobby ok: ", msg)
	else:
		print("lobby FAIL: ", msg)
		_failed = true


func _wait_phase(target: int, max_seconds: float) -> bool:
	var t: float = 0.0
	while main.phase != target and t < max_seconds:
		await get_tree().process_frame
		t += get_process_delta_time()
	return main.phase == target


func _lobby_dist() -> float:
	var h: Vector2 = main.player.head_pos2()
	return h.distance_to(Vector2(Config.LOBBY_CENTER.x, Config.LOBBY_CENTER.z))


func _run() -> void:
	var P = main.Phase
	var p = main.player
	# --- 1. We start in the lobby, not in the level.
	_check(main.phase == P.LOBBY, "game starts in the lobby")
	_check(main.lobby.root.visible and not main.level_root.visible, "lobby is shown and the forest is hidden")
	_check(_lobby_dist() < Config.LOBBY_RADIUS, "player spawns inside the lobby (%.1f m from centre)" % _lobby_dist())
	_check(p.obstacles == main.lobby.obstacles, "player collides with the lobby props")

	# --- 2. Walls hold the player in.
	p.teleport_to(Vector2(Config.LOBBY_CENTER.x + 40.0, Config.LOBBY_CENTER.z))
	p.gorilla_step(1.0 / 60.0, [Vector3(-0.3, 1.0, -0.3), Vector3(0.3, 1.0, -0.3)])
	_check(_lobby_dist() <= Config.LOBBY_RADIUS + 0.01, "lobby walls keep the player inside")
	p.teleport_to(main.lobby.spawn_world())

	# --- 3. A fist far from the button does nothing; a fist on it starts the countdown.
	main.check_buttons([main.lobby.start_button_pos + Vector3(2.0, 0.0, 0.0)])
	_check(main.phase == P.LOBBY, "a fist away from the button does nothing")
	main.check_buttons([main.lobby.start_button_pos + Vector3(0.0, 0.05, 0.0)])
	_check(main.phase == P.COUNTDOWN, "punching the START button begins the countdown")

	# --- 4. Countdown -> door opens -> fade -> level.
	Engine.time_scale = 8.0
	var reached: bool = await _wait_phase(P.PLAYING, 40.0)
	Engine.time_scale = 1.0
	_check(reached, "the countdown ends and the level starts")
	_check(main.level_root.visible and not main.lobby.root.visible, "forest is shown and the lobby is hidden")
	var hp: Vector2 = p.head_pos2()
	_check(hp.distance_to(Config.SPAWN) < 1.0, "player appears at the campfire (%s)" % str(hp))
	_check(p.obstacles == main.world.obstacles, "player now collides with the forest")
	_check(main.stats["runs"] >= 1, "run counted in the stats")

	# --- 5. Punch LEAVE LEVEL -> back to the lobby.
	await get_tree().create_timer(0.3).timeout
	main._press_cooldown = 0.0
	main.check_buttons([main.world.exit_button_pos])
	_check(main.phase == P.TRANSITION, "punching LEAVE LEVEL starts the fade out")
	Engine.time_scale = 8.0
	var back: bool = await _wait_phase(P.LOBBY, 20.0)
	Engine.time_scale = 1.0
	_check(back, "we are back in the lobby")
	_check(main.lobby.root.visible and not main.level_root.visible, "lobby shown again, forest hidden")
	_check(_lobby_dist() < Config.LOBBY_RADIUS, "player is back inside the lobby")
