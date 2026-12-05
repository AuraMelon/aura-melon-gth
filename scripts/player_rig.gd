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

const PlayerApe = preload("res://scripts/player_ape.gd")
const APE_PATH := "res://models/player_ape.glb"                  # first person: no head (the headset is the head)
const APE_MIRROR_PATH := "res://models/player_ape_mirror.glb"    # full ape, only the lobby mirror camera sees it
const LAYER_MIRROR := 2          # visual layer 2 (bit value 2): the mirror's ape
const LAYER_FIRST := 4           # visual layer 3 (bit value 4): your own headless ape

var ape = null                   # first-person ape
var ape_mirror = null            # mirrored copy with a head
var _yaw: float = 0.0
var _curl: Array[float] = [0.0, 0.0]
var _support: float = 0.0       # height of the barrel / wall top you are standing on

# Owner mods
var fly_mode: bool = false
var fly_speed: float = 6.0
var noclip: bool = false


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
	ape = PlayerApe.new()
	if not ape.build(self, APE_PATH, Vector3(0.0, 0.515, 0.10), LAYER_FIRST, false):
		ape = null
	ape_mirror = PlayerApe.new()
	if ape_mirror.build(self, APE_MIRROR_PATH, Vector3(0.0, 0.515, 0.20), LAYER_MIRROR, true):
		ape_mirror.set_shown(false)
	else:
		ape_mirror = null
	# Your own eyes never see the mirror ape (its head would be around the camera); the mirror camera
	# never sees the headless one.
	camera.cull_mask = 0xFFFFF & ~LAYER_MIRROR


## The lobby mirror asks for its ape to be shown only while the mirror is being drawn.
func set_mirror_ape(on: bool) -> void:
	if ape_mirror != null:
		ape_mirror.set_shown(on)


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
	if ape == null:
		return
	var fwd: Vector3 = -camera.transform.basis.z
	if Vector2(fwd.x, fwd.z).length() > 0.25:
		_yaw = atan2(-fwd.x, -fwd.z)
	for i in 2:
		var ctrl: Node3D = left_hand if i == 0 else right_hand
		var target: float = 0.0
		if xr_active:
			target = clampf((ctrl as XRController3D).get_float("grip"), 0.0, 1.0)
		_curl[i] = move_toward(_curl[i], target, 0.2)
	ape.update(self, _yaw, _curl)
	if ape_mirror != null and ape_mirror.node.visible:
		ape_mirror.update(self, _yaw, _curl)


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
	_update_support()

	if xr_active:
		calibrate(camera.position.y, delta)
		apply_height_lock()
		var turn_x: float = (right_hand as XRController3D).get_vector2("primary").x
		_snap_turn(turn_x)
		if fly_mode:
			_fly_move(delta, (left_hand as XRController3D).get_vector2("primary"))
			for i in 2:
				fists[i].transform = (left_hand if i == 0 else right_hand).transform
			loco.reset_pending()
			return
		var virtual: Array = [_virtual_hand(left_hand.position), _virtual_hand(right_hand.position)]
		gorilla_step(delta, virtual)
		# The visible fists are the hand followers: they stay on the surface they touched.
		for i in 2:
			fists[i].transform = Transform3D((left_hand if i == 0 else right_hand).transform.basis, to_local(loco.follower[i]))
	else:
		_desktop_move(delta)


## Owner fly: the left stick moves you where you look, no gravity, no hand physics.
func _fly_move(delta: float, stick: Vector2) -> void:
	var b: Basis = camera.global_transform.basis
	var dir: Vector3 = (-b.z * stick.y + b.x * stick.x)
	if dir.length() > 1.0:
		dir = dir.normalized()
	vel = Vector3.ZERO
	loco.velocity = Vector3.ZERO
	global_position += dir * fly_speed * delta
	if global_position.y < _floor_y():
		global_position.y = _floor_y()
	_constrain()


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
	return _base_floor() + _support


func _base_floor() -> float:
	return _offset() if xr_active else 0.0


## Barrels, crates, walls and rocks are solid on top: if your feet are at (or just under) the top
## of one and your head is over it, you stand on it instead of sinking into it.
func _update_support() -> void:
	if obstacles == null:
		_support = 0.0
		return
	var feet: float = global_position.y - _base_floor()
	var c: Vector3 = camera.global_position
	var top: float = obstacles.surface_at(Vector2(c.x, c.z), feet + 0.3, 0.05)
	_support = maxf(top, 0.0)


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
		if fly_mode:
			_fly_move(delta, stick)
			return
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
		if not noclip:
			fixed = obstacles.resolve(fixed, Config.PLAYER_RADIUS, c.y)
		# The torso has no hitbox: only the head (here) and the hands collide.
	var off: Vector2 = fixed - bound_center
	if off.length() > bound_radius:
		fixed = bound_center + off.normalized() * bound_radius
	if not fixed.is_equal_approx(p):
		global_position += Vector3(fixed.x - p.x, 0.0, fixed.y - p.y)
