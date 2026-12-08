extends RefCounted
## The golden-hour neighbourhood: a street of two-storey houses, sidewalks, lawns, fenced
## backyards, big leafy trees, a backyard with a tire swing, sprinkler and swing set, utility poles,
## street lamps, parked cars, and a park with a creek and a black-railed footbridge.
## Street runs along X (z = 0). North side houses face +Z (toward the street), south side face -Z.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Houses = preload("res://scripts/world/houses.gd")
const Nature = preload("res://scripts/world/nature.gd")
const BlackHouse = preload("res://scripts/world/black_house.gd")
const Config = preload("res://scripts/config.gd")

const STREET_W := 8.0
const WALK := 0.12            # sidewalk height
const LOT_W := 26.0
const SETBACK := 9.0          # sidewalk edge -> house front
const CREEK_X := 84.0         # creek centre line (runs along z)

var root: Node3D
var geo
var rng := RandomNumberGenerator.new()
var spawn: Vector3 = Vector3.ZERO      # backyard spawn point (feet)
var spawn_yaw: float = 0.0
var spawn_fence_z: float = 0.0          # the spawn yard's back fence line
var sound_spots: Array = []            # [{pos, stream, db}]
var animated: Array = []               # nodes with a sway() method (see props)
var _swings: Array = []
var black = null                       # the enterable black house (BlackHouse)
var no_grass: Array[Rect2] = []        # house footprints, drives and walks (no grass tufts there)


func build(parent: Node3D) -> void:
	rng.seed = 20261208
	root = Node3D.new()
	root.name = "Neighbourhood"
	parent.add_child(root)
	geo = Geo.new(root)
	geo.far_hide = 105.0
	Mats.build(geo)
	_ground()
	_street()
	var lots: Array = [-78.0, -52.0, -26.0, 0.0, 26.0, 52.0]
	var sidings: Array = ["siding_white", "siding_yellow", "siding_blue", "siding_sage", "siding_beige", "siding_white", "siding_blue", "siding_red", "siding_white", "siding_sage", "siding_yellow", "siding_beige"]
	var doors: Array = ["door_red", "door_navy", "door_green"]
	var k: int = 0
	for side in [-1, 1]:
		for x: float in lots:
			var front_z: float = float(side) * (STREET_W * 0.5 + 3.0 + SETBACK)
			var yaw: float = 0.0 if side < 0 else PI
			var is_spawn: bool = side < 0 and x == 0.0
			_lot(x, front_z, yaw, side, sidings[k % sidings.size()], k, doors[k % 3], is_spawn)
			k += 1
	if black != null:
		for l: Dictionary in black.lights:
			var o := OmniLight3D.new()
			o.position = l["pos"]
			o.light_color = l["color"]
			o.light_energy = l["energy"]
			o.omni_range = l["range"]
			o.omni_attenuation = 1.5
			root.add_child(o)
		black.make_portal(root, geo.mats)
		sound_spots.append({"pos": black.portal_pos, "stream": "portal_hum", "db": -8.0, "pitch": 1.5, "range": 9.0})
	_park()
	_poles_and_lamps()
	_edge_trees()
	geo.commit(root)
	_grass()


# ------------------------------------------------------------------ ground

