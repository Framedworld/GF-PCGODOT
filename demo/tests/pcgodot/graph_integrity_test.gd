# graph_integrity_test.gd
# Graph integrity at runtime: one template resolution for editor and games
# (shadowed and reserved node scripts), compile errors in the error log,
# malformed graph data, recursive graphs, graphs saved by a newer version and
# scene-reading third-party nodes inside nested graphs.
class_name LoomGraphIntegrityTest extends GdUnitTestSuite

const TestGraph = preload("res://tests/evaluator/support/test_graph.gd")

const SHADOW_DIR := "res://tests/fixtures/shadow_nodes"
const SETTING := LoomNodeRegistry.SETTING_NODE_DIRECTORIES

var _had_setting := false
var _saved_setting = null


func before_test() -> void:
	_had_setting = ProjectSettings.has_setting(SETTING)
	_saved_setting = ProjectSettings.get_setting(SETTING) if _had_setting else null
	LoomNodeRegistry.reset_conflict_reports()


func after_test() -> void:
	ProjectSettings.set_setting(SETTING, _saved_setting if _had_setting else null)
	LoomNodeRegistry.unregister_node_directory(SHADOW_DIR)


func _messages() -> String:
	var lines := PackedStringArray()
	for entry in LoomNodeIO.last_errors:
		lines.append("%s|%s|%s" % [entry.get("node", ""), entry.get("template", ""), entry.get("message", "")])
	return "\n".join(lines)


func _raw_graph(data: Dictionary) -> LoomGraphResource:
	var graph := LoomGraphResource.new()
	graph.data = data
	return graph


# --- one template resolution (findings 1 and 2) ------------------------------------

func test_list_templates_keeps_the_first_directory_and_rejects_reserved_names() -> void:
	LoomNodeRegistry.register_node_directory(SHADOW_DIR)
	var templates := LoomNodeRegistry.list_templates(true)
	# The stock grid wins, exactly as get_node_script_path resolves it at runtime.
	assert_str(templates.get("grid", "")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/grid.gd")
	assert_str(LoomNodeRegistry.get_node_script_path("grid")).is_equal(templates["grid"])
	# input_* is reserved for graph parameter nodes.
	assert_bool(templates.has("input_custom")).is_false()
	assert_str(templates.get("shadow_scene_reader", "")).is_equal(SHADOW_DIR + "/shadow_scene_reader.gd")
	# Settings scripts are not templates; the stock parameter nodes still are.
	assert_bool(templates.has("grid_settings")).is_false()
	assert_bool(templates.has("input")).is_true()
	assert_bool(templates.has("output")).is_true()


func test_every_stock_template_resolves_to_the_listed_script() -> void:
	LoomNodeRegistry.register_node_directory(SHADOW_DIR)
	var templates := LoomNodeRegistry.list_templates()
	for template in templates:
		if LoomNodeRegistry.is_reserved_template_name(template):
			continue
		assert_str(LoomNodeRegistry.get_node_script_path(template)).is_equal(templates[template])


func test_reserved_template_names() -> void:
	assert_bool(LoomNodeRegistry.is_reserved_template_name("input_points")).is_true()
	assert_bool(LoomNodeRegistry.is_reserved_template_name("output_x")).is_true()
	assert_bool(LoomNodeRegistry.is_reserved_template_name("input")).is_false()
	assert_bool(LoomNodeRegistry.is_reserved_template_name("grid")).is_false()


# --- compile errors reach the error log (finding 3) --------------------------------

func test_missing_template_is_in_last_errors() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("spawn", "zz_not_installed_spawner", {}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "spawn", 0) \
		.link("grid", 0, "out", 0) \
		.build()
	var outputs := LoomNodeIO.evaluate(graph)
	# The rest of the graph still runs.
	assert_bool(outputs.has("result")).is_true()
	assert_int(LoomNodeIO.last_errors.size()).is_equal(1)
	var entry: Dictionary = LoomNodeIO.last_errors[0]
	assert_str(entry.node).is_equal("spawn")
	assert_str(entry.template).is_equal("zz_not_installed_spawner")
	assert_str(entry.message).contains("zz_not_installed_spawner")
	# Every evaluation reports it again (last_errors is per run).
	LoomNodeIO.evaluate(graph)
	assert_int(LoomNodeIO.last_errors.size()).is_equal(1)


func test_missing_template_inside_a_loop_body_is_logged_once_per_run() -> void:
	var body: LoomGraphResource = TestGraph.new() \
		.in_param("item", LoomData.DataType.Vector) \
		.node("in_item", "input_item", {"name": "item", "data_type": LoomData.DataType.Vector}) \
		.node("gone", "zz_not_installed_node", {}) \
		.node("out", "output", {"name": "result"}) \
		.link("in_item", 0, "out", 0) \
		.build()
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 4, "y": 1, "z": 1}) \
		.node("loop", "loop", {"graph": body, "item_input_name": "item", "output_attribute_name": "result"}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "loop", 0) \
		.link("loop", 0, "out", 0) \
		.build()
	LoomNodeIO.evaluate(graph)
	var hits := LoomNodeIO.last_errors.filter(func(e): return e.template == "zz_not_installed_node")
	assert_int(hits.size()).is_equal(1)
	assert_bool(LoomCompiledGraph.for_graph(body).reported).is_true()


