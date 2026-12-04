extends Node3D
## Falling snow and drifting mist that follow the player's head through the forest.

const TextureGen = preload("res://scripts/texture_gen.gd")

var _snow: CPUParticles3D
var _mist: CPUParticles3D


func _ready() -> void:
	_build_snow()
	_build_mist()


func set_active(on: bool) -> void:
	visible = on
	_snow.emitting = on
	_mist.emitting = on


func _build_snow() -> void:
	_snow = CPUParticles3D.new()
	_snow.amount = 800
	_snow.lifetime = 8.0
	_snow.preprocess = 8.0
	_snow.local_coords = false
	_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_snow.emission_box_extents = Vector3(12.0, 0.5, 12.0)
	_snow.position = Vector3(0.0, 8.0, 0.0)
	_snow.direction = Vector3(0.25, -1.0, 0.1)
	_snow.spread = 12.0
	_snow.initial_velocity_min = 0.9
	_snow.initial_velocity_max = 1.7
	_snow.gravity = Vector3(0.35, -0.4, 0.1)
	_snow.scale_amount_min = 0.5
	_snow.scale_amount_max = 1.2
	_snow.angular_velocity_min = -40.0
	_snow.angular_velocity_max = 40.0
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = TextureGen.glow_texture(32, 0.9)
	m.albedo_color = Color(0.92, 0.95, 1.0, 0.9)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.disable_fog = true
	m.no_depth_test = false
	q.material = m
	_snow.mesh = q
	add_child(_snow)


func _build_mist() -> void:
	_mist = CPUParticles3D.new()
	_mist.amount = 22
	_mist.lifetime = 14.0
	_mist.preprocess = 14.0
	_mist.local_coords = false
	_mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_mist.emission_box_extents = Vector3(22.0, 0.6, 22.0)
	_mist.position = Vector3(0.0, 0.9, 0.0)
	_mist.direction = Vector3(1.0, 0.0, 0.3)
	_mist.spread = 25.0
	_mist.initial_velocity_min = 0.25
	_mist.initial_velocity_max = 0.6
	_mist.gravity = Vector3.ZERO
	_mist.scale_amount_min = 0.8
	_mist.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(0.7, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	_mist.scale_amount_curve = curve
	var q := QuadMesh.new()
	q.size = Vector2(9.0, 3.2)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = TextureGen.glow_texture(64, 1.2)
	m.albedo_color = Color(0.55, 0.62, 0.75, 0.22)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.disable_fog = true
	q.material = m
	_mist.mesh = q
	add_child(_mist)
