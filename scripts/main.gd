extends Node3D
## Monster Escape VR - game controller.
## Flow:  LOBBY -> (punch START) -> COUNTDOWN -> PLAYING -> (punch LEAVE LEVEL) -> LOBBY
## Rules inside the level:
##   Level 1 (forest): switch on the 3 generators -> the vent opens -> drop in.
##   Level 2 (halls): cross the dark hall to the EXIT door.
##   - inside the safe zone you can't be caught
##   - the monster only hunts you once you come inside its radius
##   - if it catches you, you wake up back at the start of the level

const Config = preload("res://scripts/config.gd")
const UiFont = preload("res://scripts/ui_font.gd")
const WorldBuilder = preload("res://scripts/world_builder.gd")
const LobbyBuilder = preload("res://scripts/lobby_builder.gd")
const Weather = preload("res://scripts/weather.gd")
const Level2Builder = preload("res://scripts/level2_builder.gd")
const PlayerRig = preload("res://scripts/player_rig.gd")
const Mirror = preload("res://scripts/mirror.gd")
const OwnerMod = preload("res://scripts/owner_mod.gd")
const Monster = preload("res://scripts/monster.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

enum Phase { LOBBY, COUNTDOWN, TRANSITION, PLAYING }

var xr_active: bool = false
var xr_interface: XRInterface = null

var phase: int = Phase.LOBBY
var level_root: Node3D
var world = null
var lobby = null
var mirror = null
var owner_mod = null
var level2 = null
var weather = null
var level_num: int = 1
var player = null
var monster = null

var caught_count: int = 0       # this session
var escapes: int = 0            # this session
var best_distance: float = 0.0
var is_caught: bool = false
var player_safe: bool = true
var stats: Dictionary = {"runs": 0, "escapes": 0, "caught": 0}

var countdown_left: float = 0.0
var _door_opened: bool = false
var _last_tick: int = -1
var _press_cooldown: float = 0.0

var _fade_quad: MeshInstance3D
var _fade_mat: StandardMaterial3D
var _wind: AudioStreamPlayer
var _heartbeat: AudioStreamPlayer
var _scare: AudioStreamPlayer
var _catch: AudioStreamPlayer
var _last_scare_ms: int = -100000


func _ready() -> void:
	var t0: int = Time.get_ticks_msec()
	xr_active = _init_xr()
	_load_stats()

	level_root = Node3D.new()
	level_root.name = "Level"
	add_child(level_root)
	world = WorldBuilder.new()
	world.build(level_root)

	lobby = LobbyBuilder.new()
	lobby.build(self)
	# A mirror beside the spawn, angled to face it.
	mirror = Mirror.new()
	mirror.build(lobby.root, Vector3(-2.3, 0.0, 5.6), atan2(2.3, 2.9))
	for post: Vector2 in mirror.post_positions():
		lobby.obstacles.add(post, 0.45, 5.0)
	level2 = Level2Builder.new()
	level2.build(self)
	weather = Weather.new()
	add_child(weather)

	player = PlayerRig.new()
	player.xr_active = xr_active
	add_child(player)

	monster = Monster.new()
	monster.obstacles = world.obstacles
	add_child(monster)
	monster.chase_started.connect(_on_chase_started)
	monster.gave_up.connect(_on_gave_up)
	monster.caught_player.connect(_on_caught)

	_build_camera_overlays()
	_build_audio()
	owner_mod = OwnerMod.new()
	owner_mod.main = self
	add_child(owner_mod)

	enter_lobby()
	print("Startup built in %d ms" % (Time.get_ticks_msec() - t0))

	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--autotest" in args:
		var test = load("res://scripts/autotest.gd").new()
		test.main = self
		add_child(test)
	if "--ownertest" in args:
		var otest = load("res://scripts/owner_test.gd").new()
		otest.main = self
		add_child(otest)
	if "--gorillatest" in args:
		var gtest = load("res://scripts/gorilla_test.gd").new()
		gtest.main = self
		add_child(gtest)
	if "--lobbytest" in args:
		var ltest = load("res://scripts/lobby_test.gd").new()
		ltest.main = self
		add_child(ltest)
	if "--signtest" in args:
		var stest = load("res://scripts/sign_test.gd").new()
		stest.main = self
		add_child(stest)
	if "--objtest" in args:
		var otest = load("res://scripts/objective_test.gd").new()
		otest.main = self
		add_child(otest)
	for a: String in args:
		if a.begins_with("--shots="):
			var shots = load("res://scripts/devshots.gd").new()
			shots.main = self
			add_child(shots)


func _init_xr() -> bool:
	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface != null:
		if not xr_interface.is_initialized():
			xr_interface.initialize()
		if xr_interface.is_initialized():
			get_viewport().use_xr = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			print("OpenXR initialised")
			return true
	print("OpenXR not available - using keyboard and mouse")
	return false


# ------------------------------------------------------------------- stats

func _load_stats() -> void:
	if FileAccess.file_exists("user://stats.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://stats.json"))
		if parsed is Dictionary:
			for k: String in stats:
				if parsed.has(k):
					stats[k] = int(parsed[k])


