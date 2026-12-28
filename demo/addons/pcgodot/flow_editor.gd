@tool
extends Control
class_name LoomEditor
## The PCG graph dock: a GraphEdit canvas showing one graph resource at a time
## (one tab per open graph), with the toolbar, the inline Data Inspector and the
## status line around it.
##
## This script owns the state other code reads (the open resource, the canvas,
## the node registry snapshot, the wire index, the regen flags) and the public
## methods node scripts, widgets, the plugin and tests call, and delegates the
## work to one helper per concern in [code]editor/[/code] (each holds a
## reference back to this dock):
## wires (connections and their index), evaluation (preview runs), input (mouse,
## keys, hotkeys), menus (context menus, add-node popup), nodes (node types,
## adding nodes, graph parameters), frames (comment frames), history (snapshots,
## undo steps, delete, moves), integrity (canvas / resource repair), collapse
## (collapse to subgraph), inspection (Godot's inspector, Data Inspector), tabs
## (open graphs, files, saving, reloading), variables (Set / Get Variable nodes),
## loading (the loading overlay), viewport (3D viewport focus, debug world) and
## validation (the Validate button and its list of problems).

const _Wires := preload("res://addons/pcgodot/editor/loom_editor_wires.gd")
const _Evaluation := preload("res://addons/pcgodot/editor/loom_editor_evaluation.gd")
const _Input := preload("res://addons/pcgodot/editor/loom_editor_input.gd")
const _Menus := preload("res://addons/pcgodot/editor/loom_editor_menus.gd")
const _Nodes := preload("res://addons/pcgodot/editor/loom_editor_nodes.gd")
const _Frames := preload("res://addons/pcgodot/editor/loom_editor_frames.gd")
const _History := preload("res://addons/pcgodot/editor/loom_editor_history.gd")
const _Integrity := preload("res://addons/pcgodot/editor/loom_editor_integrity.gd")
const _Collapse := preload("res://addons/pcgodot/editor/loom_editor_collapse.gd")
const _Inspection := preload("res://addons/pcgodot/editor/loom_editor_inspection.gd")
const _Tabs := preload("res://addons/pcgodot/editor/loom_editor_tabs.gd")
const _Variables := preload("res://addons/pcgodot/editor/loom_editor_variables.gd")
const _Loading := preload("res://addons/pcgodot/editor/loom_editor_loading.gd")
const _Viewport := preload("res://addons/pcgodot/editor/loom_editor_viewport.gd")
const _Validation := preload("res://addons/pcgodot/editor/loom_editor_validation.gd")

## Widget used for every node unless the node's element provides widget_script().
const NODE_WIDGET_SCRIPT := preload("res://addons/pcgodot/executor/flow_node_widget.gd")
const directory_path := LoomNodeRegistry.DEFAULT_NODE_DIRECTORY
const FAST_GRAPH_LOAD_NODE_THRESHOLD := 24
const EDITOR_SETTING_AUTO_REGEN := "addons/pcgodot/auto_generate"
const EDITOR_SETTING_NATIVE_GRAPH_GRID := "addons/pcgodot/use_native_graph_grid"
const EDITOR_SETTING_HIDE_INSPECTOR_TITLE := "addons/pcgodot/hide_inspector_title"
const EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS := "addons/pcgodot/hide_resource_builtin_rows"
const EDITOR_SETTING_TRACK_EXTERNAL_EDITS := "addons/pcgodot/track_external_edits"
const EDITOR_SETTING_DETAILS_PANEL := "addons/pcgodot/details_panel"
const IDM_PROMOTE_TO_PARAMETER : int = 100
const IDM_COLLAPSE_TO_SUBGRAPH : int = 200
const IDM_FRAME_ADD_SELECTED_NODES : int = 300
const IDM_FRAME_REMOVE_SELECTED_NODES : int = 301
## Edits are written to the resource this long after the last one.
const SAVE_DEBOUNCE_SECONDS := 0.35
const EDITOR_DYNAMIC_UI_META := &"flow_editor_dynamic_ui"
const VARIABLE_LINK_FLASH_UP_SEC := 0.1
const VARIABLE_LINK_FLASH_DOWN_SEC := 0.1
const VARIABLE_LINK_FLASH_COUNT := 2
const EDITOR_TRANSLATION_DOMAIN := &"godot.editor"
## Wider numeric slot types that connect like their narrow family; see connection_type_family().
const _WIDE_TYPE_FAMILY := {
	LoomData.DataType.Int64: LoomData.DataType.Int,
	LoomData.DataType.Double: LoomData.DataType.Float,
}

# --- the graph being edited -----------------------------------------------------
var current_resource: LoomGraphResource
## The component whose graph is shown, when it was opened from one.
var resource_owner : LoomGraphNode3D
var ctx := _new_preview_context()
var save_pending := false
var save_pending_delay := 0.0
## Counter behind getNewName(); saved with the graph.
var new_name_counter : int = 0

# --- preview runs (see loom_editor_evaluation.gd) --------------------------------
var regen_pending := false
var regen_running := false
var regen_requested_while_running := false
var regen_run_id := 0
var auto_regen := true
## Print per-node timings after the next run (the Regenerate button).
var dump_performance := false
## Wire glow after a run: fades from 1 to 0 on the nodes that ran.
var active_intensity = 0.0
var active_nodes = []
var data_inspector_refresh_pending := false

# --- canvas -------------------------------------------------------------------------
@onready var gedit : GraphEdit = %GraphEdit
@onready var data_inspector : Control = %InlineDataInspector
@onready var info : Label = %LoomStatusLabel
@onready var open_graph_button: Button = $VBoxContainer/ScrollContainer/HBoxContainer/ButtonOpenGraph
@onready var tab_bar: TabBar = $VBoxContainer/TabBarPanel/TabBarRow/TabBar
@onready var expand_graph_button: Button = $VBoxContainer/ScrollContainer/HBoxContainer/ButtonExpandGraph
@onready var toolbar_hbox: HBoxContainer = $VBoxContainer/ScrollContainer/HBoxContainer
@onready var analyze_panel: Control = %InlineAnalyzePanel
## The Details panel beside the canvas: the selected node's settings.
@onready var details_panel: LoomDetailsPanel = %DetailsPanel
## Node name -> widget, for every node on the canvas.
var gedit_nodes_by_name = {}
## [to_node, to_port] -> [[from_node, from_port], ...]: the drawn wires, by input port.
var input_sources := {}
var ui_scale = 1.0
## Frame padding around the nodes a comment frame wraps.
var comment_padding = Vector2( 40, 40 )
var retired_graph_frame_counter := 0
var status_counts_dirty := true
var status_nodes_count := 0
var status_wires_count := 0

