@tool
extends PopupPanel
class_name LoomAddNodePopup
## The add-node menu (right click on the canvas, Shift+A, a wire dropped on the canvas): a search field over
## the list of nodes, grouped by category. Typing filters the list; Up / Down move through it and Return adds
## the highlighted node. Without a search text the categories are listed folded, with the actions on the
## selection and the graph's inputs and outputs above them.

signal node_selected(template_name: String)
signal action_selected(item_id: int)
signal input_selected(input_idx: int)
signal output_selected(output_idx: int)

const IDM_COLLAPSE_TO_SUBGRAPH = 200
const PANEL_SIZE := Vector2(360, 430)
const MAX_RESULTS := 200
## With no more nodes than this on offer (a wire is being dropped: only what fits it) the categories start open.
const OPEN_ALL_BELOW := 28

## Fallback only: a node's category comes from its meta_node "category". This table
## is consulted for nodes that do not declare one.
const _CATEGORY_MAP := {
	"Control Flow": ["input", "output", "subgraph", "loop", "branch", "select", "select_multi", "switch", "get_loop_index"],
	"Debug": ["debug", "print_string", "sanity_check"],
	"Density": ["curve_remap_density", "density_remap", "distance_to_density"],
	"Filter": ["filter", "filter_data_by_tag", "filter_data_by_attribute", "filter_data_by_type", "attribute_filter_range", "point_filter_range", "self_pruning", "substract", "difference", "intersection", "union"],
	"Math": ["math_op", "expression", "reduce", "boolean"],
	"Metadata": ["add_attribute", "attribute_rename", "remove_attribute", "add_tags", "delete_tags", "replace_tags", "make_vector", "compose_vector", "decompose_vector", "attribute_random", "match_and_set", "mutate_seed", "random_color", "point_to_attribute_set", "attribute_set_to_point", "load_data_table", "data_table_row_to_attribute_set", "load_pcg_data_asset"],
	"Point Ops": ["bounds_modifier", "transform", "build_rotation_from_up", "combine_points", "duplicate_point", "point_offsets", "snap_to_grid", "point_neighborhood"],
	"Sampler": ["copy", "copy_points", "sample_mesh", "point_from_mesh", "point_from_player_pawn", "points_from_scene", "points_from_tilemap", "points_from_gridmap", "select_points", "sample_spline", "surface_sampler", "volume_sampler", "texture_sampler", "points_from_imported_scene", "load_alembic_file", "navigation_region_sampler"],
	"Spatial": ["create_spline", "distance", "ray_cast", "physics_overlap_query", "physics_shape_sweep", "clip_points_by_polygon", "clip_paths", "polygon_operation", "split_splines", "create_surface_from_spline", "create_surface_from_polygon"],
	"Assets": ["assets", "spawn_meshes", "spawn_scenes", "spawn_nodes", "apply_on_actor", "points_from_imported_scene", "load_alembic_file", "load_pcg_data_asset"],
	"Generators": ["grid", "noise", "relax", "dungeon_generator", "make_bounds", "grid_fill_bounds", "grid_connect_points", "grid_boundary"],
	"Utility": ["sort", "merge", "merge_points", "partition", "scan_meshes", "scan_splines", "scan_nodes", "sequence_sample", "size", "get_points_count", "get_data_count", "get_entries_count", "transform_points"]
}

## How many entries are on offer (nodes, actions, graph inputs and outputs).
var item_count: int:
	get:
		return _entries.size()

## Categories the user opened, for the session.
static var _opened := {}
static var _chips := {}

## What can be picked: { kind ("node" / "action" / "input" / "output"), key, label, category, search, tip }.
var _entries: Array[Dictionary] = []
var _node_count := 0
var _for_wire := false
var _title: Label
var _search: LineEdit
var _tree: Tree
var _built := false


