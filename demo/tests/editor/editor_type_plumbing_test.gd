# editor_type_plumbing_test.gd
# WP7 requirement 1: the type mappings in node.gd (port colours, GDScript
# types both ways, runtime values, newStream), graph parameter types
# (LoomGraphParameter, LoomGraphParametersEditor), _coerce_input_data for raw
# Vector2 / Transform3D (and the other extended values), and the slot types and
# colours widgets set from them. Covers every LoomData.DataType value.
class_name EditorTypePlumbingTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")

const EXTENDED := [
	LoomData.DataType.Quaternion, LoomData.DataType.Vector2, LoomData.DataType.Vector4,
	LoomData.DataType.Transform, LoomData.DataType.Int64, LoomData.DataType.Double,
]

## One sample value per DataType (index: DataType value).
static func sample_value(t: int):
	match t:
		LoomData.DataType.Bool: return true
		LoomData.DataType.Int: return 7
		LoomData.DataType.Float: return 0.5
		LoomData.DataType.Vector: return Vector3(1, 2, 3)
		LoomData.DataType.String: return "abc"
		LoomData.DataType.Resource: return Curve.new()
		LoomData.DataType.NodeMesh: return null
		LoomData.DataType.NodePath: return null
		LoomData.DataType.Color: return Color(0.1, 0.2, 0.3, 0.4)
		LoomData.DataType.Quaternion: return Quaternion(Vector3.UP, 0.5)
		LoomData.DataType.Vector2: return Vector2(4, 5)
		LoomData.DataType.Vector4: return Vector4(1, 2, 3, 4)
		LoomData.DataType.Transform: return Transform3D(Basis(Vector3.UP, 0.25), Vector3(1, 2, 3))
		LoomData.DataType.Int64: return 1 << 40
		LoomData.DataType.Double: return 0.1 + 1e-12
	return null

static func all_types() -> Array:
	var out := []
	for key in LoomData.DataType.keys():
		var t : int = LoomData.DataType[key]
		if t != LoomData.DataType.Invalid:
			out.append(t)
	return out


# --- Port colours --------------------------------------------------------------------

func test_every_data_type_has_a_port_colour() -> void:
	for t in all_types():
		assert_bool(LoomNodeBase.FLOW_DATA_TYPE_COLORS.has(t)).override_failure_message("no colour for %s" % LoomData.DataType.keys()[t]).is_true()
		assert_that(LoomNodeBase.getColorForFlowDataType(t)).is_equal(LoomNodeBase.FLOW_DATA_TYPE_COLORS[t])
	assert_that(LoomNodeBase.getColorForFlowDataType(LoomData.DataType.Invalid)).is_equal(LoomNodeBase.FLOW_DEFAULT_PORT_COLOR)


func test_historical_port_colours_are_unchanged() -> void:
	var expected := {
		LoomData.DataType.Bool: Color("ef4444"), LoomData.DataType.Int: Color("c8c8c8"),
		LoomData.DataType.Float: Color("c8c8c8"), LoomData.DataType.Vector: Color("a855f7"),
		LoomData.DataType.Color: Color("eab308"), LoomData.DataType.String: Color("3b82f6"),
		LoomData.DataType.Resource: Color("22c55e"), LoomData.DataType.NodeMesh: Color("22c55e"),
		LoomData.DataType.NodePath: Color("14b8a6"),
	}
	for t in expected:
		assert_that(LoomNodeBase.getColorForFlowDataType(t)).is_equal(expected[t])
	assert_that(LoomNodeBase.FLOW_DEFAULT_PORT_COLOR).is_equal(Color("22d3ee"))


func test_extended_types_have_distinct_colours() -> void:
	var seen := {}
	for t in all_types():
		var c : Color = LoomNodeBase.getColorForFlowDataType(t)
		if EXTENDED.has(t):
			assert_bool(c == LoomNodeBase.FLOW_DEFAULT_PORT_COLOR).override_failure_message("%s uses the default colour" % LoomData.DataType.keys()[t]).is_false()
			assert_bool(seen.has(c)).override_failure_message("%s shares a colour with %s" % [LoomData.DataType.keys()[t], seen.get(c, "")]).is_false()
		seen[c] = LoomData.DataType.keys()[t]


