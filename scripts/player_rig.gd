extends XROrigin3D
## The player: a VR rig that moves like a gorilla.
##   Push your fists against the ground, trees, rocks or pylons and pull/push your arms
##   to move yourself. Let go while swinging and you keep your momentum (and fly if you
##   push down hard). Right stick snap-turns for comfort.
## Without a headset it falls back to keyboard + mouse (WASD, Shift, mouse look) so the
## game can be tested on a desktop.

const Config = preload("res://scripts/config.gd")
const GorillaLocomotion = preload("res://scripts/gorilla_locomotion.gd")

var xr_active: bool = false
var obstacles = null                 # ObstacleGrid
var bound_center: Vector2 = Vector2.ZERO
var bound_radius: float = Config.MAP_RADIUS
var enabled: bool = true
var stamina: float = Config.STAMINA_MAX   # desktop sprint only
var sprinting: bool = false

# Movement input injected from outside (used by the automated tests).
var sim_input: Vector2 = Vector2.ZERO
var sim_sprint: bool = false

var camera: Camera3D
var left_hand: Node3D = null
var right_hand: Node3D = null
var fists: Array[Node3D] = []       # the visible fists (virtual hands) - these are what touch things
var hud_anchor: Node3D

# Gorilla locomotion state
var vel: Vector3 = Vector3.ZERO
var pinned: Array[bool] = [false, false]
var loco = null                      # GorillaLocomotion (hand-follower physics)
var _tracked_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

# Body model

var _exhausted: bool = false
var _turn_ready: bool = true
var _stand_h: float = 1.6      # estimated standing eye height (auto-calibrated)
var _drop: float = 0.6         # current ground raise, follows _stand_h
var _last_offset: float = 0.0
var _calib_t: float = 0.0       # seconds spent calibrating since the last respawn


func _ready() -> void:
	loco = GorillaLocomotion.new()
	if xr_active:
		camera = XRCamera3D.new()
	else:
		camera = Camera3D.new()
		camera.position = Vector3(0.0, 1.7, 0.0)
	camera.name = "Camera"
	camera.near = 0.05
	camera.far = 400.0
	add_child(camera)
	# Head torch: a soft cone of light from the forehead, bright enough to see by, not to flood the scene.
	var torch := SpotLight3D.new()
	torch.name = "HeadTorch"
	torch.light_color = Color(1.0, 0.93, 0.78)
	torch.light_energy = 2.2
	torch.spot_range = 20.0
	torch.spot_angle = 30.0
	torch.spot_angle_attenuation = 1.6
	torch.spot_attenuation = 1.0
	torch.shadow_enabled = false
	camera.add_child(torch)

	if xr_active:
		left_hand = _make_xr_hand(&"left_hand")
		right_hand = _make_xr_hand(&"right_hand")
		hud_anchor = left_hand
	else:
		left_hand = _make_fake_hand(Vector3(-0.3, 1.0, -0.35))
		right_hand = _make_fake_hand(Vector3(0.3, 1.0, -0.35))
	for i in 2:
		var fist := Node3D.new()
		fist.name = "FistL" if i == 0 else "FistR"
		add_child(fist)
		fists.append(fist)
		hud_anchor = Node3D.new()
		hud_anchor.position = Vector3(-0.3, -0.22, -0.65)
		hud_anchor.rotation_degrees = Vector3(70.0, 0.0, 0.0)
		camera.add_child(hud_anchor)
	_build_body()


# ------------------------------------------------------------------- model
# The player is the grey ape (models/player_ape.glb, rigged, no legs, no head: the camera is the head).
# The model sits under the headset and turns with it. Each arm is solved with two-bone IK so the
# hand lands exactly on your fist, the hand takes the controller's rotation and the fingers curl with
# the grip button.

const APE_PATH := "res://models/player_ape.glb"
const APE_EYE := Vector3(0.0, 0.515, 0.10)     # where the eyes would be, in the model's own space
const APE_PALM := 0.075                        # wrist -> palm centre (the controller grip sits in the palm)
const APE_MAX_STRETCH := 1.35

var _ape: Node3D = null
var _sk: Skeleton3D = null
var _bi: Dictionary = {}
var _rest_g: Dictionary = {}                   # bone name -> global rest transform (model space)
var _yaw: float = 0.0
var _curl: Array[float] = [0.0, 0.0]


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


func _build_body() -> void:
	var scene: PackedScene = load(APE_PATH) as PackedScene
	if scene == null:
		push_warning("player ape model missing")
		return
	_ape = scene.instantiate() as Node3D
	add_child(_ape)
	var found: Array = _ape.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return
	_sk = found[0] as Skeleton3D
	for i in _sk.get_bone_count():
		_bi[_sk.get_bone_name(i)] = i
		_rest_g[_sk.get_bone_name(i)] = _sk.get_bone_global_rest(i)
	for m in _ape.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0


