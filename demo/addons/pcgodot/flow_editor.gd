@tool
extends Control
class_name LoomEditor
## The PCG graph dock: a GraphEdit canvas showing one graph resource at a time
## (one tab per open graph), with the toolbar, the inline Data Inspector and the
## status line around it.
##
## This script owns the state other code reads (the open resource, the canvas,
## the node registry snapshot, the wire index, the regen flags) and the public
## methods node scripts, widgets, the plugin and tests call. The work is done by
## helpers in [code]editor/[/code], one per concern:
## [code]loom_editor_wires.gd[/code] (connections), [code]loom_editor_evaluation.gd[/code]
## (preview runs), [code]loom_editor_input.gd[/code] (mouse, keys, hotkeys).

const _Wires := preload("res://addons/pcgodot/editor/loom_editor_wires.gd")
const _Evaluation := preload("res://addons/pcgodot/editor/loom_editor_evaluation.gd")
const _Input := preload("res://addons/pcgodot/editor/loom_editor_input.gd")
const _Menus := preload("res://addons/pcgodot/editor/loom_editor_menus.gd")
const _Nodes := preload("res://addons/pcgodot/editor/loom_editor_nodes.gd")
const _Frames := preload("res://addons/pcgodot/editor/loom_editor_frames.gd")
const _History := preload("res://addons/pcgodot/editor/loom_editor_history.gd")
const _Integrity := preload("res://addons/pcgodot/editor/loom_editor_integrity.gd")
const _Collapse := preload("res://addons/pcgodot/editor/loom_editor_collapse.gd")

## Widget used for every node unless the node's element provides widget_script().
const NODE_WIDGET_SCRIPT := preload("res://addons/pcgodot/executor/flow_node_widget.gd")
const directory_path := LoomNodeRegistry.DEFAULT_NODE_DIRECTORY
const FAST_GRAPH_LOAD_NODE_THRESHOLD := 24
const EDITOR_SETTING_AUTO_REGEN := "addons/pcgodot/auto_generate"
const EDITOR_SETTING_NATIVE_GRAPH_GRID := "addons/pcgodot/use_native_graph_grid"
const EDITOR_SETTING_HIDE_INSPECTOR_TITLE := "addons/pcgodot/hide_inspector_title"
const EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS := "addons/pcgodot/hide_resource_builtin_rows"
const EDITOR_SETTING_TRACK_EXTERNAL_EDITS := "addons/pcgodot/track_external_edits"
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
@onready var open_graph_button: Button = $VBoxContainer/TabBarPanel/TabBarRow/ButtonOpenGraph
@onready var tab_bar: TabBar = $VBoxContainer/TabBarPanel/TabBarRow/TabBar
@onready var expand_graph_button: Button = $VBoxContainer/TabBarPanel/TabBarRow/ButtonExpandGraph
@onready var toolbar_hbox: HBoxContainer = $VBoxContainer/ScrollContainer/HBoxContainer
@onready var analyze_panel: Control = %InlineAnalyzePanel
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
var track_external_edits : bool = true

# --- tabs and files -----------------------------------------------------------------------
var open_tabs: Array[Dictionary] = []
var active_tab_index: int = -1
var open_file_dialog: EditorFileDialog
var save_file_dialog: EditorFileDialog
var unsaved_close_dialog: ConfirmationDialog
var unsaved_close_discard_button: Button
var pending_unsaved_close_tab_index: int = -1
var save_dialog_closes_tab_index: int = -1
var last_graph_open_dir := "res://graphs"
var graph_loading_overlay: PanelContainer
var graph_loading_label: Label
var graph_loading_bar: ProgressBar
var graph_loading_sweep_container: Control
var graph_loading_sweep: ColorRect
var graph_loading_message := ""
var graph_loading_target_value := 0.0
var graph_loading_display_value := 0.0
var graph_loading_sweep_offset := 0.0
var graph_reload_in_progress := false
var _variable_link_flash_tweens: Dictionary = {}

var _wires: _Wires
var _evaluation: _Evaluation
var _input_handler: _Input
var _menus: _Menus
var _nodes: _Nodes
var _frames: _Frames
var _history: _History
var _integrity: _Integrity
var _collapse: _Collapse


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


## Where this dock records its undo steps: the edited scene, or the graph
## resource when no scene is open.
func _undo_context() -> Object:
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	return scene_root if scene_root != null else current_resource


func _analyze_panel_shown() -> bool:
	return data_inspector != null and analyze_panel != null and analyze_panel.visible

func _active_tab_is_valid() -> bool:
	return active_tab_index >= 0 and active_tab_index < open_tabs.size()

func _is_tab_dirty(index: int) -> bool:
	if index < 0 or index >= open_tabs.size():
		return false
	return bool(open_tabs[index].get("dirty", false))

func _set_tab_dirty(index: int, dirty: bool) -> void:
	if index < 0 or index >= open_tabs.size():
		return
	open_tabs[index]["dirty"] = dirty
	_update_tab_titles()

func _set_current_graph_dirty(dirty: bool) -> void:
	if _active_tab_is_valid():
		_set_tab_dirty(active_tab_index, dirty)


func _is_direct_resource_save_path(path: String) -> bool:
	if path.is_empty():
		return false
	# Scene-embedded resources use paths like res://scene.tscn::Resource_xxx and
	# cannot be saved directly via ResourceSaver.save(resource, embedded_path).
	if path.contains("::"):
		return false
	return true


func _get_direct_save_path_for_resource(resource: LoomGraphResource) -> String:
	if not is_instance_valid(resource):
		return ""
	var path := String(resource.resource_path)
	if not _is_direct_resource_save_path(path):
		return ""
	return path


func _mark_resource_tab_saved(saved_resource: LoomGraphResource) -> void:
	if not is_instance_valid(saved_resource):
		return
	for i in range(open_tabs.size()):
		if open_tabs[i].resource == saved_resource:
			_set_tab_dirty(i, false)
			return
	# Fallback for safety when no tab matched by resource reference.
	_set_current_graph_dirty(false)


func _editor_translate(message: String) -> String:
	return TranslationServer.get_or_add_domain(EDITOR_TRANSLATION_DOMAIN).translate(message)


func _is_pristine_untitled_tab(index: int) -> bool:
	if index < 0 or index >= open_tabs.size():
		return false
	if _is_tab_dirty(index):
		return false
	var tab_res := open_tabs[index].resource as LoomGraphResource
	if not is_instance_valid(tab_res) or tab_res.resource_path != "":
		return false
	if open_tabs[index].owner != null:
		return false
	var nodes: Array = tab_res.data.get("nodes", [])
	if not nodes.is_empty():
		return false
	var frames: Array = tab_res.data.get("frames", [])
	return frames.is_empty()


func _close_pristine_untitled_tabs(keep_resource: LoomGraphResource) -> void:
	if keep_resource == null:
		return
	for index in range(open_tabs.size() - 1, -1, -1):
		if open_tabs[index].resource == keep_resource:
			continue
		if not _is_pristine_untitled_tab(index):
			continue
		_close_tab_at_index(index)


func _close_tab_at_index(index: int) -> void:
	if index < 0 or index >= open_tabs.size():
		return
	var closed_active := index == active_tab_index
	if closed_active and current_resource:
		saveResource()
	var tab_res = open_tabs[index].resource
	if tab_res and tab_res.in_params_changed.is_connected(_on_in_params_changed):
		tab_res.in_params_changed.disconnect(_on_in_params_changed)
	open_tabs.remove_at(index)
	_sync_tab_bar_from_open_tabs()
	if open_tabs.is_empty():
		current_resource = null
		resource_owner = null
		active_tab_index = -1
		_clear_ui_nodes()
		ensureCurrentResource()
		return
	if closed_active:
		var new_idx := clampi(index - 1, 0, open_tabs.size() - 1)
		_switch_to_tab(new_idx)
	elif active_tab_index > index:
		active_tab_index -= 1


func ensureCurrentResource() -> LoomGraphResource:
	if current_resource:
		return current_resource

	var new_resource := LoomGraphResource.new()
	new_resource.resource_name = "Untitled"
	setResourceToEdit(new_resource, null)
	return current_resource

## Node3DEditorViewport::VIEW_CENTER_TO_SELECTION (node_3d_editor_plugin.h)
const SPATIAL_VIEW_CENTER_TO_SELECTION := 7
const VIEWPORT_FOCUS_MARKER_NAME := &"__FlowEditorViewportFocus"

var _viewport_focus_marker: Marker3D
var _pending_focus_world_position := Vector3.ZERO
var _focus_restore_selection: Array[Node] = []

## Moves the 3D editor orbit pivot to [param world_position] while keeping view direction and distance.
## Engine path: focus_selection() sets cursor.pos only (distance unchanged). See node_3d_editor_plugin.cpp.
func focus_viewport_on_point(world_position: Vector3) -> bool:
	if not Engine.is_editor_hint():
		return false
	if not world_position.is_finite():
		return false
	EditorInterface.set_main_screen_editor("3D")
	_pending_focus_world_position = world_position
	call_deferred("_deferred_begin_viewport_focus")
	return true

func _deferred_begin_viewport_focus() -> void:
	var marker := _ensure_viewport_focus_marker(_pending_focus_world_position)
	if marker == null:
		call_deferred("_deferred_apply_viewport_focus_without_selection")
		return
	var selection := EditorInterface.get_selection()
	if selection == null:
		call_deferred("_deferred_apply_viewport_focus_without_selection")
		return
	_focus_restore_selection = selection.get_selected_nodes()
	selection.clear()
	selection.add_node(marker)
	call_deferred("_deferred_apply_viewport_focus")

