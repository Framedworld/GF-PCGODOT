@tool
extends RefCounted
## Whole-graph snapshots and the undo steps built on them, node moves,
## deleting nodes and frames, clearing the canvas and the selection helpers.
##
## A snapshot is LoomNodeIO.nodes_as_dict() of the canvas plus the view (zoom,
## scroll), exact positions, the name counter, the selection and the inspected
## node. Actions that change several things at once (delete, insert reroute,
## collapse to subgraph, comment frames) record the snapshots before and after
## and replay them with [method LoomEditor.load_graph_state].

const _Nodes := preload("res://addons/pcgodot/editor/loom_editor_nodes.gd")

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


# --- selection ---------------------------------------------------------------------

## Graph nodes and live (not retired) comment frames, in canvas order.
func live_elements() -> Array[GraphElement]:
	var elements: Array[GraphElement] = []
	for child in _e.gedit.get_children():
		if child is GraphNode or (child is GraphFrame and not _e._is_retired_graph_frame(child)):
			elements.append(child)
	return elements


func selected_names() -> Array:
	var names := []
	for element in live_elements():
		if element.selected:
			names.append(element.name)
	return names


func select_only(names: Array) -> void:
	var wanted := {}
	for element_name in names:
		wanted[element_name] = true
	for element in live_elements():
		element.selected = wanted.has(element.name)


# --- snapshots ---------------------------------------------------------------------

func positions() -> Dictionary:
	var by_name := {}
	for element in live_elements():
		by_name[element.name] = [element.position_offset.x, element.position_offset.y]
	return by_name


func snapshot() -> Dictionary:
	var nodes: Array = []
	var frames: Array = []
	for element in live_elements():
		if element is GraphNode:
			nodes.append(element)
		else:
			frames.append(element)
	var state: Dictionary = LoomNodeIO.nodes_as_dict(nodes, frames, _e)
	state["zoom"] = _e.gedit.zoom
	state["scroll_offset"] = [_e.gedit.scroll_offset.x, _e.gedit.scroll_offset.y]
	state["new_name_counter"] = _e.new_name_counter
	# Exact positions: the dictionary above stores them relative to its min_pos
	# and divided by the UI scale, which does not round-trip bit for bit.
	var exact := {}
	for element in nodes + frames:
		exact[element.name] = [element.position_offset.x, element.position_offset.y]
	state["absolute_positions"] = exact
	var selection := []
	for element in nodes + frames:
		if element.selected:
			selection.append(element.name)
	state["selected_names"] = selection
	var inspected := _e.inspected_node
	if inspected != null and is_instance_valid(inspected):
		state["inspected_node_name"] = inspected.name
	return state


## Replaces the canvas with [param state] (undo/redo target of snapshot actions).
func restore(state: Dictionary) -> void:
	_e.clear_graph()
	# The restored state is the graph now: write it to the resource before
	# rebuilding, because repair_graph_integrity() (end of the rebuild, every
	# click) restores nodes and wires the resource has and the canvas lacks, and
	# the resource still holds the last debounced save.
	if _e.current_resource != null and state.has("nodes"):
		_e.current_resource.data = {
			"type": state.get("type", "flow_graph_nodes"),
			"version": state.get("version", LoomGraphMigrations.CURRENT_VERSION),
			"min_pos": state.get("min_pos", Vector2.ZERO),
			"nodes": state.nodes,
			"links": state.get("links", []),
			"frames": state.get("frames", []),
		}.duplicate(true)
	if state.has("new_name_counter"):
		_e.new_name_counter = state.new_name_counter
	if state.has("min_pos"):
		LoomNodeIO.create_nodes_from_dict(state, _e, LoomNodeIO._parse_vector2(state.min_pos))
	var exact: Dictionary = state.get("absolute_positions", {})
	for element_name in exact:
		var element := _e.gedit.get_node_or_null(NodePath(element_name)) as GraphElement
		if element != null:
			element.position_offset = Vector2(exact[element_name][0], exact[element_name][1])
	for element_name in state.get("selected_names", []):
		var element := _e.gedit.get_node_or_null(NodePath(element_name)) as GraphElement
		if element is GraphNode or element is GraphFrame:
			element.selected = true
	if state.has("inspected_node_name"):
		_reinspect(state.inspected_node_name)
	_e.queueSave()
	_e.queueRegen()


func _reinspect(element_name: String) -> void:
	var element := _e.gedit.get_node_or_null(NodePath(element_name))
	if element == null:
		return
	_e.inspected_node = element
	if element is GraphNode:
		_e._inspect_graph_element(element)
		if _e.data_inspector:
			_e.data_inspector.setNode(element)
			_e._set_analyze_panel_visible(true)
			_e.current_analyzed_node = element
	elif element is GraphFrame:
		_e._inspect_graph_element(element)


## Records an action already applied: undo restores [param before], redo the
## canvas as it is now.
func record(action_name: String, before: Dictionary) -> void:
	if _e.current_resource == null:
		return
	var after := snapshot()
	_e.last_recorded_undo_action = {"name": action_name, "before": before, "after": after}
	var history := _e.undo_redo
	if history == null:
		return
	history.create_action(action_name, UndoRedo.MERGE_DISABLE, _e._undo_context())
	history.add_do_method(_e, &"load_graph_state", after)
	history.add_undo_method(_e, &"load_graph_state", before)
	history.commit_action(false)
	_e.queueSave()


