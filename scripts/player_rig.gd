extends XROrigin3D
## The player: a VR rig that moves like a gorilla.
##   Push your hands against the ground, walls, roofs or trees and pull/push your arms to move
##   yourself. Let go while swinging and you keep your momentum. Right stick snap-turns.
## Only the head and the hands collide. The ground under you is whatever the physics world has
## under your head (lawns, roofs, decks), and your virtual head height above it never changes:
## standing on a chair or crouching in real life does not move you.
## Without a headset it falls back to keyboard + mouse (WASD, mouse look) for testing.

const Config = preload("res://scripts/config.gd")
const GorillaLocomotion = preload("res://scripts/gorilla_locomotion.gd")
const PlayerArms = preload("res://scripts/player_arms.gd")

signal hand_tapped(i: int, strength: float, pos: Vector3)

var xr_active: bool = false
var enabled: bool = true
var bound_center: Vector2 = Vector2.ZERO
var bound_radius: float = Config.WORLD_RADIUS
var sim_input: Vector2 = Vector2.ZERO      # desktop / tests

var camera: Camera3D
var left_hand: Node3D = null
var right_hand: Node3D = null
var aims: Array[Node3D] = []               # VR: the controllers' aim poses (which way each hand points)
var fists: Array[Node3D] = []              # where the visible hands are (followers in VR)

var vel: Vector3 = Vector3.ZERO
var pinned: Array[bool] = [false, false]
var loco = null
var arms = null
var ground_h: float = 0.0                  # height of the surface under the head
var _tracked_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _turn_ready: bool = true
var _stand_h: float = 1.6
var _drop: float = 0.6
var _last_offset: float = 0.0
var _calib_t: float = 0.0
var _yaw: float = 0.0
var _curl: Array = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]   # per hand: index, other finger, thumb
var debug_curl = null            # renders/tests: force the finger curl
var _was_touching: Array[bool] = [false, false]
var _tap_cd: Array[float] = [0.0, 0.0]       # Gorilla Tag style: a hand can only tap again after a short cooldown
const TAP_COOLDOWN := 0.15
var _pending_tp: Array = []         # VR: teleport again once the headset is tracked
var _wait_ground: int = 0
const NO_GROUND := -100000.0      # "nothing under you" from _ground_below
var _drop_from: float = 60.0
var _sky: float = 0.0          # frames to wait for the physics world after a teleport
var _grounded: bool = false
var _last_basis: Array = [Basis(), Basis()]
var _last_hand_local: Array = [Vector3.INF, Vector3.INF]
var _last_head: Vector3 = Vector3.ZERO
var _head_ok: bool = false       # _last_head is valid (false right after a teleport)
var noclip: bool = false         # owner menu
var fly: bool = false            # owner menu
var gravity_scale: float = 1.0   # owner menu (low gravity)
var ground_fn: Callable = Callable()
var ropes: Array = []                  # ropes you can grab in the current place
var grip: Array = [0.0, 0.0]           # how hard each grip is squeezed (0..1)
var debug_grip = null                  # tests: force the grips
var _rope_hold: Array = [null, null]   # per hand: [rope, s] while holding a rope
var _rope_prev_local: Array = [Vector3.ZERO, Vector3.ZERO]
var _rope_vel: Vector3 = Vector3.ZERO
var _rope_launch: Vector3 = Vector3.ZERO   # height of solid terrain at (x, z) - nothing can go under it
var _shape := SphereShape3D.new()
var _sweep_shape := SphereShape3D.new()
var _q := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	loco = GorillaLocomotion.new()
	if xr_active:
		camera = XRCamera3D.new()
	else:
		camera = Camera3D.new()
		camera.position = Vector3(0.0, 1.0, 0.0)
	camera.name = "Camera"
	camera.near = 0.04
	camera.far = 500.0
	add_child(camera)
	if xr_active:
		left_hand = _make_xr_hand(&"left_hand")
		right_hand = _make_xr_hand(&"right_hand")
		for t in [&"left_hand", &"right_hand"]:
			var a := XRController3D.new()
			a.tracker = t
			a.pose = &"aim"
			add_child(a)
			aims.append(a)
	else:
		left_hand = _make_fake_hand(Vector3(-0.28, 0.45, -0.35))
		right_hand = _make_fake_hand(Vector3(0.28, 0.45, -0.35))
	for i in 2:
		var f := Node3D.new()
		f.name = "HandL" if i == 0 else "HandR"
		add_child(f)
		fists.append(f)
	arms = PlayerArms.new()
	arms.keep_materials = true           # the model's own fur texture
	if not arms.build(self, "res://models/player_arms_gilla.glb"):
		arms = null


