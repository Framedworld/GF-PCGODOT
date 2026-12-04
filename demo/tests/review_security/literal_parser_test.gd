# literal_parser_test.gd
# LoomAttributeOps.parse_constant used to fall back to str_to_var, which builds
# Objects with scripts (code runs on creation) from text that can come from a
# data table. It now reads value literals with its own reader. These tests pin
# that the reader gives exactly what str_to_var gives for every value literal
# (a differential check over many forms) and that object literals are refused.
class_name LoomLiteralParserTest extends GdUnitTestSuite

const Ops = preload("res://addons/pcgodot/attributes/flow_attribute_ops.gd")
const D = LoomData.DataType

const _PAYLOAD := 'Object(RefCounted,"script":Object(GDScript,"script/source":"extends RefCounted\\nfunc _init():\\n\\tEngine.set_meta(&\\"loom_literal_probe\\", true)\\n"))'

func after_test() -> void:
	if Engine.has_meta(&"loom_literal_probe"):
		Engine.remove_meta(&"loom_literal_probe")

static func _numbers() -> Array:
	return ["0", "1", "-1", "42", "-0", "1.5", "-1.5", "1.", "5.", "1e3", "1E3", "1e+3", "1e-3", "-1.5e-2", "1.0e+2",
		"1e", "1e-", "0.1e1.5", "1e400", "-1e400", "1e-400", "9223372036854775807", "9223372036854775808",
		"-9223372036854775809", "3000000000", "-3000000000", "007", "0x10", "1_000", "123456789.123456789",
		"inf", "-inf", "inf_neg", "nan", "-nan", ".5", "-.5", "+3", "--1", "- 1", "e5", "1e20", "-1e20", "0.30000000000000004"]

static func _literals() -> Array:
	var out : Array = []
	out.append_array(_numbers())
	out.append_array(["true", "false", "null", "TRUE", "True", "nil", "true foo", "1 2", "foo", "",
		"\"1,2,3\"", "\"a\\\"b\\n\\t\\\\c\"", "\"\\u00e9\\U01F600\"", "\"\\q\"", "\"unterminated", "&\"name\"", "&x",
		"^\"node/path\"", "'x'", "#ff0000", "#f00", "#ff000080", "#12", "#", "#zz", "#ff0000 ", "#f00\n", "#12 x", "#ff00ff80;c", "#abcdeg", "[1, 2]", "{}", "(1,2)",
		"Vector3(1,2,3) ; comment", "Vector2(1;c\n,2)", "Vector3(1,2,3)x", "Vector3(1,2,3)Vector3", "Vector3 (1,2,3)",
		"Vector3( 1 ,\n2,\t3 )", "Vector3(-0,2,3)", "Vector3(- 1,2,3)", "Vector3(1 2 3)", "Vector3(1,,2)", "Vector3(1,2,)",
		"Vector3()", "Vector3(", "Vector3", "Vector3(true,2,3)", "Vector3(\"1\",2,3)", "Vector3(Vector2(1,2),3)",
		"Vector3(-inf, nan, inf_neg)", "Vector3(1e400, 2, 3)", "Vector2i(1.5, 2)", "Vector2i(-1.5, 2.9)",
		"Vector2i(3000000000, 1)", "Vector3i(-3000000000, 9223372036854775807, 0)", "Vector4i(1,2,3,4)",
		"Vector2i(inf, nan)", "Vector2i(1e20, -1e20)", "Color(1,0,0)", "Color(1,0,0,1)", "Color(0.5, 0.25, 1, 0.75)",
		"Color(\"red\")", "Quaternion(0,0,0,1)", "Quaternion(1,2,3)", "Quat(0, 0.7071, 0, 0.7071)",
		"Quaternion(Vector3(0,1,0), 1)", "Basis(1,2,3,4,5,6,7,8,9)", "Matrix3(1,0,0,0,1,0,0,0,1)",
		"Basis(Vector3(1,0,0),Vector3(0,1,0),Vector3(0,0,1))", "Transform3D(1,2,3,4,5,6,7,8,9,10,11,12)",
		"Transform(1,0,0,0,1,0,0,0,1,4,5,6)", "Transform3D(Basis(1,0,0,0,1,0,0,0,1), Vector3(1,2,3))",
		"Vector4(1, -2.5, 3e2, -4e-1)", "Vector2(-1.25,  +2)", "  Vector2( 3 , 4 )  ", "\n\tVector3(1,2,3)\n"])
	# Every constructor with assorted number forms, and with one argument too many / few.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var nums := _numbers().filter(func(n): return str_to_var("Vector2(%s, 0)" % n) != null)
	for ctor in Ops._LITERAL_CONSTRUCTORS:
		var count : int = Ops._LITERAL_CONSTRUCTORS[ctor]
		for variant in range(12):
			var parts : Array = []
			var n := count + (1 if variant == 10 else (-1 if variant == 11 else 0))
			for i in range(n):
				parts.append(nums[rng.randi_range(0, nums.size() - 1)])
			var sep := ", " if variant % 3 == 0 else (",\n " if variant % 3 == 1 else ",")
			out.append("%s(%s)" % [ctor, sep.join(PackedStringArray(parts))])
	return out

