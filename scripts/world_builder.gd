extends RefCounted
## Builds the night-time forest map from code: textured ground, pine and dead trees that
## sway in the wind, rocks, logs, grass, the campfire safe zone, landmarks, stars and fog.

const Config = preload("res://scripts/config.gd")
const UiFont = preload("res://scripts/ui_font.gd")
const ObstacleGrid = preload("res://scripts/obstacle_grid.gd")
const TextureGen = preload("res://scripts/texture_gen.gd")
const MeshGen = preload("res://scripts/mesh_gen.gd")
const Campfire = preload("res://scripts/campfire.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

var obstacles = ObstacleGrid.new()
var environment: Environment = null
var campfire = null
var fire_light: OmniLight3D = null          # kept for older callers
var landmarks: Array = []                   # each: {"pos": Vector2, "color": Color, "label": String}
var exit_button_pos: Vector3 = Vector3.ZERO
var exit_button_visual: Node3D = null

# Objectives: switch on every generator to open the vent.
var generators: Array = []     # {holder, button_pos, button_mat, light, beam, hum, obs, on}
var vent_pos: Vector2 = Vector2.ZERO
var vent_open: bool = false
var _vent_holder: Node3D = null
var _vent_cover: Node3D = null
var _vent_light: OmniLight3D = null
var _vent_beam: MeshInstance3D = null
var _vent_sound: AudioStreamPlayer3D = null
var _count_label: Label3D = null
var _obj_rng := RandomNumberGenerator.new()

var _rng := RandomNumberGenerator.new()
var _glow_tex: ImageTexture
var _bark_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _needle_mat: ShaderMaterial
var _rock_mat: StandardMaterial3D
var _rock_meshes: Array[Mesh] = []
var _clearing_noise := FastNoiseLite.new()


func build(root: Node3D) -> void:
	_rng.seed = 20261204
	_clearing_noise.seed = 4242
	_clearing_noise.frequency = 0.022
	_glow_tex = TextureGen.glow_texture()
	_make_materials()
	_add_environment(root)
	_add_sky(root)
	_add_ground(root)
	_add_boundary(root)
	_add_safe_zone(root)
	_add_pylons(root)
	_add_forest(root)
	_add_dead_trees(root)
	_add_logs(root)
	_add_rocks(root)
	_add_grass(root)
	_add_fireflies(root)
	_add_objectives(root)


func apply_level_environment() -> void:
	if environment == null:
		return
	environment.background_color = Color(0.015, 0.025, 0.05)
	environment.ambient_light_color = Color(0.28, 0.36, 0.55)
	environment.ambient_light_energy = 0.55
	environment.fog_light_color = Color(0.07, 0.09, 0.14)
	environment.fog_density = 0.019


# --------------------------------------------------------------- materials

func _make_materials() -> void:
	var bark: Dictionary = TextureGen.make_pair(11, 0.05, 4, Color(0.12, 0.09, 0.07), Color(0.24, 0.18, 0.13), 3.0, 128)
	_bark_mat = StandardMaterial3D.new()
	_bark_mat.albedo_texture = bark["albedo"]
	_bark_mat.normal_enabled = true
	_bark_mat.normal_texture = bark["normal"]
	_bark_mat.normal_scale = 1.0
	_bark_mat.vertex_color_use_as_albedo = true
	_bark_mat.roughness = 1.0
	_bark_mat.uv1_scale = Vector3(3.0, 1.0, 1.0)
	_bark_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	var planks: Dictionary = TextureGen.make_pair(13, 0.03, 3, Color(0.2, 0.15, 0.1), Color(0.3, 0.23, 0.16), 1.2, 128)
	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_texture = planks["albedo"]
	_wood_mat.normal_enabled = true
	_wood_mat.normal_texture = planks["normal"]
	_wood_mat.normal_scale = 0.5
	_wood_mat.roughness = 1.0
	_wood_mat.uv1_triplanar = true
	_wood_mat.uv1_scale = Vector3(0.6, 0.6, 0.6)

	var needles: Dictionary = TextureGen.make_pair(23, 0.09, 3, Color(0.55, 0.7, 0.5), Color(1.0, 1.0, 0.9), 2.0, 64)
	_needle_mat = ShaderMaterial.new()
	_needle_mat.shader = load("res://shaders/sway.gdshader")
	_needle_mat.set_shader_parameter("tex", needles["albedo"])
	_needle_mat.set_shader_parameter("sway", 0.2)
	_needle_mat.set_shader_parameter("speed", 1.1)
	_needle_mat.set_shader_parameter("height_ref", 9.0)
	_needle_mat.set_shader_parameter("uv_scale", Vector2(0.6, 1.4))
	_needle_mat.set_shader_parameter("brightness", 1.5)

	var rock: Dictionary = TextureGen.make_pair(31, 0.07, 4, Color(0.17, 0.17, 0.18), Color(0.4, 0.38, 0.36), 6.0, 128)
	_rock_mat = StandardMaterial3D.new()
	_rock_mat.albedo_texture = rock["albedo"]
	_rock_mat.normal_enabled = true
	_rock_mat.normal_texture = rock["normal"]
	_rock_mat.normal_scale = 1.6
	_rock_mat.vertex_color_use_as_albedo = true
	_rock_mat.roughness = 0.95
	_rock_mat.uv1_triplanar = true
	_rock_mat.uv1_scale = Vector3(0.7, 0.7, 0.7)
	for i in 3:
		_rock_meshes.append(MeshGen.rock(50 + i * 13, 10))


func _mat(color: Color, rough: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


func _glow(color: Color, no_fog: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.disable_fog = no_fog
	return m


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mat != null:
		mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cylinder(top: float, bottom: float, height: float, segments: int = 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = segments
	c.rings = 1
	return c


# -------------------------------------------------------------- environment

func _add_environment(root: Node3D) -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.fog_enabled = true
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	apply_level_environment()
	var we := WorldEnvironment.new()
	we.environment = environment
	root.add_child(we)

	var moon_light := DirectionalLight3D.new()
	moon_light.light_color = Color(0.5, 0.62, 1.0)
	moon_light.light_energy = 0.45
	moon_light.shadow_enabled = false
	moon_light.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	root.add_child(moon_light)


func _add_sky(root: Node3D) -> void:
	# Moon with a soft halo.
	var moon := SphereMesh.new()
	moon.radius = 11.0
	moon.height = 22.0
	moon.radial_segments = 24
	moon.rings = 12
	var moon_pos := Vector3(-110.0, 150.0, -190.0)
	var moon_mat: StandardMaterial3D = _glow(Color(0.9, 0.93, 1.0), true)
	_mesh(root, moon, moon_mat, moon_pos)
	var halo := QuadMesh.new()
	halo.size = Vector2(70.0, 70.0)
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.albedo_texture = _glow_tex
	hm.albedo_color = Color(0.5, 0.6, 0.9, 0.5)
	hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	hm.disable_fog = true
	hm.no_depth_test = false
	var halo_inst := _mesh(root, halo, hm, moon_pos + Vector3(0.0, 0.0, 6.0))

	# Stars.
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.albedo_texture = _glow_tex
	sm.vertex_color_use_as_albedo = true
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.billboard_keep_scale = true
	sm.disable_fog = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = 380
	for i in mm.instance_count:
		var az: float = _rng.randf() * TAU
		var el: float = asin(_rng.randf_range(0.12, 1.0))
		var dir := Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el))
		var s: float = _rng.randf_range(0.7, 2.2)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), dir * 300.0))
		var b: float = _rng.randf_range(0.5, 1.0)
		mm.set_instance_color(i, Color(b, b, minf(1.0, b + 0.15), 1.0))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = sm
	root.add_child(inst)


