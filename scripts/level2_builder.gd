extends RefCounted
## Level 2: the maintenance halls under the forest. You drop in through the vent into a lit
## safe pad. Cross the dark hall - pillars, crates and low walls to hide behind - to the
## green EXIT door on the far side. The monster prowls here too, and only hunts you once you
## wander inside its radius.

const Config = preload("res://scripts/config.gd")
const UiFont = preload("res://scripts/ui_font.gd")
const ObstacleGrid = preload("res://scripts/obstacle_grid.gd")
const TextureGen = preload("res://scripts/texture_gen.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

var root: Node3D
var obstacles = ObstacleGrid.new()
var center2: Vector2 = Vector2(Config.LEVEL2_CENTER.x, Config.LEVEL2_CENTER.z)
var exit_pos: Vector2 = Vector2.ZERO          # world x, z of the exit door
var leave_button_pos: Vector3 = Vector3.ZERO  # world position of the LEAVE button

var _rng := RandomNumberGenerator.new()
var _concrete: StandardMaterial3D
var _metal: StandardMaterial3D
var _crate_mat: StandardMaterial3D
var _lamps: Array = []         # {light, mat, base, phase, dying}
var _time: float = 0.0
var _drip_clock: float = 1.0
var _exit_holder: Node3D
var _exit_obs: Array[int] = []
var _exit_light: OmniLight3D
var _drip: AudioStreamPlayer3D
var _drone: AudioStreamPlayer3D


func spawn_world() -> Vector2:
	return center2 + Vector2(0.0, 2.0)


func build(parent: Node3D) -> void:
	_rng.seed = 777001
	root = Node3D.new()
	root.name = "Level2"
	root.position = Config.LEVEL2_CENTER
	parent.add_child(root)
	_make_materials()
	_add_shell()
	_add_pad()
	_add_pillars()
	_add_walls()
	_add_crates()
	_add_pipes()
	_add_lamps()
	_add_exit()
	_add_leave_button()
	_add_audio()
	randomize_exit()
	set_active(false)


func set_active(on: bool) -> void:
	root.visible = on
	if on:
		if not _drone.playing:
			_drone.play()
		if not _drip.playing:
			_drip.play()
	else:
		_drone.stop()
		_drip.stop()


func update(delta: float) -> void:
	if not root.visible:
		return
	_time += delta
	_drip_clock -= delta
	if _drip_clock <= 0.0:
		_drip_clock = _rng.randf_range(2.5, 6.0)
		_drip.position = Vector3(_rng.randf_range(-20.0, 20.0), 2.0, _rng.randf_range(-20.0, 20.0))
		_drip.play()
	for l: Dictionary in _lamps:
		var f: float = 1.0
		if l["dying"]:
			var n: float = sin(_time * 23.0 + l["phase"]) * sin(_time * 7.3 + l["phase"] * 2.0)
			f = 1.0 if n > -0.35 else 0.12
		else:
			f = 0.93 + 0.07 * sin(_time * 3.1 + l["phase"])
		var light: OmniLight3D = l["light"]
		light.light_energy = float(l["base"]) * f
		var mat: StandardMaterial3D = l["mat"]
		mat.albedo_color = Color(1.0, 0.85, 0.55) * (0.25 + 0.75 * f)


# --------------------------------------------------------------- materials

func _tex_mat(seed_value: int, a: Color, b: Color, scale: float) -> StandardMaterial3D:
	var t: Dictionary = TextureGen.make_pair(seed_value, 0.06, 4, a, b, 5.0, 128)
	var m := StandardMaterial3D.new()
	m.albedo_texture = t["albedo"]
	m.normal_enabled = true
	m.normal_texture = t["normal"]
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.roughness = 0.95
	return m


func _make_materials() -> void:
	_concrete = _tex_mat(61, Color(0.22, 0.22, 0.23), Color(0.45, 0.44, 0.42), 0.4)
	_crate_mat = _tex_mat(63, Color(0.17, 0.13, 0.08), Color(0.33, 0.25, 0.15), 0.9)
	_metal = StandardMaterial3D.new()
	_metal.albedo_color = Color(0.2, 0.21, 0.23)
	_metal.metallic = 0.7
	_metal.roughness = 0.45


func _glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.disable_fog = true
	return m


func _beam_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(c.r, c.g, c.b, 0.25)
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cyl(top: float, bottom: float, height: float, segs: int = 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = segs
	c.rings = 1
	return c


func _obs(local: Vector2, r: float, h: float) -> int:
	return obstacles.add(center2 + local, r, h)


# ------------------------------------------------------------------- shell

func _add_shell() -> void:
	var r: float = Config.LEVEL2_RADIUS
	_mesh(root, _cyl(r + 1.0, r + 1.0, 0.4, 48), _concrete, Vector3(0.0, -0.2, 0.0))
	var wall := _cyl(r + 1.0, r + 1.0, 9.6, 48)
	wall.cap_top = false
	wall.cap_bottom = false
	var wm: StandardMaterial3D = _concrete.duplicate()
	wm.cull_mode = BaseMaterial3D.CULL_FRONT
	_mesh(root, wall, wm, Vector3(0.0, 4.8, 0.0))
	_mesh(root, _cyl(r + 1.0, r + 1.0, 0.5, 48), _concrete, Vector3(0.0, 9.55, 0.0))
	# Ceiling support ribs
	var rib := BoxMesh.new()
	rib.size = Vector3(1.0, 0.7, r * 2.0)
	for k in 5:
		var m := _mesh(root, rib, _concrete, Vector3(0.0, 8.95, 0.0))
		m.rotation.y = PI * float(k) / 5.0


func _add_pad() -> void:
	# Lit safe pad under the vent
	var plate := _tex_mat(65, Color(0.2, 0.21, 0.22), Color(0.36, 0.36, 0.35), 0.5)
	_mesh(root, _cyl(Config.LEVEL2_SAFE_RADIUS, Config.LEVEL2_SAFE_RADIUS, 0.06, 40), plate, Vector3(0.0, 0.03, 0.0))
	var ring := TorusMesh.new()
	ring.inner_radius = Config.LEVEL2_SAFE_RADIUS - 0.12
	ring.outer_radius = Config.LEVEL2_SAFE_RADIUS + 0.04
	ring.rings = 48
	ring.ring_segments = 6
	_mesh(root, ring, _glow(Color(0.3, 1.0, 0.5)), Vector3(0.0, 0.07, 0.0))
	# Open vent shaft in the ceiling with a shaft of light
	var frame := BoxMesh.new()
	frame.size = Vector3(2.8, 0.3, 2.8)
	_mesh(root, frame, _metal, Vector3(0.0, 9.0, 0.0))
	var hole := BoxMesh.new()
	hole.size = Vector3(2.1, 0.1, 2.1)
	_mesh(root, hole, _glow(Color(0.5, 0.75, 1.0)), Vector3(0.0, 8.84, 0.0))
	var spot := OmniLight3D.new()
	spot.omni_range = 16.0
	spot.light_color = Color(0.75, 0.9, 1.0)
	spot.light_energy = 2.2
	spot.position = Vector3(0.0, 6.0, 0.0)
	spot.shadow_enabled = false
	root.add_child(spot)
	var cone := _mesh(root, _cyl(0.9, 1.5, 8.6, 14), _beam_mat(Color(0.6, 0.8, 1.0)), Vector3(0.0, 4.5, 0.0))
	(cone.material_override as StandardMaterial3D).albedo_color = Color(0.6, 0.8, 1.0, 0.07)


# ---------------------------------------------------------------- clutter

func _free_spot(rmin: float, rmax: float, keep_clear: float) -> Vector2:
	for attempt in 40:
		var a: float = _rng.randf() * TAU
		var r: float = sqrt(_rng.randf_range(rmin * rmin, rmax * rmax))
		var p := Vector2(cos(a), sin(a)) * r
		if p.length() > keep_clear:
			return p
	return Vector2(rmax, 0.0)


func _add_pillars() -> void:
	var shaft := _cyl(0.55, 0.62, 9.0, 10)
	for i in 34:
		var p: Vector2 = _free_spot(11.0, Config.LEVEL2_RADIUS - 4.0, 11.0)
		_mesh(root, shaft, _concrete, Vector3(p.x, 4.5, p.y))
		_obs(p, 0.62, 9.0)


func _add_walls() -> void:
	# Low partitions to hide behind and to break up straight lines.
	for i in 13:
		var p: Vector2 = _free_spot(14.0, Config.LEVEL2_RADIUS - 10.0, 14.0)
		var ang: float = _rng.randf() * PI
		var length: float = _rng.randf_range(4.0, 8.0)
		var height: float = _rng.randf_range(2.2, 3.2)
		var b := BoxMesh.new()
		b.size = Vector3(length, height, 0.5)
		var m := _mesh(root, b, _concrete, Vector3(p.x, height * 0.5, p.y))
		m.rotation.y = ang
		var dir := Vector2(cos(ang), -sin(ang))
		var steps: int = int(length / 0.5)
		for k in steps + 1:
			var o: Vector2 = p + dir * (-length * 0.5 + float(k) * length / float(steps))
			_obs(o, 0.4, height)


func _add_crates() -> void:
	for i in 46:
		var p: Vector2 = _free_spot(10.0, Config.LEVEL2_RADIUS - 3.0, 10.0)
		var s: float = _rng.randf_range(0.8, 1.5)
		var b := BoxMesh.new()
		b.size = Vector3(s, s, s)
		var m := _mesh(root, b, _crate_mat, Vector3(p.x, s * 0.5, p.y))
		m.rotation.y = _rng.randf() * TAU
		_obs(p, s * 0.62, s)
		if _rng.randf() < 0.3:
			var b2 := BoxMesh.new()
			b2.size = Vector3(s * 0.7, s * 0.7, s * 0.7)
			var m2 := _mesh(root, b2, _crate_mat, Vector3(p.x, s + s * 0.35, p.y))
			m2.rotation.y = _rng.randf() * TAU
	# a few barrels
	var barrel := _cyl(0.32, 0.32, 0.95, 12)
	for i in 18:
		var p: Vector2 = _free_spot(10.0, Config.LEVEL2_RADIUS - 3.0, 10.0)
		_mesh(root, barrel, _metal, Vector3(p.x, 0.475, p.y))
		_obs(p, 0.34, 0.95)


func _add_pipes() -> void:
	var r: float = Config.LEVEL2_RADIUS
	for i in 7:
		var off: float = -r * 0.8 + float(i) * r * 1.6 / 6.0
		var chord: float = 2.0 * sqrt(maxf(r * r - off * off, 1.0))
		var pipe := _cyl(0.22, 0.22, chord, 8)
		var m := _mesh(root, pipe, _metal, Vector3(off, 8.2 - float(i % 3) * 0.35, 0.0))
		m.rotation_degrees = Vector3(90.0, 0.0, 0.0)


func _add_lamps() -> void:
	var spots: Array[Vector3] = []
	for k in 4:
		var a: float = PI * 0.25 + PI * 0.5 * float(k)
		spots.append(Vector3(cos(a) * 22.0, 0.0, sin(a) * 22.0))
	for k in 5:
		var a: float = TAU * float(k) / 5.0 + 0.3
		spots.append(Vector3(cos(a) * 44.0, 0.0, sin(a) * 44.0))
	var shade := _cyl(0.1, 0.45, 0.35, 10)
	var cable := _cyl(0.02, 0.02, 3.0, 4)
	for i in spots.size():
		var s: Vector3 = spots[i]
		_mesh(root, cable, _metal, Vector3(s.x, 7.6, s.z))
		var bulb_mat := _glow(Color(1.0, 0.85, 0.55))
		_mesh(root, shade, _metal, Vector3(s.x, 6.0, s.z))
		var bulb := SphereMesh.new()
		bulb.radius = 0.14
		bulb.height = 0.28
		bulb.radial_segments = 8
		bulb.rings = 4
		_mesh(root, bulb, bulb_mat, Vector3(s.x, 5.8, s.z))
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.78, 0.5)
		light.omni_range = 24.0
		light.light_energy = 1.5
		light.shadow_enabled = false
		light.position = Vector3(s.x, 5.5, s.z)
		root.add_child(light)
		_lamps.append({"light": light, "mat": bulb_mat, "base": 1.5, "phase": _rng.randf() * 10.0, "dying": i % 4 == 1})


# ------------------------------------------------------------- exit / leave

func _add_exit() -> void:
	_exit_holder = Node3D.new()
	root.add_child(_exit_holder)
	var post := BoxMesh.new()
	post.size = Vector3(0.5, 3.8, 0.6)
	_mesh(_exit_holder, post, _concrete, Vector3(-1.75, 1.9, 0.0))
	_mesh(_exit_holder, post, _concrete, Vector3(1.75, 1.9, 0.0))
	var lintel := BoxMesh.new()
	lintel.size = Vector3(4.0, 0.5, 0.6)
	_mesh(_exit_holder, lintel, _concrete, Vector3(0.0, 3.85, 0.0))
	var panel := BoxMesh.new()
	panel.size = Vector3(3.0, 3.6, 0.1)
	_mesh(_exit_holder, panel, _glow(Color(0.55, 1.0, 0.65)), Vector3(0.0, 1.8, -0.35))
	var plate := BoxMesh.new()
	plate.size = Vector3(2.4, 0.7, 0.1)
	UiFont.far_hide(_mesh(_exit_holder, plate, _metal, Vector3(0.0, 4.5, 0.0)))
	var label := Label3D.new()
	label.text = "EXIT"
	label.pixel_size = 0.008
	label.font_size = 64
	label.outline_size = 6
	label.modulate = Color(0.55, 1.0, 0.65)
	label.outline_modulate = Color(0.0, 0.05, 0.0)
	label.position = Vector3(0.0, 4.5, 0.07)
	UiFont.setup(label, 2.1, 0.55)
	_exit_holder.add_child(label)
	_mesh(_exit_holder, _cyl(0.15, 0.15, 9.0, 8), _beam_mat(Color(0.3, 1.0, 0.45)), Vector3(0.0, 4.5, -0.2))
	_exit_light = OmniLight3D.new()
	_exit_light.light_color = Color(0.4, 1.0, 0.55)
	_exit_light.omni_range = 14.0
	_exit_light.light_energy = 1.8
	_exit_light.shadow_enabled = false
	_exit_light.position = Vector3(0.0, 2.2, 1.6)
	_exit_holder.add_child(_exit_light)


## Puts the exit door somewhere new, on a clear patch of the far side of the hall.
func randomize_exit() -> void:
	for idx in _exit_obs:
		obstacles.disable(idx)
	_exit_obs.clear()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var best := Vector2(0.0, Config.LEVEL2_RADIUS - 6.0)
	for attempt in 80:
		var a: float = rng.randf() * TAU
		var p := Vector2(cos(a), sin(a)) * (Config.LEVEL2_RADIUS - 5.0)
		best = p
		if obstacles.resolve(center2 + p, 4.5, 0.0).distance_to(center2 + p) < 0.01:
			break
	var inward: Vector2 = -best.normalized()
	_exit_holder.position = Vector3(best.x, 0.0, best.y)
	_exit_holder.rotation.y = atan2(inward.x, inward.y)
	exit_pos = center2 + best
	var side := Vector2(inward.y, -inward.x)
	_exit_obs.append(obstacles.add(exit_pos + side * 1.75, 0.4, 3.8))
	_exit_obs.append(obstacles.add(exit_pos - side * 1.75, 0.4, 3.8))


func _add_leave_button() -> void:
	var pos := Vector3(3.6, 0.0, 3.0)
	var holder := Node3D.new()
	holder.position = pos
	root.add_child(holder)
	_mesh(holder, _cyl(0.32, 0.38, 1.0, 14), _metal, Vector3(0.0, 0.5, 0.0))
	_mesh(holder, _cyl(0.14, 0.14, 0.07, 16), _glow(Color(1.0, 0.6, 0.1)), Vector3(0.0, 1.04, 0.0))
	var post := BoxMesh.new()
	post.size = Vector3(0.08, 1.8, 0.08)
	_mesh(holder, post, _metal, Vector3(0.0, 0.9, -0.55))
	var plate := BoxMesh.new()
	plate.size = Vector3(1.1, 0.4, 0.06)
	_mesh(holder, plate, _metal, Vector3(0.0, 1.65, -0.55))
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
	leave_button_pos = Config.LEVEL2_CENTER + pos + Vector3(0.0, 1.07, 0.0)
	_obs(Vector2(pos.x, pos.z), 0.4, 1.0)


func _add_audio() -> void:
	_drone = AudioStreamPlayer3D.new()
	_drone.stream = AudioGen.drone()
	_drone.unit_size = 60.0
	_drone.max_distance = 300.0
	_drone.volume_db = -4.0
	_drone.position = Vector3(0.0, 4.0, 0.0)
	root.add_child(_drone)
	_drip = AudioStreamPlayer3D.new()
	_drip.stream = AudioGen.drip()
	_drip.unit_size = 10.0
	_drip.position = Vector3(7.0, 2.0, -5.0)
	root.add_child(_drip)
