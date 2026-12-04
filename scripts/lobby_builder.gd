extends RefCounted
## The lobby: a dim underground bunker in the spirit of a horror-game hub. A big vault door
## leads to the level, a red START button waits on a pedestal, boards show your stats and the
## rules, creepy posters watch from the walls, and crates and pillars let you practise swinging.

const Config = preload("res://scripts/config.gd")
const UiFont = preload("res://scripts/ui_font.gd")
const ObstacleGrid = preload("res://scripts/obstacle_grid.gd")
const TextureGen = preload("res://scripts/texture_gen.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

var obstacles = ObstacleGrid.new()
var root: Node3D
var start_button_pos: Vector3 = Vector3.ZERO     # world position of the red button
var start_button_visual: MeshInstance3D
var start_button_mat: StandardMaterial3D
var door: Node3D
var door_light: OmniLight3D
var portal_mat: StandardMaterial3D
var countdown_label: Label3D
var stats_label: Label3D
var beep_player: AudioStreamPlayer
var rumble_player: AudioStreamPlayer

var _t: float = 0.0
var _lamps: Array[OmniLight3D] = []
var _bulbs: Array[StandardMaterial3D] = []
var _emergency: OmniLight3D
var _emergency_mat: StandardMaterial3D
var _drone: AudioStreamPlayer
var _drip: AudioStreamPlayer3D
var _drip_timer: float = 3.0
var _rng := RandomNumberGenerator.new()
var _glow_tex: ImageTexture
var _concrete: StandardMaterial3D
var _metal: StandardMaterial3D
var _rust: StandardMaterial3D
var _wood: StandardMaterial3D
var _dark: StandardMaterial3D


func build(parent: Node3D) -> Node3D:
	_rng.seed = 1313
	_glow_tex = TextureGen.glow_texture()
	root = Node3D.new()
	root.name = "Lobby"
	root.position = Config.LOBBY_CENTER
	parent.add_child(root)
	_make_materials()
	_add_room()
	_add_lamps()
	_add_door()
	_add_pedestal()
	_add_boards()
	_add_posters()
	_add_props()
	_add_dust()
	_add_audio()
	return root


func spawn_world() -> Vector2:
	return Vector2(Config.LOBBY_CENTER.x + Config.LOBBY_SPAWN.x, Config.LOBBY_CENTER.z + Config.LOBBY_SPAWN.y)


func set_active(on: bool) -> void:
	root.visible = on
	if on:
		_drone.play()
	else:
		_drone.stop()
		UiFont.set_text(countdown_label, "")
		close_door_instant()


func _obs(x: float, z: float, r: float, h: float) -> void:
	obstacles.add(Vector2(Config.LOBBY_CENTER.x + x, Config.LOBBY_CENTER.z + z), r, h)


# ---------------------------------------------------------------- materials

func _tex_mat(seed_value: int, freq: float, a: Color, b: Color, bump: float, tri_scale: float, nscale: float = 1.0) -> StandardMaterial3D:
	var pair: Dictionary = TextureGen.make_pair(seed_value, freq, 4, a, b, bump, 128)
	var m := StandardMaterial3D.new()
	m.albedo_texture = pair["albedo"]
	m.normal_enabled = true
	m.normal_texture = pair["normal"]
	m.normal_scale = nscale
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(tri_scale, tri_scale, tri_scale)
	m.roughness = 0.9
	return m


func _make_materials() -> void:
	_concrete = _tex_mat(61, 0.05, Color(0.2, 0.2, 0.21), Color(0.34, 0.33, 0.32), 4.0, 0.3)
	_metal = _tex_mat(62, 0.04, Color(0.16, 0.18, 0.2), Color(0.3, 0.32, 0.34), 2.0, 0.5, 0.6)
	_metal.metallic = 0.55
	_metal.roughness = 0.5
	_rust = _tex_mat(63, 0.08, Color(0.22, 0.1, 0.05), Color(0.42, 0.22, 0.1), 5.0, 0.45)
	_wood = _tex_mat(64, 0.03, Color(0.22, 0.15, 0.09), Color(0.34, 0.25, 0.16), 1.5, 0.7, 0.6)
	_dark = StandardMaterial3D.new()
	_dark.albedo_color = Color(0.05, 0.05, 0.06)
	_dark.roughness = 0.8


func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.disable_fog = true
	return m


func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation_degrees = rot_deg
	parent.add_child(m)
	return m


func _cyl(top: float, bottom: float, h: float, segs: int = 16) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


func _halo(parent: Node3D, pos: Vector3, size: float, color: Color) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _glow_tex
	m.albedo_color = color
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.disable_fog = true
	_mi(parent, q, m, pos)


# --------------------------------------------------------------------- room

func _add_room() -> void:
	var r: float = Config.LOBBY_RADIUS + 1.0
	_mi(root, _cyl(r, r, 0.3, 48), _concrete, Vector3(0.0, -0.15, 0.0))

	var wall := _cyl(r, r, 7.0, 48)
	wall.cap_top = false
	wall.cap_bottom = false
	var wm: StandardMaterial3D = _concrete.duplicate()
	wm.cull_mode = BaseMaterial3D.CULL_FRONT
	_mi(root, wall, wm, Vector3(0.0, 3.5, 0.0))

	_mi(root, _cyl(r + 1.0, r + 1.0, 0.4, 48), _dark, Vector3(0.0, 7.2, 0.0))

	# Ceiling beams and a rusty ring pipe.
	for i in 8:
		var a: float = TAU * float(i) / 8.0
		var beam := _mi(root, _box(r * 2.0, 0.4, 0.45), _metal, Vector3(0.0, 6.75, 0.0), Vector3(0.0, rad_to_deg(a), 0.0))
		beam.scale = Vector3(1.0, 1.0, 1.0)
	var ring := TorusMesh.new()
	ring.inner_radius = r - 0.55
	ring.outer_radius = r - 0.25
	ring.rings = 48
	ring.ring_segments = 8
	_mi(root, ring, _rust, Vector3(0.0, 5.5, 0.0))
	for i in 7:
		var a: float = TAU * (float(i) + 0.5) / 7.0
		var pipe := _mi(root, _cyl(0.13, 0.13, 7.0, 10), _rust, Vector3(cos(a) * (r - 0.25), 3.5, sin(a) * (r - 0.25)))
		pipe.scale = Vector3(1.0, 1.0, 1.0)

	# Hanging chains and cables.
	for i in 12:
		var a: float = _rng.randf() * TAU
		var d: float = _rng.randf_range(2.0, Config.LOBBY_RADIUS - 2.0)
		var len: float = _rng.randf_range(1.0, 2.6)
		_mi(root, _cyl(0.025, 0.025, len, 5), _dark, Vector3(cos(a) * d, 6.55 - len * 0.5, sin(a) * d))

	# Hazard stripe leading from the spawn to the door.
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.55, 0.42, 0.05)
	stripe_mat.roughness = 1.0
	for i in 9:
		var seg := _mi(root, _box(0.9, 0.02, 0.7), stripe_mat if i % 2 == 0 else _dark, Vector3(0.0, 0.012, 6.0 - float(i) * 1.1))
		seg.scale = Vector3(1.0, 1.0, 1.0)