func _ground() -> void:
	var z0: float = -140.0
	var z1: float = 140.0
	# lawn west of the creek and east of it (y = 0); the creek channel dips between
	var cx0: float = CREEK_X - 3.5
	var cx1: float = CREEK_X + 3.5
	geo.quad("grass", Vector3(-140, 0, z1), Vector3(cx0, 0, z1), Vector3(cx0, 0, z0), Vector3(-140, 0, z0))
	geo.quad("grass", Vector3(cx1, 0, z1), Vector3(140, 0, z1), Vector3(140, 0, z0), Vector3(cx1, 0, z0))
	geo.col_box(Vector3((-140 + cx0) * 0.5, -1.0, 0), Vector3(cx0 + 140, 2.0, z1 - z0))
	geo.col_box(Vector3((cx1 + 140) * 0.5, -1.0, 0), Vector3(140 - cx1, 2.0, z1 - z0))
	# creek banks and bed
	var bed: float = -1.4
	geo.quad("dirt", Vector3(cx0, 0, z1), Vector3(cx0 + 2.2, bed, z1), Vector3(cx0 + 2.2, bed, z0), Vector3(cx0, 0, z0))
	geo.quad("dirt", Vector3(cx1 - 2.2, bed, z1), Vector3(cx1, 0, z1), Vector3(cx1, 0, z0), Vector3(cx1 - 2.2, bed, z0))
	geo.quad("dirt", Vector3(cx0 + 2.2, bed, z1), Vector3(cx1 - 2.2, bed, z1), Vector3(cx1 - 2.2, bed, z0), Vector3(cx0 + 2.2, bed, z0))
	geo.quad("water", Vector3(cx0 + 0.9, -0.85, z1), Vector3(cx1 - 0.9, -0.85, z1), Vector3(cx1 - 0.9, -0.85, z0), Vector3(cx0 + 0.9, -0.85, z0))
	geo.col_box(Vector3(CREEK_X, bed - 1.0, 0), Vector3(cx1 - cx0, 2.0, z1 - z0))
	for s in [-1.0, 1.0]:
		var top_x: float = cx0 if s < 0 else cx1
		var bot_x: float = top_x - s * 2.2
		var pts := PackedVector3Array()
		for z in [z0, z1]:
			pts.append(Vector3(top_x, 0, z))
			pts.append(Vector3(bot_x, bed, z))
			pts.append(Vector3(top_x, bed, z))
			pts.append(Vector3(top_x + s * 0.5, bed, z))
			pts.append(Vector3(top_x + s * 0.5, 0, z))
		geo.col_convex(pts)
	for i in 8:
		sound_spots.append({"pos": Vector3(CREEK_X, -0.8, -105.0 + 30.0 * float(i)), "stream": "creek", "db": -6.0})
	# rocks along the creek
	for i in 40:
		var z: float = rng.randf_range(-130, 130)
		var x: float = CREEK_X + rng.randf_range(-2.4, 2.4)
		var s: float = rng.randf_range(0.25, 0.6)
		var y: float = -0.95 if absf(x - CREEK_X) < 1.4 else -0.5
		Nature.blob(geo, "rock", Vector3(x, y, z), Vector3(s, s * 0.6, s * 0.9), rng, Vector3(x, y - 1.0, z))


func _street() -> void:
	var x0: float = -140.0
	var x1: float = CREEK_X - 3.5
	var hw: float = STREET_W * 0.5
	geo.quad("asphalt", Vector3(x0, 0.02, hw), Vector3(x1, 0.02, hw), Vector3(x1, 0.02, -hw), Vector3(x0, 0.02, -hw))
	# sidewalks with a curb on both sides (3 m wide incl. a grass strip-free walk)
	for s in [-1.0, 1.0]:
		var zc: float = s * (hw + 1.5)
		geo.box("concrete", Vector3((x0 + x1) * 0.5, WALK * 0.5, zc), Vector3(x1 - x0, WALK, 3.0))
	# a few speed-worn patches: darker asphalt quads
	for i in 10:
		var px: float = rng.randf_range(x0 + 10, x1 - 10)
		var pz: float = rng.randf_range(-hw + 0.6, hw - 0.6)
		var w: float = rng.randf_range(1.5, 4.0)
		geo.quad("asphalt", Vector3(px - w, 0.025, pz + 0.6), Vector3(px + w, 0.025, pz + 0.6), Vector3(px + w, 0.025, pz - 0.6), Vector3(px - w, 0.025, pz - 0.6))


# -------------------------------------------------------------------- lots

