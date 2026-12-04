extends RefCounted
## Spatial hash of circular obstacles (trees, rocks...) on the ground plane.
## Positions are Vector2(world x, world z).

const CELL_SIZE := 8.0

var _cells: Dictionary = {}
var _pos: PackedVector2Array = PackedVector2Array()
var _rad: PackedFloat32Array = PackedFloat32Array()


func add(p: Vector2, r: float) -> void:
	var idx: int = _pos.size()
	_pos.append(p)
	_rad.append(r)
	var key: Vector2i = _key(p)
	if not _cells.has(key):
		_cells[key] = []
	var arr: Array = _cells[key]
	arr.append(idx)


func count() -> int:
	return _pos.size()


func _key(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL_SIZE), floori(p.y / CELL_SIZE))


## Pushes a circular body at p (radius body_radius) out of every obstacle it overlaps.
func resolve(p: Vector2, body_radius: float) -> Vector2:
	var out: Vector2 = p
	var k: Vector2i = _key(p)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var kk := Vector2i(k.x + dx, k.y + dy)
			if not _cells.has(kk):
				continue
			var arr: Array = _cells[kk]
			for idx: int in arr:
				var d: Vector2 = out - _pos[idx]
				var min_d: float = _rad[idx] + body_radius
				var l2: float = d.length_squared()
				if l2 < min_d * min_d:
					if l2 < 0.000001:
						d = Vector2.RIGHT
						l2 = 1.0
					out = _pos[idx] + d / sqrt(l2) * min_d
	return out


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
