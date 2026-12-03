@tool
extends RefCounted
## "Collapse Selected to Subgraph": moves the selected nodes into a new graph
## resource saved next to the open graph (subgraph_collapsed[_N].tres) and
## replaces them with one Subgraph node, as a single undo step.
##
## Wires crossing the selection become the subgraph's interface: every output
## port outside the selection that feeds selected nodes becomes a graph input
## (with an Input node wired to the same targets inside), every selected output
## port that feeds nodes outside becomes a graph output (with an Output node).
## The parent graph then wires the Subgraph node's ports in their place.

const _FALLBACK_TYPE := LoomData.DataType.Float
## Spacing of the generated Input / Output nodes inside the subgraph.
const _ROW_STEP := 150.0
const _INPUT_COLUMN_X := -250.0
const _OUTPUT_GAP_X := 100.0

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


func collapse() -> void:
	var picked := _e.getSelectedNodes()
	if picked.is_empty():
		return
	var path := _free_path()
	var before := _e.get_graph_snapshot()
	var inside := {}
	for node in picked:
		inside[node.name] = true
	var crossing := _split_wires(inside)
	var inner := _build_subgraph(picked, crossing)
	var saved := LoomGraphResource.new()
	saved.data = inner.data
	saved.in_params = inner.in_params
	saved.out_params = inner.out_params
	if ResourceSaver.save(saved, path) != OK:
		push_error("Failed to save collapsed subgraph to %s" % path)
		return
	# Read back from disk, bypassing the cache, so the node holds the saved file.
	var subgraph = ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REPLACE)
	var after := _parent_after(before, inside, crossing, subgraph, _centre_of(picked))
	_e.load_graph_state(after)
	_e.record_undo_action("Collapse to Subgraph", before)


## subgraph_collapsed.tres next to the open graph (res:// for an unsaved
## one), or the first subgraph_collapsed_<n>.tres that does not exist yet.
func _free_path() -> String:
	var folder := "res://"
	var graph := _e.current_resource
	if graph != null and not graph.resource_path.is_empty():
		folder = graph.resource_path.get_base_dir()
	var path := folder.path_join("subgraph_collapsed.tres")
	var n := 1
	while ResourceLoader.exists(path):
		path = folder.path_join("subgraph_collapsed_%d.tres" % n)
		n += 1
	return path


## Sorts the canvas wires into those inside the selection and the crossing
## ones, grouped by the output port they leave (first-seen order):
## {"inner": [wire], "into": [group], "out_of": [group]}, where a group is
## {"from_node", "from_port", "targets": [{"to_node", "to_port"}]}.
func _split_wires(inside: Dictionary) -> Dictionary:
	var inner: Array = []
	var into := {}
	var out_of := {}
	for wire in _e.gedit.connections:
		var from_inside := inside.has(wire.from_node)
		var to_inside := inside.has(wire.to_node)
		if from_inside and to_inside:
			inner.append(_link(wire.from_node, wire.from_port, wire.to_node, wire.to_port))
		elif to_inside:
			_add_to_group(into, wire)
		elif from_inside:
			_add_to_group(out_of, wire)
	return {"inner": inner, "into": into.values(), "out_of": out_of.values()}


static func _add_to_group(groups: Dictionary, wire: Dictionary) -> void:
	var group: Dictionary = groups.get_or_add([wire.from_node, wire.from_port], {
		"from_node": wire.from_node,
		"from_port": wire.from_port,
		"targets": [],
	})
	group.targets.append({"to_node": wire.to_node, "to_port": wire.to_port})


## Label and data type of a port of a node on the canvas; [param found] is
## false when the node or port does not exist (fallback label and type used).
func _port(node_name: StringName, side: String, port: int, fallback_label: String) -> Dictionary:
	var info := {"label": fallback_label, "data_type": _FALLBACK_TYPE, "found": false}
	var node = _e.gedit_nodes_by_name.get(node_name)
	if node == null:
		return info
	var ports: Array = node.getMeta()[side]
	if port < ports.size():
		info.label = ports[port].get("label", fallback_label)
		info.data_type = ports[port].get("data_type", _FALLBACK_TYPE)
		info.found = true
	return info


## A link entry of the saved graph data. Names keep the type they come with
## (StringName from the canvas, String for the generated nodes), as saved before.
static func _link(from_node, from_port: int, to_node, to_port: int) -> Dictionary:
	return {"from_node": from_node, "from_port": from_port, "to_node": to_node, "to_port": to_port}


static func _parameter(param_name: String, data_type: int) -> LoomGraphParameter:
	var param := LoomGraphParameter.new()
	param.name = param_name
	param.data_type = data_type
	return param


static func _node_entry(position: Vector2, node_name: String, template: String, settings: Dictionary) -> Dictionary:
	return {
		"position": position,
		"name": node_name,
		"template": template,
		"show_disconnected_inputs": false,
		"args_port": {},
		"settings": settings,
	}


