extends Node3D
## Dreamcore: you surface in a clear pond in the middle of soft, bright green rolling hills under
## a saturated blue sky full of round cartoon clouds. Worn dirt paths wander off over the hills to
## an old water tower, a line of wooden telephone poles with sagging wires, and five tall, empty
## houses far apart. Nobody is here. A music box plays from nowhere.
## Each house has one big eye on it (on the roof, a side, the front or the back). Touch an eye and
## it turns red. When all five are red, the iron gate on the north hill swings open; behind it a
## swirling hole takes you back home.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Vortex = preload("res://scripts/world/vortex.gd")
const Rope = preload("res://scripts/world/rope.gd")

const SIZE := 800.0           # terrain square (metres)
const CELL := 5.0             # render grid (collision is every 2.5 m)
const COL_STEP := 2.5
const EDGE_R := 320.0         # the ring of tall hills that hides the end of the world starts here
const HOUSE_R := 190.0        # the five houses stand evenly round the pond at this distance
signal dark_started
signal dark_ended
signal caught

const POND_R := 10.0
# The lights-out: 90 s after the first eye goes red the lights go out for 20 s and a huge thing
# hunts you. Only the pond is safe.
const DARK_DELAY := 90.0
const DARK_TIME := 20.0
const MONSTER_HEIGHT := 9.0       # metres (the model is scaled to this)
const MONSTER_SPEED := 6.8        # you can just outrun it (7.5 flat out)
const MONSTER_CATCH := 6.0
const EYE_W := 1.1             # eye size (metres)
const EYE_H := 0.74
const WATER_Y := 0.0
# where the five houses stand (local x, z) and which side of each its eye is on
const HOUSE_SIDES: Array = ["roof", "side", "front", "back", "other side"]
const HOUSE_ANGLES: Array = [36.0, 108.0, 180.0, 252.0, 324.0]   # degrees round the pond (0 = toward the slide)
const TOWER_AT := Vector2(-70.0, -98.0)
const GATE_AT := Vector2(160.0, -222.0)
const SLIDE_X := 0.0          # where the purple slide comes out (local x)
const SLIDE_WALL_Z := 325.0   # ...through a stone wall facing the pond at this local z
var flat_spots: Array = []     # [x, z, radius, height] flattened ground (houses, tower, gate)
var hills: Array = []          # [x, z, height, radius]
var fence_runs: Array = []
const BINS := 10
var _bins: Array = []
var _hdata := PackedFloat32Array()   # ground heights every 2 m (what the collision uses)
var _hm: int = 0

var c: Vector3                # origin (world)
var spawn: Vector3            # pond floor, where you surface from
var exit_pos: Vector3         # the hole behind the gate (world)
var gate_pos: Vector3         # just outside the gate (world)
var houses: Array = []        # [{pos, yaw}]
var eyes: Array = []          # [{pos, normal, mat, light, red}]
var gate_open: bool = false
var _leaves: Array = []       # the two gate leaves (pivots)
var _tally: Array = []        # the five little eyes over the gate
var _sfx: AudioStreamPlayer3D
var _touch_sfx: AudioStreamPlayer
var tower_pos: Vector3
var geo
var _paths: Array = []        # polylines of Vector2 (local x, z)
var _rng := RandomNumberGenerator.new()
var dark: bool = false
var ropes: Array = []
var _count_t: float = -1.0
var _dark_t: float = 0.0
var _dark_done: bool = false
var _monster: Node3D
var _manim: AnimationPlayer
var _msteps: AudioStreamPlayer3D
var _mvoice: AudioStreamPlayer3D
var _anim_acc: float = 0.0
var _mcaught_t: float = 0.0
var _terrain_mat: ShaderMaterial


func W(x: float, z: float, up: float = 0.0) -> Vector3:
	return c + Vector3(x, height(x, z) + up, z)


func build(_parent: Node3D, center: Vector3) -> void:
	c = center
	_rng.seed = 4242
	_layout()
	geo = Geo.new(self)
	Mats.build(geo)
	geo.far_hide = 0.0
	_terrain()
	_pond()
	_path_ribbons()
	tower_pos = W(TOWER_AT.x, TOWER_AT.y)
	_water_tower(tower_pos)
	_poles()
	_houses()
	_fences()
	_gate(GATE_AT)
	_slide_wall()
	_bench(Vector2(-6.5, 12.5), deg_to_rad(200.0))
	geo.commit(self, true)
	spawn = c + Vector3(1.8, height(1.8, 8.6), 8.6)      # ankle-deep at the edge of the pond
	_add_sky_light()


# ------------------------------------------------------------------ layout

func house_at(k: int) -> Vector2:
	var a: float = deg_to_rad(float(HOUSE_ANGLES[k]))
	return Vector2(sin(a), cos(a)) * HOUSE_R