func _lot(x: float, front_z: float, yaw: float, side: int, siding: String, k: int, door_mat: String, is_spawn: bool) -> void:
	var walk_edge: float = float(side) * (STREET_W * 0.5 + 3.0)
	var h := Houses.new(geo, Vector3(x - 2.0, 0, front_z), yaw)
	var w: float = 11.0 + rng.randf_range(-1.0, 1.5)
	var d: float = 9.5 + rng.randf_range(-0.5, 1.0)
	var garage: int = [1, -1, 0, 1, -1, 1][k % 6]
	if is_spawn:
		garage = 1
	var roof: String = "shingle_dark" if k % 3 != 1 else "shingle_brown"
	var res: Dictionary = {}
	var door_w: Vector3
	if side < 0 and x == -26.0:
		# the black house you can walk into
		black = BlackHouse.new()
		black.build(geo, Vector3(x - 2.0, 0, front_z), yaw)
		w = BlackHouse.W
		d = BlackHouse.D
		door_w = h.L(Vector3(BlackHouse.DOOR_X, 0, 0))
	else:
		res = h.build(w, d, siding, roof, door_mat, garage, k % 2 == 0 or is_spawn, [1, -1, 1, 0, -1, 1][k % 6], rng, is_spawn or k % 4 == 2)
		door_w = h.L(Vector3(w * 0.24, 0, 0))
	var c1: Vector3 = h.L(Vector3(-w * 0.5 - 6.6, 0, -d - 5.0))
	var c2: Vector3 = h.L(Vector3(w * 0.5 + 6.6, 0, 3.0))
	no_grass.append(Rect2(Vector2(minf(c1.x, c2.x), minf(c1.z, c2.z)), Vector2(absf(c2.x - c1.x), absf(c2.z - c1.z))))
	no_grass.append(Rect2(Vector2(door_w.x - 0.9, minf(walk_edge, door_w.z)), Vector2(1.8, absf(walk_edge - door_w.z))))
	# front walk from sidewalk to the porch, driveway to the garage
	var a: float = minf(walk_edge, door_w.z)
	var b2: float = maxf(walk_edge, door_w.z)
	geo.quad("concrete", Vector3(door_w.x - 0.7, 0.03, b2), Vector3(door_w.x + 0.7, 0.03, b2), Vector3(door_w.x + 0.7, 0.03, a), Vector3(door_w.x - 0.7, 0.03, a))
	if res.has("garage_x"):
		var gw: Vector3 = h.L(Vector3(res["garage_x"], 0, 0))
		var a2: float = minf(walk_edge, gw.z)
		var b3: float = maxf(walk_edge, gw.z)
		geo.quad("concrete_plain", Vector3(gw.x - 2.6, 0.03, b3), Vector3(gw.x + 2.6, 0.03, b3), Vector3(gw.x + 2.6, 0.03, a2), Vector3(gw.x - 2.6, 0.03, a2))
		if k % 4 == 1:
			_car(Vector3(gw.x, 0.03, (gw.z + walk_edge) * 0.5), 0.0, ["car_red", "car_blue", "car_white"][k % 3])
	# mailbox at the curb
	var mb := Vector3(x + 6.0, 0, walk_edge + float(side) * 0.0)
	geo.box("wood", mb + Vector3(0, 0.55, float(-side) * 0.3), Vector3(0.1, 1.1, 0.1), 0.0, false)
	geo.rbox("metal_black", mb + Vector3(0, 1.2, float(-side) * 0.3), Vector3(0.25, 0.25, 0.5), 0.0, 0.08, true, true)
	# front lawn tree + bushes
	if k % 3 != 2:
		Nature.tree(geo, Vector3(x + 8.5 + rng.randf_range(-1, 1), 0, (walk_edge + front_z) * 0.5 + rng.randf_range(-1, 1)), rng.randf_range(0.85, 1.15), rng, "leaves" if k % 2 == 0 else "leaves_b")
	for i in 5:
		if black != null and side < 0 and x == -26.0 and i >= 3:
			continue      # keep the black house's porch clear
		var bx: float = x - 2.0 - w * 0.4 + float(i) * w * 0.15
		Nature.bush(geo, h.L(Vector3(bx - (x - 2.0), 0, 0.9)), rng.randf_range(0.55, 0.8), rng)
	# backyard: fenced on the back and sides
	var back_z: float = front_z + float(side) * (d + 18.0)
	var fx0: float = x - LOT_W * 0.5 + 0.3
	var fx1: float = x + LOT_W * 0.5 - 0.3
	var house_back: float = front_z + float(side) * d
	_fence(Vector2(fx0, back_z), Vector2(fx1, back_z), 1.8)
	_fence(Vector2(fx0, house_back), Vector2(fx0, back_z), 1.8)
	if x == 52.0:
		_fence(Vector2(fx1, house_back), Vector2(fx1, back_z), 1.8)
	# back yard tree
	var bt := Vector3(x + rng.randf_range(-6, 6), 0, (house_back + back_z) * 0.5 + rng.randf_range(-3, 3))
	if is_spawn:
		_spawn_yard(x, house_back, back_z)
	elif k % 2 == 1:
		Nature.tree(geo, bt, rng.randf_range(1.0, 1.25), rng, "leaves")
	elif k % 4 == 0:
		_trampoline(bt)


