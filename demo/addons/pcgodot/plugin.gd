@tool
extends EditorPlugin

## The PCGODOT editor plugin.
##
## Owns the graph editor dock (a bottom-panel EditorDock placed right after the
## Shader Editor tab), keeps it showing the graph of the LoomGraphNode3D
## selected in the scene, opens graph resources activated in the FileSystem
## dock, and registers the addon's inspector plugins and project settings.

const LoomEditorDockScript := preload("res://addons/pcgodot/flow_editor_dock.gd")

const _GRAPH_EDITOR_SCENE := "res://addons/pcgodot/flow_editor.tscn"
const _INSPECTOR_PLUGIN_SCRIPTS: Array[String] = [
	"res://addons/pcgodot/graph_input_parameter_inspector.gd",
	"res://addons/pcgodot/node_settings_inspector_plugin.gd",
]

const _SHADER_DOCK_ICON := &"ShaderDock"
# Tab titles of the Shader Editor, for editor builds whose dock has no icon name.
const _SHADER_DOCK_TITLES: Array[String] = ["Shader Editor", "着色器编辑器"]
const _FLOW_DOCK_LAYOUT_KEY := "LoomNodesEditor_GraphDock_Bottom"
const _DOCK_MINIMUM_SIZE := Vector2(460, 300)

const _BOTTOM_DOCK_PLACE_RETRY_INTERVAL_SEC := 0.5
const _BOTTOM_DOCK_PLACE_MAX_RETRIES := 120
# The editor keeps rearranging its bottom panel for a while after start-up and
# after a layout change: the dock's place is re-checked during this window.
const _DOCK_LAYOUT_WATCH_MS := 120000
const _DOCK_LAYOUT_WATCH_INTERVAL_MS := 200

## The graph editor (flow_editor.tscn) and the EditorDock that hosts it.
var graph_dock: Control
var graph_dock_wrapper: EditorDock

var undo_redo: EditorUndoRedoManager
# Resolved in _enter_tree; null in headless/--import runs where there is no
# editor selection, so every use must null-guard.
var selection : EditorSelection = null

var _inspector_plugins: Array[EditorInspectorPlugin] = []
# Adds data tables / JSON assets named by graphs to exported games.
var _export_plugin: EditorExportPlugin = null

# The selected LoomGraphNode3D whose graph_node_changed signal is followed.
var _watched_node: Node = null
# Instance id of the scene root last seen by _process (0: no scene).
var _scene_root_id := 0

var _placement_retries_left := 0
var _placement_retry_queued := false
var _layout_watch_started_ms := 0
var _layout_watch_checked_ms := 0
# The editor's bottom-panel TabContainer, once found.
var _bottom_tabs: TabContainer = null


# ---------------------------------------------------------------------------
# Project settings
# ---------------------------------------------------------------------------

## Registers the addon's project settings (property info is not persisted, so
## this runs every editor session): pcgodot/node_directories,
## pcgodot/quality_level and pcgodot/limits/*. The quality nodes also register the latter the
## first time one is instantiated, which is too late for Project Settings.
static func register_project_settings() -> void:
	# Values saved under the old flow_nodes/* names must be copied before the
	# settings are registered, because registering gives each new name its default.
	LoomProjectSettings.adopt_legacy()
	LoomNodeRegistry.ensure_project_setting()
	LoomLimits.ensure_project_settings()
	# Loaded lazily: a node script must not be the first addon script compiled.
	load("res://addons/pcgodot/nodes/runtime_quality_branch.gd").ensure_project_setting()


# ---------------------------------------------------------------------------
# Plugin life cycle
# ---------------------------------------------------------------------------

func _enable_plugin() -> void:
	register_project_settings()

