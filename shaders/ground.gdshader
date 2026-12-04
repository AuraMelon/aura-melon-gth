shader_type spatial;
// Large ground plane: two scales of the same texture multiplied together so the tiling is hidden.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float tile_small = 4.0;
uniform float tile_large = 23.0;
varying vec2 wuv;

void vertex() {
	wuv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 a = texture(albedo_tex, wuv / tile_small).rgb;
	vec3 b = texture(albedo_tex, wuv / tile_large + vec2(0.37, 0.71)).rgb;
	float lum = dot(b, vec3(0.333));
	ALBEDO = a * (0.55 + 1.1 * lum);
	NORMAL_MAP = texture(normal_tex, wuv / tile_small).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 1.0;
}