## Where everything goes: random rolling hills (kept off the pond, houses, paths' ends), the flat
## spots, the dirt paths from the pond out to every house, the tower and the gate.
func _layout() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 9917
	var keep_clear: Array = [Vector2(0, 0)]
	for k in 5:
		keep_clear.append(house_at(k))
	keep_clear.append(TOWER_AT)
	keep_clear.append(GATE_AT)
	hills.clear()
	var tries: int = 0
	while hills.size() < 55 and tries < 900:
		tries += 1
		var a: float = r.randf() * TAU
		var d: float = sqrt(r.randf()) * (EDGE_R - 10.0)
		var p := Vector2(sin(a), cos(a)) * d
		var rad: float = r.randf_range(16.0, 42.0)
		var ok: bool = p.length() > 28.0 + rad * 0.6
		for q: Vector2 in keep_clear:
			if p.distance_to(q) < rad * 0.7 + 8.0:
				ok = false
		if ok:
			hills.append([p.x, p.y, r.randf_range(4.0, 15.0), rad])
	# bucket the hills on a coarse grid so each height lookup only checks the nearby ones
	_bins.clear()
	_bins.resize(BINS * BINS)
	for i in _bins.size():
		_bins[i] = []
	var cell: float = SIZE / float(BINS)
	for hl: Array in hills:
		var reach: float = float(hl[3]) * 3.0
		for bz in BINS:
			for bx in BINS:
				var x0: float = -SIZE * 0.5 + float(bx) * cell
				var z0: float = -SIZE * 0.5 + float(bz) * cell
				var nx: float = clampf(float(hl[0]), x0, x0 + cell)
				var nz: float = clampf(float(hl[1]), z0, z0 + cell)
				if Vector2(nx - float(hl[0]), nz - float(hl[1])).length() < reach:
					(_bins[bz * BINS + bx] as Array).append(hl)
	flat_spots.clear()
	for k in 5:
		var hp: Vector2 = house_at(k)
		flat_spots.append([hp.x, hp.y, 7.5, 0.0])
	flat_spots.append([TOWER_AT.x, TOWER_AT.y, 7.0, 0.0])
	flat_spots.append([GATE_AT.x, GATE_AT.y, 8.5, 0.0])
	for fs: Array in flat_spots:
		fs[3] = _raw(fs[0], fs[1])
	# paths: gently wandering lines from the pond's edge to each place
	_paths.clear()
	var targets: Array = []
	for k in 5:
		targets.append(house_at(k) * ((HOUSE_R - 7.0) / HOUSE_R))
	targets.append(TOWER_AT * 0.88)
	targets.append(GATE_AT * ((GATE_AT.length() - 7.5) / GATE_AT.length()))
	targets.append(Vector2(SLIDE_X, SLIDE_WALL_Z - 6.0))
	for ti in targets.size():
		var t: Vector2 = targets[ti]
		var dir: Vector2 = t.normalized()
		var side := Vector2(-dir.y, dir.x)
		var start: Vector2 = dir * (POND_R + 6.0)
		var n: int = maxi(3, int(start.distance_to(t) / 9.0))
		var pl: Array = []
		for k in n + 1:
			var u: float = float(k) / float(n)
			var wob: float = sin(u * PI) * (5.0 * sin(u * 5.0 + float(ti) * 1.7) + 2.5 * sin(u * 11.0 + float(ti)))
			pl.append(start.lerp(t, u) + side * wob)
		_paths.append(pl)


# ------------------------------------------------------------------ terrain

func _hill(x: float, z: float, cx: float, cz: float, h: float, r: float) -> float:
	var d2: float = ((x - cx) * (x - cx) + (z - cz) * (z - cz)) / (r * r)
	return h * exp(-d2)


## Ground height (local) at x, z. Smooth rolling hills, rising into a ring of tall hills at the
## edge so you never see where the world stops; a round pond in the middle.
func height(x: float, z: float) -> float:
	var h: float = _raw(x, z)
	# flat-ish ground under the houses, the water tower and the gate
	for spot: Array in flat_spots:
		var dx: float = x - float(spot[0])
		var dz: float = z - float(spot[1])
		var lim: float = float(spot[2]) + 7.0
		if dx * dx + dz * dz > lim * lim:
			continue
		var d0: float = sqrt(dx * dx + dz * dz)
		var k: float = clampf(1.0 - (d0 - float(spot[2])) / 7.0, 0.0, 1.0)
		h = lerpf(h, float(spot[3]), smoothstep(0.0, 1.0, k))
	# a steep bank at the north edge: the purple slide bursts out of a stone wall in it
	var bxa: float = absf(x - SLIDE_X)
	if z > SLIDE_WALL_Z + 0.5 and bxa < 19.0:
		var k: float = smoothstep(SLIDE_WALL_Z + 1.0, SLIDE_WALL_Z + 2.6, z) * (1.0 - smoothstep(14.0, 19.0, bxa))
		h = maxf(h, lerpf(h, slide_foot() + 6.5, k))
	var d: float = sqrt(x * x + z * z)
	# the pond: a sandy bowl, a soft shore a little above the water
	var shore: float = maxf(h, 0.35)
	var bowl: float = -2.9 + 2.9 * pow(clampf(d / (POND_R - 1.0), 0.0, 1.0), 1.8)
	return lerpf(minf(bowl, shore), shore, smoothstep(POND_R - 1.5, POND_R + 3.5, d))


## Ground level at the foot of the slide's wall (local).
func slide_foot() -> float:
	return _raw(SLIDE_X, SLIDE_WALL_Z - 2.0)


## World point where the slide's tube ends, flush with the wall, and the way out.
func slide_exit() -> Vector3:
	return c + Vector3(SLIDE_X, slide_foot() + 1.6, SLIDE_WALL_Z - 0.35)


func _slide_wall() -> void:
	var foot: float = slide_foot()
	var z: float = SLIDE_WALL_Z
	var top: float = foot + 6.6
	var w: float = 30.0
	# stone wall with a capping course; buttresses every few metres
	# the wall, built round a square opening the tube comes through
	var oh: float = 1.38
	var oc: float = foot + 1.6
	var x0: float = SLIDE_X - w * 0.5
	var x1: float = SLIDE_X + w * 0.5
	var pieces: Array = [[x0, SLIDE_X - oh, foot - 1.0, top], [SLIDE_X + oh, x1, foot - 1.0, top],
		[SLIDE_X - oh, SLIDE_X + oh, foot - 1.0, oc - oh], [SLIDE_X - oh, SLIDE_X + oh, oc + oh, top]]
	for pc: Array in pieces:
		var cx: float = (float(pc[0]) + float(pc[1])) * 0.5
		var cy: float = (float(pc[2]) + float(pc[3])) * 0.5
		geo.box("concrete_plain", c + Vector3(cx, cy, z + 0.4), Vector3(float(pc[1]) - float(pc[0]), float(pc[3]) - float(pc[2]), 0.8), 0.0, true, true)
	geo.rbox("concrete_plain", c + Vector3(SLIDE_X, top + 0.1, z + 0.35), Vector3(w + 0.3, 0.22, 1.0), 0.0, 0.04, false, false)
	for k in 7:
		var bx: float = SLIDE_X - w * 0.5 + 1.0 + float(k) * (w - 2.0) / 6.0
		if absf(bx - SLIDE_X) < 3.0:
			continue
		geo.rbox("concrete_plain", c + Vector3(bx, (foot - 0.5 + top - 0.8) * 0.5, z - 0.15), Vector3(0.9, top - foot - 0.3, 0.5), 0.0, 0.05, true, false)
	# end walls turning back into the hill
	for sx in [-1.0, 1.0]:
		geo.rbox("concrete_plain", c + Vector3(SLIDE_X + sx * (w * 0.5 - 0.4), (foot - 1.0 + top) * 0.5, z + 3.5), Vector3(0.8, top - foot + 1.0, 6.5), 0.0, 0.06, true, false)