func _deferred_apply_viewport_focus_without_selection() -> void:
	_focus_viewport_via_camera_basis(_pending_focus_world_position)


func _deferred_apply_viewport_focus() -> void:
	if not _invoke_spatial_editor_focus_selection():
		_focus_viewport_via_camera_basis(_pending_focus_world_position)
		call_deferred("_deferred_finish_viewport_focus")
	else:
		call_deferred("_deferred_verify_viewport_focus_alignment")


func _deferred_verify_viewport_focus_alignment() -> void:
	var measure := _measure_focus_alignment(_pending_focus_world_position)
	if float(measure.get("alignment_error", 0.0)) > 2.0:
		_focus_viewport_via_camera_basis(_pending_focus_world_position)
	call_deferred("_deferred_finish_viewport_focus")

func _deferred_finish_viewport_focus() -> void:
	var selection := EditorInterface.get_selection()
	if selection == null:
		_focus_restore_selection.clear()
		return
	selection.clear()
	for node in _focus_restore_selection:
		if is_instance_valid(node):
			selection.add_node(node)
	_focus_restore_selection.clear()

func _ensure_viewport_focus_marker(world_position: Vector3) -> Marker3D:
	var parent: Node = find_debug_world_node()
	if parent == null:
		parent = EditorInterface.get_edited_scene_root()
	if parent == null:
		return null
	if _viewport_focus_marker == null or not is_instance_valid(_viewport_focus_marker):
		var existing := parent.get_node_or_null(NodePath(str(VIEWPORT_FOCUS_MARKER_NAME)))
		if existing is Marker3D:
			_viewport_focus_marker = existing
		else:
			_viewport_focus_marker = Marker3D.new()
			_viewport_focus_marker.name = String(VIEWPORT_FOCUS_MARKER_NAME)
			parent.add_child(_viewport_focus_marker)
			if Engine.is_editor_hint() and parent == EditorInterface.get_edited_scene_root():
				_viewport_focus_marker.owner = parent
	_viewport_focus_marker.visible = false
	_viewport_focus_marker.global_position = world_position
	return _viewport_focus_marker

func _invoke_spatial_editor_focus_selection() -> bool:
	var spatial_viewport := _find_visible_spatial_editor_viewport()
	if spatial_viewport == null:
		return false
	# focus_selection is not exposed to ClassDB; _menu_option(VIEW_CENTER_TO_SELECTION) is the F-key path.
	if spatial_viewport.has_method("_menu_option"):
		spatial_viewport.call("_menu_option", SPATIAL_VIEW_CENTER_TO_SELECTION)
		return true
	var surface := _find_spatial_viewport_surface(spatial_viewport)
	if surface == null:
		return false
	surface.grab_focus()
	var shortcut: Shortcut = EditorInterface.get_editor_settings().get_shortcut("spatial_editor/focus_selection")
	if shortcut == null:
		return false
	for event in shortcut.events:
		if event is InputEventKey:
			var pressed_event := event.duplicate() as InputEventKey
			pressed_event.pressed = true
			surface.gui_input.emit(pressed_event)
			var released_event := event.duplicate() as InputEventKey
			released_event.pressed = false
			surface.gui_input.emit(released_event)
			return true
	return false

## Fallback when selection focus is unavailable: preserve camera basis, estimate orbit depth to target.
func _focus_viewport_via_camera_basis(world_position: Vector3) -> void:
	var camera := _get_active_spatial_editor_camera()
	if camera == null:
		return
	var xf := camera.global_transform
	var z_axis := xf.basis.z
	var distance := (xf.origin - world_position).dot(z_axis)
	if distance < 0.5:
		distance = maxf(8.0, xf.origin.distance_to(world_position))
	camera.global_transform = Transform3D(xf.basis, world_position + z_axis * distance)

func _measure_focus_alignment(target: Vector3) -> Dictionary:
	var camera := _get_active_spatial_editor_camera()
	if camera == null:
		return {"ok": false, "error": "no editor camera"}
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null:
		return {"ok": false, "error": "no editor viewport"}
	var center := viewport.size * 0.5
	var ray_origin := camera.project_ray_origin(center)
	var ray_dir := camera.project_ray_normal(center)
	var closest := ray_origin + ray_dir * ray_dir.dot(target - ray_origin)
	var alignment_error := closest.distance_to(target)
	var depth := (camera.global_position - target).dot(camera.global_transform.basis.z)
	return {
		"ok": true,
		"target": target,
		"alignment_error": alignment_error,
		"orbit_depth": depth,
		"camera_origin": camera.global_position,
	}

func _get_active_spatial_editor_camera() -> Camera3D:
	var spatial_viewport := _find_visible_spatial_editor_viewport()
	if spatial_viewport != null and spatial_viewport.has_method("get_camera_3d"):
		var viewport_camera: Camera3D = spatial_viewport.get_camera_3d()
		if viewport_camera != null:
			return viewport_camera
	for idx in range(4):
		var subviewport := EditorInterface.get_editor_viewport_3d(idx)
		if subviewport == null:
			continue
		var camera := subviewport.get_camera_3d()
		if camera != null:
			return camera
	return null

func _find_visible_spatial_editor_viewport() -> Node:
	var root := EditorInterface.get_editor_main_screen()
	return _find_visible_spatial_editor_viewport_descendant(root)

func _find_visible_spatial_editor_viewport_descendant(root: Node) -> Node:
	if root.get_class() == "Node3DEditorViewport" and (root as Control).is_visible_in_tree():
		return root
	for child in root.get_children():
		var match := _find_visible_spatial_editor_viewport_descendant(child)
		if match != null:
			return match
	return null

func _find_spatial_viewport_surface(spatial_viewport: Node) -> Control:
	var children := spatial_viewport.get_children()
	if children.size() >= 2 and children[1] is Control:
		return children[1] as Control
	return null

func _find_editor_node_by_class(node_class: String) -> Node:
	var main_screen := EditorInterface.get_editor_main_screen()
	var found := _find_descendant_by_class(main_screen, node_class)
	if found:
		return found
	var root := EditorInterface.get_base_control()
	while root.get_parent():
		root = root.get_parent()
	return _find_descendant_by_class(root, node_class)

func _find_descendant_by_class(root: Node, node_class: String) -> Node:
	if root.get_class() == node_class:
		return root
	for child in root.get_children():
		var match := _find_descendant_by_class(child, node_class)
		if match:
			return match
	return null

func find_debug_world_node() -> Node3D:
	if resource_owner != null and resource_owner is Node3D:
		return resource_owner
	if not Engine.is_editor_hint():
		return null
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root is Node3D:
		return scene_root
	if scene_root == null:
		return null
	for candidate in scene_root.find_children("*", "Node3D", true, false):
		var node3d := candidate as Node3D
		if node3d != null:
			return node3d
	return null

func _is_same_graph_resource(a: LoomGraphResource, b: LoomGraphResource) -> bool:
	if a == b:
		return true
	if a == null or b == null:
		return false
	var a_path := String(a.resource_path)
	var b_path := String(b.resource_path)
	return not a_path.is_empty() and a_path == b_path

## The editor's single evaluation context. Marked as a preview, so an owner-less
## graph (opened on its own, not from a LoomGraphNode3D) stays quiet about
## missing inputs; see LoomNodeBase.is_ownerless_preview.
static func _new_preview_context() -> LoomData.EvaluationContext:
	var preview_ctx := LoomData.EvaluationContext.new()
	preview_ctx.preview = true
	return preview_ctx

func _refresh_active_graph_context() -> void:
	if current_resource == null:
		return
	ctx.graph = current_resource
	ctx.owner = resource_owner
	ctx.gedit_nodes_by_name = get_element_map()
	markAllNodesAsDirty()
	queueForcedRegen()

func setResourceToEdit( new_resource : LoomGraphResource, new_resource_owner : LoomGraphNode3D ):
	if new_resource == null:
		# Selection cleared or scene changed. We save the current active resource,
		# but keep the open tabs intact for editing convenience.
		if current_resource:
			saveResource()
		return

	# Check if this resource is already open in a tab
	var found_idx = -1
	for i in range(open_tabs.size()):
		if _is_same_graph_resource(open_tabs[i].resource, new_resource):
			found_idx = i
			break

	if found_idx != -1:
		if active_tab_index == found_idx:
			# If it's already active, update owner if a new one is selected
			if new_resource_owner != null:
				resource_owner = new_resource_owner
				open_tabs[found_idx].owner = new_resource_owner
				_refresh_active_graph_context()
			_close_pristine_untitled_tabs(new_resource)
			return
		_switch_to_tab(found_idx, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)
	else:
		# Save current tab before opening a new one
		if current_resource:
			saveResource()

		var tab_title = "New Graph"
		if new_resource.resource_path != "":
			tab_title = new_resource.resource_path.get_file()
		elif new_resource_owner:
			tab_title = new_resource_owner.name

		open_tabs.append({
			"resource": new_resource,
			"owner": new_resource_owner,
			"dirty": false
		})
		_sync_tab_bar_from_open_tabs()
		_switch_to_tab(open_tabs.size() - 1, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)

