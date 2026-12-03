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
