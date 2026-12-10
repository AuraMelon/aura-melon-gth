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
const Vortex = preload("res://scripts/world/vortex.gd")
const Slide = preload("res://scripts/world/slide.gd")
const OwnerMenu = preload("res://scripts/owner_menu.gd")

enum Place { INTRO, FALLING, TOWN, FOREST, WARPING, DREAM, SLIDING }

var xr_active: bool = false
var player = null
var town = null
var intro = null
var forest = null
var dreamcore = null
var tunnel = null
var slide = null
var _sliding: bool = false
var _sl_s: float = 0.0
var _sl_v: float = 0.0
var _sl_bank: float = 0.0
var _sl_switched: bool = false
var _sl_t: float = 0.0
var _ride_light: OmniLight3D
var max_ride_jump: float = 0.0       # tests: biggest single-frame jump of the head while sliding
var owner_menu = null
var place: int = Place.INTRO

var world_env: WorldEnvironment
var env_day: Environment
var env_dusk: Environment
var env_indoor: Environment
var env_forest: Environment
var env_dream: Environment
var env_underwater: Environment
var env_tunnel: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var _fade_quad: MeshInstance3D
var _fade_mat: StandardMaterial3D
var _ambience: AudioStreamPlayer
var _dream_music: AudioStreamPlayer
var _switch: AudioStreamPlayer
var _torch: SpotLight3D
var env_dream_dark: Environment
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
	# Dreamcore lies deep under the ground beyond the forest's edge, at the bottom of the slide.
	var t_dc: int = Time.get_ticks_msec()
	dreamcore.build(self, forest.hole_pos + Config.DREAM_FROM_HOLE)
	print("Dreamcore built in %d ms" % (Time.get_ticks_msec() - t_dc))
	dreamcore.set_active(false)
	slide = Slide.new()
	slide.name = "PurpleSlide"
	add_child(slide)
	slide.build(forest.hole_pos, dreamcore.slide_exit(), Vector3(0, 0, -1), func(x: float, z: float) -> float:
		return dreamcore.c.y + dreamcore.height(x - dreamcore.c.x, z - dreamcore.c.z))
	var cut: Array = []
	var s0: float = maxf(slide.length - 48.0, 0.0)
	for k in 17:
		cut.append(slide.sample(s0 + (slide.length - s0) * float(k) / 16.0)[0])
	dreamcore.cut_for_tube(cut, Slide.R + 0.08)
	tunnel = Vortex.new()
	tunnel.build_tunnel(self, Config.TUNNEL_CENTER)
	tunnel.root.visible = false
	forest.caught.connect(_on_forest_caught)
	dreamcore.dark_started.connect(_on_dark_started)
	dreamcore.dark_ended.connect(_on_dark_ended)
	dreamcore.caught.connect(_on_dream_caught)

	player = PlayerRig.new()
	player.xr_active = xr_active
	add_child(player)
	player.hand_tapped.connect(_on_tap)
	if OS.has_feature("android"):
		_quest_perf()
	_build_overlay()
	_build_audio()
	# a head torch for when Dreamcore's lights go out
	_torch = SpotLight3D.new()
	_torch.light_color = Color(1.0, 0.95, 0.82)
	_torch.light_energy = 4.0
	_torch.spot_range = 40.0
	_torch.spot_angle = 26.0
	_torch.spot_angle_attenuation = 0.8
	_torch.spot_attenuation = 0.7
	_torch.position = Vector3(0, 0.05, -0.05)
	_torch.visible = false
	player.camera.add_child(_torch)
	_ride_light = OmniLight3D.new()
	_ride_light.light_color = Color(1.0, 0.85, 1.0)
	_ride_light.light_energy = 1.4
	_ride_light.omni_range = 8.0
	_ride_light.visible = false
	player.camera.add_child(_ride_light)
	_build_motes()
	owner_menu = OwnerMenu.new()
	owner_menu.name = "OwnerMenu"
	owner_menu.main = self
	add_child(owner_menu)
	owner_menu.setup(intro.keypad_pos, intro.keypad_yaw)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--town" in args:
		go_town(false)
	elif "--forest" in args:
		go_forest(false)
	elif "--dream" in args:
		go_dream(false)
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
	# Dreamcore: a saturated blue sky of round clouds, bright soft light, a dreamy haze and bloom.
	env_dream = Environment.new()
	var dsky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = load("res://textures/dreamsky.png")
	pano.energy_multiplier = 1.1
	dsky.sky_material = pano
	env_dream.background_mode = Environment.BG_SKY
	env_dream.sky = dsky
	env_dream.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_dream.ambient_light_color = Color(0.72, 0.84, 1.0)
	env_dream.ambient_light_energy = 0.55
	env_dream.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_dream.tonemap_exposure = 0.95
	env_dream.fog_enabled = true
	env_dream.fog_light_color = Color(0.62, 0.8, 1.0)
	env_dream.fog_density = 0.0022
	env_dream.fog_sky_affect = 0.15
	env_dream.glow_enabled = true
	env_dream.glow_intensity = 0.55
	env_dream.glow_strength = 1.1
	env_dream.glow_bloom = 0.12
	env_dream.glow_hdr_threshold = 1.0
	env_dream.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env_dream.adjustment_enabled = true
	env_dream.adjustment_saturation = 1.25
	env_dream.adjustment_brightness = 1.0
	# Dreamcore with the lights out: black sky, black fog, nothing lit but your torch.
	env_dream_dark = Environment.new()
	env_dream_dark.background_mode = Environment.BG_COLOR
	env_dream_dark.background_color = Color(0.005, 0.006, 0.012)
	env_dream_dark.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_dream_dark.ambient_light_color = Color(0.12, 0.13, 0.2)
	env_dream_dark.ambient_light_energy = 0.12
	env_dream_dark.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_dream_dark.fog_enabled = true
	env_dream_dark.fog_light_color = Color(0.0, 0.0, 0.0)
	env_dream_dark.fog_density = 0.035
	env_dream_dark.fog_sky_affect = 1.0
	# Under the pond: murky turquoise, you can just see the sandy bottom.
	env_underwater = Environment.new()
	env_underwater.background_mode = Environment.BG_COLOR
	env_underwater.background_color = Color(0.22, 0.52, 0.55)
	env_underwater.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_underwater.ambient_light_color = Color(0.55, 0.85, 0.85)
	env_underwater.ambient_light_energy = 0.9
	env_underwater.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_underwater.fog_enabled = true
	env_underwater.fog_light_color = Color(0.25, 0.55, 0.57)
	env_underwater.fog_density = 0.16
	env_underwater.fog_sky_affect = 1.0
	# The vortex tunnel ride.
	env_tunnel = Environment.new()
	env_tunnel.background_mode = Environment.BG_COLOR
	env_tunnel.background_color = Color(0.0, 0.0, 0.02)
	env_tunnel.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_tunnel.ambient_light_color = Color(0.45, 0.6, 0.55)
	env_tunnel.ambient_light_energy = 0.45
	env_tunnel.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_tunnel.fog_enabled = true
	env_tunnel.fog_light_color = Color(0.05, 0.12, 0.12)
	env_tunnel.fog_density = 0.025
	env_tunnel.glow_enabled = true
	env_tunnel.glow_intensity = 0.8
	env_tunnel.glow_bloom = 0.1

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


