shader_type sky;
// Dusk sky for the city demo: a gradient that is hottest around the sun and
// cools to violet away from it, streaked clouds lit from below, a few stars
// overhead and a far ridge of hills on the horizon. Static (no TIME), so the
// sky's reflection and ambient light are rendered once.

uniform vec3 zenith_color : source_color = vec3(0.016, 0.026, 0.105);
uniform vec3 upper_color : source_color = vec3(0.115, 0.070, 0.260);
uniform vec3 rose_color : source_color = vec3(0.520, 0.170, 0.270);
uniform vec3 horizon_color : source_color = vec3(1.000, 0.470, 0.200);
uniform vec3 sun_color : source_color = vec3(1.000, 0.780, 0.480);
uniform vec3 cloud_lit_color : source_color = vec3(1.000, 0.420, 0.300);
uniform vec3 cloud_shadow_color : source_color = vec3(0.150, 0.085, 0.210);
uniform vec3 hill_color : source_color = vec3(0.105, 0.060, 0.135);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.42;
uniform float star_amount : hint_range(0.0, 1.0) = 0.55;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}

// Height of the hill line above the horizon for a compass direction. Built from
// sines so it joins up with itself all the way round.
float ridge(float az, float seed) {
	float r = 0.5 + 0.5 * sin(az * 3.0 + seed);
	r += 0.45 * (0.5 + 0.5 * sin(az * 7.0 + seed * 2.3));
	r += 0.22 * (0.5 + 0.5 * sin(az * 17.0 + seed * 4.1));
	r += 0.10 * (0.5 + 0.5 * sin(az * 41.0 + seed * 7.7));
	return r / 1.77;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = dir.y;
	vec3 sun_dir = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(vec3(0.38, 0.12, 0.92));

	// How far round the compass this direction is from the sun: 1 facing it.
	vec2 flat_dir = normalize(dir.xz + vec2(1e-5));
	vec2 flat_sun = normalize(sun_dir.xz + vec2(1e-5));
	float toward_sun = 0.5 + 0.5 * dot(flat_dir, flat_sun);
	float sun_side = pow(toward_sun, 2.2);

	// Gradient. The warm band is tall and bright on the sun's side and a thin
	// dull ember on the far side.
	float up = clamp(h, 0.0, 1.0);
	float warm_reach = mix(0.030, 0.095, sun_side);
	vec3 low = mix(horizon_color * mix(0.42, 1.12, sun_side), rose_color * mix(0.55, 1.0, sun_side), smoothstep(0.0, warm_reach, up));
	vec3 col = mix(low, upper_color, smoothstep(warm_reach * 0.6, warm_reach * 2.6 + 0.05, up));
	col = mix(col, zenith_color, smoothstep(0.16, 0.72, up));

	// Sun: a soft wide bloom, a tighter halo and the disc itself.
	float sun_dot = clamp(dot(dir, sun_dir), -1.0, 1.0);
	float sun_ang = acos(sun_dot);
	col += sun_color * 0.34 * exp(-sun_ang * 5.5);
	col += sun_color * 0.75 * exp(-sun_ang * 22.0);
	float disc = 1.0 - smoothstep(0.016, 0.024, sun_ang);

	// Stars, only where the sky is dark.
	vec3 stars = vec3(0.0);
	if (h > 0.0) {
		vec2 sp = dir.xz / (h + 0.35) * 150.0;
		vec2 cell = floor(sp);
		float pick = hash21(cell);
		vec2 centre = cell + 0.25 + 0.5 * vec2(hash21(cell + 3.7), hash21(cell + 9.2));
		float spark = 1.0 - smoothstep(0.0, 0.11 + 0.10 * hash21(cell + 5.5), length(sp - centre));
		float lum = step(1.0 - 0.055 * star_amount, pick) * spark * (0.45 + 1.6 * hash21(cell + 1.3));
		stars = vec3(0.80, 0.86, 1.0) * lum * smoothstep(0.14, 0.50, h) * (1.0 - sun_side * 0.7);
	}

	// Clouds: one streaked layer, a flat sheet seen in perspective.
	float cloud = 0.0;
	vec3 cloud_col = vec3(0.0);
	if (h > 0.0) {
		vec2 cp = dir.xz / (h + 0.11);
		// Stretch along one axis so the layer reads as long evening streaks.
		vec2 q = vec2(cp.x * 0.42 + cp.y * 0.10, cp.y * 1.25 - cp.x * 0.05);
		float n = fbm(q * 0.85 + vec2(3.1, 11.7));
		float wisps = fbm(q * 2.6 + vec2(41.0, 7.0));
		float dens = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.30, n * 0.78 + wisps * 0.22 + 0.12);
		// Thin out straight overhead and dissolve into the haze at the horizon.
		dens *= smoothstep(0.015, 0.075, h) * (1.0 - smoothstep(0.42, 0.85, h));
		cloud = dens;
		// Lit from below by the set sun: thin edges and low clouds near the sun
		// burn pink-orange, thick and far ones stay violet-grey.
		float low_cloud = 1.0 - smoothstep(0.04, 0.34, h);
		float near_sun = exp(-sun_ang * 1.5);
		float lit = clamp((0.30 * sun_side + 0.95 * near_sun) * (0.30 + 0.70 * low_cloud) * (1.25 - 0.75 * dens), 0.0, 1.0);
		cloud_col = mix(cloud_shadow_color * (0.75 + 0.6 * up), cloud_lit_color * (0.85 + 0.55 * low_cloud), lit);
		cloud_col += sun_color * 0.55 * exp(-sun_ang * 7.0) * (1.0 - 0.5 * dens);
	}

	col += stars * (1.0 - cloud);
	col = mix(col, cloud_col, cloud * 0.88);
	// The disc sits behind thin cloud, in front of the gradient.
	col = mix(col, sun_color * vec3(2.3, 1.9, 1.5), disc * (1.0 - 0.6 * cloud));

	// Far hills: two low ridges cut out against the glow, the nearer one
	// darker. They dip a little below the horizon so the ground meets them.
	float az = atan(dir.x, dir.z);
	float far_shape = ridge(az, 1.7);
	float near_shape = ridge(az + 0.9, 4.2);
	float far_ridge = 0.004 + 0.024 * far_shape * far_shape;
	float near_ridge = 0.001 + 0.013 * near_shape * near_shape;
	vec3 haze = mix(horizon_color * mix(0.36, 0.90, sun_side), rose_color * 0.7, 0.40);
	vec3 far_hill = mix(hill_color, haze, 0.42);
	vec3 near_hill = mix(hill_color, haze, 0.20);
	col = mix(col, far_hill, 1.0 - smoothstep(far_ridge - 0.0008, far_ridge + 0.0008, h));
	col = mix(col, near_hill, 1.0 - smoothstep(near_ridge - 0.0006, near_ridge + 0.0006, h));

	// Below the horizon: dark ground, so the ambient light from below stays low.
	col = mix(col, vec3(0.030, 0.022, 0.040), smoothstep(-0.012, -0.040, h));

	COLOR = col;
}