# --- adding nodes ---------------------------------------------------------------------
## Template name -> meta_node dictionary of every registered node script.
var node_types = { }
var node_registry_version := -1
## Where the next added node goes (canvas-local position of the click / drop).
var local_drop_position : Vector2 = Vector2(0,0)
## Set while a wire dragged out of a port waits for the add-node popup: the
## picked node gets wired to that port.
var auto_connect_from_node : String
var auto_connect_from_port : int
var auto_connect_to_node : String
var auto_connect_to_port : int
var search_add_node_popup: LoomAddNodePopup
var search_popup_selection_committed := false
## The parameter input row under the mouse (right-click offers "Promote To Parameter").
var popup_on_over_input = null

# --- undo -----------------------------------------------------------------------------
var undo_redo: EditorUndoRedoManager
## {name, before, after} of the last snapshot action recorded by
## record_undo_action (also without an undo manager, for headless tests): its
## do and undo methods are load_graph_state(after) and load_graph_state(before).
var last_recorded_undo_action : Dictionary = {}
var drag_start_snapshot : Dictionary = {}
var suppress_next_editor_scene_changed := false

# --- inspection -------------------------------------------------------------------------
var _chrome_refs: LoomEditorChrome.Refs
## The PCGODOT EditorPlugin, set by it when it makes the dock (null in tests).
var host_plugin: EditorPlugin = null
var inspected_node : Node
var native_inspector_target: Object
var editor_settings_proxy: LoomEditorSettingsProxy
var make_inspector_visible : Callable
var current_analyzed_node: LoomNodeWidget

# --- editor settings ------------------------------------------------------------------
var use_native_graph_grid := true
var color_nodes : bool = true
var hide_inspector_title : bool = false
var hide_resource_builtin_rows : bool = true
var details_panel_shown : bool = true
var track_external_edits : bool = true

# --- tabs and files -----------------------------------------------------------------------
var open_tabs: Array[Dictionary] = []
var active_tab_index: int = -1
var graph_reload_in_progress := false

var _wires: _Wires
var _evaluation: _Evaluation
var _input_handler: _Input
var _menus: _Menus
var _nodes: _Nodes
var _frames: _Frames
var _history: _History
var _integrity: _Integrity
var _collapse: _Collapse
var _inspection: _Inspection
var _tabs: _Tabs
var _variables: _Variables
var _loading: _Loading
var _viewport: _Viewport
var _validation: _Validation


# --- Lifecycle -----------------------------------------------------------------------------


func _init() -> void:
	_wires = _Wires.new(self)
	_evaluation = _Evaluation.new(self)
	_input_handler = _Input.new(self)
	_menus = _Menus.new(self)
	_nodes = _Nodes.new(self)
	_frames = _Frames.new(self)
	_history = _History.new(self)
	_integrity = _Integrity.new(self)
	_collapse = _Collapse.new(self)
	_inspection = _Inspection.new(self)
	_tabs = _Tabs.new(self)
	_variables = _Variables.new(self)
	_loading = _Loading.new(self)
	_viewport = _Viewport.new(self)
	_validation = _Validation.new(self)


func _ready():
	_configure_canvas()
	# The dock only runs inside the editor; tests instantiate it headless and
	# drive it directly.
	if not Engine.is_editor_hint():
		return
	_load_editor_settings()
	# Node widgets are laid out at twice the size on high-DPI screens.
	ui_scale = 2.0 if DisplayServer.screen_get_dpi() > 150 else 1.0
	data_inspector.set_flow_editor(self)
	scanAvailableNodes()
	_chrome_refs = LoomEditorChrome.Refs.new()
	_chrome_refs.host = self
	_chrome_refs.tab_bar = tab_bar
	_chrome_refs.toolbar_hbox = toolbar_hbox
	_chrome_refs.graph_edit = gedit
	_chrome_refs.open_graph_button = open_graph_button
	_chrome_refs.expand_graph_button = expand_graph_button
	LoomEditorChrome.setup(_chrome_refs)
	_sync_minimap_button()
	update_float_button()
	if has_meta(EDITOR_DYNAMIC_UI_META):
		_refresh_dynamic_editor_ui()
	else:
		_create_dynamic_editor_ui()
		set_meta(EDITOR_DYNAMIC_UI_META, true)
	_sync_hidden_toggle(&"AutoRegen", auto_regen)
	_sync_hidden_toggle(&"CheckColorNodes", color_nodes)
	_connect_once(gedit.begin_node_move, _on_graph_edit_begin_node_move)
	_connect_once(gedit.end_node_move, _on_graph_edit_end_node_move)
	_connect_native_inspector()
	details_panel.editor = self
	_connect_once(details_panel.property_edited, _on_details_property_edited)
	_connect_once(gedit.node_deselected, _on_graph_edit_node_deselected)
	set_details_panel_visible(details_panel_shown)
	_finish_editor_ready.call_deferred()


## The canvas look and the GraphEdit signals this dock handles (wired here, not
## in the scene file, so the list lives next to the handlers).
func _configure_canvas() -> void:
	gedit.add_theme_color_override(&"activity", Color(1, 0.2, 0.2))
	gedit.connection_lines_thickness = 2.0
	gedit.minimap_enabled = false
	gedit.show_zoom_buttons = false
	gedit.show_grid_buttons = false
	_connect_once(gedit.connection_request, _on_graph_edit_connection_request)
	_connect_once(gedit.disconnection_request, _on_graph_edit_disconnection_request)
	_connect_once(gedit.connection_to_empty, _on_graph_edit_connection_to_empty)
	_connect_once(gedit.connection_from_empty, _on_graph_edit_connection_from_empty)
	_connect_once(gedit.copy_nodes_request, _on_graph_edit_copy_nodes_request)
	_connect_once(gedit.cut_nodes_request, _on_graph_edit_cut_nodes_request)
	_connect_once(gedit.paste_nodes_request, _on_graph_edit_paste_nodes_request)
	_connect_once(gedit.duplicate_nodes_request, _on_graph_edit_duplicate_nodes_request)
	_connect_once(gedit.delete_nodes_request, _on_graph_edit_delete_nodes_request)
	_connect_once(gedit.gui_input, _on_graph_edit_gui_input)
	_connect_once(gedit.node_selected, _on_graph_edit_node_selected)
	_connect_once(gedit.popup_request, _on_graph_edit_popup_request)


static func _connect_once(event: Signal, handler: Callable) -> void:
	if not event.is_connected(handler):
		event.connect(handler)


## The Auto Generate toggle and the hidden Color Nodes box mirror their settings.
func _sync_hidden_toggle(box_name: StringName, pressed: bool) -> void:
	if toolbar_hbox == null:
		return
	var box := toolbar_hbox.get_node_or_null(NodePath(box_name)) as BaseButton
	if box:
		box.button_pressed = pressed


## Back in the tree after a move (into its own window or back to the bottom panel): reconnects what
## _exit_tree let go. The first time, _ready does all of it.
func _enter_tree() -> void:
	if not Engine.is_editor_hint() or _chrome_refs == null:
		return
	_connect_native_inspector()
	LoomEditorChrome.setup(_chrome_refs)
	if not has_meta(EDITOR_DYNAMIC_UI_META):
		_refresh_dynamic_editor_ui()
		set_meta(EDITOR_DYNAMIC_UI_META, true)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		return
	_disconnect_native_inspector()
	LoomEditorChrome.clear_initialized(self)
	if has_meta(EDITOR_DYNAMIC_UI_META):
		remove_meta(EDITOR_DYNAMIC_UI_META)


