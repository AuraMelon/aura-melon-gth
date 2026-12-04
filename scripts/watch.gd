extends Node3D
## Chunky rubber wrist watch worn on the left wrist. Build it with setup(hand), then call
## update_face(...) a few times a second. The bezel glows green when safe and red when hunted.

const WatchFace = preload("res://scripts/watch_face.gd")

var face = null
var viewport: SubViewport
var _bezel_mat: StandardMaterial3D
var _case_root: Node3D
var _since_refresh: float = 0.0


func setup(hand: Node3D) -> void:
	hand.add_child(self)
	position = Vector3(0.0, 0.0, 0.2)
	rotation_degrees = Vector3(0.0, 0.0, -38.0)     # roll the dial towards the player's eyes
	scale = Vector3(1.15, 1.15, 1.15)

	viewport = SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	face = WatchFace.new()
	face.size = Vector2(256.0, 256.0)
	viewport.add_child(face)

	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.95, 0.42, 0.08)
	rubber.roughness = 0.55
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.06, 0.07)
	dark.roughness = 0.35
	dark.metallic = 0.5
	_bezel_mat = StandardMaterial3D.new()
	_bezel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bezel_mat.albedo_color = Color(0.2, 1.0, 0.5)
	_bezel_mat.disable_fog = true

	# Wide rubber strap around the forearm (arm runs along Z).
	var strap := TorusMesh.new()
	strap.inner_radius = 0.056
	strap.outer_radius = 0.082
	strap.rings = 28
	strap.ring_segments = 10
	var strap_mi := MeshInstance3D.new()
	strap_mi.mesh = strap
	strap_mi.material_override = rubber
	strap_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	strap_mi.scale = Vector3(1.0, 1.0, 0.9)
	add_child(strap_mi)

	# Fat rubber lugs joining the case to the strap.
	for sz in [-1.0, 1.0]:
		var lug := BoxMesh.new()
		lug.size = Vector3(0.06, 0.026, 0.03)
		var li := MeshInstance3D.new()
		li.mesh = lug
		li.material_override = rubber
		li.position = Vector3(0.0, 0.088, 0.052 * sz)
		add_child(li)

	_case_root = Node3D.new()
	_case_root.position = Vector3(0.0, 0.094, 0.0)
	_case_root.rotation_degrees = Vector3(18.0, 0.0, 0.0)    # tilt the dial up towards the viewer
	add_child(_case_root)

	var case_mesh := CylinderMesh.new()
	case_mesh.top_radius = 0.054
	case_mesh.bottom_radius = 0.058
	case_mesh.height = 0.03
	case_mesh.radial_segments = 28
	case_mesh.rings = 1
	var case_mi := MeshInstance3D.new()
	case_mi.mesh = case_mesh
	case_mi.material_override = dark
	_case_root.add_child(case_mi)

	var bezel := TorusMesh.new()
	bezel.inner_radius = 0.048
	bezel.outer_radius = 0.0545
	bezel.rings = 32
	bezel.ring_segments = 6
	var bezel_mi := MeshInstance3D.new()
	bezel_mi.mesh = bezel
	bezel_mi.material_override = _bezel_mat
	bezel_mi.position = Vector3(0.0, 0.016, 0.0)
	bezel_mi.scale = Vector3(1.0, 0.45, 1.0)
	_case_root.add_child(bezel_mi)

	# The dial.
	var quad := QuadMesh.new()
	quad.size = Vector2(0.096, 0.096)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	dm.alpha_scissor_threshold = 0.4
	dm.albedo_texture = viewport.get_texture()
	dm.disable_fog = true
	dm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var face_mi := MeshInstance3D.new()
	face_mi.mesh = quad
	face_mi.material_override = dm
	face_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	face_mi.position = Vector3(0.0, 0.0175, 0.0)
	_case_root.add_child(face_mi)

	# Crown and side buttons.
	var crown := CylinderMesh.new()
	crown.top_radius = 0.009
	crown.bottom_radius = 0.009
	crown.height = 0.018
	crown.radial_segments = 10
	crown.rings = 1
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.9, 0.15, 0.1)
	red.roughness = 0.4
	for k in 2:
		var cm := MeshInstance3D.new()
		cm.mesh = crown
		cm.material_override = red if k == 0 else dark
		cm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		cm.position = Vector3(0.0, 0.003 + float(k) * 0.008, -0.061)
		_case_root.add_child(cm)


## status: {"mode","player_pos","heading_deg","monster_pos","monster_dist","monster_active",
##          "hunted","safe","status_text","countdown","caught","escapes","landmarks"}
func update_face(d: Dictionary) -> void:
	for key: String in d:
		face.set(key, d[key])
	var th: float = face.threat()
	var col: Color = Color(0.2, 1.0, 0.5)
	if face.mode == "lobby":
		col = Color(1.0, 0.65, 0.15)
	elif not face.safe:
		col = Color(1.0, 0.25, 0.15)
	if th > 0.0:
		var p: float = 0.55 + 0.45 * sin(Time.get_ticks_msec() * 0.001 * (4.0 + th * 14.0))
		col = Color(1.0, 0.1, 0.08) * p + Color(0.1, 0.0, 0.0)
	_bezel_mat.albedo_color = col