func _add_ground(root: Node3D) -> void:
	var pair: Dictionary = TextureGen.make_pair(7, 0.035, 4, Color(0.16, 0.12, 0.085), Color(0.06, 0.13, 0.045), 2.5, 256, 0.16)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/ground.gdshader")
	sm.set_shader_parameter("albedo_tex", pair["albedo"])
	sm.set_shader_parameter("normal_tex", pair["normal"])
	var plane := PlaneMesh.new()
	plane.size = Vector2(340.0, 340.0)
	_mesh(root, plane, sm, Vector3.ZERO)


func _add_boundary(root: Node3D) -> void:
	var wall := _cylinder(Config.MAP_RADIUS + 4.0, Config.MAP_RADIUS + 4.0, 40.0, 48)
	wall.cap_top = false
	wall.cap_bottom = false
	var m := _glow(Color(0.015, 0.025, 0.05))
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	_mesh(root, wall, m, Vector3(0.0, 20.0, 0.0))


# ---------------------------------------------------------------- safe zone

func _add_safe_zone(root: Node3D) -> void:
	var r: float = Config.SAFE_RADIUS

	var dirt: Dictionary = TextureGen.make_pair(17, 0.06, 4, Color(0.17, 0.14, 0.11), Color(0.1, 0.085, 0.065), 2.0, 128)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_texture = dirt["albedo"]
	floor_mat.normal_enabled = true
	floor_mat.normal_texture = dirt["normal"]
	floor_mat.uv1_triplanar = true
	floor_mat.uv1_world_triplanar = true
	floor_mat.uv1_scale = Vector3(0.22, 0.22, 0.22)
	floor_mat.roughness = 1.0
	_mesh(root, _cylinder(r, r, 0.05, 48), floor_mat, Vector3(0.0, 0.025, 0.0))

	# Glowing boundary ring on the ground.
	var torus := TorusMesh.new()
	torus.inner_radius = r - 0.22
	torus.outer_radius = r + 0.22
	torus.rings = 64
	torus.ring_segments = 6
	_mesh(root, torus, _glow(Config.SAFE_COLOR, true), Vector3(0.0, 0.11, 0.0))

	# Faint force-field wall.
	var field := _cylinder(r, r, 5.0, 48)
	field.cap_top = false
	field.cap_bottom = false
	var fm := _glow(Color(0.2, 1.0, 0.45, 0.06))
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(root, field, fm, Vector3(0.0, 2.5, 0.0))

	# Lantern posts around the ring.
	var post_mesh := _cylinder(0.07, 0.09, 3.0, 8)
	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.2
	orb_mesh.height = 0.4
	orb_mesh.radial_segments = 12
	orb_mesh.rings = 6
	var halo := QuadMesh.new()
	halo.size = Vector2(2.2, 2.2)
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.albedo_texture = _glow_tex
	halo_mat.albedo_color = Color(0.3, 1.0, 0.55, 0.55)
	halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo_mat.disable_fog = true
	var orb_mat := _glow(Config.SAFE_COLOR, true)
	for i in 16:
		var a: float = TAU * float(i) / 16.0
		var p := Vector3(cos(a) * r, 0.0, sin(a) * r)
		_mesh(root, post_mesh, _wood_mat, p + Vector3(0.0, 1.5, 0.0))
		_mesh(root, orb_mesh, orb_mat, p + Vector3(0.0, 3.1, 0.0))
		_mesh(root, halo, halo_mat, p + Vector3(0.0, 3.1, 0.0))

	campfire = Campfire.new()
	root.add_child(campfire)
	campfire.setup(_bark_mat, _rock_meshes[0], _rock_mat, _glow_tex)
	fire_light = campfire.light
	obstacles.add(Vector2.ZERO, 1.0, 1.0)

	_add_sign(root)
	_add_exit_button(root)


