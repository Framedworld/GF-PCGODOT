@tool
extends LoomNodeBase

func _init():
	meta_node = {
		"title" : "Duplicate Point",
		"settings" : LoomDuplicatePointNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Duplicate Point"],
		"category" : "Spatial",
		"tooltip" : "For each point, duplicate the point and move it along an axis defined by the Direction/Offset, and apply a transform on the new point.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return
	if not (in_data.hasStream(LoomData.AttrPosition) and in_data.hasStream(LoomData.AttrRotation) and in_data.hasStream(LoomData.AttrSize)):
		setError("Input must be point data (position/rotation/size streams required)")
		return

	var out_data : LoomData.Data = LoomData.Data.new()
	var in_size = in_data.size()
	var iters = clampi(getSettingValue(ctx, "iterations", 1), 1, 100)
	var new_size = in_size * (iters + 1)
	var too_many := LoomLimits.check_points(float(new_size), "Duplicate Point (%d points x %d)" % [in_size, iters + 1])
	if too_many != "":
		setError(too_many)
		return
	
	for name in in_data.streams:
		var stream = in_data.streams[name]
		var new_container = LoomData.Data.newContainerOfType(stream.data_type)
		new_container.resize(new_size)
		out_data.registerStream(name, new_container, stream.data_type)
		
	for name in in_data.streams:
		var stream = in_data.streams[name]
		var out_container = out_data.streams[name].container
		for i in in_size:
			out_container[i] = stream.container[i]
			
	var spos = out_data.streams[LoomData.AttrPosition].container
	var srot = out_data.streams[LoomData.AttrRotation].container
	var ssizes = out_data.streams[LoomData.AttrSize].container
	
	var offset_vec : Vector3 = getSettingValue(ctx, "offset", Vector3(0, 1, 0))
	var relative : bool = getSettingValue(ctx, "offset_relative", true)
	
	for iter in range(1, iters + 1):
		var dst_start = in_size * iter
		
		for name in in_data.streams:
			if name in [LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrSize]:
				continue
			var stream = in_data.streams[name]
			var out_container = out_data.streams[name].container
			for i in in_size:
				out_container[dst_start + i] = stream.container[i]
				
		for i in in_size:
			var dst_idx = dst_start + i
			var pos = spos[i]
			var rot = srot[i]
			var size = ssizes[i]
			
			var final_pos = pos
			if relative:
				var basis = LoomData.eulerToBasis(rot)
				final_pos += basis * (offset_vec * iter)
			else:
				final_pos += offset_vec * iter
				
			spos[dst_idx] = final_pos
			srot[dst_idx] = rot
			ssizes[dst_idx] = size
			
	set_output(0, out_data)
