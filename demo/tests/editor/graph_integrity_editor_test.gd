# graph_integrity_editor_test.gd
# Graph integrity in the graph dock: node types resolved like the runtime,
# placeholders for nodes whose template is missing, settings this version does
# not know, graphs saved by a newer version, and undo steps for Paste and
# Duplicate.
class_name LoomGraphIntegrityEditorTest extends GdUnitTestSuite

const TestGraph = preload("res://tests/evaluator/support/test_graph.gd")
const EDITOR_SCENE := "res://addons/pcgodot/flow_editor.tscn"
const SHADOW_DIR := "res://tests/fixtures/shadow_nodes"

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
	LoomNodeRegistry.unregister_node_directory(SHADOW_DIR)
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


func _saved_entry(graph: LoomGraphResource, node_name: String) -> Dictionary:
	for entry in graph.data.nodes:
		if String(entry.name) == node_name:
			return entry
	return {}


func _without_position(entry: Dictionary) -> Dictionary:
	var copy := entry.duplicate(true)
	copy.erase("position")
	copy["name"] = String(copy.get("name", ""))
	return copy


func _wire_list() -> Array:
	var wires := []
	for c in _editor.gedit.connections:
		wires.append("%s:%d>%s:%d" % [c.from_node, c.from_port, c.to_node, c.to_port])
	wires.sort()
	return wires


# --- node types (findings 1 and 2) -------------------------------------------------

func test_scan_uses_the_runtime_resolution_and_rejects_reserved_names() -> void:
	LoomNodeRegistry.register_node_directory(SHADOW_DIR)
	_editor.scanAvailableNodes(true)
	var grid: Dictionary = _editor.node_types.get("grid", {})
	assert_str(grid.get("full_res_path", "")).is_equal(LoomNodeRegistry.get_node_script_path("grid"))
	assert_str(grid.get("full_res_path", "")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/grid.gd")
	assert_bool(_editor.node_types.has("input_custom")).is_false()
	assert_bool(_editor.node_types.has("shadow_scene_reader")).is_true()


# --- missing templates (finding 3) -------------------------------------------------

func _graph_with_missing_node() -> LoomGraphResource:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("gone", "zz_uninstalled_node", {"strength": 3.5, "names": ["a", "b"]}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "gone", 1) \
		.link("gone", 2, "out", 0) \
		.build()
	graph.data.nodes[1]["args_port"] = {"strength": {"port": 1, "connected": true}}
	graph.data.nodes[1]["position"] = Vector2(40, 0)
	return graph


func test_missing_template_becomes_a_placeholder_that_keeps_its_wires() -> void:
	var graph := _graph_with_missing_node()
	var original: Dictionary = _graph_with_missing_node().data.nodes[1].duplicate(true)
	_open(graph)
	var node: LoomNodeWidget = _editor.gedit_nodes_by_name.get(&"gone")
	assert_object(node).is_not_null()
	assert_str(node.title).is_equal("Missing: zz_uninstalled_node")
	assert_str(node.err).contains("zz_uninstalled_node")
	assert_str(node.node_template).is_equal("zz_uninstalled_node")
	assert_array(_wire_list()).is_equal(["gone:2>out:0", "grid:0>gone:1"])
	# Saving writes the node back exactly as it was loaded, wires included.
	LoomNodeIO.saveToResource(_editor)
	assert_dict(_without_position(_saved_entry(graph, "gone"))).is_equal(_without_position(original))
	assert_int(graph.data.links.size()).is_equal(2)
	# Reloading the saved graph gives the same placeholder.
	_open(graph)
	assert_array(_wire_list()).is_equal(["gone:2>out:0", "grid:0>gone:1"])


func test_placeholder_reports_an_error_when_evaluated() -> void:
	_open(_graph_with_missing_node())
	_editor.evalGraph()
	var node: LoomNodeWidget = _editor.gedit_nodes_by_name.get(&"gone")
	assert_str(node.err).contains("was not found")


func test_placeholder_survives_undo_snapshots() -> void:
	var graph := _graph_with_missing_node()
	_open(graph)
	var state := _editor.get_graph_snapshot()
	_editor.load_graph_state(state)
	var node: LoomNodeWidget = _editor.gedit_nodes_by_name.get(&"gone")
	assert_object(node).is_not_null()
	assert_str(node.title).is_equal("Missing: zz_uninstalled_node")
	LoomNodeIO.saveToResource(_editor)
	assert_float(float(_saved_entry(graph, "gone").settings.strength)).is_equal(3.5)


# --- unknown settings and newer graphs (finding 4) ---------------------------------

func test_unknown_settings_keys_survive_load_and_save() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 3, "y": 1, "z": 1, "zz_future_key": 7, "zz_future_list": [1, 2]}) \
		.build()
	_open(graph)
	LoomNodeIO.saveToResource(_editor)
	var settings: Dictionary = _saved_entry(graph, "grid").settings
	assert_int(int(settings.x)).is_equal(3)
	assert_int(int(settings.zz_future_key)).is_equal(7)
	assert_array(settings.zz_future_list).is_equal([1, 2])
	# Edited known settings are saved; the unknown ones stay.
	_editor.gedit_nodes_by_name[&"grid"].settings.x = 5
	LoomNodeIO.saveToResource(_editor)
	settings = _saved_entry(graph, "grid").settings
	assert_int(int(settings.x)).is_equal(5)
	assert_int(int(settings.zz_future_key)).is_equal(7)


