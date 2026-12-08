extends Node3D
## Modded by Aura Melon - a golden-hour neighbourhood you explore with gorilla-style arm movement.
## You arrive on a snowy island at dusk; drop into the glowing hole and you wake up in a sunny
## backyard. From there the whole street is yours: lawns, fences, roofs, chimneys, trees,
## a tire swing, a sprinkler, a creek and a footbridge.

const Config = preload("res://scripts/config.gd")
const PlayerRig = preload("res://scripts/player_rig.gd")
const Neighbourhood = preload("res://scripts/world/neighbourhood.gd")
const Intro = preload("res://scripts/world/intro.gd")
const Props = preload("res://scripts/world/props.gd")
const Forest = preload("res://scripts/world/forest.gd")
const Dreamcore = preload("res://scripts/world/dreamcore.gd")

enum Place { INTRO, FALLING, TOWN, FOREST, WARPING, DREAM, SLIDING }

var xr_active: bool = false
var player = null
var town = null
var intro = null
var forest = null
var dreamcore = null
var place: int = Place.INTRO

var world_env: WorldEnvironment
var env_day: Environment
var env_dusk: Environment
var env_indoor: Environment
var env_forest: Environment
var env_dream: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var _fade_quad: MeshInstance3D
var _fade_mat: StandardMaterial3D
var _ambience: AudioStreamPlayer
var _dream_music: AudioStreamPlayer
var _whoosh: AudioStreamPlayer
var _taps: Array[AudioStreamPlayer3D] = []
var _tap_i: int = 0
var _motes: CPUParticles3D


func _ready() -> void:
	var t0: int = Time.get_ticks_msec()
	xr_active = _init_xr()
	_build_environment()
	town = Neighbourhood.new()
	town.build(self)
	var props := Props.new()
	props.name = "Props"
	add_child(props)
	props.setup(town.animated, town.geo.mats)
	intro = Intro.new()
	intro.build(self, Config.INTRO_CENTER)
	forest = Forest.new()
	forest.name = "Forest"
	add_child(forest)
	forest.build(Config.FOREST_CENTER)
	dreamcore = Dreamcore.new()
	dreamcore.name = "Dreamcore"
	add_child(dreamcore)
	dreamcore.build(self, Config.DREAM_CENTER)
	forest.caught.connect(_on_forest_caught)

	player = PlayerRig.new()
	player.xr_active = xr_active
	add_child(player)
	player.hand_tapped.connect(_on_tap)
	_build_overlay()
	_build_audio()
	_build_motes()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--town" in args:
		go_town(false)
	elif "--forest" in args:
		go_forest(false)
	else:
		go_intro()
	print("Startup built in %d ms" % (Time.get_ticks_msec() - t0))
	if "--worldtest" in args:
		var t = load("res://scripts/tests/world_test.gd").new()
		t.main = self
		add_child(t)
	if "--shots" in args:
		var sh = load("res://scripts/tests/shots.gd").new()
		sh.main = self
		add_child(sh)
	if "--gorillatest" in args:
		var g = load("res://scripts/tests/gorilla_test.gd").new()
		g.main = self
		add_child(g)
	if "--dreamshot" in args:
		var d = load("res://scripts/tests/dreamshot.gd").new()
		d.main = self
		add_child(d)


func _init_xr() -> bool:
	var xr := XRServer.find_interface("OpenXR")
	if xr != null:
		if not xr.is_initialized():
			xr.initialize()
		if xr.is_initialized():
			get_viewport().use_xr = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			print("OpenXR initialised")
			return true
	print("OpenXR not available - using keyboard and mouse")
	return false


# ------------------------------------------------------------- environment