## Orientation of hand i in rig space: the aim pose in VR (its -Z is where the hand points, +Y is
## the thumb side), the hand node itself on desktop.
func hand_basis(i: int) -> Basis:
	if aims.size() == 2 and (aims[i] as XRController3D).get_has_tracking_data():
		var ab: Basis = aims[i].transform.basis
		if _good_basis(ab):
			_last_basis[i] = ab.orthonormalized()
			return _last_basis[i]
	var gb: Basis = (left_hand if i == 0 else right_hand).transform.basis
	if _good_basis(gb):
		_last_basis[i] = gb.orthonormalized()
	return _last_basis[i]


## A controller held right up against the headset (grabbing your head or chest) can lose tracking
## and report garbage for a frame: zero, squashed or NaN rotations, or a position that jumps. Those
## frames are ignored so they can never reach the physics or the arm solver.
func _good_basis(b: Basis) -> bool:
	return b.is_finite() and absf(b.determinant()) > 0.5


func _good_hand(i: int, p: Vector3) -> bool:
	if not p.is_finite() or p.length() > 4.0:
		return false
	var ok: bool = _last_hand_local[i] == Vector3.INF or p.distance_to(_last_hand_local[i]) < 0.8
	_last_hand_local[i] = p
	return ok


func _make_xr_hand(tracker_name: StringName) -> XRController3D:
	var hand := XRController3D.new()
	hand.tracker = tracker_name
	hand.pose = &"grip"
	add_child(hand)
	return hand


func _make_fake_hand(local_pos: Vector3) -> Node3D:
	var hand := Node3D.new()
	hand.position = local_pos
	add_child(hand)
	return hand


# ----------------------------------------------------------------- helpers

func head_pos2() -> Vector2:
	var c: Vector3 = camera.global_position
	return Vector2(c.x, c.z)


func fist_world(i: int) -> Vector3:
	return _tracked_world[i]


## Puts the player's head above point p (x, z) standing on whatever is below.
## `from_y`: look for the ground below this height (to land inside a house, not on its roof).
## `sky`: start this many metres above the ground and fall down.
func teleport_to(p: Vector2, yaw: float = NAN, from_y: float = NAN, sky: float = 0.0) -> void:
	if xr_active and camera.position == Vector3.ZERO:
		_pending_tp = [p, yaw, from_y, sky]       # the head is not tracked yet: its real spot in the room is unknown
	if not is_nan(yaw):
		rotation.y = yaw
	var c: Vector3 = camera.global_position
	global_position += Vector3(p.x - c.x, 0.0, p.y - c.z)
	vel = Vector3.ZERO
	loco.reset_pending()
	_drop_from = 60.0 if is_nan(from_y) else from_y
	ground_h = _ground_below(Vector3(camera.global_position.x, _drop_from, camera.global_position.z))
	if ground_h <= NO_GROUND:
		_wait_ground = 30      # colliders not in the physics space yet: hold still until they are
		ground_h = global_position.y - _base_floor()
	_sky = sky
	global_position.y = _floor_y() + sky
	_head_ok = false


func reset_motion() -> void:
	vel = Vector3.ZERO
	pinned = [false, false]
	loco.reset_pending()
	if xr_active:
		_stand_h = maxf(camera.position.y, 1.2)
		_calib_t = 0.0
		_drop = clampf(_stand_h * Config.EYE_DROP_FRAC, 0.35, 1.6)
		_last_offset = _offset()


func rotate_about_head(angle: float) -> void:
	var head := Vector3(camera.position.x, 0.0, camera.position.z)
	transform = (transform * Transform3D(Basis(), head) * Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * Transform3D(Basis(), -head)).orthonormalized()
	loco.turn(angle)
	loco.reset_pending()
	_head_ok = false


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotation.y -= event.relative.x * 0.003
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * 0.003, -1.4, 1.4)