# --- moving -------------------------------------------------------------------------

func begin_move() -> void:
	_e.drag_start_snapshot = positions()


## Records the drag that just ended as "Move Nodes" (only what actually moved).
func end_move() -> void:
	var start: Dictionary = _e.drag_start_snapshot
	_e.drag_start_snapshot = {}
	var from := {}
	var to := {}
	for element in live_elements():
		var was = start.get(element.name)
		if was == null:
			continue
		var was_at := Vector2(was[0], was[1])
		if element.position_offset.distance_to(was_at) > 0.01:
			from[element.name] = [was_at.x, was_at.y]
			to[element.name] = [element.position_offset.x, element.position_offset.y]
	var history := _e.undo_redo
	if from.is_empty() or history == null or _e.current_resource == null:
		return
	history.create_action("Move Nodes", UndoRedo.MERGE_DISABLE, _e._undo_context())
	history.add_do_method(_e, &"set_nodes_positions", to)
	history.add_undo_method(_e, &"set_nodes_positions", from)
	_e._suppress_next_editor_scene_changed()
	history.commit_action(false)
	_e.queueSave()


func place(by_name: Dictionary) -> void:
	_e._suppress_next_editor_scene_changed()
	for element_name in by_name:
		var element := _e.gedit.get_node_or_null(NodePath(element_name)) as GraphElement
		if element != null:
			element.position_offset = Vector2(by_name[element_name][0], by_name[element_name][1])
	_e.queueSave()


# --- deleting ---------------------------------------------------------------------

## Takes [param nodes] off the canvas with their wires and frame attachments,
## then re-syncs what depended on them (graph parameters, variable lists).
func delete_nodes(nodes: Array[GraphNode]) -> void:
	var resync_inputs := false
	var resync_outputs := false
	var refresh_variables := false
	for node in nodes:
		_e.active_nodes.erase(node)
		var widget := node as LoomNodeWidget
		if widget != null:
			var template := widget.node_template
			if _Nodes.is_input_template(template):
				resync_inputs = true
			elif _Nodes.is_output_template(template):
				resync_outputs = true
			elif _Nodes.is_variable_template(template):
				refresh_variables = true
			_e._wires.forget_node(widget)
		_e._detach_node_from_comment_frames(node.name)
		_e.gedit_nodes_by_name.erase(node.name)
		_e.gedit.remove_child(node)
		node.queue_free()
	if not nodes.is_empty():
		_e._mark_status_counts_dirty()
	if resync_inputs:
		_e.syncGraphParameters()
	if resync_outputs:
		_e.syncGraphOutputs()
	if refresh_variables:
		_e.refreshVariableNodes()
	if not _e._collect_stale_frame_attachments().is_empty() or _e._count_orphan_graph_connections() > 0:
		_e.resync_comment_frames_from_resource()
		_e.prune_invalid_graph_connections()
		_e._rebuild_gedit_nodes_by_name()


func delete_elements(nodes: Array[GraphNode], frames: Array[GraphFrame]) -> void:
	_e.deleteFrames(frames)
	_e.deleteNodes(nodes)
	_e.queueSave()
	_e.inspected_node = null
	_e.queueRegen()


## Deletes [param nodes] and [param frames] as one "Delete Nodes" undo step.
func delete_with_undo(nodes: Array[GraphNode], frames: Array[GraphFrame]) -> void:
	var before := snapshot()
	delete_elements(nodes, frames)
	record("Delete Nodes", before)


func delete_selection() -> void:
	var nodes := _e.getSelectedNodes()
	var frames := _e.getSelectedFrames()
	if nodes.is_empty() and frames.is_empty():
		return
	delete_with_undo(nodes, frames)


## GraphEdit's delete request (its own Delete shortcut), by element name.
func delete_named(names: Array) -> void:
	var nodes: Array[GraphNode] = []
	var frames: Array[GraphFrame] = []
	for element_name in names:
		var element := _e.gedit.get_node_or_null(NodePath(element_name))
		if element is GraphNode:
			nodes.append(element)
		elif element is GraphFrame:
			frames.append(element)
		elif element == null:
			push_error("Failed to find node %s to be deleted" % element_name)
	delete_with_undo(nodes, frames)


## Empties the canvas (no undo step): wires, nodes, frames, inspection.
func clear() -> void:
	_e._evaluation.cancel()
	_e.active_intensity = 0.0
	_e.active_nodes.clear()
	_e._mark_status_counts_dirty()
	_e.gedit.clear_connections()
	_e.input_sources.clear()
	var doomed: Array[GraphNode] = []
	for element in live_elements():
		if element is GraphFrame:
			_e._retire_graph_frame(element as GraphFrame)
		else:
			doomed.append(element as GraphNode)
	for node in doomed:
		_e.gedit.remove_child(node)
		node.queue_free()
	_e.gedit_nodes_by_name.clear()
	_e.inspected_node = null
	_e._inspection.on_canvas_cleared()
	_e._validation.on_canvas_cleared()
	if _e.data_inspector:
		_e.data_inspector.setNode(null)
	_e._set_analyze_panel_visible(false)
	_e.current_analyzed_node = null
