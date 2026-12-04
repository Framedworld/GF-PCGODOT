@tool
extends RefCounted
## Open graphs: one tab per graph resource (with the component it was opened
## from), switching and closing tabs (with the unsaved-changes prompt), the
## open / save dialogs, saving to a file or through the owning scene, reloading
## from disk (also when files change outside the editor), and the loading
## overlay steps for large graphs.

var open_file_dialog: EditorFileDialog
var save_file_dialog: EditorFileDialog
var unsaved_close_dialog: ConfirmationDialog
var unsaved_close_discard_button: Button
var pending_unsaved_close_tab_index: int = -1
var save_dialog_closes_tab_index: int = -1
# Folder of the last graph opened or saved through a dialog ("" until then).
var last_graph_open_dir := ""
var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


func _active_tab_is_valid() -> bool:
	return _e.active_tab_index >= 0 and _e.active_tab_index < _e.open_tabs.size()


func _is_tab_dirty(index: int) -> bool:
	if index < 0 or index >= _e.open_tabs.size():
		return false
	return bool(_e.open_tabs[index].get("dirty", false))


func _set_tab_dirty(index: int, dirty: bool) -> void:
	if index < 0 or index >= _e.open_tabs.size():
		return
	_e.open_tabs[index]["dirty"] = dirty
	_update_tab_titles()


func _set_current_graph_dirty(dirty: bool) -> void:
	if _active_tab_is_valid():
		_set_tab_dirty(_e.active_tab_index, dirty)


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
	for i in range(_e.open_tabs.size()):
		if _e.open_tabs[i].resource == saved_resource:
			_set_tab_dirty(i, false)
			return
	# Fallback for safety when no tab matched by resource reference.
	_set_current_graph_dirty(false)


func _editor_translate(message: String) -> String:
	return TranslationServer.get_or_add_domain(_e.EDITOR_TRANSLATION_DOMAIN).translate(message)


func _is_pristine_untitled_tab(index: int) -> bool:
	if index < 0 or index >= _e.open_tabs.size():
		return false
	if _is_tab_dirty(index):
		return false
	var tab_res := _e.open_tabs[index].resource as LoomGraphResource
	if not is_instance_valid(tab_res) or tab_res.resource_path != "":
		return false
	if _e.open_tabs[index].owner != null:
		return false
	var nodes: Array = tab_res.data.get("nodes", [])
	if not nodes.is_empty():
		return false
	var frames: Array = tab_res.data.get("frames", [])
	return frames.is_empty()


func _close_pristine_untitled_tabs(keep_resource: LoomGraphResource) -> void:
	if keep_resource == null:
		return
	for index in range(_e.open_tabs.size() - 1, -1, -1):
		if _e.open_tabs[index].resource == keep_resource:
			continue
		if not _is_pristine_untitled_tab(index):
			continue
		_close_tab_at_index(index)


func _close_tab_at_index(index: int) -> void:
	if index < 0 or index >= _e.open_tabs.size():
		return
	var closed_active := index == _e.active_tab_index
	if closed_active and _e.current_resource:
		_e.saveResource()
	var tab_res = _e.open_tabs[index].resource
	if tab_res and tab_res.in_params_changed.is_connected(_e._on_in_params_changed):
		tab_res.in_params_changed.disconnect(_e._on_in_params_changed)
	_e.open_tabs.remove_at(index)
	_sync_tab_bar_from_open_tabs()
	if _e.open_tabs.is_empty():
		_e.current_resource = null
		_e.resource_owner = null
		_e.active_tab_index = -1
		_clear_ui_nodes()
		ensureCurrentResource()
		return
	if closed_active:
		var new_idx := clampi(index - 1, 0, _e.open_tabs.size() - 1)
		_switch_to_tab(new_idx)
	elif _e.active_tab_index > index:
		_e.active_tab_index -= 1


func ensureCurrentResource() -> LoomGraphResource:
	if _e.current_resource:
		return _e.current_resource

	var new_resource := LoomGraphResource.new()
	new_resource.resource_name = "Untitled"
	setResourceToEdit(new_resource, null)
	return _e.current_resource