func test_graph_node_3d_last_errors_show_a_missing_spawner() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("spawn", "zz_missing_spawner", {}) \
		.link("grid", 0, "spawn", 0) \
		.build()
	var host := LoomGraphNode3D.new()
	host.generate_on_ready = false
	host.graph = graph
	add_child(host)
	host.generate()
	assert_bool(host.last_errors.any(func(e): return e.template == "zz_missing_spawner")).is_true()
	remove_child(host)
	host.free()


# --- malformed graph data (finding 5) ----------------------------------------------

func test_nodes_that_are_not_an_array_are_reported() -> void:
	LoomNodeIO.evaluate(_raw_graph({"nodes": "x", "links": []}))
	assert_str(_messages()).contains("'nodes' should be an Array")


func test_node_entries_that_are_not_dictionaries_are_reported() -> void:
	LoomNodeIO.evaluate(_raw_graph({"nodes": [42, {"name": &"a"}, {"template": "grid"}], "links": []}))
	var text := _messages()
	assert_str(text).contains("node entry 0 is not a Dictionary")
	assert_str(text).contains("Node 'a' has no template")
	assert_str(text).contains("node entry 2 has no name")


func test_malformed_links_are_reported_and_skipped() -> void:
	var grid := {"name": &"g", "template": "grid", "settings": {"x": 2, "y": 1, "z": 1}}
	var out := {"name": &"o", "template": "output", "settings": {"name": "result"}}
	var good := {"from_node": &"g", "from_port": 0, "to_node": &"o", "to_port": 0}
	var outputs := LoomNodeIO.evaluate(_raw_graph({"nodes": [grid, out], "links": [5, {"from_node": 3, "from_port": 0, "to_node": &"o", "to_port": 0}, good]}))
	var text := _messages()
	assert_str(text).contains("link entry 0 is not a Dictionary")
	assert_str(text).contains("link entry 1 has node names or ports of the wrong type")
	# The good link still feeds the output.
	assert_int(outputs["result"].size()).is_equal(2)


func test_links_saved_by_json_with_float_ports_work() -> void:
	var grid := {"name": "g", "template": "grid", "settings": {"x": 3, "y": 1, "z": 1}}
	var out := {"name": "o", "template": "output", "settings": {"name": "result"}}
	var outputs := LoomNodeIO.evaluate(_raw_graph({"nodes": [grid, out], "links": [{"from_node": "g", "from_port": 0.0, "to_node": "o", "to_port": 0.0}]}))
	assert_array(LoomNodeIO.last_errors).is_empty()
	assert_int(outputs["result"].size()).is_equal(3)


func test_dangling_links_warn_but_do_not_fail() -> void:
	var grid := {"name": &"g", "template": "grid", "settings": {"x": 2, "y": 1, "z": 1}}
	var graph := _raw_graph({"nodes": [grid], "links": [{"from_node": &"zzz", "from_port": 0, "to_node": &"g", "to_port": 0}]})
	LoomNodeIO.evaluate(graph)
	assert_array(LoomNodeIO.last_errors).is_empty()
	var compiled := LoomCompiledGraph.for_graph(graph)
	assert_int(compiled.warnings.size()).is_equal(1)
	assert_str(compiled.warnings[0]).contains("'zzz'")
	assert_array(compiled.links).is_empty()


func test_duplicate_node_names_are_reported_and_the_first_one_used() -> void:
	var first := {"name": &"g", "template": "grid", "settings": {"x": 2, "y": 1, "z": 1}}
	var second := {"name": &"g", "template": "grid", "settings": {"x": 5, "y": 1, "z": 1}}
	var out := {"name": &"o", "template": "output", "settings": {"name": "result"}}
	var outputs := LoomNodeIO.evaluate(_raw_graph({"nodes": [first, second, out], "links": [{"from_node": &"g", "from_port": 0, "to_node": &"o", "to_port": 0}]}))
	assert_str(_messages()).contains("more than one node named 'g'")
	assert_int(outputs["result"].size()).is_equal(2)


