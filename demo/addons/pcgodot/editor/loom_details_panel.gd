@tool
class_name LoomDetailsPanel
extends PanelContainer
## The Details panel beside the canvas: the settings of the selected node (or the graph's inputs and outputs, a
## comment frame, the editor's own settings) as tight rows under collapsible sections, in the manner of the
## Schematic addon. It is where everything the graph editor edits is shown, so Godot's Inspector keeps showing
## the scene node, and the panel stays with the editor when it floats in its own window.
##
## Plain values (switches, numbers, text, choices, vectors, colours) get the panel's own small fields. Anything
## else (resources, node paths, arrays, dictionaries, curves) uses the editor's own property editor inside a row.

## An edit made here. The editor routes it (refresh the node, save, generate).
signal property_edited(target: Object, property: String)

const MIN_WIDTH := 330.0
const LABEL_WIDTH := 128.0
const ROW := Color("#211f1d")
const ROW_HOVER := Color("#292624")
const HAIRLINE := Color(0, 0, 0, 0.42)
const BAND_LINE := Color(0, 0, 0, 0.55)
const AXIS_COLORS := [Color(0.92, 0.42, 0.4), Color(0.5, 0.85, 0.4), Color(0.45, 0.65, 1.0), Color(0.8, 0.8, 0.8)]

## The settings every node has, regrouped: section name, then its properties in display order.
const COMMON_SECTIONS := [
	["Node", ["title", "disabled", "random_seed"]],
	["Debug", ["debug_enabled", "debug_mode", "debug_scale", "debug_bulk", "debug_output", "debug_color", "debug_modulate_by", "inspect_enabled", "trace"]],
	["Bindings", ["bindings"]],
]
const COMMON_GROUP := "Common Settings"
## What a comment frame shows.
const FRAME_PROPERTIES := ["title", "tint_color_enabled", "tint_color"]
const VECTOR_TYPES := [TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I]

## Sections the user has folded (by name), for the whole session. Debug and Bindings start folded.
static var _folded := {"Debug": true, "Bindings": true}
## One default instance per settings script: what the reset arrow restores.
static var _defaults := {}

## What the panel shows (null: nothing selected).
var target: Object
## The graph editor that owns the panel (undo, the node the settings belong to).
var editor: Control

var _info := {}
var _built := false
var _built_signature = null
var _chip: Panel
var _title: Label
var _search: LineEdit
var _rows: VBoxContainer
var _section_body: VBoxContainer
var _refreshers: Array[Callable] = []
var _sync_queued := false
var _rebuild_queued := false


func _ready() -> void:
	_build()


func _enter_tree() -> void:
	var tree := get_tree()
	if tree != null and not tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.connect(_on_tree_node_added)


func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.disconnect(_on_tree_node_added)


# ---------------------------------------------------------------- what is shown

## Shows [param object]. [param info] may give "title", "subtitle", "color" (the header) and "node_name" (the
## canvas node whose settings these are: edits of it can be undone). Showing the same object again only brings
## the values up to date, unless its list of properties has changed.
func show_object(object: Object, info: Dictionary = {}) -> void:
	_build()
	if object != null and not is_instance_valid(object):
		object = null
	_info = info
	_update_header()
	if object == target and _built_signature != null and _signature(object) == _built_signature:
		sync_values()
		return
	_watch(target, false)
	target = object
	_watch(target, true)
	_rebuild()


## Builds the rows again (the property list of the shown object changed).
func refresh() -> void:
	if not _built:
		return
	if target != null and not is_instance_valid(target):
		target = null
	_rebuild()


## Brings every row up to date with the shown object without building anything.
func sync_values() -> void:
	_sync_queued = false
	if target == null or not is_instance_valid(target):
		return
	for refresher in _refreshers:
		if refresher.is_valid():
			refresher.call()


func _queue_sync() -> void:
	if _sync_queued:
		return
	_sync_queued = true
	sync_values.call_deferred()


func _queue_rebuild() -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	(func() -> void:
		_rebuild_queued = false
		refresh()).call_deferred()


func _watch(object: Object, attach: bool) -> void:
	if object == null or not is_instance_valid(object):
		return
	var resource := object as Resource
	if resource != null:
		_set_connected(resource.changed, _queue_sync, attach)
	_set_connected(object.property_list_changed, _queue_rebuild, attach)


static func _set_connected(source: Signal, handler: Callable, attach: bool) -> void:
	if attach and not source.is_connected(handler):
		source.connect(handler)
	elif not attach and source.is_connected(handler):
		source.disconnect(handler)


## What decides whether the rows must be built again for an object already shown.
func _signature(object: Object):
	if object == null:
		return "none"
	if not (object is LoomNodeSettings):
		return "fixed"
	var parts := []
	for prop in object.get_property_list():
		if _shown(object, prop):
			parts.append([prop.name, prop.type, prop.hint, prop.hint_string])
	return hash(parts)