func _finish_editor_ready() -> void:
	if not is_inside_tree():
		return
	_apply_bottom_dock_layout()
	LoomEditorChrome.apply_translations(_chrome_refs)
	_sync_tab_bar_from_open_tabs()
	ensureCurrentResource()
	_sync_tab_bar_from_open_tabs()
	LoomEditorChrome.apply_translations(_chrome_refs)
	update_status_bar()


## Fills the bottom panel (the dock's own anchors are reset when it is docked).
func _apply_bottom_dock_layout() -> void:
	if not Engine.is_editor_hint():
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_mode = 1
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := $VBoxContainer as Control
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_inside_tree() and _chrome_refs != null:
		LoomEditorChrome.apply_translations(_chrome_refs)
		_refresh_node_translations()
		if data_inspector and data_inspector.has_method("refresh_localized_text"):
			data_inspector.refresh_localized_text()
		if gedit and info:
			update_status_bar()
	elif what == NOTIFICATION_THEME_CHANGED and is_inside_tree() and _chrome_refs != null:
		LoomEditorChrome.apply_styles(_chrome_refs)
	elif what == NOTIFICATION_RESIZED and Engine.is_editor_hint():
		_apply_bottom_dock_layout()


func _process(delta: float) -> void:
	if node_registry_version != LoomNodeRegistry.get_version():
		_on_node_registry_changed()
	_update_graph_loading_animation(delta)
	if not current_resource:
		return
	if save_pending:
		save_pending_delay -= delta
		if save_pending_delay <= 0.0:
			saveResource()
	# regen_pending is also raised by plugin.gd when the undo history changes.
	_evaluation.tick()


func _create_dynamic_editor_ui() -> void:
	_ensure_search_add_node_popup()
	_setup_graph_loading_overlay()


func _refresh_dynamic_editor_ui() -> void:
	if search_add_node_popup == null or not is_instance_valid(search_add_node_popup):
		_ensure_search_add_node_popup()


## The editor's single evaluation context. Marked as a preview, so an owner-less
## graph (opened on its own, not from a LoomGraphNode3D) stays quiet about
## missing inputs; see LoomNodeBase.is_ownerless_preview.
static func _new_preview_context() -> LoomData.EvaluationContext:
	var preview_ctx := LoomData.EvaluationContext.new()
	preview_ctx.preview = true
	return preview_ctx


## Where this dock records its undo steps: the edited scene, or the graph
## resource when no scene is open.
func _undo_context() -> Object:
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	return scene_root if scene_root != null else current_resource


func _analyze_panel_shown() -> bool:
	return data_inspector != null and analyze_panel != null and analyze_panel.visible


# --- Open graphs, tabs and files (loom_editor_tabs.gd) -------------------------------------


## The graph being edited; an untitled one is opened when there is none.
func ensureCurrentResource() -> LoomGraphResource:
	return _tabs.ensureCurrentResource()


## Shows [param new_resource] (opened from [param new_resource_owner], or null): switches
## to its tab or opens a new one. A null resource only saves the current graph.
func setResourceToEdit( new_resource : LoomGraphResource, new_resource_owner : LoomGraphNode3D ):
	_tabs.setResourceToEdit(new_resource, new_resource_owner)


func _switch_to_tab(index: int, new_owner = null):
	_tabs._switch_to_tab(index, new_owner)


func _on_tab_changed(index: int):
	_tabs._on_tab_changed(index)


func _on_tab_close_pressed(index: int):
	_tabs._on_tab_close_pressed(index)


func _sync_tab_bar_from_open_tabs() -> void:
	_tabs._sync_tab_bar_from_open_tabs()


func _is_tab_dirty(index: int) -> bool:
	return _tabs._is_tab_dirty(index)


func _set_current_graph_dirty(dirty: bool) -> void:
	_tabs._set_current_graph_dirty(dirty)


func _on_button_open_pressed():
	_tabs._on_button_open_pressed()


func _open_graph_file_with_loading(path: String) -> void:
	await _tabs._open_graph_file_with_loading(path)


func _set_resource_to_edit_with_loading(new_resource: LoomGraphResource, new_resource_owner: LoomGraphNode3D) -> void:
	await _tabs._set_resource_to_edit_with_loading(new_resource, new_resource_owner)


## Reloads a LoomGraphResource from disk if it has a valid path, bypassing cache.
## Returns the refreshed resource, or the original if it has no path (unsaved)
## or is a sub-resource embedded in a scene ("<scene>::<id>"): such a path has
## no file of its own (ResourceLoader.exists accepts it while the scene is
## cached, but load() fails), and the scene owns its state.
func _reload_resource_from_disk(res: LoomGraphResource) -> LoomGraphResource:
	return _tabs._reload_resource_from_disk(res)


## Called by plugin.gd when EditorFileSystem detects files changed on disk.
## Reloads open graph tabs when [member track_external_edits] is enabled.
func _on_filesystem_changed():
	_tabs._on_filesystem_changed()


func _on_node_registry_changed() -> void:
	_tabs._on_node_registry_changed()


func _on_button_reload_pressed() -> void:
	await _tabs._on_button_reload_pressed()


func _on_button_save_pressed() -> void:
	_tabs._on_button_save_pressed()


func _on_button_browse_pressed() -> void:
	_tabs._on_button_browse_pressed()


func saveResource():
	LoomNodeIO.saveToResource( self )
	save_pending = false
	save_pending_delay = 0.0


func queueSave():
	_set_current_graph_dirty(true)
	save_pending = true
	save_pending_delay = SAVE_DEBOUNCE_SECONDS


# --- Loading overlay (loom_editor_loading.gd) ----------------------------------------------


func _setup_graph_loading_overlay() -> void:
	_loading._setup_graph_loading_overlay()


## Shows the loading overlay with [param message] at [param value] percent.
func _set_graph_loading_progress(message: String, value: float) -> void:
	_loading._set_graph_loading_progress(message, value)


## Small graphs load in one go; larger ones show the loading overlay.
func _should_use_fast_graph_load(resource: LoomGraphResource) -> bool:
	return _loading._should_use_fast_graph_load(resource)


func _hide_graph_loading() -> void:
	_loading._hide_graph_loading()


func _update_graph_loading_animation(delta: float) -> void:
	_loading._update_graph_loading_animation(delta)


# --- Node types (loom_editor_nodes.gd) -----------------------------------------------------


## Registers (or refreshes) the node script [param file_name] under [param node_type_name].
func registerNodeType(node_type_name: String, file_name: String, base_directory: String = directory_path, force_reload: bool = false):
	_nodes.register(node_type_name, file_name, base_directory, force_reload)


func registerInputNodeType( input ):
	registerNodeType("input_%s" % input.name, "input.gd")


