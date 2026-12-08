extends Node3D
## Dreamcore: the liminal place at the bottom of the purple slide. Not one big room - a chain of
## pool rooms joined by narrow tiled alleys that bend to the next room:
##   A  pillared turquoise pool (mosaic everywhere, round ceiling lights, planters)
##   -> alley (bends) ->
##   B  a dark room, a red spiral slide dropping into near-black water, a diving ramp
##   -> alley ->
##   C  a bright sky/clouds pool room with a rainbow slide, white tiles, a ladder, a little window
## Eerie music box plays throughout. A plain doorway at the far end leads back to the forest.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Nature = preload("res://scripts/world/nature.gd")

var root: Node3D
var geo
var c: Vector3                       # dreamcore origin (world)
var spawn: Vector3                   # where the slide drops you (world)
var exit_pos: Vector3                # doorway back to the forest (world)
var lights: Array = []               # [{pos,color,energy,range}]
var waters: Array = []               # water quads to animate (handled by shader)
var rng := RandomNumberGenerator.new()

const WALLH := 5.0
const ALLEYH := 3.1
const TH := 0.3


func W(x: float, y: float, z: float) -> Vector3:
	return c + Vector3(x, y, z)


func build(parent: Node3D, center: Vector3) -> void:
	rng.seed = 2048
	c = center
	root = Node3D.new()
	root.name = "Dreamcore"
	parent.add_child(root)
	geo = Geo.new(root)
	Mats.build(geo)
	_room_a()
	_alley_bend()
	_room_b()
	_alley_straight()
	_room_c()
	geo.commit(root)
	_add_lights()
	spawn = W(0, 0.3, -5.0)
	exit_pos = W(16.5, 1.4, 54.5)


# ---------------------------------------------------------------- builders

