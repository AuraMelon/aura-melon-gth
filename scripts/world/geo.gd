extends RefCounted
## Static-geometry batcher. Everything added here is merged into ONE mesh per material (few draw
## calls on Quest), with UVs in world metres divided by the material's tile size, and optional
## box / convex colliders on one StaticBody3D.

var mats: Dictionary = {}          # name -> Material
var tile: Dictionary = {}          # name -> metres per texture repeat
var _st: Dictionary = {}           # "mat|cx|cz" -> SurfaceTool
var body: StaticBody3D
var chunk: float = 55.0            # meshes are split into chunks this big so off-screen ones are culled
var _cell: Vector2i = Vector2i.ZERO
var _keep_cell: bool = false
var far_hide: float = 0.0          # if > 0, chunks fade out beyond this distance
var _ao_base: float = NAN          # bottom of the current shape (for the contact-shadow gradient)


## Fake ambient occlusion baked into vertex colours: the lowest 0.9 m of every vertical face
## darkens toward its bottom, undersides are dark, tops are full brightness. Gives every wall,
## post and piece of furniture a soft contact shadow where it meets the ground.
func _ao(p: Vector3, n: Vector3, base: float) -> Color:
	var v: float = 1.0
	if n.y < -0.6:
		v = 0.62
	elif n.y < 0.6:
		v = 0.66 + 0.34 * clampf((p.y - base) / 0.9, 0.0, 1.0)
	return Color(v, v, v)


func _init(collision_parent: Node3D) -> void:
	body = StaticBody3D.new()
	body.name = "Collision"
	collision_parent.add_child(body)


func _at(p: Vector3) -> void:
	_cell = Vector2i(floori(p.x / chunk), floori(p.z / chunk))


func _tool(mat: String) -> SurfaceTool:
	var key: String = "%s|%d|%d" % [mat, _cell.x, _cell.y]
	if not _st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[key] = st
	return _st[key]


func _t(mat: String) -> float:
	return float(tile.get(mat, 1.0))


## A quad a-b-c-d (counter-clockwise seen from the front). UV from the quad's own axes in metres.
func quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv_origin: Vector2 = Vector2.ZERO) -> void:
	if not _keep_cell:
		_at((a + c) * 0.5)
	var st: SurfaceTool = _tool(mat)
	var n: Vector3 = (b - a).cross(d - a).normalized()
	var ux: Vector3 = (b - a).normalized()
	var uy: Vector3 = n.cross(ux)
	var k: float = 1.0 / _t(mat)
	var pts := [a, b, c, d]
	var uvs: Array = []
	for p: Vector3 in pts:
		uvs.append(Vector2((p - a).dot(ux), -(p - a).dot(uy)) * k + uv_origin)
	var base: float = _ao_base if not is_nan(_ao_base) else minf(minf(a.y, b.y), minf(c.y, d.y))
	for idx in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
		st.set_color(_ao(pts[idx], n, base))
		st.set_uv(uvs[idx])
		st.add_vertex(pts[idx])


func tri(mat: String, a: Vector3, b: Vector3, c: Vector3) -> void:
	if not _keep_cell:
		_at(a)
	var st: SurfaceTool = _tool(mat)
	var n: Vector3 = (b - a).cross(c - a).normalized()
	var ux: Vector3 = (b - a).normalized()
	var uy: Vector3 = n.cross(ux)
	var k: float = 1.0 / _t(mat)
	var base: float = _ao_base if not is_nan(_ao_base) else minf(a.y, minf(b.y, c.y))
	for p: Vector3 in [a, c, b]:
		st.set_normal(n)
		st.set_color(_ao(p, n, base))
		st.set_uv(Vector2((p - a).dot(ux), -(p - a).dot(uy)) * k)
		st.add_vertex(p)