func _fence(a: Vector2, b: Vector2, h: float) -> void:
	var len: float = a.distance_to(b)
	var dir: Vector2 = (b - a) / len
	var yaw: float = atan2(dir.x, dir.y) + PI * 0.5
	var n: int = maxi(1, int(ceil(len / 2.4)))
	for i in n:
		var p0: Vector2 = a + dir * (len * float(i) / float(n))
		var p1: Vector2 = a + dir * (len * float(i + 1) / float(n))
		var mid: Vector2 = (p0 + p1) * 0.5
		geo.box("wood", Vector3(mid.x, h * 0.5 + 0.02, mid.y), Vector3(p0.distance_to(p1), h, 0.05), yaw, true)
		geo.box("wood_dark", Vector3(p0.x, h * 0.5 + 0.05, p0.y), Vector3(0.12, h + 0.1, 0.12), yaw, false)
		geo.box("wood_dark", Vector3(mid.x, h - 0.05, mid.y), Vector3(p0.distance_to(p1), 0.08, 0.1), yaw, false)
	geo.box("wood_dark", Vector3(b.x, h * 0.5 + 0.05, b.y), Vector3(0.12, h + 0.1, 0.12), yaw, false)


func _picket(a: Vector2, b: Vector2) -> void:
	var len: float = a.distance_to(b)
	var dir: Vector2 = (b - a) / len
	var yaw: float = atan2(dir.x, dir.y) + PI * 0.5
	var n: int = int(len / 0.16)
	for i in n:
		var p: Vector2 = a + dir * (len * float(i) / float(n))
		geo.box("trim", Vector3(p.x, 0.45, p.y), Vector3(0.08, 0.9, 0.025), yaw, false)
	geo.box("trim", Vector3((a.x + b.x) * 0.5, 0.65, (a.y + b.y) * 0.5), Vector3(len, 0.07, 0.04), yaw, true)
	geo.box("trim", Vector3((a.x + b.x) * 0.5, 0.25, (a.y + b.y) * 0.5), Vector3(len, 0.07, 0.04), yaw, false)


## The yard you arrive in: a big tree with a tire swing, a sprinkler on the lawn and a swing set.
func _spawn_yard(x: float, house_back: float, back_z: float) -> void:
	var tree_p := Vector3(x + 6.5, 0, back_z + 6.0)
	var tips: Array = Nature.tree(geo, tree_p, 1.35, rng, "leaves")
	# tire swing from the most horizontal branch tip pointing into the yard
	var best: Vector3 = tips[0]
	for t: Vector3 in tips:
		if t.z > best.z and t.y < tree_p.y + 9.0:
			best = t
	var hang: Vector3 = tree_p.lerp(best, 0.6)
	hang.y = minf(hang.y, tree_p.y + 5.2)
	geo.cyl("bark", tree_p + Vector3(0, 3.6, 0), hang + Vector3(0, 0.1, 0), 0.16, 0.12, 6, false, true)
	animated.append({"kind": "tire", "pos": hang})
	# sprinkler
	animated.append({"kind": "sprinkler", "pos": Vector3(x - 3.0, 0.0, (house_back + back_z) * 0.5 + 1.0)})
	sound_spots.append({"pos": Vector3(x - 3.0, 0.3, (house_back + back_z) * 0.5 + 1.0), "stream": "sprinkler", "db": -10.0})
	# swing set
	_swing_set(Vector3(x - 7.0, 0, back_z + 4.5))
	spawn = Vector3(x + 1.0, 0.0, (house_back + back_z) * 0.5 + 2.5)
	spawn_fence_z = back_z
	spawn_yaw = -PI * 0.25


