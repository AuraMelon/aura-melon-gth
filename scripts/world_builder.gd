extends RefCounted
## Builds the whole night-time map from code: ground, forest, rocks, the glowing
## safe zone with its campfire, landmarks and the boundary wall.

const Config = preload("res://scripts/config.gd")
const ObstacleGrid = preload("res://scripts/obstacle_grid.gd")

var obstacles = ObstacleGrid.new()
var fire_light: OmniLight3D = null
var landmarks: Array = []   # each: {"pos": Vector2, "color": Color, "label": String}

var _rng := RandomNumberGenerator.new()


func build(root: Node3D) -> void:
	_rng.seed = 20261204
	_add_environment(root)
	_add_ground(root)
	_add_boundary(root)
	_add_safe_zone(root)
	_add_pylons(root)
	_add_forest(root)
	_add_rocks(root)
	_add_grass(root)


# ---------------------------------------------------------------- materials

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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Config.FOG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.38, 0.5)
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_light_color = Config.FOG_COLOR
	env.fog_density = 0.015
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)

	var moon_light := DirectionalLight3D.new()
	moon_light.light_color = Color(0.55, 0.65, 0.95)
	moon_light.light_energy = 0.6
	moon_light.shadow_enabled = false
	moon_light.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	root.add_child(moon_light)

	var moon := SphereMesh.new()
	moon.radius = 9.0
	moon.height = 18.0
	moon.radial_segments = 16
	moon.rings = 8
	_mesh(root, moon, _glow(Color(0.85, 0.9, 1.0), true), Vector3(-90.0, 85.0, -150.0))


func _add_ground(root: Node3D) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(340.0, 340.0)
	_mesh(root, plane, _mat(Color(0.07, 0.12, 0.06)), Vector3.ZERO)


func _add_boundary(root: Node3D) -> void:
	var wall := _cylinder(Config.MAP_RADIUS + 4.0, Config.MAP_RADIUS + 4.0, 40.0, 48)
	wall.cap_top = false
	wall.cap_bottom = false
	var m := _glow(Config.FOG_COLOR)
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	_mesh(root, wall, m, Vector3(0.0, 20.0, 0.0))


# ---------------------------------------------------------------- safe zone

func _add_safe_zone(root: Node3D) -> void:
	var r: float = Config.SAFE_RADIUS

	# Packed-earth floor so the safe area reads clearly against the grass.
	_mesh(root, _cylinder(r, r, 0.04, 48), _mat(Color(0.17, 0.15, 0.12)), Vector3(0.0, 0.02, 0.0))

	# Glowing boundary ring on the ground.
	var torus := TorusMesh.new()
	torus.inner_radius = r - 0.25
	torus.outer_radius = r + 0.25
	torus.rings = 64
	torus.ring_segments = 6
	_mesh(root, torus, _glow(Config.SAFE_COLOR), Vector3(0.0, 0.12, 0.0))

	# Faint force-field wall.
	var field := _cylinder(r, r, 5.0, 48)
	field.cap_top = false
	field.cap_bottom = false
	var fm := _glow(Color(0.2, 1.0, 0.45, 0.07))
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
	var wood := _mat(Color(0.2, 0.13, 0.08))
	var orb_mat := _glow(Config.SAFE_COLOR, true)
	for i in 16:
		var a: float = TAU * float(i) / 16.0
		var p := Vector3(cos(a) * r, 0.0, sin(a) * r)
		_mesh(root, post_mesh, wood, p + Vector3(0.0, 1.5, 0.0))
		_mesh(root, orb_mesh, orb_mat, p + Vector3(0.0, 3.1, 0.0))

	_add_campfire(root)
	_add_sign(root)


