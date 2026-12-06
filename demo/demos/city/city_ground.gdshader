shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.12);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz;
	// City grid spans roughly [-182, 182] with 28m block step; street centerlines sit at multiples of 28 + 14
	float city_mask = 1.0 - smoothstep(178.0, 198.0, max(abs(p.x), abs(p.y)));

	// Street centerline distances (blocks centered at k*28, street centerlines at k*28 + 14)
	float sx = abs(fract((p.x + 14.0) / 28.0 + 0.5) - 0.5) * 28.0;
	float sz = abs(fract((p.y + 14.0) / 28.0 + 0.5) - 0.5) * 28.0;

	// Dashed center lane markings along avenues & cross streets (skip intersections)
	float dash_z = step(0.45, fract(p.y * 0.22));
	float dash_x = step(0.45, fract(p.x * 0.22));
	float ns_line = (1.0 - smoothstep(0.06, 0.14, sx)) * smoothstep(3.8, 4.6, sz) * dash_z;
	float ew_line = (1.0 - smoothstep(0.06, 0.14, sz)) * smoothstep(3.8, 4.6, sx) * dash_x;

	// Subtle crosswalk stripes right near intersections
	float cw_z = smoothstep(3.2, 3.5, sz) * (1.0 - smoothstep(4.7, 5.0, sz)) * (1.0 - smoothstep(2.6, 2.9, sx)) * step(0.48, fract(p.x * 1.1));
	float cw_x = smoothstep(3.2, 3.5, sx) * (1.0 - smoothstep(4.7, 5.0, sx)) * (1.0 - smoothstep(2.6, 2.9, sz)) * step(0.48, fract(p.y * 1.1));

	float marking = clamp(ns_line + ew_line + (cw_z + cw_x) * 0.65, 0.0, 1.0) * city_mask;

	// Wet dusk asphalt puddle variation so SSR catches shimmering lamp & window reflections
	float puddle = vnoise(p * 0.09) * 0.65 + vnoise(p * 0.31) * 0.35;
	float wet = smoothstep(0.32, 0.72, puddle);

	vec3 dry_asphalt = vec3(0.036, 0.038, 0.048);
	vec3 wet_asphalt = vec3(0.018, 0.020, 0.028);
	vec3 road_col = mix(dry_asphalt, wet_asphalt, wet);
	vec3 paint_col = vec3(0.42, 0.39, 0.32);

	// Outside the city: open land, matte, in a loose patchwork of fields. It must
	// not mirror the sky the way the wet streets do, or the plain reads as a sea
	// and the river disappears into it.
	vec2 field = floor(vec2(p.x + vnoise(p * 0.004) * 90.0, p.y + vnoise(p.yx * 0.004 + 7.0) * 90.0) / vec2(74.0, 52.0));
	float field_tone = hash21(field);
	float soil = vnoise(p * 0.02) * 0.6 + vnoise(p * 0.11) * 0.4;
	vec3 land_col = mix(vec3(0.050, 0.044, 0.050), vec3(0.085, 0.074, 0.060), field_tone);
	land_col = mix(land_col, vec3(0.045, 0.068, 0.048), step(0.62, field_tone) * 0.55);
	land_col *= 0.82 + 0.30 * soil;

	// The suburbs keep the street lattice: damp asphalt strips between yards,
	// fading into the fields where the houses thin out.
	float suburb_mask = (1.0 - smoothstep(470.0, 660.0, length(p - vec2(10.0, 22.0)))) * (1.0 - city_mask);
	float on_street = 1.0 - smoothstep(3.2, 3.9, min(sx, sz));
	float yard_tone = hash21(floor(p / 7.0));
	vec3 yard_col = mix(vec3(0.030, 0.046, 0.034), vec3(0.052, 0.050, 0.044), yard_tone) * (0.85 + 0.3 * soil);
	vec3 lane_col = mix(dry_asphalt, wet_asphalt, wet) * 1.25;
	float lane_mark = clamp(ns_line + ew_line, 0.0, 1.0) * 0.30;
	vec3 suburb_col = mix(yard_col, mix(lane_col, paint_col, lane_mark), on_street);
	float street_gloss = suburb_mask * on_street;

	vec3 city_col = mix(road_col, paint_col, marking * 0.55);
	vec3 open_col = mix(land_col, suburb_col, suburb_mask);
	ALBEDO = mix(open_col, city_col, city_mask);
	ROUGHNESS = mix(mix(0.96, mix(0.62, 0.44, wet), street_gloss), mix(0.42, 0.14, wet) + marking * 0.22, city_mask);
	METALLIC = 0.12 * wet * city_mask;
	SPECULAR = mix(mix(0.18, 0.42, street_gloss), mix(0.45, 0.85, wet), city_mask);
}
