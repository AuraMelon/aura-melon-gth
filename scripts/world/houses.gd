extends RefCounted
## Two-storey suburban houses with gable roofs, chimneys, windows, porches, garages and decks.
## Every house is built in its own local frame (front faces +Z, front wall at z = 0, centred on x)
## and mapped into the world with `origin` and `yaw`. Walls, roofs, chimneys, porches and decks
## all have colliders, so you can climb all over them.

var geo
var o: Vector3
var yaw: float
var b: Basis
var trim_mat: String = "trim"
var shutter_mat: String = "shutter"


func _init(g, origin: Vector3, facing_yaw: float) -> void:
	geo = g
	o = origin
	yaw = facing_yaw
	b = Basis(Vector3.UP, yaw)


func L(p: Vector3) -> Vector3:
	return o + b * p


func lbox(mat: String, c: Vector3, size: Vector3, collide: bool = true) -> void:
	geo.box(mat, L(c), size, yaw, collide)


func lrbox(mat: String, c: Vector3, size: Vector3, bevel: float = 0.03, collide: bool = true) -> void:
	geo.rbox(mat, L(c), size, yaw, bevel, collide, false)


func lquad(mat: String, a: Vector3, bb: Vector3, c: Vector3, d: Vector3) -> void:
	geo.quad(mat, L(a), L(bb), L(c), L(d))


## A quad visible from both sides (thin trim pieces).
func dquad(mat: String, a: Vector3, bb: Vector3, c: Vector3, d: Vector3) -> void:
	lquad(mat, a, bb, c, d)
	lquad(mat, d, c, bb, a)


func ltri(mat: String, a: Vector3, bb: Vector3, c: Vector3) -> void:
	geo.tri(mat, L(a), L(bb), L(c))


## Window centred at (x, y) on the wall plane z = zf facing +z (local), or on a side wall.
func window_front(x: float, y: float, zf: float, w: float, h: float, lit: bool, shutters: bool) -> void:
	var t: float = 0.1
	# casing standing proud of the wall, so the glass sits back in a real recess
	lbox(trim_mat, Vector3(x, y + h * 0.5 + t * 0.5, zf + 0.06), Vector3(w + 2 * t, t, 0.12), false)
	lbox(trim_mat, Vector3(x, y + h * 0.5 + t + 0.025, zf + 0.08), Vector3(w + 2 * t + 0.08, 0.05, 0.16), false)    # head cap
	lbox(trim_mat, Vector3(x - w * 0.5 - t * 0.5, y, zf + 0.06), Vector3(t, h, 0.12), false)
	lbox(trim_mat, Vector3(x + w * 0.5 + t * 0.5, y, zf + 0.06), Vector3(t, h, 0.12), false)
	lrbox(trim_mat, Vector3(x, y - h * 0.5 - 0.04, zf + 0.09), Vector3(w + 2 * t + 0.12, 0.08, 0.18), 0.02, false)  # sill
	lbox(trim_mat, Vector3(x, y - h * 0.5 - 0.11, zf + 0.04), Vector3(w + 2 * t - 0.04, 0.06, 0.08), false)       # apron
	# sashes: a thick meeting rail and slim muntins
	lbox(trim_mat, Vector3(x, y + h * 0.02, zf + 0.04), Vector3(w, 0.06, 0.05), false)
	lbox(trim_mat, Vector3(x, y, zf + 0.03), Vector3(0.035, h, 0.03), false)
	for fy in [0.26, -0.24]:
		lbox(trim_mat, Vector3(x, y + h * fy, zf + 0.03), Vector3(w, 0.03, 0.03), false)
	lquad("glass_lit" if lit else "glass", Vector3(x - w * 0.5, y - h * 0.5, zf + 0.005), Vector3(x + w * 0.5, y - h * 0.5, zf + 0.005),
		Vector3(x + w * 0.5, y + h * 0.5, zf + 0.005), Vector3(x - w * 0.5, y + h * 0.5, zf + 0.005))
	if shutters:
		for s in [-1.0, 1.0]:
			var sx: float = x + s * (w * 0.5 + t + 0.22)
			lbox(shutter_mat, Vector3(sx, y, zf + 0.03), Vector3(0.4, h + 0.1, 0.05), false)
			# louvre lines and stiles so they read as real shutters
			for k in range(1, 9):
				lbox(shutter_mat, Vector3(sx, y - (h + 0.1) * 0.5 + (h + 0.1) * float(k) / 9.0, zf + 0.06), Vector3(0.32, 0.025, 0.025), false)


