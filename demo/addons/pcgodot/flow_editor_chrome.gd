@tool
class_name LoomEditorChrome
extends RefCounted

## The tab row and the toolbar above the canvas (signals, look, labels). Does not touch graph or comment code.
##
## The toolbar is one compact strip in the manner of the Schematic addon: small icons with short labels on the
## actions used most, icons alone on the rest, thin separators between groups, and Make Floating at the right end.

const INITIALIZED_META := &"flow_editor_chrome_initialized"

## Icon (a LoomIcons name) and label of each toolbar button. An empty label leaves the icon alone; the tooltip
## says what the button does.
const TOOLBAR := {
	"ButtonOpenGraph": ["Open", "Open"],
	"ButtonSave": ["Save", ""],
	"ButtonBrowse": ["Browse", ""],
	"ButtonReload": ["Reload", ""],
	"ButtonRegenerate": ["Generate", "Generate"],
	"AutoRegen": ["AutoGenerate", "Auto"],
	"ButtonValidate": ["Validate", "Validate"],
	"ButtonAnalyze": ["InspectData", "Data"],
	"ButtonInputs": ["GraphInputs", "Inputs"],
	"ButtonArrange": ["Arrange", ""],
	"ButtonGrid": ["Grid", ""],
	"ButtonMinimap": ["Minimap", ""],
	"ButtonDetails": ["Details", ""],
	"ButtonSettings": ["Settings", ""],
	"ButtonExpandGraph": ["Float", ""],
}