# ---------------------------------------------------------------- the frame of the panel

func _build() -> void:
	if _built:
		return
	_built = true
	custom_minimum_size.x = LoomStyle.px(MIN_WIDTH)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var back := StyleBoxFlat.new()
	back.bg_color = LoomStyle.CHROME
	back.border_color = LoomStyle.EDGE
	back.border_width_left = maxi(1, LoomStyle.px(1))
	add_theme_stylebox_override("panel", back)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	add_child(column)

	# one strip: what is shown, and a search field for its rows
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", LoomStyle.strip(8, 4, true))
	column.add_child(head)
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", LoomStyle.px(7))
	head.add_child(head_row)
	_chip = Panel.new()
	_chip.custom_minimum_size = Vector2(LoomStyle.px(4), LoomStyle.px(16))
	_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.add_child(_chip)
	_title = Label.new()
	_title.clip_text = true
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.mouse_filter = Control.MOUSE_FILTER_PASS
	_title.add_theme_font_size_override("font_size", LoomStyle.px(13))
	_title.add_theme_color_override("font_color", LoomStyle.TEXT)
	var bold := _bold_font()
	if bold != null:
		_title.add_theme_font_override("font", bold)
	head_row.add_child(_title)
	_search = LineEdit.new()
	_search.placeholder_text = LoomI18n.t("Search")
	_search.clear_button_enabled = true
	_search.right_icon = LoomIcons.get_icon("Search")
	_search.context_menu_enabled = false
	_search.custom_minimum_size.x = LoomStyle.px(124)
	_search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tighten(_search, LoomStyle.style_field)
	_search.text_changed.connect(func(_text: String) -> void: _apply_filter())
	head_row.add_child(_search)

	var scroll := ScrollContainer.new()
	# (never a horizontal bar, and a wide row must not widen the panel: it is cut at the panel's edge)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 0)
	scroll.add_child(_rows)
	_update_header()
	_rebuild()


func _update_header() -> void:
	if _title == null:
		return
	var title := str(_info.get("title", ""))
	_title.text = title if not title.is_empty() else LoomI18n.t("Details")
	var subtitle := str(_info.get("subtitle", ""))
	_title.tooltip_text = _title.text if subtitle.is_empty() else "%s
%s" % [_title.text, subtitle]
	var chip := StyleBoxFlat.new()
	chip.bg_color = _info.get("color", LoomStyle.ACCENT)
	chip.set_corner_radius_all(LoomStyle.px(2))
	_chip.add_theme_stylebox_override("panel", chip)


func _rebuild() -> void:
	if _rows == null:
		return
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_refreshers.clear()
	_section_body = null
	_built_signature = _signature(target)
	if target == null or not is_instance_valid(target):
		_note(LoomI18n.t("Select a node to edit its settings."))
		return
	if target is LoomGraphResource:
		_fill_graph(target as LoomGraphResource)
	elif LoomInspectorPropertyPolicy.is_flow_editor_settings_proxy(target):
		_fill_editor_settings(target)
	elif target is LoomNodeSettings:
		_fill_settings(target as LoomNodeSettings)
	elif target is GraphFrame:
		_fill_listed(target, "Comment", FRAME_PROPERTIES)
	else:
		_fill_listed(target, "Details", [])
	_apply_filter()


# ---------------------------------------------------------------- filling

func _fill_settings(settings: LoomNodeSettings) -> void:
	var common := {}
	for entry in COMMON_SECTIONS:
		for property_name in entry[1]:
			common[property_name] = true
	var own_title := str(_info.get("title", ""))
	if own_title.is_empty():
		own_title = "Settings"
	var by_name := {}
	var order: Array[String] = []
	var sections := {}
	var group := ""
	for prop in settings.get_property_list():
		var usage := int(prop.usage)
		if usage & PROPERTY_USAGE_CATEGORY:
			group = ""
			continue
		if usage & PROPERTY_USAGE_GROUP:
			group = str(prop.name)
			continue
		if usage & PROPERTY_USAGE_SUBGROUP:
			continue
		var property_name := str(prop.name)
		by_name[property_name] = prop
		if common.has(property_name) or not _shown(settings, prop):
			continue
		var section := "Node" if group == COMMON_GROUP else (group if not group.is_empty() else own_title)
		if not sections.has(section):
			sections[section] = []
			order.append(section)
		sections[section].append(prop)
	for entry in COMMON_SECTIONS:
		var section := str(entry[0])
		var listed: Array = []
		for property_name in entry[1]:
			if by_name.has(property_name) and _shown(settings, by_name[property_name]):
				listed.append(by_name[property_name])
		if listed.is_empty():
			continue
		if not sections.has(section):
			sections[section] = []
			order.append(section)
		sections[section] = listed + sections[section]
	# the node's own sections first, then what every node has
	for section in order:
		if _is_common_section(section):
			continue
		_section(section)
		for prop in sections[section]:
			_add_property(settings, prop)
	for entry in COMMON_SECTIONS:
		if not sections.has(entry[0]):
			continue
		_section(str(entry[0]))
		for prop in sections[entry[0]]:
			_add_property(settings, prop)