## Window on a wall rotated by `rot` (radians) about the local origin of that wall.
func window_on(rot: float, wall_origin: Vector3, x: float, y: float, w: float, h: float, lit: bool) -> void:
	var saved_o: Vector3 = o
	var saved_b: Basis = b
	var saved_yaw: float = yaw
	o = L(wall_origin)
	yaw = saved_yaw + rot
	b = Basis(Vector3.UP, yaw)
	window_front(x, y, 0.0, w, h, lit, false)
	o = saved_o
	b = saved_b
	yaw = saved_yaw


func door(x: float, zf: float, mat: String, w: float = 1.0, h: float = 2.1, y0: float = 0.5) -> void:
	lbox(mat, Vector3(x, y0 + h * 0.5, zf + 0.03), Vector3(w, h, 0.06), false)
	# raised panels (two tall, two short) and a row of small glass lites at the top
	for px in [-0.22, 0.22]:
		lrbox(mat, Vector3(x + px * w, y0 + h * 0.33, zf + 0.07), Vector3(w * 0.34, h * 0.44, 0.03), 0.012, false)
		lrbox(mat, Vector3(x + px * w, y0 + h * 0.68, zf + 0.07), Vector3(w * 0.34, h * 0.16, 0.03), 0.012, false)
	for k in 3:
		var lx: float = x + (float(k) - 1.0) * w * 0.27
		lquad("glass", Vector3(lx - w * 0.11, y0 + h * 0.82, zf + 0.065), Vector3(lx + w * 0.11, y0 + h * 0.82, zf + 0.065),
			Vector3(lx + w * 0.11, y0 + h * 0.94, zf + 0.065), Vector3(lx - w * 0.11, y0 + h * 0.94, zf + 0.065))
	# casing with a crown
	lbox(trim_mat, Vector3(x, y0 + h + 0.07, zf + 0.06), Vector3(w + 0.34, 0.14, 0.12), false)
	lbox(trim_mat, Vector3(x, y0 + h + 0.165, zf + 0.08), Vector3(w + 0.46, 0.05, 0.16), false)
	lbox(trim_mat, Vector3(x - w * 0.5 - 0.08, y0 + h * 0.5, zf + 0.06), Vector3(0.14, h, 0.12), false)
	lbox(trim_mat, Vector3(x + w * 0.5 + 0.08, y0 + h * 0.5, zf + 0.06), Vector3(0.14, h, 0.12), false)
	# knob, lock and kick plate
	geo.lathe("chrome", L(Vector3(x + w * 0.36, y0 + h * 0.46, zf + 0.06)) , [Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.032, 0.03), Vector2(0.0, 0.035)], 10)
	lrbox("metal_grey", Vector3(x + w * 0.36, y0 + h * 0.53, zf + 0.07), Vector3(0.04, 0.06, 0.02), 0.008, false)
	lbox("metal_grey", Vector3(x, y0 + 0.1, zf + 0.065), Vector3(w * 0.9, 0.16, 0.01), false)
	# a little lantern beside the door
	var lx2: float = x - w * 0.5 - 0.42
	lrbox("metal_black", Vector3(lx2, y0 + h * 0.78, zf + 0.06), Vector3(0.1, 0.18, 0.06), 0.01, false)
	lrbox("metal_black", Vector3(lx2, y0 + h * 0.78 + 0.04, zf + 0.2), Vector3(0.18, 0.03, 0.18), 0.01, false)
	lrbox("lamp", Vector3(lx2, y0 + h * 0.78 - 0.08, zf + 0.2), Vector3(0.13, 0.2, 0.13), 0.015, false)
	lrbox("metal_black", Vector3(lx2, y0 + h * 0.78 - 0.19, zf + 0.2), Vector3(0.16, 0.025, 0.16), 0.008, false)


