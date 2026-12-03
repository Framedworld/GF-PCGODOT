# merge_test.gd
class_name MergeTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")
const MergeNode = preload("res://addons/pcgodot/nodes/merge.gd")
const MergeSettings = preload("res://addons/pcgodot/nodes/merge_settings.gd")

func _make_data(stream_name: String, values, dtype: int) -> LoomData.Data:
	var d := LoomDataScript.Data.new()
	d.registerStream(stream_name, values, dtype)
	return d

# Creates a fake source node with pre-populated generated_bulks and adds it to ctx.
# Returns the fake source node (caller must free it).
func _make_source_node(data_bulks: Array, ctx: LoomData.EvaluationContext) -> MergeNode:
	var src = MergeNode.new()
	src.name = "fake_source"
	src.num_generated_bulks = 0
	src.generated_bulks = []
	for bulk_data in data_bulks:
		src.set_output(0, bulk_data)
	ctx.gedit_nodes_by_name["fake_source"] = src
	return src

# Runs the merge node with the given source bulks wired into port 0.
# Returns the merge node; caller must free it and the dummy.
func _run_with_bulks(data_bulks: Array) -> Dictionary:
	var node = MergeNode.new()
	node.name = "test_merge"
	node.settings = MergeSettings.new()
	var empty_deps: Array[Dictionary] = []
	node.deps = empty_deps
	var ctx = LoomDataScript.EvaluationContext.new()
	var dummy = LoomGraphNode3D.new()
	ctx.owner = dummy
	ctx.gedit_nodes_by_name = {}
	ctx.eval_id = 0
	ctx.runtime_params = {}
	var src = _make_source_node(data_bulks, ctx)
	var wired_deps: Array[Dictionary] = [{"from_node": "fake_source", "from_port": 0, "to_port": 0, "virtual_variable": false}]
	node.deps = wired_deps
	node.preExecute(ctx)
	node.run(ctx)
	dummy.free()
	return {"node": node, "src": src}

func _output(node) -> LoomData.Data:
	if node.generated_bulks.is_empty(): return null
	var bulk = node.generated_bulks[0]
	if bulk.is_empty(): return null
	return bulk[0]

func test_single_bulk_single_float_stream_passes_through() -> void:
	var d = _make_data("density", PackedFloat32Array([1.0, 2.0, 3.0]), LoomDataScript.DataType.Float)
	var result = _run_with_bulks([d])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	var stream = out.findStream("density")
	assert_object(stream).is_not_null()
	assert_array(stream.container).is_equal(PackedFloat32Array([1.0, 2.0, 3.0]))

func test_two_bulks_concatenates_float_streams() -> void:
	var d1 = _make_data("value", PackedFloat32Array([10.0, 20.0]), LoomDataScript.DataType.Float)
	var d2 = _make_data("value", PackedFloat32Array([30.0, 40.0]), LoomDataScript.DataType.Float)
	var result = _run_with_bulks([d1, d2])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	var stream = out.findStream("value")
	assert_object(stream).is_not_null()
	assert_int(stream.container.size()).is_equal(4)
	assert_float(stream.container[0]).is_equal(10.0)
	assert_float(stream.container[1]).is_equal(20.0)
	assert_float(stream.container[2]).is_equal(30.0)
	assert_float(stream.container[3]).is_equal(40.0)

func test_two_bulks_concatenates_vector_streams() -> void:
	var d1 = _make_data("position", PackedVector3Array([Vector3(1, 0, 0), Vector3(2, 0, 0)]), LoomDataScript.DataType.Vector)
	var d2 = _make_data("position", PackedVector3Array([Vector3(3, 0, 0), Vector3(4, 0, 0)]), LoomDataScript.DataType.Vector)
	var result = _run_with_bulks([d1, d2])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	var stream = out.findStream("position")
	assert_object(stream).is_not_null()
	assert_int(stream.container.size()).is_equal(4)
	assert_array(stream.container).is_equal(PackedVector3Array([Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 0), Vector3(4, 0, 0)]))