static func _is_common_section(section: String) -> bool:
	for entry in COMMON_SECTIONS:
		if section == entry[0]:
			return true
	return false


## The graph itself: its inputs (with their default values) and its outputs.
func _fill_graph(graph: LoomGraphResource) -> void:
	for spec in [["in_params", "Graph Inputs", true], ["out_params", "Graph Outputs", false]]:
		_section(str(spec[1]))
		var list := LoomGraphParametersEditor.new()
		list.show_title = false
		list.setup(graph, str(spec[0]), LoomI18n.t(str(spec[1])), bool(spec[2]))
		list.property_edited.connect(func(property_name: String) -> void:
			property_edited.emit(graph, property_name), CONNECT_DEFERRED)
		_add_free(list)


func _fill_editor_settings(proxy: Object) -> void:
	_section("Editor")
	var by_name := _property_map(proxy)
	for setting in proxy.get("SETTINGS"):
		var property_name := str(setting.property)
		if by_name.has(property_name):
			_add_property(proxy, by_name[property_name])


## The named properties of [param object] in one section (every stored script variable when none is named).
func _fill_listed(object: Object, section: String, names: Array) -> void:
	_section(section)
	var by_name := _property_map(object)
	if names.is_empty():
		for prop in object.get_property_list():
			if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and _shown(object, prop):
				_add_property(object, prop)
		return
	for property_name in names:
		if by_name.has(property_name):
			_add_property(object, by_name[property_name])


static func _property_map(object: Object) -> Dictionary:
	var by_name := {}
	for prop in object.get_property_list():
		by_name[str(prop.name)] = prop
	return by_name


static func _shown(object: Object, prop: Dictionary) -> bool:
	var usage := int(prop.usage)
	if usage & (PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP):
		return false
	if (usage & PROPERTY_USAGE_EDITOR) == 0:
		return false
	return LoomInspectorPropertyPolicy.should_show_property(object, str(prop.name), usage, object is Resource, true)


# ---------------------------------------------------------------- sections and rows

## Starts a collapsible section (a dark band with an arrow). Rows added afterwards go in it.
func _section(section: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.set_meta("section", section)
	var head := Button.new()
	head.text = LoomI18n.t(section)
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.focus_mode = Control.FOCUS_NONE
	var bold := _bold_font()
	if bold != null:
		head.add_theme_font_override("font", bold)
	head.add_theme_font_size_override("font_size", LoomStyle.px(12))
	head.add_theme_constant_override("h_separation", LoomStyle.px(4))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		head.add_theme_color_override(color_name, Color(1, 1, 1, 0.86))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var band := StyleBoxFlat.new()
		band.bg_color = LoomStyle.CHROME.lightened(0.05) if state == "hover" else LoomStyle.CHROME
		band.border_color = BAND_LINE
		band.border_width_top = maxi(1, LoomStyle.px(1))
		band.border_width_bottom = maxi(1, LoomStyle.px(1))
		band.content_margin_left = LoomStyle.px(6)
		band.content_margin_right = LoomStyle.px(6)
		band.content_margin_top = LoomStyle.px(4)
		band.content_margin_bottom = LoomStyle.px(4)
		head.add_theme_stylebox_override(state, band)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 0)
	var apply := func() -> void:
		var shut := bool(_folded.get(section, false))
		body.visible = not shut
		head.icon = LoomIcons.get_icon("SectionShut" if shut else "SectionOpen")
	head.pressed.connect(func() -> void:
		_folded[section] = not bool(_folded.get(section, false))
		apply.call()
		_apply_filter())
	apply.call()
	box.add_child(head)
	box.add_child(body)
	_rows.add_child(box)
	_section_body = body


func _row_panel(search_text: String, left_margin: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_meta("row_label", search_text.to_lower())
	var box := StyleBoxFlat.new()
	box.bg_color = ROW
	box.border_color = HAIRLINE
	box.border_width_bottom = maxi(1, LoomStyle.px(1))
	box.content_margin_left = LoomStyle.px(left_margin)
	box.content_margin_right = LoomStyle.px(6)
	box.content_margin_top = LoomStyle.px(2)
	box.content_margin_bottom = LoomStyle.px(2)
	panel.add_theme_stylebox_override("panel", box)
	panel.custom_minimum_size.y = LoomStyle.px(28)
	panel.mouse_entered.connect(func() -> void: box.bg_color = ROW_HOVER)
	panel.mouse_exited.connect(func() -> void: box.bg_color = ROW)
	return panel


func _row_label(text: String, tip: String) -> Label:
	var label := Label.new()
	label.text = text
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.custom_minimum_size.x = LoomStyle.px(LABEL_WIDTH)
	label.tooltip_text = tip if not tip.is_empty() else text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.add_theme_font_size_override("font_size", LoomStyle.px(13))
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.78))
	label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


