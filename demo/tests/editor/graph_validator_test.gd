# graph_validator_test.gd
# LoomGraphValidator, the checks behind the dock's Validate button, on plain
# graph resources: one group per kind of problem, clean graphs, and the
# required / optional declaration of every stock input against what the node
# does without it.
class_name LoomGraphValidatorTest extends GdUnitTestSuite

const TestGraph = preload("res://tests/evaluator/support/test_graph.gd")
const Harness = preload("res://tests/executor/conformance/conformance_harness.gd")
const Overrides = preload("res://tests/executor/conformance/conformance_overrides.gd")
const Fixtures = preload("res://tests/executor/conformance/conformance_fixtures.gd")

const Kind := LoomGraphValidator.Kind
const T := LoomData.DataType


# "node: Kind" for every problem, in the order reported.
func _summary(graph: LoomGraphResource) -> Array:
	return LoomGraphValidator.validate(graph).map(func(problem: Dictionary) -> String:
		return "%s: %s" % [problem.node, Kind.find_key(problem.kind)])


func _messages(graph: LoomGraphResource) -> String:
	return "\n".join(PackedStringArray(LoomGraphValidator.validate(graph).map(func(problem: Dictionary) -> String:
		return problem.message)))


# grid -> transform_points -> output, nothing wrong with it.
func _clean() -> RefCounted:
	return TestGraph.new() \
		.node("grid", "grid") \
		.node("move", "transform_points") \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "move", 0) \
		.link("move", 0, "out", 0)


func _passthrough() -> LoomGraphResource:
	return TestGraph.new() \
		.in_param("item") \
		.node("in", "input", {"name": "item"}) \
		.node("out", "output", {"name": "result"}) \
		.link("in", 0, "out", 0) \
		.build()


# --- clean graphs --------------------------------------------------------------------

func test_clean_graph_has_no_problems() -> void:
	assert_array(_summary(_clean().build())).is_empty()


func test_empty_and_missing_graphs_have_no_problems() -> void:
	assert_array(_summary(LoomGraphResource.new())).is_empty()
	assert_array(LoomGraphValidator.validate(null)).is_empty()


func test_validation_leaves_the_graph_alone() -> void:
	var graph: LoomGraphResource = _clean().node("alone", "transform_points", {"inspect_enabled": true}).build()
	var before := var_to_str(graph.data)
	LoomGraphValidator.validate(graph)
	assert_str(var_to_str(graph.data)).is_equal(before)


func _graph_files(directory: String, found: Array) -> void:
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() in ["tres", "tscn"]:
			found.append(directory.path_join(file))
	for child in DirAccess.get_directories_at(directory):
		_graph_files(directory.path_join(child), found)


# The shipped graphs all work, so a problem reported in one is a false alarm.
func test_shipped_graphs_are_clean() -> void:
	var files := []
	for directory in ["res://demos", "res://tutorials"]:
		_graph_files(directory, files)
	var checked := 0
	var problems := []
	for file in files:
		var graphs := []
		var resource := load(file)
		if resource is LoomGraphResource:
			graphs.append(resource)
		elif resource is PackedScene:
			var state: SceneState = resource.get_state()
			for node in state.get_node_count():
				for property in state.get_node_property_count(node):
					var value = state.get_node_property_value(node, property)
					if value is LoomGraphResource:
						graphs.append(value)
		for graph in graphs:
			checked += 1
			for line in _summary(graph):
				problems.append("%s %s" % [file, line])
	assert_int(checked).is_greater(10)
	assert_array(problems).is_empty()


# --- unconnected required inputs -------------------------------------------------------

func test_unconnected_required_input() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("move", "transform_points") \
		.node("out", "output", {"name": "result"}) \
		.link("move", 0, "out", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["move: UnconnectedInput"])
	assert_str(_messages(graph)).contains("'In'")


func test_only_the_missing_input_of_several_is_named() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid") \
		.node("cut", "difference") \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "cut", 0) \
		.link("cut", 0, "out", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["cut: UnconnectedInput"])
	assert_str(_messages(graph)).contains("'In B'")


func test_optional_and_disabled_inputs_are_not_reported() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("add", "add_attribute") \
		.node("off", "transform_points", {"disabled": true}) \
		.node("both", "merge_points") \
		.node("out", "output", {"name": "result"}) \
		.link("add", 0, "both", 0) \
		.link("off", 0, "both", 0) \
		.link("both", 0, "out", 0) \
		.build()
	assert_array(_summary(graph)).is_empty()


func _math(operand_b: String) -> LoomGraphResource:
	return TestGraph.new() \
		.node("grid", "grid") \
		.node("math", "math_op", {"in_nameA": "density", "in_nameB": operand_b, "out_name": "x"}) \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "math", 0) \
		.link("math", 0, "out", 0) \
		.build()


func test_an_operand_is_required_unless_it_is_a_constant() -> void:
	assert_array(_summary(_math("2.5"))).is_empty()
	assert_array(_summary(_math("density"))).is_equal(["math: UnconnectedInput"])


