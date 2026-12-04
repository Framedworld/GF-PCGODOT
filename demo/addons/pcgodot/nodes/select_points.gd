@tool
extends LoomNodeBase
## Keeps a random fraction of the input points. Every point gets a random sort
## key and the points with the smallest keys survive. A weight attribute skews
## the keys so heavier points are kept more often (weighted sampling without
## replacement, in the manner of Efraimidis and Spirakis).
##
## Keys normally come from a generator seeded per point (the point's seed
## attribute, or a seed derived from its position), which makes the choice
## independent of point order. Only data with neither falls back to one shared
## generator.

## Lower bound of the uniform draw; keeps log() away from zero.
const SMALLEST_DRAW := 1e-6
## Key base for points whose weight is zero or negative: they sort behind every
## weighted point but still in a random order among themselves.
const UNWEIGHTED_KEY := 1e6

func _init():
	meta_node = {
		"title" : "Select Points",
		"settings" : LoomSelectPointsNodeSettings,
		"aliases" : ["Select Points"],
		"category" : "Filter",
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Keeps a random share of the input points, set by the ratio.\nA ratio of 0.2 lets 20% of the points through.\nName a weight attribute to make points with a larger value more likely to be kept.\nIf the points have a seed attribute, each point's fate is decided from its own seed, so the result is repeatable and does not depend on point order.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if source == null:
		return
	var count : int = source.size()

	var weight_attribute = getSettingValue(ctx, "weight_name")
	var ratio : float = getSettingValue(ctx, "ratio")
	var keep : int = int(round(count * clampf(ratio, 0.0, 1.0)))

	var weights = null
	if weight_attribute:
		var weight_stream = source.findStream(weight_attribute)
		if weight_stream == null:
			setError("Input Weight Name %s not found" % [weight_attribute])
			return
		weights = _as_float_weights(weight_stream.container, weight_attribute)
		if weights == null:
			return
		if weights.size() == 1 and count != 1:
			# A single weight applies to every point.
			var shared_weight : float = weights[0]
			weights = PackedFloat32Array()
			weights.resize(count)
			weights.fill(shared_weight)
		elif weights.size() != count:
			setError("Weight attribute '%s' must have %d values or 1 value (got %d)" % [weight_attribute, count, weights.size()])
			return

	var node_seed : int = effective_seed()
	var point_seeds = source.getContainerChecked(LoomData.AttrSeed, LoomData.DataType.Int)
	if point_seeds == null or point_seeds.size() != count:
		# No usable seed attribute: derive one per point from its position.
		point_seeds = null
		var positions := source.getVector3Container(LoomData.AttrPosition)
		if positions.size() == count:
			point_seeds = LoomData.point_seed_stream(positions, node_seed)

	var chosen : PackedInt32Array
	if point_seeds != null:
		chosen = _choose_by_point_seed(point_seeds, weights, keep, node_seed)
	else:
		var shared := RandomNumberGenerator.new()
		shared.seed = node_seed
		if weights != null:
			chosen = _choose_weighted(weights, keep, shared)
		else:
			chosen = _choose_uniform(count, keep, shared)
	set_output(0, source.filter(chosen))

## Weights as floats. Int and Bool streams are converted; any other container
## is rejected with an error and null is returned.
func _as_float_weights(container, attribute : String):
	if container is PackedFloat32Array:
		return container
	if container is PackedInt32Array or container is PackedByteArray:
		var converted := PackedFloat32Array()
		converted.resize(container.size())
		for i : int in container.size():
			converted[i] = float(container[i])
		return converted
	setError("Weight attribute '%s' must be a numeric (Float/Int) stream" % attribute)
	return null

## Indices of the `keep` smallest keys, smallest first. Keys are compared as
## stored (single precision).
func _smallest_keys(keys : PackedFloat32Array, keep : int) -> PackedInt32Array:
	var order : Array = range(keys.size())
	order.sort_custom(func(a : int, b : int) -> bool: return keys[a] < keys[b])
	return PackedInt32Array(order.slice(0, keep))

## Order-independent selection: point i draws its key from a generator seeded
## with its own seed mixed with the node seed.
func _choose_by_point_seed(point_seeds, weights, keep : int, node_seed : int) -> PackedInt32Array:
	var count : int = point_seeds.size()
	keep = clampi(keep, 0, count)
	if keep == 0:
		return PackedInt32Array()

	# Both key sets are filled in one pass: the bare draws, and the draws
	# skewed by weight. The bare ones win when there are no weights, or when
	# no weight is positive and the weights therefore say nothing.
	var draws := PackedFloat32Array()
	draws.resize(count)
	var keys := PackedFloat32Array()
	keys.resize(count)
	var any_weighted := false
	var generator := RandomNumberGenerator.new()
	for i : int in count:
		generator.seed = int(point_seeds[i]) ^ node_seed
		var draw : float = generator.randf_range(SMALLEST_DRAW, 1.0)
		draws[i] = draw
		if weights == null:
			continue
		var weight : float = weights[i]
		if weight > 0.0:
			any_weighted = true
			keys[i] = -log(draw) / weight
		else:
			keys[i] = UNWEIGHTED_KEY + draw
	return _smallest_keys(keys if any_weighted else draws, keep)

## Weighted selection with one shared generator (order dependent).
func _choose_weighted(weights : PackedFloat32Array, keep : int, generator : RandomNumberGenerator) -> PackedInt32Array:
	var count : int = weights.size()
	keep = clampi(keep, 0, count)
	if keep == 0:
		return PackedInt32Array()

	var keys := PackedFloat32Array()
	keys.resize(count)
	var any_weighted := false
	for i : int in count:
		var weight : float = weights[i]
		if weight > 0.0:
			any_weighted = true
			keys[i] = -log(generator.randf_range(SMALLEST_DRAW, 1.0)) / weight
		else:
			keys[i] = UNWEIGHTED_KEY + generator.randf_range(0.0, 1.0)
	if not any_weighted:
		return _choose_uniform(count, keep, generator)
	return _smallest_keys(keys, keep)

## Plain shuffle of 0..count-1 (Fisher-Yates from the back); the first `keep`
## entries of the shuffled list are the selection.
func _choose_uniform(count : int, keep : int, generator : RandomNumberGenerator) -> PackedInt32Array:
	var deck := PackedInt32Array(range(count))
	for last : int in range(count - 1, 0, -1):
		var pick : int = generator.randi_range(0, last)
		var moved : int = deck[last]
		deck[last] = deck[pick]
		deck[pick] = moved
	return deck.slice(0, keep)