func _swing_set(c: Vector3) -> void:
	var w: float = 3.6
	var h: float = 2.4
	for sx in [-w * 0.5, w * 0.5]:
		var top := c + Vector3(sx, h, 0)
		for sz in [-0.9, 0.9]:
			geo.cyl("metal_blue", c + Vector3(sx, 0, sz), top, 0.05, 0.05, 8, false, true)
	geo.cyl("metal_blue", c + Vector3(-w * 0.5 - 0.1, h, 0), c + Vector3(w * 0.5 + 0.1, h, 0), 0.06, 0.06, 8, true, true)
	for sx in [-0.8, 0.8]:
		animated.append({"kind": "swing", "pos": c + Vector3(sx, h, 0)})


func _trampoline(c: Vector3) -> void:
	geo.cyl("rubber", c + Vector3(0, 0.75, 0), c + Vector3(0, 0.8, 0), 1.8, 1.8, 20, true, false)
	geo.col_box(c + Vector3(0, 0.7, 0), Vector3(3.0, 0.2, 3.0))
	geo.cyl("metal_blue", c + Vector3(0, 0.8, 0), c + Vector3(0, 0.85, 0), 1.95, 1.95, 20, false, false)
	for i in 6:
		var a: float = TAU * float(i) / 6.0
		geo.cyl("metal_grey", c + Vector3(cos(a) * 1.85, 0, sin(a) * 1.85), c + Vector3(cos(a) * 1.85, 0.8, sin(a) * 1.85), 0.03, 0.03, 6, false, false)


func _car(p: Vector3, yaw: float, mat: String) -> void:
	var b := Basis(Vector3.UP, yaw)
	geo.rbox(mat, p + Vector3(0, 0.72, 0), Vector3(1.8, 0.7, 4.3), yaw, 0.16, true, false)
	geo.rbox(mat, p + b * Vector3(0, 1.3, -0.2), Vector3(1.6, 0.55, 2.2), yaw, 0.14, true, false)
	geo.rbox("glass", p + b * Vector3(0, 1.32, -0.2), Vector3(1.63, 0.42, 2.0), yaw, 0.12, false, false)
	geo.box("metal_grey", p + b * Vector3(0, 0.45, 2.15), Vector3(1.8, 0.18, 0.1), yaw, false)
	geo.box("metal_grey", p + b * Vector3(0, 0.45, -2.15), Vector3(1.8, 0.18, 0.1), yaw, false)
	for wx in [-0.85, 0.85]:
		for wz in [-1.35, 1.35]:
			var wc: Vector3 = p + b * Vector3(wx, 0.36, wz)
			geo.cyl("rubber", wc - b * Vector3(0.12, 0, 0), wc + b * Vector3(0.12, 0, 0), 0.36, 0.36, 12, true, false)


# -------------------------------------------------------------------- park