# -------------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if not _pending_tp.is_empty() and camera.position != Vector3.ZERO:
		var tp: Array = _pending_tp
		_pending_tp = []
		rotation.y = 0.0
		reset_motion()
		teleport_to(tp[0], tp[1], tp[2], tp[3])
	if _wait_ground > 0:
		_wait_ground -= 1
		var g: float = _ground_below(Vector3(camera.global_position.x, _drop_from, camera.global_position.z))
		if g > NO_GROUND:
			_wait_ground = 0
			ground_h = g
			global_position.y = _floor_y() + _sky
		_update_arms()
		return
	if enabled:
		if xr_active:
			_vr_move(delta)
		else:
			_desktop_move(delta)
	_update_arms()


func _vr_move(delta: float) -> void:
	calibrate(camera.position.y, delta)
	apply_height_lock()
	_snap_turn((right_hand as XRController3D).get_vector2("primary").x)
	var lp: Vector3 = left_hand.position
	var rp: Vector3 = right_hand.position
	var sane: bool = _good_hand(0, lp) and _good_hand(1, rp) and camera.position.is_finite()
	var tracked: bool = sane and (left_hand as XRController3D).get_has_tracking_data() and (right_hand as XRController3D).get_has_tracking_data() and camera.position != Vector3.ZERO
	if not tracked:
		# Controllers asleep or the headset not tracked yet: hands do nothing (an untracked
		# controller reports the floor of the room, which would grab the ground from below).
		loco.reset_pending()
		if lp.is_finite() and rp.is_finite():
			_tracked_world = [global_transform * lp, global_transform * rp]
		_fall(delta)
		_settle(Vector2(global_position.x, global_position.z))
		for i in 2:
			var ht: Transform3D = (left_hand if i == 0 else right_hand).transform
			if ht.origin.is_finite() and _good_basis(ht.basis):
				fists[i].transform = ht
		return
	for i in 2:
		grip[i] = clampf(((left_hand if i == 0 else right_hand) as XRController3D).get_float("grip"), 0.0, 1.0)
	gorilla_step(delta, [left_hand.position * 1.0, right_hand.position * 1.0])
	for i in 2:
		# The drawn hand is exactly where your controller is, always - even when the physics hand is
		# stopped by the ground or a wall - so the arms never jitter or get yanked by a hard hit.
		var ht: Transform3D = (left_hand if i == 0 else right_hand).transform
		if ht.origin.is_finite() and _good_basis(ht.basis):
			fists[i].transform = ht


func _snap_turn(turn_x: float) -> void:
	if absf(turn_x) > 0.7 and _turn_ready:
		rotate_about_head(-signf(turn_x) * deg_to_rad(Config.SNAP_TURN_DEG))
		_turn_ready = false
	elif absf(turn_x) < 0.35:
		_turn_ready = true


## Arm-swing locomotion (gorilla_locomotion.gd, a port of GorillaLocomotion by Another-Axiom, MIT).
## `locals` holds the two hand positions in the rig's own space (left, right).
func gorilla_step(delta: float, locals: Array) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	loco.space = space
	var hands: Array = [global_transform * (locals[0] as Vector3), global_transform * (locals[1] as Vector3)]
	if ground_fn.is_valid():
		# A heightmap is only a skin: keep hands (and where they are stuck) on top of it, never under.
		for i in 2:
			var h: Vector3 = hands[i]
			var g: float = ground_fn.call(h.x, h.z)
			if h.y < g:
				hands[i] = Vector3(h.x, g, h.z)
			var f: Vector3 = loco._last_hand[i]
			var gf: float = ground_fn.call(f.x, f.z) + Config.HAND_RADIUS
			if f.y < gf:
				loco._last_hand[i] = Vector3(f.x, gf, f.z)
	_tracked_world = [hands[0], hands[1]]
	var before_xz := Vector2(global_position.x, global_position.z)
	if _rope_step(delta, hands, locals, before_xz):
		return
	var move: Vector3 = loco.step(delta, global_position, camera.global_position, hands)
	if _rope_launch != Vector3.ZERO:
		vel = _rope_launch
		loco.velocity = _rope_launch
		_rope_launch = Vector3.ZERO
	global_position += move
	pinned = [loco.touching[0], loco.touching[1]]
	vel = loco.velocity
	if not (pinned[0] or pinned[1]):
		_fall(delta)
		loco.velocity = vel
	var before_settle: Vector3 = global_position
	_settle(before_xz)
	# Corrections (head bumping a wall, stepping a curb) are not pushes: keep them out of the jump.
	loco.shift(global_position - before_settle)
	for i in 2:
		_tap_cd[i] = maxf(0.0, _tap_cd[i] - delta)
		if pinned[i] and not _was_touching[i] and _tap_cd[i] <= 0.0:
			_tap_cd[i] = TAP_COOLDOWN
			hand_tapped.emit(i, clampf(loco.velocity.length() * 0.2 + 0.3, 0.2, 1.0), loco.follower[i])
			if xr_active:
				((left_hand if i == 0 else right_hand) as XRController3D).trigger_haptic_pulse(&"haptic", 120.0, 0.35, 0.06, 0.0)
		_was_touching[i] = pinned[i]


