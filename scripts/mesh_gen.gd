extends RefCounted
## Procedural meshes: pine trees, dead trees, rocks, grass clumps, logs.
## Trees are ArrayMeshes with two surfaces (bark + needles) so one MultiMesh draws a whole forest.


# ----------------------------------------------------------------- helpers

static func _ring_point(radius: float, ang: float, y: float) -> Vector3:
	return Vector3(cos(ang) * radius, y, sin(ang) * radius)


## Tapered tube along +Y from y0 to y1, with optional extra flare at the bottom (roots).
static func _tube(st: SurfaceTool, base: Vector3, dir: Vector3, length: float, r0: float, r1: float,
		segs: int, flare: float = 0.0, uv_len: float = 1.0) -> void:
	var up: Vector3 = dir.normalized()
	var side: Vector3 = up.cross(Vector3.RIGHT)
	if side.length() < 0.01:
		side = up.cross(Vector3.FORWARD)
	side = side.normalized()
	var fwd: Vector3 = side.cross(up).normalized()
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var bot_r0: float = r0 + flare * (0.6 + 0.4 * sin(a0 * 3.0))
		var bot_r1: float = r0 + flare * (0.6 + 0.4 * sin(a1 * 3.0))
		var p00: Vector3 = base + (side * cos(a0) + fwd * sin(a0)) * bot_r0
		var p01: Vector3 = base + (side * cos(a1) + fwd * sin(a1)) * bot_r1
		var p10: Vector3 = base + up * length + (side * cos(a0) + fwd * sin(a0)) * r1
		var p11: Vector3 = base + up * length + (side * cos(a1) + fwd * sin(a1)) * r1
		var u0: float = float(i) / float(segs) * 2.0
		var u1: float = float(i + 1) / float(segs) * 2.0
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(p01)
		st.set_uv(Vector2(u1, uv_len)); st.add_vertex(p11)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(u1, uv_len)); st.add_vertex(p11)
		st.set_uv(Vector2(u0, uv_len)); st.add_vertex(p10)


## One drooping, ruffled cone of needles.
static func _needle_tier(st: SurfaceTool, y0: float, height: float, radius: float, segs: int,
		rng: RandomNumberGenerator, col_root: Color, col_tip: Color) -> void:
	var tip := Vector3(0.0, y0 + height, 0.0)
	var centre := Vector3(0.0, y0 + 0.15, 0.0)
	var radii: Array[float] = []
	var drops: Array[float] = []
	for i in segs:
		radii.append(radius * rng.randf_range(0.8, 1.15))
		drops.append(rng.randf_range(-0.15, 0.25))
	for i in segs:
		var j: int = (i + 1) % segs
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(j) / float(segs)
		var p0: Vector3 = _ring_point(radii[i], a0, y0 - drops[i])
		var p1: Vector3 = _ring_point(radii[j], a1, y0 - drops[j])
		# Top surface
		st.set_color(col_root); st.set_uv(Vector2(float(i), 0.0)); st.add_vertex(p0)
		st.set_color(col_root); st.set_uv(Vector2(float(i + 1), 0.0)); st.add_vertex(p1)
		st.set_color(col_tip); st.set_uv(Vector2(float(i) + 0.5, 1.0)); st.add_vertex(tip)
		# Underside (dark) so the tier is closed when seen from below
		var dark: Color = col_root * 0.85
		dark.a = 1.0
		st.set_color(dark); st.set_uv(Vector2(float(i), 0.0)); st.add_vertex(p1)
		st.set_color(dark); st.set_uv(Vector2(float(i + 1), 0.0)); st.add_vertex(p0)
		st.set_color(dark); st.set_uv(Vector2(float(i) + 0.5, 1.0)); st.add_vertex(centre)


static func _finish(st: SurfaceTool) -> Array:
	st.generate_normals()
	return st.commit_to_arrays()


# ------------------------------------------------------------------- trees

