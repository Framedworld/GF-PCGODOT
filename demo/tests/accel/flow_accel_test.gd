# flow_accel_test.gd
# LoomAccel: the nearest-point index, the box-overlap index and the sort orders.
# Every behaviour test runs against the GDScript implementation and, when the
# native library is loaded, against the native one too. The last tests require
# the two to agree on randomized inputs, ties included.
class_name LoomAccelTest extends GdUnitTestSuite

func after_test() -> void:
	LoomAccel.force_script = false

## [true] without the native library, [true, false] with it.
func _backends() -> Array:
	return [true, false] if ClassDB.class_exists(&"LoomPointIndex") else [true]

func _v(points: Array) -> PackedVector3Array:
	return PackedVector3Array(points)

# --- nearest point ---------------------------------------------------------------

func test_is_native_follows_the_library_and_the_override() -> void:
	LoomAccel.force_script = false
	assert_bool(LoomAccel.is_native()).is_equal(ClassDB.class_exists(&"LoomPointIndex"))
	LoomAccel.force_script = true
	assert_bool(LoomAccel.is_native()).is_false()

func test_empty_point_index_answers_minus_one() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.point_index()
		assert_int(index.size()).is_equal(0)
		assert_int(index.nearest(Vector3(1, 2, 3))).is_equal(-1)
		assert_array(index.nearest_many(_v([Vector3.ONE, Vector3.ZERO]))).is_equal(PackedInt32Array([-1, -1]))
		index.build(_v([Vector3.ONE]))
		index.build(PackedVector3Array())
		assert_int(index.nearest(Vector3.ZERO)).is_equal(-1)

func test_nearest_point() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.point_index()
		index.build(_v([Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(0, 10, 0), Vector3(0, 0, 10)]))
		assert_int(index.size()).is_equal(4)
		assert_int(index.nearest(Vector3(10, 0, 0))).is_equal(1)
		assert_int(index.nearest(Vector3(1, 0, 0))).is_equal(0)
		assert_int(index.nearest(Vector3(0, 6, 0))).is_equal(2)
		assert_int(index.nearest(Vector3(0, 0, 6))).is_equal(3)
		assert_array(index.nearest_many(_v([Vector3(9, 1, 0), Vector3(-5, -5, -5), Vector3(0, 0, 99)]))) \
			.is_equal(PackedInt32Array([1, 0, 3]))

func test_equally_near_points_resolve_to_the_lowest_index() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var points := PackedVector3Array()
		for i in 200:
			points.append(Vector3(i % 10, 0, i / 10))
		points.append(Vector3(3, 0, 4))	# duplicate of index 43, at index 200
		var index = LoomAccel.point_index()
		index.build(points)
		assert_int(index.nearest(Vector3(3, 0, 4))).is_equal(43)
		# The centre of a cell is equally far from its four corners.
		assert_int(index.nearest(Vector3(2.5, 0, 6.5))).is_equal(62)

# --- box overlap -----------------------------------------------------------------

func test_insert_rejects_mismatched_arrays() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.box_index()
		assert_bool(index.insert(_v([Vector3.ZERO]), PackedVector3Array())).is_false()
		assert_int(index.size()).is_equal(0)
		assert_bool(index.insert(_v([Vector3.ZERO]), _v([Vector3.ONE]))).is_true()
		assert_int(index.size()).is_equal(1)

func test_query_returns_hit_or_missed_stored_boxes() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.box_index()
		index.insert(_v([Vector3(0, 0, 0), Vector3(10, 10, 10), Vector3(-30, 0, 0)]), _v([Vector3(2, 2, 2), Vector3(2, 2, 2), Vector3(1, 1, 1)]))
		var centers := _v([Vector3(0, 0, 0), Vector3(20, 20, 20)])
		var sizes := _v([Vector3(1, 1, 1), Vector3(2, 2, 2)])
		assert_array(index.query(centers, sizes, true)).is_equal(PackedInt32Array([0]))
		assert_array(index.query(centers, sizes, false)).is_equal(PackedInt32Array([1, 2]))
		# Mismatched query arrays test nothing.
		assert_array(index.query(centers, PackedVector3Array(), true)).is_empty()
		assert_array(index.query(centers, PackedVector3Array(), false)).is_equal(PackedInt32Array([0, 1, 2]))