## Oriented box: centre, full size, rotation about Y (radians). `faces` can skip the bottom.
func box(mat: String, c: Vector3, size: Vector3, yaw: float = 0.0, collide: bool = true, bottom: bool = false) -> void:
	var b := Basis(Vector3.UP, yaw)
	var h: Vector3 = size * 0.5
	_at(c)
	_keep_cell = true
	_ao_base = c.y - h.y
	var p := func(x: float, y: float, z: float) -> Vector3: return c + b * Vector3(x * h.x, y * h.y, z * h.z)
	quad(mat, p.call(-1, -1, 1), p.call(1, -1, 1), p.call(1, 1, 1), p.call(-1, 1, 1))       # +z
	quad(mat, p.call(1, -1, -1), p.call(-1, -1, -1), p.call(-1, 1, -1), p.call(1, 1, -1))   # -z
	quad(mat, p.call(1, -1, 1), p.call(1, -1, -1), p.call(1, 1, -1), p.call(1, 1, 1))       # +x
	quad(mat, p.call(-1, -1, -1), p.call(-1, -1, 1), p.call(-1, 1, 1), p.call(-1, 1, -1))   # -x
	quad(mat, p.call(-1, 1, 1), p.call(1, 1, 1), p.call(1, 1, -1), p.call(-1, 1, -1))       # top
	if bottom:
		quad(mat, p.call(-1, -1, -1), p.call(1, -1, -1), p.call(1, -1, 1), p.call(-1, -1, 1))
	_keep_cell = false
	_ao_base = NAN
	if collide:
		col_box(c, size, yaw)


func col_box(c: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), c)
	body.add_child(cs)


func col_convex(points: PackedVector3Array) -> void:
	var cs := CollisionShape3D.new()
	var s := ConvexPolygonShape3D.new()
	s.points = points
	cs.shape = s
	body.add_child(cs)


func col_capsule(a: Vector3, b: Vector3, r: float) -> void:
	var cs := CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = r
	s.height = a.distance_to(b) + 2.0 * r
	cs.shape = s
	var y: Vector3 = (b - a).normalized()
	var x: Vector3 = y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	cs.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
	body.add_child(cs)


## Tapered cylinder from a to b (side only, optional caps), UV wraps around.
func cyl(mat: String, a: Vector3, b: Vector3, ra: float, rb: float, seg: int = 8, caps: bool = false, collide: bool = false) -> void:
	_at(a)
	_keep_cell = true
	var st: SurfaceTool = _tool(mat)
	var y: Vector3 = b - a
	var len: float = y.length()
	if len < 0.0001:
		_keep_cell = false
		return
	y /= len
	var x: Vector3 = y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z: Vector3 = x.cross(y)
	var k: float = 1.0 / _t(mat)
	var circ: float = TAU * (ra + rb) * 0.5
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var d0: Vector3 = x * cos(a0) + z * sin(a0)
		var d1: Vector3 = x * cos(a1) + z * sin(a1)
		var slope: float = (ra - rb) / len
		var n0: Vector3 = (d0 + y * slope).normalized()
		var n1: Vector3 = (d1 + y * slope).normalized()
		var u0: float = circ * float(i) / float(seg) * k
		var u1: float = circ * float(i + 1) / float(seg) * k
		var v1: float = -len * k
		var p00: Vector3 = a + d0 * ra
		var p10: Vector3 = a + d1 * ra
		var p01: Vector3 = b + d0 * rb
		var p11: Vector3 = b + d1 * rb
		var base: float = minf(a.y, b.y)
		for e: Array in [[p00, n0, Vector2(u0, 0)], [p10, n1, Vector2(u1, 0)], [p11, n1, Vector2(u1, v1)],
				[p00, n0, Vector2(u0, 0)], [p11, n1, Vector2(u1, v1)], [p01, n0, Vector2(u0, v1)]]:
			st.set_normal(e[1])
			st.set_color(_ao(e[0], e[1], base))
			st.set_uv(e[2])
			st.add_vertex(e[0])
		if caps:
			_ao_base = base
			tri(mat, b, p11, p01)
			tri(mat, a, p00, p10)
			_ao_base = NAN
	_keep_cell = false
	if collide:
		col_capsule(a, b, maxf(ra, rb))


## Adds an arbitrary mesh (e.g. an icosphere) transformed into the batch.
func add_arrays(mat: String, verts: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, xf: Transform3D, colors: PackedColorArray = PackedColorArray()) -> void:
	_at(xf * verts[0])
	var st: SurfaceTool = _tool(mat)
	var nb: Basis = xf.basis.inverse().transposed()
	for i in verts.size():
		st.set_normal((nb * normals[i]).normalized())
		st.set_color(colors[i] if i < colors.size() else Color.WHITE)
		st.set_uv(uvs[i])
		st.add_vertex(xf * verts[i])