# --- GDScript types ------------------------------------------------------------------

func test_gdscript_type_mappings_round_trip() -> void:
	var pairs := {
		LoomData.DataType.Bool: TYPE_BOOL, LoomData.DataType.Int: TYPE_INT,
		LoomData.DataType.Float: TYPE_FLOAT, LoomData.DataType.String: TYPE_STRING,
		LoomData.DataType.Vector: TYPE_VECTOR3, LoomData.DataType.Color: TYPE_COLOR,
		LoomData.DataType.Quaternion: TYPE_QUATERNION, LoomData.DataType.Vector2: TYPE_VECTOR2,
		LoomData.DataType.Vector4: TYPE_VECTOR4, LoomData.DataType.Transform: TYPE_TRANSFORM3D,
	}
	for t in pairs:
		assert_int(LoomNodeBase.getGdScriptTypeForFlowDataType(t)).is_equal(pairs[t])
		assert_int(LoomNodeBase.getFlowDataTypeFromGdScriptType(pairs[t])).is_equal(t)
	# Int64 / Double share the Variant type of Int / Float.
	assert_int(LoomNodeBase.getGdScriptTypeForFlowDataType(LoomData.DataType.Int64)).is_equal(TYPE_INT)
	assert_int(LoomNodeBase.getGdScriptTypeForFlowDataType(LoomData.DataType.Double)).is_equal(TYPE_FLOAT)
	assert_int(LoomNodeBase.getFlowDataTypeFromGdScriptType(TYPE_INT)).is_equal(LoomData.DataType.Int)
	assert_int(LoomNodeBase.getFlowDataTypeFromGdScriptType(TYPE_FLOAT)).is_equal(LoomData.DataType.Float)
	assert_int(LoomNodeBase.getGdScriptTypeForFlowDataType(LoomData.DataType.Resource)).is_equal(TYPE_NIL)
	assert_int(LoomNodeBase.getFlowDataTypeFromGdScriptType(TYPE_DICTIONARY)).is_equal(LoomData.DataType.Invalid)


func test_flow_data_type_from_runtime_values() -> void:
	for t in all_types():
		var v = sample_value(t)
		if v == null:
			continue
		var expected : int = t
		if t == LoomData.DataType.Int64:
			expected = LoomData.DataType.Int
		elif t == LoomData.DataType.Double:
			expected = LoomData.DataType.Float
		assert_int(LoomNodeBase.getFlowDataTypeFromObject(v)).override_failure_message("value of %s" % LoomData.DataType.keys()[t]).is_equal(expected)
	assert_int(LoomNodeBase.getFlowDataTypeFromObject(Vector2i(1, 2))).is_equal(LoomData.DataType.Vector2)
	assert_int(LoomNodeBase.getFlowDataTypeFromObject({})).is_equal(LoomData.DataType.Invalid)


func test_value_matches_flow_data_type() -> void:
	for t in all_types():
		var v = sample_value(t)
		if v == null:
			continue
		assert_bool(LoomNodeBase.valueMatchesFlowDataType(v, t)).override_failure_message("sample of %s" % LoomData.DataType.keys()[t]).is_true()
	assert_bool(LoomNodeBase.valueMatchesFlowDataType(Vector4(0, 0, 0, 1), LoomData.DataType.Quaternion)).is_true()
	# Historical strictness kept: an int does not match Float, a float not Int.
	assert_bool(LoomNodeBase.valueMatchesFlowDataType(3, LoomData.DataType.Float)).is_false()
	assert_bool(LoomNodeBase.valueMatchesFlowDataType(3.0, LoomData.DataType.Int)).is_false()
	assert_bool(LoomNodeBase.valueMatchesFlowDataType(3.0, LoomData.DataType.Int64)).is_false()
	assert_bool(LoomNodeBase.valueMatchesFlowDataType(Vector3.ONE, LoomData.DataType.Vector2)).is_false()


