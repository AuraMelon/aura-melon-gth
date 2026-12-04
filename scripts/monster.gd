extends Node3D
## The monster. It prowls the level. It only notices you when you come inside its
## detection radius (and you are outside the safe zone); then it roars and hunts you,
## getting faster the longer the chase lasts. Get far enough away, or back to safety,
## and it loses you. It can never enter the safe zone.

const Config = preload("res://scripts/config.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

signal chase_started
signal gave_up
signal caught_player

enum State { LURK, WINDUP, CHASE, RETREAT }

var state: int = State.LURK
var pos2: Vector2 = Vector2.ZERO          # (world x, world z)
var obstacles = null                      # ObstacleGrid
var chase_time: float = 0.0
var current_speed: float = 0.0

# Where this monster lives (set per level with configure()).
var center: Vector2 = Vector2.ZERO
var map_radius: float = Config.MAP_RADIUS
var keep_out: float = Config.MONSTER_KEEP_OUT
var spawn_range: Vector2 = Vector2(60.0, 95.0)
var wander_range: Vector2 = Vector2(35.0, 100.0)

var _rng := RandomNumberGenerator.new()
var _target: Vector2 = Vector2.ZERO
var _timer: float = 0.0
var _yaw: float = 0.0
var _anim: float = 0.0
var _step_dist: float = 0.0
var _stuck_clock: float = 0.0
var _last_pos: Vector2 = Vector2.ZERO
var _nudge_timer: float = 0.0
var _nudge_dir: Vector2 = Vector2.ZERO
var _moving: bool = false

var _visual: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _head: Node3D
var _roar_player: AudioStreamPlayer3D
var _step_player: AudioStreamPlayer3D


func _ready() -> void:
	_rng.randomize()
	_build_visual()
	_build_audio()
	reset()


func state_name() -> String:
	match state:
		State.LURK:
			return "lurking"
		State.WINDUP:
			return "roaring"
		State.CHASE:
			return "hunting"
		_:
			return "retreating"


func configure(c: Vector2, radius: float, keep: float, spawn_r: Vector2, wander_r: Vector2) -> void:
	center = c
	map_radius = radius
	keep_out = keep
	spawn_range = spawn_r
	wander_range = wander_r


func reset() -> void:
	var a: float = _rng.randf() * TAU
	var r: float = _rng.randf_range(spawn_range.x, spawn_range.y)
	pos2 = center + Vector2(cos(a), sin(a)) * r
	_last_pos = pos2
	state = State.LURK
	chase_time = 0.0
	current_speed = 0.0
	_nudge_timer = 0.0
	_pick_wander_target()
	_apply_transform()


## Called every frame by the game. player2 is the player's head on the ground plane.
func update_ai(delta: float, player2: Vector2, player_safe: bool) -> void:
	_moving = false
	var dist_to_player: float = pos2.distance_to(player2)
	var spotted: bool = (not player_safe) and dist_to_player < Config.MONSTER_DETECT_RADIUS
	match state:
		State.LURK:
			current_speed = Config.MONSTER_WANDER_SPEED
			_timer -= delta
			if pos2.distance_to(_target) < 2.5 or _timer <= 0.0:
				_pick_wander_target()
			_move_toward(_target, current_speed, delta, true)
			if spotted:
				state = State.WINDUP
				_timer = Config.MONSTER_WINDUP
				_roar_player.play()
				chase_started.emit()
		State.WINDUP:
			_face(player2 - pos2, delta)
			_timer -= delta
			if player_safe or dist_to_player > Config.MONSTER_DETECT_RADIUS * 1.6:
				state = State.LURK
				_pick_wander_target()
			elif _timer <= 0.0:
				state = State.CHASE
				chase_time = 0.0
				_last_pos = pos2
				_stuck_clock = 0.0
		State.CHASE:
			if player_safe:
				state = State.RETREAT
				_timer = 8.0
				_target = _away_point()
				gave_up.emit()
			elif dist_to_player > Config.MONSTER_LOSE_RADIUS:
				# The player got far enough away: it loses the trail.
				state = State.RETREAT
				_timer = 6.0
				_target = _away_point()
				gave_up.emit()
			else:
				chase_time += delta
				var t: float = clampf(chase_time / Config.MONSTER_RAMP_SECONDS, 0.0, 1.0)
				current_speed = lerpf(Config.MONSTER_CHASE_MIN, Config.MONSTER_CHASE_MAX, t)
				_move_toward(player2, current_speed, delta, true)
				_check_stuck(delta, player2)
				if pos2.distance_to(player2) < Config.CATCH_DISTANCE:
					caught_player.emit()
		State.RETREAT:
			current_speed = 3.6
			_timer -= delta
			_move_toward(_target, current_speed, delta, true)
			if pos2.distance_to(_target) < 3.0 or _timer <= 0.0:
				state = State.LURK
				_pick_wander_target()
			elif spotted:
				# Player came back into range while we were retreating: hunt again.
				state = State.WINDUP
				_timer = Config.MONSTER_WINDUP * 0.5
				chase_started.emit()
	_apply_transform()


# ------------------------------------------------------------------ movement

func _pick_wander_target() -> void:
	var a: float = _rng.randf() * TAU
	var r: float = _rng.randf_range(wander_range.x, wander_range.y)
	_target = center + Vector2(cos(a), sin(a)) * r
	_timer = 10.0


func _away_point() -> Vector2:
	var off: Vector2 = pos2 - center
	var dir: Vector2 = off.normalized()
	if dir.length() < 0.01:
		dir = Vector2.RIGHT
	var r: float = minf(off.length() + 0.4 * map_radius, wander_range.y)
	r = maxf(r, wander_range.x)
	return center + dir.rotated(_rng.randf_range(-0.6, 0.6)) * r


func _face(dir: Vector2, delta: float) -> void:
	if dir.length() < 0.001:
		return
	_yaw = lerp_angle(_yaw, atan2(-dir.x, -dir.y), clampf(delta * 8.0, 0.0, 1.0))


func _move_toward(target: Vector2, speed: float, delta: float, avoid: bool) -> void:
	var to_t: Vector2 = target - pos2
	var dist: float = to_t.length()
	if dist < 0.01:
		return
	var dir: Vector2 = to_t / dist
	if avoid and obstacles != null:
		dir = (dir + obstacles.avoidance(pos2, dir, 3.0) * 1.6).normalized()
	if _nudge_timer > 0.0:
		_nudge_timer -= delta
		dir = (dir + _nudge_dir).normalized()
	if dir.length() < 0.001:
		return
	var step: float = minf(speed * delta, dist)
	var new_pos: Vector2 = pos2 + dir * step
	if obstacles != null:
		new_pos = obstacles.resolve(new_pos, Config.MONSTER_RADIUS)
	new_pos = _keep_out_of_safe_zone(new_pos)
	if (new_pos - center).length() > map_radius:
		new_pos = center + (new_pos - center).normalized() * map_radius
	_face(dir, delta)
	_walked(pos2.distance_to(new_pos))
	pos2 = new_pos
	_moving = true


func _keep_out_of_safe_zone(p: Vector2) -> Vector2:
	var off: Vector2 = p - center
	var l: float = off.length()
	if l < keep_out:
		if l < 0.001:
			return center + Vector2(keep_out, 0.0)
		return center + off / l * keep_out
	return p


func _check_stuck(delta: float, player2: Vector2) -> void:
	_stuck_clock += delta
	if _stuck_clock < 1.0:
		return
	var moved: float = pos2.distance_to(_last_pos)
	if moved < current_speed * 0.3:
		var to_p: Vector2 = (player2 - pos2).normalized()
		var side: float = 1.0 if _rng.randf() < 0.5 else -1.0
		_nudge_dir = Vector2(-to_p.y, to_p.x) * side * 1.5
		_nudge_timer = 0.8
	_last_pos = pos2
	_stuck_clock = 0.0


func _walked(d: float) -> void:
	_step_dist += d
	if _step_dist > 1.9:
		_step_dist = 0.0
		_step_player.pitch_scale = _rng.randf_range(0.8, 1.1)
		_step_player.play()


func _apply_transform() -> void:
	position = Vector3(pos2.x, 0.0, pos2.y)
	rotation.y = _yaw


# ------------------------------------------------------------------ visuals

func _process(delta: float) -> void:
	if _visual == null:
		return
	if _moving:
		_anim += delta * (3.0 + current_speed * 1.6)
	var swing: float = sin(_anim)
	_leg_l.rotation.x = swing * 0.7
	_leg_r.rotation.x = -swing * 0.7
	if state == State.WINDUP:
		var shake: float = sin(Time.get_ticks_msec() * 0.05) * 0.08
		_arm_l.rotation.x = -2.5 + shake
		_arm_r.rotation.x = -2.5 - shake
		_head.rotation.x = -0.5
		_visual.position.y = 0.0
	else:
		_arm_l.rotation.x = -swing * 0.8 - 0.3
		_arm_r.rotation.x = swing * 0.8 - 0.3
		_head.rotation.x = 0.0
		_visual.position.y = absf(swing) * 0.06


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)

	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.06, 0.05, 0.07)
	skin.roughness = 0.9

	var eye_mat := StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = Color(1.0, 0.1, 0.05)
	eye_mat.disable_fog = true

	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.45
	torso_mesh.height = 1.9
	torso.mesh = torso_mesh
	torso.material_override = skin
	torso.position = Vector3(0.0, 1.95, 0.0)
	torso.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	_visual.add_child(torso)

	_head = Node3D.new()
	_head.position = Vector3(0.0, 3.0, -0.25)
	_visual.add_child(_head)
	var head_mesh_inst := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.3
	head_mesh.height = 0.7
	head_mesh_inst.mesh = head_mesh
	head_mesh_inst.material_override = skin
	_head.add_child(head_mesh_inst)

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.055
	eye_mesh.height = 0.11
	eye_mesh.radial_segments = 8
	eye_mesh.rings = 4
	for sx in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.material_override = eye_mat
		eye.position = Vector3(0.12 * sx, 0.05, -0.27)
		_head.add_child(eye)

	var eye_light := OmniLight3D.new()
	eye_light.light_color = Color(1.0, 0.15, 0.1)
	eye_light.light_energy = 1.2
	eye_light.omni_range = 7.0
	eye_light.shadow_enabled = false
	eye_light.position = Vector3(0.0, 0.05, -0.6)
	_head.add_child(eye_light)

	_arm_l = _make_limb(skin, Vector3(-0.62, 2.55, 0.0), 0.13, 2.0)
	_arm_r = _make_limb(skin, Vector3(0.62, 2.55, 0.0), 0.13, 2.0)
	_leg_l = _make_limb(skin, Vector3(-0.25, 1.15, 0.0), 0.17, 1.5)
	_leg_r = _make_limb(skin, Vector3(0.25, 1.15, 0.0), 0.17, 1.5)


## A limb hangs below a pivot so rotating the pivot swings it.
func _make_limb(mat: Material, pivot_pos: Vector3, radius: float, length: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	_visual.add_child(pivot)
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = length
	mi.mesh = cap
	mi.material_override = mat
	mi.position = Vector3(0.0, -length * 0.5, 0.0)
	pivot.add_child(mi)
	return pivot


func _build_audio() -> void:
	_roar_player = AudioStreamPlayer3D.new()
	_roar_player.stream = AudioGen.roar()
	_roar_player.unit_size = 30.0
	_roar_player.max_distance = 200.0
	_roar_player.volume_db = 6.0
	add_child(_roar_player)

	_step_player = AudioStreamPlayer3D.new()
	_step_player.stream = AudioGen.thud()
	_step_player.unit_size = 12.0
	_step_player.max_distance = 100.0
	_step_player.volume_db = 2.0
	add_child(_step_player)