func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	add_child(world_env)
	# Golden hour: low warm sun straight down the street, warm haze, bloom.
	env_day = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.36, 0.52, 0.78)
	sm.sky_horizon_color = Color(1.0, 0.78, 0.5)
	sm.sky_curve = 0.12
	sm.ground_bottom_color = Color(0.35, 0.3, 0.22)
	sm.ground_horizon_color = Color(1.0, 0.78, 0.5)
	sm.sun_angle_max = 40.0
	sm.sun_curve = 0.08
	sky.sky_material = sm
	env_day.background_mode = Environment.BG_SKY
	env_day.sky = sky
	env_day.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env_day.ambient_light_energy = 0.75
	env_day.ambient_light_sky_contribution = 0.85
	env_day.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_day.tonemap_exposure = 1.05
	env_day.tonemap_white = 6.0
	env_day.fog_enabled = true
	env_day.fog_light_color = Color(1.0, 0.8, 0.52)
	env_day.fog_light_energy = 1.0
	env_day.fog_sun_scatter = 0.75
	env_day.fog_density = 0.0042
	env_day.fog_sky_affect = 0.25
	env_day.glow_enabled = true
	env_day.glow_intensity = 0.8
	env_day.glow_strength = 1.0
	env_day.glow_bloom = 0.0
	env_day.glow_hdr_threshold = 0.9
	env_day.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env_day.adjustment_enabled = true
	env_day.adjustment_saturation = 1.12
	env_day.adjustment_contrast = 1.05
	# Dusk on the snowy island.
	env_dusk = Environment.new()
	var sky2 := Sky.new()
	var sm2 := ProceduralSkyMaterial.new()
	sm2.sky_top_color = Color(0.05, 0.07, 0.18)
	sm2.sky_horizon_color = Color(0.25, 0.3, 0.55)
	sm2.ground_bottom_color = Color(0.02, 0.02, 0.05)
	sm2.ground_horizon_color = Color(0.25, 0.3, 0.55)
	sm2.sun_angle_max = 5.0
	sky2.sky_material = sm2
	env_dusk.background_mode = Environment.BG_SKY
	env_dusk.sky = sky2
	env_dusk.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_dusk.ambient_light_color = Color(0.45, 0.52, 0.8)
	env_dusk.ambient_light_energy = 0.55
	env_dusk.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_dusk.fog_enabled = true
	env_dusk.fog_light_color = Color(0.12, 0.15, 0.3)
	env_dusk.fog_density = 0.03
	env_dusk.glow_enabled = true
	env_dusk.glow_intensity = 0.9
	env_dusk.glow_bloom = 0.2
	env_dusk.glow_hdr_threshold = 0.8

	# Inside the black house: same sky through the windows but much less light bouncing around.
	env_indoor = env_day.duplicate() as Environment
	env_indoor.ambient_light_energy = 0.22
	env_indoor.fog_density = 0.004
	# The dark forest: almost black, thick fog close around you.
	env_forest = Environment.new()
	env_forest.background_mode = Environment.BG_COLOR
	env_forest.background_color = Color(0.03, 0.036, 0.05)
	env_forest.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_forest.ambient_light_color = Color(0.4, 0.45, 0.6)
	env_forest.ambient_light_energy = 0.32
	env_forest.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_forest.fog_enabled = true
	env_forest.fog_light_color = Color(0.03, 0.036, 0.05)
	env_forest.fog_light_energy = 1.0
	env_forest.fog_density = 0.065
	env_dream = Environment.new()
	env_dream.background_mode = Environment.BG_COLOR
	env_dream.background_color = Color(0.03, 0.05, 0.07)
	env_dream.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_dream.ambient_light_color = Color(0.5, 0.65, 0.75)
	env_dream.ambient_light_energy = 0.5
	env_dream.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_dream.fog_enabled = true
	env_dream.fog_light_color = Color(0.08, 0.12, 0.16)
	env_dream.fog_density = 0.022
	env_dream.glow_enabled = true
	env_dream.glow_intensity = 0.5
	env_dream.glow_bloom = 0.15

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.78, 0.52)
	sun.light_energy = 2.1
	sun.rotation = Vector3(deg_to_rad(-13.0), deg_to_rad(-78.0), 0.0)   # low in the west, down the street
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 38.0
	sun.shadow_blur = 1.5
	sun.shadow_bias = 0.06
	sun.light_angular_distance = 1.0
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.light_energy = 0.35
	moon.rotation = Vector3(deg_to_rad(-40.0), deg_to_rad(30.0), 0.0)
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(moon)


