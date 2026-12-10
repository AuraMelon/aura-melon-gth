extends Node3D
## The dark forest behind the toilet portal: a huge, nearly black wood of dead trees and pines,
## thick fog, howling wind, things snapping in the dark, and something that watches you from
## between the trees. Far away a blue portal leads back.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")
const Nature = preload("res://scripts/world/nature.gd")

const RADIUS := 260.0
const CHUNK := 50.0
const SEE := 46.0                 # trees beyond this are not drawn (the fog hides them anyway)

var center: Vector3
var spawn: Vector3
var exit_pos: Vector3             # the portal home
var hole_pos: Vector3 = Vector3.ZERO     # the mouth of the purple slide down to Dreamcore
var active: bool = false
var player = null

signal caught                     # the chaser reached you

# The chaser makes no sound at all. It wanders the dark near you; step inside its radius and it
# comes for you, fast. Get far enough away and it loses you.
const ROAM_SPEED := 1.3
const CHASE_SPEED := 6.2          # you can still outrun it with good arm swings (max 7.5)
const DETECT_DIST := 15.0         # its radius: come this close and it sees you
const LOSE_DIST := 34.0
const HUNT_DELAY := 6.0           # seconds in the forest before it is out there
const CATCH_DIST := 1.4
var _chaser: Node3D
var _chasing: bool = false
var _present: bool = false
var _hunt_t: float = 0.0
var _lose_t: float = 0.0
var _roam_to: Vector3 = Vector3.ZERO
var _stride: float = 0.0
var frozen: bool = false          # owner menu

var _rng := RandomNumberGenerator.new()
var _sfx: Dictionary = {}
var _one_shots: Array[AudioStreamPlayer3D] = []
var _loops: Array = []
var _next_sound: float = 6.0
var _watcher: Node3D
var _watch_t: float = 0.0
var _watch_seen: float = 0.0
var _next_watch: float = 25.0


func build(c: Vector3) -> void:
	center = c
	_rng.seed = 666
	var geo = Geo.new(self)
	Mats.build(geo)
	var sa: float = 5.1
	hole_pos = c + Vector3(cos(sa) * (RADIUS - 55.0), 0, sin(sa) * (RADIUS - 55.0))
	_floor_with_hole(geo, c, hole_pos, 1.36)
	geo.col_box(c + Vector3(0, -1, 0), Vector3(RADIUS * 2 + 80, 2, RADIUS * 2 + 80))
	geo.commit(self, false)
	spawn = c
	var ang: float = 2.3
	exit_pos = c + Vector3(cos(ang) * (RADIUS - 35.0), 0, sin(ang) * (RADIUS - 35.0))
	_trees(geo)
	_exit_portal(geo.mats)
	_watcher = _make_watcher()
	_chaser = _make_chaser()
	_build_hole()
	_audio()
	visible = false


func _tree_meshes(geo) -> Array:
	var meshes: Array = []
	for v in 3:
		var r := RandomNumberGenerator.new()
		r.seed = 100 + v
		# dead tree: tall bare trunk, crooked branches
		var hgt: float = r.randf_range(8.0, 11.0)
		geo.cyl("dead_bark", Vector3(0, -0.3, 0), Vector3(r.randf_range(-0.4, 0.4), hgt, r.randf_range(-0.4, 0.4)), 0.32, 0.06, 8, false, false)
		for b in 7:
			var y: float = r.randf_range(2.5, hgt * 0.9)
			var a: float = r.randf() * TAU
			var start := Vector3(0, y, 0)
			var dir := Vector3(cos(a), r.randf_range(0.2, 0.9), sin(a)).normalized()
			var len: float = r.randf_range(1.2, 3.2) * (1.2 - y / hgt)
			var mid: Vector3 = start + dir * len
			geo.cyl("dead_bark", start, mid, 0.09, 0.05, 5, false, false)
			var dir2: Vector3 = (dir + Vector3(r.randf_range(-0.6, 0.6), r.randf_range(-0.2, 0.5), r.randf_range(-0.6, 0.6))).normalized()
			geo.cyl("dead_bark", mid, mid + dir2 * len * 0.6, 0.05, 0.015, 4, false, false)
		meshes.append(geo.build_mesh())
	for v in 2:
		var r2 := RandomNumberGenerator.new()
		r2.seed = 200 + v
		var hgt2: float = r2.randf_range(9.0, 13.0)
		geo.cyl("dead_bark", Vector3(0, -0.3, 0), Vector3(0, hgt2, 0), 0.3, 0.05, 7, false, false)
		for i in 6:
			var f: float = float(i) / 6.0
			var y2: float = hgt2 * (0.3 + 0.68 * f)
			var rr: float = 2.4 * (1.0 - f * 0.8)
			geo.cyl("needles", Vector3(0, y2 - 1.4 * (1.0 - f * 0.5), 0), Vector3(0, y2 + 0.4, 0), rr, 0.05, 9, true, false)
		meshes.append(geo.build_mesh())
	return meshes


