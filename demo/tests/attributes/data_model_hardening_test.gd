# data_model_hardening_test.gd
# LoomData.Data cases that used to end in an engine script error, a dropped
# stream or a bogus lookup, and now give a usable result or a plain error
# text. Each test names the old outcome.
class_name DataModelHardeningTest extends GdUnitTestSuite

const R = preload("res://tests/nodes/support/reference_compare.gd")

const T := LoomData.DataType

## Runs `fn` and returns [its result, the errors and warnings it logged].
func _logged(fn : Callable) -> Array:
	var logger := R.CaptureLogger.new()
	OS.add_logger(logger)
	var result = fn.call()
	OS.remove_logger(logger)
	R.clear_gdunit_script_errors()
	return [result, logger.messages]

static func _points(count : int) -> LoomData.Data:
	var data := LoomData.Data.new()
	data.addCommonStreams(count)
	return data

# Was: "@last" turned into "@data.level" after the per-data check had already
# run, so it was looked up as component "level" of a stream "@data" and failed
# with "Failed to find stream root @data".
func test_last_resolves_to_a_data_attribute_written_last() -> void:
	var data := _points(3)
	data.registerStream("@data.level", PackedInt32Array([4]))
	var found := _logged(func(): return data.findStream("@last"))
	assert_array(found[1]).is_empty()
	assert_that(found[0]).is_not_null()
	assert_str(found[0].name).is_equal("@data.level")
	assert_int(found[0].data_type).is_equal(T.Int)
	assert_array(found[0].container).is_equal(PackedInt32Array([4]))
	assert_int(data.first("@last", -1)).is_equal(4)

# Was: registerStream("@last", ...) answered "Failed to find stream @data" and
# wrote nothing.
func test_register_to_last_updates_the_data_attribute_written_last() -> void:
	var data := _points(3)
	data.registerStream("@data.level", PackedInt32Array([4]))
	var written := _logged(func(): return data.registerStream("@last", PackedInt32Array([9])))
	assert_that(written[0]).is_null()
	assert_array(written[1]).is_empty()
	assert_int(data.get_data_attr("level")).is_equal(9)
	assert_int(data.numFields()).is_equal(3)

# Was: the gather assigned the untyped Array to an Array[Resource] variable,
# the engine raised a script error and filter() dropped the stream.
func test_filter_keeps_resources_held_in_an_untyped_array() -> void:
	var first := Resource.new()
	var second := Resource.new()
	var data := LoomData.Data.new()
	data.registerStream("res", [first, second, first], T.Resource)
	var filtered := _logged(func(): return data.filter(PackedInt32Array([1, 2])))
	assert_array(filtered[1]).is_empty()
	var out : LoomData.Data = filtered[0]
	assert_bool(out.hasStreamOfType("res", T.Resource)).is_true()
	assert_array(out.streams["res"].container).is_equal([second, first])

# A typed resource stream still comes out typed.
func test_filter_keeps_a_typed_resource_array_typed() -> void:
	var item := Resource.new()
	var data := LoomData.Data.new()
	var container : Array = data.addStream("res", T.Resource)
	container.append(item)
	container.append(null)
	var out := data.filter(PackedInt32Array([0]))
	var picked : Array = out.streams["res"].container
	assert_bool(picked.is_typed()).is_true()
	assert_array(picked).is_equal([item])

# Was: a stream registered (with the usual warning) as Int over a
# PackedFloat32Array made filter() raise a script error and drop it, and made
# cloneStream() raise one and return null.
func test_filter_and_clone_keep_a_stream_whose_storage_is_not_its_declared_type() -> void:
	var data := LoomData.Data.new()
	_logged(func(): return data.registerStream("a", PackedFloat32Array([1, 2, 3]), T.Int))
	var filtered := _logged(func(): return data.filter(PackedInt32Array([2, 0])))
	var out : LoomData.Data = filtered[0]
	assert_bool(out.hasStreamOfType("a", T.Int)).is_true()
	assert_array(out.streams["a"].container).is_equal(PackedFloat32Array([3, 1]))
	# The only message is the warning registering such a stream always gives.
	assert_array(filtered[1]).is_equal(["1:registerStream: 'a' declared Int but the container is a PackedFloat32Array:"])

	var cloned := _logged(func(): return data.cloneStream("a"))
	assert_array(cloned[1]).is_empty()
	assert_array(cloned[0]).is_equal(PackedFloat32Array([1, 2, 3]))
	cloned[0][0] = 50.0
	assert_array(data.streams["a"].container).is_equal(PackedFloat32Array([50, 2, 3]))