static func _describe(v) -> String:
	return "%s %s" % [type_string(typeof(v)), var_to_str(v)]

func test_reader_matches_str_to_var_for_value_literals() -> void:
	var mismatches : PackedStringArray = []
	var checked := 0
	for text in _literals():
		var expected = str_to_var(text)
		var got = Ops.parse_value_literal(text)
		# Arrays and dictionaries are refused on purpose (they never cast to a
		# point type); every other kind must match exactly.
		if expected is Array or expected is Dictionary:
			assert_object(got).is_null()
			continue
		checked += 1
		if _describe(expected) != _describe(got):
			mismatches.append("%s: str_to_var %s, reader %s" % [text.c_escape(), _describe(expected), _describe(got)])
	assert_int(checked).is_greater(150)
	assert_array(Array(mismatches)).is_empty()

# The previous parse_constant (str_to_var tail), kept here for the differential below.
static func _old_parse_constant(text : String, data_type : int) -> Dictionary:
	var t := text.strip_edges()
	match data_type:
		D.String:
			return { "ok": true, "value": text }
		D.Bool:
			var low := t.to_lower()
			if low in [ "true", "1", "yes", "on" ]:
				return { "ok": true, "value": true }
			if low in [ "false", "0", "no", "off", "" ]:
				return { "ok": true, "value": false }
		D.Int, D.Int64:
			if t.is_valid_int():
				return { "ok": true, "value": t.to_int() }
			if t.is_valid_float():
				return { "ok": true, "value": int( t.to_float() ) }
		D.Float, D.Double:
			if t.is_valid_float():
				return { "ok": true, "value": t.to_float() }
		_:
			var width := Ops.vector_width( data_type )
			if width > 0:
				var parsed = Ops._parse_components( t, width )
				if parsed != null:
					return { "ok": true, "value": Ops._components_to_value( parsed, data_type ) }
	var literal = str_to_var( t ) if t != "" else null
	if literal != null:
		var cast := Ops.cast_value( literal, Ops._variant_type_to_data_type( literal ), data_type, {} )
		if cast.ok:
			return cast
	return { "ok": false }

func test_parse_constant_unchanged_for_every_type() -> void:
	var types := [D.Bool, D.Int, D.Float, D.Vector, D.String, D.Color, D.Quaternion, D.Vector2, D.Vector4,
		D.Transform, D.Int64, D.Double]
	var mismatches : PackedStringArray = []
	var successes := 0
	for text in _literals():
		for data_type in types:
			# A Basis literal read as Vector / Quaternion hits a Basis-to-Transform3D
			# assignment error in cast_value, before and after; skip that pair.
			if (text.begins_with("Basis") or text.begins_with("Matrix3")) and data_type != D.String and data_type != D.Transform:
				continue
			var old := _old_parse_constant(text, data_type)
			var got := Ops.parse_constant(text, data_type)
			var old_desc := _describe(old.value) if old.ok else "fail"
			var got_desc := _describe(got.value) if got.ok else "fail"
			if old.ok:
				successes += 1
			if old_desc != got_desc:
				mismatches.append("%s as %s: old %s, new %s" % [text.c_escape(), Ops.type_label(data_type), old_desc, got_desc])
	assert_int(successes).is_greater(500)
	assert_array(Array(mismatches)).is_empty()

func test_object_literal_is_refused_and_never_runs() -> void:
	for data_type in [D.Bool, D.Vector, D.Color, D.Quaternion, D.Transform, D.Vector4, D.Resource, D.NodeMesh]:
		var parsed := Ops.parse_constant(_PAYLOAD, data_type)
		assert_bool(parsed.ok).is_false()
		var cast := Ops.cast_value(_PAYLOAD, D.String, data_type, {})
		assert_bool(cast.ok).is_false()
	assert_object(Ops.parse_value_literal(_PAYLOAD)).is_null()
	assert_object(Ops.parse_value_literal('Resource("res://icon.svg")')).is_null()
	assert_object(Ops.parse_value_literal('Vector3(1,2,3) ' + _PAYLOAD)).is_not_null()
	assert_bool(Engine.has_meta(&"loom_literal_probe")).is_false()

func test_payload_in_a_string_stream_cast_does_not_run() -> void:
	# The attribute_cast String -> Vector path through cast_value.
	var cast := Ops.cast_value("Vector3(1,2,3)" + _PAYLOAD, D.String, D.Vector, {})
	assert_bool(cast.ok).is_true()
	assert_that(cast.value).is_equal(Vector3(1, 2, 3))
	assert_bool(Engine.has_meta(&"loom_literal_probe")).is_false()
