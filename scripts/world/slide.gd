extends Node3D
## The purple slide: a round tube that starts as a pipe mouth in the dark forest floor, drops
## straight down, then winds through the ground (bends, an S, a spiral) and comes out of the side of
## the hills at the far edge of Dreamcore. It is one continuous piece of geometry: you really slide
## down it, gravity speeding you up and the corners throwing you up the walls, and shoot out of
## the end onto the grass. No fades, no teleports.

const R := 1.35               # tube radius
const RING_STEP := 0.7        # metres between rings
const SEG := 22               # sides

var curve := Curve3D.new()
var length: float = 0.0
var mouth: Vector3            # top opening (forest)
var exit_pos: Vector3         # where it comes out (Dreamcore)
var exit_dir: Vector3
var _pts: Array = []          # baked points along the centre line
var _frames: Array = []       # [tangent, normal, binormal] per baked point
var _step: float = 0.25


## start: the mouth in the forest floor. end: the opening in the Dreamcore hillside.
## end_dir: the horizontal direction you come out heading. ground: Callable(x, z) -> terrain y
## near the end (so the last stretch stays under the hill until it breaks out).
func build(start: Vector3, end: Vector3, end_dir: Vector3, ground: Callable) -> void:
	mouth = start
	exit_pos = end
	exit_dir = end_dir.normalized()
	var flat := Vector3(end.x - start.x, 0, end.z - start.z)
	var dist: float = flat.length()
	var f: Vector3 = flat / dist                   # along
	var sd: Vector3 = f.cross(Vector3.UP)          # side
	var drop: float = start.y - end.y
	var P := func(a: float, y: float, s: float) -> Vector3: return start + f * a + Vector3.UP * y + sd * s
	var pts: Array = []
	pts.append(P.call(0.0, 0.5, 0.0))
	pts.append(P.call(0.0, -4.0, 0.0))
	pts.append(P.call(2.5, -9.0, 0.0))
	pts.append(P.call(10.0, -13.0, 4.0))
	pts.append(P.call(20.0, -16.0, 9.0))      # bend right
	pts.append(P.call(31.0, -19.5, 0.0))
	pts.append(P.call(41.0, -23.0, -6.0))     # S back left
	pts.append(P.call(49.5, -25.5, 3.5))      # swinging round into the spiral
	# a spiral down, one full turn
	var hc: float = 60.0
	var hr: float = 9.0
	var y0: float = -27.5
	var turns: float = 1.0
	var n_h: int = 10
	for k in n_h + 1:
		var t: float = float(k) / float(n_h)
		var a: float = -PI * 0.5 + t * TAU * turns
		pts.append(P.call(hc + sin(a) * hr, y0 - t * drop * 0.28, cos(a) * hr * -1.0 + 0.0))
	var ys: float = y0 - drop * 0.28
	# long run toward Dreamcore, wandering a little, staying well under the hill
	var a_end: float = dist
	var run: Array = [[hc + 22.0, 0.42, 5.0], [hc + 40.0, 0.6, -6.0], [lerpf(hc + 40.0, a_end, 0.45), 0.78, 4.0], [a_end - 16.0, 0.9, 0.0], [a_end - 7.0, 0.97, 0.0]]
	for r: Array in run:
		var a: float = r[0]
		var y: float = lerpf(ys, -drop, float(r[1]))
		var p: Vector3 = P.call(a, y, r[2])
		var g: float = ground.call(p.x, p.z)
		if a < a_end - 13.0:
			p.y = minf(p.y, g - R - 0.4)
		pts.append(p)
	pts.append(end)
	pts.append(end + exit_dir * 1.6 - Vector3.UP * 0.05)     # pokes out of the wall
	_make_curve(pts)
	_bake()
	_mesh()


func _make_curve(pts: Array) -> void:
	curve.clear_points()
	for i in pts.size():
		var p: Vector3 = pts[i]
		var a: Vector3 = pts[maxi(i - 1, 0)]
		var b: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		var t: Vector3 = (b - a) * 0.5
		curve.add_point(p, -t / 3.0, t / 3.0)
	curve.bake_interval = _step


func _bake() -> void:
	length = curve.get_baked_length()
	var n: int = int(length / _step) + 1
	_pts.clear()
	_frames.clear()
	# through the vertical drop, "down the tube" is the back wall: the one you end up lying on
	# as the tube bends forward
	var fwd: Vector3 = curve.sample_baked(minf(14.0, length), true) - curve.sample_baked(0.0, true)
	fwd.y = 0.0
	var prev_n: Vector3 = -fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	for i in n + 1:
		var s: float = minf(float(i) * _step, length)
		var p: Vector3 = curve.sample_baked(s, true)
		var p2: Vector3 = curve.sample_baked(minf(s + _step, length), true)
		var p0: Vector3 = curve.sample_baked(maxf(s - _step, 0.0), true)
		var t: Vector3 = (p2 - p0).normalized()
		# "down the tube" side: world down, made perpendicular to the tangent (parallel-transported
		# through the vertical drop so the frame never flips)
		var dn: Vector3 = Vector3.DOWN - t * t.dot(Vector3.DOWN)
		var keep: Vector3 = prev_n - t * t.dot(prev_n)
		var gw: float = clampf((dn.length() - 0.15) / 0.45, 0.0, 1.0)      # how much gravity says which way is down
		dn = (keep.normalized() * (1.0 - gw) + dn.normalized() * gw) if dn.length() > 0.001 else keep
		dn = dn.normalized()
		prev_n = dn
		_pts.append(p)
		_frames.append([t, dn, t.cross(dn)])
	# smooth the floor direction so it never snaps round
	for pass_i in 3:
		var sm: Array = []
		for i in _frames.size():
			var acc := Vector3.ZERO
			for k in range(-6, 7):
				acc += _frames[clampi(i + k, 0, _frames.size() - 1)][1]
			var t: Vector3 = _frames[i][0]
			var d: Vector3 = (acc - t * t.dot(acc)).normalized()
			sm.append([t, d, t.cross(d)])
		_frames = sm


