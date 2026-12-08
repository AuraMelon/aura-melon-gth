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
	for idx in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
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
	for p: Vector3 in [a, c, b]:
		st.set_normal(n)
		st.set_uv(Vector2((p - a).dot(ux), -(p - a).dot(uy)) * k)
		st.add_vertex(p)


## Oriented box: centre, full size, rotation about Y (radians). `faces` can skip the bottom.
func box(mat: String, c: Vector3, size: Vector3, yaw: float = 0.0, collide: bool = true, bottom: bool = false) -> void:
	var b := Basis(Vector3.UP, yaw)
	var h: Vector3 = size * 0.5
	_at(c)
	_keep_cell = true
	var p := func(x: float, y: float, z: float) -> Vector3: return c + b * Vector3(x * h.x, y * h.y, z * h.z)
	quad(mat, p.call(-1, -1, 1), p.call(1, -1, 1), p.call(1, 1, 1), p.call(-1, 1, 1))       # +z
	quad(mat, p.call(1, -1, -1), p.call(-1, -1, -1), p.call(-1, 1, -1), p.call(1, 1, -1))   # -z
	quad(mat, p.call(1, -1, 1), p.call(1, -1, -1), p.call(1, 1, -1), p.call(1, 1, 1))       # +x
	quad(mat, p.call(-1, -1, -1), p.call(-1, -1, 1), p.call(-1, 1, 1), p.call(-1, 1, -1))   # -x
	quad(mat, p.call(-1, 1, 1), p.call(1, 1, 1), p.call(1, 1, -1), p.call(-1, 1, -1))       # top
	if bottom:
		quad(mat, p.call(-1, -1, -1), p.call(1, -1, -1), p.call(1, -1, 1), p.call(-1, -1, 1))
	_keep_cell = false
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
		for e: Array in [[p00, n0, Vector2(u0, 0)], [p10, n1, Vector2(u1, 0)], [p11, n1, Vector2(u1, v1)],
				[p00, n0, Vector2(u0, 0)], [p11, n1, Vector2(u1, v1)], [p01, n0, Vector2(u0, v1)]]:
			st.set_normal(e[1])
			st.set_uv(e[2])
			st.add_vertex(e[0])
		if caps:
			tri(mat, b, p11, p01)
			tri(mat, a, p00, p10)
	_keep_cell = false
	if collide:
		col_capsule(a, b, maxf(ra, rb))


## Adds an arbitrary mesh (e.g. an icosphere) transformed into the batch.
func add_arrays(mat: String, verts: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, xf: Transform3D) -> void:
	_at(xf * verts[0])
	var st: SurfaceTool = _tool(mat)
	var nb: Basis = xf.basis.inverse().transposed()
	for i in verts.size():
		st.set_normal((nb * normals[i]).normalized())
		st.set_uv(uvs[i])
		st.add_vertex(xf * verts[i])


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