func _add_sign(root: Node3D) -> void:
	var sign_pos := Vector3(-3.2, 0.0, 3.0)
	var yaw: float = atan2(Config.SPAWN.x - sign_pos.x, Config.SPAWN.y - sign_pos.z)
	var holder := Node3D.new()
	holder.position = sign_pos
	holder.rotation.y = yaw
	root.add_child(holder)

	var post := BoxMesh.new()
	post.size = Vector3(0.14, 2.6, 0.14)
	_mesh(holder, post, _wood_mat, Vector3(0.0, 1.3, 0.0))
	var board := BoxMesh.new()
	board.size = Vector3(3.0, 1.5, 0.1)
	_mesh(holder, board, _wood_mat, Vector3(0.0, 2.2, 0.0))

	var text := Label3D.new()
	text.text = "SAFE ZONE"
	text.pixel_size = 0.0075
	text.font_size = 56
	text.outline_size = 4
	text.modulate = Color(0.95, 0.9, 0.75)
	text.outline_modulate = Color(0.05, 0.03, 0.02)
	text.position = Vector3(0.0, 2.2, 0.07)
	UiFont.setup(text, 2.7, 1.25)
	holder.add_child(text)
	UiFont.far_hide(holder)

	obstacles.add(Vector2(sign_pos.x, sign_pos.z), 0.3, 2.6)