func test_generic_outputs_node_reports_parameters_nothing_writes() -> void:
	var builder = TestGraph.new() \
		.out_param("a", T.Invalid).out_param("b", T.Invalid).out_param("c", T.Invalid) \
		.node("grid", "grid") \
		.node("outs", "output") \
		.node("own", "output", {"name": "c", "data_type": T.Invalid}) \
		.link("grid", 0, "outs", 0) \
		.link("grid", 0, "own", 0)
	var graph: LoomGraphResource = builder.build()
	assert_array(_summary(graph)).is_equal(["outs: UnconnectedInput"])
	assert_str(_messages(graph)).contains("'b'")


# Every stock input: one declared optional must not fail the node when it is
# missing, a required one must leave the node with an error or without data.
func test_stock_inputs_are_declared_as_the_nodes_behave() -> void:
	var wrong := []
	var ports := 0
	for template in Harness.stock_templates():
		var override := Overrides.for_template(template)
		if override.has("skip"):
			continue
		var spec := {
			"template": template,
			"script": Harness.script_for(template),
			"override": override,
			"settings": override.get("settings", {}),
			"num_ins": 0,
			"graph": LoomGraphResource.new(),
			"owner": Harness._make_owner("scene"),
			"settings_key": null,
		}
		var element: LoomNodeBase = Harness._make_element(spec)
		spec.num_ins = element.getMeta().get("ins", []).size()
		var case := [override.get("primary", Fixtures.PRIMARY)[0], override.get("secondary", Fixtures.SECONDARY)[0]]
		var complete := _run_without(spec, case, -1) if spec.num_ins > 0 else {}
		for port in spec.num_ins:
			ports += 1
			var result := _run_without(spec, case, port)
			if element.is_input_required(port):
				if not result.failed and result.has_data:
					wrong.append("%s input %d is declared required but the node works without it" % [template, port])
			elif result.failed and not complete.failed:
				wrong.append("%s input %d is declared optional but the node fails without it" % [template, port])
		spec.owner.get_parent().remove_child(spec.owner)
		spec.owner.free()
	await get_tree().process_frame
	assert_int(ports).is_greater(100)
	assert_array(wrong).override_failure_message("\n".join(PackedStringArray(wrong))).is_empty()


# Runs the node with every input wired but `missing` (-1: none missing).
func _run_without(spec: Dictionary, case: Array, missing: int) -> Dictionary:
	var run := Harness._prepare(spec, case, "main")
	var element: LoomNodeBase = run.element
	element.deps = element.deps.filter(func(link: Dictionary) -> bool: return link.to_port != missing)
	LoomExecutor.execute_node(element, run.instances, spec.graph, run.ctx)
	element._deferred_error_pushes.clear()
	run.ctx.gedit_nodes_by_name = {}
	var has_data := false
	for bulk in element.generated_bulks:
		for data in bulk:
			if data is LoomData.Data and (data.size() > 0 or data.shape != null):
				has_data = true
	return {"failed": not run.error_log.is_empty(), "has_data": has_data}


# --- unreachable nodes -----------------------------------------------------------------

func test_unreachable_nodes() -> void:
	var graph: LoomGraphResource = _clean() \
		.node("dead_grid", "grid") \
		.node("dead_end", "transform_points") \
		.link("dead_grid", 0, "dead_end", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["dead_grid: Unreachable", "dead_end: Unreachable"])


func test_inspecting_a_node_does_not_make_it_reachable_but_debug_draw_does() -> void:
	assert_array(_summary(_clean().node("extra", "grid", {"inspect_enabled": true}).build())).is_equal(["extra: Unreachable"])
	assert_array(_summary(_clean().node("extra", "grid", {"debug_enabled": true}).build())).is_empty()


func test_variables_and_disabled_final_nodes_keep_their_sources_reachable() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid") \
		.node("set", "set_variable", {"variable_name": "v"}) \
		.node("get", "get_variable", {"variable_name": "v"}) \
		.node("spawn", "spawn_meshes", {"disabled": true}) \
		.link("grid", 0, "set", 0) \
		.link("get", 0, "spawn", 0) \
		.build()
	assert_array(_summary(graph)).is_empty()


func test_a_cycle_is_walked_once() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("a", "transform_points") \
		.node("b", "transform_points") \
		.link("a", 0, "b", 0) \
		.link("b", 0, "a", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["a: Unreachable", "b: Unreachable"])


# --- output name collisions --------------------------------------------------------------

func test_output_nodes_with_one_name_collide() -> void:
	var graph: LoomGraphResource = _clean() \
		.node("out_2", "output", {"name": "result"}) \
		.link("grid", 0, "out_2", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["out: OutputCollision", "out_2: OutputCollision"])
	assert_str(_messages(graph)).contains("'result' is also written by 'out_2'")