func _switch_to_tab(index: int, new_owner = null):
	if index < 0 or index >= open_tabs.size():
		return

	# Disconnect from old resource in_params_changed
	if current_resource and current_resource.in_params_changed.is_connected(_on_in_params_changed):
		current_resource.in_params_changed.disconnect(_on_in_params_changed)

	active_tab_index = index

	# Reload the resource from disk to pick up any external changes (agents, git, etc.)
	var tab_resource = open_tabs[index].resource
	var refreshed = _reload_resource_from_disk(tab_resource)
	if refreshed != tab_resource:
		open_tabs[index].resource = refreshed
	current_resource = open_tabs[index].resource

	# Connect to new resource in_params_changed
	if current_resource and not current_resource.in_params_changed.is_connected(_on_in_params_changed):
		current_resource.in_params_changed.connect(_on_in_params_changed)

	if new_owner != null:
		open_tabs[index].owner = new_owner
	resource_owner = open_tabs[index].owner

	_clear_ui_nodes()

	scanAvailableNodesIfNeeded()
	LoomNodeIO.loadFromResource( self )
	repair_graph_integrity()

	ctx.graph = current_resource
	ctx.owner = resource_owner
	ctx.gedit_nodes_by_name = get_element_map()
	markAllNodesAsDirty()
	queueRegen()

	tab_bar.current_tab = index
	_update_tab_titles()

	update_status_bar()

func _on_tab_changed(index: int):
	if index >= 0 and index < open_tabs.size() and index != active_tab_index:
		if current_resource:
			saveResource()
		_switch_to_tab(index)

func _on_tab_close_pressed(index: int):
	if index < 0 or index >= open_tabs.size():
		return
	if _is_tab_dirty(index):
		_show_unsaved_close_warning(index)
		return
	_close_tab_at_index(index)

func _clear_ui_nodes() -> void:
	clear_graph()
	#_ensure_inspector()

func _refresh_active_tab_resource_from_disk() -> void:
	if not _active_tab_is_valid() or current_resource == null:
		return
	var refreshed := _reload_resource_from_disk(current_resource)
	if refreshed == current_resource:
		return
	open_tabs[active_tab_index].resource = refreshed
	current_resource = refreshed
	if not current_resource.in_params_changed.is_connected(_on_in_params_changed):
		current_resource.in_params_changed.connect(_on_in_params_changed)

func _update_tab_titles():
	if tab_bar == null:
		return
	for i in range(open_tabs.size()):
		var tab_res = open_tabs[i].resource
		var tab_title = LoomI18n.t("Untitled")
		if is_instance_valid(tab_res) and tab_res.resource_path != "":
			tab_title = tab_res.resource_path.get_file()
		elif open_tabs[i].owner:
			tab_title = open_tabs[i].owner.name
		elif is_instance_valid(tab_res) and tab_res.resource_path == "":
			tab_title = LoomI18n.t("Untitled / Unsaved")
		if _is_tab_dirty(i):
			tab_title = "* " + tab_title
		tab_bar.set_tab_title(i, tab_title)

func _on_button_open_pressed():
	if not open_file_dialog:
		open_file_dialog = EditorFileDialog.new()
		open_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		open_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		open_file_dialog.add_filter("*.tres", "Flow Graph Resource")
		open_file_dialog.add_filter("*.res", "Flow Graph Resource")
		open_file_dialog.file_selected.connect(_on_graph_file_selected)
		add_child(open_file_dialog)
	open_file_dialog.current_dir = last_graph_open_dir
	open_file_dialog.popup_centered_ratio(0.4)

func _show_save_graph_dialog():
	if not save_file_dialog:
		save_file_dialog = EditorFileDialog.new()
		save_file_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		save_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		save_file_dialog.add_filter("*.tres", "Flow Graph Resource")
		save_file_dialog.add_filter("*.res", "Flow Graph Resource")
		save_file_dialog.file_selected.connect(_on_graph_save_file_selected)
		if not save_file_dialog.canceled.is_connected(_on_save_graph_dialog_canceled):
			save_file_dialog.canceled.connect(_on_save_graph_dialog_canceled)
		add_child(save_file_dialog)
	save_file_dialog.current_dir = last_graph_open_dir
	save_file_dialog.current_file = "untitled_flow_graph.tres"
	save_file_dialog.popup_centered_ratio(0.4)


func _on_save_graph_dialog_canceled() -> void:
	save_dialog_closes_tab_index = -1


func _ensure_unsaved_close_dialog() -> void:
	if (
		is_instance_valid(unsaved_close_dialog)
		and unsaved_close_dialog is ConfirmationDialog
		and is_instance_valid(unsaved_close_discard_button)
	):
		return
	if is_instance_valid(unsaved_close_dialog):
		unsaved_close_dialog.queue_free()
	unsaved_close_dialog = null
	unsaved_close_discard_button = null
	unsaved_close_dialog = ConfirmationDialog.new()
	unsaved_close_dialog.title = LoomI18n.t("Unsaved Resource")
	unsaved_close_discard_button = unsaved_close_dialog.add_button(
		_editor_translate("Don't Save"),
		DisplayServer.get_swap_cancel_ok(),
		"discard"
	)
	unsaved_close_dialog.min_size = Vector2(450.0, 0.0)
	unsaved_close_dialog.confirmed.connect(_on_unsaved_close_save_and_close)
	unsaved_close_dialog.custom_action.connect(_on_unsaved_close_custom_action)
	unsaved_close_dialog.canceled.connect(_on_unsaved_close_canceled)
	add_child(unsaved_close_dialog)


func _apply_unsaved_close_dialog_translations() -> void:
	if not is_instance_valid(unsaved_close_dialog):
		return
	unsaved_close_dialog.ok_button_text = _editor_translate("Save & Close")
	if is_instance_valid(unsaved_close_discard_button):
		unsaved_close_discard_button.text = _editor_translate("Don't Save")
	var cancel_button := unsaved_close_dialog.get_cancel_button()
	if cancel_button:
		cancel_button.text = _editor_translate("Cancel")


func _hide_unsaved_close_dialog() -> void:
	if is_instance_valid(unsaved_close_dialog):
		unsaved_close_dialog.hide()


func _show_unsaved_close_warning(index: int) -> void:
	if index < 0 or index >= open_tabs.size():
		return
	_ensure_unsaved_close_dialog()
	_apply_unsaved_close_dialog_translations()
	pending_unsaved_close_tab_index = index
	var title := LoomI18n.t("Untitled / Unsaved")
	var tab_res := open_tabs[index].resource as LoomGraphResource
	if is_instance_valid(tab_res) and tab_res.resource_path != "":
		title = tab_res.resource_path.get_file()
	elif open_tabs[index].owner:
		title = String(open_tabs[index].owner.name)
	unsaved_close_dialog.dialog_text = (
		LoomI18n.t("Save the graph before closing it:")
		+ "\n"
		+ title
		+ "\n\n"
		+ _editor_translate("Save before closing?")
	)
	unsaved_close_dialog.reset_size()
	unsaved_close_dialog.popup_centered()


func _on_unsaved_close_canceled() -> void:
	pending_unsaved_close_tab_index = -1
	_hide_unsaved_close_dialog()


func _on_unsaved_close_custom_action(action: StringName) -> void:
	if action != "discard":
		return
	var index := pending_unsaved_close_tab_index
	pending_unsaved_close_tab_index = -1
	_hide_unsaved_close_dialog()
	if index >= 0:
		_close_tab_at_index(index)


func _on_unsaved_close_save_and_close() -> void:
	var index := pending_unsaved_close_tab_index
	pending_unsaved_close_tab_index = -1
	_hide_unsaved_close_dialog()
	if index >= 0:
		_begin_save_and_close_tab(index)


func _begin_save_and_close_tab(index: int) -> void:
	if index < 0 or index >= open_tabs.size():
		return
	if index != active_tab_index:
		_switch_to_tab(index)
	var tab_res := open_tabs[index].resource as LoomGraphResource
	if not is_instance_valid(tab_res):
		_close_tab_at_index(index)
		return
	var direct_path := _get_direct_save_path_for_resource(tab_res)
	if not direct_path.is_empty():
		if _save_current_resource_to_path(direct_path):
			_close_tab_at_index(index)
		return
	if _save_current_resource_via_scene():
		_close_tab_at_index(index)
		return
	save_dialog_closes_tab_index = index
	_show_save_graph_dialog()


func _on_graph_file_selected(path: String):
	await _open_graph_file_with_loading(path)

func _on_graph_save_file_selected(path: String) -> void:
	var close_index := save_dialog_closes_tab_index
	save_dialog_closes_tab_index = -1
	if not _save_current_resource_to_path(path):
		return
	if close_index >= 0:
		_close_tab_at_index(close_index)

func _open_graph_file_with_loading(path: String) -> void:
	_set_graph_loading_progress("Opening Graph...", 5.0)
	await get_tree().process_frame
	_set_graph_loading_progress("Loading Resource...", 18.0)
	var res = ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REPLACE)
	if res is LoomGraphResource:
		last_graph_open_dir = path.get_base_dir()
		await _set_resource_to_edit_with_loading(res, null)
		_set_graph_loading_progress("Graph Loaded", 100.0)
		await get_tree().process_frame
		_hide_graph_loading()
	else:
		_hide_graph_loading()
		update_status_bar(LoomI18n.t("Selected resource is not a LoomGraphResource"))
		push_error("Selected resource is not a LoomGraphResource!")