func _is_same_graph_resource(a: LoomGraphResource, b: LoomGraphResource) -> bool:
	if a == b:
		return true
	if a == null or b == null:
		return false
	var a_path := String(a.resource_path)
	var b_path := String(b.resource_path)
	return not a_path.is_empty() and a_path == b_path


func _refresh_active_graph_context() -> void:
	if _e.current_resource == null:
		return
	_e.ctx.graph = _e.current_resource
	_e.ctx.owner = _e.resource_owner
	_e.ctx.gedit_nodes_by_name = _e.get_element_map()
	_e.markAllNodesAsDirty()
	_e.queueForcedRegen()


func setResourceToEdit( new_resource : LoomGraphResource, new_resource_owner : LoomGraphNode3D ):
	if new_resource == null:
		# Selection cleared or scene changed. We save the current active resource,
		# but keep the open tabs intact for editing convenience.
		if _e.current_resource:
			_e.saveResource()
		return

	# Check if this resource is already open in a tab
	var found_idx = -1
	for i in range(_e.open_tabs.size()):
		if _is_same_graph_resource(_e.open_tabs[i].resource, new_resource):
			found_idx = i
			break

	if found_idx != -1:
		if _e.active_tab_index == found_idx:
			# If it's already active, update owner if a new one is selected
			if new_resource_owner != null:
				_e.resource_owner = new_resource_owner
				_e.open_tabs[found_idx].owner = new_resource_owner
				_refresh_active_graph_context()
			_close_pristine_untitled_tabs(new_resource)
			return
		_switch_to_tab(found_idx, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)
	else:
		# Save current tab before opening a new one
		if _e.current_resource:
			_e.saveResource()

		var tab_title = "New Graph"
		if new_resource.resource_path != "":
			tab_title = new_resource.resource_path.get_file()
		elif new_resource_owner:
			tab_title = new_resource_owner.name

		_e.open_tabs.append({
			"resource": new_resource,
			"owner": new_resource_owner,
			"dirty": false
		})
		_sync_tab_bar_from_open_tabs()
		_switch_to_tab(_e.open_tabs.size() - 1, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)


func _switch_to_tab(index: int, new_owner = null):
	if index < 0 or index >= _e.open_tabs.size():
		return

	# Disconnect from old resource in_params_changed
	if _e.current_resource and _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
		_e.current_resource.in_params_changed.disconnect(_e._on_in_params_changed)

	_e.active_tab_index = index

	# Reload the resource from disk to pick up any external changes (agents, git, etc.)
	var tab_resource = _e.open_tabs[index].resource
	var refreshed = _reload_resource_from_disk(tab_resource)
	if refreshed != tab_resource:
		_e.open_tabs[index].resource = refreshed
	_e.current_resource = _e.open_tabs[index].resource

	# Connect to new resource in_params_changed
	if _e.current_resource and not _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
		_e.current_resource.in_params_changed.connect(_e._on_in_params_changed)

	if new_owner != null:
		_e.open_tabs[index].owner = new_owner
	_e.resource_owner = _e.open_tabs[index].owner

	_clear_ui_nodes()

	_e.scanAvailableNodesIfNeeded()
	LoomNodeIO.loadFromResource( _e )
	_e.repair_graph_integrity()

	_e.ctx.graph = _e.current_resource
	_e.ctx.owner = _e.resource_owner
	_e.ctx.gedit_nodes_by_name = _e.get_element_map()
	_e.markAllNodesAsDirty()
	_e.queueRegen()

	_e.tab_bar.current_tab = index
	_update_tab_titles()

	_e.update_status_bar()


func _on_tab_changed(index: int):
	if index >= 0 and index < _e.open_tabs.size() and index != _e.active_tab_index:
		if _e.current_resource:
			_e.saveResource()
		_switch_to_tab(index)


func _on_tab_close_pressed(index: int):
	if index < 0 or index >= _e.open_tabs.size():
		return
	if _is_tab_dirty(index):
		_show_unsaved_close_warning(index)
		return
	_close_tab_at_index(index)


func _clear_ui_nodes() -> void:
	_e.clear_graph()