func _use_env(kind: String) -> void:
	match kind:
		"day": world_env.environment = env_day
		"indoor": world_env.environment = env_indoor
		"dusk": world_env.environment = env_dusk
		"forest": world_env.environment = env_forest
		"dream": world_env.environment = env_dream
	var day: bool = kind == "day" or kind == "indoor"
	sun.visible = day
	moon.visible = kind == "dusk" or kind == "forest"
	moon.light_energy = 0.35 if kind == "dusk" else 0.05
	_motes.emitting = kind == "day"


# --------------------------------------------------------------- overlays

func _build_overlay() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 4.0)
	_fade_mat = StandardMaterial3D.new()
	_fade_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fade_mat.albedo_color = Color(1.0, 0.95, 0.8, 0.0)
	_fade_mat.no_depth_test = true
	_fade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fade_mat.render_priority = 10
	_fade_quad = MeshInstance3D.new()
	_fade_quad.mesh = quad
	_fade_quad.material_override = _fade_mat
	_fade_quad.position = Vector3(0.0, 0.0, -0.15)
	_fade_quad.visible = false
	_fade_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.camera.add_child(_fade_quad)


## Golden pollen drifting in the sunlight around you.
func _build_motes() -> void:
	_motes = CPUParticles3D.new()
	_motes.amount = 70
	_motes.lifetime = 9.0
	_motes.preprocess = 9.0
	_motes.local_coords = false
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_motes.emission_box_extents = Vector3(7, 3, 7)
	_motes.direction = Vector3(0.3, 0.2, 0.1)
	_motes.spread = 180.0
	_motes.initial_velocity_min = 0.05
	_motes.initial_velocity_max = 0.2
	_motes.gravity = Vector3(0, -0.01, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = load("res://textures/glow.png")
	m.albedo_color = Color(1.0, 0.85, 0.5, 0.9)
	q.material = m
	_motes.mesh = q
	add_child(_motes)


func _build_audio() -> void:
	_ambience = AudioStreamPlayer.new()
	_ambience.stream = _loop("res://audio/ambience.wav")
	_ambience.volume_db = -6.0
	add_child(_ambience)
	_dream_music = AudioStreamPlayer.new()
	_dream_music.stream = _loop("res://audio/dream_music.wav")
	_dream_music.volume_db = -9.0
	add_child(_dream_music)
	_whoosh = AudioStreamPlayer.new()
	_whoosh.stream = load("res://audio/whoosh.wav")
	_whoosh.volume_db = -2.0
	add_child(_whoosh)
	for s: Dictionary in town.sound_spots:
		var a := AudioStreamPlayer3D.new()
		a.stream = _loop("res://audio/%s.wav" % s["stream"])
		a.volume_db = float(s["db"])
		a.unit_size = 4.0
		a.max_distance = float(s.get("range", 30.0))
		a.pitch_scale = float(s.get("pitch", 1.0))
		a.position = s["pos"]
		a.autoplay = true
		add_child(a)
	var hum := AudioStreamPlayer3D.new()
	hum.stream = _loop("res://audio/portal_hum.wav")
	hum.position = Config.INTRO_CENTER
	hum.unit_size = 3.0
	hum.max_distance = 30.0
	hum.volume_db = -4.0
	hum.autoplay = true
	add_child(hum)
	var tap: AudioStream = load("res://audio/tap.wav")
	for i in 4:
		var p := AudioStreamPlayer3D.new()
		p.stream = tap
		p.unit_size = 2.0
		p.max_distance = 12.0
		add_child(p)
		_taps.append(p)


func _loop(path: String) -> AudioStream:
	var s: AudioStreamWAV = load(path) as AudioStreamWAV
	if s != null:
		s = s.duplicate() as AudioStreamWAV
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.data.size() / 2
	return s


func _on_tap(_i: int, strength: float, pos: Vector3) -> void:
	var p: AudioStreamPlayer3D = _taps[_tap_i]
	_tap_i = (_tap_i + 1) % _taps.size()
	p.global_position = pos
	p.volume_db = linear_to_db(strength) - 2.0
	p.pitch_scale = randf_range(0.85, 1.15)
	p.play()


# ------------------------------------------------------------------- flow

func go_intro() -> void:
	place = Place.INTRO
	_use_env("dusk")
	_ambience.stop()
	forest.set_active(false, player)
	player.bound_center = Vector2(Config.INTRO_CENTER.x, Config.INTRO_CENTER.z)
	player.bound_radius = 16.0
	player.reset_motion()
	player.teleport_to(Vector2(intro.spawn.x, intro.spawn.z), intro.spawn_yaw, NAN, 22.0)   # drop in from the sky


func go_town(fade: bool = true) -> void:
	_enter_town(Vector2(town.spawn.x, town.spawn.z), town.spawn_yaw, fade)


## Arrive in the town at p (also used coming back from the forest, into the black house).
func _enter_town(p: Vector2, yaw: float, fade: bool, flash: Color = Color(1.0, 0.95, 0.8), from_y: float = NAN) -> void:
	place = Place.TOWN
	_use_env("day")
	forest.set_active(false, player)
	_ambience.play()
	player.bound_center = Vector2.ZERO
	player.bound_radius = Config.WORLD_RADIUS
	player.reset_motion()
	player.teleport_to(p, yaw, from_y)
	_fade_mat.albedo_color = Color(flash.r, flash.g, flash.b, _fade_mat.albedo_color.a)
	if fade:
		_fade_quad.visible = true
		_fade_mat.albedo_color.a = 1.0
		var tw: Tween = create_tween()
		tw.tween_interval(0.3)
		tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 2.2)
		tw.tween_callback(func() -> void: _fade_quad.visible = false)