## One row: name on the left, value on the right, a hairline under it. A [param stacked] row puts the value
## under the name, over the full width. Returns the name label.
func _row(text: String, control: Control, tip: String, reset: Control = null, stacked: bool = false) -> Label:
	var panel := _row_panel(text + " " + tip, 16)
	var label := _row_label(text, tip)
	if stacked:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", LoomStyle.px(3))
		var top := HBoxContainer.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(label)
		if reset != null:
			top.add_child(reset)
		column.add_child(top)
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_child(control)
		panel.add_child(column)
	else:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", LoomStyle.px(8))
		line.add_child(label)
		var divider := ColorRect.new()
		divider.color = HAIRLINE
		divider.custom_minimum_size.x = maxi(1, LoomStyle.px(1))
		divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(divider)
		if control is CheckBox:
			control.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			line.add_child(control)
			var filler := Control.new()
			filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line.add_child(filler)
		else:
			control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(control)
		if reset != null:
			line.add_child(reset)
		panel.add_child(line)
	_add_row(panel)
	return label


func _add_row(panel: Control) -> void:
	if _section_body == null:
		_section("Details")
	_section_body.add_child(panel)


## Free-form content (a parameter list) with the inset of the rows.
func _add_free(control: Control) -> void:
	var margins := MarginContainer.new()
	margins.set_meta("row_label", "")
	margins.add_theme_constant_override("margin_left", LoomStyle.px(10))
	margins.add_theme_constant_override("margin_right", LoomStyle.px(6))
	margins.add_theme_constant_override("margin_top", LoomStyle.px(5))
	margins.add_theme_constant_override("margin_bottom", LoomStyle.px(6))
	margins.add_child(control)
	_add_row(margins)


