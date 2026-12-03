@tool
class_name LoomStyle
extends RefCounted
## The look of the graph editor: a warm dark canvas with a quiet grid, nodes as dark cards under a solid
## category-coloured header, ring-shaped ports that fill in once something is wired to them, and comment
## frames drawn as a translucent pane under a caption band. Everything the editor draws takes its colours and
## shapes from here, so the look can be changed in one place.

# ---------------------------------------------------------------- palette

const CANVAS := Color("#373330")
const GRID_MINOR := Color("#3c3835")
const GRID_MAJOR := Color("#413d39")
const CHROME := Color("#2c2926")
const INSET := Color("#23211f")
const EDGE := Color("#504a44")
const ACCENT := Color("#81d8c3")
const ACCENT_DEEP := Color("#24554e")
const TEXT := Color("#ebe7e2")
const MUTED := Color("#bbb3ab")
const CARD := Color("#1e1c1af7")
const PORT_HOLE := Color(0.06, 0.065, 0.08, 0.9)
const SELECTED := Color(1.0, 0.72, 0.1)
const ERROR := Color(0.95, 0.25, 0.2)
## Header of a node when node colouring is switched off.
const NEUTRAL_HEADER := Color("#45403b")

const CORNER := 7
## How far inside the node edge a port sits.
const PORT_INSET := 16
const WIRE_WIDTH := 2.4
const WIRE_CURVATURE := 0.6

## Header colour of each node category. Keys are normalised the way LoomNodeBase.normalize_category does
## (lower case, no separators, no trailing "s").
const CATEGORY_COLORS := {
	"sampler": Color(0.27, 0.5, 0.2), "generator": Color(0.27, 0.5, 0.2),
	"spatial": Color(0.0, 0.42, 0.47),
	"filter": Color(0.6, 0.14, 0.12),
	"density": Color(0.45, 0.22, 0.62), "math": Color(0.45, 0.22, 0.62),
	"metadata": Color(0.16, 0.45, 0.36), "attribute": Color(0.16, 0.45, 0.36),
	"spawner": Color(0.12, 0.33, 0.62), "transform": Color(0.12, 0.33, 0.62),
	"controlflow": Color(0.38, 0.38, 0.4), "utility": Color(0.38, 0.38, 0.4), "debug": Color(0.38, 0.38, 0.4),
	"input": Color(0.6, 0.36, 0.08), "output": Color(0.6, 0.36, 0.08),
}


## The header colour for a category, or, for a category without one, a stable colour from `fallback_hue`.
static func category_color(category: String, fallback_hue: float) -> Color:
	var key := LoomNodeBase.normalize_category(category)
	if CATEGORY_COLORS.has(key):
		return CATEGORY_COLORS[key]
	return Color.from_hsv(fallback_hue, 0.68, 0.5)


## Any colour made usable as a header: saturated enough to read as a colour, dark enough for white text.
static func header_color_from(color: Color) -> Color:
	return Color.from_hsv(color.h, clampf(color.s, 0.35, 0.85), clampf(color.v, 0.32, 0.62))


## The lighter version of a header colour, used for the line under the header.
static func accent_of(color: Color) -> Color:
	return Color.from_hsv(color.h, color.s * 0.68, lerpf(color.v, 1.0, 0.72))


## Dark text on light headers, white text on dark ones.
static func ink_on(color: Color) -> Color:
	return Color("#101820") if color.srgb_to_linear().get_luminance() > 0.22 else Color.WHITE


# ---------------------------------------------------------------- canvas

static func style_canvas(graph: GraphEdit) -> void:
	graph.show_grid = true
	graph.grid_pattern = GraphEdit.GRID_PATTERN_LINES
	graph.connection_lines_thickness = WIRE_WIDTH
	graph.connection_lines_curvature = WIRE_CURVATURE
	graph.connection_lines_antialiased = true
	graph.add_theme_color_override("grid_minor", GRID_MINOR)
	graph.add_theme_color_override("grid_major", GRID_MAJOR)
	var background := StyleBoxFlat.new()
	background.bg_color = CANVAS
	graph.add_theme_stylebox_override("panel", background)
	graph.add_theme_stylebox_override("panel_focus", StyleBoxEmpty.new())
	graph.add_theme_color_override("connection_rim_color", Color(0, 0, 0, 0))
	graph.add_theme_color_override("connection_hover_tint_color", Color(1, 1, 1, 0.35))
	graph.add_theme_color_override("selection_fill", Color(ACCENT, 0.10))
	graph.add_theme_color_override("selection_stroke", ACCENT)
	graph.add_theme_color_override("activity", Color(1.0, 0.75, 0.2))


