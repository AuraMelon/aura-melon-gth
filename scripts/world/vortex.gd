extends RefCounted
## The way down to Dreamcore: a round hole in the ground with a blue void swirling inside it.
## Step into it and you fall through a spinning blue tube, then slide along an old concrete shaft
## full of floating motes and green-white light, and come out somewhere else.
##
## `make_hole` puts a hole anywhere; `build_tunnel` builds the ride itself, far away from
## everything (only ever seen while you ride it).

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")

const COLUMN := 22.0          # how far you fall through the vortex
const SHAFT_LEN := 58.0
const SHAFT_DROP := 9.0
const SHAFT_W := 2.6
const SHAFT_H := 2.6

var top: Vector3              # where your head starts the fall
var column_bottom: Vector3
var shaft_start: Vector3
var shaft_end: Vector3
var root: Node3D


## A swirling hole at ground point `pos` with radius `r`, ringed by a worn concrete lip.
static func make_hole(parent: Node3D, geo, pos: Vector3, r: float, rim_mat: String = "concrete_plain") -> void:
	geo.lathe(rim_mat, pos, [Vector2(r, 0.0), Vector2(r, 0.14), Vector2(r + 0.1, 0.2), Vector2(r + 0.34, 0.16), Vector2(r + 0.5, 0.0), Vector2(r + 0.56, -0.05)], 28)
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(r * 2.0, r * 2.0)
	q.mesh = qm
	q.material_override = geo.mats["vortex"]
	q.position = pos + Vector3(0, 0.035, 0)
	q.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(q)
	var l := OmniLight3D.new()
	l.light_color = Color(0.2, 0.35, 1.0)
	l.light_energy = 1.6
	l.omni_range = 6.5
	l.position = pos + Vector3(0, 0.7, 0)
	parent.add_child(l)
	var p := CPUParticles3D.new()
	p.amount = 36
	p.lifetime = 2.2
	p.position = pos + Vector3(0, -0.05, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = r * 0.9
	p.emission_ring_inner_radius = r * 0.3
	p.emission_ring_height = 0.02
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.45
	p.gravity = Vector3.ZERO
	p.orbit_velocity_min = 0.3
	p.orbit_velocity_max = 0.6
	var pm := QuadMesh.new()
	pm.size = Vector2(0.025, 0.025)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_color = Color(0.45, 0.65, 1.0)
	pm.material = sm
	p.mesh = pm
	parent.add_child(p)


func build_tunnel(parent: Node3D, c: Vector3) -> void:
	root = Node3D.new()
	root.name = "VortexTunnel"
	parent.add_child(root)
	var geo = Geo.new(root)
	Mats.build(geo)
	# 1. the vortex tube: you drop straight down it, the spiral streaming past
	var ra: float = 2.1
	var rb: float = 1.5
	geo.tile["vortex_wall"] = TAU * (ra + rb) * 0.5     # UV.x runs 0..1 once around
	geo.cyl("vortex_wall", c + Vector3(0, 2.0, 0), c + Vector3(0, -COLUMN, 0), ra, rb, 28, false, false)
	var floor_q := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(rb * 2.2, rb * 2.2)
	floor_q.mesh = fq
	floor_q.material_override = geo.mats["vortex"]
	floor_q.position = c + Vector3(0, -COLUMN - 0.2, 0)
	floor_q.rotation = Vector3(-PI * 0.5, 0, 0)
	root.add_child(floor_q)
	top = c + Vector3(0, -0.5, 0)
	column_bottom = c + Vector3(0, -COLUMN + 1.2, 0)
	# 2. the shaft: a square concrete tunnel sloping gently down, lit by green-white strips
	var s0: Vector3 = c + Vector3(0, -COLUMN - 20.0, 0)
	var hw: float = SHAFT_W * 0.5
	var seg: int = 15
	for i in seg:
		var t0: float = float(i) / float(seg)
		var t1: float = float(i + 1) / float(seg)
		var z0: float = SHAFT_LEN * t0
		var z1: float = SHAFT_LEN * t1
		var y0: float = -SHAFT_DROP * t0
		var y1: float = -SHAFT_DROP * t1
		var A := func(x: float, y: float, z: float) -> Vector3: return s0 + Vector3(x, y, z)
		# floor (up), ceiling (down), walls (inward); each quad drawn both ways round
		_dq(geo, "shaft_floor", A.call(-hw, y0, z0), A.call(-hw, y1, z1), A.call(hw, y1, z1), A.call(hw, y0, z0))
		_dq(geo, "shaft", A.call(-hw, y0 + SHAFT_H, z0), A.call(hw, y0 + SHAFT_H, z0), A.call(hw, y1 + SHAFT_H, z1), A.call(-hw, y1 + SHAFT_H, z1))
		_dq(geo, "shaft", A.call(-hw, y0, z0), A.call(-hw, y0 + SHAFT_H, z0), A.call(-hw, y1 + SHAFT_H, z1), A.call(-hw, y1, z1))
		_dq(geo, "shaft", A.call(hw, y0, z0), A.call(hw, y1, z1), A.call(hw, y1 + SHAFT_H, z1), A.call(hw, y0 + SHAFT_H, z0))
		# a recessed light strip every other segment, and a concrete rib at every joint
		var zm: float = (z0 + z1) * 0.5
		var ym: float = (y0 + y1) * 0.5
		if i % 2 == 0:
			geo.box("strip_light", s0 + Vector3(0, ym + SHAFT_H - 0.04, zm), Vector3(SHAFT_W * 0.75, 0.05, 0.16), 0.0, false, true)
			var l := OmniLight3D.new()
			l.light_color = Color(0.55, 1.0, 0.85)
			l.light_energy = 1.1
			l.omni_range = 7.0
			l.position = s0 + Vector3(0, ym + SHAFT_H - 0.4, zm)
			root.add_child(l)
		geo.box("shaft", s0 + Vector3(0, y0 + SHAFT_H - 0.08, z0), Vector3(SHAFT_W, 0.16, 0.25), 0.0, false, true)
		for sx in [-1.0, 1.0]:
			geo.box("shaft", s0 + Vector3(sx * (hw - 0.06), y0 + SHAFT_H * 0.5, z0), Vector3(0.12, SHAFT_H, 0.25), 0.0, false, true)
	# the bright way out at the end
	var e: Vector3 = s0 + Vector3(0, -SHAFT_DROP, SHAFT_LEN)
	_dq(geo, "strip_light", e + Vector3(-hw, 0, 0), e + Vector3(hw, 0, 0), e + Vector3(hw, SHAFT_H, 0), e + Vector3(-hw, SHAFT_H, 0))
	var le := OmniLight3D.new()
	le.light_color = Color(0.8, 1.0, 0.95)
	le.light_energy = 2.5
	le.omni_range = 12.0
	le.position = e + Vector3(0, 1.3, -2.0)
	root.add_child(le)
	geo.commit(root, false)
	shaft_start = s0 + Vector3(0, 1.35, 1.0)
	shaft_end = s0 + Vector3(0, -SHAFT_DROP + 1.35, SHAFT_LEN - 3.0)
	# floating white motes drifting in the shaft
	var m := CPUParticles3D.new()
	m.amount = 160
	m.lifetime = 8.0
	m.preprocess = 8.0
	m.position = s0 + Vector3(0, -SHAFT_DROP * 0.5 + SHAFT_H * 0.5, SHAFT_LEN * 0.5)
	m.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(hw * 0.9, SHAFT_DROP * 0.5 + 1.0, SHAFT_LEN * 0.5)
	m.direction = Vector3(0, 1, 0)
	m.spread = 180.0
	m.initial_velocity_min = 0.03
	m.initial_velocity_max = 0.12
	m.gravity = Vector3.ZERO
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, 0.05)
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_color = Color(0.92, 1.0, 0.95)
	bm.material = mm
	m.mesh = bm
	root.add_child(m)


static func _dq(geo, mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	geo.quad(mat, a, b, c, d)
	geo.quad(mat, d, c, b, a)
