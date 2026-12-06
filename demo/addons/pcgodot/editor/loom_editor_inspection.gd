@tool
extends RefCounted
## What the editor shows about the selection: which object the Details panel
## edits for a canvas element (a node's settings, the graph resource for the
## generic Input / Output nodes), reacting to edits made there, and the inline
## Data Inspector ("Analyze", A) with its panel.

const _Nodes := preload("res://addons/pcgodot/editor/loom_editor_nodes.gd")

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


# --- the Details panel -------------------------------------------------------------

## Godot's own inspector no longer shows what the graph editor edits, but a
## settings resource can still be opened in it (from a script, from the
## FileSystem dock): an edit made there is routed like one made in the panel.
func connect_inspector(attach: bool) -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector == null:
		return
	var handler := _e._on_native_inspector_property_edited
	if attach and not inspector.property_edited.is_connected(handler):
		inspector.property_edited.connect(handler)
	elif not attach and inspector.property_edited.is_connected(handler):
		inspector.property_edited.disconnect(handler)


## Shows [param target] in the Details panel beside the canvas (null: the
## "nothing selected" note). Showing what is already shown brings its rows up
## to date.
func inspect(target: Object) -> void:
	if target != null and not is_instance_valid(target):
		target = null
	_e.native_inspector_target = target
	# The panel is only driven inside the editor (headless dock tests have none).
	if not Engine.is_editor_hint() or _e.details_panel == null:
		return
	_e.details_panel.show_object(target, _describe(target))


## Header of the Details panel for [param target], and the canvas node its
## settings belong to (edits of a node's settings can be undone).
func _describe(target: Object) -> Dictionary:
	if target == null:
		return {}
	var graph := _e.current_resource
	if target == graph:
		var file := graph.resource_path.get_file() if graph != null else ""
		if file.is_empty() or file.contains("::"):
			# (saved inside a scene: no file of its own)
			return {"title": LoomI18n.t("Graph")}
		return {"title": file, "subtitle": LoomI18n.t("Graph")}
	if target == _e.editor_settings_proxy:
		return {"title": LoomI18n.t("Editor Settings")}
	if target is GraphFrame:
		return {"title": LoomI18n.t("Comment"), "color": LoomStyle.NEUTRAL_HEADER.lightened(0.2)}
	var widget := _widget_of(target)
	if widget != null:
		return {
			"title": widget.title,
			"subtitle": widget.node_template,
			"color": widget._pick_header_color(),
			"node_name": str(widget.name),
		}
	return {}


## The canvas node whose settings [param settings] are.
func _widget_of(settings: Object) -> LoomNodeWidget:
	var inspected := _e.inspected_node as LoomNodeWidget
	if inspected != null and inspected.settings == settings:
		return inspected
	for node in _e.getAllNodes():
		var widget := node as LoomNodeWidget
		if widget != null and widget.settings == settings:
			return widget
	return null


## A canvas element in the Details panel: a node shows its settings; the
## generic Input / Output nodes edit the graph's parameter lists instead.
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


## An edit made in Godot's inspector.
func on_property_edited(property: String) -> void:
	var inspector := EditorInterface.get_inspector()
	var edited: Object = inspector.get_edited_object() if inspector != null else _e.native_inspector_target
	on_target_property_edited(edited, property)


## Whether [param list] holds [param object]. (Array.has() on a typed array reports an error for an object of
## another class, and here the object is often a node's settings.)
static func _holds(list: Array, object: Object) -> bool:
	for element in list:
		if is_same(element, object):
			return true
	return false


## Routes an edit of [param edited] (made in the Details panel or in Godot's
## inspector) to whatever it affects.
func on_target_property_edited(edited: Object, property: String) -> void:
	if edited == null or edited == _e.editor_settings_proxy:
		return
	var graph := _e.current_resource
	if graph != null:
		if edited == graph:
			apply_parameter_edit(property)
			return
		if _holds(graph.in_params, edited):
			apply_parameter_edit("in_params")
			return
		if "out_params" in graph and _holds(graph.out_params, edited):
			apply_parameter_edit("out_params")
			return
	if edited is GraphFrame or edited is GraphNode:
		_e.queueSave()
		return
	var widget := _widget_of(edited)
	if widget != null:
		node_property_changed(widget, property)


## Sets one setting of the node named [param node_name] and follows it up: undo
## and redo of an edit made in the Details panel.
func apply_node_setting(node_name: String, property: String, value) -> void:
	var widget := _e.gedit.get_node_or_null(NodePath(node_name)) as LoomNodeWidget
	if widget == null or widget.settings == null:
		return
	widget.settings.set(property, value)
	node_property_changed(widget, property)


## The canvas was emptied (another graph, an undo step): what the panel showed
## of it is gone.
func on_canvas_cleared() -> void:
	var target := _e.native_inspector_target
	if target != null and target != _e.current_resource and target != _e.editor_settings_proxy:
		inspect(null)
	# (once the next graph is on the canvas, the panel shows that graph's inputs and outputs)
	on_selection_cleared.call_deferred()


## Nothing is selected on the canvas any more: the panel shows the graph itself
## (its inputs and outputs).
func on_selection_cleared() -> void:
	if not is_instance_valid(_e) or not _e.is_inside_tree():
		return
	if not _e._get_selected_graph_element_names().is_empty():
		return
	var target := _e.native_inspector_target
	if target == _e.editor_settings_proxy and target != null:
		return
	_e.inspected_node = null
	inspect(_e.current_resource)
	_e.update_status_bar()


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
	node_property_changed(_e.inspected_node, property)


## The same for any canvas element.
func node_property_changed(element: Node, property: String) -> void:
	if not (element is GraphNode):
		return
	element.onPropChanged(property)
	element.refreshFromSettings()
	var widget := element as LoomNodeWidget
	if widget != null:
		_follow_up(widget, property)
	_e.queueSave()
	_e.queueRegen()
	# the panel's header and rows follow (a new title, a value set by undo)
	if widget != null and widget.settings != null and _e.native_inspector_target == widget.settings:
		inspect(widget.settings)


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
		if property == "variable_name" or property == "node_color":
			_e.refreshVariableNodes()


## Re-shows the first of [param nodes] that the Details panel is showing, so its
## rows reflect a change made outside the panel.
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


## The graph's parameters (the Inputs button): the graph in the Details panel,
## nothing selected on the canvas.
func show_graph_parameters() -> void:
	_e.ensureCurrentResource()
	_e.inspected_node = null
	_e._clear_graph_selection()
	_e.set_details_panel_visible(true)
	if _e.current_resource:
		inspect(_e.current_resource)


## The editor's own settings (gear button) in the Details panel.
func show_editor_settings() -> void:
	if _e.editor_settings_proxy == null:
		_e.editor_settings_proxy = LoomEditorSettingsProxy.new()
	_e.editor_settings_proxy.sync_from_editor(_e)
	_e.inspected_node = null
	_e._clear_graph_selection()
	_e.set_details_panel_visible(true)
	inspect(_e.editor_settings_proxy)