func test_legacy_mapping_skips_extended_values() -> void:
	# scan_nodes / get_property_from_object_path import with this mapping, so
	# their output for scenes with Vector2 / Transform3D metas does not change.
	for t in EXTENDED:
		var v = sample_value(t)
		var expected := LoomData.DataType.Invalid
		if t == LoomData.DataType.Int64:
			expected = LoomData.DataType.Int
		elif t == LoomData.DataType.Double:
			expected = LoomData.DataType.Float
		assert_int(LoomNodeBase.getLegacyFlowDataTypeFromObject(v)).is_equal(expected)
	assert_int(LoomNodeBase.getLegacyFlowDataTypeFromObject(Color.RED)).is_equal(LoomData.DataType.Color)
	assert_int(LoomNodeBase.getLegacyFlowDataTypeFromObject(Curve.new())).is_equal(LoomData.DataType.Resource)


# --- newStream -----------------------------------------------------------------------

func _element() -> LoomNodeBase:
	var element : LoomNodeBase = load(LoomNodeRegistry.get_node_script_path("add_attribute")).new()
	element.settings = element.getMeta().settings.new()
	return element


func test_new_stream_callable_and_fill_for_every_type() -> void:
	var element := _element()
	for t in all_types():
		if t == LoomData.DataType.NodeMesh or t == LoomData.DataType.NodePath:
			continue
		var v = sample_value(t)
		# The historical Bool branch stores the callable's result as is, so
		# Bool callables return 0 / 1 (unchanged behaviour).
		var produced = 1 if t == LoomData.DataType.Bool else v
		var by_callable = element.newStream(3, "s", func(_i): return produced, t)
		assert_object(by_callable).override_failure_message("callable %s" % LoomData.DataType.keys()[t]).is_not_null()
		var by_fill = element.newStream(3, "s", v, t)
		for stream in [by_callable, by_fill]:
			assert_int(stream.container.size()).is_equal(3)
			assert_bool(LoomData.Data.containerMatchesType(stream.container, t)).override_failure_message("container of %s" % LoomData.DataType.keys()[t]).is_true()
			var stored = stream.container[2]
			match t:
				LoomData.DataType.Bool:
					assert_int(stored).is_equal(1)
				LoomData.DataType.Quaternion:
					assert_bool(LoomData.vec4ToQuat(stored).is_equal_approx(v)).is_true()
				LoomData.DataType.Float:
					assert_float(stored).is_equal_approx(v, 1e-6)
				LoomData.DataType.Double:
					assert_float(stored).is_equal(v)
				_:
					assert_that(stored).is_equal(v)


func test_new_stream_converts_quaternion_and_vector2i() -> void:
	var element := _element()
	var q = element.newStream(2, "q", Quaternion.IDENTITY, LoomData.DataType.Quaternion)
	assert_that(q.container[1]).is_equal(Vector4(0, 0, 0, 1))
	var v2 = element.newStream(2, "v", func(i): return Vector2i(i, i), LoomData.DataType.Vector2)
	assert_that(v2.container[1]).is_equal(Vector2(1, 1))


# --- _coerce_input_data ----------------------------------------------------------------

func test_coerce_accepts_raw_vector2_and_transform3d() -> void:
	var cases := [
		[Vector2(1, 2), LoomData.DataType.Vector2, Vector2(1, 2)],
		[Vector2i(3, 4), LoomData.DataType.Vector2, Vector2(3, 4)],
		[Transform3D(Basis.IDENTITY, Vector3(1, 2, 3)), LoomData.DataType.Transform, Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))],
		[Vector4(1, 2, 3, 4), LoomData.DataType.Vector4, Vector4(1, 2, 3, 4)],
		[Quaternion.IDENTITY, LoomData.DataType.Quaternion, Vector4(0, 0, 0, 1)],
	]
	for c in cases:
		var d = LoomNodeIO._coerce_input_data(c[0], "x")
		assert_object(d).override_failure_message("raw %s" % type_string(typeof(c[0]))).is_not_null()
		var s = d.findStream("x")
		assert_int(s.data_type).is_equal(c[1])
		assert_that(s.container[0]).is_equal(c[2])


