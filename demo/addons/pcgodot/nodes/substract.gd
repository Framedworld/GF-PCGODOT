@tool
extends LoomNodeBase
## Boolean operation between two point sets, using each point's box (position
## and size). Outputs the points of A that touch no point of B (subtraction)
## or, in the other mode, the points of A that touch at least one (intersection).

func _init():
	meta_node = {
		"title" : "Substract",
		"category" : "Spatial",
		"settings" : LoomSubtractSettings,
		"ins" : [{ "label": "In A" }, { "label": "In B" }],
		"outs" : [{ "label" : "Out" }],
		"hide_inputs" : true,
		"tooltip" : "Boolean subtraction: removes the points of A that overlap a point of B.\nThe operation setting can turn it into an intersection, which keeps only the points of A that overlap a point of B.",
	}

func getTitle() -> String:
	return "Intersection" if _keeps_overlapping() else "Substract"

func execute( _ctx : LoomData.EvaluationContext ):
	var set_a : LoomData.Data = get_input( 0 )
	var set_b : LoomData.Data = get_input( 1 )
	if set_a == null:
		setError( "Input A not found" )
		return
	if set_b == null:
		setError( "Input B not found" )
		return

	# The boxes of A go into the index; the boxes of B are then tested against
	# it, and the index answers with the rows of A to keep.
	var boxes_of_a = LoomAccel.box_index()
	boxes_of_a.insert( _centers( set_a ), _extents( set_a ) )
	var surviving_rows : PackedInt32Array = boxes_of_a.query( _centers( set_b ), _extents( set_b ), _keeps_overlapping() )
	set_output( 0, set_a.filter( surviving_rows ) )

## True in intersection mode, false in subtraction mode.
func _keeps_overlapping() -> bool:
	return settings.operation != LoomSubtractSettings.eOperation.A_Minus_B

static func _centers( data : LoomData.Data ) -> PackedVector3Array:
	return data.getVector3Container( LoomData.AttrPosition )

static func _extents( data : LoomData.Data ) -> PackedVector3Array:
	return data.getVector3Container( LoomData.AttrSize )