func floor_q(mat: String, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	geo.quad(mat, W(x0, y, z1), W(x1, y, z1), W(x1, y, z0), W(x0, y, z0))
	geo.col_box(W((x0 + x1) * 0.5, y - 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, 1.0, z1 - z0))


func ceil_q(mat: String, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	geo.quad(mat, W(x0, y, z0), W(x1, y, z0), W(x1, y, z1), W(x0, y, z1))


## A wall running along X at z=zc, from x0..x1, floor fy to top fy+h, with optional door gaps
## (each [center_x, width]).
func wall_x(mat: String, zc: float, x0: float, x1: float, fy: float, h: float, doors: Array = []) -> void:
	var segs: Array = _gaps(x0, x1, doors)
	for sg: Array in segs:
		geo.box(mat, W((sg[0] + sg[1]) * 0.5, fy + h * 0.5, zc), Vector3(sg[1] - sg[0], h, TH), 0.0, true)
	# lintel over each door
	for d: Array in doors:
		if d[2] < fy + h - 0.1:
			geo.box(mat, W(d[0], (d[2] + fy + h) * 0.5, zc), Vector3(d[1], fy + h - d[2], TH), 0.0, false)


func wall_z(mat: String, xc: float, z0: float, z1: float, fy: float, h: float, doors: Array = []) -> void:
	var segs: Array = _gaps(z0, z1, doors)
	for sg: Array in segs:
		geo.box(mat, W(xc, fy + h * 0.5, (sg[0] + sg[1]) * 0.5), Vector3(TH, h, sg[1] - sg[0]), 0.0, true)
	for d: Array in doors:
		if d[2] < fy + h - 0.1:
			geo.box(mat, W(xc, (d[2] + fy + h) * 0.5, d[0]), Vector3(TH, fy + h - d[2], d[1]), 0.0, false)


func _gaps(a: float, b: float, doors: Array) -> Array:
	var cuts: Array = [a]
	for d: Array in doors:
		cuts.append(d[0] - d[1] * 0.5)
		cuts.append(d[0] + d[1] * 0.5)
	cuts.append(b)
	cuts.sort()
	var out: Array = []
	for i in range(0, cuts.size(), 2):
		if i + 1 < cuts.size() and cuts[i + 1] - cuts[i] > 0.05:
			out.append([cuts[i], cuts[i + 1]])
	return out


## Water surface (a quad with the pool shader) - no collision; put a floor under it.
func water(mat: String, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(x1 - x0, z1 - z0)
	m.mesh = q
	m.material_override = geo.mats[mat]
	m.position = W((x0 + x1) * 0.5, y, (z0 + z1) * 0.5)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)


## A sunken pool: deck at y=0 with a rectangular pit, lower floor + pit walls + water.
func pool(x0: float, x1: float, z0: float, z1: float, depth: float, wmat: String, deckmat: String) -> void:
	floor_q(deckmat, x0 - 0.001, x1 + 0.001, z0 - 0.001, z1 + 0.001, -depth)   # pit floor
	for zc in [z0, z1]:
		geo.box("mosaic", W((x0 + x1) * 0.5, -depth * 0.5, zc), Vector3(x1 - x0, depth, 0.1), 0.0, true)
	for xc in [x0, x1]:
		geo.box("mosaic", W(xc, -depth * 0.5, (z0 + z1) * 0.5), Vector3(0.1, depth, z1 - z0), 0.0, true)
	water(wmat, x0, x1, z0, z1, -0.25)


func pillar(x: float, z: float, y0: float, y1: float, r: float) -> void:
	geo.cyl("pillar", W(x, y0, z), W(x, y1, z), r, r, 14, false, false)
	# teal bands near top and bottom
	geo.cyl("pillar_band", W(x, y0 + 0.2, z), W(x, y0 + 0.5, z), r * 1.02, r * 1.02, 14, false, false)
	geo.cyl("pillar_band", W(x, y1 - 0.5, z), W(x, y1 - 0.2, z), r * 1.02, r * 1.02, 14, false, false)
	geo.col_capsule(W(x, y0, z), W(x, y1, z), r)


func planter(x: float, z: float) -> void:
	geo.lathe("planter", W(x, 0.25, z), [Vector2(0.0, 0.0), Vector2(0.42, 0.0), Vector2(0.45, 0.4), Vector2(0.4, 0.4), Vector2(0.4, 0.36), Vector2(0.0, 0.36)], 14, 0.45)
	var pc: Vector3 = W(x, 0.55, z)
	for i in 7:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.3, 1), rng.randf_range(-1, 1)).normalized()
		Nature.card(geo, "leafcard_bush", pc + d * 0.3, 0.7, rng, pc - Vector3(0, 0.4, 0), 0.5)


# ---------------------------------------------------------------- rooms

func _room_a() -> void:
	var s: float = 8.0
	floor_q("mosaic", -s, s, -s, s, 0.0)
	ceil_q("mosaic_ceil", -s, s, -s, s, WALLH)
	wall_x("mosaic", -s, -s, s, 0.0, WALLH)
	wall_x("mosaic", s, -s, s, 0.0, WALLH, [[1.5, 3.0, 2.6]])    # door east to the alley
	wall_z("mosaic", -s, -s, s, 0.0, WALLH)
	wall_z("mosaic", s, -s, s, 0.0, WALLH)
	# shallow water over the whole floor; you wade in it
	water("pool_water", -s + 0.2, s - 0.2, -s + 0.2, s - 0.2, 0.22)
	# pillars in a ring
	for ax in [-4.5, 0.0, 4.5]:
		for az in [-4.5, 0.0, 4.5]:
			if ax == 0.0 and az == 0.0:
				continue
			pillar(ax, az, 0.0, WALLH, 0.35)
	# round ceiling recesses with lights
	for lx in [-4.0, 4.0]:
		for lz in [-4.0, 4.0]:
			geo.cyl("pillar", W(lx, WALLH - 0.4, lz), W(lx, WALLH - 0.02, lz), 0.9, 0.9, 16, false, false)
			lights.append({"pos": W(lx, WALLH - 0.5, lz), "color": Color(0.7, 0.95, 1.0), "energy": 1.1, "range": 7.0})
	# planters
	for pz in [-3.0, 3.0]:
		planter(-1.5, pz)
		planter(2.5, pz)
	lights.append({"pos": W(0, 3.5, 0), "color": Color(0.5, 0.85, 0.9), "energy": 0.8, "range": 10.0})


