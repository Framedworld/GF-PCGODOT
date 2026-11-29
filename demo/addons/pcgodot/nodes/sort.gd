@tool
extends LoomNodeBase

func _init():
	meta_node = {
		"title" : "Sort",
		"settings" : SortNodeSettings,
		"aliases" : ["Sort Points", "Sort Attributes"],
		"category" : "Utility",
		"ins" : [{"label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"hide_inputs" : true,
		"tooltip" : "Reorders the points based on the values of stream (Float, Int or String).",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input( 0, ctx )
	if in_data == null:
		return
	var sA = in_data.findStream( settings.sort_by )
	if sA == null:
		setError( "Sort attribute '%s' not found" % [settings.sort_by])
		return
	var indices : PackedInt32Array
	if sA.data_type in [LoomData.DataType.Float, LoomData.DataType.Int, LoomData.DataType.String]:
		indices = LoomAccel.sort_order( sA.container )
	else:
		setError( "Unsupported sort data type: %d" % sA.data_type )
		return

	if settings.sort_descending:
		indices.reverse()
		
	var out_data = in_data.filter( indices )
	set_output( 0, out_data )
