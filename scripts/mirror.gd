extends RefCounted
## A standing mirror. A SubViewport is drawn from the player's reflected eye position through the
## mirror's rectangle (an off-axis frustum), and shown flipped on a quad. The mirror camera also
## sees a full copy of the player's ape (with its head), which the first-person view never shows.

const SIZE := Vector2(2.4, 2.6)
const PX := Vector2i(480, 520)
const SEE_MIRROR_APE := 2        # visual layer 2
const HIDE_FIRST_APE := 4        # visual layer 3 (your own headless ape)
const MAX_DIST := 11.0

var holder: Node3D
var vp: SubViewport
var cam: Camera3D
var shown: bool = false
var _frame: int = 0


func build(parent: Node3D, local_pos: Vector3, yaw: float) -> void:
	holder = Node3D.new()
	holder.name = "Mirror"
	holder.position = local_pos
	holder.rotation.y = yaw
	parent.add_child(holder)

	vp = SubViewport.new()
	vp.size = PX
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.handle_input_locally = false
	vp.gui_disable_input = true
	holder.add_child(vp)
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~HIDE_FIRST_APE
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	vp.add_child(cam)
	cam.current = true

	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tex : filter_linear;
void fragment() {
	vec2 uv = vec2(1.0 - UV.x, UV.y);
	vec3 c = texture(tex, uv).rgb * vec3(0.9, 0.95, 1.0);
	vec2 e = abs(UV - 0.5) * 2.0;
	c *= 1.0 - 0.35 * smoothstep(0.55, 1.0, max(e.x, e.y));
	ALBEDO = c;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tex", vp.get_texture())
	var quad := QuadMesh.new()
	quad.size = SIZE
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.position = Vector3(0.0, 1.65, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)

	# Frame and base.
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.08, 0.07, 0.07)
	frame.metallic = 0.5
	frame.roughness = 0.55
	for d: Array in [[Vector3(SIZE.x + 0.3, 0.15, 0.12), Vector3(0.0, 1.65 + SIZE.y * 0.5 + 0.07, -0.02)],
			[Vector3(SIZE.x + 0.3, 0.15, 0.12), Vector3(0.0, 1.65 - SIZE.y * 0.5 - 0.07, -0.02)],
			[Vector3(0.15, SIZE.y, 0.12), Vector3(SIZE.x * 0.5 + 0.07, 1.65, -0.02)],
			[Vector3(0.15, SIZE.y, 0.12), Vector3(-SIZE.x * 0.5 - 0.07, 1.65, -0.02)],
			[Vector3(SIZE.x + 0.5, 0.2, 0.7), Vector3(0.0, 0.1, -0.2)]]:
		var b := BoxMesh.new()
		b.size = d[0]
		var bm := MeshInstance3D.new()
		bm.mesh = b
		bm.material_override = frame
		bm.position = d[1]
		holder.add_child(bm)


## World-space positions of the mirror's two solid posts (for the obstacle grid).
func post_positions() -> Array:
	var out: Array = []
	for sx in [-0.7, 0.7]:
		var p: Vector3 = holder.global_transform * Vector3(sx, 0.0, -0.15)
		out.append(Vector2(p.x, p.z))
	return out


## Called every frame. `active`: the mirror's room is the one the player is in.
func update(player: Node3D, active: bool) -> void:
	var eye: Vector3 = player.camera.global_position
	var c: Vector3 = holder.global_position + holder.global_transform.basis.y * 1.65
	var n: Vector3 = holder.global_transform.basis.z.normalized()
	var xm: Vector3 = holder.global_transform.basis.x.normalized()
	var ym: Vector3 = holder.global_transform.basis.y.normalized()
	var dist: float = (eye - c).dot(n)
	var fwd: Vector3 = -player.camera.global_transform.basis.z
	var to: Vector3 = (c - eye)
	var want: bool = active and dist > 0.15 and to.length() < MAX_DIST and fwd.dot(to.normalized()) > 0.05
	if want != shown:
		shown = want
		player.set_mirror_ape(want)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE if want else SubViewport.UPDATE_DISABLED
	if not shown:
		return
	var eye_r: Vector3 = eye - 2.0 * dist * n
	var cam_b := Basis(-xm, ym, -n)
	cam.global_transform = Transform3D(cam_b, eye_r)
	var v: Vector3 = c - eye_r
	cam.set_frustum(SIZE.y, Vector2(v.dot(cam_b.x), v.dot(cam_b.y)), dist, 90.0)
	# Draw at half the frame rate: the mirror image does not need more.
	_frame += 1
	if _frame % 2 == 0:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
