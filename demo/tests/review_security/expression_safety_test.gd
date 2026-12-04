# expression_safety_test.gd
# The Expression node runs text that can arrive with a pasted or downloaded
# graph. It must refuse global functions that make or reach Objects
# (str_to_var, instance_from_id, ...) and never hand Object values to the
# expression, while every ordinary math expression keeps working.
class_name LoomExpressionSafetyTest extends GdUnitTestSuite

const H = preload("res://tests/nodes/support/point_node_harness.gd")
const ExpressionNode = preload("res://addons/pcgodot/nodes/expression.gd")
const T = LoomData.DataType

func after_test() -> void:
	if Engine.has_meta(&"loom_expression_probe"):
		Engine.remove_meta(&"loom_expression_probe")

static func _settings(expression : String, args : Dictionary = {}) -> LoomExpressionNodeSettings:
	var s := LoomExpressionNodeSettings.new()
	s.expression = expression
	s.out_name = "r"
	s.args = args
	return s

static func _data() -> LoomData.Data:
	var d := LoomData.Data.new()
	d.addCommonStreams(2)
	d.registerStream("density", PackedFloat32Array([0.25, 0.5]), T.Float)
	return d

func test_dangerous_globals_are_refused() -> void:
	var payload := 'str_to_var("Object(RefCounted,\\"script\\":Object(GDScript,\\"script/source\\":\\"extends RefCounted\\\\nfunc _init():\\\\n\\\\tEngine.set_meta(&\\\\\\"loom_expression_probe\\\\\\", true)\\\\n\\"))") != null'
	var r := H.exec(ExpressionNode, _settings(payload), [_data()])
	assert_str(r.err).contains("Function 'str_to_var' can't be used")
	assert_bool(Engine.has_meta(&"loom_expression_probe")).is_false()
	for call in ["bytes_to_var_with_objects(PackedByteArray())", "bytes_to_var(PackedByteArray())",
			"instance_from_id(1)", "weakref(null)", "Object()", "Callable()", "Signal()", "RID()",
			"is_instance_valid(null)", "rid_from_int64(1)", "load(\"res://icon.svg\")", "get_tree ()"]:
		var name : String = call.substr(0, call.find("(")).strip_edges()
		var rr := H.exec(ExpressionNode, _settings("1 if %s else 2" % call), [_data()])
		assert_str(rr.err).override_failure_message(call).contains("Function '%s' can't be used" % name)
		assert_int(rr.bulks.size()).is_equal(0)

func test_ordinary_expressions_still_run() -> void:
	for expression in ["sin(density) * 3.0", "clamp(density, 0.0, 1.0)", "Vector3(1, 2, 3).length()",
			"str(Index) + \"_x\"", "\"abc\".to_upper().length()", "max(Index, 1) if (Index > 0) else min(1, 2)",
			"not (Index == 1)", "lerp(0.0, 10.0, density)", "PackedFloat32Array([1, 2])[1]", "hash(position)",
			"Transform3D(Basis(), position).origin.x", "{\"a\": 1}.a + Index", "\"str_to_var(x)\".length()",
			"position.snapped(Vector3(1, 1, 1)).x", "randi_range(1, 1)", "1e3 + 0x1f", "Color(1, 0, 0, 1).r"]:
		var r := H.exec(ExpressionNode, _settings(expression), [_data()])
		assert_str(r.err).override_failure_message(expression + ": " + r.err).is_empty()
		assert_int(r.bulks.size()).is_equal(1)

func test_object_streams_are_not_bound() -> void:
	var d := _data()
	var holder := Node3D.new()
	holder.name = "holder"
	var nodes : Array = LoomData.Data.newContainerOfType(T.NodeMesh)
	nodes.append(holder)
	nodes.append(holder)
	d.registerStream("node", nodes, T.NodeMesh)
	var r := H.exec(ExpressionNode, _settings("node.get_child_count()"), [d])
	assert_str(r.err).contains("Attribute 'node' holds objects (NodeMesh)")
	r = H.exec(ExpressionNode, _settings("node.name"), [d])
	assert_str(r.err).contains("Attribute 'node' holds objects")
	# A name that merely contains the stream name does not trip the check.
	d.registerStream("node_scale", PackedFloat32Array([2.0, 3.0]), T.Float)
	r = H.exec(ExpressionNode, _settings("node_scale * 2.0"), [d])
	assert_str(r.err).is_empty()
	holder.free()

func test_object_arguments_are_not_bound() -> void:
	var res := Resource.new()
	var r := H.exec(ExpressionNode, _settings("thing.get_path()", { "thing": res }), [_data()])
	assert_str(r.err).contains("Argument 'thing' holds an object")
	r = H.exec(ExpressionNode, _settings("items[0]", { "items": [res] }), [_data()])
	assert_str(r.err).contains("Argument 'items' holds an object")
	# An unused object argument is bound as null and does not stop the node.
	r = H.exec(ExpressionNode, _settings("density * 2.0", { "thing": res }), [_data()])
	assert_str(r.err).is_empty()

func test_calls_glued_to_numbers_are_seen() -> void:
	for text in ["1str_to_var(\"x\")", "1estr_to_var(\"x\")", "0xfstr_to_var(\"x\")", "1 str_to_var(\"x\")", "1.5.str_to_var(1)"]:
		var scan := ExpressionNode.scan_expression(text)
		if text.begins_with("1.5."):
			# A method name after a '.' is not a global call.
			assert_str(scan.error).is_empty()
		else:
			assert_str(scan.error).override_failure_message(text).contains("Function 'str_to_var'")

func test_scan_reports_identifiers() -> void:
	var scan := ExpressionNode.scan_expression("a.b + c(1) + \"d e\" + f [0] + g.h(2) + 2e5")
	assert_str(scan.error).contains("Function 'c'")
	scan = ExpressionNode.scan_expression("a.b + sin(1) + \"d e\" + f [0] + g.h(2) + 2e5")
	assert_str(scan.error).is_empty()
	assert_array(scan.identifiers.keys()).contains_exactly_in_any_order(["a", "f", "g"])