# ---------------------------------------------------------------- nodes

## Applies the card-and-header look to a graph node. `header` is the header colour; `has_error` outlines the
## node in red.
static func style_node(node: GraphNode, header: Color, has_error: bool) -> void:
	var edge := ERROR if has_error else EDGE
	var body := _box(CARD, CORNER, edge, 1)
	body.corner_radius_top_left = 0
	body.corner_radius_top_right = 0
	body.border_width_top = 0
	body.content_margin_left = PORT_INSET + 14
	body.content_margin_right = PORT_INSET + 14
	body.content_margin_top = 6
	body.content_margin_bottom = 7
	body.shadow_color = Color(0.01, 0.025, 0.04, 0.52)
	body.shadow_size = 9
	body.shadow_offset = Vector2(0, 4)

	var head := _box(header, CORNER, edge, 1)
	head.corner_radius_bottom_left = 0
	head.corner_radius_bottom_right = 0
	head.border_width_bottom = 0
	head.content_margin_left = 10
	head.content_margin_right = 12
	head.content_margin_top = 7
	head.content_margin_bottom = 8
	head.shadow_color = Color(0.01, 0.025, 0.04, 0.28)
	head.shadow_size = 6
	head.shadow_offset = Vector2(0, 2)

	var body_selected := body.duplicate() as StyleBoxFlat
	body_selected.border_color = SELECTED
	body_selected.set_border_width_all(2)
	body_selected.border_width_top = 0
	var head_selected := head.duplicate() as StyleBoxFlat
	head_selected.border_color = SELECTED
	head_selected.set_border_width_all(2)
	head_selected.border_width_bottom = 0

	node.add_theme_stylebox_override("panel", body)
	node.add_theme_stylebox_override("panel_selected", body_selected)
	node.add_theme_stylebox_override("panel_focus", StyleBoxEmpty.new())
	node.add_theme_stylebox_override("titlebar", head)
	node.add_theme_stylebox_override("titlebar_selected", head_selected)
	node.add_theme_stylebox_override("slot", StyleBoxEmpty.new())
	node.add_theme_stylebox_override("slot_selected", StyleBoxEmpty.new())
	var ink := ink_on(header)
	node.add_theme_color_override("title_color", ink)
	node.add_theme_color_override("title_selected_color", ink)
	node.add_theme_constant_override("port_h_offset", PORT_INSET)


## Shading drawn over a styled node: the header catches light along its top edge, carries a lighter line along
## its bottom edge and casts a short shadow onto the body. Call from the node's draw callback.
static func draw_node_shading(node: GraphNode, header: Color) -> void:
	var bar := node.get_titlebar_hbox()
	if bar == null or node.size.x <= CORNER * 2:
		return
	var inset := 2.0 if node.selected else 1.0
	var right := node.size.x - inset
	var bottom := bar.position.y + bar.size.y + 8.0
	if bottom > CORNER:
		node.draw_polygon(PackedVector2Array([Vector2(inset, CORNER), Vector2(right, CORNER), Vector2(right, bottom), Vector2(inset, bottom)]),
			PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT, Color(0, 0, 0, 0.19), Color(0, 0, 0, 0.19)]))
		node.draw_polygon(PackedVector2Array([Vector2(inset, bottom), Vector2(right, bottom), Vector2(right, bottom + 4), Vector2(inset, bottom + 4)]),
			PackedColorArray([Color(0, 0, 0, 0.26), Color(0, 0, 0, 0.26), Color.TRANSPARENT, Color.TRANSPARENT]))
		node.draw_line(Vector2(inset, bottom - 1), Vector2(right, bottom - 1), Color(accent_of(header), 0.8))
	node.draw_line(Vector2(CORNER, inset + 1), Vector2(node.size.x - CORNER, inset + 1), Color(1, 1, 1, 0.24))