## Gable roof over a rectangle x0..x1, z0..z1 (z0 > z1, front first), ridge along x, at height y.
func gable_x(mat: String, x0: float, x1: float, z_front: float, z_back: float, y: float, pitch: float, ov: float, wall_mat: String) -> float:
	var zc: float = (z_front + z_back) * 0.5
	var half: float = (z_front - z_back) * 0.5 + ov
	var rh: float = half * tan(pitch)
	var e0: float = y - ov * tan(pitch)
	var xa: float = x0 - ov
	var xb: float = x1 + ov
	var th: float = 0.12
	# top faces
	lquad(mat, Vector3(xa, e0, z_front + ov), Vector3(xb, e0, z_front + ov), Vector3(xb, y + rh - ov * tan(pitch) + ov * tan(pitch), zc), Vector3(xa, y + rh, zc))
	lquad(mat, Vector3(xb, e0, z_back - ov), Vector3(xa, e0, z_back - ov), Vector3(xa, y + rh, zc), Vector3(xb, y + rh, zc))
	# undersides + fascia (trim)
	lquad(trim_mat, Vector3(xb, e0 - th, z_front + ov), Vector3(xa, e0 - th, z_front + ov), Vector3(xa, y + rh - th, zc), Vector3(xb, y + rh - th, zc))
	lquad(trim_mat, Vector3(xa, e0 - th, z_back - ov), Vector3(xb, e0 - th, z_back - ov), Vector3(xb, y + rh - th, zc), Vector3(xa, y + rh - th, zc))
	lbox(trim_mat, Vector3((xa + xb) * 0.5, e0 - th * 0.5, z_front + ov), Vector3(xb - xa, th + 0.02, 0.06), false)
	lbox(trim_mat, Vector3((xa + xb) * 0.5, e0 - th * 0.5, z_back - ov), Vector3(xb - xa, th + 0.02, 0.06), false)
	# gable end walls
	ltri(wall_mat, Vector3(x1, y, z_front), Vector3(x1, y, z_back), Vector3(x1, y + (z_front - z_back) * 0.5 * tan(pitch), zc))
	ltri(wall_mat, Vector3(x0, y, z_back), Vector3(x0, y, z_front), Vector3(x0, y + (z_front - z_back) * 0.5 * tan(pitch), zc))
	# rake boards hiding the roof's edge at both gable ends (face + underside)
	var rw: float = 0.22
	for gx: float in [xa, xb]:
		var sgn: float = -1.0 if gx == xa else 1.0
		var o2: float = gx + sgn * 0.03
		var gi: float = gx - sgn * 0.06
		for za: float in [z_front + ov, z_back - ov]:
			dquad(trim_mat, Vector3(o2, e0 - rw + 0.02, za), Vector3(o2, y + rh - rw + 0.02, zc), Vector3(o2, y + rh + 0.06, zc), Vector3(o2, e0 + 0.06, za))
			dquad(trim_mat, Vector3(o2, e0 - rw + 0.02, za), Vector3(gi, e0 - rw + 0.02, za), Vector3(gi, y + rh - rw + 0.02, zc), Vector3(o2, y + rh - rw + 0.02, zc))
	# ridge cap along the top
	var cap: float = 0.16
	dquad(mat, Vector3(xa - 0.02, y + rh - cap * 0.35, zc + cap), Vector3(xb + 0.02, y + rh - cap * 0.35, zc + cap), Vector3(xb + 0.02, y + rh + 0.05, zc), Vector3(xa - 0.02, y + rh + 0.05, zc))
	dquad(mat, Vector3(xb + 0.02, y + rh - cap * 0.35, zc - cap), Vector3(xa - 0.02, y + rh - cap * 0.35, zc - cap), Vector3(xa - 0.02, y + rh + 0.05, zc), Vector3(xb + 0.02, y + rh + 0.05, zc))
	# gutters under both eaves, downspouts at the corners
	for side: float in [1.0, -1.0]:
		var gz: float = (z_front + ov + 0.06) if side > 0.0 else (z_back - ov - 0.06)
		var gy: float = e0 - th - 0.06
		geo.cyl(trim_mat, L(Vector3(xa + 0.05, gy, gz)), L(Vector3(xb - 0.05, gy, gz)), 0.065, 0.065, 8, true, false)
		for dx: float in [x0 + 0.25, x1 - 0.25]:
			var top_p := Vector3(dx, gy - 0.04, gz)
			var wall_p := Vector3(dx, gy - 0.45, gz - side * (ov - 0.02))
			geo.cyl(trim_mat, L(top_p), L(wall_p), 0.04, 0.04, 6, false, false)
			geo.cyl(trim_mat, L(wall_p), L(Vector3(dx, 0.62, gz - side * (ov - 0.02))), 0.042, 0.042, 6, false, false)
			geo.cyl(trim_mat, L(Vector3(dx, 0.62, gz - side * (ov - 0.02))), L(Vector3(dx, 0.5, gz - side * (ov - 0.25))), 0.042, 0.05, 6, false, false)
	# a louvred attic vent high in each gable
	var vy: float = y + (z_front - z_back) * 0.5 * tan(pitch) * 0.45
	for vx: float in [x0, x1]:
		var vs: float = -1.0 if vx == x0 else 1.0
		var saved_o: Vector3 = o
		var saved_b: Basis = b
		var saved_yaw: float = yaw
		o = L(Vector3(vx, 0, zc))
		yaw = saved_yaw + vs * PI * 0.5
		b = Basis(Vector3.UP, yaw)
		lbox(trim_mat, Vector3(0, vy, 0.04), Vector3(0.75, 0.55, 0.06), false)
		lbox("shutter", Vector3(0, vy, 0.075), Vector3(0.6, 0.4, 0.02), false)
		for k in 5:
			lbox(trim_mat, Vector3(0, vy - 0.16 + 0.08 * float(k), 0.09), Vector3(0.6, 0.025, 0.03), false)
		o = saved_o
		b = saved_b
		yaw = saved_yaw
	# collider: prism
	var pts := PackedVector3Array()
	for p: Vector3 in [Vector3(xa, e0 - th, z_front + ov), Vector3(xb, e0 - th, z_front + ov), Vector3(xa, e0 - th, z_back - ov), Vector3(xb, e0 - th, z_back - ov),
			Vector3(xa, e0, z_front + ov), Vector3(xb, e0, z_front + ov), Vector3(xa, e0, z_back - ov), Vector3(xb, e0, z_back - ov),
			Vector3(xa, y + rh, zc), Vector3(xb, y + rh, zc)]:
		pts.append(L(p))
	geo.col_convex(pts)
	return y + rh