## Emits one triangle with per-vertex normals, wound so it faces away from `inside`.
func _tri_n(st: SurfaceTool, mat: String, p: Array, n: Array, inside: Vector3, uvf: Callable, base: float) -> void:
	var f: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
	var order: Array = [0, 1, 2]
	if f.dot((p[0] + p[1] + p[2]) / 3.0 - inside) > 0.0:
		order = [0, 2, 1]
	for i: int in order:
		st.set_normal(n[i])
		st.set_color(_ao(p[i], n[i], base))
		st.set_uv(uvf.call(p[i], n[i]))
		st.add_vertex(p[i])


## A box with rounded (bevelled) edges and corners: normals blend across the bevel, so it reads
## as a soft, well-made shape instead of a sharp block. Same arguments as box() plus the bevel.
func rbox(mat: String, c: Vector3, size: Vector3, yaw: float = 0.0, bevel: float = 0.03, collide: bool = true, bottom: bool = true) -> void:
	_at(c)
	var st: SurfaceTool = _tool(mat)
	var bs := Basis(Vector3.UP, yaw)
	var h: Vector3 = size * 0.5
	var bv: float = minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.95)
	var e: Vector3 = h - Vector3(bv, bv, bv)
	var k: float = 1.0 / _t(mat)
	var base: float = c.y - h.y
	var uvf := func(wp: Vector3, wn: Vector3) -> Vector2:
		var l: Vector3 = bs.inverse() * (wp - c)
		var ln: Vector3 = bs.inverse() * wn
		var a := Vector3(absf(ln.x), absf(ln.y), absf(ln.z))
		if a.x >= a.y and a.x >= a.z:
			return Vector2(l.z, -l.y) * k
		elif a.y >= a.z:
			return Vector2(l.x, l.z) * k
		return Vector2(l.x, -l.y) * k
	var W := func(l: Vector3) -> Vector3: return c + bs * l
	var N := func(l: Vector3) -> Vector3: return bs * l
	# point on the bevelled box: corner signs s, which face it belongs to (axis 0/1/2)
	var P := func(s: Vector3, axis: int) -> Vector3:
		var l := Vector3(s.x * e.x, s.y * e.y, s.z * e.z)
		l[axis] += s[axis] * bv
		return l
	var axisv: Array = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	# 6 faces
	for axis in 3:
		for sg in [-1.0, 1.0]:
			if axis == 1 and sg < 0.0 and not bottom:
				continue
			var nrm: Vector3 = axisv[axis] * sg
			var o1: int = (axis + 1) % 3
			var o2: int = (axis + 2) % 3
			var corners: Array = []
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				var s := Vector3.ZERO
				s[axis] = sg
				s[o1] = q[0]
				s[o2] = q[1]
				corners.append(W.call(P.call(s, axis)))
			var nn: Vector3 = N.call(nrm)
			_tri_n(st, mat, [corners[0], corners[1], corners[2]], [nn, nn, nn], c, uvf, base)
			_tri_n(st, mat, [corners[0], corners[2], corners[3]], [nn, nn, nn], c, uvf, base)
	# 12 edge strips
	for a1 in 3:
		for a2 in range(a1 + 1, 3):
			var a3: int = 3 - a1 - a2
			for s1 in [-1.0, 1.0]:
				for s2 in [-1.0, 1.0]:
					if not bottom and ((a1 == 1 and s1 < 0.0) or (a2 == 1 and s2 < 0.0)):
						continue
					var pts: Array = []
					var nrs: Array = []
					for s3 in [-1.0, 1.0]:
						var s := Vector3.ZERO
						s[a1] = s1
						s[a2] = s2
						s[a3] = s3
						pts.append(W.call(P.call(s, a1)))
						nrs.append(N.call(axisv[a1] * s1))
						pts.append(W.call(P.call(s, a2)))
						nrs.append(N.call(axisv[a2] * s2))
					_tri_n(st, mat, [pts[0], pts[1], pts[3]], [nrs[0], nrs[1], nrs[3]], c, uvf, base)
					_tri_n(st, mat, [pts[0], pts[3], pts[2]], [nrs[0], nrs[3], nrs[2]], c, uvf, base)
	# 8 corners
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			if sy < 0.0 and not bottom:
				continue
			for sz in [-1.0, 1.0]:
				var s := Vector3(sx, sy, sz)
				_tri_n(st, mat, [W.call(P.call(s, 0)), W.call(P.call(s, 1)), W.call(P.call(s, 2))],
					[N.call(Vector3(sx, 0, 0)), N.call(Vector3(0, sy, 0)), N.call(Vector3(0, 0, sz))], c, uvf, base)
	if collide:
		col_box(c, size, yaw)