func _refresh_active_tab_resource_from_disk() -> void:
	if not _active_tab_is_valid() or _e.current_resource == null:
		return
	var refreshed := _reload_resource_from_disk(_e.current_resource)
	if refreshed == _e.current_resource:
		return
	_e.open_tabs[_e.active_tab_index].resource = refreshed
	_e.current_resource = refreshed
	if not _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
		_e.current_resource.in_params_changed.connect(_e._on_in_params_changed)


func _update_tab_titles():
	if _e.tab_bar == null:
		return
	for i in range(_e.open_tabs.size()):
		var tab_res = _e.open_tabs[i].resource
		var tab_title = LoomI18n.t("Untitled")
		if is_instance_valid(tab_res) and tab_res.resource_path != "":
			tab_title = tab_res.resource_path.get_file()
		elif _e.open_tabs[i].owner:
			tab_title = _e.open_tabs[i].owner.name
		elif is_instance_valid(tab_res) and tab_res.resource_path == "":
			tab_title = LoomI18n.t("Untitled / Unsaved")
		if _is_tab_dirty(i):
			tab_title = "* " + tab_title
		_e.tab_bar.set_tab_title(i, tab_title)


## Folder the open / save dialogs start in: the last folder used in them, else
## the folder of the current graph (of its scene, for a graph saved inside a
## scene), else res://. A folder that no longer exists is skipped.
func dialog_start_dir() -> String:
	var candidates: Array[String] = [last_graph_open_dir]
	var resource = _e.current_resource if _e != null else null
	if is_instance_valid(resource):
		var path := String(resource.resource_path).get_slice("::", 0)
		if path.begins_with("res://"):
			candidates.append(path.get_base_dir())
	for dir in candidates:
		if dir.begins_with("res://") and DirAccess.dir_exists_absolute(dir):
			return dir
	return "res://"


func _on_button_open_pressed():
	if not open_file_dialog:
		open_file_dialog = EditorFileDialog.new()
		open_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		open_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		open_file_dialog.add_filter("*.tres", "Flow Graph Resource")
		open_file_dialog.add_filter("*.res", "Flow Graph Resource")
		open_file_dialog.file_selected.connect(_on_graph_file_selected)
		_e.add_child(open_file_dialog)
	open_file_dialog.current_dir = dialog_start_dir()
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
		_e.add_child(save_file_dialog)
	save_file_dialog.current_dir = dialog_start_dir()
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
	_e.add_child(unsaved_close_dialog)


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
	if index < 0 or index >= _e.open_tabs.size():
		return
	_ensure_unsaved_close_dialog()
	_apply_unsaved_close_dialog_translations()
	pending_unsaved_close_tab_index = index
	var title := LoomI18n.t("Untitled / Unsaved")
	var tab_res := _e.open_tabs[index].resource as LoomGraphResource
	if is_instance_valid(tab_res) and tab_res.resource_path != "":
		title = tab_res.resource_path.get_file()
	elif _e.open_tabs[index].owner:
		title = String(_e.open_tabs[index].owner.name)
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
	if index < 0 or index >= _e.open_tabs.size():
		return
	if index != _e.active_tab_index:
		_switch_to_tab(index)
	var tab_res := _e.open_tabs[index].resource as LoomGraphResource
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
	_e._set_graph_loading_progress("Opening Graph...", 5.0)
	await _e.get_tree().process_frame
	_e._set_graph_loading_progress("Loading Resource...", 18.0)
	var res = ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REPLACE)
	if res is LoomGraphResource:
		last_graph_open_dir = path.get_base_dir()
		await _set_resource_to_edit_with_loading(res, null)
		_e._set_graph_loading_progress("Graph Loaded", 100.0)
		await _e.get_tree().process_frame
		_e._hide_graph_loading()
	else:
		_e._hide_graph_loading()
		_e.update_status_bar(LoomI18n.t("Selected resource is not a LoomGraphResource"))
		push_error("Selected resource is not a LoomGraphResource!")


