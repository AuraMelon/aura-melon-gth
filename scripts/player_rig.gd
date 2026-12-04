extends XROrigin3D
## The player: a VR rig that moves like a gorilla.
##   Push your fists against the ground, trees, rocks or pylons and pull/push your arms
##   to move yourself. Let go while swinging and you keep your momentum (and fly if you
##   push down hard). Right stick snap-turns for comfort.
## Without a headset it falls back to keyboard + mouse (WASD, Shift, mouse look) so the
## game can be tested on a desktop.

const Config = preload("res://scripts/config.gd")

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
var pin_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _history: Array[Vector3] = []

# Body model
var _body: Node3D
var _arms: Array[Node3D] = []

var _exhausted: bool = false
var _turn_ready: bool = true
var _stand_h: float = 1.6      # estimated standing eye height (auto-calibrated)
var _drop: float = 0.6         # current ground raise, follows _stand_h


func _ready() -> void:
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
		_add_fist(fist, i == 1)
		fists.append(fist)
		hud_anchor = Node3D.new()
		hud_anchor.position = Vector3(-0.3, -0.22, -0.65)
		hud_anchor.rotation_degrees = Vector3(70.0, 0.0, 0.0)
		camera.add_child(hud_anchor)
	_build_body()


# ------------------------------------------------------------------- model
# An original ape: dark fur, tan chest and knuckled fists.