func _alley_bend() -> void:
	# seg 1 along X: x[8,18], z[-1.5,1.5]
	floor_q("whitetile", 8.0, 18.0, -1.5, 1.5, 0.0)
	ceil_q("ceiltile", 8.0, 18.0, -1.5, 1.5, ALLEYH)
	wall_x("clouds", -1.5, 8.0, 18.0, 0.0, ALLEYH)
	wall_x("clouds", 1.5, 8.0, 15.0, 0.0, ALLEYH)          # gap x[15..18] turns north
	# seg 2 along Z: x[15,18], z[1.5,16]
	floor_q("whitetile", 15.0, 18.0, 1.5, 16.0, 0.0)
	ceil_q("ceiltile", 15.0, 18.0, 1.5, 16.0, ALLEYH)
	wall_z("clouds", 15.0, 1.5, 16.0, 0.0, ALLEYH)
	wall_z("clouds", 18.0, -1.5, 16.0, 0.0, ALLEYH)
	lights.append({"pos": W(12.0, ALLEYH - 0.3, 0.0), "color": Color(1.0, 0.95, 0.85), "energy": 0.7, "range": 5.0})
	lights.append({"pos": W(16.5, ALLEYH - 0.3, 9.0), "color": Color(1.0, 0.95, 0.85), "energy": 0.7, "range": 5.0})


func _room_b() -> void:
	var x0: float = 9.5
	var x1: float = 23.5
	var z0: float = 16.0
	var z1: float = 30.0
	floor_q("whitetile", x0, x1, z0, z1, 0.0)
	ceil_q("ceiltile", x0, x1, z0, z1, WALLH)
	wall_z("mosaic", x0, z0, z1, 0.0, WALLH)
	wall_z("mosaic", x1, z0, z1, 0.0, WALLH)
	wall_x("mosaic", z0, x0, x1, 0.0, WALLH, [[16.5, 3.0, 2.6]])   # door south (from the alley)
	wall_x("mosaic", z1, x0, x1, 0.0, WALLH, [[16.5, 3.0, 2.6]])   # door north (to the next alley)
	# near-black water pool in the middle
	pool(11.0, 22.0, 18.5, 28.0, 1.4, "dark_water", "mosaic")
	# a diving ramp on the west side
	geo.box("whitetile", W(10.6, 0.5, 23.0), Vector3(1.8, 0.2, 2.2), 0.0, true)
	geo.box("whitetile", W(11.8, 0.9, 23.0), Vector3(1.6, 0.2, 1.2), 0.0, true)
	# the red spiral slide dropping from the ceiling into the pool
	_spiral_slide(W(18.5, 0.1, 24.0), 2.4, WALLH - 0.3, 2.2)
	lights.append({"pos": W(16.5, WALLH - 0.6, 24.0), "color": Color(0.85, 0.15, 0.12), "energy": 1.4, "range": 9.0})
	lights.append({"pos": W(12.0, 2.0, 18.0), "color": Color(0.4, 0.1, 0.1), "energy": 0.5, "range": 7.0})


func _alley_straight() -> void:
	floor_q("whitetile", 15.0, 18.0, 30.0, 39.0, 0.0)
	ceil_q("ceiltile", 15.0, 18.0, 30.0, 39.0, ALLEYH)
	wall_z("clouds", 15.0, 30.0, 39.0, 0.0, ALLEYH)
	wall_z("clouds", 18.0, 30.0, 39.0, 0.0, ALLEYH)
	lights.append({"pos": W(16.5, ALLEYH - 0.3, 34.5), "color": Color(1.0, 0.95, 0.85), "energy": 0.7, "range": 5.0})