func _set_resource_to_edit_with_loading(new_resource: LoomGraphResource, new_resource_owner: LoomGraphNode3D) -> void:
	if new_resource == null:
		if _e.current_resource:
			_e._set_graph_loading_progress("Saving Current Graph...", 24.0)
			_e.saveResource()
		return

	var found_idx := -1
	for i in range(_e.open_tabs.size()):
		if _is_same_graph_resource(_e.open_tabs[i].resource, new_resource):
			found_idx = i
			break

	if found_idx != -1:
		if _e.active_tab_index == found_idx:
			if new_resource_owner != null:
				_e.resource_owner = new_resource_owner
				_e.open_tabs[found_idx].owner = new_resource_owner
				_refresh_active_graph_context()
			_close_pristine_untitled_tabs(new_resource)
			return
		await _switch_to_tab_with_loading(found_idx, new_resource_owner)
		_close_pristine_untitled_tabs(new_resource)
		return

	if _e.current_resource:
		_e._set_graph_loading_progress("Saving Current Graph...", 24.0)
		_e.saveResource()

	var tab_title := "New Graph"
	if new_resource.resource_path != "":
		tab_title = new_resource.resource_path.get_file()
	elif new_resource_owner:
		tab_title = new_resource_owner.name

	_e.open_tabs.append({
		"resource": new_resource,
		"owner": new_resource_owner,
		"dirty": false
	})
	_sync_tab_bar_from_open_tabs()
	await _switch_to_tab_with_loading(_e.open_tabs.size() - 1, new_resource_owner)
	_close_pristine_untitled_tabs(new_resource)


func _switch_to_tab_with_loading(index: int, new_owner = null) -> void:
	if index < 0 or index >= _e.open_tabs.size():
		return

	if _e.current_resource and _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
		_e.current_resource.in_params_changed.disconnect(_e._on_in_params_changed)

	_e.active_tab_index = index

	_e._set_graph_loading_progress("Refreshing Resource...", 28.0)
	var tab_resource = _e.open_tabs[index].resource
	var refreshed = _reload_resource_from_disk(tab_resource)
	if refreshed != tab_resource:
		_e.open_tabs[index].resource = refreshed
	_e.current_resource = _e.open_tabs[index].resource

	if _e.current_resource and not _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
		_e.current_resource.in_params_changed.connect(_e._on_in_params_changed)

	if new_owner != null:
		_e.open_tabs[index].owner = new_owner
	_e.resource_owner = _e.open_tabs[index].owner

	_e._set_graph_loading_progress("Clearing Graph...", 34.0)
	_clear_ui_nodes()

	_e._set_graph_loading_progress("Scanning Nodes...", 42.0)
	_e.scanAvailableNodesIfNeeded()

	var use_fast_graph_load := _e._should_use_fast_graph_load(_e.current_resource)
	if use_fast_graph_load:
		LoomNodeIO.loadFromResource(_e)
	else:
		await LoomNodeIO.loadFromResourceWithProgress(_e, Callable(_e, "_set_graph_loading_progress"))

	_e._set_graph_loading_progress("Finalizing Graph...", 96.0)
	_e.repair_graph_integrity()
	_e.ctx.graph = _e.current_resource
	_e.ctx.owner = _e.resource_owner
	_e.ctx.gedit_nodes_by_name = _e.get_element_map()
	_e.markAllNodesAsDirty()
	_e.queueRegen()

	_e.tab_bar.current_tab = index
	_update_tab_titles()

	_e.update_status_bar()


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
	for i in range(_e.open_tabs.size()):
		var tab_res: LoomGraphResource = _e.open_tabs[i].resource
		if tab_res == null or tab_res.resource_path == "":
			continue
		var refreshed := _reload_resource_from_disk(tab_res)
		if refreshed == tab_res:
			continue
		_e.open_tabs[i].resource = refreshed
		if i == _e.active_tab_index:
			_e.current_resource = refreshed
			active_tab_changed = true
	return active_tab_changed