## Through the toilet: the dark forest.
func go_forest(fade: bool = true) -> void:
	place = Place.FOREST
	_use_env("forest")
	_ambience.stop()
	forest.set_active(true, player)
	player.bound_center = Vector2(Config.FOREST_CENTER.x, Config.FOREST_CENTER.z)
	player.bound_radius = forest.RADIUS
	player.reset_motion()
	player.teleport_to(Vector2(forest.spawn.x, forest.spawn.z), randf() * TAU)
	if fade:
		_fade_quad.visible = true
		_fade_mat.albedo_color = Color(0.3, 0.6, 1.0, 1.0)
		var tw: Tween = create_tween()
		tw.tween_property(_fade_mat, "albedo_color", Color(0.0, 0.0, 0.0, 1.0), 0.6)
		tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 2.0)
		tw.tween_callback(func() -> void: _fade_quad.visible = false)


## Arrive in Dreamcore (bottom of the purple slide).
func go_dream(fade: bool = true) -> void:
	place = Place.DREAM
	_use_env("dream")
	_ambience.stop()
	forest.set_active(false, player)
	_dream_music.play()
	player.bound_center = Vector2(dreamcore.spawn.x, dreamcore.spawn.z)
	player.bound_radius = 60.0
	player.reset_motion()
	player.teleport_to(Vector2(dreamcore.spawn.x, dreamcore.spawn.z), 0.0)
	if fade:
		_fade_quad.visible = true
		_fade_mat.albedo_color = Color(0.45, 0.2, 0.62, 1.0)
		var tw: Tween = create_tween()
		tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.8)
		tw.tween_callback(func() -> void: _fade_quad.visible = false)


