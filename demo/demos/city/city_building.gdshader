shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 v_local_pos;
varying vec3 v_local_norm;
varying vec3 v_world_pos;
varying vec3 v_bldg_size;
varying vec3 v_bldg_origin;
varying vec4 v_color;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_local_pos = VERTEX;
	v_local_norm = normalize(NORMAL);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_bldg_origin = MODEL_MATRIX[3].xyz;
	v_bldg_size = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	v_color = COLOR;
}

void fragment() {
	vec2 bid = floor(v_bldg_origin.xz * 2.0 + 0.5) + vec2(floor(v_bldg_origin.y * 0.25) * 13.7, 0.0);
	float b_seed1 = hash21(bid + vec2(3.1, 7.3));
	float b_seed2 = hash21(bid + vec2(19.7, 41.2));
	float b_style = hash21(bid + vec2(53.4, 11.9));

	// Crisp dark architectural roof with lighter stone parapet rim
	if (v_local_norm.y > 0.65) {
		float edge = max(abs(v_local_pos.x), abs(v_local_pos.z));
		float parapet = smoothstep(0.41, 0.45, edge);
		float grain = hash21(floor(v_world_pos.xz * 3.0));
		vec3 roof_col = mix(vec3(0.045, 0.052, 0.068), vec3(0.15, 0.16, 0.20) * (0.65 + 0.5 * v_color.rgb), parapet);
		roof_col *= (0.90 + 0.16 * grain);
		ALBEDO = roof_col;
		ROUGHNESS = mix(0.88, 0.70, parapet);
		METALLIC = 0.10;
		EMISSION = vec3(0.0);
	} else {
		float total_h = max(v_bldg_size.y, 1.0);
		float y_m = clamp(v_local_pos.y, 0.0, 1.0) * total_h;

		vec3 an = abs(v_local_norm);
		float face_w = v_bldg_size.x;
		float u_m = (v_local_pos.x + 0.5) * v_bldg_size.x;
		float face_id = 1.0;
		if (an.x > 0.35 && an.z > 0.35) {
			face_w = 0.5 * (v_bldg_size.x + v_bldg_size.z);
			u_m = (v_local_pos.x * sign(v_local_norm.z) - v_local_pos.z * sign(v_local_norm.x) + 0.5) * face_w;
			face_id = 5.0;
		} else if (an.x > an.z) {
			face_w = v_bldg_size.z;
			u_m = (v_local_pos.z + 0.5) * v_bldg_size.z;
			face_id = v_local_norm.x > 0.0 ? 2.0 : 3.0;
		} else {
			face_id = v_local_norm.z > 0.0 ? 1.0 : 4.0;
		}

		// Architectural skyscraper micro-scale: 6-10 window bays across, 30-75 floors on supertalls!
		float floor_h = mix(1.25, 1.70, b_seed1);
		float col_w = mix(0.82, 1.22, b_seed2);
		vec2 pad = vec2(0.19, 0.22);
		float glass_metal = 0.58;

		if (b_style < 0.38) {
			// Sleek modern glass curtain wall
			pad = vec2(0.12, 0.18);
			glass_metal = 0.76;
		} else if (b_style < 0.72) {
			// Horizontal corporate ribbon windows
			pad = vec2(0.08, 0.30);
			glass_metal = 0.65;
		} else {
			// Classic punched stone/masonry facade
			pad = vec2(0.24, 0.25);
			glass_metal = 0.45;
		}

		float fl_idx = floor(y_m / floor_h);
		float col_idx = floor(u_m / col_w);
		vec2 cell_uv = fract(vec2(u_m / col_w, y_m / floor_h));

		float in_x = step(pad.x, cell_uv.x) * step(cell_uv.x, 1.0 - pad.x);
		float in_y = step(pad.y, cell_uv.y) * step(cell_uv.y, 1.0 - pad.y);
		float corner_clear = step(0.18, u_m) * step(u_m, face_w - 0.18);
		float top_clear = step(y_m, total_h - 0.45);
		float bot_clear = step(0.18, y_m);

		// Dark mechanical service floors near upper tiers of tall towers
		float mech_band = 1.0;
		if (total_h > 30.0 && ((v_local_pos.y > 0.86 && v_local_pos.y < 0.90) || (total_h > 55.0 && v_local_pos.y > 0.52 && v_local_pos.y < 0.55))) {
			mech_band = 0.0;
		}

		float is_window = in_x * in_y * corner_clear * top_clear * bot_clear * mech_band;

		// Warm glowing street-level storefront / lobby band
		// Houses (anything under three storeys or so) have no shopfront.
		float is_house = 1.0 - smoothstep(6.0, 9.0, total_h);
		bool is_lobby = (is_house < 0.5 && v_world_pos.y < 1.65 && v_bldg_origin.y < 0.65 && y_m > 0.18 && y_m < 1.48);
		if (is_lobby) {
			float lobby_in_x = step(0.10, cell_uv.x) * step(cell_uv.x, 0.90);
			is_window = lobby_in_x * corner_clear;
		}

		// Per-floor office bands + realistic varied room occupancy
		float floor_band = hash21(vec2(fl_idx + b_seed1 * 31.0, bid.x * 1.7 + bid.y * 2.9));
		float room_rnd = hash21(vec2(col_idx + face_id * 17.0 + b_seed2 * 53.0, fl_idx * 3.7 + bid.x * 0.7 - bid.y * 1.3));
		float room_tint = hash21(vec2(col_idx * 2.3 + bid.y, fl_idx * 5.1 + bid.x + face_id * 7.0));

		float base_occ = mix(0.16, 0.36, b_seed2);
		if (floor_band > 0.78) {
			base_occ += 0.28; // busy lit office strip
		}
		if (is_lobby) {
			base_occ = 0.65;
		}
		float lit = step(1.0 - clamp(base_occ, 0.12, 0.82), room_rnd) * is_window;

		// Rich non-clipped interior color temperatures: warm amber, soft gold-cream, cool modern office cyan-white
		vec3 warm_amber = vec3(1.00, 0.50, 0.14);
		vec3 warm_cream = vec3(1.00, 0.78, 0.46);
		vec3 cool_office = vec3(0.42, 0.74, 1.00);

		float tall_cool_bias = smoothstep(20.0, 68.0, total_h) * 0.42 + (b_style < 0.38 ? 0.26 : 0.0);
		// Homes are lamp-lit: pull their windows toward amber.
		float temp_pick = clamp(room_tint * mix(1.0, 0.62, is_house) + tall_cool_bias - (is_lobby ? 0.48 : 0.0), 0.0, 1.0);
		vec3 win_col = mix(warm_amber, warm_cream, smoothstep(0.0, 0.52, temp_pick));
		win_col = mix(win_col, cool_office, smoothstep(0.58, 0.92, temp_pick));

		float ceil_grad = mix(0.55, 1.15, smoothstep(pad.y, 1.0 - pad.y, cell_uv.y));
		float blind_shade = mix(0.65, 1.08, hash21(vec2(col_idx * 7.1, fl_idx * 11.3 + b_seed1 * 19.0)));
		// Kept under the white point so amber, cream and blue rooms stay
		// distinguishable instead of all clipping to white.
		float win_strength = (is_lobby ? 1.30 : mix(0.62, 1.25, room_tint)) * ceil_grad * blind_shade;

		// Cladding color + street ambient occlusion + crisp architectural spandrel lines
		float street_ao = mix(0.52, 1.0, smoothstep(0.0, 10.0, v_world_pos.y));
		vec3 wall_base = v_color.rgb * mix(0.27, 0.44, b_seed1) * street_ao;
		float spandrel_line = smoothstep(0.88, 0.98, cell_uv.y);
		wall_base *= mix(1.0, 0.68, spandrel_line);

		// Unlit reflective twilight glass mirrors the orange/indigo sunset sky
		vec3 dark_glass = mix(vec3(0.035, 0.06, 0.12), vec3(0.08, 0.075, 0.14), b_seed2);
		vec3 albedo = mix(wall_base, dark_glass, is_window);
		albedo = mix(albedo, win_col * 0.35, lit);

		ALBEDO = albedo;
		ROUGHNESS = mix(0.72, mix(0.06, 0.14, b_seed1), is_window);
		METALLIC = mix(0.16, glass_metal, is_window);
		SPECULAR = mix(0.45, 0.94, is_window);
		// Dusk fill. The sky is the only light a shadowed wall gets at this hour, and
		// the ambient term alone leaves it black, so towers merge into one dark mass.
		// A little sky-coloured light, stronger higher up, keeps every wall a readable
		// indigo plane.
		float sky_reach = smoothstep(0.0, 70.0, v_world_pos.y);
		vec3 dusk_fill = mix(vec3(0.10, 0.12, 0.32), vec3(0.15, 0.24, 0.60), sky_reach);
		EMISSION = win_col * (lit * win_strength) + wall_base * dusk_fill * (1.0 - is_window);
	}
}
