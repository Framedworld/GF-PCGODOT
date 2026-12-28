# validate_action_test.gd
# The dock's Validate button: the list under the canvas, jumping to a node,
# and when the list goes away.
class_name LoomValidateActionTest extends GdUnitTestSuite

const TestGraph = preload("res://tests/evaluator/support/test_graph.gd")
const EDITOR_SCENE := "res://addons/pcgodot/flow_editor.tscn"

var _editor: LoomEditor = null


func before_test() -> void:
	_editor = load(EDITOR_SCENE).instantiate()
	add_child(_editor)
	_editor.set_process(false)
	_editor.size = Vector2(800, 600)
	await get_tree().process_frame


func after_test() -> void:
	_editor.clear_graph()
	remove_child(_editor)
	_editor.free()
	_editor = null
	await get_tree().process_frame


func _open(graph: LoomGraphResource) -> void:
	_editor.clear_graph()
	_editor.current_resource = graph
	_editor.scanAvailableNodesIfNeeded()
	LoomNodeIO.loadFromResource(_editor)
	_editor.ctx.graph = graph
	_editor.save_pending = false


func _broken() -> LoomGraphResource:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid") \
		.node("move", "transform_points") \
		.node("out", "output", {"name": "result"}) \
		.link("move", 0, "out", 0) \
		.build()
	graph.data.nodes[1]["position"] = Vector2(3000, 2000)
	return graph


func _list() -> ItemList:
	return _editor._validation._list


func _press_validate() -> void:
	_editor.toolbar_hbox.get_node("ButtonValidate").pressed.emit()


func test_toolbar_button_lists_the_problems() -> void:
	_open(_broken())
	var refs := LoomEditorChrome.Refs.new()
	refs.host = _editor
	refs.tab_bar = _editor.tab_bar
	refs.toolbar_hbox = _editor.toolbar_hbox
	LoomEditorChrome.connect_signals(refs)
	_press_validate()
	assert_bool(_editor._validation.is_open()).is_true()
	assert_int(_list().item_count).is_equal(2)
	assert_str(_list().get_item_text(0)).contains(_editor.gedit_nodes_by_name[&"grid"].title)
	assert_str(_editor.info.text).contains("2 problems")


func test_clicking_a_problem_selects_its_node_and_scrolls_to_it() -> void:
	_open(_broken())
	_editor.gedit_nodes_by_name[&"grid"].selected = true
	_editor.validateGraph()
	assert_str(_list().get_item_metadata(1)).is_equal("move")
	_list().item_selected.emit(1)
	var node: LoomNodeWidget = _editor.gedit_nodes_by_name[&"move"]
	assert_array(_editor.getSelectedNodes()).is_equal([node])
	var center := (node.position_offset + node.size * 0.5) * _editor.gedit.zoom - _editor.gedit.scroll_offset
	assert_vector(center).is_equal_approx(_editor.gedit.size * 0.5, Vector2(2, 2))


func test_edits_not_saved_yet_are_checked() -> void:
	_open(_broken())
	assert_int(_editor.validateGraph().size()).is_equal(2)
	_editor.apply_connections_change([], [{"from_node": &"grid", "from_port": 0, "to_node": &"move", "to_port": 0}])
	assert_array(_editor.validateGraph()).is_empty()
	assert_bool(_editor._validation.is_open()).is_true()
	assert_bool(_list().visible).is_false()


func test_jump_to_a_deleted_node_does_nothing() -> void:
	_open(_broken())
	_editor.validateGraph()
	_editor.deleteNodes([_editor.gedit_nodes_by_name[&"move"]] as Array[GraphNode])
	assert_bool(_editor._validation.jump_to("move")).is_false()
	assert_str(_editor.info.text).contains("no longer")


func test_the_list_closes_when_another_graph_opens() -> void:
	var graph := _broken()
	_open(graph)
	_editor.validateGraph()
	_open(graph)
	await get_tree().process_frame
	assert_bool(_editor._validation.is_open()).is_true()
	_open(_broken())
	await get_tree().process_frame
	assert_bool(_editor._validation.is_open()).is_false()


func test_validate_without_a_graph() -> void:
	_editor.current_resource = null
	assert_array(_editor.validateGraph()).is_empty()
	assert_bool(_editor._validation.is_open()).is_false()
