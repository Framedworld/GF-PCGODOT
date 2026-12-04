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
		"settings" : LoomSortNodeSettings,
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

	var order : PackedInt32Array = LoomAccel.sort_order( key_stream.container )
	if settings.sort_descending:
		order = _descending( order, key_stream.container )
	set_output( 0, source.filter( order ) )

## The descending counterpart of the ascending order `ascending` of `keys`.
## The groups of equal keys are visited from the last to the first, and inside
## a group the points keep their input order, as they do when sorting upward.
static func _descending( ascending : PackedInt32Array, keys ) -> PackedInt32Array:
	var result := PackedInt32Array()
	var group_end : int = ascending.size()
	while group_end > 0:
		var group_start : int = group_end - 1
		while group_start > 0 and _same_key( keys[ ascending[ group_start - 1 ] ], keys[ ascending[ group_start ] ] ):
			group_start -= 1
		result.append_array( ascending.slice( group_start, group_end ) )
		group_end = group_start
	return result

## Equality for sort keys. NaN equals NaN here so that all the NaN values of a
## Float stream form one group.
static func _same_key( a, b ) -> bool:
	if a is float and b is float and is_nan( a ) and is_nan( b ):
		return true
	return a == b