func _trees(geo) -> void:
	var meshes: Array = _tree_meshes(geo)
	var per_chunk: Dictionary = {}       # Vector2i -> Array of [type, Transform3D]
	var body := StaticBody3D.new()
	add_child(body)
	var count: int = 0
	var cell: float = 6.5
	var n: int = int(RADIUS * 2.0 / cell)
	for ix in n:
		for iz in n:
			var p := Vector2(-RADIUS + (float(ix) + _rng.randf()) * cell, -RADIUS + (float(iz) + _rng.randf()) * cell)
			if p.length() > RADIUS - 2.0 or p.length() < 4.0:
				continue
			var e := Vector2(exit_pos.x - center.x, exit_pos.z - center.z)
			if p.distance_to(e) < 5.0:
				continue
			if p.distance_to(Vector2(hole_pos.x - center.x, hole_pos.z - center.z)) < 5.5:
				continue
			var t: int = _rng.randi_range(0, 4)
			var s: float = _rng.randf_range(0.8, 1.3)
			var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.2), s)), center + Vector3(p.x, 0, p.y))
			var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
			if not per_chunk.has(key):
				per_chunk[key] = []
			per_chunk[key].append([t, xf])
			# climbable trunk
			var cs := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.3 * s
			cap.height = 8.0 * s
			cs.shape = cap
			cs.position = xf.origin + Vector3(0, 4.0 * s, 0)
			body.add_child(cs)
			count += 1
	for key: Vector2i in per_chunk:
		var items: Array = per_chunk[key]
		for t in meshes.size():
			var xfs: Array = []
			for it: Array in items:
				if it[0] == t:
					xfs.append(it[1])
			if xfs.is_empty():
				continue
			var origin: Vector3 = center + Vector3((float(key.x) + 0.5) * CHUNK, 0, (float(key.y) + 0.5) * CHUNK)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[t]
			mm.instance_count = xfs.size()
			for i in xfs.size():
				var x: Transform3D = xfs[i]
				x.origin -= origin
				mm.set_instance_transform(i, x)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = origin
			mmi.visibility_range_end = SEE + CHUNK
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
	# fallen logs and rocks near the paths of a lost walker
	var g2 = Geo.new(self)
	Mats.build(g2)
	g2.far_hide = SEE
	for i in 260:
		var a: float = _rng.randf() * TAU
		var r: float = sqrt(_rng.randf()) * (RADIUS - 5.0)
		var p := center + Vector3(cos(a) * r, 0, sin(a) * r)
		if i % 2 == 0:
			var d: Vector3 = Vector3(cos(a * 3.0), 0, sin(a * 3.0)) * _rng.randf_range(1.5, 3.5)
			g2.cyl("dead_bark", p - d + Vector3(0, 0.25, 0), p + d + Vector3(0, 0.3, 0), 0.28, 0.22, 7, true, true)
		else:
			var s2: float = _rng.randf_range(0.4, 1.2)
			Nature.blob(g2, "rock", p + Vector3(0, s2 * 0.3, 0), Vector3(s2 * 1.3, s2 * 0.7, s2), _rng, p)
			g2.col_box(p + Vector3(0, s2 * 0.3, 0), Vector3(s2 * 1.8, s2, s2 * 1.5))
	g2.commit(self, false)
	print("forest trees ", count)


