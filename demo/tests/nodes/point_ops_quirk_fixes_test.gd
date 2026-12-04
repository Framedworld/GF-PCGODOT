# point_ops_quirk_fixes_test.gd
# Pins the behaviour fixes made to the grid and point-operation nodes:
# clear errors for streams of the wrong length (and broadcast of length-1
# streams), the Distance cap, negative Grid counts, the Grid Fill Bounds point
# budget, Grid Connect Points without input points, Partition by "@last" and
# Noise added onto an Int attribute.
class_name PointOpsQuirkFixesTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")
const H = preload("res://tests/nodes/support/point_node_harness.gd")
const T := LoomDataScript.DataType

const ReduceNode = preload("res://addons/pcgodot/nodes/reduce.gd")
const GridNode = preload("res://addons/pcgodot/nodes/grid.gd")
const FillNode = preload("res://addons/pcgodot/nodes/grid_fill_bounds.gd")
const FillSettings = preload("res://addons/pcgodot/nodes/grid_fill_bounds_settings.gd")
const ConnectNode = preload("res://addons/pcgodot/nodes/grid_connect_points.gd")
const ConnectSettings = preload("res://addons/pcgodot/nodes/grid_connect_points_settings.gd")
const OffsetsNode = preload("res://addons/pcgodot/nodes/point_offsets.gd")
const OffsetsSettings = preload("res://addons/pcgodot/nodes/point_offsets_settings.gd")
const SelectNode = preload("res://addons/pcgodot/nodes/select_points.gd")
const DistanceNode = preload("res://addons/pcgodot/nodes/distance.gd")
const PartitionNode = preload("res://addons/pcgodot/nodes/partition.gd")
const NoiseNode = preload("res://addons/pcgodot/nodes/noise.gd")

## Three points plus a stream stored with `length` values, bypassing
## registerStream so no length warning is logged while building the input.
func _points_with_stream(stream_name : String, container, data_type : int) -> LoomData.Data:
	var d = H.points([Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(8, 0, 0)])
	d.streams[stream_name] = { "container": container, "name": stream_name, "data_type": data_type }
	return d

func _preview_ctx():
	var ctx = H.make_ctx()
	ctx.preview = true
	return ctx

# --- 1. Reduce: the type error names every accepted type -------------------

func test_reduce_type_error_lists_int() -> void:
	var s := LoomReduceNodeSettings.new()
	s.in_name = "label"
	var r := H.exec(ReduceNode, s, [_points_with_stream("label", PackedStringArray(["a", "b", "c"]), T.String)])
	assert_str(r.err).is_equal("Input label must be a Float, Int or Vector attribute")

# --- 2. Stream lengths: broadcast or a clear error -------------------------

func test_reduce_broadcast_stream() -> void:
	var s := LoomReduceNodeSettings.new()
	s.in_name = "w"
	var r := H.exec(ReduceNode, s, [_points_with_stream("w", PackedFloat32Array([2.5]), T.Float)])
	assert_str(r.err).is_empty()
	var out = H.port(r)
	assert_float(out.findStream("w_min").container[0]).is_equal(2.5)
	assert_float(out.findStream("w_max").container[0]).is_equal(2.5)
	assert_float(out.findStream("w_avg").container[0]).is_equal(2.5)

func test_reduce_wrong_length_stream_errors() -> void:
	var s := LoomReduceNodeSettings.new()
	s.in_name = "w"
	var r := H.exec(ReduceNode, s, [_points_with_stream("w", PackedFloat32Array([1.0, 2.0]), T.Float)])
	assert_str(r.err).is_equal("Input stream w must have 3 values or 1 value (got 2)")
	assert_array(r.bulks).is_empty()

func test_grid_fill_bounds_copies_broadcast_stream() -> void:
	var s := FillSettings.new()
	var r := H.exec(FillNode, s, [_points_with_stream("w", PackedFloat32Array([2.5]), T.Float)])
	assert_str(r.err).is_empty()
	var out = H.port(r)
	assert_int(out.size()).is_equal(3)
	assert_array(Array(out.findStream("w").container)).is_equal([2.5, 2.5, 2.5])

func test_grid_fill_bounds_wrong_length_stream_errors() -> void:
	var s := FillSettings.new()
	var r := H.exec(FillNode, s, [_points_with_stream("w", PackedFloat32Array([1.0, 2.0]), T.Float)])
	assert_str(r.err).is_equal("Input stream w must have 3 values or 1 value (got 2)")
	assert_array(r.bulks).is_empty()