func _enter_tree():
	register_project_settings()
	LoomProjectSettings.migrate_and_save()
	# The dock is handed the undo manager when it is created.
	undo_redo = get_undo_redo()
	_restart_layout_watch()
	_ensure_graph_dock()

	for script_path in _INSPECTOR_PLUGIN_SCRIPTS:
		var inspector: EditorInspectorPlugin = load(script_path).new()
		add_inspector_plugin(inspector)
		_inspector_plugins.append(inspector)

	_export_plugin = load("res://addons/pcgodot/editor/loom_export_plugin.gd").new()
	add_export_plugin(_export_plugin)

	# Fires whenever the undo/redo history gains or replays a step.
	_set_connected(undo_redo.history_changed, _on_history_changed, true)

	# Files changed on disk behind the editor's back (git, external tools).
	var filesystem := EditorInterface.get_resource_filesystem()
	if filesystem:
		_set_connected(filesystem.filesystem_changed, _on_filesystem_changed, true)
		_set_connected(filesystem.resources_reimported, _on_resources_reimported, true)

	if not _follow_editor_selection():
		push_warning("PCGODOT: EditorSelection unavailable in _enter_tree; selection sync disabled until editor is ready.")

	set_process(true)

func _ready():
	if _follow_editor_selection():
		_selection_changed()

func _exit_tree():
	setWatchedNode(null)
	if undo_redo:
		_set_connected(undo_redo.history_changed, _on_history_changed, false)
	var filesystem := EditorInterface.get_resource_filesystem()
	if filesystem:
		_set_connected(filesystem.filesystem_changed, _on_filesystem_changed, false)
		_set_connected(filesystem.resources_reimported, _on_resources_reimported, false)
	# Removed in reverse order of registration.
	while not _inspector_plugins.is_empty():
		remove_inspector_plugin(_inspector_plugins.pop_back())
	if _export_plugin != null:
		remove_export_plugin(_export_plugin)
		_export_plugin = null
	_remove_graph_dock()
	if selection:
		_set_connected(selection.selection_changed, _selection_changed, false)

func _process( _elapsed : float ):
	_watch_graph_dock_placement()
	var scene_root := EditorInterface.get_edited_scene_root()
	var root_id := scene_root.get_instance_id() if scene_root != null else 0
	if root_id != _scene_root_id:
		_scene_root_id = root_id
		on_scene_changed(scene_root)

func _save_external_data():
	if _has_valid_graph_dock() and graph_dock.has_method("saveResource"):
		graph_dock.saveResource()

func _set_window_layout(_configuration: ConfigFile) -> void:
	_reconcile_graph_dock_after_editor_layout.call_deferred()

# Connects or disconnects `handler`, whatever the current state.
static func _set_connected(source: Signal, handler: Callable, connected: bool) -> void:
	if source.is_connected(handler) == connected:
		return
	if connected:
		source.connect(handler)
	else:
		source.disconnect(handler)

# Resolves the editor selection and listens to it. False while the editor has none.
func _follow_editor_selection() -> bool:
	if selection == null:
		selection = EditorInterface.get_selection()
	if selection == null:
		return false
	_set_connected(selection.selection_changed, _selection_changed, true)
	return true


# ---------------------------------------------------------------------------
# The dock
# ---------------------------------------------------------------------------

func _has_valid_graph_dock() -> bool:
	return is_instance_valid(graph_dock) and is_instance_valid(graph_dock_wrapper)

func _graph_dock_uses_bottom_slot() -> bool:
	return _has_valid_graph_dock() and graph_dock_wrapper.default_slot == EditorDock.DOCK_SLOT_BOTTOM

func _graph_dock_is_on_bottom_panel() -> bool:
	if not _has_valid_graph_dock():
		return false
	var tabs := _find_bottom_tabs()
	return (
		tabs != null
		and graph_dock_wrapper.get_parent() == tabs
		and tabs.get_tab_idx_from_control(graph_dock_wrapper) >= 0
	)

