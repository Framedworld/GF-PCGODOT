@tool
extends LoomNodeBase

## Writes an Int or Float attribute holding a random value per point (or the
## point index). Each point draws from its own seed, so its value does not
## depend on how many points there are or on their order.

const LoomAttributeRandomNodeSettings = preload("res://addons/pcgodot/nodes/attribute_random_settings.gd")

func _init():
	meta_node = {
		"title" : "Attribute Random",
		"settings" : LoomAttributeRandomNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Sets an attribute on points to random values or sequential indices.\nWhen the input carries a per-point seed stream, randomness is derived from it (UE $Seed parity).",
		"aliases" : ["Random Attribute"],
		"category" : "Metadata",
	}

## The generator seed of every point (same values as LoomData.resolve_seed per
## point): the point's own seed mixed with the node seed when the input has a
## full seed stream, else a hash of its position, else a spread of the index.
static func _seed_per_point(in_data : LoomData.Data, count : int, node_seed : int) -> PackedInt64Array:
	var seeds := PackedInt64Array()
	seeds.resize(count)
	if count == 0:
		return seeds
	var own_seeds = in_data.getContainerChecked(LoomData.AttrSeed, LoomData.DataType.Int)
	if own_seeds != null and own_seeds.size() == count:
		for i in count:
			seeds[i] = int(own_seeds[i]) ^ node_seed
		return seeds
	var positions := in_data.getVector3Container(LoomData.AttrPosition)
	if positions.size() == count:
		var hashed := LoomData.point_seed_stream(positions, node_seed)
		for i in count:
			seeds[i] = hashed[i]
	elif positions.size() == 1:
		seeds.fill(LoomData.point_seed(positions[0], node_seed))
	else:
		for i in count:
			seeds[i] = node_seed + i * 256
	return seeds

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return
	var target_name : String = settings.attribute_name
	if target_name.strip_edges() == "":
		setError("Attribute name can't be empty")
		return

	var count : int = in_data.size()
	var as_int : bool = settings.data_type == LoomAttributeRandomNodeSettings.eType.Int
	var low : float = minf(settings.min_value, settings.max_value)
	var high : float = maxf(settings.min_value, settings.max_value)

	var values
	if as_int:
		var ints := PackedInt32Array()
		ints.resize(count)
		values = ints
	else:
		var floats := PackedFloat32Array()
		floats.resize(count)
		values = floats

	if settings.use_index_as_value:
		for i in count:
			values[i] = i
	else:
		var node_seed : int = derive_seed(graph_seed, int(getSettingValue(ctx, "random_seed", 12345)))
		var seeds := _seed_per_point(in_data, count, node_seed)
		var dice := RandomNumberGenerator.new()
		if as_int:
			var int_low : int = int(low)
			var int_high : int = int(high)
			for i in count:
				dice.seed = seeds[i]
				values[i] = dice.randi_range(int_low, int_high)
		else:
			for i in count:
				dice.seed = seeds[i]
				values[i] = dice.randf_range(low, high)

	var out_data : LoomData.Data = in_data.duplicate()
	var refusal = out_data.registerStream(target_name, values, LoomData.DataType.Int if as_int else LoomData.DataType.Float)
	if refusal:
		setError(refusal)
		return
	set_output(0, out_data)