func test_two_bulks_with_disjoint_streams_pads_missing_with_default() -> void:
	var d1 := LoomDataScript.Data.new()
	d1.registerStream("s1", PackedFloat32Array([1.0, 2.0]), LoomDataScript.DataType.Float)
	d1.registerStream("s2", PackedFloat32Array([10.0, 20.0]), LoomDataScript.DataType.Float)
	var d2 := LoomDataScript.Data.new()
	d2.registerStream("s1", PackedFloat32Array([3.0, 4.0]), LoomDataScript.DataType.Float)
	d2.registerStream("s3", PackedFloat32Array([100.0, 200.0]), LoomDataScript.DataType.Float)
	var result = _run_with_bulks([d1, d2])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	assert_int(out.size()).is_equal(4)
	var s1 = out.findStream("s1")
	assert_object(s1).is_not_null()
	assert_int(s1.container.size()).is_equal(4)
	assert_float(s1.container[0]).is_equal(1.0)
	assert_float(s1.container[1]).is_equal(2.0)
	assert_float(s1.container[2]).is_equal(3.0)
	assert_float(s1.container[3]).is_equal(4.0)
	var s2 = out.findStream("s2")
	assert_object(s2).is_not_null()
	assert_int(s2.container.size()).is_equal(4)
	assert_float(s2.container[0]).is_equal(10.0)
	assert_float(s2.container[1]).is_equal(20.0)
	assert_float(s2.container[2]).is_equal(0.0)
	assert_float(s2.container[3]).is_equal(0.0)
	var s3 = out.findStream("s3")
	assert_object(s3).is_not_null()
	assert_int(s3.container.size()).is_equal(4)
	assert_float(s3.container[0]).is_equal(0.0)
	assert_float(s3.container[1]).is_equal(0.0)
	assert_float(s3.container[2]).is_equal(100.0)
	assert_float(s3.container[3]).is_equal(200.0)

func test_single_bulk_multiple_stream_types() -> void:
	var d := LoomDataScript.Data.new()
	d.registerStream("pos", PackedVector3Array([Vector3(1, 2, 3)]), LoomDataScript.DataType.Vector)
	d.registerStream("density", PackedFloat32Array([0.5]), LoomDataScript.DataType.Float)
	d.registerStream("color", PackedColorArray([Color(1, 0, 0)]), LoomDataScript.DataType.Color)
	d.registerStream("id", PackedInt32Array([42]), LoomDataScript.DataType.Int)
	var result = _run_with_bulks([d])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	assert_int(out.size()).is_equal(1)
	var pos = out.findStream("pos")
	assert_object(pos).is_not_null()
	assert_array(pos.container).is_equal(PackedVector3Array([Vector3(1, 2, 3)]))
	var dens = out.findStream("density")
	assert_object(dens).is_not_null()
	assert_float(dens.container[0]).is_equal(0.5)
	var col = out.findStream("color")
	assert_object(col).is_not_null()
	assert_array(col.container).is_equal(PackedColorArray([Color(1, 0, 0)]))
	var id_s = out.findStream("id")
	assert_object(id_s).is_not_null()
	assert_int(id_s.container[0]).is_equal(42)

func test_null_input_bulk_is_skipped_gracefully() -> void:
	var d = _make_data("value", PackedFloat32Array([5.0]), LoomDataScript.DataType.Float)
	var node = MergeNode.new()
	node.name = "test_merge_null"
	node.settings = MergeSettings.new()
	var empty_deps2: Array[Dictionary] = []
	node.deps = empty_deps2
	var ctx = LoomDataScript.EvaluationContext.new()
	var dummy = LoomGraphNode3D.new()
	ctx.owner = dummy
	ctx.gedit_nodes_by_name = {}
	ctx.eval_id = 0
	ctx.runtime_params = {}
	node.preExecute(ctx)
	node.run(ctx)
	dummy.free()
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	assert_int(out.size()).is_equal(0)

func test_three_bulks_concatenated_correctly() -> void:
	var d1 = _make_data("x", PackedFloat32Array([1.0]), LoomDataScript.DataType.Float)
	var d2 = _make_data("x", PackedFloat32Array([2.0]), LoomDataScript.DataType.Float)
	var d3 = _make_data("x", PackedFloat32Array([3.0]), LoomDataScript.DataType.Float)
	var result = _run_with_bulks([d1, d2, d3])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	assert_int(out.size()).is_equal(3)
	var stream = out.findStream("x")
	assert_object(stream).is_not_null()
	assert_array(stream.container).is_equal(PackedFloat32Array([1.0, 2.0, 3.0]))

