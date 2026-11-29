@tool
extends LoomNodeBase

# UE PCG parity: Get Spline Data. Collects Path3D nodes and outputs spline
# spatial data (LoomSplineShape on Data.shape, zero points) instead of the
# `node` reference stream scan_splines emits. Shape-aware consumers
# (sample_spline, difference/intersection/union, to_point, filter_data_by_type,
# get_bounds) read the shape; scan_splines keeps working for legacy graphs.
# Each Data also carries @data attributes: spline_length, spline_closed, source.

const GetSplineDataSettings = preload("res://addons/pcgodot/nodes/get_spline_data_settings.gd")

func _init():
	meta_node = {
		"title" : "Get Spline Data",
		"settings" : GetSplineDataSettings,
		"aliases" : ["Get Spline Data", "Spline Data"],
		"category" : "Input",
		"scans_scene" : true,
		"ins" : [],
		"outs" : [{ "label" : "Out", "data_type" : LoomData.DataType.NodePath }],	# pin colour of the legacy Path3D stream
		"tooltip" : "Collects Path3D nodes as spline data (a copied curve + transform per Data).\nFeeds Sample Spline, To Point and the spatial set operations (a spline acts as a tube of 'tube_half_width').",
	}

func _paths( ctx : LoomData.EvaluationContext ) -> Array:
	var owner_node = ctx.owner if ctx != null else null
	return LoomSpatialSources.collect( owner_node, str( getSettingValue( ctx, "group_name", "" ) ), bool( getSettingValue( ctx, "recursive", true ) ), settings.required_meta_bool,
		func( n ): return n is Path3D and n.curve != null )

func computeSceneFingerprint( ctx : LoomData.EvaluationContext ) -> Variant:
	if ctx == null or ctx.owner == null:
		return null
	return LoomSpatialSources.fingerprint( ctx.owner, _paths( ctx ) )

static func spline_data( shape : LoomSplineShape, source : String ) -> LoomData.Data:
	var d := LoomData.Data.from_shape( shape )
	d.set_data_attr( "spline_length", shape.get_length(), LoomData.DataType.Float )
	d.set_data_attr( "spline_closed", shape.closed, LoomData.DataType.Bool )
	d.set_data_attr( "source", source, LoomData.DataType.String )
	return d

func execute( ctx : LoomData.EvaluationContext ):
	if reportMissingOwner( ctx ) or ctx == null or ctx.owner == null:
		var empty := LoomData.Data.new()
		empty.kind = LoomData.Kind.Spline
		set_output( 0, empty )
		return
	var half_width : float = getSettingValue( ctx, "tube_half_width", 1.0 )
	var steep : float = getSettingValue( ctx, "tube_steepness", 1.0 )
	var shapes : Array = []
	var names : Array = []
	for path in _paths( ctx ):
		var s := LoomSplineShape.from_path( path, half_width, steep )
		if s == null:
			continue
		shapes.append( s )
		names.append( String( path.name ) )
	if shapes.is_empty():
		var none := LoomData.Data.new()
		none.kind = LoomData.Kind.Spline
		set_output( 0, none )
		return
	if settings.output_mode == GetSplineDataSettings.eOutputMode.Merged:
		# Union by maximum (UE union density): a Binary union would be 1 wherever any
		# operand is > 0 and erase the steepness falloff of soft sources.
		var merged := LoomData.Data.from_shape( LoomCompositeShape.union_of( shapes, LoomSpatial.DENSITY_MINIMUM ) )
		merged.set_data_attr( "spline_count", shapes.size(), LoomData.DataType.Int )
		set_output( 0, merged )
		return
	for i in range( shapes.size() ):
		set_output( 0, spline_data( shapes[i], names[i] ) )