func _exit_portal(mats: Dictionary) -> void:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.4, 2.4)
	q.mesh = qm
	q.material_override = mats["portal"]
	q.position = exit_pos + Vector3(0, 1.4, 0)
	q.look_at_from_position(q.position, center + Vector3(0, 1.4, 0), Vector3.UP)
	add_child(q)
	var l := OmniLight3D.new()
	l.light_color = Color(0.25, 0.55, 1.0)
	l.light_energy = 2.5
	l.omni_range = 12.0
	l.position = exit_pos + Vector3(0, 1.6, 0)
	add_child(l)


func _make_watcher() -> Node3D:
	var w := Node3D.new()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.01, 0.01, 0.012)
	dark.roughness = 1.0
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.28
	cm.height = 2.6
	body.mesh = cm
	body.material_override = dark
	body.position = Vector3(0, 1.3, 0)
	w.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.46
	head.mesh = sm
	head.material_override = dark
	head.position = Vector3(0, 2.75, 0)
	w.add_child(head)
	var eye := StandardMaterial3D.new()
	eye.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye.albedo_color = Color(0.95, 0.95, 0.85)
	eye.disable_fog = true
	for sx in [-0.07, 0.07]:
		var e := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = 0.022
		es.height = 0.044
		e.mesh = es
		e.material_override = eye
		e.position = Vector3(sx, 2.78, 0.17)
		w.add_child(e)
	for sx in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var am := CapsuleMesh.new()
		am.radius = 0.07
		am.height = 1.9
		arm.mesh = am
		arm.material_override = dark
		arm.position = Vector3(sx * 0.36, 1.55, 0.05)
		arm.rotation.z = sx * 0.12
		w.add_child(arm)
	w.visible = false
	add_child(w)
	return w


## The forest floor, with a real round hole cut where the purple slide comes up through it.
func _floor_with_hole(geo, c: Vector3, h: Vector3, r: float) -> void:
	var e: float = RADIUS + 40.0
	var q: float = 3.0
	var x0: float = c.x - e
	var x1: float = c.x + e
	var z0: float = c.z - e
	var z1: float = c.z + e
	var F := func(xa: float, xb: float, za: float, zb: float) -> void:
		geo.quad("forest_floor", Vector3(xa, 0, zb), Vector3(xb, 0, zb), Vector3(xb, 0, za), Vector3(xa, 0, za))
	F.call(x0, x1, h.z + q, z1)
	F.call(x0, x1, z0, h.z - q)
	F.call(x0, h.x - q, h.z - q, h.z + q)
	F.call(h.x + q, x1, h.z - q, h.z + q)
	# square-to-circle ring around the opening
	var n: int = 32
	for k in n:
		var a0: float = TAU * float(k) / float(n)
		var a1: float = TAU * float(k + 1) / float(n)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var s0: Vector3 = d0 / maxf(absf(d0.x), absf(d0.z)) * q
		var s1: Vector3 = d1 / maxf(absf(d1.x), absf(d1.z)) * q
		geo.quad("forest_floor", h + d0 * r, h + d1 * r, h + s1, h + s0)


## Rocks and a fallen log half hiding the purple slide's mouth.
func _build_hole() -> void:
	var g = Geo.new(self)
	Mats.build(g)
	for i in 9:
		var a: float = TAU * float(i) / 9.0 + _rng.randf_range(-0.2, 0.2)
		var r: float = _rng.randf_range(2.8, 3.8)
		var s2: float = _rng.randf_range(0.35, 0.8)
		var p: Vector3 = hole_pos + Vector3(cos(a) * r, 0, sin(a) * r)
		Nature.blob(g, "rock", p + Vector3(0, s2 * 0.3, 0), Vector3(s2 * 1.3, s2 * 0.7, s2), _rng, p)
		g.col_box(p + Vector3(0, s2 * 0.3, 0), Vector3(s2 * 1.6, s2 * 0.8, s2 * 1.4))
	g.cyl("dead_bark", hole_pos + Vector3(-3.8, 0.3, 2.6), hole_pos + Vector3(1.5, 0.35, 4.0), 0.3, 0.24, 8, true, true)
	g.commit(self, false)
	var l := OmniLight3D.new()
	l.light_color = Color(0.7, 0.3, 1.0)
	l.light_energy = 1.2
	l.omni_range = 6.0
	l.position = hole_pos + Vector3(0, 1.2, 0)
	add_child(l)