## A surface of revolution around the vertical axis at `c`: profile points are (radius, height).
func lathe(mat: String, c: Vector3, profile: Array, seg: int = 16, collide_r: float = 0.0) -> void:
	_at(c)
	var st: SurfaceTool = _tool(mat)
	var k: float = 1.0 / _t(mat)
	var n: int = profile.size()
	# profile normals from neighbouring segments
	var pn: Array = []
	for i in n:
		var a: Vector2 = profile[maxi(i - 1, 0)]
		var b: Vector2 = profile[mini(i + 1, n - 1)]
		var t: Vector2 = (b - a).normalized()
		pn.append(Vector2(t.y, -t.x))
	var base: float = c.y + (profile[0] as Vector2).y
	for j in seg:
		var a0: float = TAU * float(j) / float(seg)
		var a1: float = TAU * float(j + 1) / float(seg)
		for i in n - 1:
			var r0: Vector2 = profile[i]
			var r1: Vector2 = profile[i + 1]
			var ps: Array = []
			var ns: Array = []
			for q in [[a0, i], [a1, i], [a1, i + 1], [a0, i + 1]]:
				var pr: Vector2 = profile[q[1]]
				var nr: Vector2 = pn[q[1]]
				var d := Vector3(cos(q[0]), 0, sin(q[0]))
				ps.append(c + d * pr.x + Vector3(0, pr.y, 0))
				ns.append((d * nr.x + Vector3(0, nr.y, 0)).normalized())
			var uvf := func(wp: Vector3, _wn: Vector3) -> Vector2:
				return Vector2(atan2(wp.z - c.z, wp.x - c.x) * 0.3, -(wp.y - c.y)) * k * 2.0
			var axis_pt: Vector3 = c + Vector3(0, (r0.y + r1.y) * 0.5, 0)
			# wind outward from the axis (or inward for the inside of a bowl: normal tells)
			var mid_n: Vector3 = (ns[0] + ns[2]).normalized()
			var fake_inside: Vector3 = (ps[0] + ps[2]) * 0.5 - mid_n
			_tri_n(st, mat, [ps[0], ps[1], ps[2]], [ns[0], ns[1], ns[2]], fake_inside, uvf, base)
			_tri_n(st, mat, [ps[0], ps[2], ps[3]], [ns[0], ns[2], ns[3]], fake_inside, uvf, base)
	if collide_r > 0.0:
		var top: float = 0.0
		for pr: Vector2 in profile:
			top = maxf(top, pr.y)
		col_capsule(c + Vector3(0, collide_r, 0), c + Vector3(0, maxf(top - collide_r, collide_r + 0.01), 0), collide_r)


## Builds one MeshInstance3D per material under `parent`.
func commit(parent: Node3D, shadows: bool = true) -> void:
	for key: String in _st:
		var mat: String = key.split("|")[0]
		var st: SurfaceTool = _st[key]
		st.index()
		var mi := MeshInstance3D.new()
		mi.name = "Mesh_" + key.replace("|", "_")
		mi.mesh = st.commit()
		mi.material_override = mats.get(mat, null)
		if far_hide > 0.0 and mat != "grass" and mat != "asphalt" and mat != "concrete" and mat != "dirt" and mat != "water":
			mi.visibility_range_end = far_hide
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
	_st.clear()


## Everything added so far as ONE ArrayMesh (a surface per material), e.g. for MultiMesh instancing.
## Uses whatever chunk the primitives fell into, so build these meshes around the origin.
func build_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key: String in _st:
		var mat: String = key.split("|")[0]
		var st: SurfaceTool = _st[key]
		st.index()
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats.get(mat, null))
	_st.clear()
	return mesh
