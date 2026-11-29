@tool
extends LoomNodeBase
## Puts the points in the order of one of their attributes (a Float, Int or
## String stream), ascending or descending. Every stream is reordered together.

const _SORTABLE_TYPES : Array[int] = [
	LoomData.DataType.Float,
	LoomData.DataType.Int,
	LoomData.DataType.String,
]

func _init():
	meta_node = {
		"title" : "Sort",
		"settings" : SortNodeSettings,
		"aliases" : ["Sort Points", "Sort Attributes"],
		"category" : "Utility",
		"ins" : [{"label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"hide_inputs" : true,
		"tooltip" : "Reorders the points by the values of one stream, which must be Float, Int or String.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source == null:
		return

	var key_stream = source.findStream( settings.sort_by )
	if key_stream == null:
		setError( "Sort attribute '%s' not found" % [ settings.sort_by ] )
		return
	if not _SORTABLE_TYPES.has( key_stream.data_type ):
		setError( "Unsupported sort data type: %d" % key_stream.data_type )
		return

	# Descending is the ascending order read backwards, so points with equal
	# keys come out in reverse of their input order.
	var order : PackedInt32Array = LoomAccel.sort_order( key_stream.container )
	if settings.sort_descending:
		order.reverse()
	set_output( 0, source.filter( order ) )
