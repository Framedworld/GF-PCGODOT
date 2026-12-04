@tool
extends LoomNodeBase
## Source node: emits a regular lattice of points. The lattice has x * y * z
## points spaced by `step`, and the whole block is placed with `origin` and
## turned with `rotation`.

func _init():
	meta_node = {
		"title" : "Grid",
		"settings" : LoomGridNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Create Points Grid", "Create Points"],
		"category" : "Sampler",
		"tooltip" : "Creates points arranged as a regular grid.\nNeighbouring points are one step apart on each axis.",
	}

func execute(ctx : LoomData.EvaluationContext):
	# A wired count can be negative; that means "no points" on that axis.
	var count_x : int = maxi(0, int(getSettingValue(ctx, "x", 3)))
	var count_y : int = maxi(0, int(getSettingValue(ctx, "y", 1)))
	var count_z : int = maxi(0, int(getSettingValue(ctx, "z", 3)))
	# Checked as a float product first: x * y * z can overflow an int.
	var too_many := LoomLimits.check_points(LoomLimits.product([count_x, count_y, count_z]), "Grid %d x %d x %d" % [count_x, count_y, count_z])
	if too_many != "":
		setError(too_many)
		return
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

	if total > 0:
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

	grid.registerStream(LoomData.AttrSeed, LoomData.point_seed_stream(positions, effective_seed()), LoomData.DataType.Int)

	set_output(0, grid)