func _make_chaser() -> Node3D:
	var w := Node3D.new()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.015, 0.015, 0.02)
	dark.roughness = 1.0
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.32
	cm.height = 3.1
	body.mesh = cm
	body.material_override = dark
	body.position = Vector3(0, 1.55, 0)
	w.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.26
	sm.height = 0.6
	head.mesh = sm
	head.material_override = dark
	head.position = Vector3(0, 3.2, 0.05)
	w.add_child(head)
	# long reaching arms (no glow anywhere)
	for sx in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var am := CapsuleMesh.new()
		am.radius = 0.1
		am.height = 2.6
		arm.mesh = am
		arm.material_override = dark
		arm.position = Vector3(sx * 0.42, 1.9, 0.25)
		arm.rotation.x = 0.9
		arm.rotation.z = sx * 0.1
		w.add_child(arm)
	w.visible = false
	add_child(w)
	return w


func _audio() -> void:
	for n in ["snap", "creak", "howl", "breath", "steps"]:
		_sfx[n] = load("res://audio/%s.wav" % n)
	for i in 3:
		var a := AudioStreamPlayer3D.new()
		a.unit_size = 6.0
		a.max_distance = 60.0
		add_child(a)
		_one_shots.append(a)
	for spec in [["forest_drone", -4.0], ["wind_howl", -8.0]]:
		var l := AudioStreamPlayer.new()
		var s: AudioStreamWAV = (load("res://audio/%s.wav" % spec[0]) as AudioStreamWAV).duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = s.data.size() / 2
		l.stream = s
		l.volume_db = spec[1]
		add_child(l)
		_loops.append(l)
	var hum := AudioStreamPlayer3D.new()
	var hs: AudioStreamWAV = (load("res://audio/portal_hum.wav") as AudioStreamWAV).duplicate()
	hs.loop_mode = AudioStreamWAV.LOOP_FORWARD
	hs.loop_end = hs.data.size() / 2
	hum.stream = hs
	hum.pitch_scale = 1.4
	hum.position = exit_pos + Vector3(0, 1.4, 0)
	hum.unit_size = 4.0
	hum.max_distance = 40.0
	hum.autoplay = true
	add_child(hum)


func set_active(on: bool, p) -> void:
	active = on
	player = p
	visible = on
	for l: AudioStreamPlayer in _loops:
		if on:
			l.play()
		else:
			l.stop()
	_watcher.visible = false
	_chaser.visible = false
	_chasing = false
	_present = false
	_hunt_t = 0.0
	_next_sound = 5.0
	_next_watch = 20.0


func _play_at(n: String, pos: Vector3, db: float) -> void:
	for a: AudioStreamPlayer3D in _one_shots:
		if not a.playing:
			a.stream = _sfx[n]
			a.global_position = pos
			a.volume_db = db
			a.pitch_scale = _rng.randf_range(0.85, 1.1)
			a.play()
			return


## Puts the chaser somewhere out of sight, `dist` metres from the head, roughly behind you.
func _place_chaser(head: Vector3, fwd: Vector3, dist: float) -> void:
	var back: Vector3 = (-fwd).rotated(Vector3.UP, _rng.randf_range(-1.2, 1.2))
	var pos: Vector3 = head + back * dist
	var off := Vector2(pos.x - center.x, pos.z - center.z)
	if off.length() > RADIUS - 8.0:
		off = off.normalized() * (RADIUS - 8.0)
		pos = center + Vector3(off.x, 0, off.y)
	pos.y = center.y
	_chaser.global_position = pos
	_chaser.visible = true
	_present = true
	_chasing = false
	_roam_to = pos


## Owner menu: bring it right in front of you / send it away for a while.
func summon_chaser(head: Vector3, fwd: Vector3) -> void:
	_place_chaser(head, -fwd, 9.0)


func banish_chaser() -> void:
	_present = false
	_chasing = false
	_chaser.visible = false
	_hunt_t = -60.0


