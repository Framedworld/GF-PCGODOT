@tool
extends LoomNodeBase
## Measures, for every point of the first input, how far away the closest
## point of the second input is, and stores that distance in a Float
## attribute. With a maximum distance set, the value is divided by it.

func _init():
	meta_node = {
		"title" : "Distance",
		"category" : "Spatial",
		"settings" : DistanceNodeSettings,
		"ins" : [{ "label": "In" }, { "label": "Target" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Adds an attribute holding the distance from each point\nto the nearest point of the Target set.\nSet Max Distance to get the value as a fraction of that distance.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var result_attribute : String = settings.out_name
	if result_attribute.is_empty():
		setError("Output name can't be empty")
		return

	# Nothing to measure from. An empty set (say, a filter that matched no
	# point) still flows on, with the attribute present, so the rest of the
	# graph keeps working.
	var from_set : LoomData.Data = get_input(0)
	if from_set == null or from_set.size() == 0:
		var passthrough : LoomData.Data = LoomData.Data.new() if from_set == null else from_set.duplicate()
		passthrough.registerStream(result_attribute, PackedFloat32Array())
		set_output(0, passthrough)
		return
	if not from_set.hasStreamOfType(settings.in_nameA, LoomData.DataType.Vector):
		_give_up(ctx, "Input A %s not found" % [settings.in_nameA])
		return

	# An unconnected Target is a wiring mistake, not an empty set: treating it
	# as "no targets" would quietly mark every point as far away.
	var target_set : LoomData.Data = get_input(1)
	if target_set == null:
		_give_up(ctx, "Input B not connected")
		return

	var targets := PackedVector3Array()
	if target_set.size() > 0:
		if not target_set.hasStreamOfType(settings.in_nameB, LoomData.DataType.Vector):
			_give_up(ctx, "Input B %s not found" % [settings.in_nameB])
			return
		targets = target_set.getVector3Container(settings.in_nameB)

	var origins := from_set.getVector3Container(settings.in_nameA)
	var count : int = from_set.size()
	var distances := PackedFloat32Array()
	distances.resize(count)
	if targets.is_empty():
		# No target at all: every point counts as out of range, which reads
		# as 1.0 on the normalised scale.
		distances.fill(1.0)
	else:
		var index = LoomAccel.point_index()
		index.build(targets)
		var closest : PackedInt32Array = index.nearest_many(origins)
		var unit : float = 1.0
		if settings.max_distance > 0:
			unit = 1.0 / settings.max_distance
		for i : int in count:
			var nearest : Vector3 = targets[closest[i]]
			distances[i] = (origins[i] - nearest).length() * unit

	var measured : LoomData.Data = from_set.duplicate()
	measured.registerStream(result_attribute, distances)
	set_output(0, measured)

## A required stream or input is missing: empty output while the editor
## previews an unowned graph, an error otherwise.
func _give_up(ctx : LoomData.EvaluationContext, message : String) -> void:
	if is_ownerless_preview(ctx):
		set_output(0, LoomData.Data.new())
	else:
		setError(message)