func test_coerce_uses_the_parameter_type_when_the_value_feeds_it() -> void:
	var d = LoomNodeIO._coerce_input_data(1 << 40, "x", LoomData.DataType.Int64)
	assert_int(d.findStream("x").data_type).is_equal(LoomData.DataType.Int64)
	assert_int(d.findStream("x").container[0]).is_equal(1 << 40)
	d = LoomNodeIO._coerce_input_data(0.1 + 1e-12, "x", LoomData.DataType.Double)
	assert_int(d.findStream("x").data_type).is_equal(LoomData.DataType.Double)
	assert_float(d.findStream("x").container[0]).is_equal(0.1 + 1e-12)
	d = LoomNodeIO._coerce_input_data(Vector4(0, 0, 0, 1), "x", LoomData.DataType.Quaternion)
	assert_int(d.findStream("x").data_type).is_equal(LoomData.DataType.Quaternion)
	# Unchanged: an int fed into a Float parameter arrives as Int.
	d = LoomNodeIO._coerce_input_data(3, "x", LoomData.DataType.Float)
	assert_int(d.findStream("x").data_type).is_equal(LoomData.DataType.Int)


# --- Graph parameter types ----------------------------------------------------------------

func test_graph_parameter_has_a_value_property_for_every_editor_type() -> void:
	for t in LoomGraphParametersEditor.PARAMETER_TYPES:
		var prop := LoomGraphParameter.value_property_name(t)
		assert_str(prop).override_failure_message("no constant for %s" % LoomData.DataType.keys()[t]).is_not_empty()
		# The inspector plugin shows the property named after the type key.
		assert_str(prop).is_equal("cte_" + LoomData.DataType.keys()[t].to_lower())
		var p := LoomGraphParameter.new()
		assert_bool(prop in p).is_true()
		p.data_type = t
		var v = sample_value(t)
		p.set(prop, v)
		if t == LoomData.DataType.Resource:
			assert_object(p.get_default_value()).is_same(v)
		else:
			assert_that(p.get_default_value()).is_equal(v)
	for t in EXTENDED:
		assert_bool(LoomGraphParametersEditor.PARAMETER_TYPES.has(t)).override_failure_message("%s not offered" % LoomData.DataType.keys()[t]).is_true()
	assert_str(LoomGraphParameter.value_property_name(LoomData.DataType.NodeMesh)).is_empty()
	assert_str(LoomGraphParameter.value_property_name(LoomData.DataType.Invalid)).is_empty()


func test_graph_parameters_editor_type_helpers() -> void:
	var editor := LoomGraphParametersEditor.new()
	var colours := {}
	for t in LoomGraphParametersEditor.PARAMETER_TYPES:
		assert_str(editor._value_property_name(t)).is_equal(LoomGraphParameter.value_property_name(t))
		assert_str(editor._type_label(t)).is_not_empty()
		var c : Color = editor._ue_type_color(t)
		assert_bool(c == Color("7a8494")).override_failure_message("%s has the fallback colour" % LoomData.DataType.keys()[t]).is_false()
		assert_bool(colours.has(c)).override_failure_message("%s shares a colour" % LoomData.DataType.keys()[t]).is_false()
		colours[c] = true
	for t in [LoomData.DataType.Vector, LoomData.DataType.Vector4, LoomData.DataType.Quaternion, LoomData.DataType.Transform]:
		assert_bool(LoomGraphParametersEditor.is_wide_value_type(t)).is_true()
	for t in [LoomData.DataType.Float, LoomData.DataType.Vector2, LoomData.DataType.Int64]:
		assert_bool(LoomGraphParametersEditor.is_wide_value_type(t)).is_false()
	editor.free()