# --- recursive graphs (finding 6) --------------------------------------------------

func test_graph_with_two_subgraphs_of_itself_fails_at_once() -> void:
	var graph := LoomGraphResource.new()
	graph.data = {"nodes": [
		{"name": &"a", "template": "subgraph", "settings": {"graph": graph}},
		{"name": &"b", "template": "subgraph", "settings": {"graph": graph}},
	], "links": []}
	var count_before := LoomCompiledGraph.compile_count
	var started := Time.get_ticks_msec()
	LoomNodeIO.evaluate(graph)
	# Before the fix: 2^21 evaluations (minutes). Now: one level, two errors.
	assert_int(Time.get_ticks_msec() - started).is_less(5000)
	assert_int(LoomNodeIO.last_errors.size()).is_equal(2)
	assert_str(LoomNodeIO.last_errors[0].message).contains("runs itself")
	assert_int(LoomCompiledGraph.compile_count - count_before).is_less_equal(1)
	graph.data = {}


func test_mutual_recursion_names_the_graph_chain() -> void:
	var a := LoomGraphResource.new()
	var b := LoomGraphResource.new()
	a.resource_path = "res://zz_integrity_a.tres"
	b.resource_path = "res://zz_integrity_b.tres"
	a.data = {"nodes": [{"name": &"to_b", "template": "subgraph", "settings": {"graph": b}}], "links": []}
	b.data = {"nodes": [{"name": &"to_a", "template": "subgraph", "settings": {"graph": a}}], "links": []}
	LoomNodeIO.evaluate(a)
	assert_int(LoomNodeIO.last_errors.size()).is_equal(1)
	var entry: Dictionary = LoomNodeIO.last_errors[0]
	assert_str(entry.node).is_equal("to_a")
	assert_str(entry.message).contains("res://zz_integrity_a.tres -> res://zz_integrity_b.tres -> res://zz_integrity_a.tres")
	a.data = {}
	b.data = {}
	a.resource_path = ""
	b.resource_path = ""


func test_the_same_subgraph_twice_side_by_side_and_nested_still_runs() -> void:
	var leaf: LoomGraphResource = TestGraph.new() \
		.out_param("result", LoomData.DataType.Vector) \
		.node("grid", "grid", {"x": 2, "y": 1, "z": 1}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "out", 0) \
		.build()
	var middle: LoomGraphResource = TestGraph.new() \
		.out_param("result", LoomData.DataType.Vector) \
		.node("sub", "subgraph", {"graph": leaf}) \
		.node("out", "output", {"name": "result"}) \
		.link("sub", 0, "out", 0) \
		.build()
	var root: LoomGraphResource = TestGraph.new() \
		.node("one", "subgraph", {"graph": middle}) \
		.node("two", "subgraph", {"graph": middle}) \
		.node("three", "subgraph", {"graph": leaf}) \
		.node("merge", "merge", {}) \
		.node("out", "output", {"name": "result"}) \
		.link("one", 0, "merge", 0) \
		.link("two", 0, "merge", 0) \
		.link("three", 0, "merge", 0) \
		.link("merge", 0, "out", 0) \
		.build()
	var outputs := LoomNodeIO.evaluate(root)
	assert_array(LoomNodeIO.last_errors).is_empty()
	assert_int(outputs["result"].size()).is_equal(6)


func test_a_loop_over_its_own_graph_fails_at_once() -> void:
	var body: LoomGraphResource = TestGraph.new() \
		.in_param("item", LoomData.DataType.Vector) \
		.node("in_item", "input_item", {"name": "item", "data_type": LoomData.DataType.Vector}) \
		.node("loop", "loop", {"item_input_name": "item", "output_attribute_name": "result"}) \
		.node("out", "output", {"name": "result"}) \
		.link("in_item", 0, "loop", 0) \
		.link("loop", 0, "out", 0) \
		.build()
	for n in body.data["nodes"]:
		if n["name"] == &"loop":
			n["settings"]["graph"] = body
	LoomNodeIO.evaluate(body, {"item": TestGraph.points([Vector3.ZERO, Vector3.ONE])})
	assert_int(LoomNodeIO.last_errors.size()).is_equal(1)
	assert_str(LoomNodeIO.last_errors[0].message).contains("runs itself")
	body.data = {}


