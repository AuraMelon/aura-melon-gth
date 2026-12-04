extends Node3D
## Monster Escape VR - game controller.
## Flow:  LOBBY -> (punch START) -> COUNTDOWN -> PLAYING -> (punch LEAVE LEVEL) -> LOBBY
## Rules inside the level:
##   - inside the safe zone you can't be caught
##   - step outside and the monster hunts you
##   - if it catches you, you wake up back at the campfire

const Config = preload("res://scripts/config.gd")
const WorldBuilder = preload("res://scripts/world_builder.gd")
const LobbyBuilder = preload("res://scripts/lobby_builder.gd")
const PlayerRig = preload("res://scripts/player_rig.gd")
const Monster = preload("res://scripts/monster.gd")
const Watch = preload("res://scripts/watch.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

enum Phase { LOBBY, COUNTDOWN, TRANSITION, PLAYING }

var xr_active: bool = false
var xr_interface: XRInterface = null

var phase: int = Phase.LOBBY
var level_root: Node3D
var world = null
var lobby = null
var player = null
var monster = null
var watch = null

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

var _message_label: Label3D
var _fade_quad: MeshInstance3D
var _fade_mat: StandardMaterial3D
var _wind: AudioStreamPlayer
var _heartbeat: AudioStreamPlayer
var _message_timer: float = 0.0
var _hud_timer: float = 0.0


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

	player = PlayerRig.new()
	player.xr_active = xr_active
	add_child(player)

	monster = Monster.new()
	monster.obstacles = world.obstacles
	level_root.add_child(monster)
	monster.chase_started.connect(_on_chase_started)
	monster.gave_up.connect(_on_gave_up)
	monster.caught_player.connect(_on_caught)

	watch = Watch.new()
	watch.setup(player.left_hand)
	_build_camera_overlays()
	_build_audio()

	enter_lobby()
	print("Startup built in %d ms" % (Time.get_ticks_msec() - t0))

	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--autotest" in args:
		var test = load("res://scripts/autotest.gd").new()
		test.main = self
		add_child(test)
	if "--gorillatest" in args:
		var gtest = load("res://scripts/gorilla_test.gd").new()
		gtest.main = self
		add_child(gtest)
	if "--lobbytest" in args:
		var ltest = load("res://scripts/lobby_test.gd").new()
		ltest.main = self
		add_child(ltest)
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

	_message_label = Label3D.new()
	_message_label.pixel_size = 0.0012
	_message_label.font_size = 48
	_message_label.outline_size = 10
	_message_label.no_depth_test = true
	_message_label.render_priority = 20
	_message_label.position = Vector3(0.0, -0.1, -1.2)
	_message_label.visible = false
	cam.add_child(_message_label)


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


func _show_message(text: String, seconds: float, color: Color = Color(1.0, 0.95, 0.8)) -> void:
	_message_label.text = text
	_message_label.modulate = color
	_message_label.visible = true
	_message_timer = seconds


func _fade_to(alpha: float, seconds: float) -> Tween:
	_fade_quad.visible = true
	var tw: Tween = create_tween()
	tw.tween_property(_fade_mat, "albedo_color:a", alpha, seconds)
	return tw


# ------------------------------------------------------------- environments

func _env_lobby() -> void:
	var e: Environment = world.environment
	e.background_color = Color(0.02, 0.015, 0.015)
	e.ambient_light_color = Color(0.34, 0.29, 0.26)
	e.ambient_light_energy = 0.9
	e.fog_light_color = Color(0.05, 0.035, 0.03)
	e.fog_density = 0.03


# --------------------------------------------------------------- scene flow

func enter_lobby() -> void:
	phase = Phase.LOBBY
	is_caught = false
	level_root.visible = false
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
	_message_label.visible = false
	_show_message("Welcome to the lobby.\nPunch the red button when you're ready.", 8.0)


func enter_level() -> void:
	phase = Phase.PLAYING
	is_caught = false
	player_safe = true
	level_root.visible = true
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
	if xr_active:
		_show_message("Welcome, gorilla.\nPush your fists off the ground to move.\nStay inside the green ring - the monster hunts anyone outside it.", 10.0)
	else:
		_show_message("Welcome. Stay inside the green ring.\nThe monster hunts anyone outside it.", 9.0)


## Used by the developer screenshot tool.
func dev_show(mode: String) -> void:
	if mode == "lobby":
		enter_lobby()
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
	lobby.beep(660.0)
	_message_label.visible = false


func leave_level() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.TRANSITION
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.6)
	tw.tween_callback(enter_lobby)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _begin_launch() -> void:
	phase = Phase.TRANSITION
	player.enabled = false
	var tw: Tween = _fade_to(1.0, 0.7)
	tw.tween_callback(enter_level)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.0)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