## The house. w: width (x), d: depth, siding: material, roof: material.
func build(w: float, d: float, siding: String, roof: String, door_mat: String, garage_side: int, porch: bool, chimney_side: int, rng: RandomNumberGenerator, deck: bool) -> Dictionary:
	var f: float = 0.5          # foundation height
	var hh: float = 5.6         # two floors
	var top: float = f + hh
	lbox("brick", Vector3(0, f * 0.5, -d * 0.5), Vector3(w + 0.12, f, d + 0.12))
	lbox(siding, Vector3(0, f + hh * 0.5, -d * 0.5), Vector3(w, hh, d))
	# corner boards + floor band
	for cx in [-w * 0.5, w * 0.5]:
		for cz in [0.0, -d]:
			lbox("trim", Vector3(cx, f + hh * 0.5, cz), Vector3(0.16, hh, 0.16), false)
	lbox("trim", Vector3(0, f + hh * 0.5, 0.02), Vector3(w, 0.14, 0.08), false)
	# water table: a trim board where the siding meets the brick, all the way round
	lbox("trim", Vector3(0, f + 0.08, 0.03), Vector3(w + 0.06, 0.16, 0.06), false)
	lbox("trim", Vector3(0, f + 0.08, -d - 0.03), Vector3(w + 0.06, 0.16, 0.06), false)
	for sx in [-1.0, 1.0]:
		lbox("trim", Vector3(sx * (w * 0.5 + 0.03), f + 0.08, -d * 0.5), Vector3(0.06, 0.16, d), false)
	# a frieze board under the eaves
	lbox("trim", Vector3(0, top - 0.12, 0.03), Vector3(w, 0.24, 0.06), false)
	lbox("trim", Vector3(0, top - 0.12, -d - 0.03), Vector3(w, 0.24, 0.06), false)
	var ridge: float = gable_x(roof, -w * 0.5, w * 0.5, 0.0, -d, top, deg_to_rad(33.0), 0.45, siding)
	# chimney
	if chimney_side != 0:
		var cx: float = float(chimney_side) * (w * 0.5 - 1.3)
		var ch_top: float = ridge + 0.9
		lbox("brick", Vector3(cx, (top - 1.0 + ch_top) * 0.5, -d * 0.62), Vector3(1.0, ch_top - top + 1.0, 1.0))
		lrbox("concrete_plain", Vector3(cx, ch_top + 0.06, -d * 0.62), Vector3(1.15, 0.12, 1.15), 0.03)
	# front windows: upstairs 4, downstairs 2 + door
	var lit_p: float = 0.25
	for x in [-w * 0.36, -w * 0.13, w * 0.13, w * 0.36]:
		window_front(x, f + hh * 0.75, 0.0, 1.0, 1.35, rng.randf() < lit_p, true)
	window_front(-w * 0.3, f + hh * 0.26, 0.0, 1.9, 1.4, rng.randf() < lit_p, true)
	window_front(-w * 0.05, f + hh * 0.26, 0.0, 1.0, 1.4, rng.randf() < lit_p, true)
	var door_x: float = w * 0.24
	door(door_x, 0.0, door_mat, 1.0, 2.15, f)
	# side and back windows
	for side in [-1.0, 1.0]:
		var wall_o := Vector3(side * w * 0.5, 0, -d * 0.5)
		for zz in [-d * 0.22, d * 0.22]:
			for yy in [f + hh * 0.26, f + hh * 0.75]:
				window_on(side * PI * 0.5, wall_o, zz * side, yy, 0.9, 1.2, rng.randf() < lit_p)
	for x in [-w * 0.32, w * 0.32]:
		window_on(PI, Vector3(0, 0, -d), x, f + hh * 0.75, 1.0, 1.3, rng.randf() < lit_p)
	window_on(PI, Vector3(0, 0, -d), w * 0.32, f + hh * 0.26, 1.6, 1.3, rng.randf() < lit_p)
	# back door
	var saved_yaw: float = yaw
	var res: Dictionary = {"ridge": ridge, "top": top}
	# porch
	if porch:
		lrbox("concrete_plain", Vector3(door_x, 0.25, 1.1), Vector3(3.2, 0.5, 2.2), 0.04)
		lrbox("concrete_plain", Vector3(door_x, 0.12, 2.45), Vector3(1.6, 0.24, 0.5), 0.04)
		lbox(roof, Vector3(door_x, f + 2.95, 1.2), Vector3(3.6, 0.16, 2.6))
		lbox("trim", Vector3(door_x, f + 2.82, 1.2), Vector3(3.5, 0.14, 2.5), false)
		for sx in [-1.4, 1.4]:
			geo.cyl("trim", L(Vector3(door_x + sx, f, 2.3)), L(Vector3(door_x + sx, f + 2.8, 2.3)), 0.1, 0.09, 10, false, true)
			geo.lathe("trim", L(Vector3(door_x + sx, f, 2.3)), [Vector2(0.0, 0.0), Vector2(0.16, 0.0), Vector2(0.16, 0.1), Vector2(0.12, 0.14), Vector2(0.1, 0.2), Vector2(0.0, 0.2)], 12)
			geo.lathe("trim", L(Vector3(door_x + sx, f + 2.58, 2.3)), [Vector2(0.0, 0.0), Vector2(0.09, 0.0), Vector2(0.11, 0.08), Vector2(0.15, 0.14), Vector2(0.15, 0.22), Vector2(0.0, 0.22)], 12)
			# a low railing from each column back to the wall
			var rx: float = door_x + sx * 1.0
			lbox("trim", Vector3(door_x + sx, f + 0.85, 1.2), Vector3(0.07, 0.07, 2.1), true)
			lbox("trim", Vector3(door_x + sx, f + 0.12, 1.2), Vector3(0.06, 0.05, 2.1), false)
			for k in 10:
				lbox("trim", Vector3(door_x + sx, f + 0.48, 0.25 + 0.2 * float(k)), Vector3(0.035, 0.72, 0.035), false)
		lrbox("rubber", Vector3(door_x, f + 0.005, 0.55), Vector3(0.9, 0.012, 0.55), 0.004, false)    # doormat
	# garage wing
	if garage_side != 0:
		var gw: float = 6.2
		var gd: float = 7.5
		var gx: float = float(garage_side) * (w * 0.5 + gw * 0.5)
		var gh: float = 3.3
		lbox("brick", Vector3(gx, 0.15, -gd * 0.5), Vector3(gw, 0.3, gd))
		lbox(siding, Vector3(gx, 0.3 + gh * 0.5, -gd * 0.5), Vector3(gw, gh, gd))
		lbox("garage", Vector3(gx, 0.3 + 1.2, 0.03), Vector3(4.6, 2.4, 0.06), false)
		lbox("trim", Vector3(gx, 0.3 + 2.5, 0.06), Vector3(4.9, 0.15, 0.1), false)
		for sx in [-2.37, 2.37]:
			lbox("trim", Vector3(gx + sx, 0.3 + 1.2, 0.06), Vector3(0.14, 2.5, 0.1), false)
		# four sections, each with raised panels; small windows across the top section
		for row in 4:
			var ry: float = 0.3 + 0.3 + 0.6 * float(row)
			lbox("garage", Vector3(gx, ry - 0.3, 0.065), Vector3(4.6, 0.025, 0.02), false)
			for col in 4:
				var cx2: float = gx - 1.725 + 1.15 * float(col)
				if row == 3:
					lquad("glass", Vector3(cx2 - 0.45, ry - 0.17, 0.066), Vector3(cx2 + 0.45, ry - 0.17, 0.066), Vector3(cx2 + 0.45, ry + 0.17, 0.066), Vector3(cx2 - 0.45, ry + 0.17, 0.066))
				else:
					lrbox("garage", Vector3(cx2, ry, 0.07), Vector3(0.95, 0.4, 0.03), 0.01, false)
		lrbox("concrete_plain", Vector3(gx, 0.02, 0.7), Vector3(4.8, 0.04, 1.4), 0.02, false)
		# gable along z
		var gx0: float = gx - gw * 0.5
		var gx1: float = gx + gw * 0.5
		var gy: float = 0.3 + gh
		var pitch: float = deg_to_rad(28.0)
		var ov: float = 0.35
		var half: float = gw * 0.5 + ov
		var rh: float = half * tan(pitch)
		var e0: float = gy - ov * tan(pitch)
		lquad(roof, Vector3(gx0 - ov, e0, -gd - ov), Vector3(gx0 - ov, e0, ov), Vector3(gx, gy + gw * 0.5 * tan(pitch), ov), Vector3(gx, gy + gw * 0.5 * tan(pitch), -gd - ov))
		lquad(roof, Vector3(gx1 + ov, e0, ov), Vector3(gx1 + ov, e0, -gd - ov), Vector3(gx, gy + gw * 0.5 * tan(pitch), -gd - ov), Vector3(gx, gy + gw * 0.5 * tan(pitch), ov))
		lquad("trim", Vector3(gx0 - ov, e0 - 0.1, ov), Vector3(gx0 - ov, e0 - 0.1, -gd - ov), Vector3(gx, gy + gw * 0.5 * tan(pitch) - 0.1, -gd - ov), Vector3(gx, gy + gw * 0.5 * tan(pitch) - 0.1, ov))
		lquad("trim", Vector3(gx1 + ov, e0 - 0.1, -gd - ov), Vector3(gx1 + ov, e0 - 0.1, ov), Vector3(gx, gy + gw * 0.5 * tan(pitch) - 0.1, ov), Vector3(gx, gy + gw * 0.5 * tan(pitch) - 0.1, -gd - ov))
		ltri(siding, Vector3(gx0, gy, 0), Vector3(gx1, gy, 0), Vector3(gx, gy + gw * 0.5 * tan(pitch), 0))
		ltri(siding, Vector3(gx1, gy, -gd), Vector3(gx0, gy, -gd), Vector3(gx, gy + gw * 0.5 * tan(pitch), -gd))
		lbox("trim", Vector3(gx, gy + gw * 0.25 * tan(pitch), ov), Vector3(gw + 2 * ov, 0.12, 0.06), false)
		var pts := PackedVector3Array()
		for p: Vector3 in [Vector3(gx0 - ov, e0 - 0.1, ov), Vector3(gx1 + ov, e0 - 0.1, ov), Vector3(gx0 - ov, e0 - 0.1, -gd - ov), Vector3(gx1 + ov, e0 - 0.1, -gd - ov),
				Vector3(gx0 - ov, e0, ov), Vector3(gx1 + ov, e0, ov), Vector3(gx0 - ov, e0, -gd - ov), Vector3(gx1 + ov, e0, -gd - ov),
				Vector3(gx, gy + gw * 0.5 * tan(pitch), ov), Vector3(gx, gy + gw * 0.5 * tan(pitch), -gd - ov)]:
			pts.append(L(p))
		geo.col_convex(pts)
		res["garage_x"] = gx
	# back deck with railing and stairs
	if deck:
		var dx: float = -w * 0.18
		var dw: float = 5.6
		var dd: float = 3.8
		var dh: float = 0.95
		var zc: float = -d - dd * 0.5
		lrbox("wood_dark", Vector3(dx, dh - 0.08, zc), Vector3(dw, 0.16, dd), 0.03)
		window_on(PI, Vector3(0, 0, -d), -dx, dh + 1.1, 1.6, 2.1, false)
		for px in [-dw * 0.5, 0.0, dw * 0.5]:
			for pz in [-d - 0.1, -d - dd]:
				lbox("wood_dark", Vector3(dx + px, dh * 0.5, pz), Vector3(0.18, dh, 0.18), false)
		# railings: back (with a gap for the stairs) and both sides
		var rail_h: float = 0.95
		var segs: Array = [[Vector3(dx - dw * 0.5, 0, -d - dd), Vector3(dx + dw * 0.5 - 1.4, 0, -d - dd)],
			[Vector3(dx - dw * 0.5, 0, -d - 0.1), Vector3(dx - dw * 0.5, 0, -d - dd)],
			[Vector3(dx + dw * 0.5, 0, -d - 0.1), Vector3(dx + dw * 0.5, 0, -d - dd)]]
		for sg: Array in segs:
			var a: Vector3 = sg[0]
			var e: Vector3 = sg[1]
			var ln: float = a.distance_to(e)
			var dir: Vector3 = (e - a).normalized()
			var ryaw: float = atan2(dir.x, dir.z) + PI * 0.5
			var mid: Vector3 = (a + e) * 0.5
			geo.box("wood", L(mid + Vector3(0, dh + rail_h, 0)), Vector3(ln + 0.1, 0.08, 0.14), yaw + ryaw, true)
			geo.box("wood", L(mid + Vector3(0, dh + 0.12, 0)), Vector3(ln, 0.06, 0.08), yaw + ryaw, false)
			var nbal: int = int(ln / 0.16)
			for k in nbal + 1:
				var pp: Vector3 = a + dir * (ln * float(k) / float(maxi(nbal, 1)))
				geo.box("wood", L(pp + Vector3(0, dh + rail_h * 0.5, 0)), Vector3(0.045, rail_h, 0.045), yaw + ryaw, false)
		# stairs down from the gap
		var sx0: float = dx + dw * 0.5 - 0.7
		var steps: int = 5
		for k in steps:
			var sy: float = dh - (float(k) + 1.0) * dh / float(steps + 1)
			lrbox("wood_dark", Vector3(sx0, sy, -d - dd - 0.3 - 0.3 * float(k)), Vector3(1.3, 0.12, 0.32), 0.025)
		res["deck"] = L(Vector3(dx, dh, zc))
	yaw = saved_yaw
	return res