## Gravity and air drag while no hand touches anything.
func _fall(delta: float) -> void:
	if fly:
		vel *= maxf(0.0, 1.0 - 3.0 * delta)
		global_position += vel * delta
		return
	vel.y -= Config.GRAVITY * gravity_scale * delta
	var drag: float = maxf(0.0, 1.0 - Config.AIR_DRAG * delta)
	vel.x *= drag
	vel.z *= drag
	global_position += vel * delta


## Ropes: a squeezed grip on a rope locks that hand to the rope. While holding, you hang from the
## rope (no gravity, no ground) and moving your hand moves you instead: pull down to climb, swing
## with it. Let go and you keep the swing's speed. Returns true while holding.
func _rope_step(delta: float, hands: Array, locals: Array, before_xz: Vector2) -> bool:
	if debug_grip != null:
		grip = [float(debug_grip[0]), float(debug_grip[1])]
	var any: bool = false
	for i in 2:
		var h = _rope_hold[i]
		if h != null and float(grip[i]) < 0.35:
			(h[0]).release(h[1])
			_rope_hold[i] = null
			if _rope_hold[0] == null and _rope_hold[1] == null:
				_rope_launch = _rope_vel * 1.15 + Vector3.UP * 0.4     # fly off with the swing
				loco.reset_pending()
		elif h == null and float(grip[i]) > 0.6:
			for r in ropes:
				var ns: Array = r.nearest(hands[i])
				if float(ns[1]) < 0.28:
					_rope_hold[i] = [r, float(ns[0])]
					r.grab(float(ns[0]), vel)
					_rope_prev_local[i] = locals[i]
					break
		if _rope_hold[i] != null:
			any = true
	if not any:
		return false
	# hang from the rope: put the holding hand(s) on their rope points
	var corr := Vector3.ZERO
	var n: int = 0
	for i in 2:
		var h = _rope_hold[i]
		if h == null:
			continue
		var target: Vector3 = (h[0]).point(h[1])
		corr += target - (hands[i] as Vector3)
		n += 1
		# swinging your arm sideways pumps the rope the other way a little
		var ld: Vector3 = global_transform.basis * ((locals[i] as Vector3) - (_rope_prev_local[i] as Vector3))
		(h[0]).push(h[1], -ld * 0.25)
		_rope_prev_local[i] = locals[i]
	corr /= float(n)
	var before: Vector3 = global_position
	global_position += corr
	_settle(before_xz)
	var moved: Vector3 = (global_position - before) / maxf(delta, 0.001)
	_rope_vel = _rope_vel.lerp(moved, 0.35)
	vel = Vector3.ZERO
	loco.reset_pending()
	pinned = [_rope_hold[0] != null, _rope_hold[1] != null]
	return true


