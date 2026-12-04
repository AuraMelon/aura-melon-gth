extends Node3D
## A proper campfire: bark logs, ring of stones, flame / ember / smoke particles,
## a flickering light that throws warm light over the trees, and a crackle sound.

const TextureGen = preload("res://scripts/texture_gen.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

var light: OmniLight3D
var glow_disc: MeshInstance3D
var _t: float = 0.0
var _glow_tex: ImageTexture


func setup(bark_mat: Material, rock_mesh: Mesh, rock_mat: Material, glow_tex: ImageTexture) -> void:
	_glow_tex = glow_tex
	_add_logs(bark_mat)
	_add_stones(rock_mesh, rock_mat)
	_add_coals()
	_add_particles()
	_add_light()
	_add_sound()


func _add_logs(bark_mat: Material) -> void:
	var log_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.75, 0.6, 0.5))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.1
	cyl.bottom_radius = 0.12
	cyl.height = 1.3
	cyl.radial_segments = 8
	cyl.rings = 1
	log_mesh = ArrayMesh.new()
	log_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cyl.get_mesh_arrays())
	for i in 5:
		var mi := MeshInstance3D.new()
		mi.mesh = log_mesh
		mi.material_override = bark_mat
		mi.position = Vector3(0.0, 0.17, 0.0)
		mi.rotation_degrees = Vector3(78.0 + float(i % 2) * 6.0, float(i) * 72.0, 0.0)
		add_child(mi)


func _add_stones(rock_mesh: Mesh, rock_mat: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 11:
		var a: float = TAU * float(i) / 11.0 + rng.randf_range(-0.1, 0.1)
		var s: float = rng.randf_range(0.16, 0.26)
		var mi := MeshInstance3D.new()
		mi.mesh = rock_mesh
		mi.material_override = rock_mat
		mi.position = Vector3(cos(a) * 0.9, s * 0.35, sin(a) * 0.9)
		mi.scale = Vector3(s * 1.2, s, s * 1.1)
		mi.rotation.y = rng.randf() * TAU
		add_child(mi)


func _add_coals() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.7
	disc.bottom_radius = 0.7
	disc.height = 0.01
	disc.radial_segments = 20
	disc.rings = 1
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.9, 0.25, 0.05)
	glow_disc = MeshInstance3D.new()
	glow_disc.mesh = disc
	glow_disc.material_override = m
	glow_disc.position = Vector3(0.0, 0.08, 0.0)
	add_child(glow_disc)

	# Wide warm pool of light on the ground.
	var pool := QuadMesh.new()
	pool.size = Vector2(9.0, 9.0)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.albedo_texture = _glow_tex
	pm.albedo_color = Color(1.0, 0.45, 0.12, 0.35)
	pm.disable_fog = true
	var pool_inst := MeshInstance3D.new()
	pool_inst.mesh = pool
	pool_inst.material_override = pm
	pool_inst.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	pool_inst.position = Vector3(0.0, 0.07, 0.0)
	add_child(pool_inst)


