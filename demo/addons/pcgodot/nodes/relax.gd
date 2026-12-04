@tool
extends LoomNodeBase
## Spreads crowded points out. In each pass every pair of points that sits
## closer than its allowed distance is pushed apart along the line joining
## them; passes repeat until nothing moves or the iteration budget is spent.

## Pairs closer than this have no usable direction between them.
const COINCIDENT_DISTANCE := 0.0001
## Pushes weaker than this are ignored, which lets the relaxation settle.
const WEAKEST_PUSH := 0.01

func _init():
	meta_node = {
		"title" : "Relax",
		"settings" : LoomRelaxNodeSettings,
		"ins" : [{"label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Relax Points"],
		"category" : "Spatial",
		"tooltip" : "Moves points away from each other to even out their spacing.\nTwo points repel while their distance is less than the radius of their combined sizes plus the padding.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = require_input(0, ctx)
	if source == null:
		return
	var relaxed : LoomData.Data = source.duplicate()
	var own_positions = relaxed.cloneStream(LoomData.AttrPosition)
	if own_positions == null:
		setError("Input must provide a %s stream" % LoomData.AttrPosition)
		return
	var positions : PackedVector3Array = own_positions
	var count : int = positions.size()

	var strength : float = getSettingValue(ctx, "strength")
	var passes : int = getSettingValue(ctx, "num_iterations")
	var padding : float = getSettingValue(ctx, "padding")

	var extents := source.getVector3Container(LoomData.AttrSize)
	if extents.size() != count:
		# No per-point size to go by: treat every point as a unit box.
		extents = PackedVector3Array()
		extents.resize(count)
		extents.fill(Vector3.ONE)

	# Only used to pick a direction for points that sit on top of each other.
	var tie_breaker := RandomNumberGenerator.new()
	tie_breaker.seed = effective_seed()

	var boxes = LoomAccel.box_index()
	for _pass : int in passes:
		# All pushes of a pass are measured on the same snapshot and applied
		# together afterwards.
		var pushes := PackedVector3Array()
		pushes.resize(count)
		boxes.clear()
		boxes.insert(positions, extents)
		if _gather_pushes(boxes, positions, extents, padding, strength, tie_breaker, pushes) == 0:
			break
		for i : int in count:
			positions[i] += pushes[i]
	set_output(0, relaxed)

## Accumulates into `pushes` the displacement of every point for one pass and
## returns how many pairs pushed each other.
func _gather_pushes(boxes, positions : PackedVector3Array, extents : PackedVector3Array, padding : float,
		strength : float, tie_breaker : RandomNumberGenerator, pushes : PackedVector3Array) -> int:
	var pair_count : int = 0
	var probe_center := PackedVector3Array([Vector3.ZERO])
	var probe_extent := PackedVector3Array([Vector3.ZERO])
	var margin := Vector3.ONE * padding
	for i : int in positions.size():
		var here : Vector3 = positions[i]
		# Candidates are the boxes overlapping this point's box grown by the
		# padding on each side.
		probe_center[0] = here
		probe_extent[0] = (extents[i] + margin) * 2.0
		var nearby : PackedInt32Array = boxes.query(probe_center, probe_extent, true)
		for j : int in nearby:
			# Each pair is handled once, from its lower index.
			if j <= i:
				continue
			var gap : Vector3 = positions[j] - here
			var distance : float = gap.length()
			var away : Vector3
			if distance > COINCIDENT_DISTANCE:
				away = gap / distance
			else:
				var rx : float = tie_breaker.randf()
				var ry : float = tie_breaker.randf()
				var rz : float = tie_breaker.randf()
				away = Vector3(rx, ry, rz).normalized()

			var allowed : float = (extents[i] + extents[j]).length() * 0.5 + padding
			if distance >= allowed:
				continue
			var push : float = (1.0 - distance / allowed) * 0.5 * strength
			if push < WEAKEST_PUSH:
				continue
			pushes[i] -= away * push
			pushes[j] += away * push
			pair_count += 1
	return pair_count