func test_boxes_that_only_touch_overlap() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.box_index()
		index.insert(_v([Vector3(0, 0, 0)]), _v([Vector3(2, 2, 2)]))	# [-1, 1]
		assert_array(index.query(_v([Vector3(2, 0, 0)]), _v([Vector3(2, 2, 2)]), true)).is_equal(PackedInt32Array([0]))
		assert_array(index.query(_v([Vector3(2, 2, 2)]), _v([Vector3(2, 2, 2)]), true)).is_equal(PackedInt32Array([0]))
		assert_array(index.query(_v([Vector3(2.01, 0, 0)]), _v([Vector3(2, 2, 2)]), true)).is_empty()
		# Zero-sized boxes are points.
		assert_array(index.query(_v([Vector3(1, 1, 1)]), _v([Vector3.ZERO]), true)).is_equal(PackedInt32Array([0]))

func test_clear_empties_the_index() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.box_index()
		index.insert(_v([Vector3.ZERO]), _v([Vector3.ONE * 2.0]))
		index.clear()
		assert_int(index.size()).is_equal(0)
		assert_array(index.query(_v([Vector3.ZERO]), _v([Vector3.ONE]), true)).is_empty()

func test_greedy_insert_keeps_the_first_of_each_overlapping_group() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		# Box 1 overlaps box 0 and is rejected. Box 3 overlaps only box 1, which
		# was never stored, so it is kept. Box 4 overlaps box 0.
		var centers := _v([Vector3(0, 0, 0), Vector3(1.6, 0, 0), Vector3(10, 10, 10), Vector3(2.7, 0, 0), Vector3(0.9, 0, 0)])
		var sizes := _v([Vector3(2, 2, 2), Vector3(2, 2, 2), Vector3(2, 2, 2), Vector3(0.5, 0.5, 0.5), Vector3(0.5, 0.5, 0.5)])
		var index = LoomAccel.box_index()
		assert_array(index.greedy_insert(centers, sizes, false)).is_equal(PackedInt32Array([0, 2, 3]))
		assert_int(index.size()).is_equal(3)
		index = LoomAccel.box_index()
		assert_array(index.greedy_insert(centers, sizes, true)).is_equal(PackedInt32Array([1, 4]))
		# A second call tests against what the first one stored.
		assert_array(index.greedy_insert(_v([Vector3(10, 10, 10), Vector3(50, 0, 0)]), _v([Vector3.ONE, Vector3.ONE]), false)) \
			.is_equal(PackedInt32Array([1]))
		assert_int(index.size()).is_equal(4)

func test_huge_and_tiny_boxes_share_an_index() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		var index = LoomAccel.box_index()
		index.insert(_v([Vector3(0, 0, 0), Vector3(500, 0, 0), Vector3(0, 0, 0)]), _v([Vector3(0.01, 0.01, 0.01), Vector3(0.01, 0.01, 0.01), Vector3(4000, 4000, 4000)]))
		assert_array(index.query(_v([Vector3(500, 0, 0)]), _v([Vector3(0.02, 0.02, 0.02)]), true)).is_equal(PackedInt32Array([1, 2]))
		assert_array(index.query(_v([Vector3(0, 0, 0)]), _v([Vector3(1e6, 1e6, 1e6)]), true)).is_equal(PackedInt32Array([0, 1, 2]))
		assert_array(index.query(_v([Vector3(9000, 0, 0)]), _v([Vector3.ONE]), true)).is_empty()

# --- sort orders -----------------------------------------------------------------