func _particle_mat(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_texture = _glow_tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	return m


func _ramp(offsets: Array, colors: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	return g


func _add_particles() -> void:
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 0.7))
	shrink.add_point(Vector2(0.25, 1.0))
	shrink.add_point(Vector2(1.0, 0.05))

	# Flames: tall additive blobs that rise, flicker and fade orange -> red.
	var flames := CPUParticles3D.new()
	flames.amount = 34
	flames.lifetime = 0.85
	flames.preprocess = 1.0
	flames.local_coords = false
	var fq := QuadMesh.new()
	fq.size = Vector2(0.6, 1.15)
	flames.mesh = fq
	flames.material_override = _particle_mat(true)
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.26
	flames.direction = Vector3.UP
	flames.spread = 12.0
	flames.gravity = Vector3(0.0, 1.5, 0.0)
	flames.initial_velocity_min = 0.2
	flames.initial_velocity_max = 0.8
	flames.scale_amount_min = 0.55
	flames.scale_amount_max = 0.95
	flames.scale_amount_curve = shrink
	flames.color_ramp = _ramp([0.0, 0.25, 0.65, 1.0],
			[Color(1.0, 0.95, 0.55, 0.0), Color(1.0, 0.6, 0.15, 0.85), Color(0.9, 0.22, 0.04, 0.55), Color(0.35, 0.05, 0.0, 0.0)])
	flames.position = Vector3(0.0, 0.45, 0.0)
	add_child(flames)

	# Bright core.
	var core := CPUParticles3D.new()
	core.amount = 14
	core.lifetime = 0.6
	core.preprocess = 1.0
	core.local_coords = false
	var cq := QuadMesh.new()
	cq.size = Vector2(0.35, 0.7)
	core.mesh = cq
	core.material_override = _particle_mat(true)
	core.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	core.emission_sphere_radius = 0.15
	core.direction = Vector3.UP
	core.spread = 8.0
	core.gravity = Vector3(0.0, 1.0, 0.0)
	core.initial_velocity_min = 0.1
	core.initial_velocity_max = 0.4
	core.scale_amount_curve = shrink
	core.color_ramp = _ramp([0.0, 0.3, 1.0],
			[Color(1.0, 1.0, 0.8, 0.0), Color(1.0, 0.9, 0.5, 0.9), Color(1.0, 0.5, 0.1, 0.0)])
	core.position = Vector3(0.0, 0.35, 0.0)
	add_child(core)

	# Sparks that float up and away.
	var sparks := CPUParticles3D.new()
	sparks.amount = 28
	sparks.lifetime = 2.6
	sparks.preprocess = 2.6
	sparks.local_coords = false
	var sq := QuadMesh.new()
	sq.size = Vector2(0.05, 0.05)
	sparks.mesh = sq
	sparks.material_override = _particle_mat(true)
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.3
	sparks.direction = Vector3.UP
	sparks.spread = 35.0
	sparks.gravity = Vector3(0.2, 0.5, 0.1)
	sparks.initial_velocity_min = 0.8
	sparks.initial_velocity_max = 2.4
	sparks.damping_min = 0.3
	sparks.damping_max = 0.8
	sparks.color_ramp = _ramp([0.0, 0.2, 0.8, 1.0],
			[Color(1.0, 0.8, 0.3, 0.0), Color(1.0, 0.7, 0.2, 1.0), Color(1.0, 0.35, 0.05, 0.7), Color(0.6, 0.1, 0.0, 0.0)])
	sparks.position = Vector3(0.0, 0.6, 0.0)
	add_child(sparks)

	# Smoke.
	var smoke := CPUParticles3D.new()
	smoke.amount = 18
	smoke.lifetime = 4.0
	smoke.preprocess = 4.0
	smoke.local_coords = false
	var smq := QuadMesh.new()
	smq.size = Vector2(1.0, 1.0)
	smoke.mesh = smq
	var smoke_mat: StandardMaterial3D = _particle_mat(false)
	smoke_mat.render_priority = -1
	smoke.material_override = smoke_mat
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.2
	smoke.direction = Vector3.UP
	smoke.spread = 10.0
	smoke.gravity = Vector3(0.25, 0.7, 0.1)
	smoke.initial_velocity_min = 0.3
	smoke.initial_velocity_max = 0.7
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 2.4))
	smoke.scale_amount_curve = grow
	smoke.color_ramp = _ramp([0.0, 0.2, 1.0],
			[Color(0.25, 0.22, 0.2, 0.0), Color(0.22, 0.2, 0.19, 0.28), Color(0.1, 0.1, 0.11, 0.0)])
	smoke.position = Vector3(0.0, 1.5, 0.0)
	add_child(smoke)


func _add_light() -> void:
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.22)
	light.light_energy = 3.2
	light.omni_range = 30.0
	light.omni_attenuation = 1.3
	light.shadow_enabled = false
	light.position = Vector3(0.0, 1.3, 0.0)
	add_child(light)


func _add_sound() -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = AudioGen.crackle()
	p.unit_size = 6.0
	p.max_distance = 70.0
	p.volume_db = -3.0
	p.autoplay = true
	add_child(p)


func _process(delta: float) -> void:
	_t += delta
	if light != null:
		var f: float = 0.5 * sin(_t * 13.0) + 0.3 * sin(_t * 7.3 + 1.0) + 0.25 * sin(_t * 23.0 + 2.0)
		light.light_energy = 3.2 + f * 0.45
		light.position.x = sin(_t * 5.0) * 0.08
		light.position.z = cos(_t * 6.1) * 0.08