func registerOutputNodeType( output ):
	registerNodeType("output_%s" % output.name, "output.gd")


func ensureNodeTypeRegistered(node_template: String) -> bool:
	return _nodes.ensure_registered(node_template)


func normalizeDynamicNodeTemplate(node: LoomNodeWidget) -> void:
	if node == null or node.settings == null or not ("name" in node.settings):
		return
	var param_name := str(node.settings.name)
	if param_name.is_empty():
		return
	var canonical_template := ""
	if node.node_template.begins_with("input_"):
		canonical_template = "input_%s" % param_name
	elif node.node_template.begins_with("output_"):
		canonical_template = "output_%s" % param_name
	if canonical_template.is_empty() or canonical_template == node.node_template:
		return
	ensureNodeTypeRegistered(canonical_template)
	node.node_template = canonical_template


func scanAvailableNodesIfNeeded(force: bool = false) -> void:
	var registry_version := LoomNodeRegistry.get_version()
	if not force and node_registry_version == registry_version and not node_types.is_empty():
		_register_graph_dynamic_node_types()
		return
	scanAvailableNodes()


## Registers every node script found in the registered node directories. A
## scan of an unchanged registry only refreshes the graph's input/output types.
func scanAvailableNodes(force: bool = false):
	if not force and not node_types.is_empty() and node_registry_version == LoomNodeRegistry.get_version():
		_nodes.register_graph_parameters()
		return
	_nodes.scan_all(force)


func _register_graph_dynamic_node_types() -> void:
	_nodes.register_graph_parameters()


# --- Canvas queries ------------------------------------------------------------------------


## Every node widget on the canvas, in canvas order.
func getAllNodes() -> Array[ LoomNodeWidget ]:
	var nodes: Array[LoomNodeWidget] = []
	for child in gedit.get_children():
		if child is LoomNodeWidget:
			nodes.append(child)
	return nodes


func getSelectedNodes() -> Array[GraphNode]:
	var selected: Array[GraphNode] = []
	for element in _history.live_elements():
		if element is GraphNode and element.selected:
			selected.append(element)
	return selected


func getSelectedFrames() -> Array[GraphFrame]:
	return _frames.live_frames().filter(func(frame: GraphFrame) -> bool: return frame.selected)


func _get_selected_graph_element_names() -> Array:
	return _history.selected_names()


func _clear_graph_selection():
	_history.select_only([])


func _restore_graph_selection(selected_names: Array):
	_history.select_only(selected_names)


## Whether a node named [param node_name] is on the canvas.
func _has_graph_node(node_name: StringName) -> bool:
	if String(node_name).is_empty():
		return false
	var node := gedit.get_node_or_null(NodePath(node_name)) as GraphNode
	return node != null and node.get_parent() == gedit


func _rebuild_gedit_nodes_by_name() -> void:
	gedit_nodes_by_name.clear()
	for element in _history.live_elements():
		if element is GraphNode:
			gedit_nodes_by_name[element.name] = element


func _resource_paste_offset() -> Vector2:
	if current_resource == null or current_resource.data.is_empty():
		return Vector2.ZERO
	return LoomNodeIO._parse_vector2(current_resource.data.get("min_pos", Vector2.ZERO))


## The canvas rectangle covering [param nodes] (empty Rect2 for none).
func getRectOfNodes( nodes : Array[GraphNode] ):
	var bounds := Rect2()
	for i in nodes.size():
		var rect := Rect2(nodes[i].position_offset, nodes[i].size)
		bounds = rect if i == 0 else bounds.merge(rect)
	return bounds


## Canvas-local (GraphEdit) position -> graph position.
func localToGraphCoords( local_coords : Vector2 ):
	return (local_coords + gedit.scroll_offset) / gedit.zoom


## A fresh node name: id_<counter>_<suffix>.
func getNewName( suffix : String ):
	new_name_counter += 1
	return "id_%04d_%s" % [new_name_counter, suffix]


func _set_new_name_counter(value: int):
	new_name_counter = value
	if current_resource:
		current_resource.new_name_counter = value


func _is_multi_port_flow_node(node: LoomNodeWidget) -> bool:
	return node != null and node.element != null and node.element.has_method("is_multi_port") and node.element.is_multi_port()


# --- Adding nodes and graph parameters (loom_editor_nodes.gd, loom_editor_menus.gd) --------


## Adds a node of [param node_template] as one undo step, selected, wired to a
## dropped wire's port when there is one.
func addNode( node_template, settings = null ):
	return _nodes.add_with_undo(node_template, settings)


## Builds a node of [param node_template] named [param node_name] at the drop
## position and puts it on the canvas, without an undo step. Returns null (with
## an error) when the template is unknown.
func addNodeFromTemplate( node_template, node_name : String, settings = null, initialize := true ):
	return _nodes.build(node_template, node_name, settings, initialize)


func _get_added_node_undo_data(node: LoomNodeWidget) -> Dictionary:
	return _nodes.describe_added(node)


## Redo target of "Add Node".
func _restore_added_node(node_data: Dictionary, connections: Array, selected_names: Array, restored_name_counter: int):
	_nodes.restore_added(node_data, connections, selected_names, restored_name_counter)


## Undo target of "Add Node".
func _remove_added_node(node_name: StringName, selected_names: Array, restored_name_counter: int, had_connections := false):
	_nodes.remove_added(node_name, selected_names, restored_name_counter, had_connections)


## Splices a reroute node into [param conn] at [param local_position] (one undo step).
func insertRerouteOnConnection(conn: Dictionary, local_position: Vector2) -> LoomNodeWidget:
	return _nodes.insert_reroute(conn, local_position)


func _has_input_node_named(uname: String) -> bool:
	return _nodes.has_parameter_node_named(uname, true)


func _has_output_node_named(uname: String) -> bool:
	return _nodes.has_parameter_node_named(uname, false)


func _sync_graph_parameters_for_node_template(node_template: String):
	if _Nodes.is_input_template(node_template):
		syncGraphParameters()
	elif _Nodes.is_output_template(node_template):
		syncGraphOutputs()


## Declares a new graph input parameter.
func registerAsParameter( name : String, data_type : LoomData.DataType ):
	_nodes.declare_input(name, data_type)


## Makes the graph's in_params match the Input nodes on the canvas.
func syncGraphParameters():
	_nodes.sync_parameters(true)


## Makes the graph's out_params match the Output nodes on the canvas.
func syncGraphOutputs():
	_nodes.sync_parameters(false)


func _on_in_params_changed():
	if current_resource:
		_nodes.register_graph_parameters()
		if native_inspector_target == current_resource:
			_inspect_in_native(current_resource)


## Adds an Input node for graph input [param id] (index into in_params).
func _on_inputs_menu_id_pressed(id: int):
	return _nodes.add_parameter_node(id, true)


## Adds an Output node for graph output [param id] (index into out_params).
func _on_outputs_menu_id_pressed(id: int):
	return _nodes.add_parameter_node(id, false)