func _set_resource_to_edit_with_loading(new_resource: LoomGraphResource, new_resource_owner: LoomGraphNode3D) -> void:
	if new_resource == null:
		if current_resource:
			_set_graph_loading_progress("Saving Current Graph...", 24.0)
			saveResource()
		return

	var found_idx := -1
	for i in range(open_tabs.size()):
		if _is_same_graph_resource(open_tabs[i].resource, new_resource):
			found_idx = i
			break

	if found_idx != -1:
		if active_tab_index == found_idx:
			if new_resource_owner != null:
				resource_owner = new_resource_owner
				open_tabs[found_idx].owner = new_resource_owner
				_refresh_active_graph_context()
			_close_pristine_untitled_tabs(new_resource)
			return
		await _switch_to_tab_with_loading(found_idx, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)
		return

	if current_resource:
		_set_graph_loading_progress("Saving Current Graph...", 24.0)
		saveResource()

	var tab_title := "New Graph"
	if new_resource.resource_path != "":
		tab_title = new_resource.resource_path.get_file()
	elif new_resource_owner:
		tab_title = new_resource_owner.name

	open_tabs.append({
		"resource": new_resource,
		"owner": new_resource_owner,
		"dirty": false
	})
	_sync_tab_bar_from_open_tabs()
	await _switch_to_tab_with_loading(open_tabs.size() - 1, new_resource_owner)
	_close_pristine_untitled_tabs(new_resource)

func _switch_to_tab_with_loading(index: int, new_owner = null) -> void:
	if index < 0 or index >= open_tabs.size():
		return

	if current_resource and current_resource.in_params_changed.is_connected(_on_in_params_changed):
		current_resource.in_params_changed.disconnect(_on_in_params_changed)

	active_tab_index = index

	_set_graph_loading_progress("Refreshing Resource...", 28.0)
	var tab_resource = open_tabs[index].resource
	var refreshed = _reload_resource_from_disk(tab_resource)
	if refreshed != tab_resource:
		open_tabs[index].resource = refreshed
	current_resource = open_tabs[index].resource

	if current_resource and not current_resource.in_params_changed.is_connected(_on_in_params_changed):
		current_resource.in_params_changed.connect(_on_in_params_changed)

	if new_owner != null:
		open_tabs[index].owner = new_owner
	resource_owner = open_tabs[index].owner

	_set_graph_loading_progress("Clearing Graph...", 34.0)
	_clear_ui_nodes()

	_set_graph_loading_progress("Scanning Nodes...", 42.0)
	scanAvailableNodesIfNeeded()

	var use_fast_graph_load := _should_use_fast_graph_load(current_resource)
	if use_fast_graph_load:
		LoomNodeIO.loadFromResource(self)
	else:
		await LoomNodeIO.loadFromResourceWithProgress(self, Callable(self, "_set_graph_loading_progress"))

	_set_graph_loading_progress("Finalizing Graph...", 96.0)
	repair_graph_integrity()
	ctx.graph = current_resource
	ctx.owner = resource_owner
	ctx.gedit_nodes_by_name = get_element_map()
	markAllNodesAsDirty()
	queueRegen()

	tab_bar.current_tab = index
	_update_tab_titles()

	update_status_bar()

func _setup_graph_loading_overlay() -> void:
	if graph_loading_overlay != null and is_instance_valid(graph_loading_overlay):
		return
	var existing := get_node_or_null("GraphLoadingOverlay") as PanelContainer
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

	add_child(graph_loading_overlay)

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
	return _count_graph_nodes(resource) <= FAST_GRAPH_LOAD_NODE_THRESHOLD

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

## Reloads a LoomGraphResource from disk if it has a valid path, bypassing cache.
## Returns the refreshed resource, or the original if it has no path (unsaved)
## or is a sub-resource embedded in a scene ("<scene>::<id>"): such a path has
## no file of its own (ResourceLoader.exists accepts it while the scene is
## cached, but load() fails), and the scene owns its state.
func _reload_resource_from_disk(res: LoomGraphResource) -> LoomGraphResource:
	if res == null or res.resource_path == "" or not _is_direct_resource_save_path(res.resource_path):
		return res
	if not ResourceLoader.exists(res.resource_path):
		return res
	var fresh = ResourceLoader.load(res.resource_path, "Resource", ResourceLoader.CACHE_MODE_REPLACE)
	if fresh is LoomGraphResource:
		return fresh
	return res

func _sync_open_tabs_from_disk() -> bool:
	var active_tab_changed := false
	for i in range(open_tabs.size()):
		var tab_res: LoomGraphResource = open_tabs[i].resource
		if tab_res == null or tab_res.resource_path == "":
			continue
		var refreshed := _reload_resource_from_disk(tab_res)
		if refreshed == tab_res:
			continue
		open_tabs[i].resource = refreshed
		if i == active_tab_index:
			current_resource = refreshed
			active_tab_changed = true
	return active_tab_changed

## Called by plugin.gd when EditorFileSystem detects files changed on disk.
## Reloads open graph tabs when [member track_external_edits] is enabled.
func _on_filesystem_changed():
	if not track_external_edits:
		return

	var resource_stale := _sync_open_tabs_from_disk()
	if resource_stale and current_resource:
		if not current_resource.in_params_changed.is_connected(_on_in_params_changed):
			current_resource.in_params_changed.connect(_on_in_params_changed)

	# Check for modified scripts
	var scripts_changed := false
	for type_name in node_types:
		var meta = node_types[type_name]
		if meta.has("full_res_path"):
			var current_mtime = FileAccess.get_modified_time(meta.full_res_path)
			var last_mtime = meta.get("last_modified_time", 0)
			if current_mtime != last_mtime:
				print("[DataFlow] Node script changed on disk: %s. Reloading..." % meta.full_res_path)
				var loaded_class : Script = ResourceLoader.load(meta.full_res_path, "Script", ResourceLoader.CACHE_MODE_REPLACE) as Script
				if loaded_class:
					loaded_class.reload(true)
					# A watched node script can be saved mid-edit in a non-compiling
					# state (syntax error / missing dependency). ResourceLoader.load
					# returns a non-null but un-instantiable GDScript, so calling .new()
					# on it crashes with "Nonexistent function 'new' in base 'GDScript'".
					# Guard it the same way registerNodeType() already does, and skip
					# this script until it compiles again.
					if not loaded_class.can_instantiate():
						var reload_err := loaded_class.reload(false)
						if reload_err != OK or not loaded_class.can_instantiate():
							push_warning("Skipping reload of %s: script failed to compile or cannot be instantiated" % meta.full_res_path)
							continue
					var instance = loaded_class.new()
					var flow_node = instance as LoomNodeBase
					if flow_node:
						var new_meta = flow_node.getMeta()
						new_meta.factory = loaded_class
						new_meta.full_res_path = meta.full_res_path
						new_meta.last_modified_time = current_mtime
						node_types[type_name] = new_meta
						scripts_changed = true
					elif instance is Object and not (instance is RefCounted):
						instance.free()

	if resource_stale:
		# Rebuild the UI from the fresh resource
		_clear_ui_nodes()
		scanAvailableNodes(true)
		LoomNodeIO.loadFromResource(self)
		ctx.graph = current_resource
		ctx.owner = resource_owner
		ctx.gedit_nodes_by_name = get_element_map()
		markAllNodesAsDirty()
		queueRegen()
		update_status_bar()
		print("[DataFlow] Auto-reloaded graph from disk: %s" % current_resource.resource_path)
	elif scripts_changed:
		# Reloaded node scripts may declare different meta_node traits.
		LoomNodeTraits.clear_cache()
		# Surgical hot-swap: update metadata on existing nodes and trigger regen
		for child in gedit.get_children():
			var node = child as LoomNodeWidget
			if node and node_types.has(node.node_template):
				# Re-bind a fresh element of the reloaded script and copy new metadata
				node.rebind_script(node_types[node.node_template].factory)
				node.meta_node = node_types[node.node_template].duplicate()
				node.meta_node.erase("factory")
				node.initFromScript()
				node.refreshFromSettings()
		markAllNodesAsDirty()
		queueRegen()
		update_status_bar()
		print("[DataFlow] Successfully hot-swapped updated scripts.")


func saveResource():
	LoomNodeIO.saveToResource( self )
	save_pending = false
	save_pending_delay = 0.0

func _save_current_resource_to_path(path: String) -> bool:
	if not current_resource:
		push_error("No active resource to save.")
		return false
	var saved_resource := current_resource
	saveResource()
	var save_path := path
	if save_path.get_extension().is_empty():
		save_path += ".tres"
	var err := ResourceSaver.save(current_resource, save_path)
	if err == OK:
		current_resource.take_over_path(save_path)
		last_graph_open_dir = save_path.get_base_dir()
		save_pending = false
		save_pending_delay = 0.0
		_mark_resource_tab_saved(saved_resource)
		_update_tab_titles()
		update_status_bar(LoomI18n.t("Saved Resource: %s") % save_path.get_file())
		print("[DataFlow] Saved graph: %s" % save_path)
		return true
	var save_error := "Save failed (%s): %s" % [save_path, error_string(err)]
	update_status_bar(save_error)
	push_error(save_error)
	return false


func _save_current_resource_via_scene() -> bool:
	if not current_resource:
		push_error("No active resource to save.")
		return false
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root == null:
		return false
	var saved_resource := current_resource
	saveResource()
	var save_err := ERR_UNAVAILABLE
	if EditorInterface.has_method("save_scene"):
		save_err = int(EditorInterface.call("save_scene"))
	elif EditorInterface.has_method("save_current_scene"):
		save_err = int(EditorInterface.call("save_current_scene"))
	else:
		push_error("EditorInterface has no scene-save API.")
		return false
	if save_err == OK:
		save_pending = false
		save_pending_delay = 0.0
		_mark_resource_tab_saved(saved_resource)
		_update_tab_titles()
		var scene_name := scene_root.name
		if scene_root.scene_file_path != "":
			scene_name = scene_root.scene_file_path.get_file()
		update_status_bar(LoomI18n.t("Saved Scene: %s") % scene_name)
		print("[DataFlow] Saved graph via scene: %s" % scene_name)
		return true
	var save_error := "Save scene failed: %s" % error_string(save_err)
	update_status_bar(save_error)
	push_error(save_error)
	return false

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

