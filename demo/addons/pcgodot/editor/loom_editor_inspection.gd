@tool
extends RefCounted
## What the dock shows about the selection: which object Godot's inspector
## edits for a canvas element (a node's settings, the graph resource for the
## generic Input / Output nodes), reacting to edits made there, and the inline
## Data Inspector ("Analyze", A) with its panel.

const _Nodes := preload("res://addons/pcgodot/editor/loom_editor_nodes.gd")

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


# --- Godot's inspector --------------------------------------------------------------

func connect_inspector(attach: bool) -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector == null:
		return
	var handler := _e._on_native_inspector_property_edited
	if attach and not inspector.property_edited.is_connected(handler):
		inspector.property_edited.connect(handler)
	elif not attach and inspector.property_edited.is_connected(handler):
		inspector.property_edited.disconnect(handler)


## Shows [param target] in Godot's inspector (re-editing it when it is already
## shown, so its property list is rebuilt).
func inspect(target: Object) -> void:
	_e.native_inspector_target = target
	# There is no editor inspector outside the editor (headless dock tests).
	if target == null or not is_instance_valid(target) or not Engine.is_editor_hint():
		return
	var inspector := EditorInterface.get_inspector()
	if inspector != null and inspector.get_edited_object() == target:
		inspector.edit(null)
	EditorInterface.inspect_object(target, "", true)


## A canvas element in the inspector: a node shows its settings; the generic
## Input / Output nodes edit the graph's parameter lists instead.
func inspect_element(element: Node) -> void:
	_e.inspected_node = element
	var target: Object = element
	var widget := element as LoomNodeWidget
	if widget != null:
		var generic_port := widget.node_template == "input" or widget.node_template == "output"
		if generic_port and _e.current_resource != null:
			target = _e.current_resource
		elif widget.settings != null:
			target = widget.settings
	inspect(target)


func _edited_object() -> Object:
	var inspector := EditorInterface.get_inspector()
	return inspector.get_edited_object() if inspector != null else _e.native_inspector_target


## Routes an edit made in Godot's inspector to whatever it affects.
func on_property_edited(property: String) -> void:
	var edited := _edited_object()
	if edited == null or edited == _e.editor_settings_proxy:
		return
	var graph := _e.current_resource
	if graph != null:
		if edited == graph:
			apply_parameter_edit(property)
			return
		if graph.in_params.has(edited):
			apply_parameter_edit("in_params")
			return
		if "out_params" in graph and graph.out_params.has(edited):
			apply_parameter_edit("out_params")
			return
	var widget := _e.inspected_node as LoomNodeWidget
	if widget != null and (edited == widget.settings or edited == widget):
		_e.onNodePropertyChanged(property)
	elif edited is GraphFrame or edited is GraphNode:
		_e.queueSave()


## After an edit of the graph's in_params / out_params (the list or one
## parameter): rebuilds the Input / Output nodes and re-runs. Returns false for
## any other property.
func apply_parameter_edit(property: String) -> bool:
	if not (property.begins_with("in_params") or property.begins_with("out_params")):
		return false
	var graph := _e.current_resource
	if graph == null:
		return false
	graph.emit_changed()
	graph.in_params_changed.emit()
	for node in _e.getAllNodes():
		if _Nodes.is_input_template(node.node_template) or _Nodes.is_output_template(node.node_template):
			node.initFromScript()
			node.refreshFromSettings()
			_e.refreshSignalsInputArgs(node)
	_e.queueSave()
	_e.queueRegen()
	return true


## An edit of the inspected node's settings: refresh the node, keep graph
## parameters and variable names consistent, save and re-run.
func on_node_property_changed(property: String) -> void:
	if apply_parameter_edit(property):
		return
	var element := _e.inspected_node
	if not (element is GraphNode):
		return
	element.onPropChanged(property)
	element.refreshFromSettings()
	var widget := element as LoomNodeWidget
	if widget != null:
		_follow_up(widget, property)
	_e.queueSave()
	_e.queueRegen()