func _on_in_popup_menu_pressed( id: int, row : LoomPortRow ) -> void:
	if id == IDM_PROMOTE_TO_PARAMETER and row != null:
		_nodes.promote_to_parameter(row)


## Remembers the parameter input row under the mouse (null when it leaves), for
## the "Promote To Parameter" menu.
func setOnOverInParam( row ):
	popup_on_over_input = row


## Hooks the parameter input rows of [param node] to setOnOverInParam (once).
func refreshSignalsInputArgs( node ):
	var rows: Array = node.get_children().filter(func(child: Node) -> bool:
		return child is LoomPortRow and child.is_parameter())
	for row in rows:
		if row.input_hover_started.get_connections().is_empty():
			row.input_hover_started.connect(setOnOverInParam.bind(row))
		if row.input_hover_ended.get_connections().is_empty():
			row.input_hover_ended.connect(setOnOverInParam.bind(null))


func _on_graph_edit_popup_request(at_position):
	if _input_handler.consume_popup_suppression():
		return
	_open_graph_context_menu(at_position)


## The context menu for a click at [param at_position] (canvas-local): promote
## a hovered parameter input, edit the comment frame under the click, or add a node.
func _open_graph_context_menu(at_position: Vector2):
	_menus.open_at(at_position)


func openAddMenu():
	var pos = get_local_mouse_position()
	_open_graph_context_menu( pos )


func _ensure_search_add_node_popup() -> void:
	_menus.ensure_add_node_popup()


func create_node_network(net_description: Dictionary) -> Dictionary:
	var created_nodes := {}

	# Create and configure nodes
	if net_description.has("nodes"):
		for n_desc in net_description["nodes"]:
			var template = n_desc.get("template", "")
			var name_key = n_desc.get("name_key", "")
			var settings_dict = n_desc.get("settings", {})
			var pos = n_desc.get("position", Vector2.ZERO)

			var node = addNode(template)
			if node:
				if name_key != "":
					created_nodes[name_key] = node
				node.position_offset = pos

				# Set settings
				for key in settings_dict:
					node.settings.set(key, settings_dict[key])
				node.settings.notify_property_list_changed()
				node.refreshFromSettings()

	# Connect nodes
	if net_description.has("links"):
		for link_desc in net_description["links"]:
			var from_key = link_desc.get("from", "")
			var from_port = link_desc.get("from_port", 0)
			var to_key = link_desc.get("to", "")
			var to_port = link_desc.get("to_port", 0)

			var from_node = created_nodes.get(from_key, null)
			var to_node = created_nodes.get(to_key, null)
			if from_node and to_node:
				if canConnect(from_node, from_port, to_node, to_port):
					connect_nodes(from_node.name, from_port, to_node.name, to_port)

	queueSave()
	queueRegen()
	return created_nodes


## Moves the selected nodes into a new subgraph resource and replaces them
## with a Subgraph node (one undo step); see loom_editor_collapse.gd.
func collapse_selected_to_subgraph():
	_collapse.collapse()


# --- Wires (loom_editor_wires.gd) ----------------------------------------------------------


## Draws a wire between two nodes on the canvas (no undo step); its consumer
## is marked dirty. Ignored when either node is missing.
func connect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.link(from_node, from_port, to_node, to_port)


## Removes a wire (no undo step); its consumer is marked dirty.
func disconnect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.unlink(from_node, from_port, to_node, to_port)


## Whether a hand-drawn wire from [param src]:[param src_port] to
## [param dst]:[param dst_port] is allowed (ports exist, types compatible).
## Pushes a warning saying why when it is not.
func canConnect( src : LoomNodeWidget, src_port : int, dst : LoomNodeWidget, dst_port : int ):
	return _wires.can_connect(src, src_port, dst, dst_port)


## Slot type used to decide whether two typed ports connect: Int64 counts as
## Int and Double as Float (node settings are GDScript int / float, so their
## parameter ports are typed Int / Float, and an Int64 or Double graph input
## feeds them as is). Every other type only matches itself.
static func connection_type_family( slot_type : int ) -> int:
	return _WIDE_TYPE_FAMILY.get(slot_type, slot_type)


## [code][[from_node, from_port], ...][/code] wired into the input port.
func get_connected_sources(to_node: StringName, to_port: int) -> Array:
	return _wires.sources_of(to_node, to_port)


func is_node_port_connected( to_node: StringName, to_port: int ) -> bool:
	return not _wires.sources_of(to_node, to_port).is_empty()


## Undo/redo target of wire edits: removes, then adds, the described wires.
func apply_connections_change(conns_to_remove: Array, conns_to_add: Array):
	_wires.apply_change(conns_to_remove, conns_to_add)


func _on_graph_edit_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.request_connection(from_node, from_port, to_node, to_port)


func _on_graph_edit_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.request_disconnection(from_node, from_port, to_node, to_port)


## A wire dragged out of an output and dropped on empty canvas: the add-node
## popup opens there, listing nodes with a matching input, and the picked node
## gets wired to that output.
func _on_graph_edit_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	_offer_nodes_for_wire_drag(from_node, from_port, "", 0, release_position)


## The mirror case: a wire dragged out of an input.
func _on_graph_edit_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	_offer_nodes_for_wire_drag("", 0, to_node, to_port, release_position)


## Records which port the dropped wire belongs to (one side is empty) and opens
## the context menu where it was dropped.
func _offer_nodes_for_wire_drag(from_node: String, from_port: int, to_node: String, to_port: int, at: Vector2) -> void:
	auto_connect_from_node = from_node
	auto_connect_to_node = to_node
	if not from_node.is_empty():
		auto_connect_from_port = from_port
	if not to_node.is_empty():
		auto_connect_to_port = to_port
	local_drop_position = at
	_on_graph_edit_popup_request(at)


# --- Deleting, snapshots and undo (loom_editor_history.gd) ---------------------------------


## Removes nodes from the canvas with their wires (no undo step).
func deleteNodes( nodes : Array[GraphNode] ):
	_history.delete_nodes(nodes)


func deleteFrames( frames : Array[GraphFrame] ):
	for frame in frames:
		_frames.retire(frame)
	if not frames.is_empty():
		_mark_status_counts_dirty()


func deleteGraphElementsAndRefresh( nodes : Array[GraphNode], frames : Array[GraphFrame] ):
	_history.delete_elements(nodes, frames)


## Deletes the selected nodes and frames as one undo step.
func deleteSelectedNodes():
	_history.delete_selection()


func _on_graph_edit_delete_nodes_request(node_names : Array):
	_history.delete_named(node_names)


## Empties the canvas (no undo step).
func clear_graph():
	_history.clear()


## The whole canvas as an undo state; see loom_editor_history.gd.
func get_graph_snapshot() -> Dictionary:
	return _history.snapshot()


func get_graph_element_positions() -> Dictionary:
	return _history.positions()


## Undo/redo target of snapshot actions: replaces the canvas with [param state].
func load_graph_state(state: Dictionary):
	_history.restore(state)