func _add_campfire(root: Node3D) -> void:
	var log_mesh := _cylinder(0.12, 0.12, 1.3, 8)
	var log_mat := _mat(Color(0.18, 0.1, 0.05))
	for i in 4:
		var log_node := _mesh(root, log_mesh, log_mat, Vector3(0.0, 0.16, 0.0))
		log_node.rotation_degrees = Vector3(80.0, float(i) * 45.0, 0.0)

	var stone := SphereMesh.new()
	stone.radius = 0.22
	stone.height = 0.36
	stone.radial_segments = 8
	stone.rings = 4
	var stone_mat := _mat(Color(0.25, 0.25, 0.27))
	for i in 9:
		var a: float = TAU * float(i) / 9.0
		_mesh(root, stone, stone_mat, Vector3(cos(a) * 0.85, 0.12, sin(a) * 0.85))

	_mesh(root, _cylinder(0.0, 0.42, 1.25, 8), _glow(Color(1.0, 0.45, 0.1), true), Vector3(0.0, 0.8, 0.0))
	_mesh(root, _cylinder(0.0, 0.24, 0.9, 8), _glow(Color(1.0, 0.85, 0.3), true), Vector3(0.0, 0.7, 0.0))

	fire_light = OmniLight3D.new()
	fire_light.light_color = Color(1.0, 0.55, 0.22)
	fire_light.light_energy = 3.0
	fire_light.omni_range = 24.0
	fire_light.shadow_enabled = false
	fire_light.position = Vector3(0.0, 1.4, 0.0)
	root.add_child(fire_light)

	obstacles.add(Vector2.ZERO, 1.0, 1.0)


func _add_sign(root: Node3D) -> void:
	var sign_pos := Vector3(-3.2, 0.0, 3.0)
	var yaw: float = atan2(Config.SPAWN.x - sign_pos.x, Config.SPAWN.y - sign_pos.z)
	var holder := Node3D.new()
	holder.position = sign_pos
	holder.rotation.y = yaw
	root.add_child(holder)

	var wood := _mat(Color(0.25, 0.16, 0.09))
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 2.6, 0.14)
	_mesh(holder, post, wood, Vector3(0.0, 1.3, 0.0))
	var board := BoxMesh.new()
	board.size = Vector3(3.6, 1.75, 0.1)
	_mesh(holder, board, wood, Vector3(0.0, 2.2, 0.0))

	var text := Label3D.new()
	text.text = "SAFE ZONE\nThe monster cannot enter here.\nStep outside the green ring\nand it will hunt you.\n\nMOVE LIKE A GORILLA:\nPush your fists off the ground,\ntrees and rocks. Right stick: turn"
	text.pixel_size = 0.0045
	text.font_size = 36
	text.outline_size = 4
	text.modulate = Color(0.95, 0.9, 0.75)
	text.outline_modulate = Color(0.05, 0.03, 0.02)
	text.position = Vector3(0.0, 2.2, 0.07)
	holder.add_child(text)

	obstacles.add(Vector2(sign_pos.x, sign_pos.z), 0.3, 2.6)


# ---------------------------------------------------------------- landmarks

func _add_pylons(root: Node3D) -> void:
	var defs: Array = [
		{"pos": Vector2(0.0, -70.0), "color": Color(0.3, 0.55, 1.0), "label": "N"},
		{"pos": Vector2(70.0, 0.0), "color": Color(1.0, 0.85, 0.2), "label": "E"},
		{"pos": Vector2(0.0, 70.0), "color": Color(1.0, 0.3, 0.25), "label": "S"},
		{"pos": Vector2(-70.0, 0.0), "color": Color(0.75, 0.35, 1.0), "label": "W"},
	]
	var shaft := _cylinder(0.45, 0.6, 14.0, 10)
	var cap := SphereMesh.new()
	cap.radius = 1.0
	cap.height = 2.0
	cap.radial_segments = 12
	cap.rings = 6
	for d: Dictionary in defs:
		var p: Vector2 = d["pos"]
		var c: Color = d["color"]
		_mesh(root, shaft, _glow(c.darkened(0.35), true), Vector3(p.x, 7.0, p.y))
		_mesh(root, cap, _glow(c, true), Vector3(p.x, 14.5, p.y))
		obstacles.add(p, 0.8, 14.0)
		landmarks.append(d)