## A fresh node name: id_<counter>_<suffix>.
func getNewName( suffix : String ):
	new_name_counter += 1
	return "id_%04d_%s" % [new_name_counter, suffix]

func _set_new_name_counter(value: int):
	new_name_counter = value
	if current_resource:
		current_resource.new_name_counter = value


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


func _ready():

	if not Engine.is_editor_hint():
		return

	_load_editor_settings()

	ui_scale = 1.0
	var dpi = DisplayServer.screen_get_dpi()
	if dpi > 150:
		ui_scale *= 2.0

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
	if not has_meta(EDITOR_DYNAMIC_UI_META):
		_create_dynamic_editor_ui()
		set_meta(EDITOR_DYNAMIC_UI_META, true)
	else:
		_refresh_dynamic_editor_ui()
	if toolbar_hbox:
		var auto_regen_checkbox := toolbar_hbox.get_node_or_null("AutoRegen") as CheckBox
		if auto_regen_checkbox:
			auto_regen_checkbox.button_pressed = auto_regen
		var color_nodes_checkbox := toolbar_hbox.get_node_or_null("CheckColorNodes") as CheckBox
		if color_nodes_checkbox:
			color_nodes_checkbox.button_pressed = color_nodes
	if not gedit.begin_node_move.is_connected(_on_graph_edit_begin_node_move):
		gedit.begin_node_move.connect(_on_graph_edit_begin_node_move)
	if not gedit.end_node_move.is_connected(_on_graph_edit_end_node_move):
		gedit.end_node_move.connect(_on_graph_edit_end_node_move)
	_connect_native_inspector()
	call_deferred("_finish_editor_ready")

func _exit_tree() -> void:
	if Engine.is_editor_hint():
		_disconnect_native_inspector()
		LoomEditorChrome.clear_initialized(self)
		if has_meta(EDITOR_DYNAMIC_UI_META):
			remove_meta(EDITOR_DYNAMIC_UI_META)

func _finish_editor_ready() -> void:
	if not is_inside_tree():
		return
	#_ensure_inspector()
	_apply_bottom_dock_layout()
	LoomEditorChrome.apply_translations(_chrome_refs)
	_sync_tab_bar_from_open_tabs()
	ensureCurrentResource()
	_sync_tab_bar_from_open_tabs()
	LoomEditorChrome.apply_translations(_chrome_refs)
	update_status_bar()

func _apply_bottom_dock_layout() -> void:
	if not Engine.is_editor_hint():
		return
	var editor_scale := EditorInterface.get_editor_scale()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_mode = 1
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vbox := $VBoxContainer
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var main_split := $VBoxContainer/VSplitContainer as HSplitContainer
	if main_split:
		main_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
		main_split.split_offset = int(200 * editor_scale)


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


func _create_dynamic_editor_ui() -> void:
	_ensure_search_add_node_popup()
	_setup_graph_loading_overlay()

func _refresh_dynamic_editor_ui() -> void:
	if search_add_node_popup == null or not is_instance_valid(search_add_node_popup):
		_ensure_search_add_node_popup()

func _sync_tab_bar_from_open_tabs() -> void:
	if tab_bar == null:
		return
	if tab_bar.get_tab_count() == open_tabs.size():
		_update_tab_titles()
		return
	var tab_changed_was_connected := tab_bar.tab_changed.is_connected(_on_tab_changed)
	if tab_changed_was_connected:
		tab_bar.tab_changed.disconnect(_on_tab_changed)
	while tab_bar.get_tab_count() > 0:
		tab_bar.remove_tab(tab_bar.get_tab_count() - 1)
	for tab in open_tabs:
		var tab_title := LoomI18n.t("Untitled")
		var tab_res: LoomGraphResource = tab.get("resource")
		if is_instance_valid(tab_res) and tab_res.resource_path != "":
			tab_title = tab_res.resource_path.get_file()
		elif tab.get("owner"):
			tab_title = String(tab.owner.name)
		tab_bar.add_tab(tab_title)
	if active_tab_index >= 0 and active_tab_index < tab_bar.get_tab_count():
		tab_bar.current_tab = active_tab_index
	if tab_changed_was_connected:
		tab_bar.tab_changed.connect(_on_tab_changed)
	_update_tab_titles()

func _connect_native_inspector() -> void:
	var native_inspector := EditorInterface.get_inspector()
	if native_inspector == null:
		return
	if not native_inspector.property_edited.is_connected(_on_native_inspector_property_edited):
		native_inspector.property_edited.connect(_on_native_inspector_property_edited)

func _disconnect_native_inspector() -> void:
	var native_inspector := EditorInterface.get_inspector()
	if native_inspector == null:
		return
	if native_inspector.property_edited.is_connected(_on_native_inspector_property_edited):
		native_inspector.property_edited.disconnect(_on_native_inspector_property_edited)

func _inspect_in_native(target: Object) -> void:
	native_inspector_target = target
	if target == null or not is_instance_valid(target):
		return
	# The editor inspector exists only in the editor (headless dock tests).
	if not Engine.is_editor_hint():
		return
	var native_inspector := EditorInterface.get_inspector()
	if native_inspector != null and native_inspector.get_edited_object() == target:
		native_inspector.edit(null)
	EditorInterface.inspect_object(target, "", true)

func _inspect_graph_element(node: Node) -> void:
	inspected_node = node
	var target: Object = node
	var flow_node := node as LoomNodeWidget
	if flow_node != null:
		if current_resource != null and (flow_node.node_template == "input" or flow_node.node_template == "output"):
			target = current_resource
		elif flow_node.settings != null:
			target = flow_node.settings
	_inspect_in_native(target)

func _get_native_inspector_edited_object() -> Object:
	var native_inspector := EditorInterface.get_inspector()
	if native_inspector == null:
		return native_inspector_target
	return native_inspector.get_edited_object()

func _graph_resource_contains_parameter(param: Object, parameters: Array) -> bool:
	for candidate in parameters:
		if candidate == param:
			return true
	return false

func _on_native_inspector_property_edited(prop_name: String) -> void:
	var edited_object := _get_native_inspector_edited_object()
	if edited_object == null:
		return
	if edited_object == editor_settings_proxy:
		return
	if current_resource != null:
		if edited_object == current_resource:
			_refresh_graph_resource_parameter_edit(prop_name)
			return
		if _graph_resource_contains_parameter(edited_object, current_resource.in_params):
			_refresh_graph_resource_parameter_edit("in_params")
			return
		if "out_params" in current_resource and _graph_resource_contains_parameter(edited_object, current_resource.out_params):
			_refresh_graph_resource_parameter_edit("out_params")
			return
	if inspected_node is LoomNodeWidget:
		var flow_node := inspected_node as LoomNodeWidget
		if edited_object == flow_node.settings or edited_object == flow_node:
			onNodePropertyChanged(prop_name)
			return
	if edited_object is GraphFrame or edited_object is GraphNode:
		queueSave()

func _on_graph_edit_node_deselected(node: Node) -> void:
	if inspected_node == node:
		inspected_node = null

func _ensure_search_add_node_popup() -> void:
	_menus.ensure_add_node_popup()


func _show_editor_settings_panel():
	if editor_settings_proxy == null:
		editor_settings_proxy = LoomEditorSettingsProxy.new()
	editor_settings_proxy.sync_from_editor(self)
	inspected_node = null
	_inspect_in_native(editor_settings_proxy)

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

func _save_editor_settings():
	var editor_settings := EditorInterface.get_editor_settings()
	if not editor_settings:
		return
	editor_settings.set_setting(EDITOR_SETTING_AUTO_REGEN, auto_regen)
	editor_settings.set_setting(EDITOR_SETTING_NATIVE_GRAPH_GRID, use_native_graph_grid)
	editor_settings.set_setting(EDITOR_SETTING_HIDE_INSPECTOR_TITLE, hide_inspector_title)
	editor_settings.set_setting(EDITOR_SETTING_HIDE_RESOURCE_BUILTIN_ROWS, hide_resource_builtin_rows)
	editor_settings.set_setting(EDITOR_SETTING_TRACK_EXTERNAL_EDITS, track_external_edits)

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

func _float_graph_panel():
	var current_window := get_window()
	var main_window := EditorInterface.get_base_control().get_window()
	if current_window and current_window != main_window:
		_focus_graph_panel_window()
		return

	var float_button := _get_dock_float_button()
	if not float_button:
		update_status_bar(LoomI18n.t("Could not float graph panel"))
		return
	if float_button.disabled:
		update_status_bar(LoomI18n.t("Graph panel floating is disabled"))
		return

	float_button.pressed.emit()
	await get_tree().process_frame
	_focus_graph_panel_window()

func _get_dock_float_button() -> Button:
	var editor_dock := _get_editor_dock()
	if not editor_dock:
		return null

	var tab_container := editor_dock.get_parent() as TabContainer
	if not tab_container:
		return null

	var tab_index := tab_container.get_tab_idx_from_control(editor_dock)
	if tab_index < 0:
		return null
	tab_container.set_current_tab(tab_index)
	tab_container.emit_signal("pre_popup_pressed")

	var popup := tab_container.get_popup()
	if not popup:
		return null
	return _find_dock_float_button(popup)
	
