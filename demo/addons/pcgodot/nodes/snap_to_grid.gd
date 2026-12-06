@tool
extends LoomNodeBase
## Rounds point transforms to multiples of a step. Position, rotation and size
## can each be snapped, each with its own step per axis.

const LoomSnapToGridNodeSettings = preload("res://addons/pcgodot/nodes/snap_to_grid_settings.gd")

func _init():
	meta_node = {
		"title" : "Snap to Grid",
		"settings" : LoomSnapToGridNodeSettings,
		"aliases" : ["Snap To Grid", "Quantize Transform"],
		"category" : "Spatial",
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Rounds the position, rotation or size of each point to the nearest grid step.\nRotations are snapped as Euler angles in DEGREES.\nRotation and scale have their own step; a step left at zero uses grid_size instead.\nAn axis whose step is 0 is not changed.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if source == null:
		return
	# Nothing to snap: an upstream filter that kept no points sends Data with
	# no streams at all. Pass it on instead of reporting a missing stream.
	if source.size() == 0:
		set_output(0, source.duplicate())
		return
	var snapped : LoomData.Data = source.duplicate()

	var grid_step : Vector3 = getSettingValue(ctx, "grid_size", Vector3.ONE * 2.0)
	var rotation_step : Vector3 = getSettingValue(ctx, "rotation_grid_size", Vector3.ZERO)
	var scale_step : Vector3 = getSettingValue(ctx, "scale_grid_size", Vector3.ZERO)
	# An all-zero step means "not set": share the position grid.
	if rotation_step == Vector3.ZERO:
		rotation_step = grid_step
	if scale_step == Vector3.ZERO:
		scale_step = grid_step

	var jobs : Array = [
		[settings.snap_position, LoomData.AttrPosition, grid_step],
		[settings.snap_rotation, LoomData.AttrRotation, rotation_step],
		[settings.snap_scale, LoomData.AttrSize, scale_step],
	]
	for job : Array in jobs:
		if job[0] and not _snap_attribute(snapped, job[1], job[2]):
			return
	set_output(0, snapped)

## Snaps one Vector attribute of `data` in place. Returns false, with the node
## error set, when the attribute does not exist.
func _snap_attribute(data : LoomData.Data, attribute : String, step : Vector3) -> bool:
	var column = data.cloneStream(attribute)
	if column == null:
		setError("Input has no %s stream" % attribute)
		return false
	_round_to_step(column, step)
	data.registerStream(attribute, column, LoomData.DataType.Vector)
	return true

func _round_to_step(values : PackedVector3Array, step : Vector3) -> void:
	for i : int in values.size():
		var v : Vector3 = values[i]
		for axis : int in 3:
			if step[axis] != 0.0:
				v[axis] = round(v[axis] / step[axis]) * step[axis]
		values[i] = v