## On the headset every millisecond counts (a slow frame makes your hands stutter and the world
## judder): no real-time shadows (the contact shadows are baked in) and no bloom/colour passes.
func _quest_perf() -> void:
	for e: Environment in [env_day, env_indoor, env_dusk, env_forest, env_dream, env_underwater, env_tunnel]:
		if e != null:
			e.glow_enabled = false
			e.adjustment_enabled = false
	sun.shadow_enabled = false
	var ds: Node = dreamcore.get_node_or_null("DreamSun")
	if ds != null:
		(ds as DirectionalLight3D).shadow_enabled = false
	for l in find_children("*", "OmniLight3D", true, false):
		(l as OmniLight3D).shadow_enabled = false


func _use_env(kind: String) -> void:
	match kind:
		"day": world_env.environment = env_day
		"indoor": world_env.environment = env_indoor
		"dusk": world_env.environment = env_dusk
		"forest": world_env.environment = env_forest
		"dream": world_env.environment = env_dream
		"underwater": world_env.environment = env_underwater
		"tunnel": world_env.environment = env_tunnel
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
	var song: AudioStreamMP3 = (load("res://audio/dream_song.mp3") as AudioStreamMP3).duplicate() as AudioStreamMP3
	song.loop = true
	_dream_music.stream = song
	_dream_music.volume_db = -6.0
	_switch = AudioStreamPlayer.new()
	_switch.stream = load("res://audio/switch.wav")
	_switch.volume_db = 2.0
	add_child(_switch)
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
	_leave_dream()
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
	_leave_dream()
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
	_leave_dream()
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


