@tool
extends RefCounted
## Keeps the canvas consistent with the graph resource. The resource (written
## by the debounced save) is the reference: nodes and wires it lists that the
## canvas lacks are rebuilt, wires to nodes that are gone are removed, and
## comment frames whose member lists went stale are rebuilt from it.
##
## Runs before every click on the canvas ([method before_interaction]), so the
## checks are cheap when nothing is wrong.

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


## The well-formed entries of the resource's [param key] list: Dictionaries
## (nodes with a text name). Malformed entries were reported by the loader.
func _resource_part(key: String) -> Array:
	var graph := _e.current_resource
	if graph == null or graph.data.is_empty():
		return []
	var part = graph.data.get(key, [])
	if not (part is Array):
		return []
	return part.filter(func(entry) -> bool:
		if not (entry is Dictionary):
			return false
		if key == "nodes":
			var entry_name = entry.get("name")
			return (entry_name is String or entry_name is StringName) and not String(entry_name).is_empty()
		return true)


## Wires whose source or target node is not on the canvas.
func orphan_wires() -> Array:
	return _e.gedit.connections.filter(func(wire: Dictionary) -> bool:
		return not (_e._has_graph_node(wire.from_node) and _e._has_graph_node(wire.to_node)))


func missing_node_count() -> int:
	var missing := 0
	for described in _resource_part("nodes"):
		if not _e._has_graph_node(StringName(described.get("name", ""))):
			missing += 1
	return missing


func health() -> Dictionary:
	var orphan_ends: Array[String] = []
	for wire in _e.gedit.connections:
		for end in [wire.from_node, wire.to_node]:
			if not _e._has_graph_node(end):
				orphan_ends.append(String(end))
	var stale := _e._collect_stale_frame_attachments()
	var missing := missing_node_count()
	return {
		"ok": orphan_ends.is_empty() and stale.is_empty() and missing == 0,
		"connection_orphan_count": orphan_ends.size(),
		"connection_orphans_sample": orphan_ends.slice(0, 16),
		"frame_stale_attachment_count": stale.size(),
		"frame_stale_attachments_sample": stale.slice(0, 16),
		"missing_resource_nodes": missing,
		"graph_node_count": _e.getAllNodes().size(),
	}


func prune_orphans() -> int:
	var orphans := orphan_wires()
	for wire in orphans:
		_e.disconnect_nodes(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
	return orphans.size()


## Rebuilds resource nodes missing from the canvas (as a load would). Returns how many.
func restore_missing_nodes() -> int:
	var offset := _e._resource_paste_offset()
	var restored := 0
	for described in _resource_part("nodes"):
		var node_name := StringName(described.get("name", ""))
		if node_name.is_empty() or _e._has_graph_node(node_name):
			continue
		var template := LoomNodeIO._template_for_load(described, _e)
		var node = _e.addNodeFromTemplate(template, node_name, null, false)
		if node == null:
			push_warning("Flow: failed to restore missing graph node '%s'" % node_name)
			continue
		node.position_offset = (LoomNodeIO._parse_vector2(described.get("position", Vector2.ZERO)) + offset) * _e.ui_scale
		node.show_disconnected_inputs = described.get("show_disconnected_inputs", false)
		node.args_ports_by_name = described.get("args_port", {})
		LoomNodeIO.dict_to_resource(described.get("settings", {}), node.settings)
		LoomNodeIO._normalize_loaded_node_template(node, _e)
		LoomNodeIO._ensure_unique_set_variable_name(node, _e, {})
		node.settings.inspect_enabled = false
		node.initFromScript()
		node.refreshFromSettings()
		_e.refreshSignalsInputArgs(node)
		restored += 1
	if restored > 0:
		_e.refreshVariableNodes()
		_e._rebuild_gedit_nodes_by_name()
		_e._mark_status_counts_dirty()
	return restored


## Draws resource wires missing between nodes that are on the canvas. Returns how many.
func restore_missing_wires() -> int:
	var drawn := 0
	for link in _resource_part("links"):
		var wire := _e._wires.describe(
			StringName(link.get("from_node", "")), int(link.get("from_port", 0)),
			StringName(link.get("to_node", "")), int(link.get("to_port", 0)))
		if not (_e._has_graph_node(wire.from_node) and _e._has_graph_node(wire.to_node)):
			continue
		if _e._wires.is_drawn(wire):
			continue
		_e.connect_nodes(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
		drawn += 1
	return drawn


func before_interaction() -> void:
	# An edit still waiting for the debounced save (a delete, an add-node undo)
	# is newer than the resource: write it first, or the repair below would bring
	# removed nodes back.
	if _e.save_pending and _e.current_resource and not _e.graph_reload_in_progress:
		_e.saveResource()
	repair()


func repair() -> Dictionary:
	var orphans_before := orphan_wires().size()
	var missing_before := missing_node_count()
	var stale_before := _e._collect_stale_frame_attachments().size()
	var nodes_added := restore_missing_nodes() if missing_before > 0 else 0
	var missing_after := missing_node_count() if nodes_added > 0 else missing_before
	var frames_resynced := 0
	if missing_after == 0 and (nodes_added > 0 or stale_before > 0):
		frames_resynced = _e.resync_comment_frames_from_resource()
	var links_added := 0
	if orphans_before > 0 or missing_before > 0:
		links_added = restore_missing_wires()
	var orphans_removed := prune_orphans()
	if nodes_added > 0 or links_added > 0 or orphans_removed > 0 or frames_resynced > 0:
		_e._rebuild_gedit_nodes_by_name()
	var stale_after := _e._collect_stale_frame_attachments().size()
	return {
		"ok": orphan_wires().is_empty() and stale_after == 0,
		"orphans_before": orphans_before,
		"orphans_removed": orphans_removed,
		"missing_before": missing_before,
		"missing_after": missing_after,
		"nodes_added": nodes_added,
		"links_added": links_added,
		"frame_stale_before": stale_before,
		"frames_resynced": frames_resynced,
		"frame_stale_after": stale_after,
		# Stale attachments are not purged one by one; the frame resync above
		# replaces them. Kept for callers that read the old key.
		"purged_attachments": stale_before,
	}
