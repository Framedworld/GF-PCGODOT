@tool
extends LoomNodeBase

func _init():
	meta_node = {
		"title" : "Filter Data By Type",
		"settings" : LoomFilterDataByTypeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Inside" }, { "label" : "Outside" }],
		"aliases" : ["Filter Data By Type"],
		"category" : "Filter",
		"tooltip" : "Separates data based on their type, as dictated by the Target Type.\nSpatial data is classified by its shape (spline / surface / volume).\nOtherwise: PointData = has position/rotation/size streams; SplineData = has a NodePath 'node' stream; AttributeSet = any other non-empty data.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return

	var target = settings.target_type
	var match_found = false

	# Spatial data: classify by the shape itself. A union of splines (Get Spline
	# Data, Merged) still counts as spline data.
	if in_data.shape != null:
		var all_splines := true
		for leaf in in_data.shape.union_leaves():
			if not ( leaf is LoomSplineShape ):
				all_splines = false
				break
		var shape_kind : int = LoomData.Kind.Spline if all_splines else in_data.shape.get_kind()
		match target:
			LoomFilterDataByTypeNodeSettings.eTargetType.SplineData:
				match_found = shape_kind == LoomData.Kind.Spline
			LoomFilterDataByTypeNodeSettings.eTargetType.SurfaceData:
				match_found = shape_kind == LoomData.Kind.Surface
			LoomFilterDataByTypeNodeSettings.eTargetType.VolumeData:
				match_found = shape_kind == LoomData.Kind.Volume
			LoomFilterDataByTypeNodeSettings.eTargetType.SpatialData:
				match_found = true
			_:
				match_found = false
		_route( in_data, match_found )
		return

	# Prefer the explicit `kind` marker (spatial data type lattice) when a source
	# node has set it to a non-default value. Falls back to the historical
	# stream-shape heuristic when kind is unset/default (Points), so older data
	# and graphs that never stamp `kind` behave exactly as before.
	if in_data.kind != LoomData.Kind.Points:
		match target:
			LoomFilterDataByTypeNodeSettings.eTargetType.PointData:
				# Explicit non-Points kind means this is not plain point data.
				match_found = false
			LoomFilterDataByTypeNodeSettings.eTargetType.SplineData:
				match_found = in_data.kind == LoomData.Kind.Spline
			LoomFilterDataByTypeNodeSettings.eTargetType.AttributeSet:
				match_found = in_data.kind == LoomData.Kind.AttrSet
			LoomFilterDataByTypeNodeSettings.eTargetType.SurfaceData:
				match_found = in_data.kind == LoomData.Kind.Surface
			LoomFilterDataByTypeNodeSettings.eTargetType.VolumeData:
				match_found = in_data.kind == LoomData.Kind.Volume
			LoomFilterDataByTypeNodeSettings.eTargetType.SpatialData:
				match_found = in_data.kind in [ LoomData.Kind.Spline, LoomData.Kind.Surface, LoomData.Kind.Volume ]
	else:
		var has_rotation = in_data.hasStream(LoomData.AttrRotation) or in_data.hasStream(LoomData.AttrRotationQuat)
		var has_points = in_data.hasStream(LoomData.AttrPosition) and has_rotation and in_data.hasStream(LoomData.AttrSize)
		var has_splines = in_data.hasStream("node") and in_data.streams["node"].data_type == LoomData.DataType.NodePath

		if target == LoomFilterDataByTypeNodeSettings.eTargetType.PointData:
			match_found = has_points
		elif target == LoomFilterDataByTypeNodeSettings.eTargetType.SplineData:
			match_found = has_splines
		elif target == LoomFilterDataByTypeNodeSettings.eTargetType.AttributeSet:
			match_found = not has_points and not has_splines and in_data.streams.size() > 0
		elif target == LoomFilterDataByTypeNodeSettings.eTargetType.SpatialData:
			match_found = has_splines

	_route( in_data, match_found )

func _route( in_data : LoomData.Data, match_found : bool ) -> void:
	var empty_data = LoomData.Data.new()
	if match_found:
		set_output(0, in_data)
		set_output(1, empty_data)
	else:
		set_output(0, empty_data)
		set_output(1, in_data)