func test_point_offsets_copies_broadcast_stream() -> void:
	var s := OffsetsSettings.new()
	var offsets : Array[Vector3] = [Vector3.ZERO, Vector3.RIGHT]
	s.offsets = offsets
	var r := H.exec(OffsetsNode, s, [_points_with_stream("w", PackedFloat32Array([2.5]), T.Float)])
	assert_str(r.err).is_empty()
	var out = H.port(r)
	assert_int(out.size()).is_equal(6)
	assert_array(Array(out.findStream("w").container)).is_equal([2.5, 2.5, 2.5, 2.5, 2.5, 2.5])

func test_point_offsets_wrong_length_stream_errors() -> void:
	var s := OffsetsSettings.new()
	var r := H.exec(OffsetsNode, s, [_points_with_stream("w", PackedFloat32Array([1.0, 2.0]), T.Float)])
	assert_str(r.err).is_equal("Anchors stream w must have 3 values or 1 value (got 2)")
	assert_array(r.bulks).is_empty()

func test_select_points_broadcast_weight() -> void:
	var s := LoomSelectPointsNodeSettings.new()
	s.ratio = 1.0
	s.weight_name = "w"
	var r := H.exec(SelectNode, s, [_points_with_stream("w", PackedFloat32Array([2.5]), T.Float)])
	assert_str(r.err).is_empty()
	assert_int(H.port(r).size()).is_equal(3)

func test_select_points_wrong_length_weight_errors() -> void:
	var s := LoomSelectPointsNodeSettings.new()
	s.weight_name = "w"
	var r := H.exec(SelectNode, s, [_points_with_stream("w", PackedFloat32Array([1.0, 2.0]), T.Float)])
	assert_str(r.err).is_equal("Weight attribute 'w' must have 3 values or 1 value (got 2)")
	assert_array(r.bulks).is_empty()

# --- 3. Distance: capped fraction, unconnected In --------------------------

func test_distance_is_capped_at_max_distance() -> void:
	var s := LoomDistanceNodeSettings.new()
	s.max_distance = 10.0
	var from = H.points([Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(10, 0, 0), Vector3(40, 0, 0)])
	var r := H.exec(DistanceNode, s, [from, H.points([Vector3.ZERO])])
	assert_str(r.err).is_empty()
	var d : PackedFloat32Array = H.port(r).findStream("distance").container
	assert_float(d[0]).is_equal_approx(0.0, 0.0001)
	assert_float(d[1]).is_equal_approx(0.5, 0.0001)
	assert_float(d[2]).is_equal_approx(1.0, 0.0001)
	assert_float(d[3]).is_equal_approx(1.0, 0.0001)

func test_distance_without_max_is_in_world_units() -> void:
	var s := LoomDistanceNodeSettings.new()
	var r := H.exec(DistanceNode, s, [H.points([Vector3(40, 0, 0)]), H.points([Vector3.ZERO])])
	assert_float(H.port(r).findStream("distance").container[0]).is_equal_approx(40.0, 0.0001)

func test_distance_unconnected_in_errors() -> void:
	var r := H.exec(DistanceNode, LoomDistanceNodeSettings.new(), [null, H.points([Vector3.ZERO])])
	assert_str(r.err).is_equal("Input 'In' not connected")
	assert_array(r.bulks).is_empty()

func test_distance_unconnected_in_is_silent_in_preview() -> void:
	var r := H.exec(DistanceNode, LoomDistanceNodeSettings.new(), [null, H.points([Vector3.ZERO])], _preview_ctx())
	assert_str(r.err).is_empty()
	assert_int(H.port(r).size()).is_equal(0)

func test_distance_connected_empty_in_passes_through() -> void:
	var r := H.exec(DistanceNode, LoomDistanceNodeSettings.new(), [LoomDataScript.Data.new(), H.points([Vector3.ZERO])])
	assert_str(r.err).is_empty()
	assert_int(H.port(r).findStream("distance").container.size()).is_equal(0)

# --- 4. Grid: negative counts ---------------------------------------------

func test_grid_negative_counts_give_no_points() -> void:
	for counts in [Vector3i(-2, 3, 2), Vector3i(-2, -3, 2), Vector3i(-1, -1, -1)]:
		var s := LoomGridNodeSettings.new()
		s.x = counts.x
		s.y = counts.y
		s.z = counts.z
		var r := H.exec(GridNode, s, [])
		assert_str(r.err).is_empty()
		var out = H.port(r)
		assert_int(out.size()).is_equal(0)
		assert_bool(out.hasStream("position")).is_true()
		assert_bool(out.hasStream("seed")).is_true()

# --- 5. Grid Fill Bounds: exact point budget -------------------------------

