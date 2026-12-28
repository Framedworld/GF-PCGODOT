@tool
extends LoomNodeBase

## Splits the points of input A in two sets by comparing an attribute against a
## second attribute or a constant.

func _init():
	meta_node = {
		"title" : "Filter",
		"settings" : LoomFilterNodeSettings,
		"ins" : [{ "label": "In A" }, { "label": "In B" }], 
		"outs" : [{ "label" : "True" }, { "label" : "False" }],
		"hide_inputs" : true,
		"aliases" : ["Filter Attribute Elements"],
		"category" : "Filter",
		"tooltip" : "Filter inputs based on some condition.\nThis node splits the input stream in two substreams.",
	}


const _RAGGED_STREAM := "Stream %s has %d values, but %d points are filtered (one value per point or a single value is needed)"


func _is_numeric_stream_type(data_type : LoomData.DataType) -> bool:
	return data_type == LoomData.DataType.Float \
		or data_type == LoomData.DataType.Int \
		or data_type == LoomData.DataType.Bool \
		or data_type == LoomData.DataType.Int64 \
		or data_type == LoomData.DataType.Double


func _numeric_as_float(value) -> float:
	if value is bool:
		return 1.0 if value else 0.0
	return float(value)


func _is_numeric(value) -> bool:
	return value is int or value is float or value is bool


func _passes_numeric_condition(value_a, value_b, condition : int, threshold : float) -> bool:
	# Two integers (Int / Int64) compare exactly: going through float would
	# lose Int64 bits above 2^53. Identical results for 32-bit values.
	if value_a is int and value_b is int and condition >= LoomFilterNodeSettings.eCondition.Equal and condition <= LoomFilterNodeSettings.eCondition.LessOrEqual:
		match condition:
			LoomFilterNodeSettings.eCondition.Equal:
				return value_a == value_b
			LoomFilterNodeSettings.eCondition.NotEqual:
				return value_a != value_b
			LoomFilterNodeSettings.eCondition.Greater:
				return value_a > value_b
			LoomFilterNodeSettings.eCondition.GreaterOrEqual:
				return value_a >= value_b
			LoomFilterNodeSettings.eCondition.Less:
				return value_a < value_b
			LoomFilterNodeSettings.eCondition.LessOrEqual:
				return value_a <= value_b
	match condition:
		LoomFilterNodeSettings.eCondition.Equal:
			# Coerce across numeric types so 1 (int) == 1.0 (float) and true == 1.0.
			if _is_numeric(value_a) and _is_numeric(value_b):
				return _numeric_as_float(value_a) == _numeric_as_float(value_b)
			return value_a == value_b
		LoomFilterNodeSettings.eCondition.NotEqual:
			if _is_numeric(value_a) and _is_numeric(value_b):
				return _numeric_as_float(value_a) != _numeric_as_float(value_b)
			return value_a != value_b
		LoomFilterNodeSettings.eCondition.Greater:
			return _numeric_as_float(value_a) > _numeric_as_float(value_b)
		LoomFilterNodeSettings.eCondition.GreaterOrEqual:
			return _numeric_as_float(value_a) >= _numeric_as_float(value_b)
		LoomFilterNodeSettings.eCondition.Less:
			return _numeric_as_float(value_a) < _numeric_as_float(value_b)
		LoomFilterNodeSettings.eCondition.LessOrEqual:
			return _numeric_as_float(value_a) <= _numeric_as_float(value_b)
		LoomFilterNodeSettings.eCondition.AlmostEqual:
			return absf(_numeric_as_float(value_a) - _numeric_as_float(value_b)) < threshold
		LoomFilterNodeSettings.eCondition.LogicalAND:
			return bool(value_a) and bool(value_b)
		LoomFilterNodeSettings.eCondition.LogicalOR:
			return bool(value_a) or bool(value_b)
		LoomFilterNodeSettings.eCondition.LogicalXOR:
			return bool(value_a) != bool(value_b)
	return false