# An Array registered under a packed type keeps coming out as that packed type.
func test_filter_and_clone_pack_an_array_registered_under_a_packed_type() -> void:
	var data := LoomData.Data.new()
	_logged(func(): return data.registerStream("a", [1, 2, 3], T.Int))
	var out : LoomData.Data = _logged(func(): return data.filter(PackedInt32Array([2, 0])))[0]
	assert_bool(out.streams["a"].container is PackedInt32Array).is_true()
	assert_array(out.streams["a"].container).is_equal(PackedInt32Array([3, 1]))
	assert_bool(data.cloneStream("a") is PackedInt32Array).is_true()

# Was: writing text into a vector component raised a script error inside the
# loop and reported success (null).
func test_component_write_refuses_values_that_are_not_numbers() -> void:
	var data := _points(2)
	var before : PackedVector3Array = data.getVector3Container("position")
	var written := _logged(func(): return data.registerStream("position.x", PackedStringArray(["a", "b"])))
	assert_str(written[0]).is_equal("Component values must be numbers, not a PackedStringArray")
	assert_array(written[1]).is_empty()
	assert_bool(is_same(data.getVector3Container("position"), before)).is_true()
	assert_array(before).is_equal(PackedVector3Array([Vector3.ZERO, Vector3.ZERO]))

func test_component_write_accepts_every_numeric_container() -> void:
	for values in [PackedFloat32Array([1, 2]), PackedFloat64Array([1, 2]), PackedInt32Array([1, 2]), PackedInt64Array([1, 2]), PackedByteArray([1, 2]), [1, 2.0]]:
		var data := _points(2)
		assert_that(data.registerStream("position.y", values)).is_null()
		assert_array(data.getVector3Container("position")).is_equal(PackedVector3Array([Vector3(0, 1, 0), Vector3(0, 2, 0)]))

# Was: on a Data that already had points, addStream called resize() on the
# null container of an unknown type (script error).
func test_add_stream_of_an_unknown_type_reports_and_returns_null() -> void:
	var data := _points(2)
	var added := _logged(func(): return data.addStream("z", 77))
	assert_that(added[0]).is_null()
	assert_array(added[1]).is_equal([
		"0:newContainerOfType(77) type not supported:",
		"0:registerStream. Can't register a null container with name z:"])
	assert_bool(data.hasStream("z")).is_false()

# value_at reads a component from the parent element; it must agree with the
# component stream findStream builds, for every selector form.
func test_value_at_component_matches_the_component_stream() -> void:
	var data := _points(3)
	var positions : PackedVector3Array = data.getVector3Container("position")
	for i in 3:
		positions[i] = Vector3(i + 0.1, i * 2.5, -i / 3.0)
	data.registerStream("tint", PackedColorArray([Color(0.1, 0.2, 0.3, 0.4), Color(0.5, 0.6, 0.7, 0.8), Color.WHITE]), T.Color)
	data.registerStream("uv", PackedVector2Array([Vector2(1, 2)]), T.Vector2)
	for selector in ["position.x", "position.Y", "position.z", "tint.r", "tint.A", "uv.x", "uv.y", "$Position.Z", "Yaw"]:
		var expected : PackedFloat32Array = data.findStream(selector).container
		for i in 3:
			var want = expected[LoomData.bcast_idx(expected.size(), i)]
			assert_float(data.value_at(selector, i)).override_failure_message("%s[%d]" % [selector, i]).is_equal(want)
		assert_float(data.first(selector)).is_equal(expected[0])
	assert_str(data.value_at("position.x", 3, "none")).is_equal("none")
	assert_str(data.value_at("position.x", -1, "none")).is_equal("none")
	assert_str(_logged(func(): return data.value_at("position.w", 0, "none"))[0]).is_equal("none")
	assert_str(_logged(func(): return data.value_at("uv.z", 0, "none"))[0]).is_equal("none")
