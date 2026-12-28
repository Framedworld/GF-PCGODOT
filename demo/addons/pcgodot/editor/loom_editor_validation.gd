@tool
extends RefCounted
## The Validate button: runs [LoomGraphValidator] on the open graph and lists
## what it found in a panel under the canvas. Clicking a problem selects its
## node and scrolls to it.

const PANEL_NAME := &"ValidationPanel"

var _e: LoomEditor
var _panel: PanelContainer
var _summary: Label
var _list: ItemList
# The graph the list is about.
var _validated: LoomGraphResource = null


func _init(editor: LoomEditor) -> void:
	_e = editor


## Checks the graph as it is on the canvas and shows the result. Returns the problems.
func run() -> Array[Dictionary]:
	if _e.current_resource == null or _e.graph_reload_in_progress:
		return []
	# The checks read the resource: write edits still waiting for the debounced save.
	if _e.save_pending:
		_e.saveResource()
	_validated = _e.current_resource
	var problems := LoomGraphValidator.validate(_validated)
	_show(problems)
	_e.update_status_bar(_summary.text)
	return problems


func is_open() -> bool:
	return is_instance_valid(_panel) and _panel.visible


func close() -> void:
	if is_instance_valid(_panel):
		_panel.visible = false
	_validated = null


## The canvas was emptied: the list goes unless the same graph comes back (undo).
func on_canvas_cleared() -> void:
	_close_if_other_graph.call_deferred()


func _close_if_other_graph() -> void:
	if is_instance_valid(_e) and is_open() and _e.current_resource != _validated:
		close()


## Selects the node called [param node_name] and scrolls to it. False when it
## is not on the canvas (any more).
func jump_to(node_name: String) -> bool:
	if node_name.is_empty():
		return false
	if not _e._has_graph_node(StringName(node_name)):
		_e.update_status_bar(LoomI18n.t("The node is no longer in the graph; validate again"))
		return false
	return _e._variables.panToGraphNode(_e.gedit_nodes_by_name.get(StringName(node_name)), true)


func _show(problems: Array[Dictionary]) -> void:
	_ensure_panel()
	_list.clear()
	for problem in problems:
		var node_name: String = problem.node
		var text: String = problem.message
		if not node_name.is_empty():
			text = "%s: %s" % [_node_label(node_name), text]
		var row := _list.add_item(text)
		_list.set_item_metadata(row, node_name)
		_list.set_item_tooltip(row, "%s\n%s" % [node_name, problem.message] if not node_name.is_empty() else text)
	_list.visible = not problems.is_empty()
	match problems.size():
		0:
			_summary.text = LoomI18n.t("No problems found")
		1:
			_summary.text = LoomI18n.t("1 problem found")
		_:
			_summary.text = LoomI18n.trf("%d problems found", [problems.size()])
	_summary.add_theme_color_override("font_color", LoomStyle.ACCENT if problems.is_empty() else LoomStyle.TEXT)
	_panel.visible = true


# The title on the node, with its name when several nodes share that title.
func _node_label(node_name: String) -> String:
	var widget := _e.gedit_nodes_by_name.get(StringName(node_name)) as LoomNodeWidget
	if widget == null or widget.title.strip_edges().is_empty():
		return node_name
	for other in _e.getAllNodes():
		if other != widget and other.title == widget.title:
			return "%s (%s)" % [widget.title, node_name]
	return widget.title


func _ensure_panel() -> void:
	if is_instance_valid(_panel):
		return
	_panel = PanelContainer.new()
	_panel.name = PANEL_NAME
	_panel.add_theme_stylebox_override("panel", LoomStyle.strip(8, 4, false))
	var column := VBoxContainer.new()
	_panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_summary = Label.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.add_theme_font_size_override("font_size", LoomStyle.px(13))
	header.add_child(_summary)
	var close_button := Button.new()
	close_button.icon = LoomIcons.get_icon("Remove")
	close_button.tooltip_text = LoomI18n.t("Close")
	LoomStyle.style_tool(close_button)
	close_button.pressed.connect(close)
	header.add_child(close_button)
	_list = ItemList.new()
	_list.custom_minimum_size.y = LoomStyle.px(110)
	# The keyboard stays with the canvas and its hotkeys.
	_list.focus_mode = Control.FOCUS_NONE
	# Clicking the same problem again jumps again.
	_list.allow_reselect = true
	_list.add_theme_font_size_override("font_size", LoomStyle.px(13))
	_list.item_selected.connect(func(row: int) -> void: jump_to(_list.get_item_metadata(row)))
	column.add_child(_list)
	# Between the canvas and the status line.
	var status := _e.info.get_parent()
	status.add_sibling(_panel)
	status.get_parent().move_child(_panel, status.get_index())