## Head collision + standing: sweep the head from where it was last frame (it slides along walls
## instead of tunnelling in and being shoved back out), find the surface under it and keep the
## virtual feet on it (stepping up curbs and stairs smoothly, sliding along anything taller).
func _settle(prev_xz: Vector2) -> void:
	if noclip:
		_head_ok = false
		ground_h = _ground_below(camera.global_position)
		if fly:
			return
		if global_position.y < _floor_y():
			global_position.y = _floor_y()
			vel.y = maxf(vel.y, 0.0)
		return
	_sweep_head()
	_push_head_out()
	var head: Vector3 = camera.global_position
	var feet_y: float = global_position.y - _base_floor()
	var g: float = _ground_below(head)
	if g <= NO_GROUND:
		# Nothing below the head: if a floor is just above it we sank through - stand back on it.
		var above: float = _ground_below(head + Vector3.UP * 2.5)
		if above > NO_GROUND and above > head.y - 1.0:
			g = above
			global_position.y = g + _base_floor()
	if g > feet_y + Config.STEP_UP and g > ground_h + 0.05:
		# Too tall to step onto: slide along the ledge (keep whichever axis is still free).
		var now := Vector2(global_position.x, global_position.z)
		var ok: bool = false
		for cand: Vector2 in [Vector2(prev_xz.x, now.y), Vector2(now.x, prev_xz.y)]:
			global_position.x = cand.x
			global_position.z = cand.y
			var g2: float = _ground_below(camera.global_position)
			if g2 <= feet_y + Config.STEP_UP or g2 <= ground_h + 0.05:
				g = g2
				ok = true
				if cand.x == prev_xz.x:
					vel.x = 0.0
				else:
					vel.z = 0.0
				break
		if not ok:
			global_position.x = prev_xz.x
			global_position.z = prev_xz.y
			g = _ground_below(camera.global_position)
			vel.x = 0.0
			vel.z = 0.0
		loco.velocity = vel
	ground_h = g
	var fy: float = _floor_y()
	if _grounded and not fly and global_position.y > fy and global_position.y - fy < 0.3 and vel.y < 0.6:
		# walking down a slope or off a low step: stay on the ground instead of hopping down it
		# in little falls (that made the view bob and shake on the hills)
		global_position.y = fy
		_grounded = true
	else:
		_grounded = false
	if fly:
		if global_position.y < fy:
			global_position.y = fy
	elif global_position.y < fy:
		var under: float = fy - global_position.y
		if under > 0.05 and vel.y > -1.5:
			# Stepping up a curb or a stair: rise quickly but not in one frame (no jolt).
			var dt: float = get_process_delta_time()
			global_position.y += minf(under, maxf(under * minf(1.0, 16.0 * dt), 1.5 * dt))
		else:
			global_position.y = fy
		_grounded = true
		if vel.y < 0.0:
			vel.y = 0.0
			loco.velocity.y = 0.0
		var flat := Vector2(vel.x, vel.z).move_toward(Vector2.ZERO, Config.GROUND_FRICTION * get_process_delta_time())
		vel.x = flat.x
		vel.z = flat.y
		loco.velocity = vel
	var c: Vector3 = camera.global_position
	var off := Vector2(c.x, c.z) - bound_center
	if off.length() > bound_radius:
		var fixed: Vector2 = bound_center + off.normalized() * bound_radius
		global_position += Vector3(fixed.x - c.x, 0.0, fixed.y - c.z)
	_last_head = camera.global_position
	_head_ok = true


## Sweep the head sphere from last frame's spot to where it is now; stop at the first wall and
## slide the rest of the way along it. Velocity into the wall is dropped (no sticking, no bounce).
func _sweep_head() -> void:
	if not _head_ok:
		return
	var now: Vector3 = camera.global_position
	var m: Vector3 = now - _last_head
	if m.length() < 0.0005 or m.length() > 3.0:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_sweep_shape.radius = Config.HEAD_RADIUS * 0.97
	_q.shape = _sweep_shape
	_q.collision_mask = 1
	var start: Vector3 = _last_head
	var target: Vector3 = now
	for it in 3:
		var mv: Vector3 = target - start
		if mv.length() < 0.0005:
			break
		_q.transform = Transform3D(Basis(), start)
		_q.motion = mv
		var res: PackedFloat32Array = space.cast_motion(_q)
		if res.size() < 2 or res[0] >= 1.0:
			start = target
			break
		var stop: Vector3 = start + mv * res[0]
		# the wall's normal at the stop point
		_q.transform = Transform3D(Basis(), stop + mv.normalized() * 0.01)
		_q.motion = Vector3.ZERO
		var info: Dictionary = space.get_rest_info(_q)
		_q.motion = Vector3.ZERO
		if info.is_empty():
			start = stop
			break
		var n: Vector3 = (info["normal"] as Vector3).normalized()
		var rest: Vector3 = (target - stop).slide(n)
		start = stop
		target = stop + rest
		var into: float = vel.dot(n)
		if into < 0.0:
			vel -= n * into
			loco.velocity = vel
	if start.distance_to(now) > 0.0001:
		global_position += start - now


## Backup for anything the sweep missed (the real head leaning into a wall in the room).
func _push_head_out() -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_shape.radius = Config.HEAD_RADIUS
	_q.shape = _shape
	_q.collision_mask = 1
	_q.motion = Vector3.ZERO
	for it in 4:
		_q.transform = Transform3D(Basis(), camera.global_position)
		var info: Dictionary = space.get_rest_info(_q)
		if info.is_empty():
			return
		var n: Vector3 = (info["normal"] as Vector3).normalized()
		var pt: Vector3 = info["point"]
		var out: float = (camera.global_position - pt).dot(n)
		var push: float = Config.HEAD_RADIUS - out + 0.002
		if push <= 0.0:
			return
		global_position += n * minf(push, 0.12)
		var into: float = vel.dot(n)
		if into < 0.0:
			vel -= n * into       # slide along it instead of pressing into it every frame
			loco.velocity = vel


