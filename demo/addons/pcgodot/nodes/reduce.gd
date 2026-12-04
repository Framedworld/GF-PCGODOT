@tool
extends LoomNodeBase
## Collapses one numeric attribute into three single-value attributes: its
## smallest value, its largest value and its mean. The output has no points,
## only those three values, named `<prefix>_min`, `<prefix>_max`, `<prefix>_avg`.

func _init():
	meta_node = {
		"title" : "Reduce",
		"settings" : LoomReduceNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Attribute Reduce"],
		"category" : "Metadata",
		"tooltip" : "Summarises an attribute as its minimum, maximum and average.\nWorks on Float, Int and Vector attributes.\nWhen the input has no points the output carries no attributes at all.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var attribute : String = settings.in_name
	if attribute.is_empty():
		setError("Input attribute not set")
		return
	var source : LoomData.Data = require_input(0, ctx)
	if source == null:
		return
	var stream = source.findStream(attribute)
	if stream == null:
		setError("Input %s not found" % [attribute])
		return
	var kind : int = stream.data_type
	if kind != LoomData.DataType.Float and kind != LoomData.DataType.Int and kind != LoomData.DataType.Vector:
		setError("Input %s must be a Float, Int or Vector attribute" % [attribute])
		return
	# One value per point, or a single value that stands for all of them.
	var held : int = stream.container.size()
	var count : int = source.size()
	if held != count and held != 1:
		setError("Input stream %s must have %d values or 1 value (got %d)" % [attribute, count, held])
		return

	var summary := LoomData.Data.new()
	if count > 0:
		var stats : Array
		match kind:
			LoomData.DataType.Float:
				stats = _float_stats(stream.container, held)
			LoomData.DataType.Int:
				stats = _int_stats(stream.container, held)
			_:
				stats = _vector_stats(stream.container, held)
		# Dots would turn the output names into sub-stream selectors.
		var stem : String = settings.out_prefix if settings.out_prefix else attribute.replace(".", "_")
		_store(summary, stem + "_min", stats[0])
		_store(summary, stem + "_max", stats[1])
		_store(summary, stem + "_avg", stats[2])
	set_output(0, summary)

## Each *_stats helper returns [minimum, maximum, mean] of the first `count`
## values. The mean is a plain running sum divided by the count.
func _float_stats(values : PackedFloat32Array, count : int) -> Array:
	var low : float = values[0]
	var high : float = low
	var total : float = low
	for i : int in range(1, count):
		var v : float = values[i]
		low = minf(low, v)
		high = maxf(high, v)
		total += v
	return [low, high, total / float(count)]

func _int_stats(values : PackedInt32Array, count : int) -> Array:
	var low : int = values[0]
	var high : int = low
	var total : float = float(low)
	for i : int in range(1, count):
		var v : int = values[i]
		low = mini(low, v)
		high = maxi(high, v)
		total += v
	return [low, high, total / float(count)]

func _vector_stats(values : PackedVector3Array, count : int) -> Array:
	var low : Vector3 = values[0]
	var high : Vector3 = low
	var total : Vector3 = low
	for i : int in range(1, count):
		var v : Vector3 = values[i]
		low = low.min(v)
		high = high.max(v)
		total += v
	return [low, high, total / float(count)]

## Registers `value` as a one-element stream of the matching type.
func _store(summary : LoomData.Data, stream_name : String, value) -> void:
	match typeof(value):
		TYPE_INT:
			summary.registerStream(stream_name, PackedInt32Array([value]))
		TYPE_FLOAT:
			summary.registerStream(stream_name, PackedFloat32Array([value]))
		TYPE_VECTOR3:
			summary.registerStream(stream_name, PackedVector3Array([value]))