func _add_lamps() -> void:
	for i in 6:
		var a: float = TAU * (float(i) + 0.5) / 6.0
		var p := Vector3(cos(a) * 8.5, 0.0, sin(a) * 8.5)
		_mi(root, _cyl(0.02, 0.02, 1.1, 5), _dark, p + Vector3(0.0, 6.4, 0.0))
		_mi(root, _cyl(0.1, 0.42, 0.26, 12), _metal, p + Vector3(0.0, 5.82, 0.0))
		var bulb := SphereMesh.new()
		bulb.radius = 0.12
		bulb.height = 0.24
		bulb.radial_segments = 10
		bulb.rings = 5
		var bm: StandardMaterial3D = _glow(Color(1.0, 0.82, 0.5))
		_bulbs.append(bm)
		_mi(root, bulb, bm, p + Vector3(0.0, 5.66, 0.0))
		_halo(root, p + Vector3(0.0, 5.66, 0.0), 1.8, Color(1.0, 0.7, 0.35, 0.35))
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.78, 0.5)
		l.light_energy = 1.2
		l.omni_range = 11.0
		l.omni_attenuation = 1.2
		l.shadow_enabled = false
		l.position = p + Vector3(0.0, 5.3, 0.0)
		root.add_child(l)
		_lamps.append(l)