## The first `count` values of a Float, Int, Bool or Double container as
## doubles, or an empty array when the container has another type, does not
## match its declared type or is shorter than `count`. Every value converts
## exactly (Int is 32-bit), so _passes_numeric_condition on the doubles gives
## the same answer as on the original values; Int64 is left out because it
## can exceed 2^53.
static func _as_float64(container, data_type : int, count : int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if count <= 0 or container == null or container.size() < count:
		return out
	match data_type:
		LoomData.DataType.Float:
			if not (container is PackedFloat32Array):
				return out
			var c : PackedFloat32Array = container
			out.resize(count)
			for i in count:
				out[i] = c[i]
		LoomData.DataType.Int:
			if not (container is PackedInt32Array):
				return out
			var c : PackedInt32Array = container
			out.resize(count)
			for i in count:
				out[i] = c[i]
		LoomData.DataType.Bool:
			if not (container is PackedByteArray):
				return out
			var c : PackedByteArray = container
			out.resize(count)
			for i in count:
				out[i] = c[i]
		LoomData.DataType.Double:
			if not (container is PackedFloat64Array):
				return out
			out = container.slice(0, count)
	return out


## _passes_numeric_condition for every point, on doubles, one typed loop per
## condition (a call per point cost about 1.5 us).
static func _split_float64(a : PackedFloat64Array, b : PackedFloat64Array, count : int, condition : int, threshold : float, inside : PackedInt32Array, outside : PackedInt32Array) -> void:
	match condition:
		LoomFilterNodeSettings.eCondition.Equal:
			for i in count:
				if a[i] == b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.NotEqual:
			for i in count:
				if a[i] != b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.Greater:
			for i in count:
				if a[i] > b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.GreaterOrEqual:
			for i in count:
				if a[i] >= b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.Less:
			for i in count:
				if a[i] < b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.LessOrEqual:
			for i in count:
				if a[i] <= b[i]: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.AlmostEqual:
			for i in count:
				if absf(a[i] - b[i]) < threshold: inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.LogicalAND:
			for i in count:
				if bool(a[i]) and bool(b[i]): inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.LogicalOR:
			for i in count:
				if bool(a[i]) or bool(b[i]): inside.append(i)
				else: outside.append(i)
		LoomFilterNodeSettings.eCondition.LogicalXOR:
			for i in count:
				if bool(a[i]) != bool(b[i]): inside.append(i)
				else: outside.append(i)
		_:
			for i in count:
				outside.append(i)


## `container` as doubles, one per point: _as_float64, except that a single
## value is repeated for every point. Empty when the values cannot be read as
## doubles exactly.
static func _per_point_float64(container, data_type : int, count : int) -> PackedFloat64Array:
	if container == null or container.size() != 1 or count <= 1:
		return _as_float64(container, data_type, count)
	var single := _as_float64(container, data_type, 1)
	if single.is_empty():
		return single
	var spread := PackedFloat64Array()
	spread.resize(count)
	spread.fill(single[0])
	return spread


## The number `text` spells when operand B is given as a literal ("2.5", "true",
## "false"), or null when it is not one.
static func _literal_operand(text : String) -> Variant:
	if text.is_valid_float():
		return text.to_float()
	match text.to_lower():
		"true":
			return 1.0
		"false":
			return 0.0
	return null


## Stops the node because of `message`. The owner-less editor preview stays
## quiet instead and emits one empty Data on both outputs.
func _give_up(ctx : LoomData.EvaluationContext, message : String) -> void:
	if not is_ownerless_preview(ctx):
		setError(message)
		return
	var nothing := LoomData.Data.new()
	set_output(0, nothing)
	set_output(1, nothing)


## True when `stream` can be read for `count` points: one value per point, or a
## single value shared by all of them.
static func _covers(stream, count : int) -> bool:
	var held : int = stream.container.size()
	return held == 1 or held >= count


## Resolves operand B for `count` points of A: the In B stream, or the literal
## the name spells. Returns null after giving up.
func _operand_b(ctx : LoomData.EvaluationContext, count : int) -> Variant:
	var b_name : String = settings.in_nameB
	var in_b = get_optional_input(1)
	var b_points : int = count
	var operand = null
	if in_b:
		b_points = in_b.size()
		operand = in_b.findStream(b_name)
	if operand == null:
		var literal = _literal_operand(b_name)
		if literal == null:
			_give_up(ctx, "Input B %s not found, and can't be interpreted as a constant number (Op:%d)" % [b_name, settings.condition])
			return null
		operand = { "data_type": LoomData.DataType.Float, "container": PackedFloat32Array([literal]), "name": "Constant %s" % b_name }
	if b_points == count:
		return operand
	if b_points != 1:
		_give_up(ctx, "Num elements from A and B do not match (%d vs %d)" % [count, b_points])
		return null
	# A one-point B applies its first value to every point of A.
	return { "data_type": operand.data_type, "container": operand.container.slice(0, 1), "name": operand.name }


## In B is needed unless the condition ignores it or B is a literal.
func is_input_required( port : int ) -> bool:
	if port == 1:
		return settings.condition != LoomFilterNodeSettings.eCondition.IsNull and _literal_operand( settings.in_nameB ) == null
	return super.is_input_required( port )

func execute( ctx : LoomData.EvaluationContext ):
	var in_a : LoomData.Data = require_input(0, ctx, "Input A")
	if in_a == null:
		return
	var count : int = in_a.size()
	if count == 0:
		set_output(0, in_a)
		set_output(1, in_a.duplicate())
		return
	var operand_a = in_a.findStream(settings.in_nameA)
	if operand_a == null:
		_give_up(ctx, "Input A stream %s not found" % [settings.in_nameA])
		return

	var condition : int = settings.condition
	var passing := PackedInt32Array()
	var failing := PackedInt32Array()
	var values_a = operand_a.container

	if condition == LoomFilterNodeSettings.eCondition.IsNull:
		if not _covers(operand_a, count):
			_give_up(ctx, _RAGGED_STREAM % [settings.in_nameA, values_a.size(), count])
			return
		var shared_a : bool = values_a.size() == 1
		for i in count:
			if not values_a[0 if shared_a else i]:
				passing.append(i)
			else:
				failing.append(i)
	else:
		var operand_b = _operand_b(ctx, count)
		if operand_b == null:
			return
		if not (_is_numeric_stream_type(operand_a.data_type) and _is_numeric_stream_type(operand_b.data_type)):
			_give_up(ctx, "Input A and B must have int/float type")
			return
		if not _covers(operand_a, count):
			_give_up(ctx, _RAGGED_STREAM % [settings.in_nameA, values_a.size(), count])
			return
		if not _covers(operand_b, count):
			_give_up(ctx, _RAGGED_STREAM % [settings.in_nameB, operand_b.container.size(), count])
			return
		var values_b = operand_b.container
		var threshold : float = getSettingValue(ctx, "threshold")
		var doubles_a := _per_point_float64(values_a, operand_a.data_type, count)
		var doubles_b := _per_point_float64(values_b, operand_b.data_type, count)
		if not doubles_a.is_empty() and not doubles_b.is_empty():
			_split_float64(doubles_a, doubles_b, count, condition, threshold, passing, failing)
		else:
			# Int64 values (and containers that do not match their declared
			# type) are compared one by one, on the values themselves.
			var shared_a : bool = values_a.size() == 1
			var shared_b : bool = values_b.size() == 1
			for i in count:
				if _passes_numeric_condition(values_a[0 if shared_a else i], values_b[0 if shared_b else i], condition, threshold):
					passing.append(i)
				else:
					failing.append(i)

	set_output(0, in_a.filter(passing))
	set_output(1, in_a.filter(failing))