func test_type_mismatch_between_bulks_skips_mismatched_values_with_zero_pad() -> void:
	var d1 = _make_data("score", PackedFloat32Array([9.0, 8.0]), LoomDataScript.DataType.Float)
	var d2 := LoomDataScript.Data.new()
	d2.registerStream("score", PackedInt32Array([7, 6]), LoomDataScript.DataType.Int)
	var result = _run_with_bulks([d1, d2])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	var stream = out.findStream("score")
	assert_object(stream).is_not_null()
	assert_int(stream.container.size()).is_equal(4)
	assert_float(stream.container[0]).is_equal(9.0)
	assert_float(stream.container[1]).is_equal(8.0)
	assert_float(stream.container[2]).is_equal(0.0)
	assert_float(stream.container[3]).is_equal(0.0)

func test_empty_data_bulk_produces_empty_streams_with_offsets() -> void:
	var d1 = _make_data("val", PackedFloat32Array([1.0, 2.0]), LoomDataScript.DataType.Float)
	var d2 := LoomDataScript.Data.new()
	d2.registerStream("val", PackedFloat32Array(), LoomDataScript.DataType.Float)
	var d3 = _make_data("val", PackedFloat32Array([5.0]), LoomDataScript.DataType.Float)
	var result = _run_with_bulks([d1, d2, d3])
	var node = result.node
	var src = result.src
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	var stream = out.findStream("val")
	assert_object(stream).is_not_null()
	assert_int(stream.container.size()).is_equal(3)
	assert_float(stream.container[0]).is_equal(1.0)
	assert_float(stream.container[1]).is_equal(2.0)
	assert_float(stream.container[2]).is_equal(5.0)

# A later bulk introducing a stream not seen before must register it (sized to
# the running offset) BEFORE appending that bulk's values to the other
# streams; otherwise registerStream's length invariant fires a spurious
# "stream 'x' has N elements but this Data holds M points" warning.
func _merge_disjoint_columns() -> Dictionary:
	var d1 := LoomDataScript.Data.new()
	d1.registerStream("s1", PackedFloat32Array([1.0, 2.0, 3.0]), LoomDataScript.DataType.Float)
	d1.registerStream("s2", PackedInt32Array([10, 20, 30]), LoomDataScript.DataType.Int)
	var d2 := LoomDataScript.Data.new()
	# Existing stream first, then two new ones, so the new streams would be
	# registered after s1 has already grown under the old ordering.
	d2.registerStream("s1", PackedFloat32Array([4.0, 5.0]), LoomDataScript.DataType.Float)
	d2.registerStream("s3", PackedStringArray(["a", "b"]), LoomDataScript.DataType.String)
	d2.registerStream("s4", PackedVector3Array([Vector3.ONE, Vector3.UP]), LoomDataScript.DataType.Vector)
	return _run_with_bulks([d1, d2])

func test_new_stream_in_later_bulk_emits_no_length_warning() -> void:
	var holder := {}
	await assert_error(func(): holder.merge(_merge_disjoint_columns())).is_success()

func test_new_stream_in_later_bulk_output_unchanged() -> void:
	var result = _merge_disjoint_columns()
	var node = result.node
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_int(out.size()).is_equal(5)
	for stream_name in ["s1", "s2", "s3", "s4"]:
		assert_int(out.findStream(stream_name).container.size()).is_equal(5)
	assert_array(Array(out.findStream("s1").container)).is_equal([1.0, 2.0, 3.0, 4.0, 5.0])
	assert_array(Array(out.findStream("s2").container)).is_equal([10, 20, 30, 0, 0])
	assert_array(Array(out.findStream("s3").container)).is_equal(["", "", "", "a", "b"])
	assert_array(Array(out.findStream("s4").container)).is_equal(
		[Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, Vector3.UP])
	# Stream order is first-seen order, as before.
	assert_array(out.streams.keys()).is_equal(["s1", "s2", "s3", "s4"])

# --- streams whose names findStream() treats as computed ("index", "up", ...) ---

