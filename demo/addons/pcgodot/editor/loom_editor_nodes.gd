@tool
extends RefCounted
## Node types and node creation for the graph dock: the snapshot of registered
## node scripts ([member LoomEditor.node_types]), building a widget for a
## template, the undoable "Add Node" (with the wire a dropped drag asks for),
## reroutes spliced into wires, and keeping the graph's in/out parameters in
## step with its Input / Output nodes.

const _MissingNode := preload("res://addons/pcgodot/editor/loom_missing_node.gd")

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


# --- node types -------------------------------------------------------------------

static func is_node_script_file(file_name: String) -> bool:
	var trimmed := file_name.strip_edges()
	return trimmed.ends_with(".gd") and not trimmed.begins_with(".")


## [param file_name] as a res:// path, relative names resolved against
## [param base_directory]. Empty for uid:// references, which cannot be scanned.
static func script_path(file_name: String, base_directory: String) -> String:
	var path := file_name.strip_edges().trim_suffix(".uid")
	if path.is_empty() or path.begins_with("uid://"):
		return ""
	return path if path.begins_with("res://") else base_directory.path_join(path)


## Loads the node script and records its meta_node under [param template]. An
## unchanged script (same path and modification time) is kept as is unless
## [param force_reload].
func register(template: String, file_name: String, base_directory: String, force_reload: bool) -> void:
	var path := script_path(file_name, base_directory)
	if path.is_empty():
		if file_name.begins_with("uid://"):
			push_warning("Skipping uid-based node script reference: %s" % file_name)
		return
	if not ResourceLoader.exists(path, "Script"):
		push_warning("Skipping missing node script %s" % path)
		return
	var mtime := FileAccess.get_modified_time(path)
	var known: Dictionary = _e.node_types.get(template, {})
	var unchanged: bool = not known.is_empty() and known.get("full_res_path", "") == path and known.get("last_modified_time", -1) == mtime
	if unchanged and not force_reload:
		return
	var mode := ResourceLoader.CACHE_MODE_REPLACE if force_reload else ResourceLoader.CACHE_MODE_REUSE
	var script := ResourceLoader.load(path, "Script", mode) as Script
	if script == null:
		push_error("Failed to load class %s" % path)
		return
	if not _compile(script, force_reload or (not known.is_empty() and known.get("last_modified_time", -1) != mtime)):
		push_error("Script %s failed to compile or cannot be instantiated" % path)
		return
	var meta := _read_meta(script, path)
	if meta.is_empty():
		return
	meta.factory = script
	meta.full_res_path = path
	meta.last_modified_time = mtime
	var previous_path := String(known.get("full_res_path", ""))
	if not known.is_empty() and previous_path != path:
		push_warning("Node template '%s' from %s overrides %s" % [template, path, previous_path])
	_e.node_types[template] = meta


## Makes sure [param script] can be instantiated: reloads it when it changed on
## disk (or never compiled), and once more without keeping state as a last try.
static func _compile(script: Script, changed: bool) -> bool:
	if changed or not script.can_instantiate():
		script.reload(true)
	if script.can_instantiate():
		return true
	return script.reload(false) == OK and script.can_instantiate()


## The script's meta_node, or {} (with a warning) when it is not a usable node.
static func _read_meta(script: Script, path: String) -> Dictionary:
	var instance = script.new()
	var element := instance as LoomNodeBase
	if element == null:
		push_warning("Skipping non-PCG-node script %s" % path)
		if instance is Object and not (instance is RefCounted):
			instance.free()
		return {}
	var meta: Dictionary = element.getMeta()
	if meta.is_empty():
		push_warning("Skipping node with empty metadata %s" % path)
	return meta


## Registers every node template of the node registry, resolved exactly as
## games resolve them (LoomNodeRegistry.list_templates: the first directory
## wins; a hidden duplicate or a third-party script with a reserved input_ /
## output_ name is reported and left out), directory by directory in file-name
## order, then the graph's
## own input_* / output_* templates.
func scan_all(force: bool) -> void:
	_e.node_types.clear()
	_e.node_registry_version = LoomNodeRegistry.get_version()
	var templates := LoomNodeRegistry.list_templates(true)
	for template in templates:
		var path: String = templates[template]
		register(template, path.get_file(), path.get_base_dir(), force)
	register_graph_parameters()


