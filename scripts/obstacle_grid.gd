extends RefCounted
## Spatial hash of circular obstacles (trees, rocks...) on the ground plane.
## Positions are Vector2(world x, world z).

const CELL_SIZE := 8.0

var _cells: Dictionary = {}
var _pos: PackedVector2Array = PackedVector2Array()
var _rad: PackedFloat32Array = PackedFloat32Array()
var _hgt: PackedFloat32Array = PackedFloat32Array()


func add(p: Vector2, r: float, h: float = 100.0) -> int:
	var idx: int = _pos.size()
	_pos.append(p)
	_rad.append(r)
	_hgt.append(h)
	var key: Vector2i = _key(p)
	if not _cells.has(key):
		_cells[key] = []
	var arr: Array = _cells[key]
	arr.append(idx)
	return idx


## Switches an obstacle off (it can't be removed from the hash, so it just stops mattering).
func disable(idx: int) -> void:
	if idx >= 0 and idx < _pos.size():
		_hgt[idx] = -1000.0
		_rad[idx] = 0.0


func count() -> int:
	return _pos.size()


func _key(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL_SIZE), floori(p.y / CELL_SIZE))


## Pushes a circular body at p (radius body_radius) out of every obstacle it overlaps.
## y is the body's height: it passes over obstacles that are lower than that.
func resolve(p: Vector2, body_radius: float, y: float = 0.0) -> Vector2:
	var out: Vector2 = p
	var k: Vector2i = _key(p)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				if y > _hgt[idx] + 0.2:
					continue
				var d: Vector2 = out - _pos[idx]
				var min_d: float = _rad[idx] + body_radius
				var l2: float = d.length_squared()
				if l2 < min_d * min_d:
					if l2 < 0.000001:
						d = Vector2.RIGHT
						l2 = 1.0
					out = _pos[idx] + d / sqrt(l2) * min_d
	return out


## Tallest obstacle you can stand or put a hand on (trees and pylons are not climbable).
const STAND_MAX_H := 4.5


## Height of the highest standable obstacle top under point p that is not above y_max,
## or -1e9 when there is none. Barrel, crate, wall and rock tops are solid surfaces.
func surface_at(p: Vector2, y_max: float, margin: float = 0.0) -> float:
	var best: float = -1.0e9
	var k: Vector2i = _key(p)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				var top: float = _hgt[idx]
				if top < 0.0 or top > STAND_MAX_H or top > y_max:
					continue
				if p.distance_to(_pos[idx]) < _rad[idx] + margin and top > best:
					best = top
	return best


## Steering vector that bends a path heading in `dir` around obstacles within `look` metres ahead.
func avoidance(p: Vector2, dir: Vector2, look: float) -> Vector2:
	var steer: Vector2 = Vector2.ZERO
	var side: Vector2 = Vector2(-dir.y, dir.x)
	var k: Vector2i = _key(p)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				if _hgt[idx] < -500.0:
					continue
				var to_o: Vector2 = _pos[idx] - p
				var dist: float = to_o.length()
				var reach: float = _rad[idx] + look
				if dist > reach or dist < 0.0001:
					continue
				if to_o.dot(dir) <= 0.0:
					continue
				var s: float = signf(to_o.dot(side))
				if s == 0.0:
					s = 1.0
				steer -= side * s * (1.0 - dist / reach)
	return steer


## For a sphere (centre p, radius r) in 3D: returns the smallest push that moves it out
## of the deepest obstacle it overlaps, or Vector3.ZERO when it touches nothing.
func contact_push(p: Vector3, r: float) -> Vector3:
	var best: Vector3 = Vector3.ZERO
	var best_pen: float = 0.0
	var p2 := Vector2(p.x, p.z)
	var k: Vector2i = _key(p2)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				if p.y > _hgt[idx] + r:
					continue
				var d: Vector2 = p2 - _pos[idx]
				var reach: float = _rad[idx] + r
				var dist: float = d.length()
				if dist < reach:
					var pen: float = reach - dist
					if pen > best_pen:
						best_pen = pen
						var n: Vector2 = d / dist if dist > 0.0001 else Vector2.RIGHT
						best = Vector3(n.x, 0.0, n.y) * pen
	return best


## Sweeps a sphere (centre `start`, radius r) along `motion` against the vertical sides of the
## obstacles. Returns {} when nothing is hit, otherwise {"t": 0..1 fraction of the motion at the
## moment of contact, "normal": horizontal surface normal}. Used by the gorilla hand casts.
func sweep_sphere(start: Vector3, r: float, motion: Vector3) -> Dictionary:
	var best_t: float = 2.0
	var best_n: Vector3 = Vector3.ZERO
	var s2 := Vector2(start.x, start.z)
	var m2 := Vector2(motion.x, motion.z)
	var mid: Vector2 = s2 + m2 * 0.5
	var k: Vector2i = _key(mid)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				var top: float = _hgt[idx]
				if top < -500.0 or (start.y >= top and top <= STAND_MAX_H) or start.y > top + r:
					continue
				var c: Vector2 = _pos[idx]
				var big_r: float = _rad[idx] + r
				var d: Vector2 = s2 - c
				var t_hit: float = 2.0
				var n: Vector2 = Vector2.RIGHT
				if d.length_squared() < big_r * big_r:
					# Already touching: it only counts if the motion keeps pushing into the surface.
					if (d + m2).length_squared() >= d.length_squared() and (d + m2).length_squared() >= big_r * big_r:
						continue
					t_hit = 0.0
					n = d.normalized() if d.length() > 0.0001 else Vector2.RIGHT
				else:
					var a: float = m2.dot(m2)
					if a < 0.0000001:
						continue
					var b: float = 2.0 * d.dot(m2)
					var cc: float = d.dot(d) - big_r * big_r
					var disc: float = b * b - 4.0 * a * cc
					if disc < 0.0:
						continue
					var t: float = (-b - sqrt(disc)) / (2.0 * a)
					if t < 0.0 or t > 1.0:
						continue
					t_hit = t
					n = (d + m2 * t).normalized()
				if t_hit < best_t:
					best_t = t_hit
					best_n = Vector3(n.x, 0.0, n.y)
	if best_t > 1.5:
		return {}
	return {"t": best_t, "normal": best_n}