## Records an action already applied as one undo step that swaps the canvas
## between [param before_state] and its current state.
func record_undo_action(action_name: String, before_state: Dictionary):
	_history.record(action_name, before_state)


## Undo/redo target of "Move Nodes".
func set_nodes_positions(positions: Dictionary):
	_history.place(positions)


func _on_graph_edit_begin_node_move():
	_history.begin_move()


func _on_graph_edit_end_node_move():
	_history.end_move()


func _suppress_next_editor_scene_changed() -> void:
	suppress_next_editor_scene_changed = true
	call_deferred("_clear_editor_scene_changed_suppression")


func _clear_editor_scene_changed_suppression() -> void:
	suppress_next_editor_scene_changed = false


# Cut/Copy/Paste/Dupe
func _on_graph_edit_copy_nodes_request():
	LoomNodeIO.copySelectionToClipboard( self )


func _on_graph_edit_cut_nodes_request():
	_on_graph_edit_copy_nodes_request()
	deleteSelectedNodes()


## Pastes the clipboard's nodes as one "Paste Nodes" undo step. (Cut is a
## copy plus the "Delete Nodes" step.)
func _on_graph_edit_paste_nodes_request():
	pasteNodesWithUndo( DisplayServer.clipboard_get() )


## Pastes the graph payload [param text] (clipboard JSON) as one "Paste Nodes"
## undo step. Text that is not a graph payload is ignored.
func pasteNodesWithUndo( text : String ) -> void:
	var before := get_graph_snapshot()
	if LoomNodeIO.pasteNodesFromText( self, text ):
		record_undo_action( "Paste Nodes", before )


## Duplicates the selection as one "Duplicate Nodes" undo step.
func _on_graph_edit_duplicate_nodes_request():
	var before := get_graph_snapshot()
	if LoomNodeIO.duplicateSelecteddNodes( self ):
		record_undo_action( "Duplicate Nodes", before )


# --- Comment frames and canvas repair (loom_editor_frames.gd, loom_editor_integrity.gd) ----


## Adds a comment frame around the selected nodes (C).
func addComment():
	_frames.add_comment()


func get_comment_frame_at_graph_position(graph_position: Vector2) -> GraphFrame:
	return _frames.frame_at(graph_position)


func add_selected_nodes_to_comment_frame(frame: GraphFrame) -> int:
	return _frames.attach_selection(frame)


func remove_selected_nodes_from_comment_frame(frame: GraphFrame) -> int:
	return _frames.detach_selection(frame)


func _on_frame_context_menu_pressed(menu_id: int, frame: GraphFrame) -> void:
	_frames.on_menu(menu_id, frame)


func _is_retired_graph_frame(node: Node) -> bool:
	return _Frames.is_retired(node)


## Used by LoomNodeIO when it rebuilds frames: attaches a free-standing node.
func _attach_graph_node_to_frame_if_available(
	node_name: StringName,
	frame_name: StringName,
	attached_names: Dictionary
) -> bool:
	return _frames.attach_if_free(node_name, frame_name, attached_names)


func _collect_stale_frame_attachments() -> Array:
	return _frames.stale_attachments()


## Rebuilds the comment frames from the resource; returns how many it describes.
func resync_comment_frames_from_resource() -> int:
	return _frames.rebuild_from_resource()


func _detach_node_from_comment_frames(node_name: StringName) -> void:
	_frames.detach_node_everywhere(node_name)


func _retire_graph_frame(frame: GraphFrame) -> void:
	_frames.retire(frame)


## A read-only report of what repair_graph_integrity() would fix.
func audit_graph_health() -> Dictionary:
	return _integrity.health()


func _count_orphan_graph_connections() -> int:
	return _integrity.orphan_wires().size()


## Removes wires whose source or target node is gone; returns how many.
func prune_invalid_graph_connections() -> int:
	return _integrity.prune_orphans()


func ensure_missing_resource_nodes_loaded() -> int:
	return _integrity.restore_missing_nodes()


func ensure_resource_links_connected() -> int:
	return _integrity.restore_missing_wires()


## Brings the canvas in line with the resource before the user acts on it
## (called on clicks and selection).
func prepare_graph_for_interaction() -> void:
	_integrity.before_interaction()


## Restores nodes and wires the resource has and the canvas lacks, drops wires
## to missing nodes and rebuilds stale comment frames. Returns what it did.
func repair_graph_integrity() -> Dictionary:
	return _integrity.repair()


# --- Preview runs (loom_editor_evaluation.gd) ----------------------------------------------


## Asks for a preview run on the next frame, if auto-regenerate is on.
func queueRegen():
	_evaluation.request(false)


## Asks for a preview run on the next frame whatever the auto-regenerate setting.
func queueForcedRegen():
	_evaluation.request(true)


## Runs the dirty part of the graph now, before returning.
func evalGraph():
	_evaluation.run_now()


## Runs the dirty part of the graph spread over frames (what auto-regenerate uses).
func evalGraphAsync() -> void:
	await _evaluation.run_spread()


func markAllNodesAsDirty():
	_evaluation.mark_all_dirty()


## name -> runtime element for every node in the dock: what the editor's
## EvaluationContext.gedit_nodes_by_name holds.
func get_element_map() -> Dictionary:
	return _Evaluation.element_map(getAllNodes())


## Called by plugin.gd whenever the editor's undo history changes. Our own
## actions suppress the next call (they already queued what they need).
func onEditorSceneChanged():
	if suppress_next_editor_scene_changed:
		suppress_next_editor_scene_changed = false
		return
	_evaluation.on_scene_changed()


func _on_button_regenerate_pressed() -> void:
	_evaluation.regenerate_all()


# --- Validation (loom_editor_validation.gd) ------------------------------------------------


## Checks the open graph for wiring mistakes, lists them under the canvas and
## returns them (see [method LoomGraphValidator.validate]).
func validateGraph() -> Array[Dictionary]:
	return _validation.run()


func _on_button_validate_pressed() -> void:
	validateGraph()


# --- Input (loom_editor_input.gd) ----------------------------------------------------------


## Dock-wide hotkeys (D, A, Shift+A, T, E); see LoomEditorInput.handle_hotkey.
func _input(event: InputEvent):
	_input_handler.handle_hotkey(event)


func _on_graph_edit_gui_input(event):
	_input_handler.handle_canvas_input(event)


## A: inspect the hovered node's data, or the selection's.
func _hotkey_toggle_inspect():
	_input_handler.toggle_inspect()


## Zooms and scrolls the canvas so every node is visible (F / Home).
func _zoom_to_fit():
	_input_handler.zoom_to_fit()


# --- Inspection and status (loom_editor_inspection.gd) -------------------------------------


func _on_graph_edit_node_selected(node):
	_inspection.on_element_selected(node)


func _connect_native_inspector() -> void:
	_inspection.connect_inspector(true)


func _disconnect_native_inspector() -> void:
	_inspection.connect_inspector(false)


