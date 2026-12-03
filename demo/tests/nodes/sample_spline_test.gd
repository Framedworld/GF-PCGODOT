# sample_spline_test.gd
class_name SampleSplineTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")
const SampleSplineNode = preload("res://addons/pcgodot/nodes/sample_spline.gd")
const SampleSplineSettings = preload("res://addons/pcgodot/nodes/sample_spline_settings.gd")

func _run_sample_spline(path_3d: Path3D, fill_curve: bool, custom_settings_cb: Callable = Callable()) -> SampleSplineNode:
	var node = SampleSplineNode.new()
	node.name = "sample_spline_test_node"
	node.settings = SampleSplineSettings.new()
	node.settings.fill_curve = fill_curve
	
	if custom_settings_cb.is_valid():
		custom_settings_cb.call(node.settings)
	
	var in_data := LoomDataScript.Data.new()
	var nodes: Array[Node] = [path_3d]
	in_data.registerStream("node", nodes, LoomDataScript.DataType.NodePath)
	
	node.inputs = []
	node.inputs.resize(1)
	node.inputs[0] = in_data
	
	var ctx = LoomDataScript.EvaluationContext.new()
	var dummy_owner = LoomGraphNode3D.new()
	ctx.owner = dummy_owner
	
	node.preExecute(ctx)
	node.execute(ctx)
	
	dummy_owner.free()
	return node

func _get_output_data(node: SampleSplineNode) -> LoomData.Data:
	if node.generated_bulks.is_empty():
		return null
	var bulk = node.generated_bulks[0]
	if bulk.is_empty():
		return null
	return bulk[0]

func test_uniform_path_sampling() -> void:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))
	
	# Uniform sampling at interval 2.0
	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 2.0
		s.adjust_to_borders = true
	)
	assert_str(node.err).is_empty()
	
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	# Godot's baked points generation for a line of length 10 at interval 2.0 may yield 7 points
	assert_int(positions.size()).is_equal(7)
	
	assert_bool(positions[0].is_equal_approx(Vector3(0, 0, 0))).is_true()
	assert_bool(positions[positions.size() - 1].is_equal_approx(Vector3(10, 0, 0))).is_true()
	
	# Verify density and seed streams exist
	assert_object(out.findStream(LoomDataScript.AttrDensity)).is_not_null()
	assert_object(out.findStream(LoomDataScript.AttrSeed)).is_not_null()

	path_3d.free()

func test_uniform_samples_have_unit_scale_and_interval_bounds() -> void:
	# UE parity (the original Flyn report): samples must keep UNIT scale so spawned
	# meshes are placed at their natural size, not stretched to the sample spacing.
	# The spacing/extent lives in bounds instead.
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))

	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 2.0
		s.adjust_to_borders = true
	)
	assert_str(node.err).is_empty()
	var out = _get_output_data(node)
	assert_object(out).is_not_null()

	var sizes = out.getVector3Container(LoomDataScript.AttrSize)
	assert_bool(sizes.size() > 0).is_true()
	for sz in sizes:
		assert_bool(sz.is_equal_approx(Vector3.ONE)).is_true()

	# Bounds carry the spacing extent (~uniform_interval) instead.
	var bmin = out.getVector3Container(LoomDataScript.AttrBoundsMin)
	var bmax = out.getVector3Container(LoomDataScript.AttrBoundsMax)
	assert_int(bmin.size()).is_equal(sizes.size())
	var ext = bmax[0] - bmin[0]
	assert_float(ext.x).is_equal_approx(2.0, 0.001)

	path_3d.free()

func test_legacy_scale_from_extent_writes_size() -> void:
	# Opt-in bridge: with legacy_scale_from_extent on, size returns to the old
	# size-as-scale behavior (= the interval) so existing graphs render as before.
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))

	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 2.0
		s.adjust_to_borders = true
		s.legacy_scale_from_extent = true
	)
	assert_str(node.err).is_empty()
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	var sizes = out.getVector3Container(LoomDataScript.AttrSize)
	assert_bool(sizes.size() > 0).is_true()
	for sz in sizes:
		assert_float(sz.x).is_equal_approx(2.0, 0.001)  # size == interval (old behavior)
	# The bridge reproduces the pre-bounds node exactly: no bounds streams.
	assert_bool(out.hasStream(LoomDataScript.AttrBoundsMin)).is_false()
	path_3d.free()