# --------------------------------------------------------------------- trees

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


func _add_forest(root: Node3D) -> void:
	var trunk_mesh := _cylinder(0.2, 0.3, 3.0, 6)
	var canopy_mesh := _cylinder(0.0, 1.7, 4.6, 7)
	var trunk_xf: Array[Transform3D] = []
	var trunk_col := PackedColorArray()
	var canopy_xf: Array[Transform3D] = []
	var canopy_col := PackedColorArray()
	var placed: int = 0
	var attempts: int = 0
	while placed < 560 and attempts < 4000:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 4.0, Config.MAP_RADIUS - 3.0)
		if _near_landmark(p, 4.0):
			continue
		var s: float = _rng.randf_range(0.8, 1.7)
		var yaw: float = _rng.randf() * TAU
		trunk_xf.append(Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(p.x, 1.5 * s, p.y)))
		trunk_col.append(Color(0.2, 0.12, 0.07).lerp(Color(0.3, 0.2, 0.12), _rng.randf()))
		var cb := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.3), s))
		canopy_xf.append(Transform3D(cb, Vector3(p.x, 4.4 * s, p.y)))
		canopy_col.append(Color(0.04, 0.16, 0.07).lerp(Color(0.09, 0.3, 0.12), _rng.randf()))
		obstacles.add(p, 0.4 * s, 3.0 * s)
		placed += 1
	_add_multimesh(root, trunk_mesh, trunk_xf, trunk_col)
	_add_multimesh(root, canopy_mesh, canopy_xf, canopy_col)


func _add_rocks(root: Node3D) -> void:
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 1.0
	rock_mesh.height = 2.0
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4
	var xf: Array[Transform3D] = []
	var col := PackedColorArray()
	var placed: int = 0
	var attempts: int = 0
	while placed < 90 and attempts < 1000:
		attempts += 1
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 5.0, Config.MAP_RADIUS - 3.0)
		if _near_landmark(p, 5.0):
			continue
		var sx: float = _rng.randf_range(0.7, 2.2)
		var sz: float = _rng.randf_range(0.7, 2.2)
		var sy: float = _rng.randf_range(0.5, 1.3)
		var b := Basis.from_euler(Vector3(0.0, _rng.randf() * TAU, 0.0)).scaled(Vector3(sx, sy, sz))
		xf.append(Transform3D(b, Vector3(p.x, sy * 0.4, p.y)))
		var g: float = _rng.randf_range(0.14, 0.26)
		col.append(Color(g, g, g * 1.1))
		obstacles.add(p, maxf(sx, sz) * 0.85, 1.4 * sy)
		placed += 1
	_add_multimesh(root, rock_mesh, xf, col)


func _add_grass(root: Node3D) -> void:
	var tuft := _cylinder(0.0, 0.14, 0.5, 3)
	tuft.cap_bottom = false
	var xf: Array[Transform3D] = []
	var col := PackedColorArray()
	for i in 2600:
		var p: Vector2 = _random_ring_point(Config.SAFE_RADIUS + 0.6, Config.MAP_RADIUS)
		var s: float = _rng.randf_range(0.7, 1.7)
		var b := Basis.from_euler(Vector3(0.0, _rng.randf() * TAU, 0.0)).scaled(Vector3(s, s, s))
		xf.append(Transform3D(b, Vector3(p.x, 0.2 * s, p.y)))
		col.append(Color(0.06, 0.16, 0.05).lerp(Color(0.16, 0.3, 0.1), _rng.randf()))
	_add_multimesh(root, tuft, xf, col)


func _add_multimesh(root: Node3D, mesh: Mesh, xf: Array[Transform3D], col: PackedColorArray) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, col[i])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = mat
	root.add_child(inst)
