shader_type spatial;
// Foliage / grass: textured, tinted by vertex+instance colour, and swaying in the wind.

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float sway = 0.12;
uniform float speed = 1.3;
uniform float height_ref = 8.0;
uniform vec2 uv_scale = vec2(3.0, 3.0);
uniform float brightness = 1.6;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = origin.x * 0.31 + origin.z * 0.23;
	float k = clamp(VERTEX.y / height_ref, 0.0, 1.0);
	k = k * k;
	VERTEX.x += sin(TIME * speed + phase) * sway * k;
	VERTEX.z += cos(TIME * speed * 0.83 + phase * 1.3) * sway * k * 0.7;
}

void fragment() {
	vec3 t = texture(tex, UV * uv_scale).rgb;
	ALBEDO = COLOR.rgb * t * brightness;
	ROUGHNESS = 1.0;
}