func _init() -> void:
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	var frame := StyleBoxFlat.new()
	frame.bg_color = LoomStyle.CHROME
	frame.border_color = LoomStyle.EDGE
	frame.set_border_width_all(maxi(1, LoomStyle.px(1)))
	frame.set_corner_radius_all(LoomStyle.px(8))
	frame.set_content_margin_all(LoomStyle.px(8))
	add_theme_stylebox_override("panel", frame)

	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(LoomStyle.px(PANEL_SIZE.x), LoomStyle.px(PANEL_SIZE.y))
	column.add_theme_constant_override("separation", LoomStyle.px(6))
	add_child(column)

	_title = Label.new()
	_title.clip_text = true
	_title.add_theme_font_size_override("font_size", LoomStyle.px(12))
	_title.add_theme_color_override("font_color", LoomStyle.ACCENT)
	_title.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	column.add_child(_title)

	_search = LineEdit.new()
	_search.clear_button_enabled = true
	_search.context_menu_enabled = false
	_search.right_icon = LoomIcons.get_icon("Search")
	LoomStyle.style_field(_search)
	_search.text_changed.connect(func(_text: String) -> void: _fill())
	_search.text_submitted.connect(func(_text: String) -> void: _activate())
	_search.gui_input.connect(_on_search_input)
	column.add_child(_search)

	_tree = Tree.new()
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.focus_mode = Control.FOCUS_NONE
	_tree.scroll_horizontal_enabled = false
	_tree.add_theme_font_size_override("font_size", LoomStyle.px(13))
	_tree.add_theme_color_override("font_color", Color(1, 1, 1, 0.86))
	_tree.add_theme_color_override("font_selected_color", Color.WHITE)
	_tree.add_theme_color_override("guide_color", Color(0, 0, 0, 0))
	_tree.add_theme_color_override("relationship_line_color", Color(0, 0, 0, 0))
	_tree.add_theme_constant_override("draw_relationship_lines", 0)
	_tree.add_theme_constant_override("draw_guides", 0)
	_tree.add_theme_constant_override("v_separation", LoomStyle.px(3))
	_tree.add_theme_constant_override("h_separation", LoomStyle.px(6))
	_tree.add_theme_constant_override("item_margin", LoomStyle.px(14))
	_tree.add_theme_icon_override("arrow", LoomIcons.get_icon("SectionOpen"))
	_tree.add_theme_icon_override("arrow_collapsed", LoomIcons.get_icon("SectionShut"))
	_tree.add_theme_icon_override("arrow_collapsed_mirrored", LoomIcons.get_icon("SectionShut"))
	var well := StyleBoxFlat.new()
	well.bg_color = LoomStyle.INSET
	well.border_color = LoomStyle.EDGE
	well.set_border_width_all(maxi(1, LoomStyle.px(1)))
	well.set_corner_radius_all(LoomStyle.px(5))
	well.set_content_margin_all(LoomStyle.px(4))
	_tree.add_theme_stylebox_override("panel", well)
	_tree.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for state in ["selected", "selected_focus"]:
		var picked := StyleBoxFlat.new()
		picked.bg_color = LoomStyle.ACCENT_DEEP
		picked.set_corner_radius_all(LoomStyle.px(4))
		_tree.add_theme_stylebox_override(state, picked)
	for state in ["hovered", "hovered_dimmed", "hovered_selected", "hovered_selected_focus"]:
		var hover := StyleBoxFlat.new()
		hover.bg_color = LoomStyle.ACCENT_DEEP if state.contains("selected") else Color(1, 1, 1, 0.07)
		hover.set_corner_radius_all(LoomStyle.px(4))
		_tree.add_theme_stylebox_override(state, hover)
	_tree.item_activated.connect(_activate)
	_tree.item_collapsed.connect(_on_collapsed)
	_tree.item_mouse_selected.connect(_on_item_clicked)
	column.add_child(_tree)


# ---------------------------------------------------------------- what is on offer

