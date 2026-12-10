extends RefCounted
## The player's arms: a skinned model (only its arms are kept). Two-bone IK puts each hand exactly
## on the (possibly surface-stuck) hand follower, the hand takes the controller's rotation and the
## fingers curl with the grip button. The model faces +Z while the player faces -Z, so the model's
## +X side is the player's LEFT arm. Bone names are matched loosely ("upper_arm_R", "upperarm_L_07",
## "forearm"/"lowerarm", "index_1"/"index1"...), so any similar humanoid arm rig works.

var PALM := 0.038                # wrist -> palm centre (the controller grip sits in the palm)
const MAX_STRETCH := 1.6
const SCALE := 0.72          # the arms model is drawn a bit smaller than it was made

var node: Node3D = null
var sk: Skeleton3D = null
var bi: Dictionary = {}
var rest_g: Dictionary = {}
var shoulder_drop: Vector3 = Vector3(0.0, 0.26, 0.05)   # model origin -> eyes, in model space
var names: Dictionary = {}       # canonical name ("upperarm" + side) -> real bone name
var sides: Array = ["R", "L"]    # bone-name side for [player left, player right]
var fingers: Array = []
var keep_materials: bool = false
var curl_sign: float = 1.0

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
	var re := RegEx.new()
	re.compile("_?\\d+$")
	# skeleton space -> model space (imported files often wrap the rig in rotated/scaled nodes)
	var k := Transform3D()
	var nd: Node = sk
	while nd != null and nd != node:
		if nd is Node3D:
			k = (nd as Node3D).transform * k
		nd = nd.get_parent()
	k.basis = k.basis.orthonormalized()
	for i in sk.get_bone_count():
		var n: String = sk.get_bone_name(i)
		bi[n] = i
		rest_g[n] = k * sk.get_bone_global_rest(i)
		var cn: String = re.sub(n, "").replace("_", "").to_lower().replace("lowerarm", "forearm")
		names[cn] = n
	# which side is the player's left: the one whose shoulder sits on the model's +X
	if names.has("upperarml") and names.has("upperarmr"):
		var lx: float = (rest_g[names["upperarml"]] as Transform3D).origin.x
		sides = ["L", "R"] if lx > 0.0 else ["R", "L"]
	for f in ["index", "middle", "ring", "pinkie", "pinky"]:
		if names.has(f + "1" + sides[0].to_lower()):
			fingers.append(f)
	# palm centre: halfway from the wrist to the knuckles of this model's hand
	if fingers.size() > 0:
		var hr: Transform3D = rest_g[N("hand" + sides[0])]
		var kr: Transform3D = rest_g[N(fingers[0] + "1" + sides[0])]
		PALM = clampf(hr.origin.distance_to(kr.origin) * 0.5, 0.02, 0.08)
	# eyes (if the rig has them) tell us where the camera sits
	if names.has("eyel") and names.has("eyer"):
		shoulder_drop = ((rest_g[names["eyel"]] as Transform3D).origin + (rest_g[names["eyer"]] as Transform3D).origin) * 0.5
	if keep_materials:
		for m in node.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(m as MeshInstance3D).extra_cull_margin = 2.0
		return true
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
	node.transform = Transform3D(rot.scaled(Vector3.ONE * SCALE), rig.camera.position - rot * shoulder_drop * SCALE)
	for i in 2:
		_solve_arm(rig, i, curl[i])


## World positions of the fingertips of hand i (index, other finger, thumb). Used for pressing
## buttons; they never collide with the world.
func tips(i: int) -> Array:
	var out: Array = []
	if node == null or sk == null:
		return out
	var sfx: String = sides[i]
	var xf: Transform3D = sk.global_transform
	for f in fingers + ["thumb"]:
		var a: String = N("%s2%s" % [f, sfx])
		var b: String = N("%s3%s" % [f, sfx])
		if not (bi.has(a) and bi.has(b)):
			continue
		var pa: Vector3 = xf * sk.get_bone_global_pose(bi[a]).origin
		var pb: Vector3 = xf * sk.get_bone_global_pose(bi[b]).origin
		out.append(pb + (pb - pa) * 0.9)
	return out


func N(cn: String) -> String:
	return names.get(cn.to_lower(), cn)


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


func _solve_arm(rig: Node3D, i: int, cv: Variant) -> void:
	# cv: [index, other fingers, thumb] curl 0..1 (or one number for all)
	var ci: float = float(cv[0]) if cv is Array else float(cv)
	var co: float = float(cv[1]) if cv is Array else float(cv)
	var ct: float = float(cv[2]) if cv is Array else float(cv)
	var sfx: String = sides[i]
	var side_x: float = 1.0 if i == 0 else -1.0
	var k: float = -1.0 if i == 0 else 1.0                        # hand chirality
	var m: Basis = node.transform.basis
	var inv: Transform3D = node.transform.affine_inverse()
	var cb: Basis = rig.hand_basis(i)
	var fg: Vector3 = -cb.z                                       # fingers point where the controller points
	var th: Vector3 = cb.y                                        # thumb on top
	var bt: Basis = m.inverse() * Basis(th, fg, th.cross(fg) * k)
	var hand_rest: Transform3D = rest_g[N("hand" + sfx)]
	var d_r: Vector3 = hand_rest.basis.y.normalized()
	var th_r: Vector3 = (rest_g[N("thumb1" + sfx)] as Transform3D).origin - hand_rest.origin
	th_r = (th_r - d_r * th_r.dot(d_r)).normalized()
	var bm: Basis = Basis(th_r, d_r, th_r.cross(d_r) * k)
	var rot: Basis = (bt * bm.transposed()).orthonormalized()
	var bh: Basis = rot * hand_rest.basis
	var fing_dir: Vector3 = bh.y.normalized()
	var wrist: Vector3 = inv * (rig.fists[i].position) - fing_dir * PALM
	if not (wrist.is_finite() and fing_dir.is_finite()):
		return

	var ua_r: Transform3D = rest_g[N("upperarm" + sfx)]
	var fa_r: Transform3D = rest_g[N("forearm" + sfx)]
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

	var sh_b: Basis = (rest_g[N("shoulder" + sfx)] as Transform3D).basis
	var bu: Basis = Basis(Quaternion(ua_r.basis.y.normalized(), (elbow - s_pt).normalized())) * ua_r.basis
	_set_bone(N("upperarm" + sfx), sh_b.transposed() * bu, st)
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
	_set_bone(N("forearm" + sfx), bu.transposed() * bf, 1.0)
	_set_bone(N("hand" + sfx), bf.transposed() * bh, 1.0 / st)

	var palm_n: Vector3 = th_r.cross(d_r) * k
	var sgn: float = signf(palm_n.dot(hand_rest.basis.z))
	if sgn == 0.0:
		sgn = 1.0
	var amts: Array = [0.8, 1.1, 0.9]
	for fi in fingers.size():
		var g: float = ci if fi == 0 else co
		for j in 3:
			_curl_bone(N("%s%d%s" % [fingers[fi], j + 1, sfx]), float(amts[j]) * g * sgn * curl_sign)
	for j in 3:
		_curl_bone(N("thumb%d%s" % [j + 1, sfx]), [0.35, 0.7, 0.6][j] * ct * sgn * curl_sign)
