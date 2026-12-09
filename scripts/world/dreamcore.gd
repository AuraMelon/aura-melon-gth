extends Node3D
## Dreamcore: you surface in a clear pond in the middle of soft, bright green rolling hills under
## a saturated blue sky full of round cartoon clouds. Worn dirt paths wander off over the hills to
## an old water tower, a line of wooden telephone poles with sagging wires, and a little grey shed
## behind a white picket fence. Nobody is here. A music box plays from nowhere.
## Inside the shed a swirling hole in the floor takes you back home.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Vortex = preload("res://scripts/world/vortex.gd")

const SIZE := 240.0           # terrain square (metres)
const CELL := 2.0             # render grid
const POND_R := 10.0
const WATER_Y := 0.0

var c: Vector3                # origin (world)
var spawn: Vector3            # pond floor, where you surface from
var exit_pos: Vector3         # the hole in the shed floor (world)
var shed_door: Vector3
var tower_pos: Vector3
var geo
var _paths: Array = []        # polylines of Vector2 (local x, z)
var _rng := RandomNumberGenerator.new()
var _title: Label3D


func W(x: float, z: float, up: float = 0.0) -> Vector3:
	return c + Vector3(x, height(x, z) + up, z)


func build(_parent: Node3D, center: Vector3) -> void:
	c = center
	_rng.seed = 4242
	_paths = [
		[Vector2(2, 9), Vector2(6, 20), Vector2(3, 33), Vector2(-8, 45), Vector2(-26, 52), Vector2(-44, 50)],
		[Vector2(7, -6), Vector2(17, -15), Vector2(27, -22), Vector2(33, -25)],
		[Vector2(-7, -6), Vector2(-16, -19), Vector2(-27, -33), Vector2(-36, -44)],
		[Vector2(9, 4), Vector2(24, 9), Vector2(40, 8), Vector2(58, 14), Vector2(70, 26)],
	]
	geo = Geo.new(self)
	Mats.build(geo)
	geo.far_hide = 0.0
	_terrain()
	_pond()
	tower_pos = W(-42, -52)
	_water_tower(tower_pos)
	_poles()
	_shed(Vector2(38, -29), deg_to_rad(-125.0))
	_bench(Vector2(-6.5, 12.5), deg_to_rad(200.0))
	geo.commit(self, true)
	spawn = c + Vector3(0.0, height(0, 0), 0.0)
	_add_sky_light()


# ------------------------------------------------------------------ terrain

func _hill(x: float, z: float, cx: float, cz: float, h: float, r: float) -> float:
	var d2: float = ((x - cx) * (x - cx) + (z - cz) * (z - cz)) / (r * r)
	return h * exp(-d2)


## Ground height (local) at x, z. Smooth rolling hills, rising into a ring of tall hills at the
## edge so you never see where the world stops; a round pond in the middle.
func height(x: float, z: float) -> float:
	var h: float = _raw(x, z)
	# flat-ish ground for the shed and under the water tower
	for spot: Array in [[38.0, -29.0, 6.0], [-42.0, -52.0, 6.5]]:
		var d0: float = Vector2(x - spot[0], z - spot[1]).length()
		var k: float = clampf(1.0 - (d0 - spot[2]) / 7.0, 0.0, 1.0)
		h = lerpf(h, _raw(spot[0], spot[1]), smoothstep(0.0, 1.0, k))
	var d: float = sqrt(x * x + z * z)
	# the pond: a sandy bowl, a soft shore a little above the water
	var shore: float = maxf(h, 0.35)
	var bowl: float = -2.9 + 2.9 * pow(clampf(d / (POND_R - 1.0), 0.0, 1.0), 1.8)
	return lerpf(minf(bowl, shore), shore, smoothstep(POND_R - 1.5, POND_R + 3.5, d))


