shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float wave_h(vec2 p, float t) {
	float h = 0.0;
	h += sin(p.x * 0.55 + p.y * 0.35 + t * 1.10) * 0.35;
	h += sin(p.x * 1.15 - p.y * 0.85 - t * 1.45) * 0.22;
	h += sin(p.x * 2.40 + p.y * 1.95 + t * 2.10) * 0.12;
	h += cos(p.x * 4.20 - p.y * 3.10 + t * 2.75) * 0.06;
	return h;
}

void fragment() {
	vec2 p = v_world_pos.xz;
	float t = TIME * 0.65;
	float eps = 0.14;
	float hc = wave_h(p, t);
	float hx = wave_h(p + vec2(eps, 0.0), t);
	float hz = wave_h(p + vec2(0.0, eps), t);

	// Subtle crisp water ripple normal perturbation in world space -> view space
	vec3 world_n = normalize(vec3((hc - hx) * 0.48, 1.0, (hc - hz) * 0.48));
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 deep_water = vec3(0.012, 0.038, 0.072);
	vec3 dusk_sheen = vec3(0.28, 0.17, 0.24);

	ALBEDO = mix(deep_water, dusk_sheen, fresnel * 0.45);
	METALLIC = 0.22;
	ROUGHNESS = clamp(0.045 + abs(hc) * 0.04, 0.025, 0.10);
	SPECULAR = 0.95;
	// Very gentle twilight water bounce so it never turns pure void black
	EMISSION = mix(vec3(0.008, 0.024, 0.048), vec3(0.10, 0.055, 0.065), fresnel) * 0.65;
}