func _get_editor_dock() -> Control:
	var node: Node = self
	while node:
		var parent := node.get_parent()
		if parent is TabContainer and node is Control:
			return node as Control
		node = parent
	return null

func _find_dock_float_button(node: Node) -> Button:
	for child in node.get_children():
		var button := child as Button
		if button and not button.text.strip_edges().is_empty():
			return button
		var nested_button := _find_dock_float_button(child)
		if nested_button:
			return nested_button
	return null

func _focus_graph_panel_window():
	var current_window := get_window()
	var main_window := EditorInterface.get_base_control().get_window()
	if not current_window or current_window == main_window:
		update_status_bar(LoomI18n.t("Could not float graph panel"))
		return
	current_window.grab_focus()
	update_status_bar(LoomI18n.t("Graph panel floated"))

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

## Dock-wide hotkeys (D, A, Shift+A, T, E); see LoomEditorInput.handle_hotkey.
func _input(event: InputEvent):
	_input_handler.handle_hotkey(event)


func _refresh_inspector_if_showing_nodes(nodes: Array):
	for node in nodes:
		if not is_instance_valid(node) or not (node is LoomNodeWidget):
			continue
		if inspected_node == node or native_inspector_target == node or native_inspector_target == node.settings:
			_inspect_graph_element(node)
			return


## A: inspect the hovered node's data, or the selection's.
func _hotkey_toggle_inspect():
	_input_handler.toggle_inspect()


## Zooms and scrolls the canvas so every node is visible (F / Home).
func _zoom_to_fit():
	_input_handler.zoom_to_fit()


## Analyze a specific node (used by hover-based hotkeys).
func analyzeNode(node: LoomNodeWidget):
	if not data_inspector:
		return
	var prev_auto_regen := auto_regen
	var previous_node = data_inspector.node
	auto_regen = false
	# Toggle off: if analyzer is open on the same node
	if analyze_panel and analyze_panel.visible:
		if current_analyzed_node and node == current_analyzed_node:
			data_inspector.setNode(null)
			_set_analyze_panel_visible(false)
			auto_regen = prev_auto_regen
			regen_pending = false
			_refresh_inspector_if_showing_nodes([node])
			return
	data_inspector.setNode(null)
	data_inspector.setNode(node)
	markAllNodesAsDirty()
	node.refreshFromSettings()
	_set_analyze_panel_visible(true)
	current_analyzed_node = node
	auto_regen = prev_auto_regen
	regen_pending = false
	evalGraph()
	data_inspector.refresh()
	_refresh_inspector_if_showing_nodes([previous_node, node])
	if make_inspector_visible and make_inspector_visible.is_valid():
		make_inspector_visible.call()

func _set_analyze_panel_visible(visible: bool):
	if not analyze_panel:
		return
	analyze_panel.visible = visible
	if visible:
		analyze_panel.move_to_front()
	else:
		current_analyzed_node = null

func _mark_status_counts_dirty() -> void:
	status_counts_dirty = true

func _refresh_status_counts() -> void:
	if not status_counts_dirty:
		return
	status_nodes_count = 0
	for child in gedit.get_children():
		if child is GraphNode:
			status_nodes_count += 1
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

func _on_in_params_changed():
	if current_resource:
		_nodes.register_graph_parameters()
		if native_inspector_target == current_resource:
			_inspect_in_native(current_resource)

func _refresh_graph_resource_parameter_edit(prop_name: String) -> bool:
	if (
		prop_name != "in_params"
		and prop_name != "out_params"
		and not prop_name.begins_with("in_params")
		and not prop_name.begins_with("out_params")
	):
		return false
	if not current_resource:
		return false

	current_resource.emit_changed()
	current_resource.in_params_changed.emit()
	for node in getAllNodes():
		var is_graph_parameter_node = (
			node.node_template == "input"
			or node.node_template == "output"
			or node.node_template.begins_with("input_")
			or node.node_template.begins_with("output_")
		)
		if is_graph_parameter_node:
			node.initFromScript()
			node.refreshFromSettings()
			refreshSignalsInputArgs(node)
	queueSave()
	queueRegen()
	return true

func notifyGraphParametersEdited(prop_name: String):
	_refresh_graph_resource_parameter_edit(prop_name)

func onNodePropertyChanged( prop_name : String):
	if _refresh_graph_resource_parameter_edit(prop_name):
		return
	if inspected_node and inspected_node is GraphNode:
		#print( "Node %s.%s has changed" % [ inspected_node.name, prop_name ])
		inspected_node.onPropChanged( prop_name )
		inspected_node.refreshFromSettings()
		if inspected_node is LoomNodeWidget and (inspected_node.node_template == "input" or inspected_node.node_template.begins_with("input_")):
			if prop_name == "name" or prop_name == "data_type":
				normalizeDynamicNodeTemplate(inspected_node)
				syncGraphParameters()
		elif inspected_node is LoomNodeWidget and (inspected_node.node_template == "output" or inspected_node.node_template.begins_with("output_")):
			if prop_name == "name" or prop_name == "data_type":
				normalizeDynamicNodeTemplate(inspected_node)
				syncGraphOutputs()
		elif inspected_node is LoomNodeWidget and (inspected_node.node_template == "set_variable" or inspected_node.node_template == "get_variable"):
			if inspected_node.node_template == "set_variable" and prop_name == "variable_name":
				var variable_name := String(inspected_node.settings.variable_name).strip_edges()
				ensureSetVariableNameUnique(inspected_node)
				_inspect_graph_element(inspected_node)
			if prop_name == "variable_name" or prop_name == "node_color":
				refreshVariableNodes()
		queueSave()
		queueRegen()

func getSelectedFrames() -> Array[GraphFrame]:
	return _frames.live_frames().filter(func(frame: GraphFrame) -> bool: return frame.selected)

func deleteFrames( frames : Array[GraphFrame] ):
	for frame in frames:
		_frames.retire(frame)
	if not frames.is_empty():
		_mark_status_counts_dirty()

func getSelectedNodes() -> Array[GraphNode]:
	var selected: Array[GraphNode] = []
	for element in _history.live_elements():
		if element is GraphNode and element.selected:
			selected.append(element)
	return selected

func _get_selected_graph_element_names() -> Array:
	return _history.selected_names()

func _clear_graph_selection():
	_history.select_only([])

func _restore_graph_selection(selected_names: Array):
	_history.select_only(selected_names)

## Removes nodes from the canvas with their wires (no undo step).
func deleteNodes( nodes : Array[GraphNode] ):
	_history.delete_nodes(nodes)

func deleteGraphElementsAndRefresh( nodes : Array[GraphNode], frames : Array[GraphFrame] ):
	_history.delete_elements(nodes, frames)

## Deletes the selected nodes and frames as one undo step.
func deleteSelectedNodes():
	_history.delete_selection()

func queueSave():
	_set_current_graph_dirty(true)
	save_pending = true
	save_pending_delay = SAVE_DEBOUNCE_SECONDS

## Asks for a preview run on the next frame, if auto-regenerate is on.
func queueRegen():
	_evaluation.request(false)

## Asks for a preview run on the next frame whatever the auto-regenerate setting.
func queueForcedRegen():
	_evaluation.request(true)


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

func setOnOverInParam( row ):
	popup_on_over_input = row

func refreshSignalsInputArgs( node ):
	for child in node.get_children():
		var row = child as LoomPortRow
		if not row or not row.is_parameter():
			continue
		if row.input_hover_started.get_connections().is_empty():
			row.input_hover_started.connect( setOnOverInParam.bind( row ) )
		if row.input_hover_ended.get_connections().is_empty():
			row.input_hover_ended.connect( setOnOverInParam.bind( null ) )

## Builds a node of [param node_template] named [param node_name] at the drop
## position and puts it on the canvas, without an undo step. Returns null (with
## an error) when the template is unknown.
func addNodeFromTemplate( node_template, node_name : String, settings = null, initialize := true ):
	return _nodes.build(node_template, node_name, settings, initialize)

func _has_input_node_named(uname: String) -> bool:
	return _nodes.has_parameter_node_named(uname, true)

func _has_output_node_named(uname: String) -> bool:
	return _nodes.has_parameter_node_named(uname, false)

func _is_multi_port_flow_node(node: LoomNodeWidget) -> bool:
	return node != null and node.element != null and node.element.has_method("is_multi_port") and node.element.is_multi_port()


## Slot type used to decide whether two typed ports connect: Int64 counts as
## Int and Double as Float (node settings are GDScript int / float, so their
## parameter ports are typed Int / Float, and an Int64 or Double graph input
## feeds them as is). Every other type only matches itself.
static func connection_type_family( slot_type : int ) -> int:
	match slot_type:
		LoomData.DataType.Int64:
			return LoomData.DataType.Int
		LoomData.DataType.Double:
			return LoomData.DataType.Float
	return slot_type

## Whether a hand-drawn wire from [param src]:[param src_port] to
## [param dst]:[param dst_port] is allowed (ports exist, types compatible).
## Pushes a warning saying why when it is not.
func canConnect( src : LoomNodeWidget, src_port : int, dst : LoomNodeWidget, dst_port : int ):
	return _wires.can_connect(src, src_port, dst, dst_port)


func _sync_graph_parameters_for_node_template(node_template: String):
	if _Nodes.is_input_template(node_template):
		syncGraphParameters()
	elif _Nodes.is_output_template(node_template):
		syncGraphOutputs()

func _get_added_node_undo_data(node: LoomNodeWidget) -> Dictionary:
	return _nodes.describe_added(node)


