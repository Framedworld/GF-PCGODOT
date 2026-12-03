# editor_dock_fixes_test.gd
# Behaviour fixes made while reimplementing the graph dock (flow_editor.gd and
# addons/pcgodot/editor/). Each test failed on the dock before its fix.
class_name EditorDockFixesTest extends GdUnitTestSuite

const TestGraph = preload("res://tests/evaluator/support/test_graph.gd")
const EDITOR_SCENE := "res://addons/pcgodot/flow_editor.tscn"

var _editor : LoomEditor = null


func before() -> void:
	_editor = load(EDITOR_SCENE).instantiate()
	add_child(_editor)
	_editor.set_process(false)
	await get_tree().process_frame


func after() -> void:
	if is_instance_valid(_editor):
		_editor.clear_graph()
		remove_child(_editor)
		_editor.free()
	_editor = null
	await get_tree().process_frame


func after_test() -> void:
	if is_instance_valid(_editor):
		_editor.clear_graph()
		_editor.current_resource = null
		_editor.resource_owner = null
		_editor.auto_regen = true
	await get_tree().process_frame


func _open(graph: LoomGraphResource) -> void:
	_editor.clear_graph()
	_editor.current_resource = graph
	_editor.scanAvailableNodesIfNeeded()
	LoomNodeIO.loadFromResource(_editor)
	_editor.ctx.graph = graph


func _wires_into(node_name: String, port: int) -> Array:
	var sources := []
	for c in _editor.gedit.connections:
		if String(c.to_node) == node_name and c.to_port == port:
			sources.append("%s:%d" % [c.from_node, c.from_port])
	sources.sort()
	return sources


func _key(code: Key, shift := false, ctrl := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	return ev


## A port that takes one wire drops its current wire when another is drawn,
## also when that wire was drawn after the last evaluation (the replaced wire
## used to come from the per-run deps cache, which did not know it yet).
func test_single_wire_port_replaces_a_wire_drawn_since_the_last_run() -> void:
	_open(TestGraph.new() \
		.node("a", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("b", "grid", {"x": 3, "y": 1, "z": 1}) \
		.node("m", "math_op", {}) \
		.build())
	_editor.connect_nodes(&"a", 0, &"m", 0)
	assert_array(_wires_into("m", 0)).is_equal(["a:0"])
	_editor._on_graph_edit_connection_request(&"b", 0, &"m", 0)
	assert_array(_wires_into("m", 0)).is_equal(["b:0"])
	assert_array(_editor.get_connected_sources(&"m", 0)).is_equal([[&"b", 0]])


## Shift+A is the documented add-node shortcut. The dock-wide hotkey handler
## took every A press (Shift+A included) for "inspect", so it never opened.
func test_shift_a_hotkey_opens_the_add_node_popup() -> void:
	_open(TestGraph.new().node("a", "grid", {}).build())
	_editor._input(_key(KEY_A, true))
	var popup: LoomAddNodePopup = _editor.search_add_node_popup
	assert_object(popup).is_not_null()
	assert_bool(popup.visible).is_true()
	assert_int(popup.item_count).is_greater(0)
	popup.hide()


## Undo of "Add Node" restores the selection from before the add. Selecting a
## node runs the click-time repair, which rebuilds nodes the resource lists and
## the canvas lacks; the resource still held the added node (the debounced save
## had run), so the undo brought it straight back. The undo now queues its
## save before restoring the selection.
func test_undo_add_node_with_a_selected_node_stays_undone() -> void:
	_open(TestGraph.new().node("a", "grid", {}).build())
	var a: LoomNodeWidget = _editor.gedit_nodes_by_name[&"a"]
	a.selected = true
	var counter_before: int = _editor.new_name_counter
	var added: LoomNodeWidget = _editor.addNode("grid")
	var added_name := added.name
	_editor.saveResource()	# the debounce elapsed: the resource lists the new node
	_editor._remove_added_node(added_name, [&"a"], counter_before, false)
	await get_tree().process_frame
	assert_bool(_editor.gedit_nodes_by_name.has(added_name)).is_false()
	_editor.prepare_graph_for_interaction()	# the next click
	assert_bool(_editor.gedit_nodes_by_name.has(added_name)).is_false()
	assert_bool(a.selected).is_true()


## Adding a comment frame (C) is one undo step and is saved like other edits;
## it used to record nothing, so Ctrl+Z undid the action before it, and the
## frame reached the resource only with the next unrelated save.
func test_add_comment_is_an_undo_step() -> void:
	_open(TestGraph.new().node("a", "grid", {}).node("b", "grid", {}).build())
	_editor.save_pending = false
	_editor.last_recorded_undo_action = {}
	for node in _editor.getAllNodes():
		node.selected = true
	_editor.addComment()
	assert_bool(_editor.save_pending).is_true()
	var action: Dictionary = _editor.last_recorded_undo_action
	assert_str(action.get("name", "")).is_equal("Add Comment")
	assert_int(action.before.frames.size()).is_equal(0)
	assert_int(action.after.frames.size()).is_equal(1)
	_editor.load_graph_state(action.before)
	assert_int(_editor.getSelectedFrames().size() + _editor._frames.live_frames().size()).is_equal(0)
	_editor.load_graph_state(action.after)
	var frame: GraphFrame = _editor._frames.live_frames()[0]
	assert_int(_editor.gedit.get_attached_nodes_of_frame(frame.name).size()).is_equal(2)
	# The frame menu's Remove Selected Nodes is an undo step as well.
	for node in _editor.getAllNodes():
		node.selected = node.name == &"a"
	_editor._on_frame_context_menu_pressed(LoomEditor.IDM_FRAME_REMOVE_SELECTED_NODES, frame)
	assert_str(_editor.last_recorded_undo_action.get("name", "")).is_equal("Remove Nodes from Comment")
	assert_int(_editor.gedit.get_attached_nodes_of_frame(frame.name).size()).is_equal(1)
	_editor.load_graph_state(_editor.last_recorded_undo_action.before)
	frame = _editor._frames.live_frames()[0]
	assert_int(_editor.gedit.get_attached_nodes_of_frame(frame.name).size()).is_equal(2)


## Ctrl+D is GraphEdit's duplicate shortcut; the hotkey handler used to take
## it for "toggle debug draw" and mark it handled, so duplicating never ran.
func test_ctrl_d_is_left_to_duplicate() -> void:
	_open(TestGraph.new().node("a", "grid", {}).build())
	var node: LoomNodeWidget = _editor.gedit_nodes_by_name[&"a"]
	_editor.gedit.set_selected(node)
	var before: bool = node.settings.debug_enabled
	_editor._input(_key(KEY_D, false, true))
	assert_bool(node.settings.debug_enabled).is_equal(before)
	_editor._input(_key(KEY_D))
	assert_bool(node.settings.debug_enabled).is_equal(not before)