func _note(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = LoomStyle.px(120)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	label.add_theme_font_size_override("font_size", LoomStyle.px(12))
	var margins := MarginContainer.new()
	margins.add_theme_constant_override("margin_left", LoomStyle.px(14))
	margins.add_theme_constant_override("margin_right", LoomStyle.px(10))
	margins.add_theme_constant_override("margin_top", LoomStyle.px(10))
	margins.add_theme_constant_override("margin_bottom", LoomStyle.px(10))
	margins.add_child(label)
	_rows.add_child(margins)


## Hides the rows that do not match the search text, and the sections left with nothing to show.
func _apply_filter() -> void:
	if _rows == null:
		return
	var query := _search.text.strip_edges().to_lower() if _search != null else ""
	for box in _rows.get_children():
		if not box.has_meta("section"):
			continue
		var section := str(box.get_meta("section"))
		var body := box.get_child(1) as Control
		var whole_section := query.is_empty() or section.to_lower().contains(query) or LoomI18n.t(section).to_lower().contains(query)
		var any := false
		for row in body.get_children():
			var hit := whole_section or (row.has_meta("row_label") and str(row.get_meta("row_label")).contains(query))
			row.visible = hit
			any = any or hit
		box.visible = any or query.is_empty()
		body.visible = true if not query.is_empty() else not bool(_folded.get(section, false))


static func _bold_font() -> Font:
	if not Engine.is_editor_hint() or not Engine.has_singleton(&"EditorInterface"):
		return null
	var theme := Engine.get_singleton(&"EditorInterface").call("get_editor_theme") as Theme
	return theme.get_font("bold", "EditorFonts") if theme != null and theme.has_font("bold", "EditorFonts") else null


# ---------------------------------------------------------------- one property

func _add_property(object: Object, prop: Dictionary) -> void:
	var property_name := str(prop.name)
	var text := LoomInspectorPropertyPolicy.localized_property_label(object, property_name)
	var type := int(prop.type)
	var hint := int(prop.hint)
	var hint_string := str(prop.hint_string)
	var control: Control = null
	var stacked := false
	var scrub := {}
	match type:
		TYPE_BOOL:
			control = _bool_editor(object, property_name)
		TYPE_INT, TYPE_FLOAT:
			if hint == PROPERTY_HINT_ENUM:
				control = _choice_editor(object, property_name, hint_string, true)
			elif hint == PROPERTY_HINT_NONE or hint == PROPERTY_HINT_RANGE:
				scrub = _parse_range(hint_string if hint == PROPERTY_HINT_RANGE else "")
				scrub["is_int"] = type == TYPE_INT
				control = _number_editor(object, property_name, scrub)
		TYPE_STRING, TYPE_STRING_NAME:
			if hint == PROPERTY_HINT_ENUM:
				control = _choice_editor(object, property_name, hint_string, false)
			elif hint == PROPERTY_HINT_MULTILINE_TEXT or hint == PROPERTY_HINT_EXPRESSION:
				control = _text_editor(object, property_name)
				stacked = true
			elif hint == PROPERTY_HINT_NONE or hint == PROPERTY_HINT_PLACEHOLDER_TEXT or hint == PROPERTY_HINT_ENUM_SUGGESTION:
				control = _line_editor(object, property_name, hint_string if hint == PROPERTY_HINT_PLACEHOLDER_TEXT else "")
		TYPE_COLOR:
			control = _color_editor(object, property_name, hint != PROPERTY_HINT_COLOR_NO_ALPHA)
		_:
			if VECTOR_TYPES.has(type):
				control = _vector_editor(object, property_name, type)
	if control == null:
		_native_row(object, prop, text)
		return
	var label := _row(text, control, property_name, _reset_arrow(object, property_name), stacked)
	if not scrub.is_empty():
		_make_scrub(label, object, property_name, scrub)


## A small arrow at the end of a row that puts the default value back; it shows only while the value differs.
func _reset_arrow(object: Object, property_name: String) -> TextureButton:
	if not (object is LoomNodeSettings):
		return null
	var fresh := _default_instance(object)
	if fresh == null or not (property_name in fresh):
		return null
	var arrow := TextureButton.new()
	arrow.focus_mode = Control.FOCUS_NONE
	arrow.texture_normal = LoomIcons.get_icon("Reset")
	arrow.tooltip_text = LoomI18n.t("Reset to default")
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var shown := [false]
	var paint := func(hovered: bool) -> void:
		arrow.modulate = Color(1, 1, 1, 0.0 if not shown[0] else (1.0 if hovered else 0.72))
	arrow.mouse_entered.connect(paint.bind(true))
	arrow.mouse_exited.connect(paint.bind(false))
	arrow.pressed.connect(func() -> void:
		var value = fresh.get(property_name)
		if value is Array or value is Dictionary:
			value = value.duplicate(true)
		_commit(object, property_name, value)
		sync_values())
	var update := func() -> void:
		shown[0] = not _same(object.get(property_name), fresh.get(property_name))
		arrow.disabled = not shown[0]
		arrow.mouse_filter = Control.MOUSE_FILTER_STOP if shown[0] else Control.MOUSE_FILTER_IGNORE
		paint.call(false)
	update.call()
	_refreshers.append(update)
	return arrow


static func _default_instance(object: Object) -> Object:
	var script := object.get_script() as Script
	if script == null:
		return null
	if not _defaults.has(script) or not is_instance_valid(_defaults[script]):
		_defaults[script] = script.new()
	return _defaults[script]


static func _same(a, b) -> bool:
	if typeof(a) != typeof(b):
		if (a is int or a is float) and (b is int or b is float):
			return is_equal_approx(float(a), float(b))
		if (a is String or a is StringName) and (b is String or b is StringName):
			return str(a) == str(b)
		return false
	if a is float:
		return is_equal_approx(a, b)
	return a == b


# ---------------------------------------------------------------- applying an edit

## Sets the value and records an undo step for it.
func _commit(object: Object, property_name: String, value) -> void:
	if not is_instance_valid(object):
		return
	var before = object.get(property_name)
	if _same(before, value):
		return
	_apply_live(object, property_name, value)
	_record(object, property_name, before, object.get(property_name))


## Sets the value without an undo step (while dragging; the step is recorded when the drag ends).
func _apply_live(object: Object, property_name: String, value) -> void:
	if not is_instance_valid(object):
		return
	object.set(property_name, value)
	property_edited.emit(object, property_name)
	_queue_sync()


func _record(object: Object, property_name: String, before, after) -> void:
	var node_name := str(_info.get("node_name", ""))
	if node_name.is_empty() or editor == null or not (object is LoomNodeSettings) or _same(before, after):
		return
	var history = editor.get("undo_redo")
	if history == null or not editor.has_method("apply_node_setting"):
		return
	var text := LoomInspectorPropertyPolicy.localized_property_label(object, property_name)
	history.create_action(LoomI18n.t("Set %s") % text, UndoRedo.MERGE_DISABLE, editor.call("_undo_context"))
	history.add_do_method(editor, &"apply_node_setting", node_name, property_name, after)
	history.add_undo_method(editor, &"apply_node_setting", node_name, property_name, before)
	history.commit_action(false)


# ---------------------------------------------------------------- the panel's own fields

func _field(placeholder: String = "") -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.select_all_on_focus = true
	field.context_menu_enabled = false
	field.custom_minimum_size.x = LoomStyle.px(28)
	field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# (a field may get narrower than four characters: three of them share a vector's row)
	field.add_theme_constant_override("minimum_character_width", 1)
	_tighten(field, LoomStyle.style_field)
	return field


## The look [param style] gives a control, with less room above and below the text: rows stay low.
static func _tighten(control: Control, style: Callable) -> void:
	style.call(control)
	var states := ["normal", "focus", "read_only"]
	if control is Button:
		# (a button is as tall as its tallest state, the ones the look leaves alone included)
		states = ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus",
			"normal_mirrored", "hover_mirrored", "pressed_mirrored", "hover_pressed_mirrored", "disabled_mirrored"]
	for state in states:
		var base := String(state).trim_suffix("_mirrored")
		if not control.has_theme_stylebox_override(base):
			base = "pressed" if base == "hover_pressed" else "normal"
		var box := control.get_theme_stylebox(base) as StyleBoxFlat
		if box == null:
			continue
		box = box.duplicate() as StyleBoxFlat
		box.content_margin_top = LoomStyle.px(1)
		box.content_margin_bottom = LoomStyle.px(1)
		box.content_margin_left = LoomStyle.px(6)
		box.content_margin_right = LoomStyle.px(6)
		control.add_theme_stylebox_override(state, box)