func _inspect_in_native(target: Object) -> void:
	_inspection.inspect(target)


func _inspect_graph_element(node: Node) -> void:
	_inspection.inspect_element(node)


func _on_native_inspector_property_edited(prop_name: String) -> void:
	_inspection.on_property_edited(prop_name)


func _on_details_property_edited(target: Object, prop_name: String) -> void:
	_inspection.on_target_property_edited(target, prop_name)


## Sets one setting of the node named [param node_name] (undo and redo of an
## edit made in the Details panel).
func apply_node_setting(node_name: String, prop_name: String, value) -> void:
	_inspection.apply_node_setting(node_name, prop_name, value)


func _on_graph_edit_node_deselected(_node) -> void:
	# (a click on another node deselects first: look again once the click is over)
	_inspection.on_selection_cleared.call_deferred()


func _on_button_details_toggled(toggled_on: bool) -> void:
	set_details_panel_visible(toggled_on)
	_save_editor_settings()


## Shows or hides the Details panel and keeps its toolbar button in step.
func set_details_panel_visible(shown: bool) -> void:
	details_panel_shown = shown
	if details_panel != null:
		details_panel.visible = shown
	var button := toolbar_hbox.get_node_or_null("ButtonDetails") as Button if toolbar_hbox != null else null
	if button != null and button.button_pressed != shown:
		button.set_pressed_no_signal(shown)


func _refresh_inspector_if_showing_nodes(nodes: Array):
	_inspection.refresh_if_showing(nodes)


func _refresh_graph_resource_parameter_edit(prop_name: String) -> bool:
	return _inspection.apply_parameter_edit(prop_name)


## Called by Input / Output node scripts after they edited the graph's parameters.
func notifyGraphParametersEdited(prop_name: String):
	_inspection.apply_parameter_edit(prop_name)


## Reacts to an edit of the inspected node's settings.
func onNodePropertyChanged( prop_name : String):
	_inspection.on_node_property_changed(prop_name)


## Shows [param node]'s data in the Data Inspector (closes it when it already does).
func analyzeNode(node: LoomNodeWidget):
	_inspection.analyze_node(node)


## Shows the selected node's data in the Data Inspector (A, Analyze button).
func analyzeSelection():
	_inspection.analyze_selection()


func _set_analyze_panel_visible(visible: bool):
	_inspection.set_panel_visible(visible)


func _on_button_analyze_pressed() -> void:
	analyzeSelection()


func _on_button_inputs_pressed():
	_inspection.show_graph_parameters()


func _show_editor_settings_panel():
	_inspection.show_editor_settings()


func _mark_status_counts_dirty() -> void:
	status_counts_dirty = true


func _refresh_status_counts() -> void:
	if not status_counts_dirty:
		return
	status_nodes_count = gedit.get_children().reduce(func(count: int, child: Node) -> int:
		return count + 1 if child is GraphNode else count, 0)
	status_wires_count = gedit.get_connection_list().size()
	status_counts_dirty = false


func update_status_bar(eval_msg: String = ""):
	_refresh_status_counts()

	var text_parts = []
	text_parts.append(LoomI18n.count(status_nodes_count, "nodes"))
	text_parts.append(LoomI18n.count(status_wires_count, "connections"))
	if eval_msg != "":
		text_parts.append(eval_msg)
	elif inspected_node and inspected_node is LoomNodeWidget and inspected_node.has_method("get_data_summary"):
		var summary = inspected_node.get_data_summary()
		if summary != "":
			text_parts.append(summary)
	elif current_resource:
		text_parts.append(LoomI18n.t("Ready"))

	var status_text := " · ".join(text_parts)
	if info.text != status_text:
		info.text = status_text


# --- Set / Get Variable nodes (loom_editor_variables.gd) -----------------------------------


func flash_linked_get_variable_nodes(set_node: LoomNodeWidget) -> void:
	_variables.flash_linked_get_variable_nodes(set_node)


func flash_linked_set_variable_nodes(get_node: LoomNodeWidget) -> void:
	_variables.flash_linked_set_variable_nodes(get_node)


func ensureSetVariableNameUnique(node: LoomNodeWidget, refresh_node := true) -> String:
	return _variables.ensureSetVariableNameUnique(node, refresh_node)


func getSetVariableDefinitions() -> Array[Dictionary]:
	return _variables.getSetVariableDefinitions()


func getSetVariableColor(variable_name: String) -> Color:
	return _variables.getSetVariableColor(variable_name)


func refreshVariableNodes() -> void:
	_variables.refreshVariableNodes()


# --- 3D viewport (loom_editor_viewport.gd) -------------------------------------------------


## Moves the 3D editor orbit pivot to [param world_position], keeping view
## direction and distance. Returns false outside the editor or for a non-finite point.
func focus_viewport_on_point(world_position: Vector3) -> bool:
	return _viewport.focus_viewport_on_point(world_position)


## The 3D node debug draws attach to: the graph's owner, else the edited scene.
func find_debug_world_node() -> Node3D:
	return _viewport.find_debug_world_node()


# --- Toolbar, settings and the floating panel ----------------------------------------------


func _on_button_expand_graph_pressed() -> void:
	_float_graph_panel()


func _on_button_settings_pressed() -> void:
	_show_editor_settings_panel()


func _on_button_arrange_pressed() -> void:
	if gedit == null:
		return
	gedit.arrange_nodes()


func _on_button_minimap_toggled(toggled_on: bool) -> void:
	if gedit == null:
		return
	gedit.minimap_enabled = toggled_on
	_sync_minimap_button()


func _sync_minimap_button() -> void:
	if toolbar_hbox == null or gedit == null:
		return
	var minimap_button := toolbar_hbox.get_node_or_null("ButtonMinimap") as Button
	if minimap_button and minimap_button.button_pressed != gedit.minimap_enabled:
		minimap_button.set_pressed_no_signal(gedit.minimap_enabled)


