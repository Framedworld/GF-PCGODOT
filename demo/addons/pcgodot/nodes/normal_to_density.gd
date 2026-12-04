@tool
extends LoomNodeBase

# UE PCG parity: Normal To Density — turns how well each point's surface
# normal aligns with a reference direction into a density value.

func _init():
	meta_node = {
		"title" : "Normal To Density",
		"settings" : LoomNormalToDensityNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Normal To Density"],
		"category" : "Density",
		"tooltip" : "density = clamp(dot(normal, normal_to_compare) + offset, 0, 1) ^ strength,\ncombined with the existing density per density_mode. Uses the 'normal' stream,\nfalling back to each point's up vector derived from its rotation.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return

	var out_data : LoomData.Data = in_data.duplicate()
	var num_points := in_data.size()
	if num_points == 0:
		set_output(0, out_data)
		return

	# Normal source: AttrNormal stream, else up vector from the rotation stream.
	var normal_stream = in_data.findStream(LoomData.AttrNormal)
	if normal_stream != null and (normal_stream.data_type != LoomData.DataType.Vector or normal_stream.container.size() == 0):
		normal_stream = null
	var rot_stream = null
	if normal_stream == null:
		rot_stream = in_data.findStream(LoomData.AttrRotation)
		if rot_stream != null and (rot_stream.data_type != LoomData.DataType.Vector or rot_stream.container.size() == 0):
			rot_stream = null
		if rot_stream == null:
			setError("Input has neither a 'normal' nor a 'rotation' stream")
			return

	# Existing density (missing stream = constant 1.0).
	var density_stream = in_data.findStream(LoomData.AttrDensity)
	if density_stream != null and (density_stream.data_type != LoomData.DataType.Float or density_stream.container.size() == 0):
		density_stream = null

	var compare : Vector3 = getSettingValue(ctx, "normal_to_compare", Vector3.UP)
	compare = compare.normalized()
	if compare.length_squared() == 0.0:
		compare = Vector3.UP
	var offset : float = getSettingValue(ctx, "offset", 0.0)
	var strength : float = getSettingValue(ctx, "strength", 1.0)
	var density_mode : int = settings.density_mode

	var densities := PackedFloat32Array()
	densities.resize(num_points)

	for i in range(num_points):
		var normal : Vector3
		if normal_stream != null:
			normal = normal_stream.container[LoomData.bcast_idx(normal_stream.container.size(), i)]
		else:
			var euler : Vector3 = rot_stream.container[LoomData.bcast_idx(rot_stream.container.size(), i)]
			normal = LoomData.eulerToBasis(euler).y
		normal = normal.normalized()

		var value := pow(clampf(normal.dot(compare) + offset, 0.0, 1.0), strength)

		var current := 1.0
		if density_stream != null:
			current = density_stream.container[LoomData.bcast_idx(density_stream.container.size(), i)]

		var result : float
		match density_mode:
			LoomNormalToDensityNodeSettings.eDensityMode.Minimum:
				result = minf(current, value)
			LoomNormalToDensityNodeSettings.eDensityMode.Maximum:
				result = maxf(current, value)
			LoomNormalToDensityNodeSettings.eDensityMode.Add:
				result = current + value
			LoomNormalToDensityNodeSettings.eDensityMode.Multiply:
				result = current * value
			_: # Set
				result = value
		densities[i] = clampf(result, 0.0, 1.0)

	out_data.registerStream(LoomData.AttrDensity, densities, LoomData.DataType.Float)
	set_output(0, out_data)
