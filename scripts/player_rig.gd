extends XROrigin3D
## The player: VR rig with thumbstick locomotion.
##   Left stick  - move (relative to where you are looking)
##   Right stick - snap turn
##   Left grip   - sprint (limited stamina)
## When no headset is available it falls back to keyboard + mouse so the game can be
## tested on a desktop (WASD, Shift to sprint, mouse look after clicking the window).

const Config = preload("res://scripts/config.gd")

var xr_active: bool = false
var obstacles = null                 # ObstacleGrid
var enabled: bool = true
var stamina: float = Config.STAMINA_MAX
var sprinting: bool = false

# Movement input injected from outside (used by the automated test).
var sim_input: Vector2 = Vector2.ZERO
var sim_sprint: bool = false

var camera: Camera3D
var left_hand: XRController3D = null
var right_hand: XRController3D = null
var hud_anchor: Node3D

var _exhausted: bool = false
var _turn_ready: bool = true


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

	if xr_active:
		left_hand = _make_hand(&"left_hand", Color(0.25, 1.0, 0.5))
		right_hand = _make_hand(&"right_hand", Color(1.0, 0.4, 0.3))
		hud_anchor = left_hand
	else:
		hud_anchor = Node3D.new()
		hud_anchor.position = Vector3(-0.3, -0.22, -0.65)
		hud_anchor.rotation_degrees = Vector3(70.0, 0.0, 0.0)
		camera.add_child(hud_anchor)


func _make_hand(tracker_name: StringName, tint: Color) -> XRController3D:
	var hand := XRController3D.new()
	hand.tracker = tracker_name
	hand.pose = &"grip"
	add_child(hand)

	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.045, 0.03, 0.11)
	body.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.12, 0.14)
	m.roughness = 0.6
	body.material_override = m
	hand.add_child(body)

	var tip := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.014
	sphere.height = 0.028
	sphere.radial_segments = 8
	sphere.rings = 4
	tip.mesh = sphere
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = tint
	tip.material_override = tm
	tip.position = Vector3(0.0, 0.0, -0.065)
	hand.add_child(tip)
	return hand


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


func _process(delta: float) -> void:
	if not enabled:
		return

	var stick: Vector2 = Vector2.ZERO
	var want_sprint: bool = false
	var turn_x: float = 0.0

	if xr_active:
		stick = left_hand.get_vector2("primary")
		want_sprint = left_hand.get_float("grip") > 0.6
		turn_x = right_hand.get_vector2("primary").x
	else:
		stick = sim_input
		want_sprint = sim_sprint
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

	# Snap turning.
	if absf(turn_x) > 0.7 and _turn_ready:
		rotate_about_head(-signf(turn_x) * deg_to_rad(Config.SNAP_TURN_DEG))
		_turn_ready = false
	elif absf(turn_x) < 0.35:
		_turn_ready = true

	# Sprint and stamina.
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

	# Move relative to the head's yaw.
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
		fixed = obstacles.resolve(fixed, Config.PLAYER_RADIUS)
	if fixed.length() > Config.MAP_RADIUS:
		fixed = fixed.normalized() * Config.MAP_RADIUS
	if not fixed.is_equal_approx(p):
		global_position += Vector3(fixed.x - p.x, 0.0, fixed.y - p.y)