func test_random_path_sampling() -> void:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))
	
	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Random
		s.num_random_samples = 8
	)
	assert_str(node.err).is_empty()
	
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	assert_int(positions.size()).is_equal(8)
	
	# All points should be on the X axis between 0 and 10
	for p in positions:
		assert_bool(p.x >= 0.0 and p.x <= 10.0).is_true()
		assert_bool(p.y == 0.0).is_true()
		assert_bool(p.z == 0.0).is_true()
		
	path_3d.free()

func test_grid_fill() -> void:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	# Square loop in XZ plane: (0,0) to (4,4)
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 0)) # Closed
	
	var node = _run_sample_spline(path_3d, true, func(s):
		s.fill_mode = SampleSplineSettings.eFillMode.Grid
		s.uniform_interval = 1.0
	)
	assert_str(node.err).is_empty()
	
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	assert_bool(positions.size() > 0).is_true()
	
	# All grid points must lie within the bounds [0, 4] on X and Z
	for p in positions:
		assert_bool(p.x >= -0.1 and p.x <= 4.1).is_true()
		assert_bool(p.z >= -0.1 and p.z <= 4.1).is_true()
		
	path_3d.free()

func test_random_fill() -> void:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 0))
	
	var node = _run_sample_spline(path_3d, true, func(s):
		s.fill_mode = SampleSplineSettings.eFillMode.Random
		s.num_random_samples = 12
	)
	assert_str(node.err).is_empty()
	
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	assert_int(positions.size()).is_equal(12)
	
	for p in positions:
		assert_bool(p.x >= 0.0 and p.x <= 4.0).is_true()
		assert_bool(p.z >= 0.0 and p.z <= 4.0).is_true()
		
	path_3d.free()

func test_poisson_fill() -> void:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 0))
	path_3d.curve.add_point(Vector3(4, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 4))
	path_3d.curve.add_point(Vector3(0, 0, 0))
	
	var node = _run_sample_spline(path_3d, true, func(s):
		s.fill_mode = SampleSplineSettings.eFillMode.Poisson
		s.uniform_interval = 1.5
	)
	assert_str(node.err).is_empty()
	
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	assert_bool(positions.size() > 0).is_true()
	
	# Verify that the points are within the bounds
	for p in positions:
		assert_bool(p.x >= 0.0 and p.x <= 4.0).is_true()
		assert_bool(p.z >= 0.0 and p.z <= 4.0).is_true()
		
	path_3d.free()

# ---------------------------------------------------------------------------
# Input validation. A typed but EMPTY `node` stream is valid (a road with no
# bridges) and yields an empty point set silently; entries that are not live
# Path3D nodes with a Curve3D are skipped with one warning; a missing or
# wrongly typed stream is an error naming the problem. None of these paths
# computes distances, so they do not depend on the native point index.
# ---------------------------------------------------------------------------

func _run_with_input(in_data: LoomData.Data, custom_settings_cb: Callable = Callable()) -> SampleSplineNode:
	var node = SampleSplineNode.new()
	node.name = "sample_spline_test_node"
	node.settings = SampleSplineSettings.new()
	if custom_settings_cb.is_valid():
		custom_settings_cb.call(node.settings)
	node.inputs = [in_data]
	var ctx = LoomDataScript.EvaluationContext.new()
	var dummy_owner = LoomGraphNode3D.new()
	ctx.owner = dummy_owner
	node.preExecute(ctx)
	node.execute(ctx)
	dummy_owner.free()
	return node

func _node_stream_input(entries: Array[Node]) -> LoomData.Data:
	var in_data := LoomDataScript.Data.new()
	in_data.registerStream("node", entries, LoomDataScript.DataType.NodePath)
	return in_data

func _line_path() -> Path3D:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))
	return path_3d