const TOOLTIPS := {
	"ButtonOpenGraph": "Open a PCG graph resource",
	"ButtonSave": "Save the current PCG graph resource",
	"ButtonBrowse": "Show the graph resource in the FileSystem dock",
	"ButtonReload": "Reload the graph resource from disk",
	"ButtonRegenerate": "Generate: run the graph now",
	"AutoRegen": "Generate again after every change to the graph",
	"ButtonValidate": "Check the graph for wiring mistakes, without running it",
	"ButtonAnalyze": "Inspect the selected node's data (A)",
	"ButtonInputs": "Edit the graph's inputs and parameters",
	"ButtonArrange": "Arrange the selected nodes",
	"ButtonGrid": "Show the background grid",
	"ButtonMinimap": "Show the minimap",
	"ButtonDetails": "Show the Details panel: the selected node's settings",
	"ButtonSettings": "PCGODOT editor settings",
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
	return host.has_node("VBoxContainer/TabBarPanel/TabBarRow/TabBar") and host.has_node("VBoxContainer/ScrollContainer/HBoxContainer/ButtonExpandGraph")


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
	if refs.graph_edit != null and not _is_editing_host_scene(refs):
		# the toolbar has its own strip above the canvas; the canvas's built-in menu stays hidden
		refs.graph_edit.show_menu = false
	connect_signals(refs)
	apply_styles(refs)
	apply_translations(refs)
	refs.host.set_meta(INITIALIZED_META, true)


static func connect_signals(refs: Refs) -> void:
	var host := refs.host
	if refs.tab_bar:
		if not refs.tab_bar.tab_changed.is_connected(host._on_tab_changed):
			refs.tab_bar.tab_changed.connect(host._on_tab_changed)
		if not refs.tab_bar.tab_close_pressed.is_connected(host._on_tab_close_pressed):
			refs.tab_bar.tab_close_pressed.connect(host._on_tab_close_pressed)
	_connect_pressed(refs, "ButtonOpenGraph", host._on_button_open_pressed)
	_connect_pressed(refs, "ButtonSave", host._on_button_save_pressed)
	_connect_pressed(refs, "ButtonBrowse", host._on_button_browse_pressed)
	_connect_pressed(refs, "ButtonReload", host._on_button_reload_pressed)
	_connect_pressed(refs, "ButtonAnalyze", host._on_button_analyze_pressed)
	_connect_pressed(refs, "ButtonRegenerate", host._on_button_regenerate_pressed)
	_connect_pressed(refs, "ButtonValidate", host._on_button_validate_pressed)
	_connect_pressed(refs, "ButtonArrange", host._on_button_arrange_pressed)
	_connect_toggled(refs, "ButtonMinimap", host._on_button_minimap_toggled)
	_connect_toggled(refs, "ButtonGrid", host._on_native_graph_grid_toggled)
	_connect_pressed(refs, "ButtonInputs", host._on_button_inputs_pressed)
	_connect_pressed(refs, "ButtonSettings", host._on_button_settings_pressed)
	_connect_toggled(refs, "ButtonDetails", host._on_button_details_toggled)
	_connect_toggled(refs, "AutoRegen", host._on_auto_regen_toggled)
	_connect_toggled(refs, "CheckColorNodes", host._on_color_nodes_toggled)
	_connect_pressed(refs, "ButtonExpandGraph", host._on_button_expand_graph_pressed)


static func _connect_pressed(refs: Refs, node_name: String, callback: Callable) -> void:
	var button := refs.toolbar_hbox.get_node_or_null(node_name) as BaseButton
	if button and not button.pressed.is_connected(callback):
		button.pressed.connect(callback)


static func _connect_toggled(refs: Refs, node_name: String, callback: Callable) -> void:
	var button := refs.toolbar_hbox.get_node_or_null(node_name) as BaseButton
	if button:
		button.toggle_mode = true
		if not button.toggled.is_connected(callback):
			button.toggled.connect(callback)


# ---------------------------------------------------------------- look

static func apply_styles(refs: Refs) -> void:
	if not refs.is_valid() or _is_editing_host_scene(refs):
		return
	var vbox := refs.host.get_node_or_null("VBoxContainer") as VBoxContainer
	if vbox == null:
		return
	vbox.add_theme_constant_override("separation", 0)
	var tabs := vbox.get_node_or_null("TabBarPanel") as Control
	if tabs:
		tabs.add_theme_stylebox_override("panel", LoomStyle.strip(6, 0, true))
	var toolbar := vbox.get_node_or_null("ScrollContainer") as ScrollContainer
	if toolbar:
		toolbar.visible = true
		toolbar.add_theme_stylebox_override("panel", LoomStyle.strip(6, 3, true))
	var analyze := refs.host.find_child("AnalyzePanelBackground", true, false) as PanelContainer
	if analyze:
		# the Data Inspector under the canvas: the chrome colour, a hairline along its top edge
		analyze.add_theme_stylebox_override("panel", LoomStyle.strip(0, 0, false))
		var margins := analyze.get_node_or_null("MarginContainer") as MarginContainer
		if margins:
			for side in ["left", "right"]:
				margins.add_theme_constant_override("margin_" + side, LoomStyle.px(6))
			margins.add_theme_constant_override("margin_top", LoomStyle.px(4))
			margins.add_theme_constant_override("margin_bottom", 0)
	var status := vbox.get_node_or_null("StatusPanel") as Control
	if status:
		status.add_theme_stylebox_override("panel", LoomStyle.strip(8, 3, false))
	var status_label := refs.host.find_child("LoomStatusLabel", true, false) as Label
	if status_label:
		status_label.add_theme_color_override("font_color", LoomStyle.MUTED)
		# a long status line is cut short, it must not make the editor wider than its window
		status_label.clip_text = true
		status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		status_label.add_theme_font_size_override("font_size", LoomStyle.px(12))
	refs.toolbar_hbox.add_theme_constant_override("separation", LoomStyle.px(2))
	refs.toolbar_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refs.toolbar_hbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for child in refs.toolbar_hbox.get_children():
		if child is VSeparator:
			LoomStyle.style_separator(child as VSeparator)
			continue
		var button := child as Button
		if button == null or button is CheckBox or not TOOLBAR.has(String(button.name)):
			continue
		LoomStyle.style_tool(button)
		button.icon = LoomIcons.get_icon(TOOLBAR[String(button.name)][0])
	var generate := refs.toolbar_hbox.get_node_or_null("ButtonRegenerate") as Button
	if generate:
		# the one action that stands out, as Schematic's Play: its icon in the accent colour, its label bright
		generate.add_theme_color_override("font_color", LoomStyle.TEXT)
		generate.add_theme_color_override("icon_normal_color", LoomStyle.ACCENT)
		generate.add_theme_color_override("icon_hover_color", LoomStyle.ACCENT.lightened(0.2))


static func apply_translations(refs: Refs) -> void:
	if not refs.is_valid():
		return
	LoomI18n.reload_locale_files()
	for node_name in TOOLBAR:
		var button := refs.toolbar_hbox.get_node_or_null(String(node_name)) as Button
		if button == null:
			continue
		var label := String(TOOLBAR[node_name][1])
		button.text = LoomI18n.t(label) if not label.is_empty() else ""
		if TOOLTIPS.has(node_name):
			button.tooltip_text = LoomI18n.t(String(TOOLTIPS[node_name]))
	var color_nodes := refs.toolbar_hbox.get_node_or_null("CheckColorNodes") as Button
	if color_nodes:
		color_nodes.text = LoomI18n.t("Color Nodes")
	# (the floating button's tooltip says whether the editor floats: LoomEditor.update_float_button)
	if refs.host.has_method("update_float_button"):
		refs.host.update_float_button()
