@tool
extends LoomNodeBase
## Source node that emits one Vector built from three floats. Each component
## comes from the settings unless a value is wired into its port.

func _init():
	meta_node = {
		"title" : "Make Vector",
		"settings" : LoomMakeVectorNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out", "data_type" : LoomData.DataType.Vector }],
		"aliases" : ["Vector Constant", "Make Vec3"],
		"category" : "Utility",
		"tooltip" : "Outputs one Vector value made of the three float values X, Y and Z.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var components : Array = []
	for axis in [ "x", "y", "z" ]:
		components.append( getSettingValue( ctx, axis, 0.0 ) )

	# A canonical attribute of another type (density, seed, ...) cannot hold a
	# Vector: registering it would be refused and leave the output empty.
	var required = LoomData.CANONICAL_ATTRIBUTE_TYPES.get( StringName( settings.out_name ), null )
	if required != null and required != LoomData.DataType.Vector:
		setError( "out_name '%s' is a canonical attribute that must be %s; choose another name for the Vector" % [
			settings.out_name, LoomData._data_type_label( required ) ] )
		return

	var result := LoomData.Data.new()
	var values : PackedVector3Array = result.addStream( settings.out_name, LoomData.DataType.Vector )
	values.append( Vector3( components[ 0 ], components[ 1 ], components[ 2 ] ) )
	set_output( 0, result )