## Called every frame with the world positions of both fists.
func check_buttons(hands: Array) -> void:
	if _press_cooldown > 0.0:
		return
	for h: Vector3 in hands:
		if phase == Phase.LOBBY and h.distance_to(lobby.start_button_pos) < 0.22:
			_press_cooldown = 1.0
			start_countdown()
			return
		if phase == Phase.PLAYING and not is_caught and h.distance_to(world.exit_button_pos) < 0.22:
			_press_cooldown = 1.0
			leave_level()
			return


# ------------------------------------------------------------------ game loop

func _process(delta: float) -> void:
	_press_cooldown = maxf(0.0, _press_cooldown - delta)
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0:
			_message_label.visible = false

	if phase == Phase.LOBBY or phase == Phase.COUNTDOWN or phase == Phase.PLAYING:
		check_buttons([player.left_hand.global_position, player.right_hand.global_position])

	if phase == Phase.COUNTDOWN:
		_run_countdown(delta)
	lobby.update(delta, phase == Phase.COUNTDOWN)

	var head: Vector2 = player.head_pos2()
	if phase == Phase.PLAYING:
		_run_level(delta, head)

	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.066
		_update_watch(head)


func _run_countdown(delta: float) -> void:
	countdown_left -= delta
	var tick: int = ceili(countdown_left)
	if tick != _last_tick and tick >= 1:
		_last_tick = tick
		lobby.countdown_label.text = str(tick)
		lobby.beep(520.0 + float(Config.COUNTDOWN_SECONDS - tick) * 90.0)
	if not _door_opened and countdown_left <= 2.6:
		_door_opened = true
		lobby.open_door(2.4, get_tree())
	if countdown_left <= 0.0:
		lobby.countdown_label.text = "GO"
		_begin_launch()


func _run_level(delta: float, head: Vector2) -> void:
	var dist_center: float = head.length()
	var was_safe: bool = player_safe
	player_safe = dist_center < Config.SAFE_RADIUS
	best_distance = maxf(best_distance, dist_center)

	if not is_caught:
		monster.update_ai(delta, head, player_safe)

	if was_safe and not player_safe and not is_caught:
		_show_message("DANGER! Something is hunting you.\nRun back to the green ring!", 4.0, Config.DANGER_COLOR)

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


func _update_watch(head: Vector2) -> void:
	var in_level: bool = phase == Phase.PLAYING or (phase == Phase.TRANSITION and level_root.visible)
	var f: Vector2 = player.head_forward2()
	var d: float = head.distance_to(monster.pos2) if in_level else 999.0
	var hunted: bool = in_level and (monster.state == Monster.State.CHASE or monster.state == Monster.State.WINDUP)
	var status: String = "SAFE"
	if hunted:
		status = "RUN!"
	elif not player_safe:
		status = "DANGER"
	watch.update_face({
		"mode": "level" if in_level else "lobby",
		"player_pos": head,
		"heading_deg": rad_to_deg(atan2(f.x, -f.y)),
		"monster_pos": monster.pos2,
		"monster_dist": d,
		"monster_active": in_level,
		"hunted": hunted,
		"safe": player_safe,
		"status_text": status,
		"countdown": ceili(countdown_left) if phase == Phase.COUNTDOWN else -1,
		"caught": stats["caught"],
		"escapes": stats["escapes"],
		"landmarks": world.landmarks,
	})


# ------------------------------------------------------------------- events

func _on_chase_started() -> void:
	_show_message("RUN!\nGet back inside the green ring!", 4.0, Config.DANGER_COLOR)


func _on_gave_up() -> void:
	escapes += 1
	stats["escapes"] += 1
	_save_stats()
	_show_message("You made it back.\nIt lost you... for now.", 4.0, Config.SAFE_COLOR)


func _on_caught() -> void:
	if is_caught:
		return
	is_caught = true
	caught_count += 1
	stats["caught"] += 1
	_save_stats()
	player.enabled = false
	_show_message("YOU WERE CAUGHT!", 99.0, Config.DANGER_COLOR)
	var tw: Tween = _fade_to(1.0, 0.35)
	tw.tween_interval(2.2)
	tw.tween_callback(_respawn)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _respawn() -> void:
	if phase != Phase.PLAYING:
		return
	player.reset_motion()
	player.teleport_to(Config.SPAWN)
	player.stamina = Config.STAMINA_MAX
	monster.reset()
	player_safe = true
	player.enabled = true
	is_caught = false
	_show_message("You woke up back at the campfire.\nStay in the ring... or explore if you dare.", 6.0)
