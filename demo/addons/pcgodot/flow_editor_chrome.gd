@tool
class_name LoomEditorChrome
extends RefCounted

## Toolbar + tab row (styles, signals, i18n). Does not touch graph / comment code.

const INITIALIZED_META := &"flow_editor_chrome_initialized"
const TOOLBAR_ICON_BY_NAME := {
	"ButtonSave": "Save",
	"ButtonBrowse": "ShowInFileSystem",
	"ButtonReload": "Reload",
	"ButtonAnalyze": "PackedDataContainer",
	"ButtonRegenerate": "RandomNumberGenerator",
	"ButtonArrange": "Sort",
	"ButtonMinimap": "GridMinimap",
	"ButtonGrid": "GridSnap",
	"ButtonInputs": "GraphEdit",
	"ButtonSettings": "Tools",
}

const TOOLBAR_TOOLTIP_BY_NAME := {
	"ButtonSave": "Save the current PCG graph resource",
	"ButtonBrowse": "Reveal the saved graph resource in the FileSystem dock",
	"ButtonReload": "Reload the current PCG graph resource",
	"ButtonAnalyze": "Inspect selected node raw data (A)",
	"ButtonRegenerate": "Regenerate the graph output",
	"ButtonArrange": "Automatically arrange selected nodes.",
	"ButtonMinimap": "Toggle the graph minimap.",
	"ButtonInputs": "Edit graph inputs",
	"ButtonSettings": "Open Flow editor settings",
}


class Refs:
	var host: Control
	var tab_bar: TabBar
	var toolbar_hbox: HBoxContainer
	var graph_edit: GraphEdit
	var open_graph_button: Button
	var expand_graph_button: Button

	func is_valid() -> bool:
		return host != null and tab_bar != null and toolbar_hbox != null


static func is_valid_layout(host: Control) -> bool:
	return host.has_node("VBoxContainer/TabBarPanel/TabBarRow/TabBar")


static func clear_initialized(host: Control) -> void:
	if host.has_meta(INITIALIZED_META):
		host.remove_meta(INITIALIZED_META)


static func _is_editing_host_scene(refs: Refs) -> bool:
	if not Engine.is_editor_hint() or refs.host == null:
		return false
	var tree := refs.host.get_tree()
	if tree == null:
		return false
	return tree.edited_scene_root == refs.host


static func setup(refs: Refs) -> void:
	if not refs.is_valid():
		return
	if refs.host.has_meta(INITIALIZED_META):
		_attach_toolbar_to_graph_menu(refs)
		connect_signals(refs)
		apply_styles(refs)
		apply_translations(refs)
		return
	_attach_toolbar_to_graph_menu(refs)
	connect_signals(refs)
	apply_styles(refs)
	apply_translations(refs)
	refs.host.set_meta(INITIALIZED_META, true)

## The toolbar sits in its own strip above the canvas, so it never covers nodes; the canvas's built-in menu
## stays hidden.
static func _attach_toolbar_to_graph_menu(refs: Refs) -> void:
	if _is_editing_host_scene(refs):
		return
	if refs.graph_edit != null:
		refs.graph_edit.show_menu = false
	var strip := refs.host.get_node_or_null("VBoxContainer/ScrollContainer") as ScrollContainer
	if strip == null:
		return
	if refs.toolbar_hbox.get_parent() != strip:
		if refs.toolbar_hbox.get_parent() != null:
			refs.toolbar_hbox.get_parent().remove_child(refs.toolbar_hbox)
		strip.add_child(refs.toolbar_hbox)
	strip.visible = true
	refs.toolbar_hbox.visible = true
	refs.toolbar_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refs.toolbar_hbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER


static func connect_signals(refs: Refs) -> void:
	var host := refs.host
	if refs.tab_bar:
		if not refs.tab_bar.tab_changed.is_connected(host._on_tab_changed):
			refs.tab_bar.tab_changed.connect(host._on_tab_changed)
		if not refs.tab_bar.tab_close_pressed.is_connected(host._on_tab_close_pressed):
			refs.tab_bar.tab_close_pressed.connect(host._on_tab_close_pressed)
	if refs.open_graph_button and not refs.open_graph_button.pressed.is_connected(host._on_button_open_pressed):
		refs.open_graph_button.pressed.connect(host._on_button_open_pressed)
	_connect_pressed(refs, "ButtonSave", host._on_button_save_pressed)
	_connect_pressed(refs, "ButtonBrowse", host._on_button_browse_pressed)
	_connect_pressed(refs, "ButtonReload", host._on_button_reload_pressed)
	_connect_pressed(refs, "ButtonAnalyze", host._on_button_analyze_pressed)
	_connect_pressed(refs, "ButtonRegenerate", host._on_button_regenerate_pressed)
	_connect_pressed(refs, "ButtonArrange", host._on_button_arrange_pressed)
	_connect_button_toggled(refs, "ButtonMinimap", host._on_button_minimap_toggled)
	_connect_button_toggled(refs, "ButtonGrid", host._on_native_graph_grid_toggled)
	_connect_pressed(refs, "ButtonInputs", host._on_button_inputs_pressed)
	_connect_pressed(refs, "ButtonSettings", host._on_button_settings_pressed)
	_connect_toggled(refs, "AutoRegen", host._on_auto_regen_toggled)
	_connect_toggled(refs, "CheckColorNodes", host._on_color_nodes_toggled)
	var inputs_button := refs.toolbar_hbox.get_node_or_null("ButtonInputs") as Button
	if inputs_button:
		inputs_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if refs.expand_graph_button and not refs.expand_graph_button.pressed.is_connected(host._on_button_expand_graph_pressed):
		refs.expand_graph_button.pressed.connect(host._on_button_expand_graph_pressed)


static func _connect_pressed(refs: Refs, node_name: String, callback: Callable) -> void:
	var button := refs.toolbar_hbox.get_node_or_null(node_name) as Button
	if button and not button.pressed.is_connected(callback):
		button.pressed.connect(callback)


static func _connect_button_toggled(refs: Refs, node_name: String, callback: Callable) -> void:
	var button := refs.toolbar_hbox.get_node_or_null(node_name) as Button
	if button:
		button.toggle_mode = true
		if not button.toggled.is_connected(callback):
			button.toggled.connect(callback)


static func _connect_toggled(refs: Refs, node_name: String, callback: Callable) -> void:
	var checkbox := refs.toolbar_hbox.get_node_or_null(node_name) as CheckBox
	if checkbox and not checkbox.toggled.is_connected(callback):
		checkbox.toggled.connect(callback)


static func apply_styles(refs: Refs) -> void:
	if not refs.is_valid():
		return
	var editing_host_scene := _is_editing_host_scene(refs)
	if not editing_host_scene:
		_attach_toolbar_to_graph_menu(refs)
	var vbox := refs.host.get_node_or_null("VBoxContainer")
	if vbox == null:
		return
	var toolbar_container := vbox.get_node_or_null("ScrollContainer") as ScrollContainer
	if toolbar_container:
		toolbar_container.visible = true
	if not editing_host_scene:
		var editor_scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
		for strip_name in ["TabBarPanel", "StatusPanel", "ScrollContainer"]:
			var strip := vbox.get_node_or_null(strip_name) as Control
			if strip:
				strip.add_theme_stylebox_override("panel", LoomStyle.strip(editor_scale))
		refs.toolbar_hbox.add_theme_constant_override("separation", int(4 * editor_scale))
		var status := refs.host.find_child("LoomStatusLabel", true, false) as Label
		if status:
			status.add_theme_color_override("font_color", LoomStyle.MUTED)
		for child in refs.toolbar_hbox.get_children():
			var button := child as Button
			if button == null:
				continue
			if button.icon != null and button.text.is_empty():
				button.custom_minimum_size = Vector2(30, 28) * editor_scale
				button.expand_icon = false
			if button.name == "ButtonRegenerate":
				LoomStyle.style_primary_button(button)
			elif not (button is CheckBox):
				LoomStyle.style_toolbar_button(button)