func _set_bone(name: String, rot: Basis, scl: float) -> void:
	var i: int = _bi[name]
	_sk.set_bone_pose_rotation(i, rot.orthonormalized().get_rotation_quaternion())
	_sk.set_bone_pose_scale(i, Vector3(scl, scl, scl))


## Two-bone arm IK in model space for one hand. i: 0 = left controller, 1 = right controller.
## The model faces +Z while the player faces -Z, so the model's +X side ("R") is the player's left.
func _solve_arm(i: int) -> void:
	var sfx: String = "R" if i == 0 else "L"
	var side_x: float = 1.0 if i == 0 else -1.0
	var k: float = -1.0 if i == 0 else 1.0                        # hand chirality
	var ctrl: Node3D = left_hand if i == 0 else right_hand
	var m: Basis = _ape.transform.basis
	var inv: Transform3D = _ape.transform.affine_inverse()
	var cb: Basis = ctrl.transform.basis.orthonormalized()
	var fg: Vector3 = -cb.z                                       # fingers
	var th: Vector3 = cb.y                                        # thumb
	var bt: Basis = m.inverse() * Basis(th, fg, th.cross(fg) * k)
	var hand_rest: Transform3D = _rest_g["hand_" + sfx]
	var d_r: Vector3 = hand_rest.basis.y.normalized()
	var th_r: Vector3 = (_rest_g["thumb_1_" + sfx] as Transform3D).origin - hand_rest.origin
	th_r = (th_r - d_r * th_r.dot(d_r)).normalized()
	var bm: Basis = Basis(th_r, d_r, th_r.cross(d_r) * k)
	var rot: Basis = (bt * bm.transposed()).orthonormalized()
	var bh: Basis = rot * hand_rest.basis                         # wanted global hand orientation
	var fing_dir: Vector3 = (bh.y).normalized()
	var wrist: Vector3 = inv * (fists[i].position) - fing_dir * APE_PALM

	var ua_r: Transform3D = _rest_g["upper_arm_" + sfx]
	var fa_r: Transform3D = _rest_g["forearm_" + sfx]
	var s_pt: Vector3 = ua_r.origin
	var l1: float = (fa_r.origin - s_pt).length()
	var l2: float = (hand_rest.origin - fa_r.origin).length()
	var to: Vector3 = wrist - s_pt
	var dist: float = to.length()
	if dist < 0.01:
		return
	var dir: Vector3 = to / dist
	var st: float = clampf(dist / ((l1 + l2) * 0.998), 1.0, APE_MAX_STRETCH)
	var a1: float = l1 * st
	var a2: float = l2 * st
	var dc: float = clampf(dist, absf(a1 - a2) + 0.002, a1 + a2 - 0.001)
	var along: float = (a1 * a1 - a2 * a2 + dc * dc) / (2.0 * dc)
	var h: float = sqrt(maxf(a1 * a1 - along * along, 0.0))
	var hint := Vector3(side_x * 0.5, -0.45, -0.75)               # elbows go back, out and down
	var pole: Vector3 = hint - dir * hint.dot(dir)
	if pole.length() < 0.01:
		pole = Vector3.DOWN
	pole = pole.normalized()
	var elbow: Vector3 = s_pt + dir * along + pole * h
	var wrist_pt: Vector3 = wrist
	if dist > a1 + a2:
		wrist_pt = s_pt + dir * (a1 + a2)

	var sh_b: Basis = (_rest_g["shoulder_" + sfx] as Transform3D).basis
	var bu: Basis = Basis(Quaternion(ua_r.basis.y.normalized(), (elbow - s_pt).normalized())) * ua_r.basis
	_set_bone("upper_arm_" + sfx, sh_b.transposed() * bu, st)
	var bf: Basis = Basis(Quaternion(fa_r.basis.y.normalized(), (wrist_pt - elbow).normalized())) * fa_r.basis
	_set_bone("forearm_" + sfx, bu.transposed() * bf, 1.0)
	_set_bone("hand_" + sfx, bf.transposed() * bh, 1.0 / st)

	# Fingers curl toward the palm with the grip button.
	var g: float = _curl[i]
	var palm_n: Vector3 = (th_r.cross(d_r) * k)
	var sgn: float = signf(palm_n.dot(hand_rest.basis.z))
	if sgn == 0.0:
		sgn = 1.0
	for f in ["index", "middle"]:
		var amts: Array = [0.9, 1.1, 0.8]
		for j in 3:
			_curl_bone("%s_%d_%s" % [f, j + 1, sfx], float(amts[j]) * g * sgn)
	_curl_bone("thumb_1_" + sfx, 0.5 * g * sgn)
	_curl_bone("thumb_2_" + sfx, 0.7 * g * sgn)


