@tool
extends RefCounted
## The "Loading graph..." overlay over the canvas: a message, a progress bar
## that eases towards the reported value and a sweeping highlight, shown while
## a large graph is (re)built over several frames.

var graph_loading_overlay: PanelContainer
var graph_loading_label: Label
var graph_loading_bar: ProgressBar
var graph_loading_sweep_container: Control
var graph_loading_sweep: ColorRect
var graph_loading_message := ""
var graph_loading_target_value := 0.0
var graph_loading_display_value := 0.0
var graph_loading_sweep_offset := 0.0
var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


func _setup_graph_loading_overlay() -> void:
	if graph_loading_overlay != null and is_instance_valid(graph_loading_overlay):
		return
	var existing := _e.get_node_or_null("GraphLoadingOverlay") as PanelContainer
	if existing:
		graph_loading_overlay = existing
		return
	graph_loading_overlay = PanelContainer.new()
	graph_loading_overlay.name = "GraphLoadingOverlay"
	graph_loading_overlay.visible = false
	graph_loading_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	graph_loading_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	graph_loading_overlay.z_index = 100

	var overlay_style := StyleBoxFlat.new()
	overlay_style.bg_color = Color(0.04, 0.05, 0.08, 0.72)
	graph_loading_overlay.add_theme_stylebox_override("panel", overlay_style)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	graph_loading_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(360, 88)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = LoomStyle.CHROME
	card_style.border_color = LoomStyle.ACCENT
	card_style.border_width_left = 1
	card_style.border_width_top = 1
	card_style.border_width_right = 1
	card_style.border_width_bottom = 1
	card_style.set_corner_radius_all(4)
	card_style.content_margin_left = 18
	card_style.content_margin_right = 18
	card_style.content_margin_top = 14
	card_style.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	graph_loading_label = Label.new()
	graph_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	graph_loading_label.add_theme_font_size_override("font_size", 12)
	graph_loading_label.add_theme_color_override("font_color", LoomStyle.TEXT)
	box.add_child(graph_loading_label)

	graph_loading_bar = ProgressBar.new()
	graph_loading_bar.min_value = 0.0
	graph_loading_bar.max_value = 100.0
	graph_loading_bar.value = 0.0
	graph_loading_bar.show_percentage = false
	graph_loading_bar.custom_minimum_size = Vector2(320, 12)
	var bar_background := StyleBoxFlat.new()
	bar_background.bg_color = LoomStyle.INSET
	bar_background.set_corner_radius_all(3)
	graph_loading_bar.add_theme_stylebox_override("background", bar_background)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = LoomStyle.ACCENT
	bar_fill.set_corner_radius_all(3)
	graph_loading_bar.add_theme_stylebox_override("fill", bar_fill)

	graph_loading_sweep_container = Control.new()
	graph_loading_sweep_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	graph_loading_sweep_container.clip_contents = true
	graph_loading_sweep_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	graph_loading_bar.add_child(graph_loading_sweep_container)

	graph_loading_sweep = ColorRect.new()
	graph_loading_sweep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	graph_loading_sweep.color = Color(1.0, 1.0, 1.0, 0.34)
	graph_loading_sweep_container.add_child(graph_loading_sweep)
	box.add_child(graph_loading_bar)

	_e.add_child(graph_loading_overlay)


func _set_graph_loading_progress(message: String, value: float) -> void:
	if graph_loading_overlay == null:
		return
	graph_loading_message = message
	graph_loading_target_value = clampf(value, 0.0, 100.0)
	if not graph_loading_overlay.visible:
		graph_loading_display_value = 0.0
		graph_loading_sweep_offset = 0.0
		graph_loading_bar.value = 0.0
	graph_loading_overlay.visible = true
	graph_loading_overlay.move_to_front()
	_update_graph_loading_animation(0.0)


func _should_use_fast_graph_load(resource: LoomGraphResource) -> bool:
	return _count_graph_nodes(resource) <= _e.FAST_GRAPH_LOAD_NODE_THRESHOLD


func _count_graph_nodes(resource: LoomGraphResource) -> int:
	if resource == null or resource.data == null or resource.data.is_empty():
		return 0
	var nodes = resource.data.get("nodes", null)
	if nodes == null:
		return 0
	return nodes.size()


func _hide_graph_loading() -> void:
	if graph_loading_overlay:
		graph_loading_overlay.visible = false
	graph_loading_message = ""
	graph_loading_target_value = 0.0
	graph_loading_display_value = 0.0
	graph_loading_sweep_offset = 0.0


func _update_graph_loading_animation(delta: float) -> void:
	if graph_loading_overlay == null or not graph_loading_overlay.visible:
		return

	var target := graph_loading_target_value
	if target < 100.0 and graph_loading_display_value >= target - 0.1:
		target = minf(target + 12.0, 96.0)

	var speed := 18.0
	if graph_loading_display_value < graph_loading_target_value:
		speed = maxf(18.0, absf(graph_loading_target_value - graph_loading_display_value) * 6.0)
	graph_loading_display_value = move_toward(graph_loading_display_value, target, speed * delta)
	graph_loading_bar.value = graph_loading_display_value
	graph_loading_label.text = "%s  %d%%" % [LoomI18n.t(graph_loading_message), int(round(graph_loading_display_value))]
	_update_graph_loading_sweep(delta)


func _update_graph_loading_sweep(delta: float) -> void:
	if graph_loading_sweep_container == null or graph_loading_sweep == null:
		return

	var bar_size := graph_loading_bar.size
	var fill_width := bar_size.x * graph_loading_display_value / 100.0
	graph_loading_sweep_container.position = Vector2.ZERO
	graph_loading_sweep_container.size = Vector2(fill_width, bar_size.y)
	if fill_width <= 2.0:
		graph_loading_sweep.visible = false
		return

	graph_loading_sweep.visible = true
	var sweep_width := clampf(bar_size.x * 0.22, 42.0, 92.0)
	graph_loading_sweep.size = Vector2(sweep_width, bar_size.y)
	graph_loading_sweep_offset = fposmod(graph_loading_sweep_offset + maxf(bar_size.x * 0.85, 180.0) * delta, fill_width + sweep_width)
	graph_loading_sweep.position = Vector2(graph_loading_sweep_offset - sweep_width, 0.0)