func _create_graph_dock() -> void:
	var scene: PackedScene = load(_GRAPH_EDITOR_SCENE)
	graph_dock = scene.instantiate() as Control
	if graph_dock == null:
		push_error("PCGODOT: %s did not create the graph editor; the dock is unavailable." % _GRAPH_EDITOR_SCENE)
		return
	var title := LoomI18n.t("PCGODOT")
	graph_dock.name = title
	# Also for a dock recreated after a layout change, which would otherwise
	# edit without undo.
	graph_dock.undo_redo = undo_redo

	var wrapper: EditorDock = LoomEditorDockScript.new()
	wrapper.title = title
	wrapper.layout_key = _FLOW_DOCK_LAYOUT_KEY
	wrapper.default_slot = EditorDock.DOCK_SLOT_BOTTOM
	wrapper.available_layouts = EditorDock.DOCK_LAYOUT_HORIZONTAL | EditorDock.DOCK_LAYOUT_FLOATING
	wrapper.transient = false
	wrapper.global = false
	wrapper.custom_minimum_size = _DOCK_MINIMUM_SIZE * EditorInterface.get_editor_scale()
	wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrapper.add_child(graph_dock)
	graph_dock_wrapper = wrapper
	add_dock(wrapper)
	_fit_graph_dock_in_wrapper.call_deferred()

func _remove_graph_dock() -> void:
	if is_instance_valid(graph_dock_wrapper):
		remove_dock(graph_dock_wrapper)
		# Frees the graph editor with it.
		graph_dock_wrapper.queue_free()
	elif is_instance_valid(graph_dock):
		# A graph editor that lost its wrapper.
		if graph_dock.get_parent() != null:
			graph_dock.get_parent().remove_child(graph_dock)
		graph_dock.queue_free()
	graph_dock = null
	graph_dock_wrapper = null

# Drops the dock and builds a fresh one showing the current selection.
func _recreate_graph_dock() -> void:
	_remove_graph_dock()
	_create_graph_dock()
	_restart_layout_watch()
	_selection_changed.call_deferred()

# Makes sure there is a usable dock on the bottom panel: rebuilds one that is
# broken (no wrapper, a layout from an older version of the scene, or moved to
# another slot) and re-places one that left its tab position.
func _ensure_graph_dock() -> void:
	var usable := (
		_has_valid_graph_dock()
		and LoomEditorChrome.is_valid_layout(graph_dock)
		and _graph_dock_uses_bottom_slot()
	)
	if not usable:
		var had_dock := is_instance_valid(graph_dock) or is_instance_valid(graph_dock_wrapper)
		_remove_graph_dock()
		_create_graph_dock()
		if had_dock:
			_selection_changed.call_deferred()
	elif not _graph_dock_is_on_bottom_panel():
		_schedule_graph_dock_placement()

func _fit_graph_dock_in_wrapper() -> void:
	if not _has_valid_graph_dock():
		return
	if graph_dock_wrapper.has_method("_apply_panel_fill_layout"):
		graph_dock_wrapper.call("_apply_panel_fill_layout", EditorDock.DOCK_LAYOUT_HORIZONTAL)
	_schedule_graph_dock_placement()

func _reconcile_graph_dock_after_editor_layout() -> void:
	_ensure_graph_dock()
	if not _has_valid_graph_dock():
		return
	_restart_layout_watch()
	_schedule_graph_dock_placement()
	_fit_graph_dock_in_wrapper.call_deferred()

func _make_graph_dock_visible() -> void:
	if not _has_valid_graph_dock():
		return
	var tabs := graph_dock_wrapper.get_parent() as TabContainer
	if tabs != null:
		var tab_index := tabs.get_tab_idx_from_control(graph_dock_wrapper)
		if tab_index >= 0:
			tabs.set_current_tab(tab_index)
	var window := graph_dock_wrapper.get_window()
	if window != null:
		window.grab_focus()
	graph_dock.grab_focus()


# ---------------------------------------------------------------------------
# Tab position: right after the Shader Editor
# ---------------------------------------------------------------------------

static func _is_shader_dock(control: Node) -> bool:
	return control is EditorDock and (control as EditorDock).icon_name == _SHADER_DOCK_ICON

# The TabContainer holding the Shader Editor dock, i.e. the editor's bottom
# panel. The editor exposes no accessor, so it is searched for once and kept.
func _find_bottom_tabs() -> TabContainer:
	if is_instance_valid(_bottom_tabs) and _bottom_tabs.is_inside_tree():
		return _bottom_tabs
	_bottom_tabs = null
	var base := EditorInterface.get_base_control()
	if base != null:
		_bottom_tabs = _find_shader_dock_tabs_under(base)
	return _bottom_tabs