## Redo target of "Add Node".
func _restore_added_node(node_data: Dictionary, connections: Array, selected_names: Array, restored_name_counter: int):
	_nodes.restore_added(node_data, connections, selected_names, restored_name_counter)

## Undo target of "Add Node".
func _remove_added_node(node_name: StringName, selected_names: Array, restored_name_counter: int, had_connections := false):
	_nodes.remove_added(node_name, selected_names, restored_name_counter, had_connections)

## Adds a node of [param node_template] as one undo step, selected, wired to a
## dropped wire's port when there is one.
func addNode( node_template, settings = null ):
	return _nodes.add_with_undo(node_template, settings)

## Splices a reroute node into [param conn] at [param local_position] (one undo step).
func insertRerouteOnConnection(conn: Dictionary, local_position: Vector2) -> LoomNodeWidget:
	return _nodes.insert_reroute(conn, local_position)


func _on_graph_edit_gui_input(event):
	_input_handler.handle_canvas_input(event)


func analyzeSelection():
	if not data_inspector:
		return
	var nodes = getSelectedNodes()
	var prev_auto_regen := auto_regen
	var previous_node = data_inspector.node
	auto_regen = false
	# Toggle off: if analyzer is open and user re-runs Analyze on the same node (or with no node selected).
	if analyze_panel and analyze_panel.visible:
		if nodes.size() != 1 or (current_analyzed_node and nodes[0] == current_analyzed_node):
			data_inspector.setNode(null)
			_set_analyze_panel_visible(false)
			auto_regen = prev_auto_regen
			regen_pending = false
			_refresh_inspector_if_showing_nodes([previous_node])
			return
	if nodes.size() != 1:
		data_inspector.setNode(null)
		_set_analyze_panel_visible(false)
		auto_regen = prev_auto_regen
		regen_pending = false
		_refresh_inspector_if_showing_nodes([previous_node])
		return
	var node = nodes[0]
	# Force rebind so repeated Analyze on the same node stays active.
	data_inspector.setNode(null)
	data_inspector.setNode(node)
	markAllNodesAsDirty()
	node.refreshFromSettings()
	_set_analyze_panel_visible(true)
	current_analyzed_node = node
	auto_regen = prev_auto_regen
	regen_pending = false
	evalGraph()
	data_inspector.refresh()
	_refresh_inspector_if_showing_nodes([previous_node, node])
	if make_inspector_visible and make_inspector_visible.is_valid():
		make_inspector_visible.call()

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

func _on_graph_edit_node_selected(node):
	prepare_graph_for_interaction()
	inspected_node = node
	if inspected_node:
		_inspect_graph_element(inspected_node)

	update_status_bar()

## Declares a new graph input parameter.
func registerAsParameter( name : String, data_type : LoomData.DataType ):
	_nodes.declare_input(name, data_type)

## Makes the graph's in_params match the Input nodes on the canvas.
func syncGraphParameters():
	_nodes.sync_parameters(true)

## Makes the graph's out_params match the Output nodes on the canvas.
func syncGraphOutputs():
	_nodes.sync_parameters(false)

func _on_in_popup_menu_pressed( id: int, row : LoomPortRow ) -> void:
	if id == IDM_PROMOTE_TO_PARAMETER and row != null:
		_nodes.promote_to_parameter(row)

func _on_graph_edit_delete_nodes_request(node_names : Array):
	_history.delete_named(node_names)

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

## Adds an Input node for graph input [param id] (index into in_params).
func _on_inputs_menu_id_pressed(id: int):
	return _nodes.add_parameter_node(id, true)

## Adds an Output node for graph output [param id] (index into out_params).
func _on_outputs_menu_id_pressed(id: int):
	return _nodes.add_parameter_node(id, false)


## Moves the selected nodes into a new subgraph resource and replaces them
## with a Subgraph node (one undo step); see loom_editor_collapse.gd.
func collapse_selected_to_subgraph():
	_collapse.collapse()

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


## A read-only report of what repair_graph_integrity() would fix.
func audit_graph_health() -> Dictionary:
	return _integrity.health()


## Rebuilds the comment frames from the resource; returns how many it describes.
func resync_comment_frames_from_resource() -> int:
	return _frames.rebuild_from_resource()


func _detach_node_from_comment_frames(node_name: StringName) -> void:
	_frames.detach_node_everywhere(node_name)


func _retire_graph_frame(frame: GraphFrame) -> void:
	_frames.retire(frame)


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


## Removes a wire (no undo step); its consumer is marked dirty.
func disconnect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.unlink(from_node, from_port, to_node, to_port)

## Draws a wire between two nodes on the canvas (no undo step); its consumer
## is marked dirty. Ignored when either node is missing.
func connect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.link(from_node, from_port, to_node, to_port)


func _on_graph_edit_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.request_connection(from_node, from_port, to_node, to_port)

## [code][[from_node, from_port], ...][/code] wired into the input port.
func get_connected_sources(to_node: StringName, to_port: int) -> Array:
	return _wires.sources_of(to_node, to_port)

func is_node_port_connected( to_node: StringName, to_port: int ) -> bool:
	return not _wires.sources_of(to_node, to_port).is_empty()


func _on_graph_edit_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_wires.request_disconnection(from_node, from_port, to_node, to_port)

## A wire dragged out of an output and dropped on empty canvas: the add-node
## popup opens there, listing nodes with a matching input, and the picked node
## gets wired to that output.
func _on_graph_edit_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	auto_connect_to_node = ""
	auto_connect_from_node = from_node
	auto_connect_from_port = from_port
	_on_graph_edit_popup_request(release_position)

## The mirror case: a wire dragged out of an input.
func _on_graph_edit_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	auto_connect_from_node = ""
	auto_connect_to_node = to_node
	auto_connect_to_port = to_port
	_on_graph_edit_popup_request(release_position)


## Every node widget on the canvas, in canvas order.
func getAllNodes() -> Array[ LoomNodeWidget ]:
	var nodes: Array[LoomNodeWidget] = []
	for child in gedit.get_children():
		if child is LoomNodeWidget:
			nodes.append(child)
	return nodes

func getSetVariableNodes(variable_name: String = "", exclude_node: LoomNodeWidget = null) -> Array[LoomNodeWidget]:
	var nodes : Array[LoomNodeWidget] = []
	var requested_name := variable_name.strip_edges()
	for node in getAllNodes():
		if node == exclude_node:
			continue
		if node.node_template != "set_variable" or not node.settings or not ("variable_name" in node.settings):
			continue
		var set_name := String(node.settings.variable_name).strip_edges()
		if set_name.is_empty():
			continue
		if not requested_name.is_empty() and set_name != requested_name:
			continue
		nodes.append(node)
	return nodes

func getGetVariableNodes(variable_name: String = "") -> Array[LoomNodeWidget]:
	var nodes : Array[LoomNodeWidget] = []
	var requested_name := variable_name.strip_edges()
	if requested_name.is_empty():
		return nodes
	for node in getAllNodes():
		if node.node_template != "get_variable" or not node.settings or not ("variable_name" in node.settings):
			continue
		var get_name := String(node.settings.variable_name).strip_edges()
		if get_name == requested_name:
			nodes.append(node)
	nodes.sort_custom(func(a: LoomNodeWidget, b: LoomNodeWidget) -> bool:
		return String(a.name) < String(b.name)
	)
	return nodes

func flash_linked_get_variable_nodes(set_node: LoomNodeWidget) -> void:
	if set_node == null or not is_instance_valid(set_node):
		return
	if set_node.node_template != "set_variable":
		return
	var variable_name := LoomVariableEval.variable_name_from_node(set_node)
	if variable_name.is_empty():
		return
	for get_node in getGetVariableNodes(variable_name):
		_flash_graph_node_white_twice(get_node)

func flash_linked_set_variable_nodes(get_node: LoomNodeWidget) -> void:
	if get_node == null or not is_instance_valid(get_node):
		return
	if get_node.node_template != "get_variable":
		return
	var variable_name := LoomVariableEval.variable_name_from_node(get_node)
	if variable_name.is_empty():
		return
	for set_node in getSetVariableNodes(variable_name):
		_flash_graph_node_white_twice(set_node)

func _flash_graph_node_white_twice(node: CanvasItem) -> void:
	if node == null or not is_instance_valid(node):
		return
	if _variable_link_flash_tweens.has(node):
		var old_tween: Tween = _variable_link_flash_tweens[node]
		if old_tween and old_tween.is_valid():
			old_tween.kill()
		_variable_link_flash_tweens.erase(node)
	var base_modulate := node.modulate
	var flash_modulate := Color(
		minf(base_modulate.r + 0.55, 2.0),
		minf(base_modulate.g + 0.55, 2.0),
		minf(base_modulate.b + 0.55, 2.0),
		base_modulate.a,
	)
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	_variable_link_flash_tweens[node] = tween
	for _i in VARIABLE_LINK_FLASH_COUNT:
		tween.tween_property(node, "modulate", flash_modulate, VARIABLE_LINK_FLASH_UP_SEC)
		tween.tween_property(node, "modulate", base_modulate, VARIABLE_LINK_FLASH_DOWN_SEC)
	tween.finished.connect(func() -> void:
		if is_instance_valid(node):
			node.modulate = base_modulate
		_variable_link_flash_tweens.erase(node)
	, CONNECT_ONE_SHOT)

func _set_variable_name_exists(variable_name: String, exclude_node: LoomNodeWidget = null) -> bool:
	return not getSetVariableNodes(variable_name, exclude_node).is_empty()

