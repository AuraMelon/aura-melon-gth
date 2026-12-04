extends Node3D
## Monster Escape VR - game controller.
## Builds the world, the player rig, the monster and the wrist HUD, then runs the rules:
##   - inside the safe zone you can't be caught
##   - step outside and the monster hunts you
##   - if it catches you, you wake up back at the campfire

const Config = preload("res://scripts/config.gd")
const WorldBuilder = preload("res://scripts/world_builder.gd")
const PlayerRig = preload("res://scripts/player_rig.gd")
const Monster = preload("res://scripts/monster.gd")
const Minimap = preload("res://scripts/minimap.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

var xr_active: bool = false
var xr_interface: XRInterface = null

var world = null
var player = null
var monster = null

var caught_count: int = 0
var escapes: int = 0
var best_distance: float = 0.0
var is_caught: bool = false
var player_safe: bool = true

var _minimap = null
var _status_label: Label3D
var _message_label: Label3D
var _fade_quad: MeshInstance3D
var _fade_mat: StandardMaterial3D
var _heartbeat: AudioStreamPlayer
var _message_timer: float = 0.0
var _hud_timer: float = 0.0
var _clock: float = 0.0


func _ready() -> void:
	xr_active = _init_xr()

	world = WorldBuilder.new()
	world.build(self)

	player = PlayerRig.new()
	player.xr_active = xr_active
	player.obstacles = world.obstacles
	add_child(player)
	player.teleport_to(Config.SPAWN)

	monster = Monster.new()
	monster.obstacles = world.obstacles
	add_child(monster)
	monster.chase_started.connect(_on_chase_started)
	monster.gave_up.connect(_on_gave_up)
	monster.caught_player.connect(_on_caught)

	_build_wrist_hud()
	_build_camera_overlays()
	_build_audio()

	if xr_active:
		_show_message("Welcome, gorilla.\nPush your fists off the ground to move.\nStay inside the green ring - the monster hunts anyone outside it.", 10.0)
	else:
		_show_message("Welcome. Stay inside the green ring.\nThe monster hunts anyone outside it.", 9.0)

	if "--autotest" in OS.get_cmdline_user_args():
		var test = load("res://scripts/autotest.gd").new()
		test.main = self
		add_child(test)
	if "--gorillatest" in OS.get_cmdline_user_args():
		var gtest = load("res://scripts/gorilla_test.gd").new()
		gtest.main = self
		add_child(gtest)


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


# ---------------------------------------------------------------------- HUD

func _build_wrist_hud() -> void:
	var anchor: Node3D = player.hud_anchor

	var vp := SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	_minimap = Minimap.new()
	_minimap.size = Vector2(256.0, 256.0)
	_minimap.landmarks = world.landmarks
	vp.add_child(_minimap)

	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.albedo_texture = vp.get_texture()
	qm.disable_fog = true
	var map_node := MeshInstance3D.new()
	map_node.mesh = quad
	map_node.material_override = qm
	map_node.position = Vector3(0.0, 0.07, 0.02)
	map_node.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	anchor.add_child(map_node)

	_status_label = Label3D.new()
	_status_label.pixel_size = 0.0006
	_status_label.font_size = 48
	_status_label.outline_size = 8
	_status_label.no_depth_test = true
	_status_label.fixed_size = false
	_status_label.render_priority = 5
	_status_label.position = Vector3(0.0, 0.07, -0.15)
	_status_label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	anchor.add_child(_status_label)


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
	var wind := AudioStreamPlayer.new()
	wind.stream = AudioGen.wind()
	wind.volume_db = -14.0
	add_child(wind)
	wind.play()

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


# ------------------------------------------------------------------ game loop

func _process(delta: float) -> void:
	_clock += delta
	var head: Vector2 = player.head_pos2()
	var dist_center: float = head.length()
	var was_safe: bool = player_safe
	player_safe = dist_center < Config.SAFE_RADIUS
	best_distance = maxf(best_distance, dist_center)

	if not is_caught:
		monster.update_ai(delta, head, player_safe)

	if was_safe and not player_safe and not is_caught:
		_show_message("DANGER! Something is hunting you.\nRun back to the green ring!", 4.0, Config.DANGER_COLOR)

	if world.fire_light != null:
		world.fire_light.light_energy = 3.0 + sin(_clock * 13.0) * 0.4 + sin(_clock * 7.3) * 0.3

	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0:
			_message_label.visible = false

	_update_heartbeat(head)

	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.1
		_update_hud(head)


func _update_heartbeat(head: Vector2) -> void:
	var hunting: bool = monster.state == Monster.State.CHASE or monster.state == Monster.State.WINDUP
	if hunting and not is_caught:
		var d: float = head.distance_to(monster.pos2)
		var closeness: float = clampf((60.0 - d) / 55.0, 0.0, 1.0)
		_heartbeat.volume_db = lerpf(-30.0, 0.0, closeness)
		_heartbeat.pitch_scale = lerpf(0.9, 1.7, closeness)
	else:
		_heartbeat.volume_db = move_toward(_heartbeat.volume_db, -80.0, 1.5)


func _update_hud(head: Vector2) -> void:
	var d: float = head.distance_to(monster.pos2)
	var bars: int = clampi(roundi(player.stamina / Config.STAMINA_MAX * 10.0), 0, 10)
	var lines := PackedStringArray()
	if player_safe:
		lines.append("SAFE")
	else:
		lines.append("DANGER")
	lines.append("Monster: %d m (%s)" % [roundi(d), monster.state_name()])
	if not xr_active:
		lines.append("Stamina [%s%s]" % ["#".repeat(bars), "-".repeat(10 - bars)])
	lines.append("Escapes %d   Caught %d" % [escapes, caught_count])
	_status_label.text = "\n".join(lines)
	_status_label.modulate = Config.SAFE_COLOR if player_safe else Config.DANGER_COLOR

	_minimap.player_pos = head
	_minimap.player_dir = player.head_forward2()
	_minimap.monster_pos = monster.pos2
	_minimap.monster_visible = d < 45.0


# ------------------------------------------------------------------- events

func _on_chase_started() -> void:
	_show_message("RUN!\nGet back inside the green ring!", 4.0, Config.DANGER_COLOR)


func _on_gave_up() -> void:
	escapes += 1
	_show_message("You made it back.\nIt lost you... for now.", 4.0, Config.SAFE_COLOR)


func _on_caught() -> void:
	if is_caught:
		return
	is_caught = true
	caught_count += 1
	player.enabled = false
	_show_message("YOU WERE CAUGHT!", 99.0, Config.DANGER_COLOR)
	_fade_quad.visible = true
	var tw: Tween = create_tween()
	tw.tween_property(_fade_mat, "albedo_color:a", 1.0, 0.35)
	tw.tween_interval(2.2)
	tw.tween_callback(_respawn)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


func _respawn() -> void:
	player.reset_motion()
	player.teleport_to(Config.SPAWN)
	player.stamina = Config.STAMINA_MAX
	monster.reset()
	player_safe = true
	player.enabled = true
	is_caught = false
	_show_message("You woke up back at the campfire.\nStay in the ring... or explore if you dare.", 6.0)