## Lists what can be added. With [param p_req_in] / [param p_req_out] (a wire is being dropped) only nodes with
## a port of that type are listed, and nothing else.
func setup(p_node_types: Dictionary, p_inputs: Array, p_outputs: Array, p_has_selected_nodes: bool, p_req_in: int = LoomData.DataType.Invalid, p_req_out: int = LoomData.DataType.Invalid):
	_build()
	_entries.clear()
	_for_wire = p_req_in != LoomData.DataType.Invalid or p_req_out != LoomData.DataType.Invalid

	if not _for_wire:
		if p_has_selected_nodes:
			_add_entry("action", IDM_COLLAPSE_TO_SUBGRAPH, LoomI18n.t("Collapse Selected to Subgraph"), "", "collapse subgraph selection", "")
		for idx in range(p_inputs.size()):
			var input_name := str(p_inputs[idx].name)
			_add_entry("input", idx, LoomI18n.t("Input: %s") % input_name, "", "input parameter " + input_name, "")
		for idx in range(p_outputs.size()):
			var output_name := str(p_outputs[idx].name)
			_add_entry("output", idx, LoomI18n.t("Output: %s") % output_name, "", "output " + output_name, "")

	var templates: Array = []
	for key in p_node_types.keys():
		var meta = p_node_types[key]
		if not meta.get("auto_register", true):
			continue
		if _for_wire:
			var has_compatible_port := false
			var ports = meta.get("ins", []) if p_req_in != LoomData.DataType.Invalid else meta.get("outs", [])
			var required_type := p_req_in if p_req_in != LoomData.DataType.Invalid else p_req_out
			for port in ports:
				if port.get("data_type", 0) == required_type:
					has_compatible_port = true
					break
			if not has_compatible_port:
				continue
		templates.append(key)
	templates.sort()
	_node_count = templates.size()
	for key in templates:
		var meta = p_node_types[key]
		var title := str(meta.get("title", key))
		var category := _get_category_for_template(String(key), meta)
		var tip := str(meta.get("tooltip", ""))
		_add_entry("node", key, title, category, "%s %s %s" % [title, key, category], tip)

	if _title != null:
		_title.text = LoomI18n.t("Add node for this wire") if _for_wire else LoomI18n.t("Add node")
	if _search != null:
		_search.text = ""
		_search.placeholder_text = LoomI18n.t("Search %d nodes") % _node_count
	_fill()


func _add_entry(kind: String, key, label: String, category: String, search: String, tip: String) -> void:
	_entries.append({"kind": kind, "key": key, "label": label, "category": category, "search": search.to_lower(), "tip": tip})


func _get_category_for_template(template_name: String, meta: Dictionary = {}) -> String:
	var meta_category := String(meta.get("category", "")).strip_edges()
	if not meta_category.is_empty():
		return meta_category
	for category in _CATEGORY_MAP.keys():
		if template_name in _CATEGORY_MAP[category]:
			return String(category)
	return "Utility"


# ---------------------------------------------------------------- showing it

## Opens the menu with its top left corner at [param screen_position] (kept on the screen), ready for typing.
func open_at(screen_position: Vector2) -> void:
	_build()
	var wanted := Vector2i(LoomStyle.px(PANEL_SIZE.x + 16), LoomStyle.px(PANEL_SIZE.y + 16))
	var at := Vector2i(screen_position)
	var screen_index := DisplayServer.window_get_current_screen()
	var holder := get_parent()
	if holder != null and holder.is_inside_tree() and holder.get_window() != null:
		screen_index = holder.get_window().current_screen
	var screen := DisplayServer.screen_get_usable_rect(screen_index)
	if screen.size.x > 0 and screen.size.y > 0:
		at.x = clampi(at.x, screen.position.x, maxi(screen.position.x, screen.end.x - wanted.x))
		at.y = clampi(at.y, screen.position.y, maxi(screen.position.y, screen.end.y - wanted.y))
	popup(Rect2i(at, wanted))
	_search.grab_focus()


func _fill() -> void:
	if _tree == null:
		return
	_tree.clear()
	var root := _tree.create_item()
	var query := _search.text.strip_edges().to_lower()
	if query.is_empty():
		_fill_categories(root)
		return
	var terms := query.split(" ", false)
	var scored := []
	for entry in _entries:
		var search: String = entry.search
		var hit := true
		for term in terms:
			if not search.contains(term):
				hit = false
				break
		if not hit:
			continue
		var label := str(entry.label).to_lower()
		var score := 3
		if label == query:
			score = 0
		elif label.begins_with(query):
			score = 1
		elif label.contains(query):
			score = 2
		scored.append([score * 1000 + mini(label.length(), 999), entry])
	scored.sort_custom(func(a, b) -> bool:
		return a[0] < b[0] if a[0] != b[0] else str(a[1].label) < str(b[1].label))
	# hits stay under their category; categories come in the order of their best hit
	var heads := {}
	for index in mini(scored.size(), MAX_RESULTS):
		var entry: Dictionary = scored[index][1]
		var category := str(entry.category)
		if category.is_empty():
			_leaf(root, entry)
			continue
		if not heads.has(category):
			heads[category] = _head(root, category, false)
		_leaf(heads[category], entry)
	_select(_first_leaf())


