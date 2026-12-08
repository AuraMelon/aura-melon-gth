extends Node3D
## One other player's avatar: a head and the same teal arms you have, with the arms solved locally
## from the networked hand positions. The container sits at the world origin with no rotation, so
## "local" space here is world space - which is what PlayerArms expects from a rig.

const PlayerArms = preload("res://scripts/player_arms.gd")

var arms = null
var head_root: Node3D
var _head_mat: StandardMaterial3D

# Duck-typed "rig" that PlayerArms.update() reads.
var camera: Node3D
var left_hand: Node3D
var right_hand: Node3D
var fists: Array[Node3D] = []
var _hb: Array[Basis] = [Basis(), Basis()]

var last_seen: float = 0.0
var _have: bool = false
var _head: Transform3D
var _hand: Array[Transform3D] = [Transform3D(), Transform3D()]
var _grip: Array[float] = [0.0, 0.0]
var area: int = 1


func hand_basis(i: int) -> Basis:
	return _hb[i]


func _ready() -> void:
	camera = Node3D.new()
	add_child(camera)
	left_hand = Node3D.new()
	add_child(left_hand)
	right_hand = Node3D.new()
	add_child(right_hand)
	for i in 2:
		var f := Node3D.new()
		add_child(f)
		fists.append(f)
	arms = PlayerArms.new()
	arms.build(self, "res://models/player_arms.glb")
	_build_head()


func _build_head() -> void:
	head_root = Node3D.new()
	add_child(head_root)
	_head_mat = StandardMaterial3D.new()
	_head_mat.roughness = 0.5
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.14
	hm.height = 0.3
	hm.radial_segments = 16
	hm.rings = 10
	head.mesh = hm
	head.material_override = _head_mat
	head_root.add_child(head)
	# a dark wrap-around visor
	var visor := MeshInstance3D.new()
	var vm := SphereMesh.new()
	vm.radius = 0.145
	vm.height = 0.3
	vm.radial_segments = 16
	vm.rings = 10
	visor.mesh = vm
	var vmat := StandardMaterial3D.new()
	vmat.albedo_color = Color(0.03, 0.04, 0.06)
	vmat.roughness = 0.15
	vmat.metallic = 0.3
	visor.mesh = vm
	visor.material_override = vmat
	visor.scale = Vector3(1.0, 0.42, 1.02)
	visor.position = Vector3(0, 0.02, 0.07)
	head_root.add_child(visor)


func set_color(idx: int) -> void:
	var hues: Array = [Color(0.9, 0.3, 0.3), Color(0.95, 0.65, 0.2), Color(0.95, 0.9, 0.3),
		Color(0.4, 0.8, 0.4), Color(0.3, 0.7, 0.9), Color(0.6, 0.45, 0.9), Color(0.95, 0.5, 0.8), Color(0.6, 0.6, 0.65)]
	_head_mat.albedo_color = hues[idx % hues.size()]


func apply(pose: Dictionary, now: float) -> void:
	last_seen = now
	area = int(pose["area"])
	if not _have:
		_head = pose["head"]
		_hand = [pose["left"], pose["right"]]
		_have = true
	# targets are smoothed toward in _process
	_t_head = pose["head"]
	_t_hand = [pose["left"], pose["right"]]
	_grip = [pose["gl"], pose["gr"]]


var _t_head: Transform3D
var _t_hand: Array[Transform3D] = [Transform3D(), Transform3D()]


func _process(delta: float) -> void:
	if not _have or arms == null:
		return
	var k: float = clampf(delta * 14.0, 0.0, 1.0)
	_head = _head.interpolate_with(_t_head, k)
	for i in 2:
		_hand[i] = _hand[i].interpolate_with(_t_hand[i], k)
	camera.position = _head.origin
	camera.transform.basis = _head.basis
	for i in 2:
		fists[i].position = _hand[i].origin
		_hb[i] = _hand[i].basis
	var fwd: Vector3 = -_head.basis.z
	var yaw: float = atan2(-fwd.x, -fwd.z) if Vector2(fwd.x, fwd.z).length() > 0.05 else 0.0
	arms.update(self, yaw, _grip)
	head_root.transform = _head
