extends Node3D
## Builds a skinned GLB from the arrays written by tools/make_arms.py.
## DATADIR=<folder with *.bin + bones.json> OUTGLB=<file.glb> godot --headless --path tools/glb_export

func _dd() -> String:
	return OS.get_environment("DATADIR") + "/"
func f32(n: String) -> PackedFloat32Array: return FileAccess.get_file_as_bytes(_dd() + n).to_float32_array()
func i32(n: String) -> PackedInt32Array: return FileAccess.get_file_as_bytes(_dd() + n).to_int32_array()
func gbasis(b: Dictionary) -> Basis:
	var h := Vector3(b["head"][0], b["head"][1], b["head"][2]); var t := Vector3(b["tail"][0], b["tail"][1], b["tail"][2])
	var u := Vector3(b["up"][0], b["up"][1], b["up"][2])
	var y := (t - h).normalized(); var z := (u - y * u.dot(y)).normalized(); var x := y.cross(z).normalized()
	return Basis(x, y, z)
func _ready() -> void:
	var js = JSON.parse_string(FileAccess.get_file_as_string(_dd() + "bones.json"))
	var bones: Array = js["bones"]
	var idx := {}
	var root := Node3D.new(); root.name = "PlayerArms"; add_child(root)
	var sk := Skeleton3D.new(); sk.name = "Skeleton"; root.add_child(sk)
	var gl: Array = []
	for b in bones:
		idx[b["name"]] = sk.get_bone_count(); sk.add_bone(b["name"])
		gl.append(Transform3D(gbasis(b), Vector3(b["head"][0], b["head"][1], b["head"][2])))
	for i in bones.size():
		var p: String = bones[i]["parent"]; var local: Transform3D = gl[i]
		if p != "":
			sk.set_bone_parent(i, idx[p]); local = gl[idx[p]].affine_inverse() * gl[i]
		sk.set_bone_rest(i, local); sk.set_bone_pose_position(i, local.origin); sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
	var pos := f32("pos.bin"); var nrm := f32("nrm.bin"); var col := f32("col.bin")
	var n := pos.size() / 3
	var P := PackedVector3Array(); var N := PackedVector3Array(); var C := PackedColorArray()
	P.resize(n); N.resize(n); C.resize(n)
	for i in n:
		P[i] = Vector3(pos[i*3], pos[i*3+1], pos[i*3+2]); N[i] = Vector3(nrm[i*3], nrm[i*3+1], nrm[i*3+2])
		C[i] = Color(col[i*4], col[i*4+1], col[i*4+2], 1.0)
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = P; arrays[Mesh.ARRAY_NORMAL] = N; arrays[Mesh.ARRAY_COLOR] = C
	arrays[Mesh.ARRAY_BONES] = i32("bi.bin"); arrays[Mesh.ARRAY_WEIGHTS] = f32("bw.bin")
	if FileAccess.file_exists(_dd() + "rest.bin"):
		var r := f32("rest.bin")
		var U1 := PackedVector2Array(); var U2 := PackedVector2Array()
		U1.resize(n); U2.resize(n)
		for i in n:
			U1[i] = Vector2(r[i*3], r[i*3+1]); U2[i] = Vector2(r[i*3+2], 0.0)
		arrays[Mesh.ARRAY_TEX_UV] = U1; arrays[Mesh.ARRAY_TEX_UV2] = U2
	var ind := i32("idx.bin")
	arrays[Mesh.ARRAY_INDEX] = ind
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "skin")
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.roughness = 0.42; m.metallic_specular = 0.6
	mesh.surface_set_material(0, m)
	var mi := MeshInstance3D.new(); mi.name = "Arms"; mi.mesh = mesh; sk.add_child(mi)
	mi.skin = sk.create_skin_from_rest_transforms(); mi.skeleton = NodePath("..")
	for q in [root, sk, mi]: q.owner = root
	var doc := GLTFDocument.new(); var state := GLTFState.new()
	var err: int = doc.append_from_scene(root, state)
	err += doc.write_to_filesystem(state, OS.get_environment("OUTGLB"))
	print("EXPORT ", err, " bones=", bones.size(), " verts=", n, " tris=", ind.size() / 3)
	get_tree().quit()