## input_<name> / output_<name> templates for the open graph's parameters.
func register_graph_parameters() -> void:
	var graph := _e.current_resource
	if graph == null:
		return
	for param in graph.in_params:
		_e.registerInputNodeType(param)
	if "out_params" in graph:
		for param in graph.out_params:
			_e.registerOutputNodeType(param)


## Registers [param template] on demand: input_* / output_* map to the generic
## Input / Output scripts, anything else is looked up in the node registry.
func ensure_registered(template: String) -> bool:
	if _e.node_types.has(template):
		return true
	if template.begins_with("input_"):
		_e.registerNodeType(template, "input.gd")
	elif template.begins_with("output_"):
		_e.registerNodeType(template, "output.gd")
	else:
		var path := LoomNodeRegistry.get_node_script_path(template)
		if not path.is_empty():
			_e.registerNodeType(template, path.get_file(), path.get_base_dir())
	return _e.node_types.has(template)


# --- creating nodes -----------------------------------------------------------------

static func is_input_template(template: String) -> bool:
	return template == "input" or template.begins_with("input_")


static func is_output_template(template: String) -> bool:
	return template == "output" or template.begins_with("output_")


static func is_variable_template(template: String) -> bool:
	return template == "set_variable" or template == "get_variable"


## Whether an Input (or Output, with [param inputs] false) node on the canvas
## already uses [param param_name].
func has_parameter_node_named(param_name: String, inputs: bool) -> bool:
	for node in _e.getAllNodes():
		var matches := is_input_template(node.node_template) if inputs else is_output_template(node.node_template)
		if matches and node.settings and node.settings.name == param_name:
			return true
	return false


## [param base], or base_1, base_2... whichever is not taken yet.
func _free_parameter_name(base: String, inputs: bool) -> String:
	var candidate := base
	var suffix := 1
	while has_parameter_node_named(candidate, inputs):
		candidate = "%s_%d" % [base, suffix]
		suffix += 1
	return candidate


## Default settings for a new node of [param template]. A fresh Input / Output
## node gets the first unused in_val / out_val name.
func _default_settings(template: String, meta: Dictionary) -> LoomNodeSettings:
	if not meta.has("settings"):
		return LoomNodeSettings.new()
	var settings = meta.settings.new()
	if template == "input" and settings.name == "in_val":
		settings.name = _free_parameter_name("in_val", true)
	elif template == "output" and settings.name == "out_val":
		settings.name = _free_parameter_name("out_val", false)
	return settings


## Builds the widget for [param template] at the drop position and puts it on
## the canvas. No undo step; see [method add_with_undo].
func build(template: String, node_name: String, settings, initialize: bool) -> LoomNodeWidget:
	ensure_registered(template)
	var meta: Dictionary = _e.node_types.get(template, {})
	if meta.is_empty():
		push_error("node_type %s is not registered" % template)
		return null
	var element := meta.factory.new() as LoomNodeBase
	if element == null:
		push_error("node_type %s does not create a LoomNodeBase" % template)
		return null
	element.node_template = template
	element.name = node_name
	# Nothing has run for a new node (added, pasted or rebuilt by undo/redo): the
	# next run must include it even if nothing else marks it dirty.
	element.dirty = true
	var widget := _widget_script_for(element).new() as LoomNodeWidget
	widget.name = node_name
	widget.element = element
	widget.ui_scale = _e.ui_scale
	widget.position_offset = _e.localToGraphCoords(_e.local_drop_position)
	widget.settings = settings if settings else _default_settings(template, meta)
	if template == "set_variable":
		_e.ensureSetVariableNameUnique(widget, false)
	widget.settings.title = meta.title
	widget.title = widget.getTitle()
	widget.size = Vector2(32, 32)
	widget.tooltip_text = meta.get("tooltip", "")
	if initialize:
		widget.initFromScript()
		widget.refreshFromSettings()
		_e.refreshSignalsInputArgs(widget)
	_e.gedit.add_child(widget)
	_e.gedit_nodes_by_name[widget.name] = widget
	_e._mark_status_counts_dirty()
	return widget


