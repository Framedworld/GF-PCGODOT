# widget_rebuild_links_test.gd
# A widget rebuild (LoomNodeWidget.initFromScript) keeps every link into an input:
# all the links of an input with several sources follow it to its new slot (the
# old rebuild unplugged only every other source while walking the editor's list
# as it shrank, so the rest stayed on the old slot), and an input that keeps its
# slot keeps its sources in their order (the old rebuild re-plugged them and so
# reversed two sources on every rebuild).
class_name WidgetRebuildLinksTest extends GdUnitTestSuite

const EDITOR_SCENE := "res://addons/pcgodot/flow_editor.tscn"

var _editor : Control = null

func before_test() -> void:
	_editor = load(EDITOR_SCENE).instantiate()
	add_child(_editor)
	_editor.set_process(false)
	await get_tree().process_frame

func after_test() -> void:
	if is_instance_valid(_editor):
		_editor.clear_graph()
		remove_child(_editor)
		_editor.free()
	_editor = null
	await get_tree().process_frame

func _open_empty_graph() -> void:
	_editor.clear_graph()
	_editor.current_resource = LoomGraphResource.new()
	_editor.resource_owner = null
	_editor.scanAvailableNodesIfNeeded()

func _ports_into(node_name: StringName) -> Dictionary:
	# to_port -> sorted source names
	var out := {}
	for c in _editor.gedit.get_connection_list():
		if c.to_node == node_name:
			if not out.has(c.to_port):
				out[c.to_port] = []
			out[c.to_port].append(String(c.from_node))
	for port in out:
		out[port].sort()
	return out

func test_every_link_of_a_moving_input_follows_it() -> void:
	_open_empty_graph()
	for source in ["a", "b", "c"]:
		_editor.addNodeFromTemplate("grid", source)
	var w : LoomNodeWidget = _editor.addNodeFromTemplate("surface_sampler", "target")
	w.show_disconnected_inputs = true
	w.initFromScript()
	var param_name : String = w.getExposedParams()[0].name
	assert_int(w.args_ports_by_name[param_name].port).is_equal(1)
	for source in [&"a", &"b", &"c"]:
		_editor.connect_nodes(source, 0, &"target", 1)
	# A second flow input appears before the parameter.
	w.settings.use_bounding_shape = true
	w.settings.emit_changed()
	assert_int(w.args_ports_by_name[param_name].port).is_equal(2)
	assert_that(_ports_into(&"target")).is_equal({ 2: ["a", "b", "c"] })
	assert_int(_editor.get_connected_sources(&"target", 1).size()).is_equal(0)
	assert_int(_editor.get_connected_sources(&"target", 2).size()).is_equal(3)

func test_an_input_that_keeps_its_slot_keeps_its_sources_in_order() -> void:
	_open_empty_graph()
	_editor.addNodeFromTemplate("grid", "a")
	_editor.addNodeFromTemplate("grid", "b")
	var w : LoomNodeWidget = _editor.addNodeFromTemplate("surface_sampler", "target")
	_editor.connect_nodes(&"a", 0, &"target", 0)
	_editor.connect_nodes(&"b", 0, &"target", 0)
	var before : Array = _editor.get_connected_sources(&"target", 0).duplicate()
	assert_array(before).is_equal([[&"a", 0], [&"b", 0]])
	for i in 3:
		w.initFromScript()
		assert_array(_editor.get_connected_sources(&"target", 0)).is_equal(before)
	assert_that(_ports_into(&"target")).is_equal({ 0: ["a", "b"] })