func ride_slide(from: Vector3) -> void:
	if place == Place.SLIDING:
		return
	place = Place.SLIDING
	player.enabled = false
	_whoosh.play()
	var tw: Tween = create_tween()
	var prev: Vector3 = player.global_position
	for i in range(1, 11):
		var t: float = float(i) / 10.0
		var ang: float = t * 3.0 * TAU
		var pz := Vector3(from.x + cos(ang) * 1.6, from.y - t * 9.0, from.z + sin(ang) * 1.6)
		tw.tween_method(_ride_to, prev, pz, 0.22)
		prev = pz
	tw.tween_callback(func() -> void:
		player.enabled = true
		_warp(Color(0.45, 0.2, 0.62), func() -> void: go_dream(true)))


func _ride_to(pos: Vector3) -> void:
	player.global_position = pos


## The forest chaser caught you: black-out scream, wake back at the forest entrance.
func _on_forest_caught() -> void:
	if place != Place.FOREST:
		return
	_warp(Color(0.0, 0.0, 0.0), func() -> void: go_forest(true))


## A quick flash into `then` (portal warps).
func _warp(col: Color, then: Callable) -> void:
	place = Place.WARPING
	_whoosh.play()
	_fade_quad.visible = true
	_fade_mat.albedo_color = Color(col.r, col.g, col.b, 0.0)
	var tw: Tween = create_tween()
	tw.tween_property(_fade_mat, "albedo_color:a", 1.0, 0.45)
	tw.tween_callback(then)


func _hand_or_head_near(p: Vector3, hand_r: float, head_r: float) -> bool:
	if player.camera.global_position.distance_to(p) < head_r:
		return true
	for i in 2:
		if player.fist_world(i).distance_to(p) < hand_r or player.loco.follower[i].distance_to(p) < hand_r:
			return true
	return false


func _process(_delta: float) -> void:
	var head: Vector3 = player.camera.global_position
	_motes.global_position = head
	if place == Place.INTRO:
		# Fell into the glowing hole?
		var off := Vector2(head.x - Config.INTRO_CENTER.x, head.z - Config.INTRO_CENTER.z)
		if head.y < Config.INTRO_CENTER.y - 1.2 and off.length() < intro.hole_r * 1.8:
			place = Place.FALLING
			_whoosh.play()
			_fade_quad.visible = true
			var tw: Tween = create_tween()
			tw.tween_property(_fade_mat, "albedo_color:a", 1.0, 0.9)
			tw.tween_callback(go_town)
	elif place == Place.TOWN:
		if head.y < -20.0:
			go_town()
		elif town.black != null:
			var inside: bool = town.black.contains(head)
			var want: Environment = env_indoor if inside else env_day
			if world_env.environment != want:
				world_env.environment = want
			# Hand (or head) into the swirling toilet: the forest.
			if inside and _hand_or_head_near(town.black.portal_pos, 0.3, 0.55):
				_warp(Color(0.3, 0.6, 1.0), func() -> void: go_forest(true))
	elif place == Place.FOREST:
		if head.y < -20.0:
			go_forest(false)
		elif _hand_or_head_near(forest.exit_pos + Vector3(0, 1.4, 0), 0.9, 1.3):
			_warp(Color(0.3, 0.6, 1.0), func() -> void:
				_enter_town(Vector2(town.black.return_spawn.x, town.black.return_spawn.z), town.black.return_yaw, true, Color(0.3, 0.6, 1.0), town.black.return_spawn.y + 1.2))
		elif forest.slide_base != Vector3.ZERO and Vector2(head.x - forest.slide_base.x, head.z - forest.slide_base.z).length() < 1.3 and head.y < forest.slide_base.y + 3.6:
			ride_slide(forest.slide_top)
	elif place == Place.DREAM:
		if head.y < -20.0:
			go_dream(false)
		elif _hand_or_head_near(dreamcore.exit_pos, 1.0, 1.3):
			_dream_music.stop()
			_warp(Color(0.3, 0.6, 1.0), func() -> void: go_forest(true))


