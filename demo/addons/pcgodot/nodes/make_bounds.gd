@tool
extends LoomNodeBase
## Source node describing one axis-aligned box, given by its centre and size.
## The box is emitted either as a single point (position + size) for nodes
## that read bounds from points, or as a box volume shape.

const LoomMakeBoundsNodeSettings = preload("res://addons/pcgodot/nodes/make_bounds_settings.gd")

func _init():
	meta_node = {
		"title" : "Make Bounds",
		"settings" : LoomMakeBoundsNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Get Bounds"],
		"category" : "Spatial",
		"tooltip" : "Creates one point that stands for a box: its position is the centre and its size is the box size.\nFeed it to the bounds input of nodes such as Grid Fill Bounds or Difference.\nIn Shape mode the box is output as volume data rather than as a point.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var extent = getSettingValue(ctx, "size", Vector3(48.0, 1.0, 48.0))
	var middle = getSettingValue(ctx, "center", Vector3.ZERO)

	if settings.output_mode == LoomMakeBoundsNodeSettings.eOutputMode.Shape:
		var full_size : Vector3 = extent
		var origin : Vector3 = middle
		# The volume wants half extents, and a negative size is still a box.
		var volume := LoomBoxVolume.new(Transform3D(Basis.IDENTITY, origin), full_size.abs() * 0.5, getSettingValue(ctx, "steepness", 1.0))
		set_output(0, LoomData.Data.from_shape(volume))
		return

	var bounds := LoomData.Data.new()
	bounds.addCommonStreams(1)
	var positions = bounds.getVector3Container(LoomData.AttrPosition)
	var sizes = bounds.getVector3Container(LoomData.AttrSize)
	positions[0] = middle
	sizes[0] = extent
	set_output(0, bounds)