## Runs [param commit] when the field is left (or Return is pressed) with changed text.
static func _on_leave(field: LineEdit, commit: Callable) -> void:
	var original := [field.text]
	field.focus_entered.connect(func() -> void: original[0] = field.text)
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus())
	field.focus_exited.connect(func() -> void:
		if field.text != original[0]:
			commit.call())


func _bool_editor(object: Object, property_name: String) -> CheckBox:
	var box := CheckBox.new()
	LoomStyle.style_check(box)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.toggled.connect(func(on: bool) -> void: _commit(object, property_name, on))
	var show := func() -> void: box.set_pressed_no_signal(bool(object.get(property_name)))
	show.call()
	_refreshers.append(show)
	return box


func _line_editor(object: Object, property_name: String, placeholder: String) -> LineEdit:
	var field := _field(placeholder)
	var show := func() -> void:
		if not field.has_focus():
			field.text = str(object.get(property_name))
	show.call()
	_refreshers.append(show)
	_on_leave(field, func() -> void: _commit(object, property_name, field.text))
	return field


func _text_editor(object: Object, property_name: String) -> TextEdit:
	var edit := TextEdit.new()
	edit.custom_minimum_size.y = LoomStyle.px(64)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.scroll_fit_content_height = true
	edit.context_menu_enabled = false
	edit.add_theme_font_size_override("font_size", LoomStyle.px(13))
	edit.add_theme_color_override("font_color", LoomStyle.TEXT)
	edit.add_theme_color_override("caret_color", LoomStyle.ACCENT)
	for state in ["normal", "focus", "read_only"]:
		var box := StyleBoxFlat.new()
		box.bg_color = LoomStyle.INSET
		box.border_color = LoomStyle.ACCENT if state == "focus" else LoomStyle.EDGE
		box.set_border_width_all(maxi(1, LoomStyle.px(1)))
		box.set_corner_radius_all(LoomStyle.px(4))
		box.content_margin_left = LoomStyle.px(6)
		box.content_margin_right = LoomStyle.px(6)
		box.content_margin_top = LoomStyle.px(3)
		box.content_margin_bottom = LoomStyle.px(3)
		edit.add_theme_stylebox_override(state, box)
	var show := func() -> void:
		if not edit.has_focus():
			edit.text = str(object.get(property_name))
	show.call()
	_refreshers.append(show)
	edit.focus_exited.connect(func() -> void: _commit(object, property_name, edit.text))
	return edit


## A drop-down for an enum hint ("A,B,C" or "A:0,B:5"). [param numbered] values are ints, otherwise the names.
func _choice_editor(object: Object, property_name: String, hint_string: String, numbered: bool) -> OptionButton:
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	choice.clip_text = true
	choice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tighten(choice, LoomStyle.style_field)
	choice.add_theme_constant_override("arrow_margin", LoomStyle.px(4))
	var next := 0
	for part in hint_string.split(",", false):
		var bits := part.split(":")
		var text := bits[0].strip_edges()
		if numbered:
			if bits.size() > 1 and bits[1].strip_edges().is_valid_int():
				next = bits[1].strip_edges().to_int()
			choice.add_item(text)
			choice.set_item_metadata(choice.item_count - 1, next)
			next += 1
		else:
			choice.add_item(text)
			choice.set_item_metadata(choice.item_count - 1, text)
	choice.item_selected.connect(func(index: int) -> void: _commit(object, property_name, choice.get_item_metadata(index)))
	var show := func() -> void:
		var value = object.get(property_name)
		for index in choice.item_count:
			if _same(choice.get_item_metadata(index), value):
				choice.select(index)
				return
		choice.select(-1)
	show.call()
	_refreshers.append(show)
	return choice


