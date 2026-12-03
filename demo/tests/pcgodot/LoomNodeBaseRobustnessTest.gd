# LoomNodeBaseRobustnessTest.gd
# The helpers every node calls (inputs, outputs, settings lookup, streams,
# content tagging) answer bad calls with a clear error or a neutral value
# instead of a script error, and the graph resource stops relaying parameters
# it no longer holds.
class_name LoomNodeBaseRobustnessTest extends GdUnitTestSuite

const T := LoomData.DataType


func _element() -> LoomNodeBase:
	var element := LoomNodeBase.new()
	element.name = &"probe"
	element.meta_node = { "title": "Probe", "ins": [ { "label": "In" } ], "outs": [ { "label": "Out" } ] }
	element.settings = LoomNodeSettings.new()
	return element


func test_bool_stream_generator_may_return_bools() -> void:
	var element := _element()
	var stream = element.newStream(4, "even", func(i): return i % 2 == 0, T.Bool)
	assert_that(stream).is_not_null()
	assert_array(Array(stream.container)).is_equal([1, 0, 1, 0])
	assert_int(typeof(stream.container)).is_equal(TYPE_PACKED_BYTE_ARRAY)
	# Numbers are stored as before.
	var numbers = element.newStream(3, "n", func(i): return i, T.Bool)
	assert_array(Array(numbers.container)).is_equal([0, 1, 2])


func test_new_stream_of_an_unsupported_type_reports_one_error() -> void:
	var element := _element()
	var holder := { "stream": 1 }
	await assert_error(func(): holder.stream = element.newStream(3, "x", 0, T.Invalid)) \
		.is_push_error("newStream(999) type not supported")
	assert_that(holder.stream).is_null()


func test_output_before_output_zero_is_an_error_not_a_crash() -> void:
	var element := _element()
	element.set_output(1, LoomData.Data.new())
	assert_str(element.err).is_equal("Output 1 set before output 0, which starts the bulk")
	assert_int(element.num_generated_bulks).is_equal(0)
	assert_array(element.generated_bulks).is_empty()
	# The normal order still works afterwards.
	var first := LoomData.Data.new()
	var second := LoomData.Data.new()
	element.set_output(0, first)
	element.set_output(1, second)
	assert_int(element.num_generated_bulks).is_equal(1)
	assert_object(element.get_bulk_output(0, 0)).is_same(first)
	assert_object(element.get_bulk_output(0, 1)).is_same(second)


func test_negative_output_port_is_rejected() -> void:
	var element := _element()
	element.set_output(0, LoomData.Data.new())
	element.set_output(-1, LoomData.Data.new())
	assert_str(element.err).is_equal("Output -1 does not exist")
	assert_int(element.generated_bulks[0].size()).is_equal(1)


func test_negative_input_index_is_a_missing_port() -> void:
	var element := _element()
	element.inputs = [ LoomData.Data.new() ]
	assert_that(element.get_optional_input(-1)).is_null()
	var holder := { "value": null }
	await assert_error(func(): holder.value = element.get_input(-1)) \
		.is_push_error("Input.-1 does not exists in node probe")
	assert_array(holder.value).is_empty()


func test_setting_value_without_settings_or_with_a_non_data_input() -> void:
	var element := _element()
	element.settings = null
	assert_int(element.getSettingValue(null, "random_seed", 7)).is_equal(7)
	element.settings = LoomNodeSettings.new()
	element.args_ports_by_name = { "random_seed": { "port": 1 } }
	# What get_input() hands back for a missing port must not break the lookup.
	element.inputs = [ null, [] ]
	assert_int(element.getSettingValue(null, "random_seed", 7)).is_equal(12345)


func test_exposed_params_without_settings_or_title() -> void:
	var element := _element()
	element.settings = null
	assert_array(element.getExposedParams()).is_empty()
	element.settings = LoomNodeSettings.new()
	element.meta_node = {}
	assert_array(element.getExposedParams()).is_empty()


func test_inputs_of_a_node_without_declared_ports() -> void:
	var element := _element()
	element.meta_node = { "title": "Bare" }
	var ctx := LoomData.EvaluationContext.new()
	element.readAllInputsForBulk(ctx, 0)
	assert_array(element.inputs).is_empty()
	assert_that(element.get_bulk_input(0, 0)).is_null()
	assert_that(element.get_bulk_input(-1, 0)).is_null()


func test_scene_scan_without_an_owner_finds_nothing() -> void:
	var element := _element()
	var ctx := LoomData.EvaluationContext.new()
	assert_array(element.findNodesMatchingFilters(ctx, "")).is_empty()
	var detached : Node3D = auto_free(Node3D.new())
	ctx.owner = detached
	element.args_ports_by_name = {}
	# A group lookup needs a scene tree; the owner is not in one.
	var grouped := LoomNodeBase.new()
	grouped.meta_node = element.meta_node
	grouped.settings = _GroupSettings.new()
	assert_array(grouped.findNodesMatchingFilters(ctx, "")).is_empty()


class _GroupSettings:
	extends LoomNodeSettings
	var group_name : String = "some_group"


func test_tagging_and_clearing_tolerate_missing_nodes() -> void:
	var element := _element()
	var ctx := LoomData.EvaluationContext.new()
	element.tagFlowContent(null, ctx)
	element.removeOwnFlowContent(null, ctx)
	var parent : Node3D = auto_free(Node3D.new())
	var content := Node3D.new()
	parent.add_child(content)
	element.tagFlowContent(content, ctx)
	assert_bool(content.has_meta("flow_owner")).is_true()
	element.removeOwnFlowContent(parent, ctx)
	assert_int(parent.get_child_count()).is_equal(0)


func test_graph_stops_relaying_a_removed_parameter() -> void:
	var graph := LoomGraphResource.new()
	var kept := LoomGraphParameter.new()
	var dropped := LoomGraphParameter.new()
	var both : Array[LoomGraphParameter] = [ kept, dropped ]
	graph.in_params = both
	var only_kept : Array[LoomGraphParameter] = [ kept ]
	graph.in_params = only_kept
	var changes := [ 0 ]
	graph.changed.connect(func(): changes[0] += 1)
	dropped.cte_float = 3.0
	dropped.emit_changed()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(changes[0]).is_equal(0)
	kept.emit_changed()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(changes[0]).is_equal(1)


func test_graph_accepts_the_same_parameter_twice() -> void:
	var graph := LoomGraphResource.new()
	var param := LoomGraphParameter.new()
	param.name = "twice"
	var doubled : Array[LoomGraphParameter] = [ param, null, param ]
	await assert_error(func(): graph.out_params = doubled).is_success()
	var changes := [ 0 ]
	graph.changed.connect(func(): changes[0] += 1)
	param.emit_changed()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(changes[0]).is_equal(1)
	assert_object(graph.findOutParamByName("twice")).is_same(param)
	assert_that(graph.findOutParamByName("absent")).is_null()
	assert_that(graph.findInParamByName("twice")).is_null()