static func _find_shader_dock_tabs_under(node: Node) -> TabContainer:
	if _is_shader_dock(node) and node.get_parent() is TabContainer:
		return node.get_parent() as TabContainer
	for child in node.get_children():
		var found := _find_shader_dock_tabs_under(child)
		if found != null:
			return found
	return null

static func _shader_editor_tab_index(tabs: TabContainer) -> int:
	for index in tabs.get_tab_count():
		if _is_shader_dock(tabs.get_tab_control(index)) or tabs.get_tab_title(index) in _SHADER_DOCK_TITLES:
			return index
	return -1

# Moves the dock's tab to `target_index` without the TabContainer announcing a
# tab change (which would switch the visible bottom panel).
static func _move_dock_to_tab_index(dock: EditorDock, tabs: TabContainer, target_index: int) -> void:
	var anchor := tabs.get_tab_control(clampi(target_index, 0, tabs.get_tab_count() - 1))
	if anchor == null:
		return
	tabs.set_block_signals(true)
	tabs.move_child(dock, anchor.get_index(false))
	tabs.set_block_signals(false)

# Puts the dock's tab right after the Shader Editor's. False while that is not
# possible yet (bottom panel not built, dock not on it).
func _place_graph_dock_after_shader_editor() -> bool:
	if not _has_valid_graph_dock():
		return false
	var tabs := _find_bottom_tabs()
	if tabs == null or graph_dock_wrapper.get_parent() != tabs:
		return false
	var shader_index := _shader_editor_tab_index(tabs)
	var dock_index := tabs.get_tab_idx_from_control(graph_dock_wrapper)
	if shader_index < 0 or dock_index < 0:
		return false
	var wanted_index := shader_index + 1
	if dock_index != wanted_index:
		_move_dock_to_tab_index(graph_dock_wrapper, tabs, wanted_index)
	return tabs.get_tab_idx_from_control(graph_dock_wrapper) == wanted_index

# Starts (or restarts the retry budget of) the one placement attempt chain.
func _schedule_graph_dock_placement() -> void:
	_placement_retries_left = _BOTTOM_DOCK_PLACE_MAX_RETRIES
	if _placement_retry_queued:
		return
	_placement_retry_queued = true
	_attempt_graph_dock_placement.call_deferred()

func _attempt_graph_dock_placement() -> void:
	_placement_retry_queued = false
	if not is_instance_valid(graph_dock_wrapper) or not is_inside_tree():
		return
	if _place_graph_dock_after_shader_editor():
		return
	_placement_retries_left -= 1
	if _placement_retries_left <= 0:
		return
	_placement_retry_queued = true
	get_tree().create_timer(_BOTTOM_DOCK_PLACE_RETRY_INTERVAL_SEC).timeout.connect(
		_attempt_graph_dock_placement, CONNECT_ONE_SHOT)

func _restart_layout_watch() -> void:
	_layout_watch_started_ms = Time.get_ticks_msec()
	_layout_watch_checked_ms = 0

# Called every frame; during the watch window it checks a few times a second
# that the dock is still where it belongs and repairs it otherwise.
func _watch_graph_dock_placement() -> void:
	var now := Time.get_ticks_msec()
	if now - _layout_watch_started_ms > _DOCK_LAYOUT_WATCH_MS:
		return
	if now - _layout_watch_checked_ms < _DOCK_LAYOUT_WATCH_INTERVAL_MS:
		return
	_layout_watch_checked_ms = now
	if not _has_valid_graph_dock():
		return
	if _graph_dock_is_on_bottom_panel():
		_place_graph_dock_after_shader_editor()
	elif _graph_dock_uses_bottom_slot():
		_schedule_graph_dock_placement()
	else:
		_recreate_graph_dock()


# ---------------------------------------------------------------------------
# Graph resources opened from the FileSystem dock
# ---------------------------------------------------------------------------

func _handles(object: Object) -> bool:
	return object is LoomGraphResource

func _edit(object: Object) -> void:
	var graph_resource := object as LoomGraphResource
	if graph_resource != null:
		_open_flow_graph_resource_from_filesystem.call_deferred(graph_resource)