## Puts a placeholder for a saved node whose [param template] has no script on
## the canvas (see loom_missing_node.gd): titled "Missing: <template>", shown
## in the error colour, with [param num_ins] / [param num_outs] untyped ports
## so the saved wires can be restored, and keeping [param entry] to save it
## back unchanged. Ports are built by the caller (initFromScript).
func build_placeholder(template: String, node_name: String, entry: Dictionary, num_ins: int, num_outs: int) -> LoomNodeWidget:
	var element := _MissingNode.new()
	element.setup(template, entry, num_ins, num_outs)
	element.node_template = template
	element.name = node_name
	element.dirty = true
	var widget := LoomEditor.NODE_WIDGET_SCRIPT.new() as LoomNodeWidget
	widget.name = node_name
	widget.element = element
	widget.ui_scale = _e.ui_scale
	widget.settings = LoomNodeSettings.new()
	widget.settings.title = element.getMeta().title
	widget.title = widget.getTitle()
	widget.size = Vector2(32, 32)
	widget.tooltip_text = element.missing_message()
	# Styled in the error colour from the start (the loader reports the error).
	element.err = element.missing_message()
	_e.gedit.add_child(widget)
	_e.gedit_nodes_by_name[widget.name] = widget
	_e._mark_status_counts_dirty()
	return widget


static func _widget_script_for(element: LoomNodeBase) -> Script:
	if element.has_method("widget_script"):
		var custom = element.widget_script()
		if custom is Script:
			return custom
	return LoomEditor.NODE_WIDGET_SCRIPT


## Adds a node of [param template] as one undo step. When the add-node popup
## was opened by dropping a wire, the new node is wired to that port (first
## port on its side) if the types allow it.
func add_with_undo(template: String, settings) -> LoomNodeWidget:
	_e.ensureCurrentResource()
	var selection_before := _e._get_selected_graph_element_names()
	var counter_before := _e.new_name_counter
	var node := build(template, _e.getNewName(template), settings, true)
	if node == null:
		return null
	var wires := _wire_to_drag_origin(node)
	for selected in _e.getSelectedNodes():
		selected.selected = false
	node.selected = true
	node.visible = true
	_record_add(node, wires, selection_before, counter_before)
	_e._sync_graph_parameters_for_node_template(template)
	if is_variable_template(template):
		_e.refreshVariableNodes()
	return node


## Wires [param node] to the port a dropped wire came from (and forgets the
## drag). Returns the wires made, as undo data.
func _wire_to_drag_origin(node: LoomNodeWidget) -> Array:
	var made: Array = []
	if not _e.auto_connect_from_node.is_empty():
		var source = _e.gedit_nodes_by_name.get(_e.auto_connect_from_node)
		if _e.canConnect(source, _e.auto_connect_from_port, node, 0):
			_e.connect_nodes(_e.auto_connect_from_node, _e.auto_connect_from_port, node.name, 0)
			made.append(_e._wires.describe(_e.auto_connect_from_node, _e.auto_connect_from_port, node.name, 0))
		_e.auto_connect_from_node = ""
	if not _e.auto_connect_to_node.is_empty():
		var target = _e.gedit_nodes_by_name.get(_e.auto_connect_to_node)
		if _e.canConnect(node, 0, target, _e.auto_connect_to_port):
			_e.connect_nodes(node.name, 0, _e.auto_connect_to_node, _e.auto_connect_to_port)
			made.append(_e._wires.describe(node.name, 0, _e.auto_connect_to_node, _e.auto_connect_to_port))
		_e.auto_connect_to_node = ""
	return made