func _raw(x: float, z: float) -> float:
	var h: float = 1.6 * sin(x * 0.045 + 0.7) * cos(z * 0.038 - 0.3) + 1.2 * sin((x + z) * 0.03 + 1.9) + 0.5 * sin(x * 0.09) * sin(z * 0.075)
	h += _hill(x, z, -46, -26, 6.5, 22.0) + _hill(x, z, 42, -58, 8.5, 24.0) + _hill(x, z, 58, 26, 5.5, 18.0)
	h += _hill(x, z, -32, 54, 7.5, 22.0) + _hill(x, z, 12, 62, 4.0, 16.0) + _hill(x, z, -70, 10, 6.0, 20.0)
	var r: float = sqrt(x * x + z * z)
	h += pow(clampf((r - 72.0) / 38.0, 0.0, 1.0), 1.6) * 24.0
	return h


func _path_mask(x: float, z: float) -> float:
	var best: float = 99.0
	for pl: Array in _paths:
		for i in pl.size() - 1:
			var a: Vector2 = pl[i]
			var b: Vector2 = pl[i + 1]
			var p := Vector2(x, z)
			var ab: Vector2 = b - a
			var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
	# ragged edges: the width wobbles along the way
	var wob: float = 0.45 * sin(x * 1.3 + z * 0.7) + 0.35 * sin(z * 2.1 - x * 0.4)
	return clampf((1.35 + wob - best) / 0.5 + 0.5, 0.0, 1.0)


func _terrain() -> void:
	var n: int = int(SIZE / CELL)
	var half: float = SIZE * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hs: Array = []
	var cols: Array = []
	for iz in n + 1:
		var row_h: Array = []
		var row_c: Array = []
		for ix in n + 1:
			var x: float = -half + float(ix) * CELL
			var z: float = -half + float(iz) * CELL
			row_h.append(height(x, z))
			var pm: float = _path_mask(x, z)
			var r: float = sqrt(x * x + z * z)
			var sand: float = clampf((POND_R + 1.5 - r) / 2.5, 0.0, 1.0)
			row_c.append(Color(1.0, pm, sand, 1.0))
		hs.append(row_h)
		cols.append(row_c)
	for iz in n + 1:
		for ix in n + 1:
			var x: float = -half + float(ix) * CELL
			var z: float = -half + float(iz) * CELL
			var hx0: float = hs[iz][maxi(ix - 1, 0)]
			var hx1: float = hs[iz][mini(ix + 1, n)]
			var hz0: float = hs[maxi(iz - 1, 0)][ix]
			var hz1: float = hs[mini(iz + 1, n)][ix]
			var nrm := Vector3(hx0 - hx1, 2.0 * CELL, hz0 - hz1).normalized()
			st.set_normal(nrm)
			st.set_color(cols[iz][ix])
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, hs[iz][ix], z))
	for iz in n:
		for ix in n:
			var i0: int = iz * (n + 1) + ix
			var i1: int = i0 + 1
			var i2: int = i0 + (n + 1)
			var i3: int = i2 + 1
			st.add_index(i0)
			st.add_index(i1)
			st.add_index(i2)
			st.add_index(i1)
			st.add_index(i3)
			st.add_index(i2)
	var mi := MeshInstance3D.new()
	mi.name = "Hills"
	mi.mesh = st.commit()
	mi.position = c
	mi.material_override = _terrain_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# collision: a 1 m heightmap of the same function
	var hm := HeightMapShape3D.new()
	var m: int = int(SIZE) + 1
	hm.map_width = m
	hm.map_depth = m
	var data := PackedFloat32Array()
	data.resize(m * m)
	for iz in m:
		for ix in m:
			data[iz * m + ix] = height(-half + float(ix), -half + float(iz))
	hm.map_data = data
	var cs := CollisionShape3D.new()
	cs.shape = hm
	cs.position = c
	geo.body.add_child(cs)