func test_recursion_error_uses_ctx_graph_outside_an_evaluation() -> void:
	# The editor's context names the open graph but has no chain.
	var graph := LoomGraphResource.new()
	var other := LoomGraphResource.new()
	var ctx := LoomNodeIO.make_context()
	ctx.graph = graph
	assert_str(LoomExecutor.recursion_error(ctx, graph)).contains("runs itself")
	assert_str(LoomExecutor.recursion_error(ctx, other)).is_empty()


func test_executor_refuses_a_graph_already_on_the_chain() -> void:
	# A custom node that evaluates its own graph directly.
	var graph: LoomGraphResource = TestGraph.new().node("grid", "grid", {}).build()
	var ctx := LoomNodeIO.make_context()
	ctx.set_meta(LoomExecutor.GRAPH_CHAIN_META, [graph])
	var log: Array = []
	ctx.set_meta(LoomNodeBase.ERROR_LOG_META, log)
	assert_dict(LoomNodeIO.evaluate_graph(graph, {}, ctx, {}, 1)).is_empty()
	assert_int(log.size()).is_equal(1)
	assert_str(log[0].message).contains("runs itself")


# --- graphs saved by a newer version (finding 4) -----------------------------------

func test_newer_graph_warning_names_the_graph() -> void:
	LoomGraphMigrations.reset_newer_version_warnings()
	var data := {"version": LoomGraphMigrations.CURRENT_VERSION + 1, "nodes": [], "links": []}
	var capture := _WarningCapture.new()
	OS.add_logger(capture)
	assert_bool(is_same(LoomGraphMigrations.migrate(data, "res://zz_future.tres"), data)).is_true()
	LoomGraphMigrations.migrate(data, "res://zz_future.tres")
	LoomGraphMigrations.migrate(data, "res://zz_other_future.tres")
	OS.remove_logger(capture)
	var hits := capture.messages.filter(func(m): return str(m).contains("saved by a newer PCGODOT"))
	assert_int(hits.size()).is_equal(2)
	assert_str(str(hits[0])).contains("res://zz_future.tres")


class _WarningCapture extends Logger:
	var messages: Array = []
	var _mutex := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		_mutex.lock()
		messages.append(rationale if not rationale.is_empty() else code)
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


# --- scene-reading nodes inside nested graphs (finding 7) --------------------------

func test_nested_graph_with_a_flagged_third_party_node_is_scene_dependent() -> void:
	LoomNodeRegistry.register_node_directory(SHADOW_DIR)
	var element: LoomNodeBase = load(LoomNodeRegistry.get_node_script_path("subgraph")).new()
	var flagged: LoomGraphResource = TestGraph.new().node("reader", "shadow_scene_reader", {}).build()
	var plain: LoomGraphResource = TestGraph.new().node("grid", "grid", {}).build()
	var stock: LoomGraphResource = TestGraph.new().node("scan", "scan_meshes", {}).build()
	var unknown: LoomGraphResource = TestGraph.new().node("x", "zz_not_installed_node", {}).build()
	assert_that(element.nestedGraphSceneFingerprint(flagged)).is_null()
	assert_that(element.nestedGraphSceneFingerprint(stock)).is_null()
	assert_that(element.nestedGraphSceneFingerprint(plain)).is_equal(LoomNodeBase.SCENE_INDEPENDENT)
	assert_that(element.nestedGraphSceneFingerprint(unknown)).is_equal(LoomNodeBase.SCENE_INDEPENDENT)


func test_scene_dependent_templates_match_the_meta_flags_of_stock_nodes() -> void:
	# Every stock node flagged scans_scene / queries_physics is scene dependent,
	# and the listed templates keep their answer.
	for template in LoomNodeRegistry.list_templates():
		var script = load(LoomNodeRegistry.get_node_script_path(template))
		var instance = script.new()
		if not (instance is LoomNodeBase):
			continue
		var meta: Dictionary = instance.getMeta()
		if meta.get("scans_scene", false) or meta.get("queries_physics", false):
			assert_bool(LoomNodeBase.isSceneDependentTemplate(template)).override_failure_message(template).is_true()
	for template in LoomNodeBase.SCENE_DEPENDENT_TEMPLATES:
		assert_bool(LoomNodeBase.isSceneDependentTemplate(template)).is_true()
	assert_bool(LoomNodeBase.isSceneDependentTemplate("grid")).is_false()
