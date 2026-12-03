@tool
extends RefCounted
## The canvas context menus: "Promote To Parameter" over a parameter input,
## "Add / Remove Selected Nodes" over a comment frame, and otherwise the
## searchable add-node popup (also opened by Shift+A and by dropping a wire on
## empty canvas, in which case it lists only nodes with a matching port).

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


func open_at(at_position: Vector2) -> void:
	_e.local_drop_position = at_position
	var screen_position := _e.get_screen_position() + at_position
	var row = _e.popup_on_over_input
	if row != null and is_instance_valid(row):
		var promote := _transient_menu("InPopupMenu")
		promote.add_item(LoomI18n.t("Promote To Parameter"), LoomEditor.IDM_PROMOTE_TO_PARAMETER, KEY_NONE)
		promote.id_pressed.connect(_e._on_in_popup_menu_pressed.bind(row))
		_show_menu(promote, screen_position + Vector2(20, 20))
		return
	var frame := _frame_under(at_position)
	if frame != null:
		var frame_menu := _transient_menu("FramePopupMenu")
		frame_menu.add_item(LoomI18n.t("Add Selected Nodes"), LoomEditor.IDM_FRAME_ADD_SELECTED_NODES)
		frame_menu.add_item(LoomI18n.t("Remove Selected Nodes"), LoomEditor.IDM_FRAME_REMOVE_SELECTED_NODES)
		frame_menu.id_pressed.connect(_e._on_frame_context_menu_pressed.bind(frame))
		_show_menu(frame_menu, screen_position + Vector2(20, 20))
		return
	_open_add_node_popup(screen_position)


## A menu that frees itself once closed (each right click builds a new one).
func _transient_menu(menu_name: String) -> PopupMenu:
	var menu := PopupMenu.new()
	_e.add_child(menu)
	menu.name = menu_name
	menu.popup_hide.connect(menu.queue_free, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	return menu


static func _show_menu(menu: PopupMenu, screen_position: Vector2) -> void:
	menu.position = screen_position
	menu.popup()


## The selected frame when exactly one is selected, else the frame under the click.
func _frame_under(at_position: Vector2) -> GraphFrame:
	var selected := _e.getSelectedFrames()
	if selected.size() == 1:
		return selected[0]
	return _e.get_comment_frame_at_graph_position(_e.localToGraphCoords(at_position))


func _open_add_node_popup(screen_position: Vector2) -> void:
	ensure_add_node_popup()
	var graph := _e.current_resource
	var inputs: Array = graph.in_params if graph != null else []
	var outputs: Array = graph.out_params if graph != null and "out_params" in graph else []
	_e.search_popup_selection_committed = false
	_e.search_add_node_popup.setup(
		_e.node_types, inputs, outputs, not _e.getSelectedNodes().is_empty(),
		_type_wanted_by_drag_source(), _type_wanted_by_drag_target())
	_e.search_add_node_popup.position = screen_position
	_e.search_add_node_popup.popup()


## The data type the new node must accept: the type of the output a wire was
## dragged out of (Invalid when no wire is being dropped).
func _type_wanted_by_drag_source() -> int:
	if _e.auto_connect_from_node.is_empty():
		return LoomData.DataType.Invalid
	return _port_type(_e.auto_connect_from_node, "outs", _e.auto_connect_from_port)


## The data type the new node must produce, for a wire dragged out of an input.
func _type_wanted_by_drag_target() -> int:
	if _e.auto_connect_to_node.is_empty():
		return LoomData.DataType.Invalid
	return _port_type(_e.auto_connect_to_node, "ins", _e.auto_connect_to_port)


func _port_type(node_name: String, side: String, port: int) -> int:
	var node = _e.gedit_nodes_by_name.get(node_name)
	if node == null:
		return LoomData.DataType.Invalid
	var ports: Array = node.getMeta()[side]
	if port < 0 or port >= ports.size():
		return LoomData.DataType.Invalid
	return ports[port].get("data_type", LoomData.DataType.Invalid)


## The add-node popup is built once per dock and reused.
func ensure_add_node_popup() -> void:
	var popup := _e.search_add_node_popup
	if popup != null and is_instance_valid(popup):
		return
	popup = _e.get_node_or_null("LoomAddNodePopup") as LoomAddNodePopup
	_e.search_add_node_popup = popup
	if popup != null:
		return
	popup = LoomAddNodePopup.new()
	popup.name = "LoomAddNodePopup"
	_e.add_child(popup)
	_e.search_add_node_popup = popup
	popup.node_selected.connect(_on_node_picked)
	popup.action_selected.connect(_on_action_picked)
	popup.input_selected.connect(_on_input_picked)
	popup.output_selected.connect(_on_output_picked)
	popup.popup_hide.connect(_on_popup_closed)


func _on_node_picked(template_name: String) -> void:
	_e.search_popup_selection_committed = true
	_e.addNode(template_name)


func _on_action_picked(action_id: int) -> void:
	_e.search_popup_selection_committed = true
	if action_id == LoomEditor.IDM_COLLAPSE_TO_SUBGRAPH:
		_e.collapse_selected_to_subgraph()


func _on_input_picked(input_index: int) -> void:
	_e.search_popup_selection_committed = true
	_e._on_inputs_menu_id_pressed(input_index)


func _on_output_picked(output_index: int) -> void:
	_e.search_popup_selection_committed = true
	_e._on_outputs_menu_id_pressed(output_index)


## The popup hides before its selection signal arrives, so the pending wire drag
## is only dropped a frame later, when nothing was picked.
func _on_popup_closed() -> void:
	_forget_wire_drag_unless_picked.call_deferred()


func _forget_wire_drag_unless_picked() -> void:
	if not is_instance_valid(_e):
		return
	if _e.search_popup_selection_committed:
		_e.search_popup_selection_committed = false
		return
	_e.auto_connect_from_node = ""
	_e.auto_connect_to_node = ""