func _curl_bone(name: String, ang: float) -> void:
	var i: int = _bi[name]
	var q: Quaternion = _sk.get_bone_rest(i).basis.get_rotation_quaternion()
	_sk.set_bone_pose_rotation(i, q * Quaternion(Vector3.RIGHT, ang))


## Your real arms are short, so the virtual fists reach further: a normal swing of the arms
## down and back is enough to touch the ground. Scaled about the shoulders.
func _virtual_hand(hand_local: Vector3) -> Vector3:
	var c: Vector3 = camera.position
	var shoulder := Vector3(c.x, c.y - 0.22, c.z)
	return shoulder + (hand_local - shoulder) * Config.ARM_SCALE


func fist_world(i: int) -> Vector3:
	return _tracked_world[i]     # where the real hand is (used for punching buttons)


func _update_body() -> void:
	if not xr_active:
		for i in 2:
			fists[i].transform = (left_hand if i == 0 else right_hand).transform
	if _ape == null or _sk == null:
		return
	var fwd: Vector3 = -camera.transform.basis.z
	if Vector2(fwd.x, fwd.z).length() > 0.25:
		_yaw = atan2(-fwd.x, -fwd.z)
	var rot := Basis(Vector3.UP, _yaw + PI)
	_ape.transform = Transform3D(rot, camera.position - rot * APE_EYE)
	for i in 2:
		var ctrl: Node3D = left_hand if i == 0 else right_hand
		var target: float = 0.0
		if xr_active:
			target = clampf((ctrl as XRController3D).get_float("grip"), 0.0, 1.0)
		_curl[i] = move_toward(_curl[i], target, 0.2)
		_solve_arm(i)


# ----------------------------------------------------------------- helpers

func head_pos2() -> Vector2:
	var c: Vector3 = camera.global_position
	return Vector2(c.x, c.z)


func head_forward2() -> Vector2:
	var f: Vector3 = -camera.global_transform.basis.z
	var v := Vector2(f.x, f.z)
	if v.length() < 0.01:
		return Vector2(0.0, -1.0)
	return v.normalized()


func teleport_to(p: Vector2) -> void:
	var c: Vector3 = camera.global_position
	global_position += Vector3(p.x - c.x, 0.0, p.y - c.z)
	loco.reset_pending()


func reset_motion() -> void:
	vel = Vector3.ZERO
	pinned = [false, false]
	loco.reset_pending()
	if xr_active:
		_stand_h = maxf(camera.position.y, 1.2)
		_calib_t = 0.0
		_drop = clampf(_stand_h * Config.EYE_DROP_FRAC, 0.35, 1.6)
		_last_offset = _offset()
	global_position.y = _floor_y()


func rotate_about_head(angle: float) -> void:
	var head := Vector3(camera.position.x, 0.0, camera.position.z)
	var to_head := Transform3D(Basis(), head)
	var back := Transform3D(Basis(), -head)
	var rot := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
	transform = (transform * to_head * rot * back).orthonormalized()
	loco.turn(angle)
	loco.reset_pending()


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
	_process_move(delta)
	_update_body()


func _process_move(delta: float) -> void:
	if not enabled:
		return

	if xr_active:
		calibrate(camera.position.y, delta)
		apply_height_lock()
		var turn_x: float = (right_hand as XRController3D).get_vector2("primary").x
		_snap_turn(turn_x)
		var virtual: Array = [_virtual_hand(left_hand.position), _virtual_hand(right_hand.position)]
		gorilla_step(delta, virtual)
		# The visible fists are the hand followers: they stay on the surface they touched.
		for i in 2:
			fists[i].transform = Transform3D((left_hand if i == 0 else right_hand).transform.basis, to_local(loco.follower[i]))
	else:
		_desktop_move(delta)


func _snap_turn(turn_x: float) -> void:
	if absf(turn_x) > 0.7 and _turn_ready:
		rotate_about_head(-signf(turn_x) * deg_to_rad(Config.SNAP_TURN_DEG))
		_turn_ready = false
	elif absf(turn_x) < 0.35:
		_turn_ready = true


## Arm-swing locomotion (see gorilla_locomotion.gd, a port of GorillaLocomotion by Another-Axiom,
## MIT). `locals` holds the two hand positions in the rig's own space (left, right).
func gorilla_step(delta: float, locals: Array) -> void:
	loco.ground_y = 0.0
	loco.obstacles = obstacles
	var hands: Array = [global_transform * (locals[0] as Vector3), global_transform * (locals[1] as Vector3)]
	_tracked_world = [hands[0], hands[1]]
	var move: Vector3 = loco.step(delta, global_position, camera.global_position, hands)
	global_position += move
	pinned = [loco.touching[0], loco.touching[1]]
	if global_position.y < _floor_y():
		global_position.y = _floor_y()
	vel = loco.velocity
	if not (pinned[0] or pinned[1]):
		_fly(delta)
		loco.velocity = vel
	_constrain()