## Centre point, tangent and "floor" direction at distance s along the slide.
func sample(s: float) -> Array:
	var f: float = clampf(s / _step, 0.0, float(_pts.size() - 1))
	var i: int = mini(int(f), _pts.size() - 2)
	var u: float = f - float(i)
	var p: Vector3 = (_pts[i] as Vector3).lerp(_pts[i + 1], u)
	var fa: Array = _frames[i]
	var fb: Array = _frames[i + 1]
	var t: Vector3 = (fa[0] as Vector3).lerp(fb[0], u).normalized()
	var d: Vector3 = (fa[1] as Vector3).lerp(fb[1], u).normalized()
	return [p, t, d]


## How sharply the slide turns at s (1/metres), and which way is "outward" on the bend.
func bend(s: float) -> Array:
	var a: Array = sample(s - 1.0)
	var b: Array = sample(s + 1.0)
	var dt: Vector3 = (b[1] as Vector3) - (a[1] as Vector3)
	var k: float = dt.length() / 2.0
	var outw: Vector3 = -dt.normalized() if dt.length() > 0.0001 else Vector3.ZERO
	return [k, outw]


## Signed curvature toward `side` at s: positive when the slide bends away from that side (so you
## are thrown toward it).
func lateral(s: float, side: Vector3) -> float:
	var a: Vector3 = sample(s - 1.5)[1]
	var b: Vector3 = sample(s + 1.5)[1]
	return -(b - a).dot(side) / 3.0


func _mesh() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.16, 0.85)
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.22
	mat.metallic = 0.05
	mat.emission_enabled = true
	mat.emission = Color(0.22, 0.05, 0.38)
	mat.emission_energy_multiplier = 0.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rings: Array = []
	var nr: int = int(length / RING_STEP) + 1
	for k in nr + 1:
		var s: float = minf(float(k) * RING_STEP, length)
		var sm: Array = sample(s)
		var p: Vector3 = sm[0]
		var t: Vector3 = sm[1]
		var d: Vector3 = sm[2]
		var bx: Vector3 = t.cross(d)
		var ring: Array = []
		for j in SEG + 1:
			var a: float = TAU * float(j) / float(SEG)
			var off: Vector3 = d * cos(a) + bx * sin(a)
			ring.append([p + off * R, -off])
		rings.append([ring, s])
	# chunks of ~20 m so far-off parts are culled
	var per: int = 30
	var start: int = 0
	while start < rings.size() - 1:
		var stop: int = mini(start + per, rings.size() - 1)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(start, stop):
			var ra: Array = rings[k][0]
			var rb: Array = rings[k + 1][0]
			# soft lighter bands every few metres, like joined sections of a plastic slide
			var band_a: float = 1.0 if int(float(rings[k][1]) / 2.1) % 2 == 0 else 0.86
			var ca := Color(band_a, band_a, band_a)
			for j in SEG:
				var q: Array = [ra[j], ra[j + 1], rb[j + 1], rb[j]]
				for idx in [0, 1, 2, 0, 2, 3]:
					var v: Array = q[idx]
					st.set_color(ca)
					st.set_normal(v[1])
					st.add_vertex(v[0])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		start = stop
	# lips at both ends
	_lip(0.0, mat)
	_lip(length, mat)
	_lip(length - 1.6, mat, 0.62)        # a collar where it comes through the wall


func _lip(s: float, mat: Material, extra: float = 0.0) -> void:
	var sm: Array = sample(s)
	var p: Vector3 = sm[0]
	var t: Vector3 = sm[1]
	var d: Vector3 = sm[2]
	var bx: Vector3 = t.cross(d)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof: Array = [Vector2(R, 0.0), Vector2(R + 0.18 + extra, 0.04), Vector2(R + 0.24 + extra, 0.0), Vector2(R + 0.18 + extra, -0.12), Vector2(R, -0.15)]
	var sgn: float = 1.0 if s > 0.0 else -1.0
	for j in SEG:
		var a0: float = TAU * float(j) / float(SEG)
		var a1: float = TAU * float(j + 1) / float(SEG)
		var o0: Vector3 = d * cos(a0) + bx * sin(a0)
		var o1: Vector3 = d * cos(a1) + bx * sin(a1)
		for k in prof.size() - 1:
			var pa: Vector2 = prof[k]
			var pb: Vector2 = prof[k + 1]
			var v00: Vector3 = p + o0 * pa.x + t * pa.y * sgn
			var v01: Vector3 = p + o1 * pa.x + t * pa.y * sgn
			var v10: Vector3 = p + o0 * pb.x + t * pb.y * sgn
			var v11: Vector3 = p + o1 * pb.x + t * pb.y * sgn
			for v: Vector3 in [v00, v01, v11, v00, v11, v10]:
				st.set_color(Color(0.8, 0.8, 0.8))
				st.set_normal((v - p).normalized())
				st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
