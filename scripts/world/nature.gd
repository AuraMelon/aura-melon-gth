extends RefCounted
## Trees, bushes and pines: trunks/branches into the shared batch (climbable capsule colliders),
## leaf clusters as displaced icospheres with an alpha-cut leaf texture.

static var _ico_v: PackedVector3Array
static var _ico_n: PackedVector3Array
static var _ico_uv: PackedVector2Array


static func _ico() -> void:
	if not _ico_v.is_empty():
		return
	var t: float = (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in v.size():
		v[i] = v[i].normalized()
	var f: Array = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	# one subdivision
	var tris: Array = []
	for tr: Array in f:
		var a: Vector3 = v[tr[0]]
		var b: Vector3 = v[tr[1]]
		var c: Vector3 = v[tr[2]]
		var ab: Vector3 = (a + b).normalized()
		var bc: Vector3 = (b + c).normalized()
		var ca: Vector3 = (c + a).normalized()
		tris += [[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]]
	for tr: Array in tris:
		for p: Vector3 in [tr[0], tr[2], tr[1]]:     # clockwise for Godot
			_ico_v.append(p)
			_ico_n.append(p)
			_ico_uv.append(Vector2(atan2(p.z, p.x) / PI * 1.5, p.y * 1.5))


## A leaf cluster: an icosphere squashed and wobbled, normals pointing out from `normal_center`
## so a whole crown lights softly like one big shape.
static func blob(geo, mat: String, c: Vector3, r: Vector3, rng: RandomNumberGenerator, normal_center: Vector3) -> void:
	_ico()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var wob: Array[float] = []
	for i in 12:
		wob.append(rng.randf_range(0.82, 1.15))
	var ph: float = rng.randf() * TAU
	for i in _ico_v.size():
		var p: Vector3 = _ico_v[i]
		var k: float = 1.0 + 0.13 * sin(p.x * 5.0 + ph) * cos(p.z * 4.0 + ph) + 0.08 * sin(p.y * 7.0 + ph * 2.0)
		var w: Vector3 = Vector3(p.x * r.x, p.y * r.y, p.z * r.z) * k + c
		verts.append(w)
		norms.append(((w - normal_center).normalized() * 0.7 + p * 0.3).normalized())
		uvs.append(_ico_uv[i] * (r.x + r.y) * 0.6)
	geo.add_arrays(mat, verts, norms, uvs, Transform3D.IDENTITY)


## A broad deciduous tree. Returns the world positions of the branch tips (for a tire swing).
static func tree(geo, p: Vector3, size: float, rng: RandomNumberGenerator, leaf_mat: String = "leaves", collide: bool = true) -> Array:
	var h: float = rng.randf_range(3.2, 4.4) * size
	var r: float = 0.24 * size + 0.08
	var top: Vector3 = p + Vector3(rng.randf_range(-0.3, 0.3), h, rng.randf_range(-0.3, 0.3))
	geo.cyl("bark", p + Vector3.DOWN * 0.2, top, r * 1.25, r * 0.7, 9, false, false)
	if collide:
		geo.col_capsule(p, top, r)
	var tips: Array = []
	var crown_c: Vector3 = top + Vector3(0, 2.0 * size, 0)
	var nb: int = rng.randi_range(4, 6)
	var a0: float = rng.randf() * TAU
	for i in nb:
		var a: float = a0 + TAU * float(i) / float(nb) + rng.randf_range(-0.3, 0.3)
		var start: Vector3 = p.lerp(top, rng.randf_range(0.65, 1.0))
		var up: float = rng.randf_range(0.5, 1.1)
		var dir := Vector3(cos(a), up, sin(a)).normalized()
		var ln: float = rng.randf_range(2.0, 3.4) * size
		var end: Vector3 = start + dir * ln
		geo.cyl("bark", start, end, r * 0.55, r * 0.18, 6, false, false)
		if collide:
			geo.col_capsule(start, end, maxf(r * 0.3, 0.08))
		tips.append(end)
		blob(geo, leaf_mat, end + Vector3(0, 0.5 * size, 0), Vector3(1.9, 1.5, 1.9) * size * rng.randf_range(0.85, 1.15), rng, crown_c)
	blob(geo, leaf_mat, top + Vector3(0, 2.1 * size, 0), Vector3(2.4, 1.9, 2.4) * size, rng, crown_c - Vector3(0, 0.6, 0))
	blob(geo, leaf_mat, top + Vector3(0, 3.4 * size, 0), Vector3(1.6, 1.3, 1.6) * size, rng, crown_c - Vector3(0, 0.6, 0))
	return tips


static func bush(geo, p: Vector3, s: float, rng: RandomNumberGenerator) -> void:
	blob(geo, "bush", p + Vector3(0, s * 0.55, 0), Vector3(s, s * 0.75, s) * rng.randf_range(0.85, 1.15), rng, p)
	geo.col_box(p + Vector3(0, s * 0.35, 0), Vector3(s * 1.3, s * 0.7, s * 1.3))


static func pine(geo, p: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var h: float = 7.0 * size
	geo.cyl("bark", p, p + Vector3(0, h, 0), 0.25 * size, 0.08, 7, false, false)
	geo.col_capsule(p, p + Vector3(0, h * 0.8, 0), 0.25 * size)
	for i in 5:
		var f: float = float(i) / 5.0
		var y: float = h * (0.25 + 0.72 * f)
		var rr: float = 1.9 * size * (1.0 - f * 0.8)
		blob(geo, "pine", p + Vector3(0, y, 0), Vector3(rr, rr * 0.55, rr), rng, p + Vector3(0, y - 1.0, 0))