func _save_stats() -> void:
	var f := FileAccess.open("user://stats.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats))


# --------------------------------------------------------- overlays / audio

func _build_camera_overlays() -> void:
	var cam: Camera3D = player.camera

	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 4.0)
	_fade_mat = StandardMaterial3D.new()
	_fade_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fade_mat.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_mat.no_depth_test = true
	_fade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fade_mat.render_priority = 10
	_fade_quad = MeshInstance3D.new()
	_fade_quad.mesh = quad
	_fade_quad.material_override = _fade_mat
	_fade_quad.position = Vector3(0.0, 0.0, -0.2)
	_fade_quad.visible = false
	cam.add_child(_fade_quad)


func _build_audio() -> void:
	_wind = AudioStreamPlayer.new()
	_wind.stream = AudioGen.wind()
	_wind.volume_db = -14.0
	add_child(_wind)

	_heartbeat = AudioStreamPlayer.new()
	_heartbeat.stream = AudioGen.heartbeat()
	_heartbeat.volume_db = -80.0
	add_child(_heartbeat)
	_heartbeat.play()

	_scare = AudioStreamPlayer.new()
	_scare.stream = AudioGen.scream()
	_scare.volume_db = 5.0
	add_child(_scare)
	_catch = AudioStreamPlayer.new()
	_catch.stream = AudioGen.catch_sting()
	_catch.volume_db = 6.0
	add_child(_catch)


func _fade_to(alpha: float, seconds: float) -> Tween:
	_fade_quad.visible = true
	var tw: Tween = create_tween()
	tw.tween_property(_fade_mat, "albedo_color:a", alpha, seconds)
	return tw


# ------------------------------------------------------------- environments

## Puts the right lighting back for where the player is (after the owner's full-bright).
func restore_environment() -> void:
	if phase == Phase.PLAYING and level_num == 1:
		world.apply_level_environment()
	elif phase == Phase.PLAYING and level_num == 2:
		_env_level2()
	else:
		_env_lobby()


func current_spawn() -> Vector2:
	if phase == Phase.PLAYING:
		return Config.SPAWN if level_num == 1 else level2.spawn_world()
	return lobby.spawn_world()


func _env_lobby() -> void:
	var e: Environment = world.environment
	e.background_color = Color(0.02, 0.015, 0.015)
	e.ambient_light_color = Color(0.34, 0.29, 0.26)
	e.ambient_light_energy = 0.4
	e.fog_light_color = Color(0.05, 0.035, 0.03)
	e.fog_density = 0.03


func _env_level2() -> void:
	var e: Environment = world.environment
	e.background_color = Color(0.015, 0.015, 0.02)
	e.ambient_light_color = Color(0.5, 0.52, 0.58)
	e.ambient_light_energy = 0.6
	e.fog_light_color = Color(0.05, 0.05, 0.06)
	e.fog_density = 0.016


# --------------------------------------------------------------- scene flow