func _add_door() -> void:
	var z: float = -(Config.LOBBY_RADIUS + 0.3)
	# Glowing portal on the wall behind the door.
	portal_mat = _glow(Color(0.02, 0.03, 0.03))
	_mi(root, _cyl(2.5, 2.5, 0.05, 32), portal_mat, Vector3(0.0, 3.0, z - 0.1), Vector3(90.0, 0.0, 0.0))
	door_light = OmniLight3D.new()
	door_light.light_color = Color(0.7, 1.0, 0.8)
	door_light.light_energy = 0.0
	door_light.omni_range = 12.0
	door_light.shadow_enabled = false
	door_light.position = Vector3(0.0, 3.0, z + 1.5)
	root.add_child(door_light)

	# Heavy steel frame.
	var frame := TorusMesh.new()
	frame.inner_radius = 2.5
	frame.outer_radius = 3.0
	frame.rings = 40
	frame.ring_segments = 10
	_mi(root, frame, _metal, Vector3(0.0, 3.0, z), Vector3(90.0, 0.0, 0.0))

	# The vault door itself (slides up into the ceiling when opened).
	door = Node3D.new()
	door.position = Vector3(0.0, 3.0, z + 0.1)
	root.add_child(door)
	_mi(door, _cyl(2.55, 2.55, 0.4, 32), _metal, Vector3.ZERO, Vector3(90.0, 0.0, 0.0))
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.62
	wheel.outer_radius = 0.78
	wheel.rings = 24
	wheel.ring_segments = 8
	_mi(door, wheel, _rust, Vector3(0.0, 0.0, 0.3), Vector3(90.0, 0.0, 0.0))
	for k in 4:
		_mi(door, _cyl(0.05, 0.05, 1.6, 8), _rust, Vector3(0.0, 0.0, 0.3), Vector3(0.0, 0.0, 45.0 * float(k)))
	for k in 14:
		var a: float = TAU * float(k) / 14.0
		var rivet := SphereMesh.new()
		rivet.radius = 0.09
		rivet.height = 0.18
		rivet.radial_segments = 8
		rivet.rings = 4
		_mi(door, rivet, _rust, Vector3(cos(a) * 2.2, sin(a) * 2.2, 0.22))
	var title := Label3D.new()
	title.text = "LEVEL 1"
	title.pixel_size = 0.011
	title.font_size = 64
	title.outline_size = 10
	title.modulate = Color(0.9, 0.8, 0.5)
	title.outline_modulate = Color(0.05, 0.03, 0.0)
	title.position = Vector3(0.0, 1.45, 0.26)
	UiFont.setup(title, 3.2, 1.0, 12.0)
	door.add_child(title)

	# Emergency lamp above the door.
	_emergency_mat = _glow(Color(1.0, 0.1, 0.05))
	_mi(root, _cyl(0.2, 0.2, 0.22, 12), _emergency_mat, Vector3(0.0, 6.2, z + 0.4))
	_emergency = OmniLight3D.new()
	_emergency.light_color = Color(1.0, 0.1, 0.05)
	_emergency.light_energy = 0.0
	_emergency.omni_range = 9.0
	_emergency.shadow_enabled = false
	_emergency.position = Vector3(0.0, 5.9, z + 1.0)
	root.add_child(_emergency)

	_obs(0.0, z + 0.2, 2.8, 100.0)


