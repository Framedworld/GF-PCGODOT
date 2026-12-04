@tool
extends LoomNodeBase
## Jitters points: each one is moved, turned and resized by an amount picked at
## random between a minimum and a maximum. The picks of a point depend only on
## that point (its seed attribute or, without one, its position), never on the
## other points or on their order.

func _init():
	meta_node = {
		"title" : "Transform",
		"category" : "Spatial",
		"settings" : LoomTransformNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Gives every point a random offset, rotation and scale within the configured ranges.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = get_input(0)
	if source == null:
		_stop(ctx, "Input 'In' is not connected")
		return
	var moved : LoomData.Data = source.duplicate()
	var missing_streams := "Input must provide position, rotation, and size streams"
	for required : StringName in [LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrSize]:
		if not moved.hasStream(required):
			_stop(ctx, missing_streams)
			return
	var own_positions = moved.cloneStream(LoomData.AttrPosition)
	var own_rotations = moved.cloneStream(LoomData.AttrRotation)
	var own_sizes = moved.cloneStream(LoomData.AttrSize)
	if own_positions == null or own_rotations == null or own_sizes == null:
		_stop(ctx, missing_streams)
		return
	var positions : PackedVector3Array = own_positions
	var rotations : PackedVector3Array = own_rotations
	var sizes : PackedVector3Array = own_sizes

	var offset_low : Vector3 = getSettingValue(ctx, "offset_min")
	var offset_high : Vector3 = getSettingValue(ctx, "offset_max")
	var turn_low : Vector3 = getSettingValue(ctx, "rotation_min")
	var turn_high : Vector3 = getSettingValue(ctx, "rotation_max")
	var scale_low : Vector3 = getSettingValue(ctx, "scale_min")
	var scale_high : Vector3 = getSettingValue(ctx, "scale_max")
	var same_scale_on_all_axes : bool = getSettingValue(ctx, "uniform_scale")
	var turn_in_point_space : bool = getSettingValue(ctx, "rotation_local_space")

	var count : int = positions.size()
	var generator_seeds := _generator_seeds(moved, positions, count)

	var offset_span : Vector3 = offset_high - offset_low
	var turn_span : Vector3 = turn_high - turn_low
	var scale_span : Vector3 = scale_high - scale_low
	# Uniform scale reads the X range only.
	var uniform_low : float = scale_low.x
	var uniform_span : float = scale_high.x - scale_low.x

	var generator := RandomNumberGenerator.new()
	for i : int in count:
		# The draw order below is fixed: three for the offset, three for the
		# rotation, then one or three for the scale.
		generator.seed = generator_seeds[i]
		var tx : float = generator.randf()
		var ty : float = generator.randf()
		var tz : float = generator.randf()
		var rx : float = generator.randf()
		var ry : float = generator.randf()
		var rz : float = generator.randf()

		# The offset is expressed in the point's frame as it was on input.
		# Angles are stored in degrees; the conversions are written out here
		# because this loop runs once per point.
		var facing : Vector3 = rotations[i]
		var frame := Basis.from_euler(Vector3(deg_to_rad(facing.x), deg_to_rad(facing.y), deg_to_rad(facing.z)))
		positions[i] += frame * (offset_low + offset_span * Vector3(tx, ty, tz))

		var turn : Vector3 = turn_low + turn_span * Vector3(rx, ry, rz)
		if turn_in_point_space:
			var turned := frame * Basis.from_euler(Vector3(deg_to_rad(turn.x), deg_to_rad(turn.y), deg_to_rad(turn.z)))
			var radians : Vector3 = turned.get_euler()
			rotations[i] = Vector3(rad_to_deg(radians.x), rad_to_deg(radians.y), rad_to_deg(radians.z))
		else:
			rotations[i] += turn

		if same_scale_on_all_axes:
			sizes[i] *= uniform_low + uniform_span * generator.randf()
		else:
			var sx : float = generator.randf()
			var sy : float = generator.randf()
			var sz : float = generator.randf()
			sizes[i] *= scale_low + scale_span * Vector3(sx, sy, sz)
	set_output(0, moved)

## Unusable input: silent empty output while the editor previews an unowned
## graph, an error otherwise.
func _stop(ctx : LoomData.EvaluationContext, message : String) -> void:
	if is_ownerless_preview(ctx):
		set_output(0, LoomData.Data.new())
	else:
		setError(message)

## The value each point's generator is seeded with. A seed attribute (one value
## per point, or a single shared value) is mixed with the node seed; without
## one the seed is hashed from the position the point had on input.
func _generator_seeds(data : LoomData.Data, positions : PackedVector3Array, count : int) -> PackedInt64Array:
	var node_seed : int = effective_seed()
	var seeds := PackedInt64Array()
	seeds.resize(count)
	var point_seeds = data.getContainerChecked(LoomData.AttrSeed, LoomData.DataType.Int)
	var held : int = 0 if point_seeds == null else point_seeds.size()
	if held == count:
		for i : int in count:
			seeds[i] = int(point_seeds[i]) ^ node_seed
	elif held == 1:
		seeds.fill(int(point_seeds[0]) ^ node_seed)
	else:
		# A seed attribute of any other length cannot be matched to the points
		# and is ignored.
		for i : int in count:
			seeds[i] = LoomData.point_seed(positions[i], node_seed)
	return seeds
