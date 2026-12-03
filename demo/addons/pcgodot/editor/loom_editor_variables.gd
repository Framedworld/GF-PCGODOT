@tool
extends RefCounted
## Set Variable / Get Variable nodes on the canvas: finding them by variable
## name, keeping Set Variable names unique, the variable list and colours the
## Get Variable node offers, refreshing them after a change, and the jump /
## flash that links a Get Variable to its Set Variable.

var _variable_link_flash_tweens: Dictionary = {}
var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


func getSetVariableNodes(variable_name: String = "", exclude_node: LoomNodeWidget = null) -> Array[LoomNodeWidget]:
	var nodes : Array[LoomNodeWidget] = []
	var requested_name := variable_name.strip_edges()
	for node in _e.getAllNodes():
		if node == exclude_node:
			continue
		if node.node_template != "set_variable" or not node.settings or not ("variable_name" in node.settings):
			continue
		var set_name := String(node.settings.variable_name).strip_edges()
		if set_name.is_empty():
			continue
		if not requested_name.is_empty() and set_name != requested_name:
			continue
		nodes.append(node)
	return nodes


func getGetVariableNodes(variable_name: String = "") -> Array[LoomNodeWidget]:
	var nodes : Array[LoomNodeWidget] = []
	var requested_name := variable_name.strip_edges()
	if requested_name.is_empty():
		return nodes
	for node in _e.getAllNodes():
		if node.node_template != "get_variable" or not node.settings or not ("variable_name" in node.settings):
			continue
		var get_name := String(node.settings.variable_name).strip_edges()
		if get_name == requested_name:
			nodes.append(node)
	nodes.sort_custom(func(a: LoomNodeWidget, b: LoomNodeWidget) -> bool:
		return String(a.name) < String(b.name)
	)
	return nodes


func flash_linked_get_variable_nodes(set_node: LoomNodeWidget) -> void:
	if set_node == null or not is_instance_valid(set_node):
		return
	if set_node.node_template != "set_variable":
		return
	var variable_name := LoomVariableEval.variable_name_from_node(set_node)
	if variable_name.is_empty():
		return
	for get_node in getGetVariableNodes(variable_name):
		_flash_graph_node_white_twice(get_node)


func flash_linked_set_variable_nodes(get_node: LoomNodeWidget) -> void:
	if get_node == null or not is_instance_valid(get_node):
		return
	if get_node.node_template != "get_variable":
		return
	var variable_name := LoomVariableEval.variable_name_from_node(get_node)
	if variable_name.is_empty():
		return
	for set_node in getSetVariableNodes(variable_name):
		_flash_graph_node_white_twice(set_node)


func _flash_graph_node_white_twice(node: CanvasItem) -> void:
	if node == null or not is_instance_valid(node):
		return
	if _variable_link_flash_tweens.has(node):
		var old_tween: Tween = _variable_link_flash_tweens[node]
		if old_tween and old_tween.is_valid():
			old_tween.kill()
		_variable_link_flash_tweens.erase(node)
	var base_modulate := node.modulate
	var flash_modulate := Color(
		minf(base_modulate.r + 0.55, 2.0),
		minf(base_modulate.g + 0.55, 2.0),
		minf(base_modulate.b + 0.55, 2.0),
		base_modulate.a,
	)
	var tween := _e.create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	_variable_link_flash_tweens[node] = tween
	for _i in _e.VARIABLE_LINK_FLASH_COUNT:
		tween.tween_property(node, "modulate", flash_modulate, _e.VARIABLE_LINK_FLASH_UP_SEC)
		tween.tween_property(node, "modulate", base_modulate, _e.VARIABLE_LINK_FLASH_DOWN_SEC)
	tween.finished.connect(func() -> void:
		if is_instance_valid(node):
			node.modulate = base_modulate
		_variable_link_flash_tweens.erase(node)
	, CONNECT_ONE_SHOT)


func _set_variable_name_exists(variable_name: String, exclude_node: LoomNodeWidget = null) -> bool:
	return not getSetVariableNodes(variable_name, exclude_node).is_empty()


func getUniqueSetVariableName(base_name: String, exclude_node: LoomNodeWidget = null) -> String:
	var root_name := base_name.strip_edges()
	if root_name.is_empty():
		root_name = "variable"
	if not _set_variable_name_exists(root_name, exclude_node):
		return root_name

	var index := 2
	while true:
		var candidate := "%s_%d" % [root_name, index]
		if not _set_variable_name_exists(candidate, exclude_node):
			return candidate
		index += 1
	return root_name


func ensureSetVariableNameUnique(node: LoomNodeWidget, refresh_node := true) -> String:
	if node == null or node.node_template != "set_variable" or not node.settings or not ("variable_name" in node.settings):
		return ""
	var variable_name := String(node.settings.variable_name).strip_edges()
	var unique_variable_name := getUniqueSetVariableName(variable_name, node)
	if unique_variable_name == variable_name:
		return unique_variable_name
	node.settings.variable_name = unique_variable_name
	if refresh_node:
		if node.settings is Resource:
			node.settings.emit_changed()
		elif node.is_inside_tree():
			node.refreshFromSettings()
	return unique_variable_name


func findSetVariableNode(variable_name: String) -> LoomNodeWidget:
	for node in getSetVariableNodes(variable_name):
		return node
	return null


func panToGraphNode(node: GraphNode, select_node: bool = false) -> bool:
	if node == null or not is_instance_valid(node) or _e.gedit == null:
		return false
	if select_node:
		for selected_node in _e.getSelectedNodes():
			selected_node.selected = false
		for selected_frame in _e.getSelectedFrames():
			selected_frame.selected = false
		node.selected = true
		_e._inspect_graph_element(node)
	node.visible = true
	var target_center := node.position_offset + node.size * 0.5
	_e.gedit.scroll_offset = target_center * _e.gedit.zoom - _e.gedit.size * 0.5
	return true


func focusSetVariableNode(variable_name: String) -> bool:
	var node := findSetVariableNode(variable_name)
	if node == null:
		_e.update_status_bar("Set variable not found: %s" % variable_name)
		return false
	panToGraphNode(node, true)
	_e.update_status_bar("Located set variable: %s" % variable_name)
	return true


func focusGetVariableNode(get_node: GraphNode) -> bool:
	if get_node == null or not is_instance_valid(get_node):
		return false
	panToGraphNode(get_node, false)
	var label := get_node.name
	if get_node is LoomNodeWidget and get_node.has_method("getTitle"):
		label = String(get_node.call("getTitle"))
	_e.update_status_bar(LoomI18n.t("Located get: %s") % label)
	return true


func getSetVariableDefinitions() -> Array[Dictionary]:
	var definitions_by_name := {}
	for node in getSetVariableNodes():
		var variable_name := String(node.settings.variable_name).strip_edges()
		definitions_by_name[variable_name] = node.settings.node_color
	var names = definitions_by_name.keys()
	names.sort()
	var definitions : Array[Dictionary] = []
	for variable_name in names:
		definitions.append({
			"name": variable_name,
			"color": definitions_by_name[variable_name],
		})
	return definitions


func getSetVariableColor(variable_name: String) -> Color:
	var requested_name := variable_name.strip_edges()
	for node in getSetVariableNodes(requested_name):
		return node.settings.node_color
	return Color("22d3ee")


func refreshVariableNodes() -> void:
	for node in _e.getAllNodes():
		if node.node_template != "set_variable" and node.node_template != "get_variable":
			continue
		if node.element.has_method("refreshVariableChoices"):
			node.element.refreshVariableChoices()
		node.dirty = true
		node.refreshFromSettings()