func _add_exit_button(root: Node3D) -> void:
	var pos := Vector3(5.0, 0.0, 4.2)
	var holder := Node3D.new()
	holder.position = pos
	root.add_child(holder)
	var steel: StandardMaterial3D = _mat(Color(0.2, 0.22, 0.24), 0.5)
	steel.metallic = 0.6
	_mesh(holder, _cylinder(0.32, 0.38, 1.0, 14), steel, Vector3(0.0, 0.5, 0.0))
	var btn_mat: StandardMaterial3D = _glow(Color(1.0, 0.6, 0.1), true)
	var btn := _mesh(holder, _cylinder(0.14, 0.14, 0.07, 16), btn_mat, Vector3(0.0, 1.04, 0.0))
	exit_button_visual = btn
	var sign_post := BoxMesh.new()
	sign_post.size = Vector3(0.08, 1.8, 0.08)
	_mesh(holder, sign_post, _wood_mat, Vector3(0.0, 0.9, -0.55))
	var plate := BoxMesh.new()
	plate.size = Vector3(1.1, 0.4, 0.06)
	_mesh(holder, plate, _wood_mat, Vector3(0.0, 1.65, -0.55))
	var label := Label3D.new()
	label.text = "LEAVE"
	label.pixel_size = 0.0045
	label.font_size = 48
	label.outline_size = 4
	label.modulate = Color(1.0, 0.75, 0.3)
	label.outline_modulate = Color(0.05, 0.03, 0.02)
	label.position = Vector3(0.0, 1.65, -0.51)
	UiFont.setup(label, 1.0, 0.32)
	holder.add_child(label)
	UiFont.far_hide(holder)
	exit_button_pos = pos + Vector3(0.0, 1.07, 0.0)
	obstacles.add(Vector2(pos.x, pos.z), 0.4, 1.0)


# ---------------------------------------------------------------- landmarks

func _add_pylons(root: Node3D) -> void:
	var defs: Array = [
		{"pos": Vector2(0.0, -70.0), "color": Color(0.3, 0.55, 1.0), "label": "N"},
		{"pos": Vector2(70.0, 0.0), "color": Color(1.0, 0.85, 0.2), "label": "E"},
		{"pos": Vector2(0.0, 70.0), "color": Color(1.0, 0.3, 0.25), "label": "S"},
		{"pos": Vector2(-70.0, 0.0), "color": Color(0.75, 0.35, 1.0), "label": "W"},
	]
	var conc: Dictionary = TextureGen.make_pair(41, 0.06, 4, Color(0.15, 0.15, 0.16), Color(0.32, 0.31, 0.3), 5.0, 128)
	var stone := StandardMaterial3D.new()
	stone.albedo_texture = conc["albedo"]
	stone.normal_enabled = true
	stone.normal_texture = conc["normal"]
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3(0.5, 0.5, 0.5)
	var shaft := _cylinder(0.45, 0.65, 14.0, 10)
	var cap := SphereMesh.new()
	cap.radius = 1.0
	cap.height = 2.0
	cap.radial_segments = 14
	cap.rings = 7
	var halo := QuadMesh.new()
	halo.size = Vector2(9.0, 9.0)
	for d: Dictionary in defs:
		var p: Vector2 = d["pos"]
		var c: Color = d["color"]
		_mesh(root, shaft, stone, Vector3(p.x, 7.0, p.y))
		_mesh(root, cap, _glow(c, true), Vector3(p.x, 14.5, p.y))
		var hm := StandardMaterial3D.new()
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		hm.albedo_texture = _glow_tex
		hm.albedo_color = Color(c.r, c.g, c.b, 0.6)
		hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		hm.disable_fog = true
		_mesh(root, halo, hm, Vector3(p.x, 14.5, p.y))
		for k in 3:
			var rock := _mesh(root, _rock_meshes[k % 3], _rock_mat, Vector3(p.x + cos(float(k) * 2.1) * 1.0, 0.25, p.y + sin(float(k) * 2.1) * 1.0))
			rock.scale = Vector3(0.9, 0.7, 0.9)
		obstacles.add(p, 0.8, 14.0)
		landmarks.append(d)


# --------------------------------------------------------------- vegetation

func _random_ring_point(min_r: float, max_r: float) -> Vector2:
	var u: float = _rng.randf()
	var r: float = sqrt(lerpf(min_r * min_r, max_r * max_r, u))
	var a: float = _rng.randf() * TAU
	return Vector2(cos(a) * r, sin(a) * r)


func _near_landmark(p: Vector2, dist: float) -> bool:
	for d: Dictionary in landmarks:
		var lp: Vector2 = d["pos"]
		if lp.distance_to(p) < dist:
			return true
	return false


## Forest density: patches of dense woods with open clearings.
func _dense_enough(p: Vector2) -> bool:
	return _clearing_noise.get_noise_2dv(p) > -0.18


