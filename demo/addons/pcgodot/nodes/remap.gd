@tool
extends LoomNodeBase
## Passes a Float attribute through a curve: each value is looked up on the
## curve's horizontal axis and replaced by the curve's height there.

## Out Name value meaning "write back to the attribute that was read".
const SAME_AS_INPUT := "@in_name"

func _init():
	meta_node = {
		"title" : "Remap",
		"settings" : LoomRemapNodeSettings,
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"category" : "Density",
		"tooltip" : "Reshapes an attribute's values with a curve.\nInputs beyond the ends of the curve (0..1 unless the curve says otherwise) use the value at the nearest end.\nAn Out Name of '@in_name' writes the result back over the source attribute.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = require_input(0, ctx)
	if source == null:
		return
	var attribute : String = settings.in_name
	var stream = source.findStream(attribute)
	if stream == null:
		setError("Input %s not found" % [attribute])
		return
	if stream.data_type != LoomData.DataType.Float:
		setError("Input stream %s should have data type float" % [attribute])
		return

	var count : int = source.size()
	var held = stream.container
	var held_size : int = held.size()
	# One value per point, or a single value shared by all of them.
	if held_size != count and held_size != 1:
		setError("Input stream %s must have %d values or 1 value (got %d)" % [attribute, count, held_size])
		return

	var curve : Curve = settings.remap_curve
	var mapped := PackedFloat32Array()
	mapped.resize(count)
	for i : int in count:
		mapped[i] = curve.sample(held[LoomData.bcast_idx(held_size, i)])

	var destination : String = settings.out_name
	if destination == SAME_AS_INPUT:
		destination = stream.name
	var result : LoomData.Data = source.duplicate()
	result.registerStream(destination, mapped)
	set_output(0, result)