func test_generic_outputs_node_collides_only_on_wired_parameters() -> void:
	var builder = TestGraph.new() \
		.out_param("a", T.Invalid).out_param("b", T.Invalid) \
		.node("grid", "grid") \
		.node("outs", "output") \
		.node("own", "output_b", {"name": "b", "data_type": T.Invalid}) \
		.link("grid", 0, "outs", 0) \
		.link("grid", 0, "own", 0)
	assert_array(_summary(builder.build())).is_empty()
	builder.link("grid", 0, "outs", 1)
	assert_array(_summary(builder.build())).is_equal(["outs: OutputCollision", "own: OutputCollision"])


func test_a_parameter_name_declared_twice_collides() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.out_param("a", T.Invalid).out_param("a", T.Invalid) \
		.node("grid", "grid") \
		.node("outs", "output") \
		.link("grid", 0, "outs", 0) \
		.link("grid", 0, "outs", 1) \
		.build()
	assert_array(_summary(graph)).is_equal(["outs: OutputCollision"])


# --- stream-type conflicts ----------------------------------------------------------------

func _typed(output_type: int) -> LoomGraphResource:
	return TestGraph.new() \
		.node("grid", "grid") \
		.node("count", "size") \
		.node("out", "output", {"name": "result", "data_type": output_type}) \
		.link("grid", 0, "count", 0) \
		.link("count", 0, "out", 0) \
		.build()


func test_type_conflict_is_reported_on_the_consumer() -> void:
	var graph := _typed(T.Vector)
	assert_array(_summary(graph)).is_equal(["out: TypeConflict"])
	assert_str(_messages(graph)).contains("takes Vector").contains("'count' gives Int")


func test_same_family_types_do_not_conflict() -> void:
	assert_array(_summary(_typed(T.Int))).is_empty()
	assert_array(_summary(_typed(T.Int64))).is_empty()


func test_generic_input_and_parameter_port_types() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.in_param("amount", T.Float).in_param("label", T.String) \
		.node("ins", "input") \
		.node("grid", "grid") \
		.node("out", "output", {"name": "result"}) \
		.link("ins", 1, "grid", 0) \
		.link("grid", 0, "out", 0) \
		.build()
	graph.data.nodes[1]["args_port"] = {"x": {"port": 0, "connected": true}}
	assert_array(_summary(graph)).is_equal(["grid: TypeConflict"])
	assert_str(_messages(graph)).contains("'label' of node 'ins' gives String")


# --- missing subgraph resources -------------------------------------------------------------

func _with_nested(template: String, settings: Dictionary) -> LoomGraphResource:
	return TestGraph.new() \
		.node("grid", "grid") \
		.node("nested", template, settings) \
		.node("move", "transform_points") \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "nested", 0) \
		.link("nested", 0, "move", 0) \
		.link("move", 0, "out", 0) \
		.build()


func test_subgraph_and_loop_without_a_graph() -> void:
	for template in ["subgraph", "loop"]:
		assert_array(_summary(_with_nested(template, {}))).is_equal(["nested: MissingSubgraph"])


func test_assigned_graphs_are_fine() -> void:
	for template in ["subgraph", "loop"]:
		assert_array(_summary(_with_nested(template, {"graph": _passthrough()}))).is_empty()


func test_a_graph_named_by_the_data_or_bound_is_not_missing() -> void:
	for template in ["subgraph", "loop"]:
		assert_array(_summary(_with_nested(template, {"graph_attribute": "graph"}))).is_empty()
		assert_array(_summary(_with_nested(template, {"bindings": {"graph": "body"}}))).is_empty()


func test_dynamic_subgraph_with_nothing_on_its_graph_pin() -> void:
	var graph: LoomGraphResource = TestGraph.new().node("nested", "subgraph", {"graph_attribute": "graph"}).build()
	assert_array(_summary(graph)).contains(["nested: MissingSubgraph"])


func test_graph_whose_file_was_deleted() -> void:
	var path := "user://validator_deleted_graph.tres"
	ResourceSaver.save(_passthrough(), path)
	var nested: LoomGraphResource = ResourceLoader.load(path)
	assert_array(_summary(_with_nested("subgraph", {"graph": nested}))).is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var graph := _with_nested("subgraph", {"graph": nested})
	assert_array(_summary(graph)).is_equal(["nested: MissingSubgraph"])
	assert_str(_messages(graph)).contains(path)


# --- unusable data -----------------------------------------------------------------------------

func test_a_missing_template_is_the_only_problem_of_its_chain() -> void:
	var graph: LoomGraphResource = TestGraph.new() \
		.node("grid", "grid") \
		.node("gone", "zz_uninstalled_node") \
		.node("move", "transform_points") \
		.node("out", "output", {"name": "result"}) \
		.link("grid", 0, "gone", 0) \
		.link("gone", 0, "move", 0) \
		.link("move", 0, "out", 0) \
		.build()
	assert_array(_summary(graph)).is_equal(["gone: InvalidData"])