func _number_editor(object: Object, property_name: String, limits: Dictionary) -> LineEdit:
	var field := _field()
	var whole := bool(limits.get("is_int", false))
	var show := func() -> void:
		if not field.has_focus():
			field.text = _format_number(object.get(property_name), whole)
	show.call()
	_refreshers.append(show)
	_on_leave(field, func() -> void:
		var value = _limit(_parse_number(field.text, object.get(property_name)), limits)
		field.text = _format_number(value, whole)
		_commit(object, property_name, value))
	return field


func _vector_editor(object: Object, property_name: String, type: int) -> HBoxContainer:
	var count := 2 if type in [TYPE_VECTOR2, TYPE_VECTOR2I] else (3 if type in [TYPE_VECTOR3, TYPE_VECTOR3I] else 4)
	var whole := type in [TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_VECTOR4I]
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", LoomStyle.px(3))
	var fields: Array[LineEdit] = []
	var commit := func() -> void:
		var value = object.get(property_name)
		for index in count:
			var part = _parse_number(fields[index].text, value[index])
			value[index] = int(round(part)) if whole else float(part)
		_commit(object, property_name, value)
	for index in count:
		var axis := Label.new()
		axis.text = "XYZW"[index]
		axis.add_theme_font_size_override("font_size", LoomStyle.px(10))
		axis.add_theme_color_override("font_color", AXIS_COLORS[index])
		axis.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		line.add_child(axis)
		var field := _field()
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for state in ["normal", "focus", "read_only"]:
			var box := field.get_theme_stylebox(state) as StyleBoxFlat
			if box != null:
				box.content_margin_left = LoomStyle.px(4)
				box.content_margin_right = LoomStyle.px(3)
		fields.append(field)
		_on_leave(field, commit)
		line.add_child(field)
	var show := func() -> void:
		var value = object.get(property_name)
		for index in count:
			if not fields[index].has_focus():
				# (short: three fields share the row)
				fields[index].text = _format_number(value[index], whole).trim_suffix(".0")
	show.call()
	_refreshers.append(show)
	return line


func _color_editor(object: Object, property_name: String, alpha: bool) -> ColorPickerButton:
	var picker := ColorPickerButton.new()
	picker.edit_alpha = alpha
	picker.focus_mode = Control.FOCUS_NONE
	picker.custom_minimum_size = Vector2(LoomStyle.px(48), LoomStyle.px(20))
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for state in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = LoomStyle.INSET
		box.border_color = LoomStyle.EDGE.lightened(0.2) if state == "hover" else LoomStyle.EDGE
		box.set_border_width_all(maxi(1, LoomStyle.px(1)))
		box.set_corner_radius_all(LoomStyle.px(4))
		box.set_content_margin_all(LoomStyle.px(3))
		picker.add_theme_stylebox_override(state, box)
	var before := [object.get(property_name)]
	picker.pressed.connect(func() -> void: before[0] = object.get(property_name))
	picker.color_changed.connect(func(color: Color) -> void: _apply_live(object, property_name, color))
	picker.popup_closed.connect(func() -> void: _record(object, property_name, before[0], object.get(property_name)))
	var show := func() -> void:
		var value = object.get(property_name)
		if value is Color and picker.color != value:
			picker.color = value
	show.call()
	_refreshers.append(show)
	return picker


## Dragging the name of a number changes it (Shift: finely). One undo step for the whole drag.
func _make_scrub(label: Label, object: Object, property_name: String, limits: Dictionary) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	var state := {"down": false, "start": 0.0, "moved": 0.0}
	label.gui_input.connect(func(event: InputEvent) -> void:
		var button := event as InputEventMouseButton
		if button != null and button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				state.down = true
				state.start = object.get(property_name)
				state.moved = 0.0
			elif state.down:
				state.down = false
				_record(object, property_name, state.start, object.get(property_name))
			return
		var motion := event as InputEventMouseMotion
		if motion == null or not state.down:
			return
		state.moved += motion.relative.x * (0.1 if motion.shift_pressed else 1.0)
		var step := float(limits.get("step", 0.0))
		var value: float
		if bool(limits.get("is_int", false)):
			value = float(state.start) + round(state.moved / 6.0) * maxf(1.0, step)
		elif step > 0.0:
			value = float(state.start) + round(state.moved / 3.0) * step
		else:
			value = float(state.start) + state.moved * maxf(0.01, absf(float(state.start)) * 0.005)
			value = snappedf(value, 0.001)
		var limited = _limit(value, limits)
		if not _same(limited, object.get(property_name)):
			_apply_live(object, property_name, limited))


