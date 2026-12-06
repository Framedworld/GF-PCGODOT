shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// Unshaded: the per-instance colour is written straight to the screen, and
// the glow pass picks up whatever is brighter than its threshold.
void fragment() {
	ALBEDO = COLOR.rgb;
}
