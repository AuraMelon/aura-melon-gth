extends RefCounted
## One copy of the rigged player ape: two-bone arm IK to the fists, hand rotation from the
## controllers, finger curl from the grip, and (for the mirror copy that has a head) the head
## following the headset. The player rig owns one headless copy for the first-person view and
## a full copy that only the lobby mirror camera sees.

const APE_PALM := 0.075          # wrist -> palm centre (the controller grip sits in the palm)
const APE_MAX_STRETCH := 1.35

var node: Node3D = null
var sk: Skeleton3D = null
var bi: Dictionary = {}
var rest_g: Dictionary = {}      # bone name -> global rest transform (model space)
var eye: Vector3 = Vector3(0.0, 0.515, 0.10)    # where the eyes are, in the model's own space
var with_head: bool = false


func build(parent: Node3D, path: String, eye_offset: Vector3, layer_mask: int, has_head: bool) -> bool:
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		push_warning("player ape model missing: " + path)
		return false
	node = scene.instantiate() as Node3D
	parent.add_child(node)
	var found: Array = node.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return false
	sk = found[0] as Skeleton3D
	eye = eye_offset
	with_head = has_head
	for i in sk.get_bone_count():
		bi[sk.get_bone_name(i)] = i
		rest_g[sk.get_bone_name(i)] = sk.get_bone_global_rest(i)
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
		mi.layers = layer_mask
	return true


func set_shown(on: bool) -> void:
	if node != null:
		node.visible = on


## rig: the player's XROrigin3D (camera, left_hand, right_hand, fists). curl: grip 0..1 per hand.
func update(rig: Node3D, yaw: float, curl: Array) -> void:
	if node == null or sk == null:
		return
	var rot := Basis(Vector3.UP, yaw + PI)
	node.transform = Transform3D(rot, rig.camera.position - rot * eye)
	for i in 2:
		_solve_arm(rig, i, float(curl[i]))
	if with_head:
		_pose_head(rig)


func _set_bone(name: String, rot: Basis, scl: float) -> void:
	var i: int = bi[name]
	sk.set_bone_pose_rotation(i, rot.orthonormalized().get_rotation_quaternion())
	sk.set_bone_pose_scale(i, Vector3(scl, scl, scl))


func _curl_bone(name: String, ang: float) -> void:
	var i: int = bi[name]
	var q: Quaternion = sk.get_bone_rest(i).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, q * Quaternion(Vector3.RIGHT, ang))


## The head and neck turn with the headset (a little less than the full angle on the neck).
func _pose_head(rig: Node3D) -> void:
	var m: Basis = node.transform.basis
	var cam_b: Basis = rig.camera.transform.basis.orthonormalized()
	var ori: Basis = m.inverse() * cam_b * Basis(Vector3.UP, PI)
	var q: Quaternion = ori.get_rotation_quaternion()
	var ch: Basis = (rest_g["chest"] as Transform3D).basis
	var nk_r: Basis = (rest_g["neck"] as Transform3D).basis
	var hd_r: Basis = (rest_g["head"] as Transform3D).basis
	var neck_b: Basis = Basis(Quaternion.IDENTITY.slerp(q, 0.4)) * nk_r
	var head_b: Basis = Basis(q) * hd_r
	sk.set_bone_pose_rotation(bi["neck"], (ch.transposed() * neck_b).orthonormalized().get_rotation_quaternion())
	sk.set_bone_pose_rotation(bi["head"], (neck_b.transposed() * head_b).orthonormalized().get_rotation_quaternion())


## Two-bone arm IK in model space for one hand. i: 0 = left controller, 1 = right controller.
## The model faces +Z while the player faces -Z, so the model's +X side ("R") is the player's left.
func _solve_arm(rig: Node3D, i: int, g: float) -> void:
	var sfx: String = "R" if i == 0 else "L"
	var side_x: float = 1.0 if i == 0 else -1.0
	var k: float = -1.0 if i == 0 else 1.0                        # hand chirality
	var ctrl: Node3D = rig.left_hand if i == 0 else rig.right_hand
	var m: Basis = node.transform.basis
	var inv: Transform3D = node.transform.affine_inverse()
	var cb: Basis = ctrl.transform.basis.orthonormalized()
	var fg: Vector3 = -cb.z                                       # fingers
	var th: Vector3 = cb.y                                        # thumb
	var bt: Basis = m.inverse() * Basis(th, fg, th.cross(fg) * k)
	var hand_rest: Transform3D = rest_g["hand_" + sfx]
	var d_r: Vector3 = hand_rest.basis.y.normalized()
	var th_r: Vector3 = (rest_g["thumb_1_" + sfx] as Transform3D).origin - hand_rest.origin
	th_r = (th_r - d_r * th_r.dot(d_r)).normalized()
	var bm: Basis = Basis(th_r, d_r, th_r.cross(d_r) * k)
	var rot: Basis = (bt * bm.transposed()).orthonormalized()
	var bh: Basis = rot * hand_rest.basis                         # wanted global hand orientation
	var fing_dir: Vector3 = bh.y.normalized()
	var wrist: Vector3 = inv * (rig.fists[i].position) - fing_dir * APE_PALM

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

	var sh_b: Basis = (rest_g["shoulder_" + sfx] as Transform3D).basis
	var bu: Basis = Basis(Quaternion(ua_r.basis.y.normalized(), (elbow - s_pt).normalized())) * ua_r.basis
	_set_bone("upper_arm_" + sfx, sh_b.transposed() * bu, st)
	var bf: Basis = Basis(Quaternion(fa_r.basis.y.normalized(), (wrist_pt - elbow).normalized())) * fa_r.basis
	_set_bone("forearm_" + sfx, bu.transposed() * bf, 1.0)
	_set_bone("hand_" + sfx, bf.transposed() * bh, 1.0 / st)

	# Fingers curl toward the palm with the grip button.
	var palm_n: Vector3 = th_r.cross(d_r) * k
	var sgn: float = signf(palm_n.dot(hand_rest.basis.z))
	if sgn == 0.0:
		sgn = 1.0
	for f in ["index", "middle"]:
		var amts: Array = [0.9, 1.1, 0.8]
		for j in 3:
			_curl_bone("%s_%d_%s" % [f, j + 1, sfx], float(amts[j]) * g * sgn)
	_curl_bone("thumb_1_" + sfx, 0.5 * g * sgn)
	_curl_bone("thumb_2_" + sfx, 0.7 * g * sgn)