func test_saving_a_newer_graph_keeps_its_version() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("future", "zz_future_node", {"knob": 1}) \
		.build()
	var newer := LoomGraphMigrations.CURRENT_VERSION + 3
	graph.data["version"] = newer
	_open(graph)
	LoomNodeIO.saveToResource(_editor)
	assert_int(int(graph.data.version)).is_equal(newer)
	assert_int(int(_saved_entry(graph, "future").settings.knob)).is_equal(1)
	# Undo snapshots keep it too.
	_editor.load_graph_state(_editor.get_graph_snapshot())
	LoomNodeIO.saveToResource(_editor)
	assert_int(int(graph.data.version)).is_equal(newer)


func test_saving_a_current_graph_stamps_the_current_version() -> void:
	var graph: LoomGraphResource = TestGraph.new().node("grid", "grid", {}).build()
	_open(graph)
	LoomNodeIO.saveToResource(_editor)
	assert_int(int(graph.data.version)).is_equal(LoomGraphMigrations.CURRENT_VERSION)


# --- loader hardening (finding 5) --------------------------------------------------

func test_loader_skips_malformed_entries_without_script_errors() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "out", 0) \
		.build()
	graph.data.nodes.append(42)
	graph.data.nodes.append({"name": 7, "template": "grid"})
	graph.data.links.append("not a link")
	graph.data.links.append({"from_node": &"grid", "from_port": "zero", "to_node": &"out", "to_port": 0})
	graph.data.links.append({"from_node": &"nobody", "from_port": 0, "to_node": &"out", "to_port": 0})
	_open(graph)
	assert_int(_editor.getAllNodes().size()).is_equal(2)
	assert_array(_wire_list()).is_equal(["grid:0>out:0"])


# --- undo for Paste and Duplicate (finding 8) --------------------------------------

func test_duplicate_is_one_undo_step() -> void:
	_open(TestGraph.new().node("grid", "grid", {"x": 2, "y": 1, "z": 1}).build())
	_editor.gedit_nodes_by_name[&"grid"].selected = true
	_editor.last_recorded_undo_action = {}
	_editor._on_graph_edit_duplicate_nodes_request()
	assert_int(_editor.getAllNodes().size()).is_equal(2)
	var action: Dictionary = _editor.last_recorded_undo_action
	assert_str(action.get("name", "")).is_equal("Duplicate Nodes")
	_editor.load_graph_state(action.before)
	assert_int(_editor.getAllNodes().size()).is_equal(1)
	_editor.load_graph_state(action.after)
	assert_int(_editor.getAllNodes().size()).is_equal(2)


func test_duplicate_without_selection_records_nothing() -> void:
	_open(TestGraph.new().node("grid", "grid", {}).build())
	_editor.last_recorded_undo_action = {}
	_editor._on_graph_edit_duplicate_nodes_request()
	assert_dict(_editor.last_recorded_undo_action).is_empty()


func test_paste_is_one_undo_step() -> void:
	_open(TestGraph.new().node("grid", "grid", {"x": 2, "y": 1, "z": 1}).build())
	_editor.gedit_nodes_by_name[&"grid"].selected = true
	# The payload Copy puts on the clipboard (the headless display server keeps
	# no clipboard, so it is handed over directly).
	var payload := JSON.stringify(LoomNodeIO.nodes_as_dict(_editor.getSelectedNodes(), [], _editor))
	_editor.last_recorded_undo_action = {}
	_editor.pasteNodesWithUndo("not a graph")
	assert_dict(_editor.last_recorded_undo_action).is_empty()
	_editor.pasteNodesWithUndo(payload)
	assert_int(_editor.getAllNodes().size()).is_equal(2)
	var action: Dictionary = _editor.last_recorded_undo_action
	assert_str(action.get("name", "")).is_equal("Paste Nodes")
	_editor.load_graph_state(action.before)
	assert_int(_editor.getAllNodes().size()).is_equal(1)
	_editor.load_graph_state(action.after)
	assert_int(_editor.getAllNodes().size()).is_equal(2)