func _add_pedestal() -> void:
	var z: float = -5.0
	_mi(root, _cyl(0.5, 0.58, 1.0, 16), _metal, Vector3(0.0, 0.5, z))
	_mi(root, _cyl(0.54, 0.54, 0.05, 16), _dark, Vector3(0.0, 1.02, z))
	start_button_mat = _glow(Color(1.0, 0.1, 0.08))
	start_button_visual = _mi(root, _cyl(0.17, 0.17, 0.09, 20), start_button_mat, Vector3(0.0, 1.09, z))
	start_button_pos = Config.LOBBY_CENTER + Vector3(0.0, 1.14, z)
	# Small sign plate on the front of the pedestal.
	var plate_holder := Node3D.new()
	plate_holder.position = Vector3(0.0, 0.62, z + 0.545)
	plate_holder.rotation_degrees = Vector3(-14.0, 0.0, 0.0)
	root.add_child(plate_holder)
	_mi(plate_holder, _box(0.62, 0.22, 0.04), _dark, Vector3.ZERO)
	var label := Label3D.new()
	label.text = "START"
	label.pixel_size = 0.0028
	label.font_size = 48
	label.outline_size = 3
	label.modulate = Color(1.0, 0.35, 0.28)
	label.outline_modulate = Color(0.1, 0.0, 0.0)
	label.position = Vector3(0.0, 0.0, 0.025)
	UiFont.setup(label, 0.52, 0.17, 12.0)
	plate_holder.add_child(label)
	UiFont.far_hide(plate_holder, 12.0)
	_halo(root, Vector3(0.0, 1.15, z), 1.2, Color(1.0, 0.15, 0.1, 0.5))

	# Countdown shown on a sign hanging from the ceiling, facing the entrance.
	var sign_pos := Vector3(0.0, 3.6, z - 1.6)
	_mi(root, _cyl(0.02, 0.02, 3.0, 5), _dark, sign_pos + Vector3(-0.5, 1.7, 0.0))
	_mi(root, _cyl(0.02, 0.02, 3.0, 5), _dark, sign_pos + Vector3(0.5, 1.7, 0.0))
	UiFont.far_hide(_mi(root, _box(1.5, 1.2, 0.1), _dark, sign_pos), 12.0)
	UiFont.far_hide(_mi(root, _box(1.6, 1.3, 0.06), _metal, sign_pos + Vector3(0.0, 0.0, -0.05)), 12.0)
	countdown_label = Label3D.new()
	countdown_label.text = ""
	countdown_label.pixel_size = 0.009
	countdown_label.font_size = 120
	countdown_label.outline_size = 6
	countdown_label.modulate = Color(1.0, 0.3, 0.2)
	countdown_label.outline_modulate = Color(0.1, 0.0, 0.0)
	countdown_label.position = sign_pos + Vector3(0.0, 0.0, 0.06)
	UiFont.setup(countdown_label, 1.2, 0.95, 12.0)
	root.add_child(countdown_label)

	_obs(0.0, z, 0.6, 1.0)


func _board(pos: Vector3, size: Vector2, text: String, font_px: int, pix: float, col: Color) -> Label3D:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = atan2(-pos.x, -pos.z)
	root.add_child(holder)
	_mi(holder, _box(size.x, size.y, 0.12), _dark, Vector3.ZERO)
	_mi(holder, _box(size.x + 0.2, size.y + 0.2, 0.08), _metal, Vector3(0.0, 0.0, -0.06))
	var l := Label3D.new()
	l.text = text
	l.pixel_size = pix
	l.font_size = font_px
	l.outline_size = 4
	l.modulate = col
	l.outline_modulate = Color(0.0, 0.0, 0.0)
	l.position = Vector3(0.0, 0.0, 0.07)
	UiFont.setup(l, size.x * 0.9, size.y * 0.9, 12.0)
	holder.add_child(l)
	UiFont.far_hide(holder, 12.0)
	return l


func _add_boards() -> void:
	var r: float = Config.LOBBY_RADIUS - 0.2
	var a_left: float = deg_to_rad(200.0)
	var a_right: float = deg_to_rad(-20.0)
	stats_label = _board(Vector3(cos(a_left) * r, 2.7, sin(a_left) * r), Vector2(3.8, 2.4),
			"RUNS 0\nESCAPES 0\nCAUGHT 0", 56, 0.0085, Color(0.6, 1.0, 0.7))
	_board(Vector3(cos(a_right) * r, 2.7, sin(a_right) * r), Vector2(4.0, 2.2),
			"SWING YOUR FISTS\nTO MOVE\n\nSTAY IN THE LIGHT", 56, 0.0085, Color(0.95, 0.9, 0.7))
	# Credit for the monster model (CC BY 4.0 requires it)
	_board(Vector3(cos(deg_to_rad(158.0)) * r, 1.7, sin(deg_to_rad(158.0)) * r), Vector2(2.8, 0.8),
			"MONSTER MODEL\nFUN MONKEY HORROR RIG BY RADIELL31 (CC BY 4.0)", 40, 0.005, Color(0.75, 0.7, 0.6))
	set_stats(0, 0, 0)