## [warnings, errors] pushed while `fn` runs.
func _log_during(fn: Callable) -> Array:
	var logger := GodotGdErrorMonitor.GdUnitLogger.new(true, false)
	fn.call()
	OS.remove_logger(logger)
	var warnings := PackedStringArray()
	var errors := PackedStringArray()
	for entry in logger.entries():
		if entry._type == ErrorLogEntry.TYPE.PUSH_WARNING:
			warnings.append(entry._message)
		elif entry._type == ErrorLogEntry.TYPE.PUSH_ERROR or entry._type == ErrorLogEntry.TYPE.SCRIPT_ERROR:
			errors.append(entry._message)
	return [warnings, errors]

func _uniform_settings(s) -> void:
	s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
	s.uniform_interval = 2.0
	s.adjust_to_borders = true

func test_empty_node_stream_yields_empty_data_silently() -> void:
	var modes := [
		func(s): _uniform_settings(s),
		func(s):
			s.sampling_mode = SampleSplineSettings.eSamplingMode.Random
			s.num_random_samples = 5,
		func(s):
			s.fill_curve = true
			s.fill_mode = 0,
		func(s):
			s.fill_curve = true
			s.fill_mode = 2
			s.distance_attribute = "dist",
	]
	for cb in modes:
		var empty: Array[Node] = []
		var holder := [null]
		var log := _log_during(func(): holder[0] = _run_with_input(_node_stream_input(empty), cb))
		var node = holder[0]
		assert_str(node.err).is_empty()
		assert_array(log[0]).is_empty()
		assert_array(log[1]).is_empty()
		var out = _get_output_data(node)
		assert_object(out).is_not_null()
		if out != null:
			assert_int(out.size()).is_equal(0)
			for stream_name in [LoomDataScript.AttrPosition, LoomDataScript.AttrRotation, LoomDataScript.AttrSize,
					LoomDataScript.AttrDensity, LoomDataScript.AttrSeed]:
				assert_object(out.findStream(stream_name)).override_failure_message("missing %s" % stream_name).is_not_null()

func test_invalid_node_entries_are_skipped_with_one_warning() -> void:
	var valid := _line_path()
	var reference = _run_sample_spline(valid, false, func(s): _uniform_settings(s))
	var expected: PackedVector3Array = _get_output_data(reference).getVector3Container(LoomDataScript.AttrPosition)

	var freed := Path3D.new()
	freed.curve = Curve3D.new()
	var not_a_path := Node3D.new()
	var no_curve := Path3D.new()
	no_curve.curve = null
	var entries: Array[Node] = [null, valid, freed, not_a_path, no_curve]
	# Freed after the stream was built, as when a scene node goes away between
	# gathering and sampling.
	freed.free()
	var holder := [null]
	var log := _log_during(func(): holder[0] = _run_with_input(_node_stream_input(entries), func(s): _uniform_settings(s)))
	var node = holder[0]
	assert_str(node.err).is_empty()
	assert_array(log[1]).is_empty()
	assert_int(log[0].size()).is_equal(1)
	if log[0].size() == 1:
		assert_str(log[0][0]).contains("skipped 4")
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	if out != null:
		assert_array(out.getVector3Container(LoomDataScript.AttrPosition)).is_equal(expected)
	not_a_path.free()
	no_curve.free()
	valid.free()

func test_only_invalid_entries_yield_empty_data() -> void:
	var not_a_path := Node3D.new()
	var entries: Array[Node] = [not_a_path]
	var holder := [null]
	var log := _log_during(func(): holder[0] = _run_with_input(_node_stream_input(entries), func(s): _uniform_settings(s)))
	var node = holder[0]
	assert_str(node.err).is_empty()
	assert_int(log[0].size()).is_equal(1)
	var out = _get_output_data(node)
	assert_object(out).is_not_null()
	if out != null:
		assert_int(out.size()).is_equal(0)
	not_a_path.free()

func test_missing_node_stream_errors() -> void:
	var in_data := LoomDataScript.Data.new()
	in_data.registerStream(LoomDataScript.AttrPosition, PackedVector3Array([Vector3.ZERO]), LoomDataScript.DataType.Vector)
	var node = _run_with_input(in_data)
	assert_str(node.err).contains("Input has no 'node' stream")