func test_grid_fill_bounds_budget_is_exact() -> void:
	for budget in [1, 7, 30]:
		var s := FillSettings.new()
		s.use_input_bounds = false
		s.bounds_size = Vector3(10, 1, 10)
		s.max_points = budget
		var r := H.exec(FillNode, s, [])
		assert_int(H.port(r).size()).is_equal(budget)
	var boxes = H.points([Vector3(0, 0, 0), Vector3(20, 0, 0), Vector3(40, 0, 0)])
	var per_box := FillSettings.new()
	per_box.max_points = 2
	assert_int(H.port(H.exec(FillNode, per_box, [boxes])).size()).is_equal(2)

# --- 6. Grid Connect Points: include_input_points --------------------------

func _connect(include : bool, dedup : bool) -> Array:
	var s := ConnectSettings.new()
	s.include_input_points = include
	s.deduplicate_cells = dedup
	var route = H.points([Vector3(0, 0, 0), Vector3(3, 0, 0), Vector3(3, 0, 2), Vector3(3, 4, 2)])
	var r := H.exec(ConnectNode, s, [route])
	assert_str(r.err).is_empty()
	return Array(H.port(r).getVector3Container("position"))

func test_connect_without_input_points_drops_every_input_cell() -> void:
	var expected := [Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 1)]
	assert_array(_connect(false, true)).is_equal(expected)
	assert_array(_connect(false, false)).is_equal(expected)

func test_connect_with_input_points_keeps_every_input_cell() -> void:
	var cells := _connect(true, true)
	for stop in [Vector3(0, 0, 0), Vector3(3, 0, 0), Vector3(3, 0, 2), Vector3(3, 4, 2)]:
		assert_bool(cells.has(stop)).is_true()
	assert_int(cells.size()).is_equal(7)

# --- 7. Partition: "@last" and trace --------------------------------------

func _partition_input() -> LoomData.Data:
	var d = H.points([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 0)])
	d.registerStream("group", PackedInt32Array([7, 9, 7, 9]), T.Int)
	return d

func test_partition_last_uses_the_real_stream_name() -> void:
	var s := LoomPartitionNodeSettings.new()
	assert_str(s.attribute_name).is_equal("@last")
	var r := H.exec(PartitionNode, s, [_partition_input()])
	assert_str(r.err).is_empty()
	assert_int(r.bulks.size()).is_equal(2)
	var first = H.port(r, 0, 0)
	var second = H.port(r, 0, 1)
	assert_int(first.get_data_attr("group")).is_equal(7)
	assert_int(second.get_data_attr("group")).is_equal(9)
	assert_bool(first.data_attrs.has("@last")).is_false()

func test_partition_last_without_streams_errors() -> void:
	var r := H.exec(PartitionNode, LoomPartitionNodeSettings.new(), [LoomDataScript.Data.new()])
	assert_str(r.err).is_equal("Attribute @last not found in input")

func test_partition_trace_does_not_change_groups() -> void:
	var outputs := []
	for trace in [false, true]:
		var s := LoomPartitionNodeSettings.new()
		s.attribute_name = "group"
		s.trace = trace
		var r := H.exec(PartitionNode, s, [_partition_input()])
		var groups := []
		for bulk in r.bulks:
			groups.append([Array(bulk[0].findStream("group").container), bulk[0].get_data_attr("group")])
		outputs.append(groups)
	assert_array(outputs[1]).is_equal(outputs[0])
	assert_array(outputs[0]).is_equal([[[7, 7], 7], [[9, 9], 9]])

# --- 8. Noise: Add onto an Int attribute ----------------------------------

func test_noise_add_onto_int_keeps_int() -> void:
	var s := LoomNoiseNodeSettings.new()
	s.mode = LoomNoiseNodeSettings.eMode.Add
	s.out_name = "level"
	s.noise_amplitude = 10.0
	var levels := PackedInt32Array([100, 200, 300])
	var input := _points_with_stream("level", levels, T.Int)
	var plain := LoomNoiseNodeSettings.new()
	plain.out_name = "n"
	plain.noise_amplitude = 10.0
	var noise : PackedFloat32Array = H.port(H.exec(NoiseNode, plain, [input])).findStream("n").container

	var r := H.exec(NoiseNode, s, [input])
	assert_str(r.err).is_empty()
	var stream = H.port(r).findStream("level")
	assert_int(stream.data_type).is_equal(T.Int)
	assert_bool(stream.container is PackedInt32Array).is_true()
	for i in 3:
		assert_int(stream.container[i]).is_equal(roundi(levels[i] + noise[i]))