func _add_forest(root: Node3D) -> void:
	var variants: Array[ArrayMesh] = []
	var xf: Array = [[], [], []]
	var col: Array = [PackedColorArray(), PackedColorArray(), PackedColorArray()]
	for i in 3:
		variants.append(MeshGen.pine(100 + i * 17, _bark_mat, _needle_mat))
	var placed: int = 0
	var attempts: int = 0
	while placed < 430 and attempts < 6000:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 5.0, Config.MAP_RADIUS - 3.0)
		if _near_landmark(p, 4.0) or not _dense_enough(p):
			continue
		var s: float = _rng.randf_range(0.8, 1.5)
		var v: int = placed % 3
		var yaw: float = _rng.randf() * TAU
		var b := Basis.from_euler(Vector3(_rng.randf_range(-0.03, 0.03), yaw, _rng.randf_range(-0.03, 0.03)))
		b = b.scaled(Vector3(s * _rng.randf_range(0.9, 1.1), s, s * _rng.randf_range(0.9, 1.1)))
		xf[v].append(Transform3D(b, Vector3(p.x, 0.0, p.y)))
		var tint: float = _rng.randf_range(0.8, 1.2)
		col[v].append(Color(tint, tint * _rng.randf_range(0.95, 1.1), tint * _rng.randf_range(0.85, 1.0)))
		obstacles.add(p, 0.3 * s, 5.0 * s)
		placed += 1
	for i in 3:
		_add_multimesh(root, variants[i], xf[i], col[i])


func _add_dead_trees(root: Node3D) -> void:
	var variants: Array[ArrayMesh] = [MeshGen.dead_tree(300, _bark_mat), MeshGen.dead_tree(311, _bark_mat)]
	var xf: Array = [[], []]
	var col: Array = [PackedColorArray(), PackedColorArray()]
	var placed: int = 0
	var attempts: int = 0
	while placed < 26 and attempts < 1500:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 6.0, Config.MAP_RADIUS - 4.0)
		if _near_landmark(p, 5.0):
			continue
		var s: float = _rng.randf_range(0.9, 1.4)
		var v: int = placed % 2
		var b := Basis.from_euler(Vector3(0.0, _rng.randf() * TAU, 0.0)).scaled(Vector3(s, s, s))
		xf[v].append(Transform3D(b, Vector3(p.x, 0.0, p.y)))
		col[v].append(Color(0.9, 0.88, 0.85))
		obstacles.add(p, 0.28 * s, 6.0 * s)
		placed += 1
	for i in 2:
		_add_multimesh(root, variants[i], xf[i], col[i])


func _add_logs(root: Node3D) -> void:
	var log_m: ArrayMesh = MeshGen.log_mesh(4.6, 0.36)
	var xf: Array = []
	var col := PackedColorArray()
	var placed: int = 0
	var attempts: int = 0
	while placed < 18 and attempts < 800:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 5.0, Config.MAP_RADIUS - 5.0)
		if _near_landmark(p, 6.0):
			continue
		var yaw: float = _rng.randf() * PI
		var b := Basis.from_euler(Vector3(0.0, yaw, 0.0))
		xf.append(Transform3D(b, Vector3(p.x, 0.34, p.y)))
		col.append(Color(0.8, 0.75, 0.7))
		var dir := Vector2(cos(yaw), -sin(yaw))
		for k in [-1.6, 0.0, 1.6]:
			obstacles.add(p + dir * k, 0.46, 0.75)
		placed += 1
	_add_multimesh_mat(root, log_m, xf, col, _bark_mat)


func _add_rocks(root: Node3D) -> void:
	var xf: Array = [[], [], []]
	var col: Array = [PackedColorArray(), PackedColorArray(), PackedColorArray()]
	var placed: int = 0
	var attempts: int = 0
	while placed < 84 and attempts < 1200:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 5.0, Config.MAP_RADIUS - 3.0)
		if _near_landmark(p, 5.0):
			continue
		var sx: float = _rng.randf_range(0.7, 2.2)
		var sz: float = _rng.randf_range(0.7, 2.2)
		var sy: float = _rng.randf_range(0.6, 1.4)
		var v: int = placed % 3
		var b := Basis.from_euler(Vector3(0.0, _rng.randf() * TAU, 0.0)).scaled(Vector3(sx, sy, sz))
		xf[v].append(Transform3D(b, Vector3(p.x, sy * 0.3, p.y)))
		var g: float = _rng.randf_range(0.65, 1.2)
		col[v].append(Color(g, g, g * 1.05))
		obstacles.add(p, maxf(sx, sz) * 0.8, 1.2 * sy)
		placed += 1
	for i in 3:
		_add_multimesh_mat(root, _rock_meshes[i], xf[i], col[i], _rock_mat)