func test_streams_named_like_virtual_selectors_are_merged() -> void:
	var d1 := LoomDataScript.Data.new()
	d1.registerStream("index", PackedInt32Array([5, 6]), LoomDataScript.DataType.Int)
	d1.registerStream("up", PackedFloat32Array([0.5, 1.5]), LoomDataScript.DataType.Float)
	d1.registerStream("front", PackedFloat32Array([1.0, 2.0]), LoomDataScript.DataType.Float)
	d1.registerStream("right", PackedFloat32Array([3.0, 4.0]), LoomDataScript.DataType.Float)
	var d2 := LoomDataScript.Data.new()
	d2.registerStream("index", PackedInt32Array([7]), LoomDataScript.DataType.Int)
	d2.registerStream("up", PackedFloat32Array([2.5]), LoomDataScript.DataType.Float)
	d2.registerStream("front", PackedFloat32Array([9.0]), LoomDataScript.DataType.Float)
	d2.registerStream("right", PackedFloat32Array([8.0]), LoomDataScript.DataType.Float)
	var node = _run_with_bulks([d1, d2]).node
	assert_str(node.err).is_empty()
	var out = _output(node)
	assert_object(out).is_not_null()
	assert_array(out.streams["index"].container).is_equal(PackedInt32Array([5, 6, 7]))
	assert_array(out.streams["up"].container).is_equal(PackedFloat32Array([0.5, 1.5, 2.5]))
	assert_array(out.streams["front"].container).is_equal(PackedFloat32Array([1.0, 2.0, 9.0]))
	assert_array(out.streams["right"].container).is_equal(PackedFloat32Array([3.0, 4.0, 8.0]))

# --- metadata ---

func test_tags_are_the_union_of_all_inputs_in_first_seen_order() -> void:
	var d1 = _make_data("v", PackedFloat32Array([1.0]), LoomDataScript.DataType.Float)
	d1.tags = PackedStringArray(["wet", "forest"])
	var d2 = _make_data("v", PackedFloat32Array([2.0]), LoomDataScript.DataType.Float)
	d2.tags = PackedStringArray(["forest", "cold", "wet"])
	var out = _output(_run_with_bulks([d1, d2]).node)
	assert_array(out.tags).is_equal(PackedStringArray(["wet", "forest", "cold"]))

func test_data_attrs_are_united_and_the_first_input_wins() -> void:
	var d1 = _make_data("v", PackedFloat32Array([1.0]), LoomDataScript.DataType.Float)
	d1.set_data_attr("biome", 3)
	var d2 = _make_data("v", PackedFloat32Array([2.0]), LoomDataScript.DataType.Float)
	d2.set_data_attr("biome", 9)
	d2.set_data_attr("height", 2.5)
	var out = _output(_run_with_bulks([d1, d2]).node)
	assert_int(out.get_data_attr("biome")).is_equal(3)
	assert_float(out.get_data_attr("height")).is_equal(2.5)
	assert_int(out.kind).is_equal(LoomDataScript.Kind.Points)
	# the inputs keep their own records
	d2.data_attrs["height"].value = 7.0
	assert_float(out.get_data_attr("height")).is_equal(2.5)

func test_shape_and_kind_of_inputs_are_not_carried() -> void:
	var d1 = _make_data("v", PackedFloat32Array([1.0]), LoomDataScript.DataType.Float)
	d1.kind = LoomDataScript.Kind.Spline
	var out = _output(_run_with_bulks([d1]).node)
	assert_int(out.kind).is_equal(LoomDataScript.Kind.Points)
	assert_object(out.shape).is_null()

# --- a container that is not the storage of its declared type ---

func test_mistyped_container_sets_error_and_emits_nothing() -> void:
	var good = _make_data("m", PackedInt32Array([1, 2]), LoomDataScript.DataType.Int)
	var bad := LoomDataScript.Data.new()
	bad.streams["m"] = { "container": PackedFloat32Array([1.0, 2.0]), "name": "m", "data_type": LoomDataScript.DataType.Int }
	var node = _run_with_bulks([good, bad]).node
	assert_str(node.err).contains("'m'")
	assert_str(node.err).contains("input bulk 1")
	assert_str(node.err).contains("Int")
	assert_array(node.generated_bulks).is_empty()