## The dark thing in the woods. Silent. It wanders near you; come inside its radius and it runs at
## you. If it reaches you, you black out and wake back at the start.
func _update_chaser(delta: float, head: Vector3, fwd: Vector3) -> void:
	if not _present:
		_hunt_t += delta
		if _hunt_t >= HUNT_DELAY:
			_place_chaser(head, fwd, _rng.randf_range(30.0, 40.0))
		return
	if frozen:
		return
	var cp: Vector3 = _chaser.global_position
	var to := Vector3(head.x - cp.x, 0.0, head.z - cp.z)
	var d: float = to.length()
	if not _chasing:
		if d < DETECT_DIST:
			_chasing = true
			_lose_t = 0.0
		elif d > 70.0:
			_place_chaser(head, fwd, _rng.randf_range(30.0, 40.0))     # you wandered off: it follows, unseen
			return
		else:
			# drift between spots around you, never straight at you
			if cp.distance_to(_roam_to) < 1.0:
				var a: float = _rng.randf() * TAU
				_roam_to = head + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(18.0, 32.0)
				_roam_to.y = center.y
			var rv: Vector3 = _roam_to - cp
			rv.y = 0.0
			if rv.length() > 0.01:
				cp += rv.normalized() * ROAM_SPEED * delta
				_face(cp, cp + rv)
	if _chasing:
		if d > 0.1:
			cp += to / d * CHASE_SPEED * delta
		_face(cp, Vector3(head.x, cp.y, head.z))
		if d > LOSE_DIST:
			_lose_t += delta
			if _lose_t > 2.5:
				_chasing = false        # lost you in the trees
				_roam_to = cp
		else:
			_lose_t = 0.0
		if d < CATCH_DIST and absf(head.y - (center.y + 1.0)) < 2.2:
			_chasing = false
			_present = false
			_chaser.visible = false
			_hunt_t = 0.0
			caught.emit()
			return
	cp.y = center.y
	_chaser.global_position = cp
	# a loping sway while it moves
	_stride += delta * (9.0 if _chasing else 3.0)
	_chaser.rotation.z = sin(_stride) * (0.07 if _chasing else 0.03)


func _face(from: Vector3, at: Vector3) -> void:
	var dir := Vector3(at.x - from.x, 0.0, at.z - from.z)
	if dir.length() > 0.01:
		_chaser.rotation.y = atan2(dir.x, dir.z)


func _process(delta: float) -> void:
	if not active or player == null:
		return
	var head: Vector3 = player.camera.global_position
	var fwd: Vector3 = -player.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	_update_chaser(delta, head, fwd)
	# Random noises in the dark around you.
	_next_sound -= delta
	if _next_sound <= 0.0:
		_next_sound = _rng.randf_range(5.0, 14.0)
		var names: Array = ["snap", "snap", "creak", "howl", "steps", "breath"]
		var n: String = names[_rng.randi_range(0, names.size() - 1)]
		var a: float = _rng.randf() * TAU
		var dist: float = _rng.randf_range(10.0, 30.0)
		if n == "breath":
			# right behind you
			_play_at(n, head - fwd * 1.6 + Vector3(0, 0.2, 0), -2.0)
		else:
			_play_at(n, head + Vector3(cos(a) * dist, 0.5, sin(a) * dist), 2.0 if n == "howl" else 0.0)
	# The watcher: stands between the trees at the edge of what you can see, and is gone when you
	# look straight at it or come close.
	if _watcher.visible:
		_watch_t += delta
		var to: Vector3 = _watcher.global_position - head
		to.y = 0.0
		var d: float = to.length()
		var looking: bool = fwd.dot(to.normalized()) > 0.96
		_watch_seen = _watch_seen + delta if looking else maxf(0.0, _watch_seen - delta)
		_watcher.look_at(Vector3(head.x, _watcher.global_position.y, head.z), Vector3.UP, true)
		if _watch_seen > 0.7 or d < 9.0 or _watch_t > 14.0:
			_watcher.visible = false
			_next_watch = _rng.randf_range(18.0, 40.0)
			_play_at("snap", _watcher.global_position + Vector3(0, 1.0, 0), 3.0)
	else:
		_next_watch -= delta
		if _next_watch <= 0.0:
			var side: float = -1.0 if _rng.randf() < 0.5 else 1.0
			var ang: float = side * _rng.randf_range(0.5, 0.9)
			var dir: Vector3 = fwd.rotated(Vector3.UP, ang)
			var pos: Vector3 = head + dir * _rng.randf_range(16.0, 22.0)
			pos.y = center.y
			_watcher.global_position = pos
			_watcher.visible = true
			_watch_t = 0.0
			_watch_seen = 0.0
