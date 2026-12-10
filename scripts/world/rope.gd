extends Node3D
## A hanging rope you can grab and climb, Gorilla-Tag style: squeeze grip with a hand on it and
## that hand is stuck to the rope; pull down to haul yourself up, go hand over hand, swing on it.
## The rope is a simple chain of points (verlet) pinned at the top: it sways, and it swings with
## your momentum when you jump onto it. Let go and you fly off with the swing.

const SEG := 18
const RADIUS := 0.045

var top: Vector3
var length: float = 12.0
var seg_len: float = 0.6
var _p: Array = []            # positions
var _q: Array = []            # previous positions
var _held: Dictionary = {}    # node index -> true while a hand holds it
var _vis: Array = []
var _mat: StandardMaterial3D
var _dt: float = 1.0 / 60.0


func build(top_pos: Vector3, len_m: float) -> void:
	top = top_pos
	length = len_m
	seg_len = length / float(SEG)
	_p.clear()
	_q.clear()
	for i in SEG + 1:
		var p: Vector3 = top + Vector3.DOWN * seg_len * float(i)
		_p.append(p)
		_q.append(p)
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.62, 0.48, 0.3)
	_mat.roughness = 0.95
	for i in SEG:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = RADIUS
		cm.bottom_radius = RADIUS
		cm.height = seg_len + 0.02
		cm.radial_segments = 6
		cm.rings = 1
		mi.mesh = cm
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_vis.append(mi)
	# a knot at the bottom
	var k := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = RADIUS * 2.2
	sm.height = RADIUS * 4.0
	k.mesh = sm
	k.material_override = _mat
	add_child(k)
	_vis.append(k)
	_draw()


func _physics_like(delta: float) -> void:
	_dt = maxf(delta, 0.001)
	var g := Vector3.DOWN * 9.8 * _dt * _dt
	for i in range(1, SEG + 1):
		var p: Vector3 = _p[i]
		var v: Vector3 = (p - (_q[i] as Vector3)) * 0.995
		_q[i] = p
		_p[i] = p + v + g
	for it in 10:
		_p[0] = top
		for i in SEG:
			var a: Vector3 = _p[i]
			var b: Vector3 = _p[i + 1]
			var d: Vector3 = b - a
			var ln: float = d.length()
			if ln < 0.0001:
				continue
			var diff: float = (ln - seg_len) / ln
			# a held point carries a whole gorilla: it is much heavier than the rope
			var wa: float = 0.0 if i == 0 else (0.12 if _held.has(i) else 1.0)
			var wb: float = 0.12 if _held.has(i + 1) else 1.0
			var tot: float = wa + wb
			if tot <= 0.0:
				continue
			_p[i] = a + d * diff * (wa / tot)
			_p[i + 1] = b - d * diff * (wb / tot)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_physics_like(delta)
	_draw()


func _draw() -> void:
	for i in SEG:
		var a: Vector3 = _p[i]
		var b: Vector3 = _p[i + 1]
		var mid: Vector3 = (a + b) * 0.5
		var up: Vector3 = (a - b).normalized()
		var x: Vector3 = up.cross(Vector3.FORWARD)
		if x.length() < 0.1:
			x = up.cross(Vector3.RIGHT)
		x = x.normalized()
		var z: Vector3 = x.cross(up)
		(_vis[i] as MeshInstance3D).global_transform = Transform3D(Basis(x, up, z), mid)
	(_vis[SEG] as MeshInstance3D).global_position = _p[SEG]


## Distance along the rope (from the top) of the point nearest to w, and how far w is from it.
func nearest(w: Vector3) -> Array:
	var best_s: float = 0.0
	var best_d: float = 1e9
	for i in SEG:
		var a: Vector3 = _p[i]
		var b: Vector3 = _p[i + 1]
		var ab: Vector3 = b - a
		var t: float = clampf((w - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d: float = w.distance_to(a + ab * t)
		if d < best_d:
			best_d = d
			best_s = (float(i) + t) * seg_len
	return [best_s, best_d]


func point(s: float) -> Vector3:
	var f: float = clampf(s / seg_len, 0.0, float(SEG) - 0.0001)
	var i: int = int(f)
	return (_p[i] as Vector3).lerp(_p[i + 1], f - float(i))


func velocity(s: float) -> Vector3:
	var f: float = clampf(s / seg_len, 0.0, float(SEG) - 0.0001)
	var i: int = int(f)
	var u: float = f - float(i)
	var va: Vector3 = ((_p[i] as Vector3) - (_q[i] as Vector3)) / _dt
	var vb: Vector3 = ((_p[i + 1] as Vector3) - (_q[i + 1] as Vector3)) / _dt
	return va.lerp(vb, u)


## A hand takes hold at s (and the player arrives with velocity v: the rope takes the momentum).
func grab(s: float, v: Vector3) -> void:
	var k: int = clampi(int(round(s / seg_len)), 1, SEG)
	_held[k] = true
	var hv: Vector3 = Vector3(v.x, 0.0, v.z) * _dt * 0.8
	for i in range(1, SEG + 1):
		var w: float = clampf(float(i) / float(k), 0.0, 1.0)
		_q[i] = (_q[i] as Vector3) - hv * w


func release(s: float) -> void:
	var k: int = clampi(int(round(s / seg_len)), 1, SEG)
	_held.erase(k)


## The player pushed the rope sideways at s by d (pumping a swing).
func push(s: float, d: Vector3) -> void:
	var k: int = clampi(int(round(s / seg_len)), 1, SEG)
	d.y = 0.0
	_p[k] = (_p[k] as Vector3) + d