func _bin_of(x: float, z: float) -> int:
	if _bins.is_empty():
		return -1
	var cell: float = SIZE / float(BINS)
	var bx: int = clampi(int((x + SIZE * 0.5) / cell), 0, BINS - 1)
	var bz: int = clampi(int((z + SIZE * 0.5) / cell), 0, BINS - 1)
	return bz * BINS + bx


func _raw(x: float, z: float) -> float:
	var h: float = 1.6 * sin(x * 0.045 + 0.7) * cos(z * 0.038 - 0.3) + 1.2 * sin((x + z) * 0.03 + 1.9) + 0.5 * sin(x * 0.09) * sin(z * 0.075)
	h += 2.2 * sin(x * 0.017 + 2.0) * sin(z * 0.021 + 0.4)
	var bk: int = _bin_of(x, z)
	var list: Array = _bins[bk] if bk >= 0 and bk < _bins.size() else hills
	for hl: Array in list:
		var dx: float = x - float(hl[0])
		var dz: float = z - float(hl[1])
		var rr: float = float(hl[3])
		var d2: float = (dx * dx + dz * dz) / (rr * rr)
		if d2 < 9.0:
			h += float(hl[2]) * exp(-d2)
	var r: float = sqrt(x * x + z * z)
	h += pow(clampf((r - EDGE_R) / 70.0, 0.0, 1.0), 1.6) * 34.0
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
	var half: float = SIZE * 0.5
	var m: int = int(SIZE / COL_STEP) + 1
	var data := PackedFloat32Array()
	data.resize(m * m)
	for iz in m:
		for ix in m:
			data[iz * m + ix] = height(-half + float(ix) * COL_STEP, -half + float(iz) * COL_STEP)
	_hdata = data
	_hm = m
	_terrain_mat = _terrain_material()
	# render mesh: every other collision sample, in 8 x 8 chunks so most of it is culled
	var step: int = int(CELL / COL_STEP)
	var n: int = (m - 1) / step
	var chunks: int = 8
	var per: int = n / chunks
	var H := func(ix: int, iz: int) -> float: return data[clampi(iz, 0, m - 1) * m + clampi(ix, 0, m - 1)]
	for cz in chunks:
		for cx in chunks:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for iz in range(cz * per, cz * per + per + 1):
				for ix in range(cx * per, cx * per + per + 1):
					var gx: int = ix * step
					var gz: int = iz * step
					var nrm := Vector3(H.call(gx - step, gz) - H.call(gx + step, gz), 2.0 * CELL, H.call(gx, gz - step) - H.call(gx, gz + step)).normalized()
					st.set_normal(nrm)
					st.add_vertex(Vector3(-half + float(gx) * COL_STEP, H.call(gx, gz), -half + float(gz) * COL_STEP))
			var w: int = per + 1
			for iz in per:
				for ix in per:
					var i0: int = iz * w + ix
					st.add_index(i0)
					st.add_index(i0 + 1)
					st.add_index(i0 + w)
					st.add_index(i0 + 1)
					st.add_index(i0 + w + 1)
					st.add_index(i0 + w)
			var mi := MeshInstance3D.new()
			mi.name = "Hills_%d_%d" % [cx, cz]
			mi.mesh = st.commit()
			mi.position = c
			mi.material_override = _terrain_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	# collision: a 2 m heightmap (scaled x2, so heights are stored halved)
	var hm := HeightMapShape3D.new()
	hm.map_width = m
	hm.map_depth = m
	var half_data := PackedFloat32Array()
	half_data.resize(m * m)
	for i in m * m:
		half_data[i] = data[i] / COL_STEP
	hm.map_data = half_data
	var cs := CollisionShape3D.new()
	cs.shape = hm
	cs.position = c
	cs.scale = Vector3.ONE * COL_STEP
	geo.body.add_child(cs)


## Height of the drawn hills at local x, z (they are triangles between samples 4 m apart, so they
## can sit a little above or below the smooth hill function).
func mesh_height(x: float, z: float) -> float:
	var half: float = SIZE * 0.5
	var fx: float = (x + half) / CELL
	var fz: float = (z + half) / CELL
	var ix: int = clampi(int(floor(fx)), 0, int(SIZE / CELL) - 1)
	var iz: int = clampi(int(floor(fz)), 0, int(SIZE / CELL) - 1)
	var u: float = clampf(fx - float(ix), 0.0, 1.0)
	var v: float = clampf(fz - float(iz), 0.0, 1.0)
	var st: int = int(CELL / COL_STEP)
	var H := func(a: int, b: int) -> float: return _hdata[(b * st) * _hm + a * st]
	var h00: float = H.call(ix, iz)
	var h10: float = H.call(ix + 1, iz)
	var h01: float = H.call(ix, iz + 1)
	var h11: float = H.call(ix + 1, iz + 1)
	# same split as the mesh: (i0, i1, i2) and (i1, i3, i2)
	if u + v <= 1.0:
		return h00 + (h10 - h00) * u + (h01 - h00) * v
	return h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)