func _park() -> void:
	# path from the street end across the footbridge into the park
	var x0: float = CREEK_X - 3.5
	geo.box("concrete", Vector3(x0 - 2.0, WALK * 0.5, 0), Vector3(4.0, WALK, 3.0))
	geo.box("concrete", Vector3(CREEK_X + 3.5 + 12.0, WALK * 0.5, 0), Vector3(24.0, WALK, 3.0))
	# footbridge deck
	var span: float = 7.0
	geo.box("concrete_plain", Vector3(CREEK_X, 0.06, 0), Vector3(span + 0.6, 0.35, 3.0))
	geo.box("concrete_plain", Vector3(CREEK_X, -0.25, 0), Vector3(span, 0.3, 2.6), 0.0, false)
	# black metal railings with vertical bars
	for s in [-1.0, 1.0]:
		var z: float = s * 1.42
		geo.box("metal_black", Vector3(CREEK_X, 1.15, z), Vector3(span + 0.5, 0.06, 0.06), 0.0, true)
		geo.box("metal_black", Vector3(CREEK_X, 0.32, z), Vector3(span + 0.5, 0.05, 0.05), 0.0, false)
		var n: int = int(span / 0.14)
		for i in n + 1:
			var x: float = CREEK_X - span * 0.5 + span * float(i) / float(n)
			geo.box("metal_black", Vector3(x, 0.72, z), Vector3(0.025, 0.8, 0.025), 0.0, false)
		for px in [-span * 0.5 - 0.25, 0.0, span * 0.5 + 0.25]:
			geo.box("metal_black", Vector3(CREEK_X + px, 0.62, z), Vector3(0.08, 1.15, 0.08), 0.0, true)
	# benches and park trees
	for p: Vector3 in [Vector3(100, 0, 5.5), Vector3(108, 0, -5.5)]:
		geo.box("wood", p + Vector3(0, 0.45, 0), Vector3(1.8, 0.08, 0.5))
		geo.box("wood", p + Vector3(0, 0.8, -0.25), Vector3(1.8, 0.4, 0.06), 0.0, false)
		geo.box("metal_black", p + Vector3(-0.8, 0.22, 0), Vector3(0.06, 0.44, 0.45), 0.0, false)
		geo.box("metal_black", p + Vector3(0.8, 0.22, 0), Vector3(0.06, 0.44, 0.45), 0.0, false)
	for i in 26:
		var p := Vector3(rng.randf_range(CREEK_X + 7.0, 112.0), 0, rng.randf_range(-60.0, 60.0))
		if absf(p.z) < 4.0:
			continue
		Nature.tree(geo, p, rng.randf_range(0.9, 1.4), rng, "leaves" if i % 3 else "leaves_b")
	for i in 16:
		var p := Vector3(rng.randf_range(CREEK_X - 14.0, CREEK_X - 5.0), 0, rng.randf_range(-60.0, 60.0))
		if absf(p.z) < 10.0:
			continue
		Nature.tree(geo, p, rng.randf_range(0.9, 1.3), rng)


func _poles_and_lamps() -> void:
	var tops: Array = []
	for i in 9:
		var x: float = -120.0 + float(i) * 25.0
		var p := Vector3(x, 0, STREET_W * 0.5 + 3.3)
		geo.cyl("pole", p, p + Vector3(0, 9.0, 0), 0.16, 0.12, 8, false, true)
		geo.box("pole", p + Vector3(0, 8.4, 0), Vector3(2.4, 0.14, 0.14), 0.0, false)
		for dx in [-1.0, 0.0, 1.0]:
			tops.append(p + Vector3(dx, 8.5, 0))
			geo.cyl("trim", p + Vector3(dx, 8.47, 0), p + Vector3(dx, 8.62, 0), 0.04, 0.04, 6, false, false)
	# sagging wires between neighbouring poles
	for i in tops.size() - 3:
		var a: Vector3 = tops[i]
		var b: Vector3 = tops[i + 3]
		var prev: Vector3 = a
		for s in range(1, 9):
			var t: float = float(s) / 8.0
			var q: Vector3 = a.lerp(b, t) + Vector3(0, -0.9 * 4.0 * t * (1.0 - t), 0)
			geo.cyl("metal_black", prev, q, 0.012, 0.012, 3, false, false)
			prev = q
	# street lamps on the north side
	for i in 6:
		var x: float = -110.0 + float(i) * 36.0
		var p := Vector3(x, 0, -(STREET_W * 0.5 + 0.6))
		geo.cyl("metal_black", p, p + Vector3(0, 5.2, 0), 0.08, 0.06, 8, false, true)
		geo.cyl("metal_black", p + Vector3(0, 5.1, 0), p + Vector3(0, 5.2, 1.3), 0.04, 0.04, 6, false, false)
		geo.box("metal_black", p + Vector3(0, 5.05, 1.4), Vector3(0.35, 0.18, 0.6), 0.0, false)
		geo.box("lamp", p + Vector3(0, 4.95, 1.4), Vector3(0.28, 0.04, 0.5), 0.0, false)
	# fire hydrants
	for x in [-40.0, 14.0, 60.0]:
		var p := Vector3(x, WALK, STREET_W * 0.5 + 0.5)
		geo.cyl("metal_red", p, p + Vector3(0, 0.6, 0), 0.14, 0.12, 10, true, true)
		geo.cyl("metal_red", p + Vector3(-0.2, 0.4, 0), p + Vector3(0.2, 0.4, 0), 0.06, 0.06, 6, true, false)


