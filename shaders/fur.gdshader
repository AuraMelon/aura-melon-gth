shader_type spatial;
// Fur for the player's arms: a strand texture mapped triplanar in the arm's bind pose
// (UV = rest x,y and UV2.x = rest z, written by tools/make_arms.py), so it sticks to the skin
// while the arms move. Vertex colour gives the teal and the dark wrist band.
render_mode cull_back, diffuse_lambert_wrap;
uniform sampler2D fur : source_color, filter_linear_mipmap, repeat_enable;
uniform float scale = 4.5;
varying vec3 rp;
void vertex() {
	rp = vec3(UV.x, UV.y, UV2.x);
}
void fragment() {
	vec3 n = normalize(cross(dFdx(rp), dFdy(rp)));
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float a = texture(fur, rp.zy * scale).r * w.x + texture(fur, rp.xz * scale).r * w.y + texture(fur, rp.xy * scale).r * w.z;
	ALBEDO = COLOR.rgb * mix(0.55, 1.2, a);
	ROUGHNESS = 0.9 - a * 0.2;
	SPECULAR = 0.25;
}