func enter_lobby() -> void:
	phase = Phase.LOBBY
	level_num = 1
	is_caught = false
	level_root.visible = false
	level2.set_active(false)
	weather.set_active(false)
	monster.visible = false
	monster.process_mode = Node.PROCESS_MODE_DISABLED
	lobby.set_active(true)
	lobby.press_button_visual(false)
	lobby.set_stats(stats["runs"], stats["escapes"], stats["caught"])
	_env_lobby()
	_wind.stop()
	_heartbeat.volume_db = -80.0
	player.obstacles = lobby.obstacles
	player.bound_center = Vector2(Config.LOBBY_CENTER.x, Config.LOBBY_CENTER.z)
	player.bound_radius = Config.LOBBY_RADIUS
	player.enabled = true
	player.reset_motion()
	player.rotation = Vector3.ZERO
	player.teleport_to(lobby.spawn_world())
	_door_opened = false
	_last_tick = -1


func enter_level() -> void:
	phase = Phase.PLAYING
	level_num = 1
	is_caught = false
	player_safe = true
	level_root.visible = true
	level2.set_active(false)
	weather.set_active(true)
	world.reset_objectives()
	monster.configure(Vector2.ZERO, Config.MAP_RADIUS, Config.MONSTER_KEEP_OUT, Vector2(80.0, 150.0), Vector2(50.0, 185.0))
	monster.obstacles = world.obstacles
	monster.visible = true
	monster.process_mode = Node.PROCESS_MODE_INHERIT
	lobby.set_active(false)
	world.apply_level_environment()
	_wind.play()
	player.obstacles = world.obstacles
	player.bound_center = Vector2.ZERO
	player.bound_radius = Config.MAP_RADIUS
	player.enabled = true
	player.reset_motion()
	player.rotation = Vector3.ZERO
	player.stamina = Config.STAMINA_MAX
	player.teleport_to(Config.SPAWN)
	monster.reset()
	stats["runs"] += 1
	_save_stats()


func enter_level2() -> void:
	phase = Phase.PLAYING
	level_num = 2
	is_caught = false
	player_safe = true
	level_root.visible = false
	lobby.set_active(false)
	level2.set_active(true)
	weather.set_active(false)
	level2.randomize_exit()
	_env_level2()
	_wind.stop()
	_heartbeat.volume_db = -80.0
	monster.configure(level2.center2, Config.LEVEL2_RADIUS - 1.0, Config.LEVEL2_KEEP_OUT, Vector2(24.0, 44.0), Vector2(12.0, 52.0))
	monster.obstacles = level2.obstacles
	monster.visible = true
	monster.process_mode = Node.PROCESS_MODE_INHERIT
	player.obstacles = level2.obstacles
	player.bound_center = level2.center2
	player.bound_radius = Config.LEVEL2_RADIUS
	player.enabled = true
	player.reset_motion()
	player.rotation = Vector3.ZERO
	player.teleport_to(level2.spawn_world())
	monster.reset()


## Used by the developer screenshot tool.
func dev_show(mode: String) -> void:
	if mode == "lobby":
		enter_lobby()
	elif mode == "level2":
		enter_level()
		enter_level2()
	else:
		enter_level()


func start_countdown() -> void:
	if phase != Phase.LOBBY:
		return
	phase = Phase.COUNTDOWN
	countdown_left = float(Config.COUNTDOWN_SECONDS)
	_door_opened = false
	_last_tick = -1
	lobby.press_button_visual(true)
	pass   # no beeps


func leave_level() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.TRANSITION
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.6)
	tw.tween_callback(enter_lobby)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _enter_vent() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.TRANSITION
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.8)
	tw.tween_callback(enter_level2)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.0)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _finish_level2() -> void:
	if phase != Phase.PLAYING:
		return
	stats["escapes"] += 1
	_save_stats()
	leave_level()


func _begin_launch() -> void:
	phase = Phase.TRANSITION
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.7)
	tw.tween_callback(enter_level)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.0)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


## Called every frame with the world positions of both fists.
func check_buttons(hands: Array) -> void:
	# Generators: punch the button once to switch it on.
	if phase == Phase.PLAYING and level_num == 1 and not is_caught:
		for h: Vector3 in hands:
			for i in world.generators.size():
				if h.distance_to(world.generators[i]["button_pos"]) < 0.32:
					world.switch_on(i)
	if _press_cooldown > 0.0:
		return
	for h: Vector3 in hands:
		if phase == Phase.LOBBY and h.distance_to(lobby.start_button_pos) < 0.22:
			_press_cooldown = 1.0
			start_countdown()
			return
		if phase == Phase.PLAYING and not is_caught:
			var leave_pos: Vector3 = world.exit_button_pos if level_num == 1 else level2.leave_button_pos
			if h.distance_to(leave_pos) < 0.22:
				_press_cooldown = 1.0
				leave_level()
				return