func _terrain_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode diffuse_lambert_wrap;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 q = wp.xz;
	vec3 g = texture(grass_tex, q / 5.0).rgb;
	vec3 big = texture(grass_tex, q / 41.0 + vec2(0.3, 0.7)).rgb;
	g *= mix(0.82, 1.18, smoothstep(0.3, 0.75, big.g * 1.3));
	vec3 d = texture(dirt_tex, q / 3.0).rgb * vec3(1.18, 1.05, 0.92);
	vec3 s = texture(sand_tex, q / 2.5).rgb * vec3(1.45, 1.35, 1.05);
	float edge = texture(grass_tex, q * 0.9).g - 0.45;
	float pm = smoothstep(0.42, 0.58, COLOR.g + edge * 0.5);
	vec3 col = mix(g, d, pm);
	col = mix(col, s, smoothstep(0.2, 0.7, COLOR.b + edge * 0.3));
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
"""
	m.shader = sh
	m.set_shader_parameter("grass_tex", load("res://textures/dreamgrass.png"))
	m.set_shader_parameter("dirt_tex", load("res://textures/dirt.png"))
	m.set_shader_parameter("sand_tex", load("res://textures/dirt.png"))
	return m


func _pond() -> void:
	var wm := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = POND_R + 3.0
	disc.bottom_radius = POND_R + 3.0
	disc.height = 0.001
	disc.radial_segments = 48
	disc.cap_bottom = false
	wm.mesh = disc
	wm.material_override = geo.mats["pond_water"]
	wm.position = c + Vector3(0, WATER_Y, 0)
	wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wm)
	# a few pebbles on the sandy shore
	for i in 22:
		var a: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(POND_R - 0.5, POND_R + 2.5)
		var s: float = _rng.randf_range(0.12, 0.35)
		var p: Vector3 = W(cos(a) * r, sin(a) * r)
		geo.rbox("rock", p + Vector3(0, s * 0.2, 0), Vector3(s * 1.4, s * 0.6, s), _rng.randf() * TAU, s * 0.25, false, false)


# ------------------------------------------------------------------ things on the hills

func _water_tower(base: Vector3) -> void:
	var leg_h: float = 13.0
	var spread: float = 3.4
	var top_r: float = 2.2
	var tops: Array = []
	for i in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		var fb := Vector3(cos(a) * spread, 0, sin(a) * spread)
		var ft := Vector3(cos(a) * top_r, leg_h, sin(a) * top_r)
		geo.cyl("tower_metal", base + fb - Vector3(0, 0.5, 0), base + ft, 0.13, 0.11, 8, false, false)
		geo.col_capsule(base + fb, base + ft, 0.14)
		geo.rbox("concrete_plain", base + fb + Vector3(0, 0.1, 0), Vector3(0.8, 0.5, 0.8), 0.0, 0.05, true, false)
		tops.append(ft)
	# cross bracing in three tiers and horizontal girts
	for tier in 3:
		var y0: float = 0.6 + float(tier) * 4.1
		var y1: float = y0 + 4.1
		for i in 4:
			var a0: float = TAU * float(i) / 4.0 + PI * 0.25
			var a1: float = TAU * float(i + 1) / 4.0 + PI * 0.25
			var r0: float = lerpf(spread, top_r, y0 / leg_h)
			var r1: float = lerpf(spread, top_r, y1 / leg_h)
			var p00: Vector3 = base + Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p01: Vector3 = base + Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p10: Vector3 = base + Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11: Vector3 = base + Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			geo.cyl("tower_metal", p00, p11, 0.035, 0.035, 5, false, false)
			geo.cyl("tower_metal", p01, p10, 0.035, 0.035, 5, false, false)
			geo.cyl("tower_metal", p10, p11, 0.06, 0.06, 6, false, false)
			geo.col_capsule(p10, p11, 0.07)
	# the tank: a drum with a conical roof, a balcony ring round its base
	var tb: Vector3 = base + Vector3(0, leg_h, 0)
	geo.lathe("tower_tank", tb, [Vector2(0.0, -0.2), Vector2(2.4, -0.2), Vector2(2.9, 0.4), Vector2(2.9, 3.6), Vector2(3.0, 3.7), Vector2(1.6, 4.7), Vector2(0.25, 5.3), Vector2(0.0, 5.35)], 28)
	geo.lathe("tower_metal", tb + Vector3(0, 5.3, 0), [Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.1, 0.5), Vector2(0.18, 0.55), Vector2(0.0, 0.7)], 10)
	for k in 5:
		geo.lathe("tower_metal", tb, [Vector2(2.91, 0.5 + 0.75 * float(k)), Vector2(2.94, 0.54 + 0.75 * float(k)), Vector2(2.91, 0.58 + 0.75 * float(k))], 28)
	geo.lathe("tower_metal", tb, [Vector2(2.4, -0.05), Vector2(3.8, -0.05), Vector2(3.8, 0.02), Vector2(2.4, 0.02)], 28)
	var ring := PackedVector3Array()
	for i in 20:
		var a: float = TAU * float(i) / 20.0
		var pa: Vector3 = tb + Vector3(cos(a) * 3.75, 0.0, sin(a) * 3.75)
		geo.cyl("tower_metal", pa, pa + Vector3(0, 1.0, 0), 0.025, 0.025, 4, false, false)
		var a2: float = TAU * float(i + 1) / 20.0
		var pb: Vector3 = tb + Vector3(cos(a2) * 3.75, 1.0, sin(a2) * 3.75)
		geo.cyl("tower_metal", pa + Vector3(0, 1.0, 0), pb, 0.035, 0.035, 5, false, false)
	# balcony floor + tank are solid (you can climb up and walk round)
	for i in 12:
		var a: float = TAU * (float(i) + 0.5) / 12.0
		geo.col_box(tb + Vector3(cos(a) * 3.3, -0.05, sin(a) * 3.3), Vector3(1.0, 0.1, 1.9), -a)
	var tank_cs := CollisionShape3D.new()
	var tank_sh := CylinderShape3D.new()
	tank_sh.radius = 2.9
	tank_sh.height = 4.6
	tank_cs.shape = tank_sh
	tank_cs.position = tb + Vector3(0, 2.1, 0)
	geo.body.add_child(tank_cs)
	# a ladder up one leg
	var la: Vector3 = base + Vector3(spread * 0.72, 0, 0)
	var lb: Vector3 = tb + Vector3(3.0, 0, 0)
	for sx in [-0.25, 0.25]:
		geo.cyl("tower_metal", la + Vector3(0, 0, sx), lb + Vector3(0, 0, sx), 0.03, 0.03, 5, false, false)
	for k in 40:
		var p: Vector3 = la.lerp(lb, (float(k) + 0.5) / 40.0)
		geo.cyl("tower_metal", p + Vector3(0, 0, -0.25), p + Vector3(0, 0, 0.25), 0.018, 0.018, 4, false, false)
	geo.col_capsule(la, lb, 0.12)


func _poles() -> void:
	var prev: Array = []
	var count: int = 10
	for i in count:
		var x: float = -76.0 + float(i) * 16.5
		var z: float = 22.0 + 7.0 * sin(x * 0.035) - 0.08 * x
		var base: Vector3 = W(x, z, -0.4)
		var h: float = 8.5
		var lean := Vector3(_rng.randf_range(-0.25, 0.25), 0, _rng.randf_range(-0.25, 0.25))
		var top: Vector3 = base + Vector3(0, h, 0) + lean
		geo.cyl("pole", base, top, 0.17, 0.13, 10, true, false)
		geo.col_capsule(base + Vector3(0, 0.4, 0), top, 0.16)
		# cross arm with three insulators, a brace, a transformer can on every third pole
		var dirx := Vector3(0, 0, 1)
		var arm_c: Vector3 = top - Vector3(0, 0.5, 0)
		geo.rbox("pole", arm_c, Vector3(0.12, 0.12, 2.2), 0.0, 0.02, false, true)
		var ins: Array = []
		for k in [-1.0, 0.0, 1.0]:
			var ip: Vector3 = arm_c + dirx * (k * 0.95) + Vector3(0, 0.06, 0)
			if k == 0.0:
				ip = top + Vector3(0, 0.02, 0)
			geo.lathe("insulator", ip, [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.06, 0.05), Vector2(0.03, 0.08), Vector2(0.055, 0.12), Vector2(0.0, 0.16)], 8)
			ins.append(ip + Vector3(0, 0.14, 0))
		for k in [-1.0, 1.0]:
			geo.cyl("pole", arm_c + dirx * k * 0.55, top - Vector3(0, 1.2, 0), 0.025, 0.025, 4, false, false)
		if i % 3 == 1:
			geo.lathe("tower_metal", top - Vector3(0, 2.4, 0) + Vector3(0.32, 0, 0), [Vector2(0.0, 0.0), Vector2(0.24, 0.0), Vector2(0.25, 0.75), Vector2(0.2, 0.82), Vector2(0.0, 0.84)], 12)
		# sagging wires to the previous pole
		if not prev.is_empty():
			for k in 3:
				_wire(prev[k], ins[k], 0.9)
		prev = ins


func _wire(a: Vector3, b: Vector3, sag: float) -> void:
	var n: int = 10
	var last: Vector3 = a
	for i in range(1, n + 1):
		var t: float = float(i) / float(n)
		var p: Vector3 = a.lerp(b, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
		geo.cyl("wire", last, p, 0.012, 0.012, 3, false, false)
		last = p


## The grey shed behind a little picket fence; its door faces `yaw`. A hole in its floor leads home.
func _shed(p2: Vector2, yaw: float) -> void:
	var o: Vector3 = W(p2.x, p2.y)
	var b := Basis(Vector3.UP, yaw)
	var L := func(v: Vector3) -> Vector3: return o + b * v
	var sw: float = 3.6
	var sd: float = 3.0
	var wh: float = 2.4
	var fy: float = 0.25
	geo.rbox("concrete_plain", L.call(Vector3(0, fy * 0.5 - 0.2, -sd * 0.5)), Vector3(sw + 0.3, fy + 0.4, sd + 0.3), yaw, 0.04, true, false)
	geo.box("boards_dark", L.call(Vector3(0, fy + 0.01, -sd * 0.5)), Vector3(sw - 0.2, 0.02, sd - 0.2), yaw, false)
	var th: float = 0.1
	# walls (door in the front wall)
	var dw: float = 1.0
	var dh: float = 1.95
	geo.box("boards", L.call(Vector3(0, fy + wh * 0.5, -sd + th * 0.5)), Vector3(sw, wh, th), yaw, true, true)
	for sx in [-1.0, 1.0]:
		geo.box("boards", L.call(Vector3(sx * (sw * 0.5 - th * 0.5), fy + wh * 0.5, -sd * 0.5)), Vector3(th, wh, sd), yaw, true, true)
		var seg_w: float = (sw - dw) * 0.5
		geo.box("boards", L.call(Vector3(sx * (dw * 0.5 + seg_w * 0.5), fy + wh * 0.5, -th * 0.5)), Vector3(seg_w, wh, th), yaw, true, true)
	geo.box("boards", L.call(Vector3(0, fy + dh + (wh - dh) * 0.5, -th * 0.5)), Vector3(dw, wh - dh, th), yaw, true, true)
	# door frame and the door hanging open
	for sx in [-1.0, 1.0]:
		geo.box("picket", L.call(Vector3(sx * (dw * 0.5 + 0.04), fy + dh * 0.5, 0.01)), Vector3(0.08, dh, 0.12), yaw, false)
	geo.box("picket", L.call(Vector3(0, fy + dh + 0.04, 0.01)), Vector3(dw + 0.16, 0.08, 0.12), yaw, false)
	geo.box("boards_dark", L.call(Vector3(dw * 0.5 + 0.45, fy + dh * 0.5, 0.42)), Vector3(0.05, dh - 0.05, 0.95), yaw + 0.35, true, true)
	# gable roof along the door axis, with a small overhang
	var ov: float = 0.3
	var ry: float = fy + wh
	var rh: float = 1.1
	var hw: float = sw * 0.5 + ov
	for sx in [-1.0, 1.0]:
		var e1: Vector3 = L.call(Vector3(sx * hw, ry - ov * 0.4, ov))
		var e2: Vector3 = L.call(Vector3(sx * hw, ry - ov * 0.4, -sd - ov))
		var r1: Vector3 = L.call(Vector3(0, ry + rh, ov))
		var r2: Vector3 = L.call(Vector3(0, ry + rh, -sd - ov))
		Vortex._dq(geo, "shingle_dark", e1, e2, r2, r1)
		var e1b: Vector3 = e1 + Vector3(0, -0.08, 0)
		var e2b: Vector3 = e2 + Vector3(0, -0.08, 0)
		Vortex._dq(geo, "picket", e1, e1b, e2b, e2)
	for zz in [0.0, -sd]:
		geo.tri("boards", L.call(Vector3(-sw * 0.5, ry, zz + (0.002 if zz == 0.0 else -0.002))), L.call(Vector3(sw * 0.5, ry, zz + (0.002 if zz == 0.0 else -0.002))), L.call(Vector3(0, ry + rh * (sw * 0.5) / hw, zz + (0.002 if zz == 0.0 else -0.002))))
		geo.tri("boards", L.call(Vector3(sw * 0.5, ry, zz)), L.call(Vector3(-sw * 0.5, ry, zz)), L.call(Vector3(0, ry + rh * (sw * 0.5) / hw, zz)))
	var pts := PackedVector3Array()
	for v: Vector3 in [Vector3(-hw, ry - 0.2, ov), Vector3(hw, ry - 0.2, ov), Vector3(-hw, ry - 0.2, -sd - ov), Vector3(hw, ry - 0.2, -sd - ov), Vector3(0, ry + rh, ov), Vector3(0, ry + rh, -sd - ov)]:
		pts.append(L.call(v))
	geo.col_convex(pts)
	# a small four-pane window on one side
	var wv: Vector3 = L.call(Vector3(sw * 0.5 + 0.01, fy + 1.45, -sd * 0.5))
	geo.box("picket", wv, Vector3(0.06, 0.75, 0.85), yaw, false)
	geo.box("glass", wv + b * Vector3(0.02, 0, 0), Vector3(0.04, 0.6, 0.7), yaw, false)
	geo.box("picket", wv + b * Vector3(0.045, 0, 0), Vector3(0.02, 0.6, 0.04), yaw, false)
	geo.box("picket", wv + b * Vector3(0.045, 0, 0), Vector3(0.02, 0.04, 0.7), yaw, false)
	# the hole home, in the middle of the floor
	exit_pos = L.call(Vector3(0, fy + 0.02, -sd * 0.55))
	Vortex.make_hole(self, geo, exit_pos, 0.62, "boards_dark")
	shed_door = L.call(Vector3(0, 0, 1.0))
	# picket fence: a little yard in front of the door, open where the path comes in
	var fence: Array = [Vector3(-3.4, 0, 0.3), Vector3(-3.4, 0, 4.6), Vector3(-0.8, 0, 4.6)]
	_fence(L, fence)
	_fence(L, [Vector3(0.8, 0, 4.6), Vector3(3.4, 0, 4.6), Vector3(3.4, 0, 0.3)])


func _fence(L: Callable, pts: Array) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = L.call(pts[i])
		var e: Vector3 = L.call(pts[i + 1])
		var dir: Vector3 = e - a
		dir.y = 0.0
		var ln: float = dir.length()
		dir /= ln
		var fy: float = atan2(dir.x, dir.z)
		var n: int = int(ln / 0.16)
		for k in n + 1:
			var p: Vector3 = a + dir * (ln * float(k) / float(n))
			var g: float = height(p.x - c.x, p.z - c.z) + c.y
			geo.box("picket", Vector3(p.x, g + 0.45, p.z), Vector3(0.09, 0.9, 0.025), fy + PI * 0.5, false)
			# pointed top
			var side: Vector3 = Vector3(dir.x, 0, dir.z) * 0.045
			geo.tri("picket", Vector3(p.x, g + 0.9, p.z) - side, Vector3(p.x, g + 0.9, p.z) + side, Vector3(p.x, g + 0.98, p.z))
			geo.tri("picket", Vector3(p.x, g + 0.9, p.z) + side, Vector3(p.x, g + 0.9, p.z) - side, Vector3(p.x, g + 0.98, p.z))
		for ry in [0.25, 0.7]:
			var ga: float = height(a.x - c.x, a.z - c.z) + c.y
			var gb: float = height(e.x - c.x, e.z - c.z) + c.y
			var ma: Vector3 = Vector3(a.x, ga + ry, a.z) - Vector3(dir.x, 0, dir.z) * 0.0
			var mb: Vector3 = Vector3(e.x, gb + ry, e.z)
			geo.cyl("picket", ma - Vector3(0, 0, 0) + Vector3(-dir.z, 0, dir.x) * 0.03, mb + Vector3(-dir.z, 0, dir.x) * 0.03, 0.03, 0.03, 4, false, false)
		var mid: Vector3 = (a + e) * 0.5
		geo.col_box(Vector3(mid.x, height(mid.x - c.x, mid.z - c.z) + c.y + 0.45, mid.z), Vector3(0.1, 0.9, ln), fy)
		geo.box("picket", Vector3(a.x, height(a.x - c.x, a.z - c.z) + c.y + 0.5, a.z), Vector3(0.12, 1.0, 0.12), fy, false)
		geo.box("picket", Vector3(e.x, height(e.x - c.x, e.z - c.z) + c.y + 0.5, e.z), Vector3(0.12, 1.0, 0.12), fy, false)


func _bench(p2: Vector2, yaw: float) -> void:
	var o: Vector3 = W(p2.x, p2.y)
	var b := Basis(Vector3.UP, yaw)
	for k in 3:
		geo.rbox("wood", o + b * Vector3(0, 0.45, -0.12 + 0.15 * float(k)), Vector3(1.6, 0.04, 0.12), yaw, 0.015, k == 1, false)
	for k in 2:
		geo.rbox("wood", o + b * Vector3(0, 0.68 + 0.16 * float(k), -0.25), Vector3(1.6, 0.11, 0.035), yaw, 0.012, false, false)
	for sx in [-0.7, 0.7]:
		geo.rbox("metal_black", o + b * Vector3(sx, 0.22, 0.0), Vector3(0.05, 0.44, 0.45), yaw, 0.01, false, false)
		geo.rbox("metal_black", o + b * Vector3(sx, 0.62, -0.26), Vector3(0.05, 0.5, 0.05), yaw, 0.01, false, false)


func _add_sky_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "DreamSun"
	sun.light_color = Color(1.0, 0.98, 0.92)
	sun.light_energy = 1.1
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(35.0), 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.visible = false
	add_child(sun)


func set_active(on: bool) -> void:
	visible = on
	var s: Node = get_node_or_null("DreamSun")
	if s != null:
		(s as DirectionalLight3D).visible = on


## Is the head under the pond's surface?
func underwater(p: Vector3) -> bool:
	return p.y < c.y + WATER_Y and Vector2(p.x - c.x, p.z - c.z).length() < POND_R + 3.0


## The big pale "DREAMCORE" letters that hang in front of you for a few seconds when you arrive.
func show_title(cam: Node3D) -> void:
	if _title == null:
		_title = Label3D.new()
		_title.text = "DREAMCORE"
		_title.font_size = 160
		_title.outline_size = 0
		_title.pixel_size = 0.0022
		_title.modulate = Color(0.95, 0.97, 1.0, 0.0)
		_title.no_depth_test = true
		_title.shaded = false
		_title.double_sided = true
		_title.render_priority = 5
		_title.fixed_size = false
		_title.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if _title.get_parent() != cam:
		if _title.get_parent() != null:
			_title.get_parent().remove_child(_title)
		cam.add_child(_title)
	_title.position = Vector3(0, 0.18, -1.8)
	_title.visible = true
	var tw: Tween = _title.create_tween()
	tw.tween_property(_title, "modulate:a", 0.85, 0.8)
	tw.tween_interval(2.6)
	tw.tween_property(_title, "modulate:a", 0.0, 1.4)
	tw.tween_callback(func() -> void: _title.visible = false)


func hide_title() -> void:
	if _title != null:
		_title.visible = false
