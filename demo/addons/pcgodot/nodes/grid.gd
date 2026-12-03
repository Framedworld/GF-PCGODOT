@tool
extends LoomNodeBase
## Source node: emits a regular lattice of points. The lattice has x * y * z
## points spaced by `step`, and the whole block is placed with `origin` and
## turned with `rotation`.

func _init():
	meta_node = {
		"title" : "Grid",
		"settings" : GridNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Create Points Grid", "Create Points"],
		"category" : "Sampler",
		"tooltip" : "Creates points arranged as a regular grid.\nNeighbouring points are one step apart on each axis.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var count_x : int = getSettingValue(ctx, "x", 3)
	var count_y : int = getSettingValue(ctx, "y", 1)
	var count_z : int = getSettingValue(ctx, "z", 3)
	var total : int = count_x * count_y * count_z

	var grid := LoomData.Data.new()
	grid.addCommonStreams(total)
	var positions := grid.getVector3Container(LoomData.AttrPosition)
	var rotations := grid.getVector3Container(LoomData.AttrRotation)
	var sizes := grid.getVector3Container(LoomData.AttrSize)

	var origin : Vector3 = getSettingValue(ctx, "origin", Vector3.ZERO)
	var euler : Vector3 = getSettingValue(ctx, "rotation", Vector3.ZERO)
	var spacing : Vector3 = getSettingValue(ctx, "step", Vector3.ONE)
	var point_size : Vector3 = Vector3.ONE * getSettingValue(ctx, "size", 1.0)

	# A wired count can be negative. Two negative counts still give a positive
	# total, and those points must stay at their defaults, so the lattice is
	# only laid out when every axis really has points.
	if count_x > 0 and count_y > 0 and count_z > 0:
		var placement := Transform3D(LoomData.eulerToBasis(euler), origin)
		var layer : int = count_x * count_y
		for i : int in total:
			# X runs fastest, then Y, then Z.
			var in_layer : int = i % layer
			@warning_ignore("integer_division")
			var cell := Vector3(in_layer % count_x, in_layer / count_x, i / layer)
			positions[i] = placement * (cell * spacing)
			rotations[i] = euler
			sizes[i] = point_size

	var density := PackedFloat32Array()
	density.resize(total)
	density.fill(1.0)
	grid.registerStream(LoomData.AttrDensity, density, LoomData.DataType.Float)

	var seeds : PackedInt32Array
	if total < 0:
		# An invalid count yields no points; sizing the seed stream the same
		# way as every other stream reports the same engine error for it.
		seeds.resize(total)
	else:
		seeds = LoomData.point_seed_stream(positions, effective_seed())
	grid.registerStream(LoomData.AttrSeed, seeds, LoomData.DataType.Int)

	set_output(0, grid)