## Records the add (already done) as "Add Node": redo rebuilds the node from
## its saved description, undo removes it; both restore selection and the
## name counter of their side.
func _record_add(node: LoomNodeWidget, wires: Array, selection_before: Array, counter_before: int) -> void:
	var selection_after := _e._get_selected_graph_element_names()
	var counter_after := _e.new_name_counter
	var description := _e._get_added_node_undo_data(node)
	_e._set_new_name_counter(counter_after)
	_e._suppress_next_editor_scene_changed()
	var history := _e.undo_redo
	if history != null and _e.current_resource != null:
		history.create_action("Add Node", UndoRedo.MERGE_DISABLE, _e._undo_context())
		history.add_do_method(_e, &"_restore_added_node", description, wires, selection_after, counter_after)
		history.add_undo_method(_e, &"_remove_added_node", node.name, selection_before, counter_before, not wires.is_empty())
		history.commit_action(false)
	_e.queueSave()
	if not wires.is_empty():
		_e.markAllNodesAsDirty()
		_e.queueRegen()


## What redo needs to rebuild an added node.
func describe_added(node: LoomNodeWidget) -> Dictionary:
	node.refreshConnectionFlags()
	return {
		"name": node.name,
		"template": node.node_template,
		"position_offset": node.position_offset,
		"show_disconnected_inputs": node.show_disconnected_inputs,
		"args_port": node.args_ports_by_name.duplicate(true),
		"settings": LoomNodeIO.resource_to_dict(node.settings).duplicate(true),
	}