func _open_flow_graph_resource_from_filesystem(graph_resource: LoomGraphResource) -> void:
	if graph_resource == null:
		return
	_ensure_graph_dock()
	if not _has_valid_graph_dock():
		return
	_make_graph_dock_visible()
	if graph_resource.resource_path.is_empty():
		await graph_dock._set_resource_to_edit_with_loading(graph_resource, null)
	else:
		await graph_dock._open_graph_file_with_loading(graph_resource.resource_path)


# ---------------------------------------------------------------------------
# Following the scene and its selection
# ---------------------------------------------------------------------------

## True when `node` is part of the scene whose root is `scene_root` (the root
## itself included).
static func node_is_in_scene(node: Node, scene_root: Node) -> bool:
	if node == null or scene_root == null:
		return false
	return node == scene_root or node.get_owner() == scene_root or scene_root.is_ancestor_of(node)

## The graph node a newly opened scene shows in the dock: the root when it is a
## LoomGraphNode3D, else the first one among the root's children. Null when
## there is none.
static func first_graph_node_of_scene(scene_root: Node) -> LoomGraphNode3D:
	if scene_root == null:
		return null
	if scene_root is LoomGraphNode3D:
		return scene_root as LoomGraphNode3D
	for child in scene_root.get_children():
		if child is LoomGraphNode3D:
			return child as LoomGraphNode3D
	return null

# Called when another scene becomes the edited one. The selection signal of
# the new scene, if any, has already been handled by then.
func on_scene_changed(scene_root: Node) -> void:
	if not _has_valid_graph_dock() or scene_root == null:
		return
	# A graph owned by a node of the scene that was left is no longer editable here.
	var shown_owner = graph_dock.resource_owner
	if is_instance_valid(shown_owner) and not node_is_in_scene(shown_owner, scene_root):
		graph_dock.setResourceToEdit( null, null )
	var graph_node := first_graph_node_of_scene(scene_root)
	if graph_node != null:
		graph_dock.setResourceToEdit( graph_node.graph, graph_node )

func _selection_changed():
	if not _has_valid_graph_dock() or not _follow_editor_selection():
		return
	var selected := selection.get_selected_nodes()
	var graph_node := (selected[0] as LoomGraphNode3D) if not selected.is_empty() else null
	setWatchedNode( graph_node )
	if graph_node != null:
		graph_dock.setResourceToEdit( graph_node.graph, graph_node )

## Follows `new_node`'s graph_node_changed signal (null: follow nothing), so the
## dock notices when the selected node is given another graph.
func setWatchedNode( new_node ):
	if is_instance_valid(_watched_node) and _watched_node.has_signal("graph_node_changed"):
		_set_connected(_watched_node.graph_node_changed, onSelectedGraphNodeChanged, false)
	_watched_node = null
	if is_instance_valid(new_node) and new_node.has_signal("graph_node_changed"):
		_watched_node = new_node
		_set_connected(new_node.graph_node_changed, onSelectedGraphNodeChanged, true)

func onSelectedGraphNodeChanged( node : LoomGraphNode3D, prop_name: String ):
	if _has_valid_graph_dock() and prop_name == "graph_resource":
		graph_dock.setResourceToEdit( node.graph, node )

func _on_history_changed( ):
	if _has_valid_graph_dock():
		graph_dock.onEditorSceneChanged()


# ---------------------------------------------------------------------------
# Files changed on disk
# ---------------------------------------------------------------------------

func _dock_has_open_graph() -> bool:
	return _has_valid_graph_dock() and graph_dock.current_resource != null

func _on_filesystem_changed():
	if _dock_has_open_graph():
		graph_dock._on_filesystem_changed()

func _on_resources_reimported(resources: PackedStringArray):
	if not _dock_has_open_graph():
		return
	# The open graph itself, or any .tres (a subgraph it may use).
	var open_path: String = graph_dock.current_resource.resource_path
	for path in resources:
		if path == open_path or path.ends_with(".tres"):
			graph_dock._on_filesystem_changed()
			return