func set_stats(runs: int, escapes: int, caught: int) -> void:
	UiFont.set_text(stats_label, "RUNS %d\nESCAPES %d\nCAUGHT %d" % [runs, escapes, caught])


func _add_posters() -> void:
	var r: float = Config.LOBBY_RADIUS - 0.15
	var lines: Array = ["", "RUN", ""]
	var angles: Array = [60.0, 125.0, 245.0]
	for i in 3:
		var a: float = deg_to_rad(float(angles[i]))
		var pos := Vector3(cos(a) * r, 3.4, sin(a) * r)
		var holder := Node3D.new()
		holder.position = pos
		holder.rotation.y = atan2(-pos.x, -pos.z)
		root.add_child(holder)
		_mi(holder, _box(2.0, 2.6, 0.08), _dark, Vector3.ZERO)
		var eye := SphereMesh.new()
		eye.radius = 0.11
		eye.height = 0.22
		eye.radial_segments = 10
		eye.rings = 5
		var em: StandardMaterial3D = _glow(Color(1.0, 0.1, 0.05))
		_mi(holder, eye, em, Vector3(-0.32, 0.45, 0.06))
		_mi(holder, eye, em, Vector3(0.32, 0.45, 0.06))
		_halo(holder, Vector3(-0.32, 0.45, 0.1), 0.7, Color(1.0, 0.1, 0.05, 0.5))
		_halo(holder, Vector3(0.32, 0.45, 0.1), 0.7, Color(1.0, 0.1, 0.05, 0.5))
		var l := Label3D.new()
		l.text = lines[i]
		l.pixel_size = 0.006
		l.font_size = 52
		l.outline_size = 6
		l.modulate = Color(0.8, 0.12, 0.1)
		l.outline_modulate = Color(0.0, 0.0, 0.0)
		l.position = Vector3(0.0, -0.55, 0.06)
		UiFont.setup(l, 1.7, 0.8, 12.0)
		holder.add_child(l)
		UiFont.far_hide(holder, 12.0)


func _add_props() -> void:
	# A staircase of crates to practise climbing on.
	var crate_defs: Array = [[7.8, 5.0, 1.0], [9.3, 5.7, 1.8], [10.7, 6.5, 2.6]]
	for d: Array in crate_defs:
		var x: float = d[0]
		var z: float = d[1]
		var h: float = d[2]
		_mi(root, _box(1.5, h, 1.5), _wood, Vector3(x, h * 0.5, z), Vector3(0.0, 8.0 * h, 0.0))
		_obs(x, z, 0.85, h)
	# Pillars to push off.
	for p: Array in [[-8.0, 6.0], [-5.8, 8.2], [-9.6, 8.8]]:
		var x: float = p[0]
		var z: float = p[1]
		_mi(root, _cyl(0.3, 0.34, 6.5, 14), _concrete, Vector3(x, 3.25, z))
		_obs(x, z, 0.34, 6.5)
	# Rusty barrels.
	for p: Array in [[-3.5, 2.5], [3.8, 1.5], [-6.5, -4.5], [6.5, -6.5], [-2.0, -8.5]]:
		var x: float = p[0]
		var z: float = p[1]
		_mi(root, _cyl(0.4, 0.4, 1.0, 14), _rust, Vector3(x, 0.5, z))
		_mi(root, _cyl(0.42, 0.42, 0.06, 14), _metal, Vector3(x, 0.72, z))
		_obs(x, z, 0.42, 1.0)
	# Benches along the entrance.
	for sx in [-1.0, 1.0]:
		_mi(root, _box(2.6, 0.12, 0.7), _wood, Vector3(3.2 * sx, 0.5, 10.0))
		_mi(root, _box(0.12, 0.5, 0.6), _metal, Vector3(3.2 * sx - 1.1, 0.25, 10.0))
		_mi(root, _box(0.12, 0.5, 0.6), _metal, Vector3(3.2 * sx + 1.1, 0.25, 10.0))
		_obs(3.2 * sx, 10.0, 0.9, 0.55)