func _leave_dream() -> void:
	if _dream_music.playing:
		_dream_music.stop()
	if dreamcore.dark:
		dreamcore.reset_eyes()
	_torch.visible = false
	dreamcore.set_active(false)
	player.ground_fn = Callable()
	player.ropes = []
	tunnel.root.visible = false


## Surface in Dreamcore: you come up from the bottom of the pond among the hills.
func go_dream(fade: bool = true) -> void:
	_dream_setup()
	player.reset_motion()
	player.teleport_to(Vector2(dreamcore.spawn.x, dreamcore.spawn.z), PI)
	if fade:
		_fade_quad.visible = true
		_fade_mat.albedo_color = Color(0.75, 0.97, 0.95, 1.0)
		var tw: Tween = create_tween()
		tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.6)
		tw.tween_callback(func() -> void: _fade_quad.visible = false)


## Everything that makes Dreamcore "the current place" (no moving the player).
func _dream_setup() -> void:
	place = Place.DREAM
	tunnel.root.visible = false
	dreamcore.set_active(true)
	_use_env("dream")
	_ambience.stop()
	forest.set_active(false, player)
	if not _dream_music.playing:
		_dream_music.play()
	player.bound_center = Vector2(dreamcore.c.x, dreamcore.c.z)
	player.bound_radius = 370.0
	player.reset_motion()
	dreamcore.reset_eyes()
	player.ground_fn = func(x: float, z: float) -> float:
		return dreamcore.c.y + dreamcore.height(x - dreamcore.c.x, z - dreamcore.c.z)
	player.ropes = dreamcore.ropes


## Down the purple slide: drop into the pipe in the forest floor and really slide, all the way
## through the ground and out of the hillside into Dreamcore. Gravity speeds you up, friction and
## air slow you, and bends throw you up the outside wall. Dreamcore takes over (sky, light, music)
## while you are deep underground, so there is never a cut.
func ride_slide() -> void:
	if place == Place.SLIDING:
		return
	place = Place.SLIDING
	player.enabled = false
	_sliding = true
	_sl_s = 0.3
	_sl_v = 1.0
	_sl_bank = 0.0
	_sl_switched = false
	_sl_t = 0.0
	max_ride_jump = 0.0
	_ride_light.visible = true
	_whoosh.play()
	var ahead: Vector3 = slide.sample(14.0)[0] - slide.mouth
	_face(ahead)


func _slide_step(delta: float) -> void:
	var sm: Array = slide.sample(_sl_s)
	var t: Vector3 = sm[1]
	var acc: float = 9.8 * (-t.y) - 0.018 * _sl_v * _sl_v - 0.3
	_sl_v = clampf(_sl_v + acc * delta, 4.0, 20.0)
	_sl_s = minf(_sl_s + _sl_v * delta, slide.length)
	sm = slide.sample(_sl_s)
	var p: Vector3 = sm[0]
	t = sm[1]
	var d: Vector3 = sm[2]
	var bx: Vector3 = t.cross(d)
	# sideways pull on a bend: how fast the tangent swings toward the side, times speed squared
	var lat: float = slide.lateral(_sl_s, bx)
	var want: float = clampf(atan(_sl_v * _sl_v * lat / 9.8), -1.15, 1.15)
	_sl_bank = lerpf(_sl_bank, want, 1.0 - exp(-4.0 * delta))
	var dir: Vector3 = (d * cos(_sl_bank) + bx * sin(_sl_bank)).normalized()
	var before: Vector3 = player.camera.global_position
	var target: Vector3 = p + dir * (Slide.R - 0.72)
	_sl_t += delta
	if _sl_t < 0.35:
		target = before.lerp(target, clampf(_sl_t / 0.35, 0.0, 1.0) * 0.5 + 0.1)     # ease in from where you stood
	_head_to(target)
	if _sl_t > 0.4:
		max_ride_jump = maxf(max_ride_jump, before.distance_to(player.camera.global_position))
	if not _sl_switched and _sl_s > slide.length * 0.5:
		# deep under the ground now: Dreamcore's world wakes up ahead of you
		_sl_switched = true
		forest.set_active(false, player)
		_ambience.stop()
		dreamcore.set_active(true)
		dreamcore.reset_eyes()
		_use_env("dream")
		if not _dream_music.playing:
			_dream_music.play()
	if _sl_s >= slide.length - 0.05:
		_sliding = false
		_ride_light.visible = false
		_dream_setup()
		player.reset_motion()
		player.set("_head_ok", false)
		player.enabled = true
		var fling: Vector3 = t * _sl_v * 0.75
		player.vel = fling
		player.loco.velocity = fling


