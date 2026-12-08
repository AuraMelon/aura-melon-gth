extends Node3D
## Moving backyard props: the tire swing and the playground swings sway, the sprinkler sweeps
## its spray back and forth. Their colliders move with them (AnimatableBody3D).

var _items: Array = []     # {node, kind, phase, amp, speed}


func setup(list: Array, mats: Dictionary) -> void:
	for it: Dictionary in list:
		match it["kind"]:
			"tire": _tire(it["pos"], mats)
			"swing": _swing(it["pos"], mats)
			"sprinkler": _sprinkler(it["pos"], mats)


func _pivot(pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.position = pos
	add_child(p)
	return p


func _rope(parent: Node3D, from: Vector3, to: Vector3, r: float, mat: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = from.distance_to(to)
	c.radial_segments = 6
	c.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = mat
	mi.position = (from + to) * 0.5
	parent.add_child(mi)


func _tire(pos: Vector3, mats: Dictionary) -> void:
	var piv := _pivot(pos)
	var rope_mat := StandardMaterial3D.new()
	rope_mat.albedo_color = Color(0.72, 0.62, 0.45)
	rope_mat.roughness = 1.0
	var len: float = maxf(pos.y - 0.75, 1.5)
	_rope(piv, Vector3.ZERO, Vector3(0, -len, 0), 0.018, rope_mat)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.2
	tor.outer_radius = 0.4
	tor.rings = 20
	tor.ring_segments = 10
	var body := AnimatableBody3D.new()
	body.position = Vector3(0, -len - 0.35, 0)
	body.sync_to_physics = false
	piv.add_child(body)
	var mi := MeshInstance3D.new()
	mi.mesh = tor
	mi.material_override = mats["rubber"]
	mi.rotation_degrees = Vector3(90, 0, 0)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = 0.4
	cy.height = 0.2
	cs.shape = cy
	cs.rotation_degrees = Vector3(90, 0, 0)
	body.add_child(cs)
	_items.append({"node": piv, "phase": randf() * TAU, "amp": 0.12, "speed": 0.9, "axis": Vector3.RIGHT})


func _swing(pos: Vector3, mats: Dictionary) -> void:
	var piv := _pivot(pos)
	var chain: Material = mats["metal_grey"]
	_rope(piv, Vector3(-0.22, 0, 0), Vector3(-0.22, -1.9, 0), 0.01, chain)
	_rope(piv, Vector3(0.22, 0, 0), Vector3(0.22, -1.9, 0), 0.01, chain)
	var body := AnimatableBody3D.new()
	body.position = Vector3(0, -1.92, 0)
	body.sync_to_physics = false
	piv.add_child(body)
	var seat := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.04, 0.22)
	seat.mesh = bm
	seat.material_override = mats["rubber"]
	body.add_child(seat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.55, 0.06, 0.22)
	cs.shape = bs
	body.add_child(cs)
	_items.append({"node": piv, "phase": randf() * TAU, "amp": 0.18, "speed": 1.6, "axis": Vector3.RIGHT})


func _sprinkler(pos: Vector3, mats: Dictionary) -> void:
	var base := _pivot(pos)
	var bm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.12
	cm.height = 0.12
	bm.mesh = cm
	bm.material_override = mats["plastic_green"]
	bm.position = Vector3(0, 0.06, 0)
	base.add_child(bm)
	var arm := Node3D.new()
	arm.position = Vector3(0, 0.14, 0)
	base.add_child(arm)
	var bar := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.5, 0.03, 0.03)
	bar.mesh = bb
	bar.material_override = mats["plastic_yellow"]
	arm.add_child(bar)
	var p := CPUParticles3D.new()
	p.amount = 420
	p.lifetime = 1.25
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.24, 0.01, 0.01)
	p.direction = Vector3(0, 1, 0)
	p.spread = 4.0
	p.initial_velocity_min = 4.6
	p.initial_velocity_max = 5.4
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.05)
	var wm := StandardMaterial3D.new()
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.albedo_color = Color(0.92, 0.96, 1.0, 0.45)
	wm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = wm
	p.mesh = q
	arm.add_child(p)
	_items.append({"node": arm, "phase": 0.0, "amp": 1.05, "speed": 0.55, "axis": Vector3.FORWARD, "sprinkler": true})


func _process(delta: float) -> void:
	var t: float = Time.get_ticks_msec() * 0.001
	for it: Dictionary in _items:
		var n: Node3D = it["node"]
		var a: float = sin(t * float(it["speed"]) + float(it["phase"])) * float(it["amp"])
		n.transform.basis = Basis(it["axis"], a)