func _follow_up(widget: LoomNodeWidget, property: String) -> void:
	var template := widget.node_template
	var renames_parameter := property == "name" or property == "data_type"
	if _Nodes.is_input_template(template):
		if renames_parameter:
			_e.normalizeDynamicNodeTemplate(widget)
			_e.syncGraphParameters()
	elif _Nodes.is_output_template(template):
		if renames_parameter:
			_e.normalizeDynamicNodeTemplate(widget)
			_e.syncGraphOutputs()
	elif _Nodes.is_variable_template(template):
		if template == "set_variable" and property == "variable_name":
			_e.ensureSetVariableNameUnique(widget)
			inspect_element(widget)
		if property == "variable_name" or property == "node_color":
			_e.refreshVariableNodes()


## Re-shows the first of [param nodes] that the inspector is showing, so its
## rows reflect a change made outside the inspector.
func refresh_if_showing(nodes: Array) -> void:
	for node in nodes:
		if not is_instance_valid(node) or not (node is LoomNodeWidget):
			continue
		var target := _e.native_inspector_target
		if _e.inspected_node == node or target == node or target == node.settings:
			inspect_element(node)
			return


# --- Data Inspector --------------------------------------------------------------------

func set_panel_visible(shown: bool) -> void:
	var panel := _e.analyze_panel
	if panel == null:
		return
	panel.visible = shown
	if shown:
		panel.move_to_front()
	else:
		_e.current_analyzed_node = null


func _panel_open() -> bool:
	return _e.analyze_panel != null and _e.analyze_panel.visible


## A on a hovered node: shows its data, or closes the panel when it already shows it.
func analyze_node(node: LoomNodeWidget) -> void:
	if not _e.data_inspector:
		return
	var shown_before = _e.data_inspector.node
	if _panel_open() and _e.current_analyzed_node and node == _e.current_analyzed_node:
		_close([node])
		return
	_show(node, shown_before)


## A / Analyze button on the selection: shows the single selected node's data;
## closes the panel when it shows that node already or the selection is not
## exactly one node.
func analyze_selection() -> void:
	if not _e.data_inspector:
		return
	var selected := _e.getSelectedNodes()
	var shown_before = _e.data_inspector.node
	var single: bool = selected.size() == 1
	var same_again: bool = single and _e.current_analyzed_node and selected[0] == _e.current_analyzed_node
	if not single or (_panel_open() and same_again):
		_close([shown_before])
		return
	_show(selected[0], shown_before)


func _close(refresh: Array) -> void:
	_quietly(func() -> void:
		_e.data_inspector.setNode(null)
		set_panel_visible(false))
	refresh_if_showing(refresh)


## Points the Data Inspector at [param node] and runs the graph so it has data.
func _show(node: LoomNodeWidget, shown_before) -> void:
	_quietly(func() -> void:
		_e.data_inspector.setNode(null)	# rebind, so analyzing the same node again stays active
		_e.data_inspector.setNode(node)
		# Only this node must run again (now with inspect_enabled, so it keeps its
		# data for the panel); the run spreads that to what depends on it. Nodes
		# upstream keep their outputs, and nodes that never ran are still dirty.
		node.dirty = true
		node.refreshFromSettings()
		set_panel_visible(true)
		_e.current_analyzed_node = node)
	_e.evalGraph()
	_e.data_inspector.refresh()
	refresh_if_showing([shown_before, node])
	if _e.make_inspector_visible.is_valid():
		_e.make_inspector_visible.call()


## Runs [param change] with auto-regenerate off and drops any run it queued:
## binding the Data Inspector edits the node, and the caller runs (or not)
## synchronously itself.
func _quietly(change: Callable) -> void:
	var auto_regen := _e.auto_regen
	_e.auto_regen = false
	change.call()
	_e.auto_regen = auto_regen
	_e.regen_pending = false


# --- selection ------------------------------------------------------------------------

func on_element_selected(element: Node) -> void:
	_e.prepare_graph_for_interaction()
	_e.inspected_node = element
	if element != null:
		inspect_element(element)
	_e.update_status_bar()


## The graph's parameters (the Inputs button): the resource in the inspector,
## nothing selected on the canvas.
func show_graph_parameters() -> void:
	_e.ensureCurrentResource()
	_e.inspected_node = null
	_e._clear_graph_selection()
	if _e.current_resource:
		inspect(_e.current_resource)


## The dock's own settings (gear button) in the inspector.
func show_editor_settings() -> void:
	if _e.editor_settings_proxy == null:
		_e.editor_settings_proxy = LoomEditorSettingsProxy.new()
	_e.editor_settings_proxy.sync_from_editor(_e)
	_e.inspected_node = null
	inspect(_e.editor_settings_proxy)