# ------------------------------------------------------------------ game loop

func _process(delta: float) -> void:
	_press_cooldown = maxf(0.0, _press_cooldown - delta)
	if phase == Phase.LOBBY or phase == Phase.COUNTDOWN or phase == Phase.PLAYING:
		check_buttons([player.fist_world(0), player.fist_world(1), player.loco.follower[0], player.loco.follower[1]])

	if phase == Phase.COUNTDOWN:
		_run_countdown(delta)
	lobby.update(delta, phase == Phase.COUNTDOWN)
	mirror.update(player, lobby.root.visible)
	level2.update(delta)
	weather.global_position = player.camera.global_position

	var head: Vector2 = player.head_pos2()
	if phase == Phase.PLAYING:
		_run_level(delta, head)


func _run_countdown(delta: float) -> void:
	countdown_left -= delta
	var tick: int = ceili(countdown_left)
	if tick != _last_tick and tick >= 1:
		_last_tick = tick
		UiFont.set_text(lobby.countdown_label, str(tick))
		pass   # no beeps
	if not _door_opened and countdown_left <= 2.6:
		_door_opened = true
		lobby.open_door(2.4, get_tree())
	if countdown_left <= 0.0:
		UiFont.set_text(lobby.countdown_label, "GO")
		_begin_launch()


func _run_level(delta: float, head: Vector2) -> void:
	var center: Vector2 = Vector2.ZERO if level_num == 1 else level2.center2
	var safe_r: float = Config.SAFE_RADIUS if level_num == 1 else Config.LEVEL2_SAFE_RADIUS
	var dist_center: float = head.distance_to(center)
	player_safe = dist_center < safe_r
	best_distance = maxf(best_distance, dist_center)

	if not is_caught:
		if level_num == 1 and world.vent_open and head.distance_to(world.vent_pos) < 1.0 and player.camera.global_position.y < 2.4:
			_enter_vent()
			return
		if level_num == 2 and head.distance_to(level2.exit_pos) < 2.4:
			_finish_level2()
			return

	if not is_caught and not owner_mod.freeze_monster:
		monster.update_ai(delta, head, player_safe)

	_update_heartbeat(head)


func _update_heartbeat(head: Vector2) -> void:
	var hunting: bool = monster.state == Monster.State.CHASE or monster.state == Monster.State.WINDUP
	if hunting and not is_caught:
		var d: float = head.distance_to(monster.pos2)
		var closeness: float = clampf((60.0 - d) / 55.0, 0.0, 1.0)
		_heartbeat.volume_db = lerpf(-30.0, 0.0, closeness)
		_heartbeat.pitch_scale = lerpf(0.9, 1.7, closeness)
	else:
		_heartbeat.volume_db = move_toward(_heartbeat.volume_db, -80.0, 1.5)


# ------------------------------------------------------------------- events

func _on_chase_started() -> void:
	# A loud shriek the moment it spots you (no text - sound only).
	var now: int = Time.get_ticks_msec()
	if now - _last_scare_ms > 4000 and not is_caught:
		_last_scare_ms = now
		_scare.play()


func _on_gave_up() -> void:
	escapes += 1
	stats["escapes"] += 1
	_save_stats()


func _on_caught() -> void:
	if is_caught or owner_mod.god:
		return
	is_caught = true
	_scare.stop()
	_catch.play()
	caught_count += 1
	stats["caught"] += 1
	_save_stats()
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.35)
	tw.tween_interval(2.2)
	tw.tween_callback(_respawn)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _respawn() -> void:
	if phase != Phase.PLAYING:
		return
	player.reset_motion()
	player.teleport_to(Config.SPAWN if level_num == 1 else level2.spawn_world())
	player.stamina = Config.STAMINA_MAX
	monster.reset()
	player_safe = true
	player.enabled = true
	is_caught = false