## Puts the player's head at world point p (rides, owner teleports).
func _head_to(p: Vector3) -> void:
	player.global_position += p - player.camera.global_position


## Turn the rig so the player looks along dir (horizontal).
func _face(dir: Vector3) -> void:
	var f: Vector3 = -player.camera.global_transform.basis.z
	f.y = 0.0
	dir.y = 0.0
	if f.length() < 0.01 or dir.length() < 0.01:
		return
	player.rotate_about_head(f.normalized().signed_angle_to(dir.normalized(), Vector3.UP))


## Into the swirling hole: drop down the blue vortex, slide along the concrete shaft, come out in
## Dreamcore (or, from behind the gate in Dreamcore, back home in the backyard).
func ride_vortex(to_dream: bool) -> void:
	if place == Place.SLIDING:
		return
	place = Place.SLIDING
	player.enabled = false
	forest.set_active(false, player)
	dreamcore.set_active(false)
	tunnel.root.visible = true
	_use_env("tunnel")
	_whoosh.play()
	_fade_quad.visible = true
	_fade_mat.albedo_color = Color(0.02, 0.06, 0.45, 1.0)
	_head_to(tunnel.top)
	var tw: Tween = create_tween()
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.35)
	tw.parallel().tween_method(_head_to, tunnel.top, tunnel.column_bottom, 2.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_fade_mat, "albedo_color", Color(0.7, 0.95, 0.9, 1.0), 0.22)
	tw.tween_callback(func() -> void:
		_head_to(tunnel.shaft_start)
		_face(Vector3(0, 0, 1))
		_whoosh.play())
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 0.35)
	tw.parallel().tween_method(_head_to, tunnel.shaft_start, tunnel.shaft_end, 4.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_property(_fade_mat, "albedo_color:a", 1.0, 0.5)
	tw.tween_callback(func() -> void:
		player.enabled = true
		if to_dream:
			go_dream(true)
		else:
			_enter_town(Vector2(town.spawn.x, town.spawn.z), town.spawn_yaw, true, Color(0.7, 0.95, 0.9)))


## Click - the lights go out, the music stops, your head torch comes on. Something is coming.
func _on_dark_started() -> void:
	_switch.pitch_scale = 1.0
	_switch.play()
	_dream_music.stream_paused = true
	_torch.visible = true
	if not dreamcore.underwater(player.camera.global_position):
		world_env.environment = env_dream_dark


func _on_dark_ended() -> void:
	_switch.pitch_scale = 1.15
	_switch.play()
	_dream_music.stream_paused = false
	_torch.visible = false
	if place == Place.DREAM and not dreamcore.underwater(player.camera.global_position):
		world_env.environment = env_dream


## It got you in the dark: black out and come to in the middle of the pond (the dark goes on).
func _on_dream_caught() -> void:
	_fade_quad.visible = true
	_fade_mat.albedo_color = Color(0, 0, 0, 1)
	player.reset_motion()
	player.teleport_to(Vector2(dreamcore.c.x, dreamcore.c.z), PI)
	var tw: Tween = create_tween()
	tw.tween_interval(0.8)
	tw.tween_property(_fade_mat, "albedo_color:a", 0.0, 1.2)
	tw.tween_callback(func() -> void: _fade_quad.visible = false)


## The forest chaser caught you: silent black-out, wake back at the forest entrance.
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
	if _sliding:
		_slide_step(_delta)
	var head: Vector3 = player.camera.global_position
	if head.y < -400.0 and place != Place.SLIDING and place != Place.WARPING:
		go_town(false)          # fell out of the world somehow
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
		elif Vector2(head.x - forest.hole_pos.x, head.z - forest.hole_pos.z).length() < 1.15 and head.y < forest.hole_pos.y + 2.5:
			ride_slide()
	elif place == Place.DREAM:
		if head.y < dreamcore.c.y - 20.0:
			go_dream(false)
		else:
			var cfw: Vector3 = -player.camera.global_transform.basis.z
			dreamcore.update_dark(_delta, head, cfw)
			var want: Environment = env_underwater if dreamcore.underwater(head) else (env_dream_dark if dreamcore.dark else env_dream)
			if world_env.environment != want:
				world_env.environment = want
			dreamcore.check_touch([player.fist_world(0), player.fist_world(1)])
			if Vector2(head.x - dreamcore.exit_pos.x, head.z - dreamcore.exit_pos.z).length() < 0.8 and head.y < dreamcore.exit_pos.y + 2.0:
				ride_vortex(false)