func _edge_trees() -> void:
	# a ring of trees and pines fading into the haze at the edge of the world
	for i in 70:
		var a: float = TAU * float(i) / 70.0 + rng.randf_range(-0.03, 0.03)
		var r: float = Config.WORLD_RADIUS + rng.randf_range(2.0, 12.0)
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		if absf(p.x - CREEK_X) < 6.0:
			continue
		if i % 3 == 0:
			Nature.pine(geo, p, rng.randf_range(1.1, 1.6), rng)
		else:
			Nature.tree(geo, p, rng.randf_range(1.0, 1.5), rng, "leaves" if i % 2 else "leaves_b", false)
	# trees scattered between the backyards and the edge
	for i in 40:
		var p := Vector3(rng.randf_range(-115, 75), 0, (1.0 if i % 2 else -1.0) * rng.randf_range(52.0, 100.0))
		Nature.tree(geo, p, rng.randf_range(1.0, 1.4), rng, "leaves" if i % 3 else "leaves_b")


# ------------------------------------------------------------------- grass

## Tufts of grass blades over the lawns (instanced, drawn only near you).
func _grass() -> void:
	var tuft := _tuft_mesh()
	var cell: float = 24.0
	var mat: Material = geo.mats["grassblades"]
	var r := RandomNumberGenerator.new()
	r.seed = 99
	for cx in range(-6, 5):
		for cz in range(-6, 6):
			var x0: float = float(cx) * cell
			var z0: float = float(cz) * cell
			var crect := Rect2(Vector2(x0, z0), Vector2(cell, cell))
			var rects: Array[Rect2] = []
			for rc: Rect2 in no_grass:
				if rc.intersects(crect):
					rects.append(rc)
			var xfs: Array[Transform3D] = []
			var n: int = int(cell * cell * 1.8)
			for i in n:
				var p := Vector2(x0 + r.randf() * cell, z0 + r.randf() * cell)
				if p.length() > Config.WORLD_RADIUS + 6.0:
					continue
				if absf(p.y) < STREET_W * 0.5 + 3.2 and p.x < CREEK_X - 3.0:
					continue
				if absf(p.x - CREEK_X) < 4.2 or (absf(p.y) < 2.0 and p.x > CREEK_X - 6.0):
					continue
				var bad: bool = false
				for rc: Rect2 in rects:
					if rc.has_point(p):
						bad = true
						break
				if bad:
					continue
				var s: float = r.randf_range(0.7, 1.3)
				xfs.append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s, s * r.randf_range(0.8, 1.3), s)), Vector3(p.x - x0 - cell * 0.5, 0.0, p.y - z0 - cell * 0.5)))
			if xfs.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = tuft
			mm.instance_count = xfs.size()
			for i in xfs.size():
				mm.set_instance_transform(i, xfs[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.position = Vector3(x0 + cell * 0.5, 0, z0 + cell * 0.5)
			mmi.visibility_range_end = 26.0
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)


func _tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = 0.17
	var hgt: float = 0.17
	for k in 3:
		var a: float = PI * float(k) / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * w
		var n := Vector3(-sin(a), 0.6, cos(a)).normalized()
		var q := [[-d, Vector2(0, 1), 0.8], [d, Vector2(1, 1), 0.8], [d + Vector3(0, hgt, 0), Vector2(1, 0), 1.05], [-d + Vector3(0, hgt, 0), Vector2(0, 0), 1.05]]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP * 0.7 + n * 0.3)
			st.set_color(Color(q[i][2], q[i][2], q[i][2]))
			st.set_uv(q[i][1])
			st.add_vertex(q[i][0])
	return st.commit()