## The dirt paths: ragged-edged ribbons of dirt laid right on the drawn hills - every point is
## dropped onto the actual triangles of the ground (finely, across the width too), so no part of
## a path floats above the grass or sinks into it.
func _path_ribbons() -> void:
	var cols: int = 4
	for pl: Array in _paths:
		var pts: Array = []
		for i in pl.size() - 1:
			var a: Vector2 = pl[i]
			var b: Vector2 = pl[i + 1]
			var n: int = maxi(1, int(a.distance_to(b) / 0.7))
			for k in n:
				pts.append(a.lerp(b, float(k) / float(n)))
		pts.append(pl[pl.size() - 1])
		var rows: Array = []
		for i in pts.size():
			var p: Vector2 = pts[i]
			var d: Vector2 = ((pts[mini(i + 1, pts.size() - 1)] as Vector2) - (pts[maxi(i - 1, 0)] as Vector2)).normalized()
			var sd := Vector2(-d.y, d.x)
			var w: float = 1.25 + 0.35 * sin(p.x * 1.3 + p.y * 0.7) + 0.25 * sin(p.y * 2.1)
			# taper the very ends so a path fades into the grass instead of stopping square
			var endk: float = minf(1.0, minf(float(i), float(pts.size() - 1 - i)) / 3.0)
			w *= 0.35 + 0.65 * endk
			var row: Array = []
			for k in cols + 1:
				var q: Vector2 = p + sd * w * (float(k) / float(cols) * 2.0 - 1.0)
				row.append(c + Vector3(q.x, mesh_height(q.x, q.y) + 0.07, q.y))
			rows.append(row)
		for i in rows.size() - 1:
			var ra: Array = rows[i]
			var rb: Array = rows[i + 1]
			for k in cols:
				geo.quad("dirt_path", ra[k], ra[k + 1], rb[k + 1], rb[k])
				geo.quad("dirt_path", rb[k], rb[k + 1], ra[k + 1], ra[k])


## Odd lengths of fence standing about on the hills for no reason: white pickets and grey boards,
## some leaning, some with gaps.
func _fences() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 5150
	var avoid: Array = [[Vector2.ZERO, 22.0], [TOWER_AT, 12.0], [GATE_AT, 14.0], [Vector2(SLIDE_X, SLIDE_WALL_Z), 26.0]]
	for k in 5:
		avoid.append([house_at(k), 13.0])
	var made: int = 0
	var tries: int = 0
	while made < 40 and tries < 600:
		tries += 1
		var a: float = r.randf() * TAU
		var d: float = r.randf_range(26.0, EDGE_R - 8.0)
		var p := Vector2(sin(a), cos(a)) * d
		var ok: bool = true
		for av: Array in avoid:
			if p.distance_to(av[0]) < float(av[1]) + 8.0:
				ok = false
		if not ok:
			continue
		var yaw: float = r.randf() * TAU
		var dir := Vector2(sin(yaw), cos(yaw))
		var len1: float = r.randf_range(5.0, 14.0)
		var pts: Array = [p, p + dir * len1]
		if r.randf() < 0.45:
			var turn: float = (PI * 0.5) * (1.0 if r.randf() < 0.5 else -1.0)
			pts.append(pts[1] + dir.rotated(turn) * r.randf_range(3.0, 9.0))
		var world: Array = []
		for q: Vector2 in pts:
			world.append(q)
		if r.randf() < 0.6:
			_fence(func(v: Vector2) -> Vector3: return c + Vector3(v.x, 0.0, v.y), world)
		else:
			_board_fence(world, r)
		fence_runs.append(pts)
		made += 1


## A grey post-and-board fence along pts (local x, z), a few boards missing.
func _board_fence(pts: Array, r: RandomNumberGenerator) -> void:
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ln: float = a.distance_to(b)
		var n: int = maxi(1, int(ln / 2.4))
		var fy: float = atan2(b.x - a.x, b.y - a.y)
		for k in n + 1:
			var p: Vector2 = a.lerp(b, float(k) / float(n))
			geo.rbox("boards_dark", W(p.x, p.y, 0.55), Vector3(0.14, 1.25, 0.14), fy, 0.02, true, false)
		for k in n:
			var p0: Vector2 = a.lerp(b, float(k) / float(n))
			var p1: Vector2 = a.lerp(b, float(k + 1) / float(n))
			var mid: Vector2 = (p0 + p1) * 0.5
			for ry in [0.35, 0.75, 1.1]:
				if r.randf() < 0.12:
					continue                     # a missing board
				var g0: float = height(p0.x, p0.y)
				var g1: float = height(p1.x, p1.y)
				var y: float = (g0 + g1) * 0.5 + ry
				geo.rbox("boards", c + Vector3(mid.x, y, mid.y), Vector3(0.04, 0.16, p0.distance_to(p1) + 0.1), fy, 0.01, false, false)
			geo.col_box(c + Vector3(mid.x, (height(p0.x, p0.y) + height(p1.x, p1.y)) * 0.5 + 0.6, mid.y), Vector3(0.12, 1.2, p0.distance_to(p1)), fy)


