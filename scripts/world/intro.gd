extends RefCounted
## The arrival: a small snowy island under a deep blue dusk with a glowing golden hole in the
## middle. Drop into the hole and you wake up in the sunny backyard.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Nature = preload("res://scripts/world/nature.gd")

var root: Node3D
var center: Vector3
var hole_r: float = 1.9
var spawn: Vector3
var spawn_yaw: float = 0.0
var keypad_pos: Vector3           # the owner keypad on its post, beside where you land
var keypad_yaw: float = 0.0


func build(parent: Node3D, c: Vector3) -> void:
	center = c
	root = Node3D.new()
	root.name = "Intro"
	parent.add_child(root)
	var geo = Geo.new(root)
	Mats.build(geo)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# snow ring with a jagged hole (also the collider: a trimesh, so the hole is really open)
	var seg: int = 40
	var outer: float = 17.0
	var inner: Array[float] = []
	for i in seg:
		inner.append(hole_r * (1.0 + 0.28 * sin(float(i) * 2.7) + 0.18 * rng.randf_range(-1.0, 1.0)))
	var faces := PackedVector3Array()
	var rings: Array = [0.0, 0.18, 0.45, 1.0]
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		for r in range(rings.size() - 1):
			var t0: float = rings[r]
			var t1: float = rings[r + 1]
			var ri0: float = lerpf(inner[i], outer, t0)
			var ri1: float = lerpf(inner[(i + 1) % seg], outer, t0)
			var ro0: float = lerpf(inner[i], outer, t1)
			var ro1: float = lerpf(inner[(i + 1) % seg], outer, t1)
			var h0: float = 0.0
			var h1: float = 0.0
			var p00 := c + Vector3(cos(a0) * ri0, h0, sin(a0) * ri0)
			var p10 := c + Vector3(cos(a1) * ri1, h0, sin(a1) * ri1)
			var p01 := c + Vector3(cos(a0) * ro0, h1, sin(a0) * ro0)
			var p11 := c + Vector3(cos(a1) * ro1, h1, sin(a1) * ro1)
			geo.quad("snow", p00, p10, p11, p01)
			faces.append_array([p00, p11, p10, p00, p01, p11])
	# island underside and the shaft walls below the hole
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var o0 := c + Vector3(cos(a0) * outer, 0, sin(a0) * outer)
		var o1 := c + Vector3(cos(a1) * outer, 0, sin(a1) * outer)
		var b0 := c + Vector3(cos(a0) * outer * 0.45, -9.0, sin(a0) * outer * 0.45)
		var b1 := c + Vector3(cos(a1) * outer * 0.45, -9.0, sin(a1) * outer * 0.45)
		geo.quad("rock", o0, o1, b1, b0)
	# Solid ground: one thick convex wedge per segment (a volume, so nothing can slip under it).
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var pts := PackedVector3Array()
		for a_r: Array in [[a0, inner[i]], [a1, inner[(i + 1) % seg]], [a0, outer + 0.5], [a1, outer + 0.5]]:
			var dirv := Vector3(cos(a_r[0]), 0, sin(a_r[0]))
			pts.append(c + dirv * a_r[1])
			pts.append(c + dirv * a_r[1] + Vector3(0, -1.5, 0))
		geo.col_convex(pts)
	# snowy pines and rocks
	for i in 16:
		var a: float = TAU * float(i) / 16.0 + rng.randf_range(-0.15, 0.15)
		var r: float = rng.randf_range(10.0, 15.0)
		if Vector2(cos(a) * r, sin(a) * r).distance_to(Vector2(0, 9.0)) < 3.0:
			continue
		Nature.pine(geo, c + Vector3(cos(a) * r, 0, sin(a) * r), rng.randf_range(0.8, 1.3), rng)
	for i in 10:
		var a: float = rng.randf() * TAU
		var r: float = rng.randf_range(5.0, 14.0)
		var s: float = rng.randf_range(0.4, 1.0)
		var p: Vector3 = c + Vector3(cos(a) * r, 0, sin(a) * r)
		if p.distance_to(c + Vector3(0, 0, 9.0)) < 3.5 or p.distance_to(c + Vector3(2.6, 0, 7.4)) < 2.0:
			continue
		Nature.blob(geo, "snow", p + Vector3(0, s * 0.3, 0), Vector3(s * 1.3, s * 0.7, s), rng, p)
		geo.col_box(p + Vector3(0, s * 0.3, 0), Vector3(s * 1.8, s * 1.0, s * 1.5))
	geo.commit(root)
	_glow()
	spawn = c + Vector3(0, 0, 9.0)
	spawn_yaw = 0.0
	keypad_pos = c + Vector3(2.6, 0, 7.4)
	var to_spawn: Vector3 = spawn - keypad_pos
	keypad_yaw = atan2(to_spawn.x, to_spawn.z)


func _glow() -> void:
	var gold := StandardMaterial3D.new()
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.albedo_color = Color(1.0, 0.82, 0.3)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.78, 0.25)
	gold.emission_energy_multiplier = 1.6
	gold.cull_mode = BaseMaterial3D.CULL_DISABLED
	# bright floor of light inside the hole
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = hole_r * 1.6
	cm.bottom_radius = hole_r * 1.6
	cm.height = 0.05
	disc.mesh = cm
	disc.material_override = gold
	disc.position = center + Vector3(0, -2.5, 0)
	root.add_child(disc)
	var shaft := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = hole_r * 1.45
	sm.bottom_radius = hole_r * 1.6
	sm.height = 2.5
	sm.cap_top = false
	sm.cap_bottom = false
	shaft.mesh = sm
	var sh_mat := gold.duplicate() as StandardMaterial3D
	sh_mat.albedo_color = Color(1.0, 0.7, 0.2)
	shaft.material_override = sh_mat
	shaft.position = center + Vector3(0, -1.25, 0)
	root.add_child(shaft)
	# light beams rising out of the hole
	var beam := StandardMaterial3D.new()
	beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam.albedo_texture = load("res://textures/glow.png")
	beam.albedo_color = Color(1.0, 0.8, 0.35, 0.35)
	beam.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 4:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(hole_r * 3.0, 7.0)
		q.mesh = qm
		q.material_override = beam
		q.position = center + Vector3(0, 2.0, 0)
		q.rotation.y = PI * float(i) / 4.0
		root.add_child(q)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 4.0
	light.omni_range = 14.0
	light.position = center + Vector3(0, 0.8, 0)
	root.add_child(light)
	# sparks drifting up
	var p := CPUParticles3D.new()
	p.amount = 90
	p.lifetime = 3.5
	p.position = center + Vector3(0, -0.5, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = hole_r
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8
	p.gravity = Vector3.ZERO
	var q2 := QuadMesh.new()
	q2.size = Vector2(0.06, 0.06)
	var sp := StandardMaterial3D.new()
	sp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sp.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sp.albedo_color = Color(1.0, 0.85, 0.4)
	q2.material = sp
	p.mesh = q2
	root.add_child(p)