## Called by plugin.gd when EditorFileSystem detects files changed on disk.
## Reloads open graph tabs when [member track_external_edits] is enabled.
func _on_filesystem_changed():
	if not _e.track_external_edits:
		return

	var resource_stale := _sync_open_tabs_from_disk()
	if resource_stale and _e.current_resource:
		if not _e.current_resource.in_params_changed.is_connected(_e._on_in_params_changed):
			_e.current_resource.in_params_changed.connect(_e._on_in_params_changed)

	# Check for modified scripts
	var scripts_changed := false
	for type_name in _e.node_types:
		var meta = _e.node_types[type_name]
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
						_e.node_types[type_name] = new_meta
						scripts_changed = true
					elif instance is Object and not (instance is RefCounted):
						instance.free()

	if resource_stale:
		# Rebuild the UI from the fresh resource
		_clear_ui_nodes()
		_e.scanAvailableNodes(true)
		LoomNodeIO.loadFromResource(_e)
		_e.ctx.graph = _e.current_resource
		_e.ctx.owner = _e.resource_owner
		_e.ctx.gedit_nodes_by_name = _e.get_element_map()
		_e.markAllNodesAsDirty()
		_e.queueRegen()
		_e.update_status_bar()
		print("[DataFlow] Auto-reloaded graph from disk: %s" % _e.current_resource.resource_path)
	elif scripts_changed:
		# Reloaded node scripts may declare different meta_node traits.
		LoomNodeTraits.clear_cache()
		# Surgical hot-swap: update metadata on existing nodes and trigger regen
		for child in _e.gedit.get_children():
			var node = child as LoomNodeWidget
			if node and _e.node_types.has(node.node_template):
				# Re-bind a fresh element of the reloaded script and copy new metadata
				node.rebind_script(_e.node_types[node.node_template].factory)
				node.meta_node = _e.node_types[node.node_template].duplicate()
				node.meta_node.erase("factory")
				node.initFromScript()
				node.refreshFromSettings()
		_e.markAllNodesAsDirty()
		_e.queueRegen()
		_e.update_status_bar()
		print("[DataFlow] Successfully hot-swapped updated scripts.")


func _save_current_resource_to_path(path: String) -> bool:
	if not _e.current_resource:
		push_error("No active resource to save.")
		return false
	var saved_resource := _e.current_resource
	_e.saveResource()
	var save_path := path
	if save_path.get_extension().is_empty():
		save_path += ".tres"
	var err := ResourceSaver.save(_e.current_resource, save_path)
	if err == OK:
		_e.current_resource.take_over_path(save_path)
		last_graph_open_dir = save_path.get_base_dir()
		_e.save_pending = false
		_e.save_pending_delay = 0.0
		_mark_resource_tab_saved(saved_resource)
		_update_tab_titles()
		_e.update_status_bar(LoomI18n.t("Saved Resource: %s") % save_path.get_file())
		print("[DataFlow] Saved graph: %s" % save_path)
		return true
	var save_error := "Save failed (%s): %s" % [save_path, error_string(err)]
	_e.update_status_bar(save_error)
	push_error(save_error)
	return false


func _save_current_resource_via_scene() -> bool:
	if not _e.current_resource:
		push_error("No active resource to save.")
		return false
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root == null:
		return false
	var saved_resource := _e.current_resource
	_e.saveResource()
	var save_err := ERR_UNAVAILABLE
	if EditorInterface.has_method("save_scene"):
		save_err = int(EditorInterface.call("save_scene"))
	elif EditorInterface.has_method("save_current_scene"):
		save_err = int(EditorInterface.call("save_current_scene"))
	else:
		push_error("EditorInterface has no scene-save API.")
		return false
	if save_err == OK:
		_e.save_pending = false
		_e.save_pending_delay = 0.0
		_mark_resource_tab_saved(saved_resource)
		_update_tab_titles()
		var scene_name := scene_root.name
		if scene_root.scene_file_path != "":
			scene_name = scene_root.scene_file_path.get_file()
		_e.update_status_bar(LoomI18n.t("Saved Scene: %s") % scene_name)
		print("[DataFlow] Saved graph via scene: %s" % scene_name)
		return true
	var save_error := "Save scene failed: %s" % error_string(save_err)
	_e.update_status_bar(save_error)
	push_error(save_error)
	return false