## A port: a ring while nothing is wired to it, a filled dot once something is.
static func draw_port(node: CanvasItem, at: Vector2, color: Color, wired: bool) -> void:
	if wired:
		node.draw_circle(at, 5.2, color, true, -1.0, true)
	else:
		node.draw_circle(at, 4.4, PORT_HOLE, true, -1.0, true)
		node.draw_circle(at, 4.4, color, false, 1.8, true)


## Port label colour.
static func style_port_label(label: Label) -> void:
	label.add_theme_color_override("font_color", MUTED)


# ---------------------------------------------------------------- comment frames

## A translucent pane under a caption band. The frame's own tint colours the band and lightly washes the pane,
## so frames keep the colour the user gave them.
static func style_frame(frame: GraphFrame) -> void:
	var tint := frame.tint_color if frame.tint_color.a > 0.0 else CHROME
	var band_color := CHROME.lerp(Color(tint, 1.0), 0.45)
	band_color.a = 0.95
	var pane_color := Color(tint.r, tint.g, tint.b, 0.10)
	for selected in [false, true]:
		var edge := SELECTED if selected else EDGE
		var width := 2 if selected else 1
		var pane := _box(pane_color, 4, edge, width)
		pane.border_width_top = 0
		pane.corner_radius_top_left = 0
		pane.corner_radius_top_right = 0
		var band := _box(band_color, 4, edge, width)
		band.border_width_bottom = 0
		band.corner_radius_bottom_left = 0
		band.corner_radius_bottom_right = 0
		band.content_margin_left = 10
		band.content_margin_right = 10
		band.content_margin_top = 5
		band.content_margin_bottom = 5
		frame.add_theme_stylebox_override("panel_selected" if selected else "panel", pane)
		frame.add_theme_stylebox_override("titlebar_selected" if selected else "titlebar", band)
	# The tint is drawn by the styles above; the frame must not draw it again on top.
	frame.tint_color_enabled = false
	for child in frame.get_titlebar_hbox().get_children():
		if child is Label:
			child.add_theme_font_size_override("font_size", 18)
			child.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
			child.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


# ---------------------------------------------------------------- panel chrome

## A quiet toolbar button: no fill until hovered.
static func style_toolbar_button(button: Button) -> void:
	var normal := _box(Color(1, 1, 1, 0.0), 4, Color(1, 1, 1, 0.0), 0)
	_pad(normal, 10, 4)
	var hover := _box(Color(1, 1, 1, 0.07), 4, EDGE, 1)
	_pad(hover, 10, 4)
	var pressed := _box(ACCENT_DEEP, 4, ACCENT, 1)
	_pad(pressed, 10, 4)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_color_override("font_color", MUTED)
	button.add_theme_color_override("font_hover_color", TEXT)
	button.add_theme_color_override("font_pressed_color", TEXT)
	button.add_theme_color_override("icon_normal_color", MUTED)
	button.add_theme_color_override("icon_hover_color", TEXT)
	button.add_theme_color_override("icon_pressed_color", ACCENT)


## The one button that stands out: the accent colour.
static func style_primary_button(button: Button) -> void:
	var normal := _box(ACCENT_DEEP, 4, ACCENT, 1)
	_pad(normal, 10, 4)
	var hover := _box(ACCENT_DEEP.lightened(0.12), 4, ACCENT, 1)
	_pad(hover, 10, 4)
	var pressed := _box(INSET, 4, ACCENT, 1)
	_pad(pressed, 10, 4)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		button.add_theme_color_override(state, ACCENT if state.ends_with("pressed_color") else TEXT)


## A strip along the top or bottom of the panel.
static func strip(scale: float) -> StyleBoxFlat:
	var panel := _box(CHROME, 0, EDGE, 0)
	_pad(panel, 8 * scale, 4 * scale)
	return panel


static func _box(fill: Color, radius: int, edge: Color, width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(radius)
	box.border_color = edge
	box.set_border_width_all(width)
	box.anti_aliasing_size = 1.0
	return box


static func _pad(box: StyleBoxFlat, horizontal: float, vertical: float) -> void:
	box.content_margin_left = horizontal
	box.content_margin_right = horizontal
	box.content_margin_top = vertical
	box.content_margin_bottom = vertical