## Redo of "Add Node".
func restore_added(description: Dictionary, wires: Array, selection: Array, counter: int) -> void:
	_e._suppress_next_editor_scene_changed()
	var node := _e.gedit.get_node_or_null(NodePath(description.name)) as LoomNodeWidget
	if node == null:
		node = build(description.template, description.name, null, false)
		if node == null:
			return
		node.position_offset = description.position_offset
		node.show_disconnected_inputs = description.get("show_disconnected_inputs", false)
		node.args_ports_by_name = description.get("args_port", {}).duplicate(true)
		LoomNodeIO.dict_to_resource(description.get("settings", {}), node.settings)
		node.initFromScript()
		node.refreshFromSettings()
	for wire in wires:
		if not _e._wires.is_drawn(wire):
			_e.connect_nodes(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
	node.visible = true
	# Queue the save before the selection: selecting runs the click-time repair,
	# which trusts the resource unless a save is pending.
	_e.queueSave()
	_e._restore_graph_selection(selection)
	_e._set_new_name_counter(counter)
	_e._sync_graph_parameters_for_node_template(node.node_template)
	if not wires.is_empty():
		_e.markAllNodesAsDirty()
		_e.queueRegen()


## Undo of "Add Node".
func remove_added(node_name: StringName, selection: Array, counter: int, had_wires: bool) -> void:
	_e._suppress_next_editor_scene_changed()
	var node := _e.gedit.get_node_or_null(NodePath(node_name)) as GraphNode
	if node != null:
		if _e.inspected_node == node:
			_e.inspected_node = null
		if _e.data_inspector and _e.data_inspector.node == node:
			_e.data_inspector.setNode(null)
			_e._set_analyze_panel_visible(false)
			_e.current_analyzed_node = null
		var removed: Array[GraphNode] = [node]
		_e.deleteNodes(removed)
	# Before the selection, which would otherwise restore the node from the
	# resource (see restore_added).
	_e.queueSave()
	_e._restore_graph_selection(selection)
	_e._set_new_name_counter(counter)
	if had_wires:
		_e.markAllNodesAsDirty()
		_e.queueRegen()


## Splices a reroute into [param wire] at [param local_position] (canvas-local),
## as one "Insert Reroute" undo step.
func insert_reroute(wire: Dictionary, local_position: Vector2) -> LoomNodeWidget:
	if wire.is_empty():
		return null
	_e.ensureCurrentResource()
	var before := _e.get_graph_snapshot()
	_e.local_drop_position = local_position
	var reroute := build("reroute", _e.getNewName("reroute"), null, true)
	if reroute == null:
		return null
	var footprint: Vector2 = reroute.custom_minimum_size
	if footprint == Vector2.ZERO:
		footprint = reroute.size
	# Centred on the click.
	reroute.position_offset = _e.localToGraphCoords(local_position) - footprint * 0.5
	_e.disconnect_nodes(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
	_e.connect_nodes(wire.from_node, wire.from_port, reroute.name, 0)
	_e.connect_nodes(reroute.name, 0, wire.to_node, wire.to_port)
	for selected in _e.getSelectedNodes():
		selected.selected = false
	reroute.selected = true
	reroute.visible = true
	_e.queueSave()
	_e.markAllNodesAsDirty()
	_e.queueRegen()
	_e.record_undo_action("Insert Reroute", before)
	return reroute


# --- graph parameters -------------------------------------------------------------

## Rebuilds the graph's in_params (or out_params) from the Input (or Output)
## nodes on the canvas, in canvas order and without duplicate names. Existing
## parameter resources are kept (their type follows the node); a multi-port
## Input / Output node keeps every declared parameter as well.
func sync_parameters(inputs: bool) -> void:
	var graph := _e.current_resource
	if graph == null:
		return
	var generic := "input" if inputs else "output"
	var declared: Array = graph.in_params if inputs else (graph.out_params if "out_params" in graph else [])
	var keep_declared := false
	var param_nodes: Array[LoomNodeWidget] = []
	for node in _e.getAllNodes():
		if node.node_template == generic and _e._is_multi_port_flow_node(node):
			keep_declared = true
		elif _is_single_parameter_node(node, inputs):
			param_nodes.append(node)
	var synced: Array[LoomGraphParameter] = []
	var taken := {}
	if keep_declared:
		for param in declared:
			if param and not taken.has(param.name):
				taken[param.name] = true
				synced.append(param)
	for node in param_nodes:
		var param_name: String = node.settings.name
		if param_name.is_empty() or taken.has(param_name):
			continue
		taken[param_name] = true
		synced.append(_parameter_for(declared, param_name, node.settings.data_type))
	if inputs:
		graph.in_params = synced
	else:
		graph.out_params = synced
	graph.in_params_changed.emit()


## The declared parameter named [param param_name] (retyped to
## [param data_type]), or a new one.
static func _parameter_for(declared: Array, param_name: String, data_type: int) -> LoomGraphParameter:
	for param in declared:
		if param and param.name == param_name:
			if param.data_type != data_type:
				param.data_type = data_type
			return param
	var created := LoomGraphParameter.new()
	created.name = param_name
	created.data_type = data_type
	return created


## An Input / Output node that stands for one parameter (input_<name>, or a
## single-port generic node).
func _is_single_parameter_node(node: LoomNodeWidget, inputs: bool) -> bool:
	if node == null or node.settings == null:
		return false
	var generic := "input" if inputs else "output"
	if node.node_template.begins_with(generic + "_"):
		return true
	return node.node_template == generic and not _e._is_multi_port_flow_node(node)


## Declares a new graph input and registers its input_<name> template.
func declare_input(param_name: String, data_type: int) -> void:
	var param := LoomGraphParameter.new()
	param.name = param_name
	param.data_type = data_type
	_e.current_resource.in_params.append(param)
	_e.current_resource.in_params_changed.emit()
	_e.registerInputNodeType(param)


## Adds an Input (or Output) node for the graph parameter at [param index].
func add_parameter_node(index: int, inputs: bool) -> LoomNodeWidget:
	var graph := _e.current_resource
	var param: LoomGraphParameter = graph.in_params[index] if inputs else graph.out_params[index]
	var settings = LoomInputNodeSettings.new() if inputs else LoomOutputNodeSettings.new()
	settings.name = param.name
	settings.data_type = param.data_type
	return add_with_undo(("input_%s" if inputs else "output_%s") % param.name, settings)


## "Promote To Parameter" on a parameter input row: declares a graph input
## named after the node and port, adds its Input node left of the node and
## wires it to the port.
func promote_to_parameter(row: LoomPortRow) -> void:
	var node := row.node_widget()
	var port_label: String = row.port_info.label
	declare_input("%s - %s" % [node.getMeta().title, port_label], row.port_info.data_type)
	var input_node := add_parameter_node(_e.current_resource.in_params.size() - 1, true)
	if input_node == null:
		return
	input_node.position_offset.x = node.position_offset.x - input_node.size.x - 40
	input_node.position_offset.y -= input_node.size.y - 15
	_e._on_graph_edit_connection_request(input_node.name, 0, node.name, row.port_info.port)