## "min,max,step,or_greater,or_less,..." of a range hint.
static func _parse_range(hint_string: String) -> Dictionary:
	var limits := {}
	var numbers: Array[float] = []
	for part in hint_string.split(",", false):
		var text := part.strip_edges()
		if text.is_valid_float():
			numbers.append(text.to_float())
		elif text == "or_greater":
			limits["open_max"] = true
		elif text == "or_less":
			limits["open_min"] = true
	if numbers.size() >= 2:
		limits["min"] = numbers[0]
		limits["max"] = numbers[1]
	if numbers.size() >= 3:
		limits["step"] = numbers[2]
	return limits


static func _limit(value, limits: Dictionary):
	var number := float(value)
	if limits.has("min") and not limits.get("open_min", false):
		number = maxf(number, float(limits.min))
	if limits.has("max") and not limits.get("open_max", false):
		number = minf(number, float(limits.max))
	if bool(limits.get("is_int", false)):
		return int(round(number))
	return number


## A number, or a little arithmetic ("2 * 3", "1/3"); [param fallback] when the text is neither.
static func _parse_number(text: String, fallback):
	var clean := text.strip_edges()
	if clean.is_valid_float():
		return clean.to_float()
	var expression := Expression.new()
	if expression.parse(clean) == OK:
		var result = expression.execute([], null, false, true)
		if not expression.has_execute_failed() and (result is int or result is float):
			return float(result)
	return float(fallback)


static func _format_number(value, whole: bool) -> String:
	if whole:
		return str(int(value))
	var text := String.num(float(value), 4)
	return text if text.contains(".") else text + ".0"


# ---------------------------------------------------------------- the editor's own property editors

## A row for a value the panel has no field of its own for: the editor's property editor, name and all.
func _native_row(object: Object, prop: Dictionary, text: String) -> void:
	var property_name := str(prop.name)
	var native := LoomInspectorPropertyPolicy.create_native_property_editor(
		object, int(prop.type), property_name, int(prop.hint), str(prop.hint_string), int(prop.usage), false, text)
	if native == null:
		return
	var panel := _row_panel(text + " " + property_name, 8)
	panel.set_meta("native_property", property_name)
	# (the editor draws a property's name with the Tree font: give it the size of the other rows here)
	var sizes := Theme.new()
	for type in ["Tree", "EditorProperty", "Button", "MenuButton", "OptionButton", "CheckBox", "LineEdit", "Label", "EditorSpinSlider"]:
		sizes.set_font_size("font_size", type, LoomStyle.px(13))
	panel.theme = sizes
	native.tooltip_text = property_name
	native.add_theme_color_override("property_color", Color(1, 1, 1, 0.78))
	native.add_theme_font_size_override("font_size", LoomStyle.px(13))
	if "name_split_ratio" in native:
		var fit := func() -> void:
			var width := maxf(1.0, native.size.x)
			native.set("name_split_ratio", clampf(LoomStyle.px(LABEL_WIDTH + 8) / width, 0.2, 0.7))
		native.resized.connect(fit)
		fit.call_deferred()
	native.property_changed.connect(func(edited: StringName, value, _field_name: StringName, changing: bool) -> void:
		if changing:
			_apply_live(object, String(edited), value)
		else:
			_commit(object, String(edited), value))
	native.multiple_properties_changed.connect(func(properties: PackedStringArray, values: Array) -> void:
		for index in mini(properties.size(), values.size()):
			_commit(object, String(properties[index]), values[index]))
	if native.has_signal("resource_selected"):
		native.connect("resource_selected", func(_path: String, resource: Resource) -> void:
			if resource != null and Engine.has_singleton(&"EditorInterface"):
				Engine.get_singleton(&"EditorInterface").call("edit_resource", resource))
	_refreshers.append(func() -> void:
		if is_instance_valid(native):
			native.update_property())
	panel.add_child(native)
	_add_row(panel)


## A sub-resource opened inside one of the rows gets an inspector of its own: its edits count as edits of the
## row's property.
func _on_tree_node_added(node: Node) -> void:
	if target == null or not node.is_class("EditorInspector") or not is_ancestor_of(node):
		return
	var holder := node.get_parent()
	while holder != null and holder != self and not holder.has_meta("native_property"):
		holder = holder.get_parent()
	if holder == null or holder == self:
		return
	var property_name := str(holder.get_meta("native_property"))
	node.connect("property_edited", func(_sub_property: String) -> void:
		if target != null and is_instance_valid(target):
			property_edited.emit(target, property_name))