func test_sort_order_is_stable_and_puts_nan_last() -> void:
	for script in _backends():
		LoomAccel.force_script = script
		assert_array(LoomAccel.sort_order(PackedFloat32Array([3.5, 1.2, NAN, 1.2, -0.5, NAN]))).is_equal(PackedInt32Array([4, 1, 3, 0, 2, 5]))
		assert_array(LoomAccel.sort_order(PackedInt32Array([10, -5, 20, -5, 0]))).is_equal(PackedInt32Array([1, 3, 4, 0, 2]))
		assert_array(LoomAccel.sort_order(PackedStringArray(["zebra", "apple", "banana", "apple"]))).is_equal(PackedInt32Array([1, 3, 2, 0]))
		assert_array(LoomAccel.sort_order(PackedFloat32Array())).is_empty()
		assert_array(LoomAccel.sort_order([3, 1, 2])).is_empty()	# unsupported container

# --- native and GDScript agree -----------------------------------------------------

func _random_points(rng: RandomNumberGenerator, count: int, span: float, snap: bool) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(count)
	for i in count:
		var p := Vector3(rng.randf_range(-span, span), rng.randf_range(-span, span), rng.randf_range(-span, span))
		points[i] = p.round() if snap else p
	return points

func test_native_and_script_point_indexes_agree() -> void:
	if not ClassDB.class_exists(&"LoomPointIndex"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260
	for trial in 12:
		var snap := trial % 2 == 0
		var points := _random_points(rng, rng.randi_range(1, 1500), 20.0, snap)
		var queries := _random_points(rng, 300, 25.0, snap and trial % 4 == 0)
		LoomAccel.force_script = false
		var native = LoomAccel.point_index()
		native.build(points)
		LoomAccel.force_script = true
		var script = LoomAccel.point_index()
		script.build(points)
		assert_array(script.nearest_many(queries)).is_equal(native.nearest_many(queries))

func test_native_and_script_box_indexes_agree() -> void:
	if not ClassDB.class_exists(&"LoomBoxIndex"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261
	for trial in 12:
		var snap := trial % 2 == 0
		var span := rng.randf_range(4.0, 40.0)
		var centers := _random_points(rng, rng.randi_range(0, 900), span, snap)
		var sizes := PackedVector3Array()
		sizes.resize(centers.size())
		for i in sizes.size():
			var s := Vector3(rng.randf(), rng.randf(), rng.randf()) * (2.0 if trial % 3 else 30.0)
			sizes[i] = s.round() if snap else s
		var q_centers := _random_points(rng, 250, span * 1.2, snap)
		var q_sizes := PackedVector3Array()
		q_sizes.resize(q_centers.size())
		for i in q_sizes.size():
			q_sizes[i] = Vector3(rng.randf(), rng.randf(), rng.randf()) * 3.0
		for flag in [true, false]:
			LoomAccel.force_script = false
			var native = LoomAccel.box_index()
			LoomAccel.force_script = true
			var script = LoomAccel.box_index()
			assert_array(script.greedy_insert(centers, sizes, flag)).is_equal(native.greedy_insert(centers, sizes, flag))
			assert_array(script.query(q_centers, q_sizes, flag)).is_equal(native.query(q_centers, q_sizes, flag))
			assert_bool(script.insert(q_centers, q_sizes)).is_equal(native.insert(q_centers, q_sizes))
			assert_array(script.query(centers, sizes, flag)).is_equal(native.query(centers, sizes, flag))

func test_native_and_script_sort_orders_agree() -> void:
	if not ClassDB.class_exists(&"LoomSort"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20262
	for trial in 30:
		var floats := PackedFloat32Array()
		var ints := PackedInt32Array()
		var strings := PackedStringArray()
		for i in rng.randi_range(0, 300):
			floats.append(NAN if i % 17 == 3 else roundf(rng.randf_range(-6, 6)))
			ints.append(rng.randi_range(-8, 8))
			strings.append(str(rng.randi_range(0, 40)))
		for values in [floats, ints, strings]:
			LoomAccel.force_script = false
			var native := LoomAccel.sort_order(values)
			LoomAccel.force_script = true
			assert_array(LoomAccel.sort_order(values)).is_equal(native)