func _add_grass(root: Node3D) -> void:
	var white := Image.create(4, 4, false, Image.FORMAT_RGB8)
	white.fill(Color(1, 1, 1))
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/sway.gdshader")
	gm.set_shader_parameter("tex", ImageTexture.create_from_image(white))
	gm.set_shader_parameter("sway", 0.09)
	gm.set_shader_parameter("speed", 2.0)
	gm.set_shader_parameter("height_ref", 0.6)
	gm.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
	gm.set_shader_parameter("brightness", 1.0)
	var clump: ArrayMesh = MeshGen.grass_clump(900, 6)
	var xf: Array = []
	var col := PackedColorArray()
	for i in 3800:
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 0.8, Config.MAP_RADIUS)
		var s: float = _rng.randf_range(0.8, 1.9)
		var b := Basis.from_euler(Vector3(0.0, _rng.randf() * TAU, 0.0)).scaled(Vector3(s, s, s))
		xf.append(Transform3D(b, Vector3(p.x, 0.0, p.y)))
		var t: float = _rng.randf_range(0.7, 1.3)
		col.append(Color(t, t, t * 0.9))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = clump
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, col[i])
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = gm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(inst)


func _add_fireflies(root: Node3D) -> void:
	var p := CPUParticles3D.new()
	p.amount = 90
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _glow_tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	p.material_override = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(60.0, 1.5, 60.0)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.5
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.15, 0.4, 0.6, 0.85, 1.0])
	g.colors = PackedColorArray([
		Color(0.7, 1.0, 0.3, 0.0), Color(0.7, 1.0, 0.3, 1.0), Color(0.7, 1.0, 0.3, 0.1),
		Color(0.7, 1.0, 0.3, 0.9), Color(0.7, 1.0, 0.3, 0.2), Color(0.7, 1.0, 0.3, 0.0)])
	p.color_ramp = g
	p.position = Vector3(0.0, 1.8, 0.0)
	root.add_child(p)


# -------------------------------------------------------------- multimeshes

func _add_multimesh(root: Node3D, mesh: Mesh, xf: Array, col: PackedColorArray) -> void:
	_add_multimesh_mat(root, mesh, xf, col, null)


func _add_multimesh_mat(root: Node3D, mesh: Mesh, xf: Array, col: PackedColorArray, mat: Material) -> void:
	if xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, col[i])
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	if mat != null:
		inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(inst)


# --------------------------------------------------------------- objectives

func _beam_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(c.r, c.g, c.b, 0.28)
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _add_objectives(root: Node3D) -> void:
	for i in Config.GENERATOR_COUNT:
		generators.append(_build_generator(root))
	_build_vent(root)
	_add_objective_sign(root)
	reset_objectives()


func _build_generator(root: Node3D) -> Dictionary:
	var holder := Node3D.new()
	root.add_child(holder)
	var paint: StandardMaterial3D = _mat(Color(0.55, 0.4, 0.07), 0.55)
	var steel: StandardMaterial3D = _mat(Color(0.14, 0.15, 0.16), 0.45)
	steel.metallic = 0.7
	var box := BoxMesh.new()
	box.size = Vector3(1.7, 0.9, 0.85)
	_mesh(holder, box, paint, Vector3(0.0, 0.62, 0.0))
	var skid := BoxMesh.new()
	skid.size = Vector3(1.9, 0.12, 1.05)
	_mesh(holder, skid, steel, Vector3(0.0, 0.08, 0.0))
	var tank := _cylinder(0.26, 0.26, 1.3, 14)
	var tank_mi := _mesh(holder, tank, steel, Vector3(0.0, 1.28, -0.12))
	tank_mi.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	_mesh(holder, _cylinder(0.06, 0.06, 0.8, 8), steel, Vector3(-0.62, 1.4, 0.22))
	var panel := BoxMesh.new()
	panel.size = Vector3(0.62, 0.4, 0.1)
	_mesh(holder, panel, steel, Vector3(0.4, 0.78, 0.45))
	var button_mat: StandardMaterial3D = _glow(Color(1.0, 0.15, 0.1), true)
	var button := _mesh(holder, _cylinder(0.1, 0.1, 0.06, 14), button_mat, Vector3(0.4, 0.78, 0.52))
	button.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var beam := _mesh(holder, _cylinder(0.12, 0.12, 60.0, 8), _beam_mat(Color(1.0, 0.2, 0.15)), Vector3(0.0, 30.0, 0.0))
	var light := OmniLight3D.new()
	light.omni_range = 9.0
	light.light_color = Color(1.0, 0.25, 0.15)
	light.light_energy = 0.5
	light.shadow_enabled = false
	light.position = Vector3(0.0, 1.8, 0.9)
	holder.add_child(light)
	var hum := AudioStreamPlayer3D.new()
	hum.stream = AudioGen.drone()
	hum.pitch_scale = 1.9
	hum.unit_size = 8.0
	hum.max_distance = 70.0
	hum.volume_db = 2.0
	holder.add_child(hum)
	return {"holder": holder, "button_pos": Vector3.ZERO, "button_mat": button_mat, "light": light,
			"beam": beam, "hum": hum, "obs": -1, "on": false}