func _terrain_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode diffuse_lambert_wrap;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 seg_a[16];
uniform vec3 seg_b[16];
uniform int seg_n = 0;
uniform vec4 seg_c = vec4(0.0, 0.0, 0.0, -1.0);   // bounding sphere of the cut
uniform float seg_r = 1.4;
uniform vec4 pond = vec4(0.0, 0.0, 0.0, 11.5);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// the purple slide runs just under the hill near its way out: no grass inside the tube
	for (int i = 0; i < seg_n && length(wp - seg_c.xyz) < seg_c.w; i++) {
		vec3 ab = seg_b[i] - seg_a[i];
		float t = clamp(dot(wp - seg_a[i], ab) / dot(ab, ab), 0.0, 1.0);
		if (length(wp - (seg_a[i] + ab * t)) < seg_r) discard;
	}
	vec2 q = wp.xz;
	vec3 g = texture(grass_tex, q / 5.0).rgb;
	vec3 big = texture(grass_tex, q / 41.0 + vec2(0.3, 0.7)).rgb;
	g *= mix(0.82, 1.18, smoothstep(0.3, 0.75, big.g * 1.3));
	vec3 d = texture(dirt_tex, q / 3.0).rgb * vec3(1.18, 1.05, 0.92);
	vec3 s = texture(sand_tex, q / 2.5).rgb * vec3(1.45, 1.35, 1.05);
	float edge = texture(grass_tex, q * 0.9).g - 0.45;
	float sand = clamp((pond.w - length(wp.xz - pond.xz)) / 2.5, 0.0, 1.0);
	vec3 col = mix(g, s, smoothstep(0.2, 0.7, sand + edge * 0.3));
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
"""
	m.shader = sh
	m.set_shader_parameter("grass_tex", load("res://textures/dreamgrass.png"))
	m.set_shader_parameter("dirt_tex", load("res://textures/dirt.png"))
	m.set_shader_parameter("sand_tex", load("res://textures/dirt.png"))
	m.set_shader_parameter("pond", Vector4(c.x, c.y, c.z, POND_R + 1.5))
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
			geo.col_capsule(p00, p11, 0.06)       # every bar can be grabbed
			geo.col_capsule(p01, p10, 0.06)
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
		geo.col_capsule(pa + Vector3(0, 1.0, 0), pb, 0.05)
		geo.col_capsule(pa, pa + Vector3(0, 1.0, 0), 0.04)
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
	# the conical roof is solid too (climb right to the top)
	var cone := PackedVector3Array()
	for i in 12:
		var a: float = TAU * float(i) / 12.0
		cone.append(tb + Vector3(cos(a) * 3.0, 3.7, sin(a) * 3.0))
		cone.append(tb + Vector3(cos(a) * 3.0, 3.55, sin(a) * 3.0))
	cone.append(tb + Vector3(0, 5.35, 0))
	geo.col_convex(cone)
	# an eye on the tank, looking toward the pond
	var tn := Vector3(-base.x + c.x, 0, -base.z + c.z).normalized()
	_eye(tb + Vector3(0, 2.0, 0) + tn * 2.93, tn, load("res://textures/dream_eye.png"), 2.93, tb + Vector3(0, 2.0, 0))
	# a climbing rope hanging from the balcony (grab it with grip, pull yourself up)
	var rope = Rope.new()
	rope.name = "TowerRope"
	add_child(rope)
	var rtop: Vector3 = tb + Vector3(3.95, -0.05, 0.0)
	rope.build(rtop, rtop.y - (base.y + 0.7))
	ropes.append(rope)
	geo.cyl("tower_metal", rtop + Vector3(-0.2, 0.0, 0.0), rtop + Vector3(0.05, 0.0, 0.0), 0.04, 0.04, 6, false, false)


func _poles() -> void:
	var prev: Array = []
	var count: int = 37
	for i in count:
		var x: float = -306.0 + float(i) * 17.0
		var z: float = 14.0 + 10.0 * sin(x * 0.013) - 0.04 * x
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


## Five tall cream houses with red tile roofs (models/dreamcore_house.glb), all facing the pond.
## Each gets one eye, on a different side.
func _houses() -> void:
	var scene: PackedScene = load("res://models/dreamcore_house.glb") as PackedScene
	var eye_tex: Texture2D = load("res://textures/dream_eye.png")
	for hk in 5:
		var hp: Vector2 = house_at(hk)
		var x: float = hp.x
		var z: float = hp.y
		var yaw: float = atan2(-x, -z)          # front (+Z) toward the pond
		var base: Vector3 = W(x, z)
		var b := Basis(Vector3.UP, yaw)
		if scene != null:
			var inst: Node3D = scene.instantiate() as Node3D
			add_child(inst)
			inst.global_transform = Transform3D(b, base)
			for m in inst.find_children("*", "MeshInstance3D", true, false):
				(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# solid: a box exactly on the walls (flat, square corners you can pinch and climb), and the
		# roof as its own shape with its real overhang
		geo.col_box(base + b * Vector3(0.0, 2.59, 0.025), Vector3(5.76, 6.18, 9.17), yaw)
		var pts := PackedVector3Array()
		for v: Vector3 in [Vector3(-3.03, 5.5, -4.85), Vector3(3.03, 5.5, -4.85), Vector3(-3.03, 5.5, 4.85), Vector3(3.03, 5.5, 4.85),
				Vector3(-3.03, 5.85, -4.85), Vector3(3.03, 5.85, -4.85), Vector3(-3.03, 5.85, 4.85), Vector3(3.03, 5.85, 4.85),
				Vector3(0, 8.94, -4.85), Vector3(0, 8.94, 4.85), Vector3(0, 5.6, -4.85), Vector3(0, 5.6, 4.85)]:
			pts.append(base + b * v)
		geo.col_convex(pts)
		# the eye
		var where: String = HOUSE_SIDES[hk]
		var lp: Vector3
		var ln: Vector3
		match where:
			"roof":
				ln = Vector3(3.09, 3.03, 0.0).normalized()
				lp = Vector3(1.55, 7.37, -1.6) + ln * 0.04
			"side":
				ln = Vector3(1, 0, 0)
				lp = Vector3(2.93, 3.0, 0.0)
			"front":
				ln = Vector3(0, 0, 1)
				lp = Vector3(0.0, 2.6, 4.66)
			"back":
				ln = Vector3(0, 0, -1)
				lp = Vector3(0.0, 2.6, -4.61)
			_:
				ln = Vector3(-1, 0, 0)
				lp = Vector3(-2.93, 3.0, 0.0)
		_eye(base + b * lp, b * ln, eye_tex)
		houses.append({"pos": base, "yaw": yaw})


## An eye at pos facing n. With curve_r it is wrapped round a vertical cylinder (the tank) whose
## axis passes through axis_c.
func _eye(pos: Vector3, n: Vector3, tex: Texture2D, curve_r: float = 0.0, axis_c: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var curved_mesh: ArrayMesh = null
	if curve_r > 0.0:
		var right: Vector3 = Vector3.UP.cross(n).normalized()
		var span: float = EYE_W / curve_r
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cols: int = 10
		for i in cols:
			for e in [[i, 0], [i + 1, 0], [i + 1, 1], [i, 0], [i + 1, 1], [i, 1]]:
				var u: float = float(e[0]) / float(cols)
				var v: float = float(e[1])
				var ang: float = (u - 0.5) * span
				var dir: Vector3 = n * cos(ang) + right * sin(ang)
				st.set_uv(Vector2(u, 1.0 - v))
				st.set_normal(dir)
				st.add_vertex(axis_c + dir * (curve_r + 0.03) + Vector3.UP * (v - 0.5) * EYE_H)
		curved_mesh = st.commit()
	var q := QuadMesh.new()
	q.size = Vector2(EYE_W, EYE_H)
	mi.mesh = q if curved_mesh == null else curved_mesh
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var up: Vector3 = Vector3.UP - n * n.dot(Vector3.UP)
	if up.length() < 0.1:
		up = Vector3.FORWARD
	up = up.normalized()
	if curved_mesh == null:
		mi.transform = Transform3D(Basis(up.cross(n), up, n), pos)
	add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.1, 0.05)
	l.light_energy = 2.5
	l.omni_range = 6.0
	l.position = pos + n * 0.8
	l.visible = false
	add_child(l)
	eyes.append({"pos": pos, "normal": n, "mat": m, "light": l, "node": mi, "red": false})


## The gate: a ring of tall old stone wall on the north hill with a pair of wrought-iron gates in
## it, facing the pond. Five little eyes over the gate turn red one by one. Inside: the hole home.
func _gate(p2: Vector2) -> void:
	var cen: Vector3 = W(p2.x, p2.y)
	var to_pond := Vector3(-p2.x, 0, -p2.y).normalized()
	var yaw: float = atan2(to_pond.x, to_pond.z)
	var b := Basis(Vector3.UP, yaw)
	var R: float = 5.5
	var wall_h: float = 3.4
	var gap: float = 1.5                       # half width of the opening
	var ga: float = asin(gap / R)
	var segs: int = 28
	for k in segs:
		var a0: float = TAU * float(k) / float(segs)
		var a1: float = TAU * float(k + 1) / float(segs)
		var am: float = (a0 + a1) * 0.5
		# leave the opening where the ring faces the pond (local +Z = angle 0)
		var ad: float = absf(wrapf(am, -PI, PI))
		if ad < ga + 0.06:
			continue
		var lp := Vector3(sin(am) * R, 0, cos(am) * R)
		var wp: Vector3 = cen + b * lp
		var gy: float = minf(height(wp.x - c.x, wp.z - c.z), cen.y - c.y) + c.y
		var len: float = 2.0 * R * sin((a1 - a0) * 0.5) + 0.08
		geo.rbox("rock", Vector3(wp.x, gy + wall_h * 0.5 - 0.4, wp.z), Vector3(len, wall_h + 0.8, 0.6), yaw + am, 0.05, true, false)
		geo.rbox("concrete_plain", Vector3(wp.x, gy + wall_h + 0.45, wp.z), Vector3(len + 0.02, 0.14, 0.75), yaw + am, 0.03, false, false)
	# an unseen lid so the wall cannot just be climbed over
	geo.col_box(cen + Vector3(0, wall_h + 0.9, 0), Vector3(R * 2.0 + 1.0, 0.3, R * 2.0 + 1.0), yaw)
	# pillars with caps and lanterns either side of the opening
	for sx in [-1.0, 1.0]:
		var pp: Vector3 = cen + b * Vector3(sx * (gap + 0.25), 0, R - 0.05)
		geo.rbox("rock", pp + Vector3(0, 1.85, 0), Vector3(0.7, 4.3, 0.7), yaw, 0.05, true, false)
		geo.rbox("concrete_plain", pp + Vector3(0, 4.1, 0), Vector3(0.9, 0.2, 0.9), yaw, 0.04, false, false)
		geo.lathe("concrete_plain", pp + Vector3(0, 4.2, 0), [Vector2(0, 0), Vector2(0.25, 0), Vector2(0.18, 0.3), Vector2(0.0, 0.45)], 10)
	# lintel over the gate, with the five little eyes
	var lint: Vector3 = cen + b * Vector3(0, 3.65, R - 0.05)
	geo.rbox("metal_black", lint, Vector3(gap * 2.0 + 0.2, 0.12, 0.08), yaw, 0.02, false, false)
	geo.rbox("metal_black", lint + Vector3(0, 0.55, 0), Vector3(gap * 2.0 + 0.2, 0.08, 0.08), yaw, 0.02, false, false)
	var tex: Texture2D = load("res://textures/dream_eye.png")
	var ne: int = eyes.size()
	for k in ne:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.42, 0.28) * (5.0 / float(maxi(ne, 5)))
		mi.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.4
		m.albedo_color = Color(0.35, 0.35, 0.35)
		mi.material_override = m
		mi.transform = Transform3D(b, lint + b * Vector3((float(k) - float(ne - 1) * 0.5) * 0.55 * (5.0 / float(maxi(ne, 5))), 0.28, 0.06))
		add_child(mi)
		_tally.append(m)
	# the two iron leaves, hinged on the pillars
	for sx in [-1.0, 1.0]:
		var pv := Node3D.new()
		pv.transform = Transform3D(b, cen + b * Vector3(sx * gap, 0, R - 0.05))
		pv.set_meta("yaw0", yaw)
		add_child(pv)
		var lg = Geo.new(pv)
		Mats.build(lg)
		lg.far_hide = 0.0
		var lw: float = gap - 0.03
		var gy0: float = 0.15
		for yy in [gy0, 1.6, 3.1]:
			lg.box("metal_black", Vector3(-sx * lw * 0.5, yy, 0), Vector3(lw, 0.07, 0.07), 0.0, false, false)
		lg.box("metal_black", Vector3(-sx * 0.04, 1.7, 0), Vector3(0.08, 3.3, 0.08), 0.0, false, false)
		lg.box("metal_black", Vector3(-sx * (lw - 0.04), 1.7, 0), Vector3(0.08, 3.3, 0.08), 0.0, false, false)
		var nb: int = 9
		for k in nb:
			var bx: float = -sx * lw * (float(k) + 0.5) / float(nb)
			lg.cyl("metal_black", Vector3(bx, gy0, 0), Vector3(bx, 3.3, 0), 0.018, 0.018, 5, false, false)
			lg.lathe("metal_black", Vector3(bx, 3.3, 0), [Vector2(0, 0), Vector2(0.04, 0), Vector2(0.0, 0.16)], 5)
			# a curl between the middle and top rails
			lg.lathe("metal_black", Vector3(bx, 2.35, 0), [Vector2(0.0, -0.1), Vector2(0.06, 0.0), Vector2(0.0, 0.1)], 6)
		lg.commit(pv, false)
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(lw, 3.4, 0.12)
		cs.shape = bs
		cs.position = Vector3(-sx * lw * 0.5, 1.7, 0)
		body.add_child(cs)
		pv.add_child(body)
		_leaves.append(pv)
	gate_pos = cen + b * Vector3(0, 0, R + 2.5)
	exit_pos = cen + Vector3(0, 0.02, 0)
	Vortex.make_hole(self, geo, exit_pos, 0.9, "rock")
	_sfx = AudioStreamPlayer3D.new()
	_sfx.stream = load("res://audio/creak.wav")
	_sfx.unit_size = 12.0
	_sfx.position = cen + b * Vector3(0, 2.0, R)
	add_child(_sfx)
	_touch_sfx = AudioStreamPlayer.new()
	_touch_sfx.stream = load("res://audio/tap.wav")
	_touch_sfx.pitch_scale = 0.45
	_touch_sfx.volume_db = 2.0
	add_child(_touch_sfx)


## Close the gate and make every eye normal again (each visit starts fresh).
func reset_eyes() -> void:
	gate_open = false
	_count_t = -1.0
	_dark_done = false
	if dark:
		_end_dark(false)
	for e: Dictionary in eyes:
		e["red"] = false
		(e["mat"] as StandardMaterial3D).albedo_color = Color(1, 1, 1)
		(e["light"] as OmniLight3D).visible = false
	for m: StandardMaterial3D in _tally:
		m.albedo_color = Color(0.35, 0.35, 0.35)
	for k in _leaves.size():
		(_leaves[k] as Node3D).rotation.y = (_leaves[k] as Node3D).get_meta("yaw0", (_leaves[k] as Node3D).rotation.y)


func red_count() -> int:
	var n: int = 0
	for e: Dictionary in eyes:
		if e["red"]:
			n += 1
	return n


func touch_eye(i: int) -> void:
	var e: Dictionary = eyes[i]
	if e["red"]:
		return
	e["red"] = true
	if _count_t < 0.0 and not _dark_done:
		_count_t = 0.0              # the first eye: the clock starts
	(e["mat"] as StandardMaterial3D).albedo_color = Color(1.6, 0.12, 0.08)
	(e["light"] as OmniLight3D).visible = true
	_touch_sfx.play()
	var n: int = red_count()
	for k in _tally.size():
		(_tally[k] as StandardMaterial3D).albedo_color = Color(1.6, 0.12, 0.08) if k < n else Color(0.35, 0.35, 0.35)
	if n == eyes.size():
		open_gate()


func open_gate() -> void:
	if gate_open:
		return
	gate_open = true
	_sfx.play()
	for k in _leaves.size():
		var pv: Node3D = _leaves[k]
		if not pv.has_meta("yaw0"):
			pv.set_meta("yaw0", pv.rotation.y)
		var sx: float = -1.0 if k == 0 else 1.0
		var tw: Tween = pv.create_tween()
		tw.tween_property(pv, "rotation:y", float(pv.get_meta("yaw0")) - sx * deg_to_rad(105.0), 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Hands touching eyes (world positions of both hands).
func check_touch(hands: Array) -> void:
	for i in eyes.size():
		var e: Dictionary = eyes[i]
		if e["red"]:
			continue
		for h: Vector3 in hands:
			var off: Vector3 = h - (e["pos"] as Vector3)
			var along: float = off.dot(e["normal"])
			if along < 0.45 and along > -0.3 and (off - (e["normal"] as Vector3) * along).length() < EYE_W * 0.5 + 0.15:
				touch_eye(i)
				break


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


## Cut the hills open wherever the slide's tube passes through them (segments in world space).
func cut_for_tube(points: Array, r: float) -> void:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	for i in mini(points.size() - 1, 16):
		a.append(points[i])
		b.append(points[i + 1])
	_terrain_mat.set_shader_parameter("seg_a", a)
	_terrain_mat.set_shader_parameter("seg_b", b)
	_terrain_mat.set_shader_parameter("seg_n", a.size())
	_terrain_mat.set_shader_parameter("seg_r", r)
	var cen := Vector3.ZERO
	for q: Vector3 in points:
		cen += q
	cen /= float(maxi(points.size(), 1))
	var rad: float = 0.0
	for q: Vector3 in points:
		rad = maxf(rad, cen.distance_to(q))
	_terrain_mat.set_shader_parameter("seg_c", Vector4(cen.x, cen.y, cen.z, rad + r + 0.5))


# ------------------------------------------------------------------ lights out

## Is the head in the pond (the one safe place in the dark)?
func in_pond(p: Vector3) -> bool:
	return Vector2(p.x - c.x, p.z - c.z).length() < POND_R + 0.6


func _make_monster() -> void:
	var sc: PackedScene = load("res://models/weaver.glb") as PackedScene
	_monster = Node3D.new()
	_monster.name = "Weaver"
	add_child(_monster)
	if sc != null:
		var inst: Node3D = sc.instantiate() as Node3D
		_monster.add_child(inst)
		# scale the model so it stands MONSTER_HEIGHT tall
		var ab := AABB()
		var first: bool = true
		for m in inst.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 20.0
			var a: AABB = mi.transform * mi.get_aabb()
			var n: Node = mi.get_parent()
			while n != null and n != inst:
				if n is Node3D:
					a = (n as Node3D).transform * a
				n = n.get_parent()
			ab = a if first else ab.merge(a)
			first = false
		# the skin is posed by its skeleton, so measure the skeleton (how tall it really stands)
		var top: float = 0.0
		for skn in inst.find_children("*", "Skeleton3D", true, false):
			var sk: Skeleton3D = skn
			for bi in sk.get_bone_count():
				var bp: Vector3 = sk.global_transform * sk.get_bone_global_pose(bi).origin
				top = maxf(top, bp.y - _monster.global_position.y)
		var tall: float = top * 1.12 if top > 0.01 else ab.size.y
		var k: float = MONSTER_HEIGHT / maxf(tall, 0.01)
		inst.scale = Vector3.ONE * k
		var players: Array = inst.find_children("*", "AnimationPlayer", true, false)
		if players.size() > 0:
			_manim = players[0]
			# we step the animation ourselves, less often when it is far away (it was costly)
			_manim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_msteps = AudioStreamPlayer3D.new()
	_msteps.stream = load("res://audio/steps.wav")
	_msteps.pitch_scale = 0.45
	_msteps.unit_size = 25.0
	_msteps.max_db = 6.0
	_msteps.volume_db = 4.0
	_msteps.position = Vector3(0, 1.5, 0)
	_monster.add_child(_msteps)
	# its breathing: silent far off, fading in as it closes on you
	_mvoice = AudioStreamPlayer3D.new()
	var vs: AudioStreamWAV = (load("res://audio/weaver_voice.wav") as AudioStreamWAV).duplicate() as AudioStreamWAV
	vs.loop_mode = AudioStreamWAV.LOOP_FORWARD
	vs.loop_begin = 0
	vs.loop_end = vs.data.size() / 2
	_mvoice.stream = vs
	_mvoice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_mvoice.unit_size = 9.0
	_mvoice.max_distance = 75.0
	_mvoice.volume_db = 6.0
	_mvoice.max_db = 8.0
	_mvoice.position = Vector3(0, 4.0, 0)
	_monster.add_child(_mvoice)
	_monster.visible = false


func _anim(name: String, speed: float = 1.0) -> void:
	if _manim == null or not _manim.has_animation(name):
		return
	if _manim.current_animation != name:
		var a: Animation = _manim.get_animation(name)
		a.loop_mode = Animation.LOOP_NONE if name == "Kill" else Animation.LOOP_LINEAR
		_manim.play(name, 0.25)
	_manim.speed_scale = speed


func _start_dark(head: Vector3, fwd: Vector3) -> void:
	dark = true
	_dark_t = 0.0
	if _monster == null:
		_make_monster()
	# it appears far off behind you, never in the pond
	var back: Vector3 = -Vector3(fwd.x, 0, fwd.z).normalized()
	if back.length() < 0.1:
		back = Vector3.BACK
	var pos: Vector3 = head + back.rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6)) * _rng.randf_range(55.0, 70.0)
	var lp := Vector2(pos.x - c.x, pos.z - c.z)
	if lp.length() > EDGE_R - 20.0:
		lp = lp.normalized() * (EDGE_R - 20.0)
	if lp.length() < POND_R + 30.0:
		lp = lp.normalized() * (POND_R + 30.0) if lp.length() > 0.1 else Vector2(0, POND_R + 30.0)
	_monster.global_position = W(lp.x, lp.y)
	_monster.visible = true
	_mcaught_t = 0.0
	_msteps.play()
	_mvoice.play()
	_anim("Run", 0.55)
	var sun: Node = get_node_or_null("DreamSun")
	if sun != null:
		(sun as DirectionalLight3D).visible = false
	dark_started.emit()


func _end_dark(with_signal: bool = true) -> void:
	dark = false
	_dark_done = true
	if _monster != null:
		_monster.visible = false
		_msteps.stop()
		_mvoice.stop()
	var sun: Node = get_node_or_null("DreamSun")
	if sun != null and visible:
		(sun as DirectionalLight3D).visible = true
	if with_signal:
		dark_ended.emit()


## Called every frame while you are in Dreamcore.
func update_dark(delta: float, head: Vector3, fwd: Vector3) -> void:
	if not dark:
		if _count_t >= 0.0 and not _dark_done:
			_count_t += delta
			if _count_t >= DARK_DELAY:
				_count_t = -1.0
				_start_dark(head, fwd)
		return
	_dark_t += delta
	if _manim != null:
		# animate at full rate up close, a few times a second far away
		_anim_acc += delta
		var dh: float = _monster.global_position.distance_to(head)
		var every: float = 0.0 if dh < 25.0 else (1.0 / 30.0 if dh < 60.0 else 1.0 / 12.0)
		if _anim_acc >= every:
			_manim.advance(_anim_acc)
			_anim_acc = 0.0
	if _dark_t >= DARK_TIME:
		_end_dark()
		return
	if _mcaught_t > 0.0:
		_mcaught_t -= delta          # playing its kill
		return
	var mp: Vector3 = _monster.global_position
	var to := Vector2(head.x - mp.x, head.z - mp.z)
	var dist: float = to.length()
	var target := Vector2(head.x, head.z)
	var safe: bool = in_pond(head)
	if safe:
		# it can't come in the water: it stalks round the shore, watching you
		var from_c := Vector2(mp.x - c.x, mp.z - c.z)
		var shore: float = POND_R + 6.0
		target = Vector2(c.x, c.z) + (from_c.normalized() if from_c.length() > 0.1 else Vector2(1, 0)) * shore
	var mv: Vector2 = target - Vector2(mp.x, mp.z)
	var step: float = MONSTER_SPEED * delta
	if mv.length() > 0.5:
		var np: Vector2 = Vector2(mp.x, mp.z) + mv.normalized() * minf(step, mv.length())
		var lp := np - Vector2(c.x, c.z)
		if lp.length() < POND_R + 4.0:
			lp = lp.normalized() * (POND_R + 4.0)          # never into the water
		_monster.global_position = W(lp.x, lp.y)
		_anim("Run", 0.55)
	else:
		_anim("Idle", 1.0)
	# face you
	var look := Vector2(head.x - _monster.global_position.x, head.z - _monster.global_position.z)
	if look.length() > 0.1:
		var want: float = atan2(look.x, look.y)
		_monster.rotation.y = lerp_angle(_monster.rotation.y, want, 1.0 - exp(-6.0 * delta))
	if not safe and dist < MONSTER_CATCH:
		_mcaught_t = 1.2
		_anim("Kill", 1.0)
		caught.emit()
