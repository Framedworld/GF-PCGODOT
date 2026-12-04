@tool
extends LoomNodeBase

## Sets, grows or scales the box of every point: either its bounds_min /
## bounds_max pair, or (legacy output) only its size.

func _init():
	meta_node = {
		"title" : "Bounds Modifier",
		"settings" : LoomBoundsModifierNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Modifies the bounds of the points in the provided point data (Set, Add or Multiply).\nPer Point Bounds (default): writes bounds_min/bounds_max relative to each point, so an off-centre box\nkeeps its centre, as in UE; size is untouched.\nSymmetric Size (legacy): writes only the per-axis extent |max - min| to size, so the bounds centre is lost.\nPoint positions are never changed.",
		"aliases" : ["Bounds Modifier"],
		"category" : "Spatial",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return
	var out_data : LoomData.Data = in_data.duplicate()
	# Settings saved before the output choice existed only knew the size output.
	var per_point : bool = "output_mode" in settings and settings.output_mode == LoomBoundsModifierNodeSettings.eOutput.PerPointBounds
	var ready : bool = _edit_bounds(ctx, out_data) if per_point else _edit_size(ctx, out_data)
	if ready:
		set_output(0, out_data)

## Combines every vector of `values` with `operand` in place, as the mode says.
## Any mode other than Set, Add or Multiply leaves the values alone.
static func _combine(values : PackedVector3Array, operand : Vector3, mode : int) -> void:
	match mode:
		LoomBoundsModifierNodeSettings.eMode.Set:
			values.fill(operand)
		LoomBoundsModifierNodeSettings.eMode.Add:
			for i in values.size():
				values[i] = values[i] + operand
		LoomBoundsModifierNodeSettings.eMode.Multiply:
			for i in values.size():
				values[i] = values[i] * operand

## Stops the node over a missing size stream; the owner-less editor preview
## emits an empty Data instead of an error.
func _report_missing_size(ctx : LoomData.EvaluationContext) -> void:
	if is_ownerless_preview(ctx):
		set_output(0, LoomData.Data.new())
	else:
		setError("Input must provide a size stream")

## Legacy output: applies the extent |bounds_max - bounds_min| to `size`.
## Returns false when it already emitted something or reported an error.
func _edit_size(ctx : LoomData.EvaluationContext, out_data : LoomData.Data) -> bool:
	# out_data is a private copy, so its size container can be edited in place.
	var sizes = out_data.getContainerChecked(LoomData.AttrSize, LoomData.DataType.Vector)
	if sizes == null:
		_report_missing_size(ctx)
		return false
	var extent : Vector3 = (settings.bounds_max - settings.bounds_min).abs()
	_combine(sizes, extent, settings.mode)
	var refusal = out_data.registerStream(LoomData.AttrSize, sizes, LoomData.DataType.Vector)
	if refusal:
		setError(refusal)
		return false
	return true

## Default output: writes bounds_min / bounds_max per point, relative to the
## point. Add and Multiply start from the bounds the point already has (its own
## bounds streams, or a box of its size centred on it). `size` is not touched.
## Returns false when it already emitted something or reported an error.
func _edit_bounds(ctx : LoomData.EvaluationContext, out_data : LoomData.Data) -> bool:
	var count : int = out_data.size()
	if count == 0:
		if is_ownerless_preview(ctx):
			set_output(0, LoomData.Data.new())
			return false
		return true

	var mode : int = settings.mode
	var lows := PackedVector3Array()
	var highs := PackedVector3Array()
	if mode == LoomBoundsModifierNodeSettings.eMode.Add or mode == LoomBoundsModifierNodeSettings.eMode.Multiply:
		var current := out_data.getEffectiveBounds()
		lows = current.min
		highs = current.max
	else:
		lows.resize(count)
		highs.resize(count)
	_combine(lows, settings.bounds_min, mode)
	_combine(highs, settings.bounds_max, mode)

	var refusal = out_data.registerStream(LoomData.AttrBoundsMin, lows, LoomData.DataType.Vector)
	if not refusal:
		refusal = out_data.registerStream(LoomData.AttrBoundsMax, highs, LoomData.DataType.Vector)
	if refusal:
		setError(refusal)
		return false
	return true