## The subgraph's data dictionary and parameters. Records on each crossing
## group the subgraph port it became ("port").
func _build_subgraph(picked: Array[GraphNode], crossing: Dictionary) -> Dictionary:
	var data: Dictionary = LoomNodeIO.nodes_as_dict(picked, [], _e)
	var origin := LoomNodeIO._parse_vector2(data.get("min_pos", Vector2.ZERO))
	var entries: Array = data.get("nodes", [])
	var links: Array = crossing.inner.duplicate()
	var in_params: Array[LoomGraphParameter] = []
	for i in crossing.into.size():
		var group: Dictionary = crossing.into[i]
		var first_target: Dictionary = group.targets[0]
		var port := _port(first_target.to_node, "ins", first_target.to_port, "in")
		var param_name := "in_%s_%s" % [first_target.to_node, port.label]
		in_params.append(_parameter(param_name, port.data_type))
		var input_name := "input_" + param_name
		entries.append(_node_entry(Vector2(_INPUT_COLUMN_X, i * _ROW_STEP), input_name, input_name,
			{"name": param_name, "data_type": port.data_type}))
		for target in group.targets:
			links.append(_link(input_name, 0, target.to_node, target.to_port))
		group.port = i
	# Output nodes go right of the rightmost selected node.
	var right_edge := -INF
	for node in picked:
		right_edge = maxf(right_edge, (node.position_offset.x + node.size.x) / _e.ui_scale)
	var out_params: Array[LoomGraphParameter] = []
	for i in crossing.out_of.size():
		var group: Dictionary = crossing.out_of[i]
		var port := _port(group.from_node, "outs", group.from_port, "out")
		var param_name := "out_%s_%s" % [group.from_node, port.label]
		var output_name := "output_" + param_name
		entries.append(_node_entry(Vector2(right_edge - origin.x + _OUTPUT_GAP_X, i * _ROW_STEP), output_name, "output",
			{"name": param_name, "data_type": port.data_type}))
		links.append(_link(group.from_node, group.from_port, output_name, 0))
		var param := LoomGraphParameter.new()
		param.name = param_name
		# Without a known port the parameter keeps LoomGraphParameter's default type.
		if port.found:
			param.data_type = port.data_type
		out_params.append(param)
		group.port = i
	data["nodes"] = entries
	data["links"] = links
	return {"data": data, "in_params": in_params, "out_params": out_params}


## Mean position_offset of the picked nodes (where the Subgraph node goes).
static func _centre_of(picked: Array[GraphNode]) -> Vector2:
	var total := Vector2.ZERO
	for node in picked:
		total += node.position_offset
	return total / picked.size()


## The parent graph state after the collapse: the picked nodes, their wires
## and frame memberships replaced by the Subgraph node and its wires.
func _parent_after(before: Dictionary, inside: Dictionary, crossing: Dictionary, subgraph, centre: Vector2) -> Dictionary:
	var node_name: String = _e.getNewName("subgraph")
	var origin := LoomNodeIO._parse_vector2(before.min_pos)
	var nodes: Array = before.nodes.filter(func(entry: Dictionary) -> bool: return not inside.has(entry.name))
	nodes.append(_node_entry(centre / _e.ui_scale - origin, node_name, "subgraph", {"graph": subgraph}))
	var links: Array = before.links.filter(func(link: Dictionary) -> bool:
		return not (inside.has(link.from_node) or inside.has(link.to_node)))
	for group in crossing.into:
		links.append(_link(group.from_node, group.from_port, node_name, group.port))
	for group in crossing.out_of:
		for target in group.targets:
			links.append(_link(node_name, group.port, target.to_node, target.to_port))
	var frames: Array = []
	for entry in before.frames:
		if entry.name in before.selected_names:
			continue
		var members: Array[StringName] = []
		for member in entry.attached:
			if not inside.has(member):
				members.append(member)
		# A copy: before is the undo state and keeps its memberships.
		var frame: Dictionary = entry.duplicate()
		frame.attached = members
		frames.append(frame)
	var exact := {}
	for entry in nodes + frames:
		if entry.name == node_name:
			exact[node_name] = [centre.x, centre.y]
		elif before.absolute_positions.has(entry.name):
			exact[entry.name] = before.absolute_positions[entry.name]
	return {
		"type": "flow_graph_nodes",
		"version": 1,
		"min_pos": before.min_pos,
		"zoom": before.zoom,
		"scroll_offset": before.scroll_offset,
		"new_name_counter": _e.new_name_counter,
		"absolute_positions": exact,
		"selected_names": [node_name],
		"inspected_node_name": node_name,
		"nodes": nodes,
		"links": links,
		"frames": frames,
	}