func test_wrong_node_stream_type_errors() -> void:
	var mi := MeshInstance3D.new()
	var in_data := LoomDataScript.Data.new()
	var meshes: Array[Node] = [mi]
	in_data.registerStream("node", meshes, LoomDataScript.DataType.NodeMesh)
	var node = _run_with_input(in_data)
	assert_str(node.err).contains("'node' stream must be NodePath/Node typed (got NodeMesh)")
	mi.free()


func test_legacy_scale_from_extent_writes_no_bounds_streams() -> void:
	# The legacy bridge must reproduce the pre-bounds node byte for byte: extent
	# in `size`, and NO bounds_min/bounds_max at all. Writing bounds under the
	# flag leaked ±extent boxes into downstream point_offsets/difference and
	# removed road poles in a production graph.
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	path_3d.curve.add_point(Vector3(0, 0, 0))
	path_3d.curve.add_point(Vector3(10, 0, 0))
	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 2.0
		s.adjust_to_borders = true
		s.legacy_scale_from_extent = true
	)
	assert_str(node.err).is_empty()
	var out = _get_output_data(node)
	assert_bool(out.hasStream(LoomDataScript.AttrBoundsMin)).is_false()
	assert_bool(out.hasStream(LoomDataScript.AttrBoundsMax)).is_false()
	var sizes = out.getVector3Container(LoomDataScript.AttrSize)
	assert_bool(sizes[0] != Vector3.ONE).is_true()
	path_3d.free()

	# Default (bridge off): unit scale and bounds present.
	var path_b = Path3D.new()
	path_b.curve = Curve3D.new()
	path_b.curve.add_point(Vector3(0, 0, 0))
	path_b.curve.add_point(Vector3(10, 0, 0))
	var node_b = _run_sample_spline(path_b, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 2.0
		s.adjust_to_borders = true
	)
	var out_b = _get_output_data(node_b)
	assert_bool(out_b.hasStream(LoomDataScript.AttrBoundsMin)).is_true()
	assert_bool(out_b.getVector3Container(LoomDataScript.AttrSize)[0].is_equal_approx(Vector3.ONE)).is_true()
	path_b.free()

# ---------------------------------------------------------------------------
# Behaviour fixes

func _closed_path(corners: Array) -> Path3D:
	var path_3d = Path3D.new()
	path_3d.curve = Curve3D.new()
	for corner in corners:
		path_3d.curve.add_point(corner)
	path_3d.curve.add_point(corners[0])
	return path_3d

func _square_path(side: float) -> Path3D:
	return _closed_path([Vector3(0, 0, 0), Vector3(side, 0, 0), Vector3(side, 0, side), Vector3(0, 0, side)])

func test_fill_distance_is_measured_to_the_points_own_spline() -> void:
	var near = _square_path(4.0)
	var far = _square_path(4.0)
	far.position = Vector3(100, 0, 0)
	var entries: Array[Node] = [near, far]
	var node = _run_with_input(_node_stream_input(entries), func(s):
		s.fill_curve = true
		s.fill_mode = SampleSplineSettings.eFillMode.Grid
		s.uniform_interval = 1.0
		s.distance_attribute = "distance"
	)
	assert_str(node.err).is_empty()
	var out = _get_output_data(node)
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	var distances: PackedFloat32Array = out.findStream("distance").container
	assert_int(distances.size()).is_equal(positions.size())
	var near_points := 0
	for i in positions.size():
		if positions[i].x < 50.0:
			near_points += 1
		# No point of a 4 x 4 square is further than 2 from its outline.
		assert_float(distances[i]).is_less(2.5)
	assert_int(near_points).is_greater(0)
	assert_int(positions.size() - near_points).is_greater(0)
	near.free()
	far.free()

func test_grid_fill_counts_a_crossing_at_the_origin() -> void:
	# The grid line z = 0 enters this outline exactly at the origin.
	var path_3d = _closed_path([Vector3(0, 0, -1.9), Vector3(4, 0, -1.9), Vector3(4, 0, 3), Vector3(0, 0, 3)])
	var node = _run_sample_spline(path_3d, true, func(s):
		s.fill_mode = SampleSplineSettings.eFillMode.Grid
		s.uniform_interval = 0.5
		s.distance_attribute = ""
	)
	assert_str(node.err).is_empty()
	var on_line := 0
	for p in _get_output_data(node).getVector3Container(LoomDataScript.AttrPosition):
		if absf(p.z) < 0.01:
			on_line += 1
	assert_int(on_line).is_greater(0)
	path_3d.free()