func _build_vent(root: Node3D) -> void:
	_vent_holder = Node3D.new()
	root.add_child(_vent_holder)
	var steel: StandardMaterial3D = _mat(Color(0.17, 0.18, 0.2), 0.5)
	steel.metallic = 0.7
	var conc: StandardMaterial3D = _mat(Color(0.25, 0.25, 0.26), 0.95)
	# Frame around the opening
	for side in [Vector2(0, -1.15), Vector2(0, 1.15), Vector2(-1.15, 0), Vector2(1.15, 0)]:
		var b := BoxMesh.new()
		b.size = Vector3(0.3 if side.x != 0.0 else 2.6, 0.18, 0.3 if side.y != 0.0 else 2.6)
		_mesh(_vent_holder, b, conc, Vector3(side.x, 0.09, side.y))
	var hole := BoxMesh.new()
	hole.size = Vector3(2.0, 0.05, 2.0)
	_mesh(_vent_holder, hole, _glow(Color(0.0, 0.0, 0.0), true), Vector3(0.0, 0.04, 0.0))
	_vent_cover = Node3D.new()
	_vent_cover.position = Vector3(0.0, 0.14, 0.0)
	_vent_holder.add_child(_vent_cover)
	var bar := BoxMesh.new()
	bar.size = Vector3(2.1, 0.06, 0.1)
	for k in 7:
		_mesh(_vent_cover, bar, steel, Vector3(0.0, 0.0, -0.9 + float(k) * 0.3))
	var rib := BoxMesh.new()
	rib.size = Vector3(0.1, 0.07, 2.1)
	_mesh(_vent_cover, rib, steel, Vector3(-0.9, 0.0, 0.0))
	_mesh(_vent_cover, rib, steel, Vector3(0.9, 0.0, 0.0))
	_mesh(_vent_cover, rib, steel, Vector3(0.0, 0.0, 0.0))
	_vent_light = OmniLight3D.new()
	_vent_light.omni_range = 12.0
	_vent_light.light_color = Color(0.5, 0.8, 1.0)
	_vent_light.light_energy = 0.0
	_vent_light.shadow_enabled = false
	_vent_light.position = Vector3(0.0, 1.2, 0.0)
	_vent_holder.add_child(_vent_light)
	_vent_beam = _mesh(_vent_holder, _cylinder(0.9, 0.9, 70.0, 12), _beam_mat(Color(0.5, 0.8, 1.0)), Vector3(0.0, 35.0, 0.0))
	(_vent_beam.material_override as StandardMaterial3D).albedo_color = Color(0.5, 0.8, 1.0, 0.45)
	_vent_beam.visible = false
	_vent_sound = AudioStreamPlayer3D.new()
	_vent_sound.stream = AudioGen.rumble()
	_vent_sound.unit_size = 25.0
	_vent_sound.max_distance = 160.0
	_vent_sound.volume_db = 6.0
	_vent_holder.add_child(_vent_sound)


func _add_objective_sign(root: Node3D) -> void:
	var sign_pos := Vector3(3.0, 0.0, -3.6)
	var yaw: float = atan2(Config.SPAWN.x - sign_pos.x, Config.SPAWN.y - sign_pos.z)
	var holder := Node3D.new()
	holder.position = sign_pos
	holder.rotation.y = yaw
	root.add_child(holder)
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 2.4, 0.14)
	_mesh(holder, post, _wood_mat, Vector3(0.0, 1.2, 0.0))
	var board := BoxMesh.new()
	board.size = Vector3(2.6, 1.2, 0.1)
	_mesh(holder, board, _wood_mat, Vector3(0.0, 2.0, 0.0))
	_count_label = Label3D.new()
	_count_label.pixel_size = 0.0075
	_count_label.font_size = 64
	_count_label.outline_size = 4
	_count_label.modulate = Color(0.95, 0.9, 0.75)
	_count_label.outline_modulate = Color(0.05, 0.03, 0.02)
	_count_label.position = Vector3(0.0, 2.0, 0.07)
	UiFont.setup(_count_label, 2.3, 1.05)
	holder.add_child(_count_label)
	UiFont.far_hide(holder)
	obstacles.add(Vector2(sign_pos.x, sign_pos.z), 0.3, 2.4)