func _add_dust() -> void:
	var p := CPUParticles3D.new()
	p.amount = 70
	p.lifetime = 10.0
	p.preprocess = 10.0
	p.local_coords = true
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _glow_tex
	m.albedo_color = Color(1.0, 0.85, 0.6, 0.5)
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	p.material_override = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 11.0
	p.direction = Vector3(0.2, 1.0, 0.1)
	p.spread = 90.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.02
	p.initial_velocity_max = 0.12
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 0.9, 0.7, 0.8), Color(1, 0.9, 0.7, 0.6), Color(1, 1, 1, 0.0)])
	p.color_ramp = g
	p.position = Vector3(0.0, 3.0, 0.0)
	root.add_child(p)


func _add_audio() -> void:
	_drone = AudioStreamPlayer.new()
	_drone.stream = AudioGen.drone()
	_drone.volume_db = -18.0
	root.add_child(_drone)
	_drip = AudioStreamPlayer3D.new()
	_drip.stream = AudioGen.drip()
	_drip.unit_size = 8.0
	_drip.volume_db = -8.0
	root.add_child(_drip)
	beep_player = AudioStreamPlayer.new()
	beep_player.volume_db = -3.0
	root.add_child(beep_player)
	rumble_player = AudioStreamPlayer.new()
	rumble_player.stream = AudioGen.rumble()
	rumble_player.volume_db = 0.0
	root.add_child(rumble_player)


# ------------------------------------------------------------------ runtime

func beep(freq: float) -> void:
	beep_player.stream = AudioGen.beep(freq)
	beep_player.play()


func open_door(seconds: float, tree: SceneTree) -> void:
	rumble_player.play()
	var tw: Tween = tree.create_tween()
	tw.set_parallel(true)
	tw.tween_property(door, "position:y", 9.6, seconds).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tw.tween_property(door_light, "light_energy", 3.5, seconds)
	tw.tween_property(portal_mat, "albedo_color", Color(0.75, 1.0, 0.85), seconds)


func close_door_instant() -> void:
	door.position.y = 3.0
	door_light.light_energy = 0.0
	portal_mat.albedo_color = Color(0.02, 0.03, 0.03)


func press_button_visual(on: bool) -> void:
	start_button_visual.position.y = 1.05 if on else 1.09
	start_button_mat.albedo_color = Color(0.2, 1.0, 0.35) if on else Color(1.0, 0.1, 0.08)


func update(delta: float, counting_down: bool) -> void:
	if not root.visible:
		return
	_t += delta
	for i in _lamps.size():
		var f: float = 1.0 + 0.1 * sin(_t * (9.0 + float(i)) + float(i)) + 0.06 * sin(_t * 31.0 + float(i) * 2.0)
		# one lamp flickers badly, like in a horror game
		if i == 2 and fmod(_t, 7.0) > 6.3:
			f *= 0.15 + 0.85 * absf(sin(_t * 40.0))
		_lamps[i].light_energy = 1.2 * f
		_bulbs[i].albedo_color = Color(1.0, 0.82, 0.5) * clampf(f, 0.2, 1.2)
	var pulse: float = 0.5 + 0.5 * sin(_t * (9.0 if counting_down else 2.2))
	_emergency.light_energy = pulse * (3.0 if counting_down else 1.2)
	_emergency_mat.albedo_color = Color(1.0, 0.1, 0.05) * (0.25 + 0.75 * pulse)
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = _rng.randf_range(2.0, 6.0)
		_drip.position = Vector3(_rng.randf_range(-9.0, 9.0), 0.1, _rng.randf_range(-9.0, 9.0))
		_drip.pitch_scale = _rng.randf_range(0.8, 1.3)
		_drip.play()
