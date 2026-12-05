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
var spawn_range: Vector2 = Vector2(80.0, 150.0)
var wander_range: Vector2 = Vector2(50.0, 185.0)

var banished_t: float = 0.0     # owner's ban hammer: gone for this many seconds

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


## Owner ban hammer: sends it away for `seconds` (it is hidden and does nothing meanwhile).
func banish(seconds: float) -> void:
	banished_t = seconds
	state = State.LURK
	current_speed = 0.0
	_roar_player.stop()
	visible = false


## Owner mod: drops it in front of you, already hunting.
func summon(player2: Vector2) -> void:
	banished_t = 0.0
	visible = true
	var a: float = _rng.randf() * TAU
	pos2 = player2 + Vector2(cos(a), sin(a)) * 22.0
	_last_pos = pos2
	state = State.WINDUP
	_timer = Config.MONSTER_WINDUP
	_roar_player.play()
	chase_started.emit()
	_apply_transform()


## Called every frame by the game. player2 is the player's head on the ground plane.
func update_ai(delta: float, player2: Vector2, player_safe: bool) -> void:
	_moving = false
	if banished_t > 0.0:
		banished_t -= delta
		if banished_t <= 0.0:
			banished_t = 0.0
			visible = true
			reset()
		return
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
## The body is the "Fun monkey horror rig" model (CC BY 4.0, radiell31). It has no legs and no
## animations, so it hovers, and every bone is posed here in code.

const MODEL_PATH := "res://models/monkey.glb"
const BONE_NAMES := ["Spine", "Spine1", "Spine2", "Neck", "Head", "LeftArm", "LeftForeArm", "RightArm", "RightForeArm"]
const HOVER := 0.62

var _model: Node3D
var _sk: Skeleton3D
var _bone: Dictionary = {}
var _pose_lean: float = 0.5


## Swaps in the darkened, blood-splattered textures (fur, face with red eyes, fur).
func _repaint(root: Node) -> void:
	var paths: Array = ["res://models/monkey_fur.png", "res://models/monkey_face.png", "res://models/monkey_fur2.png"]
	var meshes: Array = []
	_collect_meshes(root, meshes)
	for k in mini(meshes.size(), paths.size()):
		var mi: MeshInstance3D = meshes[k]
		var src: Material = mi.get_active_material(0)
		var mat: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
		mat.albedo_texture = load(paths[k])
		mat.albedo_color = Color(0.62, 0.58, 0.58) if k != 1 else Color(1, 1, 1)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.roughness = 0.95
		mat.metallic = 0.0
		mat.metallic_specular = 0.15
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED if k == 1 else mat.cull_mode
		mi.material_override = mat


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _bone_key(full: String) -> String:
	var n: String = full.replace("mixamorig_", "").replace("mixamorig:", "")
	var us: int = n.rfind("_")
	if us > 0 and n.substr(us + 1).is_valid_int():
		n = n.substr(0, us)
	return n


## Rotates a bone by `world_rot` (a rotation in skeleton space) on top of its rest pose.
func _pose_bone(key: String, world_rot: Basis) -> void:
	if not _bone.has(key):
		return
	var i: int = _bone[key]
	var p: int = _sk.get_bone_parent(i)
	var parent_g: Basis = _sk.get_bone_global_pose(p).basis if p >= 0 else Basis.IDENTITY
	var rest: Transform3D = _sk.get_bone_rest(i)
	var target: Basis = world_rot * (parent_g * rest.basis)
	_sk.set_bone_pose_rotation(i, (parent_g.inverse() * target).orthonormalized().get_rotation_quaternion())


func _rx(a: float) -> Basis:
	return Basis(Vector3.RIGHT, a)


func _ry(a: float) -> Basis:
	return Basis(Vector3.UP, a)


func _rz(a: float) -> Basis:
	return Basis(Vector3.BACK, a)


func _process(delta: float) -> void:
	if _sk == null:
		return
	var t: float = Time.get_ticks_msec() * 0.001
	if _moving:
		_anim += delta * (2.2 + current_speed * 1.1)
	var swing: float = sin(_anim) if _moving else 0.0
	var chase: bool = state == State.CHASE
	var wind: bool = state == State.WINDUP
	var lean_target: float = 0.95 if chase else (0.15 if wind else 0.55)
	_pose_lean = lerpf(_pose_lean, lean_target, clampf(delta * 5.0, 0.0, 1.0))
	var breathe: float = sin(t * 1.7) * 0.02
	# Spine: lean forward, spread over three bones
	var per: float = _pose_lean / 3.0 + breathe
	_pose_bone("Spine", _rx(per))
	_pose_bone("Spine1", _rx(per))
	_pose_bone("Spine2", _rx(per))
	# Head: lifted back to roar, otherwise lowered and slowly searching
	if wind:
		_pose_bone("Neck", _rx(-0.45))
		_pose_bone("Head", _rx(-0.5) * _ry(sin(t * 50.0) * 0.06))
	else:
		_pose_bone("Neck", _rx(-0.25 - (0.25 if chase else 0.0)))
		_pose_bone("Head", _ry(sin(t * 0.6) * 0.3 if not chase else 0.0) * _rx(-0.1))
	# Arms: T-pose -> hang down (Z), swing forward (X), elbows bent
	var arm_down: float = 1.5
	var reach: float = 0.7 if chase else 0.45
	for side in [-1.0, 1.0]:
		var key: String = "LeftArm" if side < 0.0 else "RightArm"
		var fkey: String = "LeftForeArm" if side < 0.0 else "RightForeArm"
		var phase: float = swing * (-side)       # arms alternate
		if wind:
			var shake: float = sin(t * 55.0) * 0.07
			_pose_bone(key, _rx(-0.15 + shake) * _rz(-side * 1.15))
			_pose_bone(fkey, _rx(-0.3))
		else:
			var fwd: float = 0.2 + phase * reach + (0.3 if chase else 0.0)
			_pose_bone(key, _rx(-fwd) * _rz(side * arm_down))
			_pose_bone(fkey, _rx(-(0.5 + maxf(0.0, phase) * 0.45)))
	var bob: float = sin(t * 2.0) * 0.05 + absf(swing) * 0.07
	_visual.position.y = HOVER + bob + (0.15 if chase else 0.0)
	_visual.rotation.z = swing * 0.05


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	var scene: PackedScene = load(MODEL_PATH)
	_model = scene.instantiate()
	_model.rotation.y = PI          # the model faces +Z, the monster walks towards -Z
	_model.scale = Vector3.ONE * 0.55
	_visual.add_child(_model)
	_sk = _model.find_child("Skeleton3D", true, false)
	_repaint(_model)
	for i in _sk.get_bone_count():
		_bone[_bone_key(_sk.get_bone_name(i))] = i
	# Red glow in the hollow face
	var head_i: int = int(_bone.get("Head", -1))
	var attach := BoneAttachment3D.new()
	_sk.add_child(attach)
	attach.bone_idx = head_i
	var eye_light := OmniLight3D.new()
	eye_light.light_color = Color(1.0, 0.12, 0.08)
	eye_light.light_energy = 0.8
	eye_light.omni_range = 7.0
	eye_light.shadow_enabled = false
	eye_light.position = Vector3(0.0, 15.0, 45.0)     # skeleton units are centimetres
	attach.add_child(eye_light)
	_visual.visible = true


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
