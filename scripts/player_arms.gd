extends RefCounted
## The player's teal arms (models/player_arms.glb). Two-bone IK puts each hand exactly on the
## (possibly surface-stuck) hand follower, the hand takes the controller's rotation and the fingers
## curl with the grip button. The model faces +Z while the player faces -Z, so the model's +X side
## ("R") is the player's LEFT arm.

const PALM := 0.038              # wrist -> palm centre (the controller grip sits in the palm)
const MAX_STRETCH := 1.3
const FINGERS := ["index", "middle"]

var node: Node3D = null
var sk: Skeleton3D = null
var bi: Dictionary = {}
var rest_g: Dictionary = {}
var shoulder_drop: Vector3 = Vector3(0.0, 0.26, 0.05)   # model origin -> eyes, in model space


func build(parent: Node3D, path: String) -> bool:
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		push_warning("player arms model missing: " + path)
		return false
	node = scene.instantiate() as Node3D
	parent.add_child(node)
	var found: Array = node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return false
	sk = found[0] as Skeleton3D
	for i in sk.get_bone_count():
		bi[sk.get_bone_name(i)] = i
		rest_g[sk.get_bone_name(i)] = sk.get_bone_global_rest(i)
	var fur := ShaderMaterial.new()
	fur.shader = load("res://shaders/fur.gdshader")
	fur.set_shader_parameter("fur", load("res://textures/fur.png"))
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		mi.material_override = fur
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
	return true


## rig: the player (camera, left_hand, right_hand, fists). curl: grip 0..1 per hand.
func update(rig: Node3D, yaw: float, curl: Array) -> void:
	if node == null or sk == null:
		return
	var rot := Basis(Vector3.UP, yaw + PI)
	node.transform = Transform3D(rot, rig.camera.position - rot * shoulder_drop)
	for i in 2:
		_solve_arm(rig, i, float(curl[i]))


func _set_bone(name: String, rot: Basis, scl: float) -> void:
	var i: int = bi[name]
	sk.set_bone_pose_rotation(i, rot.orthonormalized().get_rotation_quaternion())
	sk.set_bone_pose_scale(i, Vector3(scl, scl, scl))


func _curl_bone(name: String, ang: float) -> void:
	if not bi.has(name):
		return
	var i: int = bi[name]
	var q: Quaternion = sk.get_bone_rest(i).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, q * Quaternion(Vector3.RIGHT, ang))


func _solve_arm(rig: Node3D, i: int, g: float) -> void:
	var sfx: String = "R" if i == 0 else "L"
	var side_x: float = 1.0 if i == 0 else -1.0
	var k: float = -1.0 if i == 0 else 1.0                        # hand chirality
	var m: Basis = node.transform.basis
	var inv: Transform3D = node.transform.affine_inverse()
	var cb: Basis = rig.hand_basis(i)
	var fg: Vector3 = -cb.z                                       # fingers point where the controller points
	var th: Vector3 = cb.y                                        # thumb on top
	var bt: Basis = m.inverse() * Basis(th, fg, th.cross(fg) * k)
	var hand_rest: Transform3D = rest_g["hand_" + sfx]
	var d_r: Vector3 = hand_rest.basis.y.normalized()
	var th_r: Vector3 = (rest_g["thumb_1_" + sfx] as Transform3D).origin - hand_rest.origin
	th_r = (th_r - d_r * th_r.dot(d_r)).normalized()
	var bm: Basis = Basis(th_r, d_r, th_r.cross(d_r) * k)
	var rot: Basis = (bt * bm.transposed()).orthonormalized()
	var bh: Basis = rot * hand_rest.basis
	var fing_dir: Vector3 = bh.y.normalized()
	var wrist: Vector3 = inv * (rig.fists[i].position) - fing_dir * PALM

	var ua_r: Transform3D = rest_g["upper_arm_" + sfx]
	var fa_r: Transform3D = rest_g["forearm_" + sfx]
	var s_pt: Vector3 = ua_r.origin
	var l1: float = (fa_r.origin - s_pt).length()
	var l2: float = (hand_rest.origin - fa_r.origin).length()
	var to: Vector3 = wrist - s_pt
	var dist: float = to.length()
	if dist < 0.01:
		return
	var dir: Vector3 = to / dist
	var st: float = clampf(dist / ((l1 + l2) * 0.998), 1.0, MAX_STRETCH)
	var a1: float = l1 * st
	var a2: float = l2 * st
	var dc: float = clampf(dist, absf(a1 - a2) + 0.002, a1 + a2 - 0.001)
	var along: float = (a1 * a1 - a2 * a2 + dc * dc) / (2.0 * dc)
	var h: float = sqrt(maxf(a1 * a1 - along * along, 0.0))
	var hint := Vector3(side_x * 0.6, -0.5, -0.6)                 # elbows go out, down and back
	var pole: Vector3 = hint - dir * hint.dot(dir)
	if pole.length() < 0.01:
		pole = Vector3.DOWN
	pole = pole.normalized()
	var elbow: Vector3 = s_pt + dir * along + pole * h
	var wrist_pt: Vector3 = wrist
	if dist > a1 + a2:
		wrist_pt = s_pt + dir * (a1 + a2)

	var sh_b: Basis = (rest_g["shoulder_" + sfx] as Transform3D).basis
	var bu: Basis = Basis(Quaternion(ua_r.basis.y.normalized(), (elbow - s_pt).normalized())) * ua_r.basis
	_set_bone("upper_arm_" + sfx, sh_b.transposed() * bu, st)
	var fy: Vector3 = (wrist_pt - elbow).normalized()
	var bf: Basis = Basis(Quaternion(fa_r.basis.y.normalized(), fy)) * fa_r.basis
	# Roll the forearm with the hand (like the two forearm bones do) so turning your hand twists
	# the whole forearm a little instead of wringing the wrist.
	var hx: Vector3 = bh.x - fy * bh.x.dot(fy)
	if hx.length() > 0.2:
		hx = hx.normalized()
		var twisted := Basis(hx, fy, hx.cross(fy)).orthonormalized()
		var qa: Quaternion = bf.orthonormalized().get_rotation_quaternion()
		var qb: Quaternion = twisted.get_rotation_quaternion()
		bf = Basis(qa.slerp(qb, 0.8))
	_set_bone("forearm_" + sfx, bu.transposed() * bf, 1.0)
	_set_bone("hand_" + sfx, bf.transposed() * bh, 1.0 / st)

	var palm_n: Vector3 = th_r.cross(d_r) * k
	var sgn: float = signf(palm_n.dot(hand_rest.basis.z))
	if sgn == 0.0:
		sgn = 1.0
	var amts: Array = [0.8, 1.1, 0.9]
	for f in FINGERS:
		for j in 3:
			_curl_bone("%s_%d_%s" % [f, j + 1, sfx], float(amts[j]) * g * sgn)
	for j in 3:
		_curl_bone("thumb_%d_%s" % [j + 1, sfx], 0.45 * g * sgn)