static func apply_translations(refs: Refs) -> void:
	if not refs.is_valid():
		return
	LoomI18n.reload_locale_files()
	var text_by_name := {
		"AutoRegen": "Auto Generate",
		"CheckColorNodes": "Color Nodes",
	}
	for node_name in text_by_name:
		var control := _get_control(refs, node_name)
		if control is Button:
			(control as Button).text = LoomI18n.t(String(text_by_name[node_name]))
		elif control is Label:
			(control as Label).text = LoomI18n.t(String(text_by_name[node_name]))
	var tooltip_by_name := {
		"ButtonExpandGraph": "Float Graph Panel",
	}
	if refs.open_graph_button:
		refs.open_graph_button.text = ""
		refs.open_graph_button.tooltip_text = LoomI18n.t("Open a PCG graph resource")
	if refs.expand_graph_button:
		refs.expand_graph_button.text = ""
		refs.expand_graph_button.tooltip_text = LoomI18n.t("Float Graph Panel")


static func _get_control(refs: Refs, node_name: String) -> Control:
	var control := refs.toolbar_hbox.get_node_or_null(node_name) as Control
	if control:
		return control
	if node_name == "ButtonOpenGraph" and refs.open_graph_button:
		return refs.open_graph_button
	if node_name == "ButtonExpandGraph" and refs.expand_graph_button:
		return refs.expand_graph_button
	return null


static func _style_toolbar_button(btn: Button) -> void:
	LoomStyle.style_toolbar_button(btn)


static func _style_toolbar_icon_button(btn: Button, icon_name: String, graph_edit: GraphEdit = null) -> void:
	var editor_scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	btn.text = ""
	btn.theme_type_variation = "FlatButton"
	btn.focus_mode = Control.FOCUS_ACCESSIBILITY
	btn.custom_minimum_size = Vector2(34, 32) * editor_scale
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	if Engine.is_editor_hint():
		var editor_theme := EditorInterface.get_editor_theme()
		if icon_name.begins_with("GraphEdit:") and graph_edit != null:
			var graph_icon_name := icon_name.trim_prefix("GraphEdit:")
			btn.icon = graph_edit.get_theme_icon(graph_icon_name, "GraphEdit")
		elif editor_theme != null and editor_theme.has_icon(icon_name, "EditorIcons"):
			btn.icon = editor_theme.get_icon(icon_name, "EditorIcons")
	if btn.name == "ButtonRegenerate":
		_style_regenerate_button(btn)


static func _style_open_graph_button(btn: Button) -> void:
	var editor_scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	btn.text = ""
	btn.theme_type_variation = "FlatMenuButton"
	btn.focus_mode = Control.FOCUS_ACCESSIBILITY
	btn.custom_minimum_size = Vector2(28, 28) * editor_scale
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	if Engine.is_editor_hint():
		var editor_theme := EditorInterface.get_editor_theme()
		if editor_theme != null and editor_theme.has_icon("Load", "EditorIcons"):
			btn.icon = editor_theme.get_icon("Load", "EditorIcons")


static func _style_expand_graph_button(btn: Button) -> void:
	var editor_scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	btn.text = ""
	btn.theme_type_variation = "BottomPanelButton"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(28, 28) * editor_scale
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	if Engine.is_editor_hint():
		var editor_theme := EditorInterface.get_editor_theme()
		if editor_theme != null and editor_theme.has_icon("MakeFloating", "EditorIcons"):
			btn.icon = editor_theme.get_icon("MakeFloating", "EditorIcons")
		elif editor_theme != null and editor_theme.has_icon("ExpandBottomDock", "EditorIcons"):
			btn.icon = editor_theme.get_icon("ExpandBottomDock", "EditorIcons")


static func _style_regenerate_button(btn: Button) -> void:
	LoomStyle.style_primary_button(btn)