## Height the rig rests at. In VR the rig sits EYE_DROP below the ground, so the ground is that
## much higher relative to your real floor: your fists, exactly where your real hands are,
## reach it with a short reach down instead of a deep bend (this is how Gorilla Tag feels:
## you are a shorter, ape-sized body).
func _floor_y() -> float:
	return _offset() if xr_active else 0.0


## Vertical offset that keeps your VIRTUAL head height fixed above the ground whatever your real
## head does: stand on a chair, go on tiptoes or crouch and the player model does not move. The
## only things that move you are your hands pushing off the ground, walls and objects.
func _offset() -> float:
	return _stand_h - _drop - camera.position.y


## Call once per frame in VR before the locomotion step.
func apply_height_lock() -> void:
	var off: float = _offset()
	global_position.y += off - _last_offset
	_last_offset = off


## Auto height calibration. For the first few seconds after a (re)spawn it learns how tall you
## stand (your highest head height), then it FREEZES, so standing on a chair afterwards can't
## change anything. The ground is placed at a fixed fraction of that height.
func calibrate(head_y: float, delta: float) -> void:
	if _calib_t < Config.CALIB_SECONDS:
		_calib_t += delta
		if head_y > _stand_h:
			_stand_h = minf(lerpf(_stand_h, head_y, minf(delta * 8.0, 1.0)), 2.2)
	var target: float = clampf(_stand_h * Config.EYE_DROP_FRAC, 0.35, 1.6)
	_drop = move_toward(_drop, target, delta * 0.25)


func _fly(delta: float) -> void:
	vel.y -= Config.GRAVITY * delta
	var drag: float = maxf(0.0, 1.0 - Config.AIR_DRAG * delta)
	vel.x *= drag
	vel.z *= drag
	global_position += vel * delta
	if global_position.y <= _floor_y():
		global_position.y = _floor_y()
		if vel.y < 0.0:
			vel.y = 0.0
		var flat := Vector2(vel.x, vel.z).move_toward(Vector2.ZERO, Config.GROUND_FRICTION * delta)
		vel.x = flat.x
		vel.z = flat.y


func _desktop_move(delta: float) -> void:
	var stick: Vector2 = sim_input
	var want_sprint: bool = sim_sprint
	var turn_x: float = 0.0
	if DisplayServer.get_name() != "headless":
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			stick.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			stick.y -= 1.0
		if Input.is_key_pressed(KEY_D):
			stick.x += 1.0
		if Input.is_key_pressed(KEY_A):
			stick.x -= 1.0
		if Input.is_key_pressed(KEY_LEFT):
			turn_x = -1.0
		if Input.is_key_pressed(KEY_RIGHT):
			turn_x = 1.0
		want_sprint = want_sprint or Input.is_key_pressed(KEY_SHIFT)
		stick = stick.limit_length(1.0)
	if stick.length() < Config.DEADZONE:
		stick = Vector2.ZERO
	_snap_turn(turn_x)

	sprinting = false
	var speed: float = Config.WALK_SPEED
	if _exhausted and stamina >= Config.STAMINA_RESUME:
		_exhausted = false
	if want_sprint and stick != Vector2.ZERO and not _exhausted and stamina > 0.0:
		sprinting = true
		speed = Config.SPRINT_SPEED
		stamina = maxf(0.0, stamina - delta)
		if stamina <= 0.0:
			_exhausted = true
	else:
		stamina = minf(Config.STAMINA_MAX, stamina + delta * Config.STAMINA_REGEN)

	if stick != Vector2.ZERO:
		var fwd: Vector3 = -camera.global_transform.basis.z
		fwd.y = 0.0
		if fwd.length() < 0.01:
			fwd = Vector3(0.0, 0.0, -1.0)
		fwd = fwd.normalized()
		var right: Vector3 = fwd.cross(Vector3.UP).normalized()
		global_position += (fwd * stick.y + right * stick.x) * speed * delta
		_constrain()


func _constrain() -> void:
	var c: Vector3 = camera.global_position
	var p := Vector2(c.x, c.z)
	var fixed: Vector2 = p
	if obstacles != null:
		fixed = obstacles.resolve(fixed, Config.PLAYER_RADIUS, c.y)
		# The torso has no hitbox: only the head (here) and the hands collide.
	var off: Vector2 = fixed - bound_center
	if off.length() > bound_radius:
		fixed = bound_center + off.normalized() * bound_radius
	if not fixed.is_equal_approx(p):
		global_position += Vector3(fixed.x - p.x, 0.0, fixed.y - p.y)