func test_curve_without_points_is_skipped_and_others_still_sample() -> void:
	var empty = Path3D.new()
	empty.curve = Curve3D.new()
	var single = Path3D.new()
	single.curve = Curve3D.new()
	single.curve.add_point(Vector3(1, 2, 3))
	var line = _line_path()
	var square = _square_path(4.0)
	var modes := [
		func(s): _uniform_settings(s),
		func(s):
			s.sampling_mode = SampleSplineSettings.eSamplingMode.Random
			s.num_random_samples = 5,
		func(s):
			s.fill_curve = true,
		func(s):
			s.fill_curve = true
			s.fill_mode = SampleSplineSettings.eFillMode.Poisson,
	]
	for mode in modes:
		var mixed: Array[Node] = [empty, single, square]
		var only_empty: Array[Node] = [empty, single]
		var results := []
		var logged := _log_during(func():
			results.append(_run_with_input(_node_stream_input(mixed), mode))
		)
		# Neither a script error nor a node error while a usable spline is there.
		assert_array(logged[1]).is_empty()
		assert_str(results[0].err).is_empty()
		assert_int(_get_output_data(results[0]).size()).is_greater(0)
		logged = _log_during(func():
			results.append(_run_with_input(_node_stream_input(only_empty), mode))
		)
		# The node error is the only thing logged.
		for message in logged[1]:
			assert_str(message).contains("no curve with at least two points")
		assert_str(results[1].err).contains("no curve with at least two points")
		assert_int(_get_output_data(results[1]).size()).is_equal(0)
	square.free()
	var node = _run_with_input(_node_stream_input([empty, line] as Array[Node]), func(s): _uniform_settings(s))
	assert_int(_get_output_data(node).size()).is_equal(7)
	empty.free()
	single.free()
	line.free()

func test_path_in_the_tree_is_sampled_at_its_global_transform() -> void:
	var parent := Node3D.new()
	parent.position = Vector3(0, 0, 50)
	add_child(parent)
	var path_3d = _line_path()
	path_3d.position = Vector3(0, 3, 0)
	parent.add_child(path_3d)
	var node = _run_sample_spline(path_3d, false, func(s): _uniform_settings(s))
	assert_str(node.err).is_empty()
	var positions = _get_output_data(node).getVector3Container(LoomDataScript.AttrPosition)
	assert_bool(positions[0].is_equal_approx(Vector3(0, 3, 50))).is_true()
	assert_bool(positions[positions.size() - 1].is_equal_approx(Vector3(10, 3, 50))).is_true()
	# Outside the tree only the path's own transform is known.
	parent.remove_child(path_3d)
	var detached = _run_sample_spline(path_3d, false, func(s): _uniform_settings(s))
	assert_bool(_get_output_data(detached).getVector3Container(LoomDataScript.AttrPosition)[0].is_equal_approx(Vector3(0, 3, 0))).is_true()
	path_3d.free()
	parent.free()

func test_two_samples_give_one_segment_centre() -> void:
	var path_3d = _line_path()
	var node = _run_sample_spline(path_3d, false, func(s):
		s.sampling_mode = SampleSplineSettings.eSamplingMode.Uniform
		s.uniform_interval = 10.0
		s.adjust_to_borders = false
		s.sample_segments_centers = true
		s.legacy_scale_from_extent = true
	)
	assert_str(node.err).is_empty()
	var out = _get_output_data(node)
	var positions = out.getVector3Container(LoomDataScript.AttrPosition)
	assert_int(positions.size()).is_equal(1)
	assert_bool(positions[0].is_equal_approx(Vector3(5, 0, 0))).is_true()
	assert_float(out.getVector3Container(LoomDataScript.AttrSize)[0].z).is_equal_approx(10.0, 0.001)
	path_3d.free()