func _fill_categories(root: TreeItem) -> void:
	var by_category := {}
	var names: Array = []
	for entry in _entries:
		var category := str(entry.category)
		if category.is_empty():
			_leaf(root, entry)
			continue
		if not by_category.has(category):
			by_category[category] = []
			names.append(category)
		by_category[category].append(entry)
	names.sort()
	var open_all := _node_count <= OPEN_ALL_BELOW
	for category in names:
		var head := _head(root, category, true)
		for entry in by_category[category]:
			_leaf(head, entry)
		head.set_suffix(0, "  %d" % by_category[category].size())
		head.collapsed = not (open_all or bool(_opened.get(category, false)))


func _head(parent: TreeItem, category: String, foldable: bool) -> TreeItem:
	var head := _tree.create_item(parent)
	head.set_text(0, category.capitalize())
	head.set_metadata(0, null)
	head.set_meta("category", category)
	head.set_icon(0, _chip(category))
	head.set_custom_color(0, Color(1, 1, 1, 0.62))
	head.set_custom_font_size(0, LoomStyle.px(12))
	head.set_selectable(0, foldable)
	return head


func _leaf(parent: TreeItem, entry: Dictionary) -> void:
	var item := _tree.create_item(parent)
	item.set_text(0, str(entry.label))
	item.set_metadata(0, entry)
	var tip := str(entry.tip)
	item.set_tooltip_text(0, tip if not tip.is_empty() else str(entry.label))
	if entry.kind != "node":
		item.set_custom_color(0, LoomStyle.ACCENT)


## A small square in the header colour of a category's nodes.
static func _chip(category: String) -> Texture2D:
	var color := LoomStyle.category_color(category, float(absi(category.hash()) % 360) / 360.0)
	var side := maxi(8, LoomStyle.px(10))
	var key := "%s@%d" % [color.to_html(), side]
	if not _chips.has(key):
		var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
		image.fill(Color(0, 0, 0, 0))
		for y in side:
			for x in side:
				var corner := (x == 0 or x == side - 1) and (y == 0 or y == side - 1)
				if not corner:
					image.set_pixel(x, y, color.lightened(0.15))
		_chips[key] = ImageTexture.create_from_image(image)
	return _chips[key]


func _on_collapsed(item: TreeItem) -> void:
	if item != null and item.has_meta("category") and _search != null and _search.text.strip_edges().is_empty():
		_opened[str(item.get_meta("category"))] = not item.collapsed


# ---------------------------------------------------------------- picking

## A click on a node adds it; a click on a category folds or unfolds it.
func _on_item_clicked(_at: Vector2, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	var item := _tree.get_selected()
	if item == null:
		return
	if item.get_metadata(0) != null:
		_activate()
	else:
		item.collapsed = not item.collapsed


func _first_leaf() -> TreeItem:
	var item := _tree.get_root().get_next_in_tree() if _tree.get_root() != null else null
	while item != null and item.get_metadata(0) == null:
		item = item.get_next_in_tree()
	return item


func _select(item: TreeItem) -> void:
	if item == null:
		return
	item.select(0)
	_tree.scroll_to_item(item)


## Up / Down in the search field move through what is listed (folded categories' nodes are passed over).
func _on_search_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode != KEY_DOWN and key.keycode != KEY_UP:
		return
	var forward := key.keycode == KEY_DOWN
	var item := _tree.get_selected()
	var next: TreeItem = null
	if item == null:
		next = _edge_item(forward)
	else:
		next = item.get_next_visible() if forward else item.get_prev_visible()
	while next != null and not next.is_selectable(0):
		next = next.get_next_visible() if forward else next.get_prev_visible()
	if next != null:
		_select(next)
	_search.accept_event()


## The first listed item, or the last one when moving up from nothing.
func _edge_item(forward: bool) -> TreeItem:
	var root := _tree.get_root()
	if root == null:
		return null
	var item := root.get_first_child()
	if forward or item == null:
		return item
	var last := item
	while last.get_next_visible() != null:
		last = last.get_next_visible()
	return last


func _activate() -> void:
	var item := _tree.get_selected()
	if item == null and not _search.text.strip_edges().is_empty():
		item = _first_leaf()
	if item == null:
		return
	var entry = item.get_metadata(0)
	if entry == null:
		item.collapsed = not item.collapsed
		return
	match str(entry.kind):
		"node":
			node_selected.emit(entry.key)
		"action":
			action_selected.emit(entry.key)
		"input":
			input_selected.emit(entry.key)
		"output":
			output_selected.emit(entry.key)
	hide()
