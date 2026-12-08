extends RefCounted
## All materials. Textures are made by tools/make_assets.py. `tile` is metres per texture repeat.

static func _tex(n: String) -> Texture2D:
	return load("res://textures/%s.png" % n) as Texture2D


static func _std(tex: String, col: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if tex != "":
		m.albedo_texture = _tex(tex)
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func build(geo) -> void:
	var M: Dictionary = geo.mats
	var T: Dictionary = geo.tile
	var add := func(n: String, m: Material, t: float) -> void:
		M[n] = m
		T[n] = t
	add.call("grass", _std("grass", Color(1, 1, 1), 0.95), 5.0)
	add.call("lawn_dark", _std("grass", Color(0.85, 0.9, 0.8), 0.95), 5.0)
	add.call("dirt", _std("dirt", Color(1, 1, 1), 1.0), 3.0)
	add.call("asphalt", _std("asphalt", Color(1, 1, 1), 0.85), 7.0)
	add.call("concrete", _std("concrete", Color(1, 1, 1), 0.9), 1.6)
	add.call("concrete_plain", _std("concrete", Color(0.95, 0.94, 0.9), 0.9), 6.0)
	var sid := {"white": Color(0.96, 0.95, 0.92), "yellow": Color(0.98, 0.9, 0.66), "blue": Color(0.62, 0.72, 0.82),
		"sage": Color(0.68, 0.76, 0.62), "beige": Color(0.86, 0.78, 0.66), "red": Color(0.72, 0.22, 0.17)}
	for k: String in sid:
		add.call("siding_" + k, _std("siding", sid[k], 0.85), 2.4)
	add.call("shingle_dark", _std("shingles", Color(0.62, 0.62, 0.66), 0.9), 2.2)
	add.call("shingle_brown", _std("shingles", Color(0.85, 0.66, 0.52), 0.9), 2.2)
	add.call("brick", _std("brick", Color(1, 1, 1), 0.9), 1.8)
	add.call("wood", _std("wood", Color(1, 1, 1), 0.85), 1.6)
	add.call("wood_dark", _std("wood", Color(0.62, 0.48, 0.4), 0.85), 1.6)
	add.call("trim", _std("", Color(0.95, 0.94, 0.9), 0.6), 1.0)
	add.call("shutter", _std("", Color(0.14, 0.18, 0.22), 0.6), 1.0)
	var glass := _std("", Color(0.16, 0.22, 0.3), 0.08, 0.4)
	add.call("glass", glass, 1.0)
	var lit := _std("", Color(0.35, 0.28, 0.2), 0.1, 0.2)
	lit.emission_enabled = true
	lit.emission = Color(1.0, 0.72, 0.4)
	lit.emission_energy_multiplier = 0.6
	add.call("glass_lit", lit, 1.0)
	add.call("door_red", _std("", Color(0.55, 0.1, 0.08), 0.5), 1.0)
	add.call("door_navy", _std("", Color(0.1, 0.14, 0.26), 0.5), 1.0)
	add.call("door_green", _std("", Color(0.12, 0.28, 0.2), 0.5), 1.0)
	add.call("garage", _std("siding", Color(0.93, 0.93, 0.9), 0.7), 1.2)
	add.call("metal_black", _std("", Color(0.04, 0.04, 0.045), 0.45, 0.6), 1.0)
	add.call("metal_grey", _std("", Color(0.5, 0.52, 0.55), 0.4, 0.7), 1.0)
	add.call("metal_red", _std("", Color(0.6, 0.08, 0.06), 0.45, 0.3), 1.0)
	add.call("metal_blue", _std("", Color(0.1, 0.3, 0.6), 0.45, 0.3), 1.0)
	add.call("pole", _std("bark", Color(0.85, 0.7, 0.55), 0.9), 1.5)
	add.call("bark", _std("bark", Color(1.25, 1.15, 1.05), 0.95), 1.6)
	add.call("rubber", _std("", Color(0.05, 0.05, 0.05), 0.8), 1.0)
	add.call("snow", _std("snow", Color(1, 1, 1), 0.7), 4.0)
	add.call("rock", _std("concrete", Color(0.55, 0.55, 0.58), 0.95), 2.0)
	add.call("car_red", _std("", Color(0.55, 0.06, 0.05), 0.3, 0.5), 1.0)
	add.call("car_blue", _std("", Color(0.12, 0.2, 0.42), 0.3, 0.5), 1.0)
	add.call("car_white", _std("", Color(0.85, 0.85, 0.83), 0.3, 0.4), 1.0)
	add.call("plastic_green", _std("", Color(0.15, 0.5, 0.2), 0.6), 1.0)
	add.call("plastic_yellow", _std("", Color(0.95, 0.75, 0.15), 0.6), 1.0)
	add.call("lamp", _std("", Color(1.0, 0.95, 0.8), 0.3), 1.0)
	for k in [["leaves", Color(0.95, 1.0, 0.85)], ["leaves_b", Color(1.1, 1.05, 0.7)], ["bush", Color(0.7, 0.85, 0.65)], ["pine", Color(0.55, 0.7, 0.6)]]:
		var lm := _std("leaves", k[1], 0.9)
		lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		lm.alpha_scissor_threshold = 0.45
		lm.cull_mode = BaseMaterial3D.CULL_DISABLED
		lm.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		add.call(k[0], lm, 1.0)
	var water := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, cull_back;
void vertex() {}
void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME;
	vec3 n = normalize(vec3(sin(wp.x * 2.1 + t * 1.3) * 0.08 + sin(wp.z * 3.7 - t * 2.0) * 0.06, 1.0, cos(wp.z * 1.7 + t) * 0.08));
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
	ALBEDO = vec3(0.12, 0.26, 0.24);
	ROUGHNESS = 0.06;
	METALLIC = 0.2;
	ALPHA = 0.82;
}
"""
	water.shader = sh
	add.call("water", water, 1.0)