static func pine(seed_value: int, bark_mat: Material, needle_mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	bark.set_color(Color(1, 1, 1))
	_tube(bark, Vector3.ZERO, Vector3.UP, 9.5, 0.3, 0.07, 8, 0.22, 4.0)
	var needles := SurfaceTool.new()
	needles.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers: int = 6
	for i in tiers:
		var t: float = float(i) / float(tiers - 1)
		var y0: float = 1.8 + t * 5.6
		var h: float = lerpf(3.6, 2.2, t)
		var r: float = lerpf(2.5, 0.8, t) * rng.randf_range(0.9, 1.1)
		_needle_tier(needles, y0, h, r, 9, rng, Color(0.05, 0.13, 0.06), Color(0.13, 0.3, 0.12))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _finish(bark))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _finish(needles))
	mesh.surface_set_material(0, bark_mat)
	mesh.surface_set_material(1, needle_mat)
	return mesh


static func dead_tree(seed_value: int, bark_mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	bark.set_color(Color(0.75, 0.72, 0.7))
	_tube(bark, Vector3.ZERO, Vector3(rng.randf_range(-0.04, 0.04), 1.0, rng.randf_range(-0.04, 0.04)),
			8.0, 0.28, 0.06, 7, 0.2, 3.0)
	var branches: int = 6
	for i in branches:
		var y: float = 2.6 + float(i) * 0.95
		var ang: float = rng.randf() * TAU
		var dir := Vector3(cos(ang), rng.randf_range(0.5, 1.1), sin(ang)).normalized()
		var base := Vector3(0.0, y, 0.0)
		var len: float = rng.randf_range(1.4, 2.6) * (1.0 - float(i) * 0.08)
		_tube(bark, base, dir, len, 0.09, 0.02, 5, 0.0, 1.0)
		# a twig
		var tw_dir: Vector3 = (dir + Vector3(rng.randf_range(-0.7, 0.7), 0.3, rng.randf_range(-0.7, 0.7))).normalized()
		_tube(bark, base + dir * len * 0.6, tw_dir, len * 0.5, 0.04, 0.01, 4, 0.0, 1.0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _finish(bark))
	mesh.surface_set_material(0, bark_mat)
	return mesh


# ------------------------------------------------------------------- rocks

static func rock(seed_value: int, detail: int = 10) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = detail
	sphere.rings = maxi(detail / 2, 4)
	var arrays: Array = sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n1 := FastNoiseLite.new()
	n1.seed = seed_value
	n1.frequency = 0.9
	var n2 := FastNoiseLite.new()
	n2.seed = seed_value + 7
	n2.frequency = 2.6
	for i in verts.size():
		var v: Vector3 = verts[i]
		var d: float = 1.0 + n1.get_noise_3dv(v * 1.7) * 0.45 + n2.get_noise_3dv(v * 2.3) * 0.12
		v *= d
		if v.y < -0.35:
			v.y = -0.35 + (v.y + 0.35) * 0.2
		verts[i] = v
	arrays[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	return mesh


# ------------------------------------------------------------------- grass

static func grass_clump(seed_value: int, blades: int = 6) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in blades:
		var ang: float = rng.randf() * TAU
		var off := Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12))
		var h: float = rng.randf_range(0.35, 0.7)
		var w: float = rng.randf_range(0.035, 0.06)
		var lean := Vector3(cos(ang), 0.0, sin(ang)) * rng.randf_range(0.04, 0.2)
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * w
		var root_col := Color(0.05, 0.1, 0.03)
		var tip_col := Color(0.28, 0.42, 0.14)
		st.set_color(root_col); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(off - side)
		st.set_color(root_col); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(off + side)
		st.set_color(tip_col); st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(off + Vector3(0.0, h, 0.0) + lean)
	st.generate_normals()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	return mesh


# -------------------------------------------------------------------- logs

## A horizontal log along local X.
static func log_mesh(length: float, radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(1, 1, 1))
	_tube(st, Vector3(-length * 0.5, 0.0, 0.0), Vector3.RIGHT, length, radius, radius * 0.92, 9, 0.0, length * 0.6)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _finish(st))
	return mesh
