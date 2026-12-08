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
	m.vertex_color_use_as_albedo = true        # baked contact shadows (see geo.gd)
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
	# --- the black house and its insides
	var blk := _std("siding", Color(0.035, 0.035, 0.04), 0.9)
	blk.metallic_specular = 0.15
	blk.disable_fog = true          # the haze would turn it brown: it stays pitch black
	add.call("siding_black", blk, 2.4)
	var sb := _std("shingles", Color(0.16, 0.16, 0.17), 0.95)
	sb.disable_fog = true
	add.call("shingle_black", sb, 2.2)
	var tb := _std("", Color(0.05, 0.05, 0.055), 0.6)
	tb.disable_fog = true
	add.call("trim_black", tb, 1.0)
	add.call("plaster", _std("concrete", Color(0.82, 0.77, 0.7), 0.95), 3.0)
	add.call("plaster_dark", _std("concrete", Color(0.42, 0.4, 0.44), 0.95), 3.0)
	add.call("floor_wood", _std("wood", Color(0.95, 0.85, 0.75), 0.7), 1.2)
	add.call("tile", _std("tile", Color(1, 1, 1), 0.25), 1.2)
	add.call("carpet", _std("fur", Color(0.45, 0.12, 0.1), 1.0), 0.6)
	add.call("fabric_grey", _std("fur", Color(0.38, 0.4, 0.46), 1.0), 0.5)
	add.call("fabric_green", _std("fur", Color(0.2, 0.32, 0.24), 1.0), 0.5)
	add.call("bedding", _std("fur", Color(0.75, 0.75, 0.82), 1.0), 0.6)
	add.call("porcelain", _std("", Color(0.95, 0.95, 0.97), 0.12), 1.0)
	add.call("counter", _std("concrete", Color(0.25, 0.25, 0.27), 0.3), 1.0)
	add.call("cabinet", _std("wood", Color(0.75, 0.72, 0.68), 0.6), 1.0)
	add.call("appliance", _std("", Color(0.88, 0.88, 0.86), 0.3, 0.3), 1.0)
	add.call("furn_wood", _std("wood", Color(0.5, 0.36, 0.26), 0.6), 1.0)
	add.call("book", _std("", Color(0.45, 0.14, 0.1), 0.8), 1.0)
	add.call("book2", _std("", Color(0.12, 0.2, 0.42), 0.8), 1.0)
	add.call("book3", _std("", Color(0.16, 0.34, 0.2), 0.8), 1.0)
	add.call("book4", _std("", Color(0.75, 0.66, 0.42), 0.8), 1.0)
	add.call("art1", _std("", Color(0.85, 0.45, 0.2), 0.7), 1.0)
	add.call("art2", _std("", Color(0.25, 0.45, 0.6), 0.7), 1.0)
	add.call("chrome", _std("", Color(0.8, 0.8, 0.82), 0.15, 1.0), 1.0)
	add.call("black_plastic", _std("", Color(0.04, 0.04, 0.045), 0.35), 1.0)
	add.call("pot", _std("", Color(0.6, 0.32, 0.2), 0.8), 1.0)
	add.call("duvet", _std("fur", Color(0.55, 0.62, 0.78), 1.0), 0.6)
	var shade := _std("", Color(0.95, 0.85, 0.6), 0.8)
	shade.emission_enabled = true
	shade.emission = Color(1.0, 0.75, 0.4)
	shade.emission_energy_multiplier = 0.8
	add.call("lampshade", shade, 1.0)
	var win_in := _std("", Color(0.4, 0.33, 0.22), 0.1)
	win_in.emission_enabled = true
	win_in.emission = Color(1.0, 0.72, 0.42)
	win_in.emission_energy_multiplier = 0.9
	add.call("window_in", win_in, 1.0)
	var tv := ShaderMaterial.new()
	var tvs := Shader.new()
	tvs.code = """shader_type spatial;
render_mode unshaded;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 g = floor(UV * vec2(160.0, 90.0));
	float n = h(g + floor(TIME * 24.0));
	float roll = 0.75 + 0.25 * sin(UV.y * 40.0 - TIME * 6.0);
	ALBEDO = vec3(0.55, 0.65, 0.8) * mix(0.25, 1.0, n) * roll;
}
"""
	tv.shader = tvs
	add.call("tv_screen", tv, 1.0)
	var portal := ShaderMaterial.new()
	var ps := Shader.new()
	ps.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) discard;
	float a = atan(p.y, p.x);
	float sw = sin(a * 3.0 + r * 14.0 - TIME * 5.0);
	float sw2 = sin(a * 5.0 - r * 9.0 + TIME * 3.0);
	vec3 deep = vec3(0.02, 0.08, 0.45);
	vec3 bright = vec3(0.35, 0.8, 1.0);
	vec3 c = mix(deep, bright, smoothstep(-0.2, 1.0, sw * 0.6 + sw2 * 0.4));
	c *= 1.8 - r * 1.2;
	c += vec3(0.6, 0.9, 1.0) * smoothstep(0.25, 0.0, r);
	ALBEDO = c;
}
"""
	portal.shader = ps
	add.call("portal", portal, 1.0)
	# --- the dark forest
	add.call("forest_floor", _std("dirt", Color(0.32, 0.3, 0.27), 1.0), 4.0)
	add.call("dead_bark", _std("bark", Color(0.6, 0.58, 0.55), 1.0), 1.6)
	var needles := _std("leaves", Color(0.22, 0.3, 0.25), 1.0)
	needles.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	needles.alpha_scissor_threshold = 0.45
	needles.cull_mode = BaseMaterial3D.CULL_DISABLED
	add.call("needles", needles, 1.0)
	# leaf-puff cards for tree crowns and grass blades for the lawns
	for k in [["leafcard", Color(1.0, 1.0, 0.9)], ["leafcard_b", Color(1.15, 1.1, 0.72)], ["leafcard_bush", Color(0.8, 0.92, 0.75)]]:
		var lc := _std("leafcard", k[1], 0.85)
		lc.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		lc.alpha_scissor_threshold = 0.5
		lc.cull_mode = BaseMaterial3D.CULL_DISABLED
		lc.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		add.call(k[0], lc, 1.0)
	var gb := _std("grassblades", Color(1.45, 1.5, 1.15), 0.9)
	gb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	gb.alpha_scissor_threshold = 0.5
	gb.cull_mode = BaseMaterial3D.CULL_DISABLED
	gb.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	add.call("grassblades", gb, 1.0)
	# --- Dreamcore ---
	add.call("mosaic", _std("mosaic", Color(1, 1, 1), 0.25, 0.1), 1.0)
	add.call("mosaic_ceil", _std("mosaic", Color(0.85, 0.92, 0.95), 0.3), 1.2)
	add.call("clouds", _std("clouds", Color(1, 1, 1), 0.9), 4.5)
	add.call("whitetile", _std("whitetile", Color(1, 1, 1), 0.3), 1.5)
	add.call("ceiltile", _std("ceiltile", Color(1, 1, 1), 0.85), 1.2)
	add.call("pillar", _std("", Color(0.95, 0.96, 0.97), 0.4), 1.0)
	add.call("pillar_band", _std("mosaic", Color(0.9, 1.0, 1.0), 0.3), 0.6)
	add.call("rainbow", _std("rainbow", Color(1, 1, 1), 0.4), 1.0)
	add.call("slide_red", _std("", Color(0.75, 0.12, 0.1), 0.35), 1.0)
	add.call("slide_purple", _std("", Color(0.45, 0.2, 0.62), 0.35), 1.0)
	add.call("planter", _std("", Color(0.9, 0.9, 0.92), 0.5), 1.0)
	add.call("monster_skin", _std("", Color(0.02, 0.02, 0.025), 1.0), 1.0)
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
	var dark_water := water.duplicate()
	add.call("pool_water", water, 1.0)
	add.call("dark_water", dark_water, 1.0)