func _sync_tab_bar_from_open_tabs() -> void:
	if _e.tab_bar == null:
		return
	if _e.tab_bar.get_tab_count() == _e.open_tabs.size():
		_update_tab_titles()
		return
	var tab_changed_was_connected := _e.tab_bar.tab_changed.is_connected(_e._on_tab_changed)
	if tab_changed_was_connected:
		_e.tab_bar.tab_changed.disconnect(_e._on_tab_changed)
	while _e.tab_bar.get_tab_count() > 0:
		_e.tab_bar.remove_tab(_e.tab_bar.get_tab_count() - 1)
	for tab in _e.open_tabs:
		var tab_title := LoomI18n.t("Untitled")
		var tab_res: LoomGraphResource = tab.get("resource")
		if is_instance_valid(tab_res) and tab_res.resource_path != "":
			tab_title = tab_res.resource_path.get_file()
		elif tab.get("owner"):
			tab_title = String(tab.owner.name)
		_e.tab_bar.add_tab(tab_title)
	if _e.active_tab_index >= 0 and _e.active_tab_index < _e.tab_bar.get_tab_count():
		_e.tab_bar.current_tab = _e.active_tab_index
	if tab_changed_was_connected:
		_e.tab_bar.tab_changed.connect(_e._on_tab_changed)
	_update_tab_titles()


func _on_button_reload_pressed() -> void:
	if _e.graph_reload_in_progress:
		return
	await _reload_current_graph_with_loading()


func _reload_current_graph_with_loading() -> void:
	if _e.graph_reload_in_progress:
		return
	if not _e.current_resource:
		_e.scanAvailableNodesIfNeeded()
		return

	_e.graph_reload_in_progress = true
	_e._set_graph_loading_progress("Reloading Graph...", 8.0)
	await _e.get_tree().process_frame
	_e._set_graph_loading_progress("Refreshing Resource...", 18.0)
	_refresh_active_tab_resource_from_disk()
	_e._set_graph_loading_progress("Scanning Nodes...", 24.0)
	_e.scanAvailableNodesIfNeeded()
	_e._set_graph_loading_progress("Clearing Graph...", 34.0)
	_clear_ui_nodes()
	if _e._should_use_fast_graph_load(_e.current_resource):
		LoomNodeIO.loadFromResource(_e)
	else:
		await LoomNodeIO.loadFromResourceWithProgress(_e, Callable(_e, "_set_graph_loading_progress"))
	_e._set_graph_loading_progress("Finalizing Graph...", 96.0)
	_e.repair_graph_integrity()
	_e.ctx.graph = _e.current_resource
	_e.ctx.owner = _e.resource_owner
	_e.ctx.gedit_nodes_by_name = _e.get_element_map()
	_e.markAllNodesAsDirty()
	_e.queueForcedRegen()
	_e.update_status_bar()
	_e._set_graph_loading_progress("Graph Loaded", 100.0)
	await _e.get_tree().process_frame
	_e._hide_graph_loading()
	_e.graph_reload_in_progress = false


func _on_node_registry_changed() -> void:
	if _e.current_resource and _e.save_pending:
		_e.saveResource()
	_e.scanAvailableNodes(true)
	if not _e.current_resource:
		return
	_clear_ui_nodes()
	LoomNodeIO.loadFromResource(_e)
	_e.ctx.graph = _e.current_resource
	_e.ctx.owner = _e.resource_owner
	_e.ctx.gedit_nodes_by_name = _e.get_element_map()
	_e.markAllNodesAsDirty()
	_e.queueRegen()
	_e.update_status_bar()


func _on_button_save_pressed() -> void:
	ensureCurrentResource()
	if not _e.current_resource:
		push_error("No resource to save.")
		return
	var direct_path := _get_direct_save_path_for_resource(_e.current_resource)
	if not direct_path.is_empty():
		_save_current_resource_to_path(direct_path)
		return
	if _save_current_resource_via_scene():
		return
	_show_save_graph_dialog()


func _on_button_browse_pressed() -> void:
	if _e._is_graph_panel_floating():
		_e._embed_floating_graph_panel_if_needed()
		_finish_button_browse_pressed.call_deferred()
		return
	_finish_button_browse_pressed()


func _finish_button_browse_pressed() -> void:
	ensureCurrentResource()
	if not _e.current_resource:
		return
	var path := String(_e.current_resource.resource_path)
	if path.is_empty():
		_e.update_status_bar(LoomI18n.t("Save the resource before revealing it in the file system."))
		return
	var fs_dock := EditorInterface.get_file_system_dock()
	if fs_dock == null:
		_e.update_status_bar(LoomI18n.t("File system dock is unavailable."))
		return
	fs_dock.navigate_to_path(path)
	_e.update_status_bar(LoomI18n.t("Revealed in FileSystem: %s") % path.get_file())
