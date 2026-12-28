@tool
class_name LoomGraphValidator
extends RefCounted
## Checks a graph resource for wiring mistakes without running it: the checks
## behind the graph editor's Validate button. Knows nothing of the dock, so it
## also works headless and from scripts:
##
##   for problem in LoomGraphValidator.validate(graph):
##       print(problem.node, ": ", problem.message)
##
## It looks at the saved graph as LoomExecutor would build it (migrated data,
## fresh elements with the saved settings). Per-instance overrides and wired
## parameter ports are not known here. Nested graphs are not opened: validate
## them on their own.

enum Kind {
	## The graph data itself is unusable (unknown template, repeated name).
	InvalidData,
	## A flow input the node cannot do without has no wire.
	UnconnectedInput,
	## Nothing the node produces reaches an output, a spawner or another node a run starts at.
	Unreachable,
	## Several places write the same graph output.
	OutputCollision,
	## A wire joins two ports of types the editor would not let you connect.
	TypeConflict,
	## A Subgraph or Loop node has no graph, or its file is gone.
	MissingSubgraph,
}

const _Wires := preload("res://addons/pcgodot/editor/loom_editor_wires.gd")
const _SUBGRAPH_TEMPLATES: Array[String] = ["subgraph", "loop"]

var _graph: LoomGraphResource
var _compiled: LoomCompiledGraph
var _elements: Array[LoomNodeBase] = []
var _by_name := {}
# [node, input port] -> true for every wired input.
var _wired := {}
# Nodes with a wire into a node the compiler left out.
var _feeds_skipped := {}
# Node name -> its problems.
var _found := {}


## The problems of [param graph], in node order. Each is a Dictionary:
## "kind" (a [enum Kind]), "node" (the node's name, "" when the problem is not
## one node's) and "message". Empty for a clean graph.
static func validate(graph: LoomGraphResource) -> Array[Dictionary]:
	if graph == null:
		return []
	return LoomGraphValidator.new()._run(graph)


func _run(graph: LoomGraphResource) -> Array[Dictionary]:
	_graph = graph
	_compiled = LoomCompiledGraph.for_graph(graph)
	for entry in _compiled.error_entries:
		_report(Kind.InvalidData, entry.node, entry.message)
	_build_elements()
	_read_wires()
	var written := _written_outputs()
	for element in _elements:
		if not element.settings.disabled:
			_check_subgraph(element)
			_check_inputs(element, written)
	_check_types()
	_check_output_names(written)
	_check_reachability()

	var ordered: Array[Dictionary] = []
	for element in _elements:
		ordered.append_array(_found.get(String(element.name), []))
		_found.erase(String(element.name))
	# What is left belongs to nodes that were left out, or to no node.
	for node_name in _found:
		ordered.append_array(_found[node_name])
	return ordered


func _report(kind: Kind, node_name: String, message: String) -> void:
	_found.get_or_add(node_name, []).append({"kind": kind, "node": node_name, "message": message})


# --- the graph as the executor sees it ---------------------------------------------


func _build_elements() -> void:
	for desc in _compiled.nodes:
		var element := desc.node_script.new() as LoomNodeBase
		if element == null:
			_report(Kind.InvalidData, String(desc.name), "Node script %s is not a LoomNodeBase" % desc.script_path)
			continue
		element.name = desc.name
		element.node_template = desc.template
		if desc.settings_prototype == null:
			desc.prepare(element)
		element.settings = desc.new_settings()
		element.refreshFromSettings()
		_elements.append(element)
		_by_name[desc.name] = element


func _read_wires() -> void:
	for link in _compiled.links:
		var source: LoomNodeBase = _by_name.get(StringName(link.from_node))
		var target: LoomNodeBase = _by_name.get(StringName(link.to_node))
		if source == null or target == null:
			continue
		source.dependants.append(link)
		target.deps.append(link)
		_wired[[target.name, link.to_port]] = true
	LoomNodeIO._add_virtual_variable_dependencies(_elements)
	# Wires of a node that was left out: its neighbours are wired as far as the
	# user can see, so only the left-out node itself is reported.
	var skipped := {}
	for entry in _compiled.error_entries:
		if not _by_name.has(StringName(entry.node)):
			skipped[StringName(entry.node)] = true
	var saved_links = _compiled.graph_data.get("links", [])
	if skipped.is_empty() or not (saved_links is Array):
		return
	for link in saved_links:
		if not (link is Dictionary) or not link.has_all(["from_node", "to_node", "to_port"]):
			continue
		var from_name := StringName(str(link.from_node))
		var to_name := StringName(str(link.to_node))
		if skipped.has(from_name):
			_wired[[to_name, int(link.to_port)]] = true
		if skipped.has(to_name):
			_feeds_skipped[from_name] = true


static func _is_generic(element: LoomNodeBase) -> bool:
	return element.has_method("is_multi_port") and element.is_multi_port()


# One port per graph parameter, as the generic Inputs / Outputs nodes show them
# in the dock (outside it they do not know their graph).
static func _parameter_ports(params: Array) -> Array:
	var ports: Array = []
	for param in params:
		if param:
			ports.append({"label": param.name, "data_type": param.data_type})
	return ports


func _inputs_of(element: LoomNodeBase) -> Array:
	if element.node_template == "output" and _is_generic(element):
		return _parameter_ports(_graph.out_params)
	return element.getMeta().get("ins", [])


func _outputs_of(element: LoomNodeBase) -> Array:
	if element.node_template == "input" and _is_generic(element):
		return _parameter_ports(_graph.in_params)
	return element.getMeta().get("outs", [])


# --- checks --------------------------------------------------------------------------