func generators_on() -> int:
	var n: int = 0
	for g: Dictionary in generators:
		if g["on"]:
			n += 1
	return n


func _update_count_label() -> void:
	if _count_label == null:
		return
	if vent_open:
		UiFont.set_text(_count_label, "VENT OPEN")
	else:
		UiFont.set_text(_count_label, "GENERATORS\n%d / %d" % [generators_on(), generators.size()])


## Finds a spot with no trees or rocks nearby.
func _find_site(angle: float, spread: float, rmin: float, rmax: float, clear: float, avoid: Array, avoid_dist: float) -> Vector2:
	var best := Vector2(cos(angle), sin(angle)) * (rmin + rmax) * 0.5
	for attempt in 120:
		var a: float = angle + _obj_rng.randf_range(-spread, spread)
		var r: float = _obj_rng.randf_range(rmin, rmax)
		var p := Vector2(cos(a), sin(a)) * r
		var ok: bool = obstacles.resolve(p, clear, 0.0).distance_to(p) < 0.01
		for q: Vector2 in avoid:
			if q.distance_to(p) < avoid_dist:
				ok = false
		if ok:
			return p
		best = p
	return best


## New random layout and everything switched off. Called at the start of each run.
func reset_objectives() -> void:
	_obj_rng.randomize()
	for g: Dictionary in generators:
		obstacles.disable(int(g["obs"]))
		g["obs"] = -1
	var placed: Array[Vector2] = []
	var base: float = _obj_rng.randf() * TAU
	for i in generators.size():
		var g: Dictionary = generators[i]
		var p: Vector2 = _find_site(base + TAU * float(i) / float(generators.size()), 0.5, 42.0, 95.0, 2.6, placed, 40.0)
		placed.append(p)
		var holder: Node3D = g["holder"]
		holder.position = Vector3(p.x, 0.0, p.y)
		holder.rotation = Vector3(0.0, atan2(-p.x, -p.y), 0.0)
		g["button_pos"] = holder.global_transform * Vector3(0.4, 0.78, 0.56)
		g["obs"] = obstacles.add(p, 1.0, 1.4)
		g["on"] = false
		_set_generator_look(g, false)
	vent_pos = _find_site(_obj_rng.randf() * TAU, PI, 40.0, 100.0, 3.2, placed, 32.0)
	_vent_holder.position = Vector3(vent_pos.x, 0.0, vent_pos.y)
	_vent_holder.rotation = Vector3.ZERO
	_vent_cover.position = Vector3(0.0, 0.14, 0.0)
	_vent_light.light_energy = 0.0
	_vent_beam.visible = false
	vent_open = false
	_update_count_label()


func _set_generator_look(g: Dictionary, on: bool) -> void:
	var mat: StandardMaterial3D = g["button_mat"]
	var beam: MeshInstance3D = g["beam"]
	var light: OmniLight3D = g["light"]
	var hum: AudioStreamPlayer3D = g["hum"]
	var c: Color = Color(0.3, 1.0, 0.4) if on else Color(1.0, 0.15, 0.1)
	mat.albedo_color = c
	(beam.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, 0.28)
	light.light_color = Color(0.8, 1.0, 0.6) if on else c
	light.light_energy = 1.8 if on else 0.5
	if on:
		if not hum.playing:
			hum.play()
	else:
		hum.stop()


## Turns generator i on. Returns true if it was off before.
func switch_on(i: int) -> bool:
	var g: Dictionary = generators[i]
	if g["on"]:
		return false
	g["on"] = true
	_set_generator_look(g, true)
	if generators_on() >= generators.size():
		open_vent()
	_update_count_label()
	return true


func open_vent() -> void:
	if vent_open:
		return
	vent_open = true
	_vent_beam.visible = true
	_vent_sound.play()
	var tw: Tween = _vent_holder.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_vent_cover, "position:x", 2.4, 2.2)
	tw.tween_property(_vent_light, "light_energy", 2.2, 2.2)
	_update_count_label()