func _fur(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m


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


func _add_fist(hand: Node3D, is_right: bool) -> void:
	var dark: StandardMaterial3D = _fur(Color(0.1, 0.09, 0.1))
	var tan: StandardMaterial3D = _fur(Color(0.42, 0.33, 0.26))

	var palm_mesh := SphereMesh.new()
	palm_mesh.radius = 0.085
	palm_mesh.height = 0.17
	palm_mesh.radial_segments = 12
	palm_mesh.rings = 6
	var palm := MeshInstance3D.new()
	palm.mesh = palm_mesh
	palm.material_override = dark
	palm.scale = Vector3(1.0, 0.85, 1.15)
	hand.add_child(palm)

	var knuckle_mesh := SphereMesh.new()
	knuckle_mesh.radius = 0.028
	knuckle_mesh.height = 0.056
	knuckle_mesh.radial_segments = 8
	knuckle_mesh.rings = 4
	for i in 4:
		var k := MeshInstance3D.new()
		k.mesh = knuckle_mesh
		k.material_override = tan
		k.position = Vector3(-0.045 + float(i) * 0.03, -0.01, -0.095)
		hand.add_child(k)

	var thumb := MeshInstance3D.new()
	thumb.mesh = knuckle_mesh
	thumb.material_override = tan
	thumb.position = Vector3(0.0, 0.0, -0.0)
	thumb.scale = Vector3(1.0, 1.0, 1.6)
	thumb.position = Vector3(0.075 if is_right else -0.075, 0.0, -0.05)
	hand.add_child(thumb)


func _build_body() -> void:
	_body = Node3D.new()
	add_child(_body)

	var dark: StandardMaterial3D = _fur(Color(0.1, 0.09, 0.1))
	var tan: StandardMaterial3D = _fur(Color(0.42, 0.33, 0.26))

	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.22
	torso_mesh.height = 0.8
	var torso := MeshInstance3D.new()
	torso.mesh = torso_mesh
	torso.material_override = dark
	torso.position = Vector3(0.0, 0.03, 0.1)
	_body.add_child(torso)

	# Neck: joins the torso up to the head so the body is one connected piece.
	var neck_mesh := CylinderMesh.new()
	neck_mesh.top_radius = 0.075
	neck_mesh.bottom_radius = 0.1
	neck_mesh.height = 0.34
	neck_mesh.radial_segments = 10
	neck_mesh.rings = 1
	var neck := MeshInstance3D.new()
	neck.mesh = neck_mesh
	neck.material_override = dark
	neck.position = Vector3(0.0, 0.4, 0.02)
	_body.add_child(neck)

	var chest_mesh := SphereMesh.new()
	chest_mesh.radius = 0.17
	chest_mesh.height = 0.34
	chest_mesh.radial_segments = 12
	chest_mesh.rings = 6
	var chest := MeshInstance3D.new()
	chest.mesh = chest_mesh
	chest.material_override = tan
	chest.position = Vector3(0.0, 0.05, -0.05)
	chest.scale = Vector3(1.0, 1.1, 0.5)
	_body.add_child(chest)

	var shoulder_mesh := SphereMesh.new()
	shoulder_mesh.radius = 0.13
	shoulder_mesh.height = 0.26
	shoulder_mesh.radial_segments = 10
	shoulder_mesh.rings = 5
	for sx in [-1.0, 1.0]:
		var sh := MeshInstance3D.new()
		sh.mesh = shoulder_mesh
		sh.material_override = dark
		sh.position = Vector3(0.3 * sx, 0.18, 0.1)
		_body.add_child(sh)

	# Long furry arms, stretched between the shoulders and the fists each frame.
	for i in 2:
		var limb := Node3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.065
		cyl.bottom_radius = 0.055
		cyl.height = 1.0
		cyl.radial_segments = 8
		cyl.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = dark
		mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		limb.add_child(mi)
		add_child(limb)
		_arms.append(limb)


## Your real arms are short, so the virtual fists reach further: a normal swing of the arms
## down and back is enough to touch the ground. Scaled about the shoulders.
func _virtual_hand(hand_local: Vector3) -> Vector3:
	var c: Vector3 = camera.position
	var shoulder := Vector3(c.x, c.y - 0.22, c.z)
	return shoulder + (hand_local - shoulder) * Config.ARM_SCALE


func fist_world(i: int) -> Vector3:
	return fists[i].global_position


func _update_body() -> void:
	if not xr_active:
		for i in 2:
			fists[i].transform = (left_hand if i == 0 else right_hand).transform
	var cam_local: Vector3 = camera.position
	var fwd: Vector3 = -camera.transform.basis.z
	var yaw: float = atan2(-fwd.x, -fwd.z)
	_body.position = Vector3(cam_local.x, cam_local.y - 0.55, cam_local.z)
	_body.rotation = Vector3(0.0, yaw, 0.0)
	var hands: Array[Node3D] = [fists[0], fists[1]]
	for i in 2:
		var sx: float = -1.0 if i == 0 else 1.0
		var a: Vector3 = _body.position + _body.basis * Vector3(0.3 * sx, 0.18, 0.1)
		var b: Vector3 = hands[i].position
		var z: Vector3 = b - a
		var len: float = z.length()
		if len < 0.02:
			continue
		z /= len
		var x: Vector3 = Vector3.UP.cross(z)
		if x.length() < 0.001:
			x = Vector3.RIGHT
		x = x.normalized()
		var y: Vector3 = z.cross(x)
		_arms[i].transform = Transform3D(Basis(x, y, z * len), (a + b) * 0.5)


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


func reset_motion() -> void:
	vel = Vector3.ZERO
	pinned = [false, false]
	_history.clear()
	global_position.y = _floor_y()


func rotate_about_head(angle: float) -> void:
	var head := Vector3(camera.position.x, 0.0, camera.position.z)
	var to_head := Transform3D(Basis(), head)
	var back := Transform3D(Basis(), -head)
	var rot := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
	transform = (transform * to_head * rot * back).orthonormalized()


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
	_update_body()
	if not enabled:
		return

	if xr_active:
		calibrate(camera.position.y, delta)
		var turn_x: float = (right_hand as XRController3D).get_vector2("primary").x
		_snap_turn(turn_x)
		var virtual: Array = [_virtual_hand(left_hand.position), _virtual_hand(right_hand.position)]
		for i in 2:
			fists[i].transform = Transform3D((left_hand if i == 0 else right_hand).transform.basis, virtual[i])
		gorilla_step(delta, virtual)
	else:
		_desktop_move(delta)


func _snap_turn(turn_x: float) -> void:
	if absf(turn_x) > 0.7 and _turn_ready:
		rotate_about_head(-signf(turn_x) * deg_to_rad(Config.SNAP_TURN_DEG))
		_turn_ready = false
	elif absf(turn_x) < 0.35:
		_turn_ready = true


## Arm-swing locomotion. `locals` holds the two hand positions in the rig's own space
## (left, right). A hand that pushes into the ground or an obstacle sticks to it, and the
## whole player is pulled so the hand stays where it touched. When the last hand lets go
## the player keeps the speed they had.
func gorilla_step(delta: float, locals: Array) -> void:
	var start: Vector3 = global_position
	var was_pinned: bool = pinned[0] or pinned[1]

	for h in 2:
		var tracked: Vector3 = global_transform * (locals[h] as Vector3)
		if pinned[h]:
			if _push_for(tracked, Config.HAND_RADIUS + Config.RELEASE_MARGIN) != Vector3.ZERO:
				global_position += pin_pos[h] - tracked
			else:
				pinned[h] = false
		else:
			var push: Vector3 = _push_for(tracked, Config.HAND_RADIUS)
			if push != Vector3.ZERO:
				pin_pos[h] = tracked + push
				pinned[h] = true
				global_position += push

	if global_position.y < _floor_y():
		global_position.y = _floor_y()

	var any_pinned: bool = pinned[0] or pinned[1]
	if any_pinned:
		_history.append((global_position - start) / maxf(delta, 0.0001))
		while _history.size() > Config.SAMPLE_FRAMES:
			_history.pop_front()
		vel = Vector3.ZERO
	else:
		if was_pinned and not _history.is_empty():
			var sum: Vector3 = Vector3.ZERO
			for v: Vector3 in _history:
				sum += v
			vel = (sum / float(_history.size())) * Config.JUMP_MULT
			if vel.length() > Config.MAX_SPEED:
				vel = vel.normalized() * Config.MAX_SPEED
			vel.y = minf(vel.y, Config.MAX_JUMP_SPEED)
		_history.clear()
		_fly(delta)
	_constrain()


## Height the rig rests at. In VR the rig sits EYE_DROP below the ground, so the ground is that
## much higher relative to your real floor: your fists, exactly where your real hands are,
## reach it with a short reach down instead of a deep bend (this is how Gorilla Tag feels:
## you are a shorter, ape-sized body).
func _floor_y() -> float:
	return -_drop if xr_active else 0.0


## Auto height calibration. Tracks how tall you stand (your highest head height, forgetting very
## slowly so a short player or someone who started seated settles in), and sets the ground to a
## fixed fraction of that, so it feels the same for a child and a tall adult.
func calibrate(head_y: float, delta: float) -> void:
	if head_y > _stand_h:
		_stand_h = minf(lerpf(_stand_h, head_y, minf(delta * 8.0, 1.0)), 2.2)
	else:
		_stand_h = maxf(_stand_h - Config.CALIB_DECAY * delta, maxf(head_y, 1.0))
	var target: float = clampf(_stand_h * Config.EYE_DROP_FRAC, 0.35, 0.95)
	var old_floor: float = _floor_y()
	var grounded: bool = global_position.y <= old_floor + 0.01
	_drop = move_toward(_drop, target, delta * 0.25)
	if grounded:
		global_position.y = _floor_y()


func _push_for(tracked: Vector3, r: float) -> Vector3:
	var best: Vector3 = Vector3.ZERO
	if tracked.y < r:
		best = Vector3(0.0, r - tracked.y, 0.0)
	if obstacles != null:
		var p: Vector3 = obstacles.contact_push(tracked, r)
		if p.length() > best.length():
			best = p
	return best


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
		# Small torso hitbox below the head so the body can't pass through trunks, rocks or walls.
		fixed = obstacles.resolve(fixed, Config.BODY_RADIUS, maxf(c.y - 0.5, 0.0))
	var off: Vector2 = fixed - bound_center
	if off.length() > bound_radius:
		fixed = bound_center + off.normalized() * bound_radius
	if not fixed.is_equal_approx(p):
		global_position += Vector3(fixed.x - p.x, 0.0, fixed.y - p.y)