func _room_c() -> void:
	var x0: float = 8.5
	var x1: float = 24.5
	var z0: float = 39.0
	var z1: float = 53.0
	floor_q("whitetile", x0, x1, z0, z1, 0.0)
	ceil_q("ceiltile", x0, x1, z0, z1, WALLH)
	wall_z("clouds", x0, z0, z1, 0.0, WALLH)
	wall_z("clouds", x1, z0, z1, 0.0, WALLH)
	wall_x("clouds", z0, x0, x1, 0.0, WALLH, [[16.5, 3.0, 2.6]])    # door south (from the alley)
	wall_x("clouds", z1, x0, x1, 0.0, WALLH, [[16.5, 3.2, 2.8]])    # doorway back out (to the forest)
	# a little window on the west wall
	geo.box("glass", W(x0 + 0.16, 2.6, 46.0), Vector3(0.05, 1.1, 1.4), 0.0, false)
	geo.box("trim", W(x0 + 0.17, 2.6, 46.0), Vector3(0.08, 1.3, 0.12), 0.0, false)
	# rectangular pool with a ladder
	pool(10.5, 18.0, 41.5, 51.0, 1.3, "pool_water", "whitetile")
	for lz in [43.0, 44.0]:
		geo.cyl("chrome", W(18.1, 0.0, lz), W(18.1, 1.1, lz), 0.03, 0.03, 8, false, false)
	geo.box("chrome", W(18.2, 0.9, 43.5), Vector3(0.1, 0.03, 1.0), 0.0, false)
	# rainbow straight slide from a platform into the pool
	geo.box("pillar", W(21.5, 1.2, 48.0), Vector3(3.0, 0.2, 3.0), 0.0, true)       # platform
	for sz in [1.1, 1.4]:
		geo.cyl("chrome", W(20.2, 1.4, 49.4), W(20.2, 2.6, 49.4), 0.03, 0.03, 6, false, false)
	_straight_slide(W(21.5, 2.0, 46.6), W(15.5, 0.2, 43.0), 0.9)
	lights.append({"pos": W(16.5, WALLH - 0.5, 46.0), "color": Color(1.0, 0.98, 0.95), "energy": 1.3, "range": 11.0})
	lights.append({"pos": W(14.0, 3.0, 50.0), "color": Color(0.85, 0.92, 1.0), "energy": 0.7, "range": 8.0})


# ---------------------------------------------------------------- slides

func _spiral_slide(base: Vector3, radius: float, top_y: float, turns: float) -> void:
	var prev: Vector3 = base + Vector3(radius, top_y, 0)
	var steps: int = 48
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var ang: float = t * turns * TAU
		var y: float = top_y * (1.0 - t)
		var p: Vector3 = base + Vector3(cos(ang) * radius, y + 0.2, sin(ang) * radius)
		geo.cyl("slide_red", prev, p, 0.42, 0.42, 10, false, false)
		geo.col_capsule(prev, p, 0.5)
		prev = p


func _straight_slide(top: Vector3, bottom: Vector3, w: float) -> void:
	var dir: Vector3 = (bottom - top)
	var n := Vector3(0, 1, 0)
	var side: Vector3 = dir.cross(n).normalized() * w * 0.5
	# a U-channel: floor + two rails, rainbow
	geo.quad("rainbow", top - side, top + side, bottom + side, bottom - side)
	geo.quad("rainbow", bottom - side, bottom + side, top + side, top - side)
	for s in [-1.0, 1.0]:
		var sv: Vector3 = side * s
		geo.cyl("slide_red", top + sv, bottom + sv, 0.12, 0.12, 6, false, false)
	geo.col_box((top + bottom) * 0.5, Vector3(w + 0.4, 0.4, top.distance_to(bottom)))


func _add_lights() -> void:
	for l: Dictionary in lights:
		var o := OmniLight3D.new()
		o.position = l["pos"]
		o.light_color = l["color"]
		o.light_energy = l["energy"]
		o.omni_range = l["range"]
		o.omni_attenuation = 1.4
		o.shadow_enabled = false
		root.add_child(o)