# --- Widget slots ---------------------------------------------------------------------------

## add_attribute exposes its cte_<type> constant as a parameter port; the
## widget types and colours that port from the settings property type.
func test_widget_slots_for_exposed_parameters_of_every_type() -> void:
	var editor : Control = load("res://addons/pcgodot/flow_editor.tscn").instantiate()
	add_child(editor)
	editor.set_process(false)
	editor.clear_graph()
	editor.current_resource = LoomGraphResource.new()
	editor.scanAvailableNodesIfNeeded()
	var widget : LoomNodeWidget = editor.addNodeFromTemplate("add_attribute", "attr")
	widget.show_disconnected_inputs = true
	for t in [LoomData.DataType.Float, LoomData.DataType.Vector] + EXTENDED:
		widget.settings.data_type = t
		widget.onPropChanged("data_type")
		widget.initFromScript()
		var expected_type : int = t
		if t == LoomData.DataType.Int64:
			expected_type = LoomData.DataType.Int
		elif t == LoomData.DataType.Double:
			expected_type = LoomData.DataType.Float
		# Port 0 is the flow input, port 1 the cte_<type> parameter.
		assert_bool(widget.is_slot_enabled_left(1)).override_failure_message("no parameter port for %s" % LoomData.DataType.keys()[t]).is_true()
		assert_int(widget.get_slot_type_left(1)).override_failure_message("slot type for %s" % LoomData.DataType.keys()[t]).is_equal(expected_type)
		assert_that(widget.get_slot_color_left(1)).is_equal(LoomNodeBase.getColorForFlowDataType(expected_type))
	editor.clear_graph()
	remove_child(editor)
	editor.free()
	await get_tree().process_frame


## Hand-drawn wires between typed ports (LoomEditor.canConnect): Int64 and
## Double graph inputs feed int / float setting ports; other types still only
## match themselves.
func test_typed_ports_connect_by_type_family() -> void:
	assert_int(LoomEditor.connection_type_family(LoomData.DataType.Int64)).is_equal(LoomData.DataType.Int)
	assert_int(LoomEditor.connection_type_family(LoomData.DataType.Double)).is_equal(LoomData.DataType.Float)
	for t in [LoomData.DataType.Vector2, LoomData.DataType.Vector4, LoomData.DataType.Quaternion, LoomData.DataType.Transform, LoomData.DataType.Vector]:
		assert_int(LoomEditor.connection_type_family(t)).is_equal(t)
	var editor : Control = load("res://addons/pcgodot/flow_editor.tscn").instantiate()
	add_child(editor)
	editor.set_process(false)
	editor.clear_graph()
	editor.current_resource = LoomGraphResource.new()
	editor.scanAvailableNodesIfNeeded()
	var attr : LoomNodeWidget = editor.addNodeFromTemplate("add_attribute", "attr")
	attr.show_disconnected_inputs = true
	attr.settings.data_type = LoomData.DataType.Int
	attr.initFromScript()
	assert_int(attr.get_input_port_type(1)).is_equal(LoomData.DataType.Int)
	var cases := {
		LoomData.DataType.Int64: true,
		LoomData.DataType.Int: true,
		LoomData.DataType.Double: false,
		LoomData.DataType.Vector2: false,
	}
	var index := 0
	for t in cases:
		index += 1
		var src : LoomNodeWidget = editor.addNodeFromTemplate("input", "in_%d" % index)
		src.settings.name = "p_%d" % index
		src.settings.data_type = t
		src.initFromScript()
		assert_int(src.get_output_port_type(0)).is_equal(t)
		assert_bool(editor.canConnect(src, 0, attr, 1)).override_failure_message("%s into an Int port" % LoomData.DataType.keys()[t]).is_equal(cases[t])
	editor.clear_graph()
	remove_child(editor)
	editor.free()
	await get_tree().process_frame
