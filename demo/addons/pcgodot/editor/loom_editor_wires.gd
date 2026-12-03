@tool
extends RefCounted
## Wires of the graph dock: the GraphEdit connections, the editor's
## [member LoomEditor.input_sources] index that mirrors them, the type check
## for hand-drawn wires and the undoable connect / disconnect requests.
##
## The index maps an input port ([code][to_node, to_port][/code]) to the output
## ports feeding it ([code][[from_node, from_port], ...][/code]); widgets read it
## through [method LoomEditor.get_connected_sources] to draw and label their
## inputs without scanning every wire.

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


## The dictionary shape GraphEdit uses for a wire; also what undo steps store.
static func describe(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> Dictionary:
	return {"from_node": from_node, "from_port": from_port, "to_node": to_node, "to_port": to_port}


func is_drawn(wire: Dictionary) -> bool:
	return _e.gedit.is_node_connected(wire.from_node, wire.from_port, wire.to_node, wire.to_port)


## Draws the wire (once) and indexes it. Wires to or from a node that is not on
## the canvas are ignored: an undo step can name a node a later step removed.
func link(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if not (_e._has_graph_node(from_node) and _e._has_graph_node(to_node)):
		return
	if not _e.gedit.is_node_connected(from_node, from_port, to_node, to_port):
		_e.gedit.connect_node(from_node, from_port, to_node, to_port)
	_e._mark_status_counts_dirty()
	_index_source(from_node, from_port, to_node, to_port)
	_touch_consumer(to_node)


## Removes the wire if it is drawn and always drops it from the index, so a
## stale index entry left by a removed node is cleaned up as well.
func unlink(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _e.gedit.is_node_connected(from_node, from_port, to_node, to_port):
		_e.gedit.disconnect_node(from_node, from_port, to_node, to_port)
	unindex_source(from_node, from_port, to_node, to_port)
	_e._mark_status_counts_dirty()
	_touch_consumer(to_node)


## The consumer of a changed wire reads different input on its next run.
func _touch_consumer(to_node: StringName) -> void:
	var consumer := _e.gedit_nodes_by_name.get(to_node) as LoomNodeWidget
	if consumer != null:
		consumer.dirty = true


func _index_source(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var feeding: Array = _e.input_sources.get_or_add([to_node, to_port], [])
	var source := [from_node, from_port]
	if not feeding.has(source):
		feeding.append(source)


func unindex_source(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var port_key := [to_node, to_port]
	var feeding: Array = _e.input_sources.get(port_key, [])
	if feeding.is_empty():
		return
	var remaining := feeding.filter(func(source: Array) -> bool:
		return not (source[0] == from_node and source[1] == from_port))
	if remaining.is_empty():
		_e.input_sources.erase(port_key)
	else:
		_e.input_sources[port_key] = remaining


func unindex_input(to_node: StringName, to_port: int) -> void:
	_e.input_sources.erase([to_node, to_port])


func unindex_output(from_node: StringName, from_port: int) -> void:
	for port_key in _e.input_sources.keys():
		unindex_source(from_node, from_port, port_key[0], port_key[1])


func sources_of(to_node: StringName, to_port: int) -> Array:
	return _e.input_sources.get([to_node, to_port], [])


## Ports typed Int64 / Double feed Int / Float ports and the other way round;
## see [method LoomEditor.connection_type_family].
static func types_compatible(src_type: int, dst_type: int) -> bool:
	# An untyped (0) port is a wildcard.
	if src_type == 0 or dst_type == 0:
		return true
	return LoomEditor.connection_type_family(src_type) == LoomEditor.connection_type_family(dst_type)


func can_connect(src: LoomNodeWidget, src_port: int, dst: LoomNodeWidget, dst_port: int) -> bool:
	if src == null or dst == null or src == dst:
		push_warning("canConnect. Invalid inputs: ", src, " <-> ", dst)
		return false
	if dst_port >= dst.num_in_ports:
		push_warning("canConnect. dst_port(%d) >= num_in_ports(%d) dst:%s" % [dst_port, dst.num_in_ports, dst.name])
		return false
	if src_port >= src.num_out_ports:
		push_warning("canConnect. src_port(%d) >= num_out_ports(%d) src:%s" % [src_port, src.num_out_ports, src.name])
		return false
	var src_type := src.get_output_port_type(src_port)
	var dst_type := dst.get_input_port_type(dst_port)
	if not types_compatible(src_type, dst_type):
		push_warning("Node types do not match %d vs %d" % [src_type, dst_type])
		return false
	return true


## A wire drawn by hand. Ports that take a single wire drop the wire they had,
## in the same undo step. The replaced wire comes from the live index, not from
## the per-evaluation [code]deps[/code] cache, which misses wires drawn since
## the last evaluation (auto-regenerate off).
func request_connection(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var src := _e.gedit_nodes_by_name.get(from_node) as LoomNodeWidget
	var dst := _e.gedit_nodes_by_name.get(to_node) as LoomNodeWidget
	if not can_connect(src, from_port, dst, to_port):
		return
	var replaced: Array = []
	if not _input_takes_many(dst, to_port):
		for source in sources_of(to_node, to_port):
			replaced.append(describe(source[0], source[1], to_node, to_port))
	var added := [describe(from_node, from_port, to_node, to_port)]
	_commit_change("Connect Nodes", replaced, added)


func request_disconnection(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_commit_change("Disconnect Nodes", [describe(from_node, from_port, to_node, to_port)], [])


static func _input_takes_many(node: LoomNodeWidget, port: int) -> bool:
	var ins: Array = node.getMeta().ins
	if port >= ins.size():
		return true
	return ins[port].get("multiple_connections", true)


## One undo step swapping [param removed] for [param added]; applied directly
## when there is no undo manager (headless tests, no graph open).
func _commit_change(action_name: String, removed: Array, added: Array) -> void:
	var history := _e.undo_redo
	if history == null or _e.current_resource == null:
		_e.apply_connections_change(removed, added)
		return
	history.create_action(action_name, UndoRedo.MERGE_DISABLE, _e._undo_context())
	history.add_do_method(_e, &"apply_connections_change", removed, added)
	history.add_undo_method(_e, &"apply_connections_change", added, removed)
	history.commit_action(true)


func apply_change(removed: Array, added: Array) -> void:
	for wire in removed:
		unlink(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
	for wire in added:
		link(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
	_e.queueSave()
	_e.queueRegen()


## Removes every wire touching an output or input of [param node] from the
## index (the GraphEdit drops its own wires when the node leaves the tree).
func forget_node(node: LoomNodeWidget) -> void:
	for port in range(node.num_ports):
		unindex_input(node.name, port)
	for port in range(node.getMeta().outs.size()):
		unindex_output(node.name, port)


## The wire closest to [param local_pos] (GraphEdit local coordinates), or null
## when none passes within [param max_distance] pixels.
func nearest_to(local_pos: Vector2, max_distance := 20.0):
	var ge := _e.gedit
	var zoom := maxf(ge.zoom, 0.001)
	# Connection lines are laid out in zoomed graph space, offset by the scroll.
	var probe := local_pos + ge.scroll_offset
	var closest = null
	var closest_distance := max_distance
	for wire in ge.connections:
		var src := _e.gedit_nodes_by_name.get(wire.from_node) as GraphNode
		var dst := _e.gedit_nodes_by_name.get(wire.to_node) as GraphNode
		if src == null or dst == null:
			continue
		var start := (src.position_offset + src.get_output_port_position(wire.from_port)) * zoom
		var end := (dst.position_offset + dst.get_input_port_position(wire.to_port)) * zoom
		var polyline := ge.get_connection_line(start, end)
		for i in range(1, polyline.size()):
			var on_segment := Geometry2D.get_closest_point_to_segment(probe, polyline[i - 1], polyline[i])
			var distance := probe.distance_to(on_segment)
			if distance < closest_distance:
				closest_distance = distance
				closest = wire
	return closest