func _check_inputs(element: LoomNodeBase, written: Dictionary) -> void:
	var ins := _inputs_of(element)
	var generic_output := element.node_template == "output" and _is_generic(element)
	for port in range(ins.size()):
		if _wired.has([element.name, port]):
			continue
		var label := String(ins[port].get("label", ""))
		if generic_output:
			# A parameter may be written by an Output node of its own instead.
			if not written.has(label):
				_report(Kind.UnconnectedInput, element.name, "Output '%s' is not connected" % label)
		elif element.is_input_required(port):
			_report(Kind.UnconnectedInput, element.name,
				"Input is not connected" if label.is_empty() else "Input '%s' is not connected" % label)


func _check_subgraph(element: LoomNodeBase) -> void:
	if not _SUBGRAPH_TEMPLATES.has(element.node_template):
		return
	var settings := element.settings
	var nested: LoomGraphResource = settings.graph
	if nested != null:
		# A graph saved inside a scene has a path like "res://a.tscn::id".
		var file := nested.resource_path.get_slice("::", 0)
		if not file.is_empty() and not FileAccess.file_exists(file):
			_report(Kind.MissingSubgraph, element.name, "The graph file %s does not exist" % file)
		return
	if settings.bindings.has("graph"):
		return
	# With graph_attribute the data names the graph. A Subgraph reads it from its
	# Graph pin, the only input it has without a graph of its own.
	if settings.graph_attribute != "" and (element.node_template == "loop" or _wired.has([element.name, 0])):
		return
	_report(Kind.MissingSubgraph, element.name, "No graph is assigned")


func _check_types() -> void:
	for link in _compiled.links:
		var source: LoomNodeBase = _by_name.get(StringName(link.from_node))
		var target: LoomNodeBase = _by_name.get(StringName(link.to_node))
		if source == null or target == null:
			continue
		var outs := _outputs_of(source)
		var output = outs[link.from_port] if link.from_port >= 0 and link.from_port < outs.size() else null
		var input := _input_port(target, link.to_port)
		if not (output is Dictionary) or input.is_empty():
			continue
		var gives := source.port_data_type(output, true)
		var takes := target.port_data_type(input, false)
		if not _Wires.types_compatible(_slot_type(gives), _slot_type(takes)):
			_report(Kind.TypeConflict, target.name, "Input '%s' takes %s, but '%s' of node '%s' gives %s" % [
				input.get("label", ""), LoomData.DataType.find_key(takes), output.get("label", ""),
				source.name, LoomData.DataType.find_key(gives)])


# The flow input or, past those, the wired parameter port at [param port].
func _input_port(element: LoomNodeBase, port: int) -> Dictionary:
	var ins := _inputs_of(element)
	if port < 0:
		return {}
	if port < ins.size():
		return ins[port]
	var saved_ports: Dictionary = _compiled.nodes[_compiled.index_by_name[element.name]].saved_args_port
	for param in element.getExposedParams():
		var saved = saved_ports.get(param.name)
		if saved is Dictionary and int(saved.get("port", -1)) == port:
			return param
	return {}


# Untyped ports keep GraphNode's slot type 0, the editor's wildcard.
static func _slot_type(data_type: int) -> int:
	return 0 if data_type == LoomData.DataType.Invalid else data_type


# Graph output name -> names of the nodes writing it, one entry per write, by
# the rules of LoomExecutor.finalize_state.
func _written_outputs() -> Dictionary:
	var written := {}
	for element in _elements:
		var template := element.node_template
		if element.settings.disabled or not (template == "output" or template.begins_with("output_")):
			continue
		var own_name := String(element.settings.name)
		var named: bool = template != "output" or _graph.out_params.is_empty() \
				or (not _is_generic(element) and _graph.findOutParamByName(own_name) != null)
		if named:
			if not _is_generic(element) or _wired.has([element.name, 0]):
				written.get_or_add(own_name, []).append(String(element.name))
			continue
		for port in range(_graph.out_params.size()):
			var param := _graph.out_params[port]
			if param != null and _wired.has([element.name, port]):
				written.get_or_add(String(param.name), []).append(String(element.name))
	return written


func _check_output_names(written: Dictionary) -> void:
	for output_name in written:
		var writers: Array = written[output_name]
		if writers.size() < 2:
			continue
		var reported := {}
		for writer in writers:
			if reported.has(writer):
				continue
			reported[writer] = true
			var others := PackedStringArray()
			for other in writers:
				if other != writer and not others.has("'%s'" % other):
					others.append("'%s'" % other)
			if others.is_empty():
				_report(Kind.OutputCollision, writer, "The graph has several outputs named '%s'; only one is kept" % output_name)
			else:
				_report(Kind.OutputCollision, writer, "Output '%s' is also written by %s; only one is kept" % [output_name, ", ".join(others)])


# Walks up from the nodes a run starts at. Unlike a run, it also starts at
# disabled ones (switching a spawner off is no wiring mistake) and ignores the
# Data Inspector, which makes the node it shows a starting point. Debug draw (D)
# counts: it is saved with the graph and is all some graphs are for.
func _check_reachability() -> void:
	var reached := {}
	var pending: Array[LoomNodeBase] = []
	for element in _elements:
		element.settings.inspect_enabled = false
		if LoomNodeIO._is_topo_final_root(element) or _feeds_skipped.has(element.name):
			pending.append(element)
	while not pending.is_empty():
		var element: LoomNodeBase = pending.pop_back()
		if reached.has(element.name):
			continue
		reached[element.name] = true
		for link in element.deps:
			var source: LoomNodeBase = _by_name.get(StringName(link.from_node))
			if source != null:
				pending.append(source)
	for element in _elements:
		if not reached.has(element.name):
			_report(Kind.Unreachable, element.name, "Nothing uses its result: it leads to no output, spawner or debug draw, so running the graph skips it")