func getUniqueSetVariableName(base_name: String, exclude_node: LoomNodeWidget = null) -> String:
	var root_name := base_name.strip_edges()
	if root_name.is_empty():
		root_name = "variable"
	if not _set_variable_name_exists(root_name, exclude_node):
		return root_name

	var index := 2
	while true:
		var candidate := "%s_%d" % [root_name, index]
		if not _set_variable_name_exists(candidate, exclude_node):
			return candidate
		index += 1
	return root_name

func ensureSetVariableNameUnique(node: LoomNodeWidget, refresh_node := true) -> String:
	if node == null or node.node_template != "set_variable" or not node.settings or not ("variable_name" in node.settings):
		return ""
	var variable_name := String(node.settings.variable_name).strip_edges()
	var unique_variable_name := getUniqueSetVariableName(variable_name, node)
	if unique_variable_name == variable_name:
		return unique_variable_name
	node.settings.variable_name = unique_variable_name
	if refresh_node:
		if node.settings is Resource:
			node.settings.emit_changed()
		elif node.is_inside_tree():
			node.refreshFromSettings()
	return unique_variable_name

func findSetVariableNode(variable_name: String) -> LoomNodeWidget:
	for node in getSetVariableNodes(variable_name):
		return node
	return null

func panToGraphNode(node: GraphNode, select_node: bool = false) -> bool:
	if node == null or not is_instance_valid(node) or gedit == null:
		return false
	if select_node:
		for selected_node in getSelectedNodes():
			selected_node.selected = false
		for selected_frame in getSelectedFrames():
			selected_frame.selected = false
		node.selected = true
		_inspect_graph_element(node)
	node.visible = true
	var target_center := node.position_offset + node.size * 0.5
	gedit.scroll_offset = target_center * gedit.zoom - gedit.size * 0.5
	return true

func focusSetVariableNode(variable_name: String) -> bool:
	var node := findSetVariableNode(variable_name)
	if node == null:
		update_status_bar("Set variable not found: %s" % variable_name)
		return false
	panToGraphNode(node, true)
	update_status_bar("Located set variable: %s" % variable_name)
	return true

func focusGetVariableNode(get_node: GraphNode) -> bool:
	if get_node == null or not is_instance_valid(get_node):
		return false
	panToGraphNode(get_node, false)
	var label := get_node.name
	if get_node is LoomNodeWidget and get_node.has_method("getTitle"):
		label = String(get_node.call("getTitle"))
	update_status_bar(LoomI18n.t("Located get: %s") % label)
	return true

func getSetVariableDefinitions() -> Array[Dictionary]:
	var definitions_by_name := {}
	for node in getSetVariableNodes():
		var variable_name := String(node.settings.variable_name).strip_edges()
		definitions_by_name[variable_name] = node.settings.node_color
	var names = definitions_by_name.keys()
	names.sort()
	var definitions : Array[Dictionary] = []
	for variable_name in names:
		definitions.append({
			"name": variable_name,
			"color": definitions_by_name[variable_name],
		})
	return definitions

func getSetVariableColor(variable_name: String) -> Color:
	var requested_name := variable_name.strip_edges()
	for node in getSetVariableNodes(requested_name):
		return node.settings.node_color
	return Color("22d3ee")

func refreshVariableNodes() -> void:
	for node in getAllNodes():
		if node.node_template != "set_variable" and node.node_template != "get_variable":
			continue
		if node.element.has_method("refreshVariableChoices"):
			node.element.refreshVariableChoices()
		node.dirty = true
		node.refreshFromSettings()


## name -> runtime element for every node in the dock: what the editor's
## EvaluationContext.gedit_nodes_by_name holds.
func get_element_map() -> Dictionary:
	return _Evaluation.element_map(getAllNodes())


## Runs the dirty part of the graph now, before returning.
func evalGraph():
	_evaluation.run_now()

## Runs the dirty part of the graph spread over frames (what auto-regenerate uses).
func evalGraphAsync() -> void:
	await _evaluation.run_spread()

func _on_button_reload_pressed() -> void:
	if graph_reload_in_progress:
		return
	await _reload_current_graph_with_loading()

func _reload_current_graph_with_loading() -> void:
	if graph_reload_in_progress:
		return
	if not current_resource:
		scanAvailableNodesIfNeeded()
		return

	graph_reload_in_progress = true
	_set_graph_loading_progress("Reloading Graph...", 8.0)
	await get_tree().process_frame
	_set_graph_loading_progress("Refreshing Resource...", 18.0)
	_refresh_active_tab_resource_from_disk()
	_set_graph_loading_progress("Scanning Nodes...", 24.0)
	scanAvailableNodesIfNeeded()
	_set_graph_loading_progress("Clearing Graph...", 34.0)
	_clear_ui_nodes()
	if _should_use_fast_graph_load(current_resource):
		LoomNodeIO.loadFromResource(self)
	else:
		await LoomNodeIO.loadFromResourceWithProgress(self, Callable(self, "_set_graph_loading_progress"))
	_set_graph_loading_progress("Finalizing Graph...", 96.0)
	repair_graph_integrity()
	ctx.graph = current_resource
	ctx.owner = resource_owner
	ctx.gedit_nodes_by_name = get_element_map()
	markAllNodesAsDirty()
	queueForcedRegen()
	update_status_bar()
	_set_graph_loading_progress("Graph Loaded", 100.0)
	await get_tree().process_frame
	_hide_graph_loading()
	graph_reload_in_progress = false

func _on_node_registry_changed() -> void:
	if current_resource and save_pending:
		saveResource()
	scanAvailableNodes(true)
	if not current_resource:
		return
	_clear_ui_nodes()
	LoomNodeIO.loadFromResource(self)
	ctx.graph = current_resource
	ctx.owner = resource_owner
	ctx.gedit_nodes_by_name = get_element_map()
	markAllNodesAsDirty()
	queueRegen()
	update_status_bar()

func _on_button_analyze_pressed() -> void:
	analyzeSelection()

func _on_button_save_pressed() -> void:
	ensureCurrentResource()
	if not current_resource:
		push_error("No resource to save.")
		return
	var direct_path := _get_direct_save_path_for_resource(current_resource)
	if not direct_path.is_empty():
		_save_current_resource_to_path(direct_path)
		return
	if _save_current_resource_via_scene():
		return
	_show_save_graph_dialog()


func _on_button_browse_pressed() -> void:
	if _is_graph_panel_floating():
		_embed_floating_graph_panel_if_needed()
		call_deferred("_finish_button_browse_pressed")
		return
	_finish_button_browse_pressed()


func _finish_button_browse_pressed() -> void:
	ensureCurrentResource()
	if not current_resource:
		return
	var path := String(current_resource.resource_path)
	if path.is_empty():
		update_status_bar(LoomI18n.t("Save the resource before revealing it in the file system."))
		return
	var fs_dock := EditorInterface.get_file_system_dock()
	if fs_dock == null:
		update_status_bar(LoomI18n.t("File system dock is unavailable."))
		return
	fs_dock.navigate_to_path(path)
	update_status_bar(LoomI18n.t("Revealed in FileSystem: %s") % path.get_file())


func markAllNodesAsDirty():
	_evaluation.mark_all_dirty()


func _on_button_regenerate_pressed() -> void:
	_evaluation.regenerate_all()

func _on_auto_regen_toggled(toggled_on: bool) -> void:
	auto_regen = toggled_on
	var auto_regen_checkbox := toolbar_hbox.get_node_or_null("AutoRegen") as CheckBox
	if auto_regen_checkbox and auto_regen_checkbox.button_pressed != toggled_on:
		auto_regen_checkbox.set_pressed_no_signal(toggled_on)
	if not toggled_on:
		regen_pending = false
		regen_requested_while_running = false
	_save_editor_settings()

func _on_button_inputs_pressed():
	_show_graph_inputs_panel()

func _show_graph_inputs_panel():
	ensureCurrentResource()
	inspected_node = null
	_clear_graph_selection()
	if current_resource:
		_inspect_in_native(current_resource)

# Cut/Copy/Paste/Dupe
func _on_graph_edit_copy_nodes_request():
	LoomNodeIO.copySelectionToClipboard( self )

func _on_graph_edit_cut_nodes_request():
	_on_graph_edit_copy_nodes_request()
	deleteSelectedNodes()

func _on_graph_edit_paste_nodes_request():
	LoomNodeIO.pasteNodeFromClipboard( self )

func _on_graph_edit_duplicate_nodes_request():
	LoomNodeIO.duplicateSelecteddNodes( self )

## Called by plugin.gd whenever the editor's undo history changes. Our own
## actions suppress the next call (they already queued what they need).
func onEditorSceneChanged():
	if suppress_next_editor_scene_changed:
		suppress_next_editor_scene_changed = false
		return
	_evaluation.on_scene_changed()

func _suppress_next_editor_scene_changed() -> void:
	suppress_next_editor_scene_changed = true
	call_deferred("_clear_editor_scene_changed_suppression")

func _clear_editor_scene_changed_suppression() -> void:
	suppress_next_editor_scene_changed = false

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

## The whole canvas as an undo state; see loom_editor_history.gd.
func get_graph_snapshot() -> Dictionary:
	return _history.snapshot()

func get_graph_element_positions() -> Dictionary:
	return _history.positions()

## Empties the canvas (no undo step).
func clear_graph():
	_history.clear()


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

## Undo/redo target of wire edits: removes, then adds, the described wires.
func apply_connections_change(conns_to_remove: Array, conns_to_add: Array):
	_wires.apply_change(conns_to_remove, conns_to_add)