## Height of the first surface under point p (a thin body column straight down).
func _ground_below(p: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_ray.from = p
	_ray.to = p + Vector3.DOWN * 220.0
	_ray.collision_mask = 1
	var hit: Dictionary = space.intersect_ray(_ray)
	if hit.is_empty():
		return NO_GROUND
	return (hit["position"] as Vector3).y


## Rig height that keeps the virtual feet on the ground under the head.
func _floor_y() -> float:
	return ground_h + _base_floor()


func _base_floor() -> float:
	return _offset() if xr_active else 0.0


## Vertical offset that keeps your VIRTUAL head height fixed above the ground whatever your real
## head does. The only things that move you are your hands pushing off the world.
func _offset() -> float:
	return _stand_h - _drop - camera.position.y


func apply_height_lock() -> void:
	var off: float = _offset()
	global_position.y += off - _last_offset
	loco.shift(Vector3(0.0, off - _last_offset, 0.0))
	_last_offset = off


## Auto height calibration: learns your standing height for a few seconds after a spawn, then freezes.
func calibrate(head_y: float, delta: float) -> void:
	if _calib_t < Config.CALIB_SECONDS:
		_calib_t += delta
		if head_y > _stand_h:
			_stand_h = minf(lerpf(_stand_h, head_y, minf(delta * 8.0, 1.0)), 2.2)
	var target: float = clampf(_stand_h * Config.EYE_DROP_FRAC, 0.35, 1.6)
	_drop = move_toward(_drop, target, delta * 0.25)


func _desktop_move(delta: float) -> void:
	var stick: Vector2 = sim_input
	if DisplayServer.get_name() != "headless":
		if Input.is_key_pressed(KEY_W): stick.y += 1.0
		if Input.is_key_pressed(KEY_S): stick.y -= 1.0
		if Input.is_key_pressed(KEY_D): stick.x += 1.0
		if Input.is_key_pressed(KEY_A): stick.x -= 1.0
	stick = stick.limit_length(1.0)
	var before := Vector2(global_position.x, global_position.z)
	var locs: Array = [left_hand.position * 1.0, right_hand.position * 1.0]
	_tracked_world = [global_transform * locs[0], global_transform * locs[1]]
	if _rope_step(delta, [_tracked_world[0], _tracked_world[1]], locs, before):
		return
	if _rope_launch != Vector3.ZERO:
		vel = _rope_launch
		_rope_launch = Vector3.ZERO
	if stick != Vector2.ZERO:
		var fwd: Vector3 = -camera.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
		var right: Vector3 = fwd.cross(Vector3.UP).normalized()
		global_position += (fwd * stick.y + right * stick.x) * Config.DESKTOP_SPEED * delta
	_fall(delta)
	_tracked_world = [global_transform * left_hand.position, global_transform * right_hand.position]
	_settle(before)


func _update_arms() -> void:
	if not xr_active:
		for i in 2:
			fists[i].transform = (left_hand if i == 0 else right_hand).transform
	if arms == null:
		return
	var fwd: Vector3 = -camera.transform.basis.z
	if Vector2(fwd.x, fwd.z).length() > 0.25:
		_yaw = atan2(-fwd.x, -fwd.z)
	# each finger has its own button: trigger = pointer finger, grip = second finger,
	# Y (left) / B (right) = thumb
	for i in 2:
		var want: Array = [0.0, 0.0, 0.0]
		if xr_active:
			var ctl: XRController3D = (left_hand if i == 0 else right_hand) as XRController3D
			want = [clampf(ctl.get_float("trigger"), 0.0, 1.0), clampf(ctl.get_float("grip"), 0.0, 1.0), 1.0 if ctl.is_button_pressed("by_button") else 0.0]
		if debug_curl != null:
			var dc: float = float(debug_curl[i])
			want = [dc, dc, dc]
		for f in 3:
			_curl[i][f] = move_toward(float(_curl[i][f]), float(want[f]), 0.2)
	arms.update(self, _yaw, _curl)