func _load_editor_settings():
	var editor_settings := EditorInterface.get_editor_settings()
	if not editor_settings:
		return
	if not editor_settings.has_setting(EDITOR_SETTING_AUTO_REGEN):
		editor_settings.set_setting(EDITOR_SETTING_AUTO_REGEN, auto_regen)
	editor_settings.add_property_info({
		"name": EDITOR_SETTING_AUTO_REGEN,
		"type": TYPE_BOOL,
	})
	if not editor_settings.has_setting(EDITOR_SETTING_NATIVE_GRAPH_GRID):
		editor_settings.set_setting(EDITOR_SETTING_NATIVE_GRAPH_GRID, use_native_graph_grid)
	editor_settings.add_property_info({
		"name": EDITOR_SETTING_NATIVE_GRAPH_GRID,
		"type": TYPE_BOOL,
	})
	if not editor_settings.has_setting(EDITOR_SETTING_HIDE_INSPECTOR_TITLE):
		editor_settings.set_setting(EDITOR_SETTING_HIDE_INSPECTOR_TITLE, hide_inspector_title)
	editor_settings.add_property_info({
		"name": EDITOR_SETTING_HIDE_INSPECTOR_TITLE,
		"type": TYPE_BOOL,
	})
	if not editor_settings.has_setting(EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS):
		editor_settings.set_setting(EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS, hide_resource_builtin_rows)
	editor_settings.add_property_info({
		"name": EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS,
		"type": TYPE_BOOL,
	})
	if not editor_settings.has_setting(EDITOR_SETTING_TRACK_EXTERNAL_EDITS):
		editor_settings.set_setting(EDITOR_SETTING_TRACK_EXTERNAL_EDITS, track_external_edits)
	editor_settings.add_property_info({
		"name": EDITOR_SETTING_TRACK_EXTERNAL_EDITS,
		"type": TYPE_BOOL,
	})
	auto_regen = bool(editor_settings.get_setting(EDITOR_SETTING_AUTO_REGEN))
	use_native_graph_grid = bool(editor_settings.get_setting(EDITOR_SETTING_NATIVE_GRAPH_GRID))
	_apply_graph_grid_mode()
	_sync_grid_button()
	hide_inspector_title = bool(editor_settings.get_setting(EDITOR_SETTING_HIDE_INSPECTOR_TITLE))
	hide_resource_builtin_rows = bool(editor_settings.get_setting(EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS))
	track_external_edits = bool(editor_settings.get_setting(EDITOR_SETTING_TRACK_EXTERNAL_EDITS))
	if editor_settings.has_setting(EDITOR_SETTING_DETAILS_PANEL):
		details_panel_shown = bool(editor_settings.get_setting(EDITOR_SETTING_DETAILS_PANEL))


func _save_editor_settings():
	var editor_settings := EditorInterface.get_editor_settings()
	if not editor_settings:
		return
	editor_settings.set_setting(EDITOR_SETTING_AUTO_REGEN, auto_regen)
	editor_settings.set_setting(EDITOR_SETTING_NATIVE_GRAPH_GRID, use_native_graph_grid)
	editor_settings.set_setting(EDITOR_SETTING_HIDE_INSPECTOR_TITLE, hide_inspector_title)
	editor_settings.set_setting(EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS, hide_resource_builtin_rows)
	editor_settings.set_setting(EDITOR_SETTING_TRACK_EXTERNAL_EDITS, track_external_edits)
	editor_settings.set_setting(EDITOR_SETTING_DETAILS_PANEL, details_panel_shown)


func _apply_graph_grid_mode() -> void:
	if not gedit:
		return
	gedit.show_grid = use_native_graph_grid


func _sync_grid_button() -> void:
	if toolbar_hbox == null:
		return
	var grid_button := toolbar_hbox.get_node_or_null("ButtonGrid") as Button
	if grid_button and grid_button.button_pressed != use_native_graph_grid:
		grid_button.set_pressed_no_signal(use_native_graph_grid)


func _on_native_graph_grid_toggled(toggled_on: bool):
	use_native_graph_grid = toggled_on
	_apply_graph_grid_mode()
	_save_editor_settings()


func _on_auto_regen_toggled(toggled_on: bool) -> void:
	auto_regen = toggled_on
	var auto_regen_checkbox := toolbar_hbox.get_node_or_null("AutoRegen") as BaseButton
	if auto_regen_checkbox and auto_regen_checkbox.button_pressed != toggled_on:
		auto_regen_checkbox.set_pressed_no_signal(toggled_on)
	if not toggled_on:
		regen_pending = false
		regen_requested_while_running = false
	_save_editor_settings()


func _on_color_nodes_toggled(toggled_on: bool) -> void:
	color_nodes = toggled_on
	var color_nodes_checkbox := toolbar_hbox.get_node_or_null("CheckColorNodes") as CheckBox
	if color_nodes_checkbox and color_nodes_checkbox.button_pressed != toggled_on:
		color_nodes_checkbox.set_pressed_no_signal(toggled_on)
	for node in getAllNodes():
		node.refreshFromSettings()


func _on_hide_inspector_title_toggled(toggled_on: bool) -> void:
	hide_inspector_title = toggled_on
	_save_editor_settings()
	if inspected_node:
		_inspect_graph_element(inspected_node)


func _on_hide_resource_builtin_rows_toggled(toggled_on: bool) -> void:
	hide_resource_builtin_rows = toggled_on
	_save_editor_settings()
	if native_inspector_target != null and is_instance_valid(native_inspector_target):
		_inspect_in_native(native_inspector_target)


func _on_track_external_edits_toggled(toggled_on: bool) -> void:
	track_external_edits = toggled_on
	_save_editor_settings()


func _on_node_translation_toggled(toggled_on: bool):
	LoomI18n.set_node_translation_enabled(toggled_on)
	if _chrome_refs != null:
		LoomEditorChrome.apply_translations(_chrome_refs)
	_refresh_node_translations()


func _refresh_node_translations() -> void:
	if gedit:
		for child in gedit.get_children():
			var node := child as LoomNodeWidget
			if node:
				node.refreshLocalizedText()


func _is_graph_panel_floating() -> bool:
	var current_window := get_window()
	var main_window := EditorInterface.get_base_control().get_window()
	return current_window != null and main_window != null and current_window != main_window


func _embed_floating_graph_panel_if_needed() -> bool:
	if not _is_graph_panel_floating():
		return false
	# Same path as the floating dock title-bar close (×): WindowWrapper handles close_requested.
	var floated_window := get_window() as Window
	if floated_window != null:
		floated_window.emit_signal("close_requested")
		return true
	push_warning("PCGODOT: could not embed floating graph dock.")
	return false


## Make Floating (the toolbar's last button): the plugin moves the graph editor into a window of its own, or
## back into the bottom panel. Without the plugin (tests, a scene opened on its own) there is nothing to do.
func _float_graph_panel():
	if host_plugin != null and host_plugin.has_method("toggle_floating"):
		host_plugin.toggle_floating()
	else:
		update_float_button()


## Shows whether the graph editor is in its own window, and why it can't be when it can't.
func update_float_button() -> void:
	if expand_graph_button == null:
		return
	var floating := host_plugin != null and host_plugin.has_method("is_floating") and bool(host_plugin.is_floating())
	var reason := ""
	if host_plugin != null and host_plugin.has_method("cannot_float_reason"):
		reason = String(host_plugin.cannot_float_reason())
	elif host_plugin == null:
		reason = LoomI18n.t("Not available.")
	expand_graph_button.set_pressed_no_signal(floating)
	expand_graph_button.disabled = reason != "" and not floating
	if floating:
		expand_graph_button.tooltip_text = LoomI18n.t("Dock the graph editor back into the bottom panel (closing its window does the same)")
	elif reason != "":
		expand_graph_button.tooltip_text = LoomI18n.t("Make Floating: open the graph editor in its own window.") + "\n" + reason
	else:
		expand_graph_button.tooltip_text = LoomI18n.t("Make Floating: open the graph editor in its own window, for a second monitor")
