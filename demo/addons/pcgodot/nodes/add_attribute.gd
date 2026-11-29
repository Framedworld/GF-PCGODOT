@tool
extends LoomNodeBase

func _init():
	meta_node = {
		"title" : "Add Attribute",
		"settings" : AddAttributeNodeSettings,
		"ins" : [{ "label": "In" }], 
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Add a new constant stream to the input set\nIf the input is not given a single entry with the constant value is created.\nThis is intentional (schema-row idiom): with nothing connected the output is a 1-point Data holding only this attribute,\nso chained Add Attribute nodes build a one-row attribute set. A connected but empty input stays empty.",
		"aliases" : ["Add Attribute", "Create Attribute"],
		"category" : "Metadata",
	}
	
func getTitle() -> String:
	return "%s - %s" % [ settings.name, LoomData.DataType.keys()[settings.data_type] ]

func exposedAsInputNode( prop ):
	if prop.name.begins_with( "cte_" ):
		var name_lc = LoomData.DataType.keys()[ settings.data_type ].to_lower()
		return prop.name == "cte_" + name_lc
	return false

func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	if prop_name == "data_type":
		initFromScript()

func execute( ctx : LoomData.EvaluationContext ):
	if settings.name.strip_edges() == "":
		setError( "Attribute name can't be empty" )
		return

	var in_data : LoomData.Data = get_optional_input(0)
	var out_data : LoomData.Data
	var out_size := 1
	if in_data:
		out_data = in_data.duplicate()
		out_size = in_data.size()
	else:
		out_data = LoomData.Data.new()

	var new_val
	match settings.data_type:
		LoomData.DataType.Bool:
			new_val = 1 if getSettingValue( ctx, "cte_bool") else 0
		LoomData.DataType.Int:
			new_val = getSettingValue( ctx, "cte_int" )
		LoomData.DataType.Float:
			new_val = getSettingValue( ctx, "cte_float" )
		LoomData.DataType.Vector:
			new_val = getSettingValue( ctx, "cte_vector" )
		LoomData.DataType.Color:
			new_val = getSettingValue( ctx, "cte_color" )
		LoomData.DataType.String:
			new_val = getSettingValue( ctx, "cte_string" )
		LoomData.DataType.Resource:
			new_val = getSettingValue( ctx, "cte_resource" )
		LoomData.DataType.Quaternion:
			new_val = LoomData.quatToVec4( getSettingValue( ctx, "cte_quaternion" ) )
		LoomData.DataType.Vector2:
			new_val = getSettingValue( ctx, "cte_vector2" )
		LoomData.DataType.Vector4:
			new_val = getSettingValue( ctx, "cte_vector4" )
		LoomData.DataType.Transform:
			new_val = getSettingValue( ctx, "cte_transform" )
		LoomData.DataType.Int64:
			new_val = int( getSettingValue( ctx, "cte_int64" ) )
		LoomData.DataType.Double:
			new_val = float( getSettingValue( ctx, "cte_double" ) )
		_:
			setError( "Data type %s is not supported by Add Attribute" % LoomData.DataType.keys()[settings.data_type] )
			return

	var container = out_data.newContainerOfType( settings.data_type )
	if container == null:
		setError( "Failed to create a container of type %s" % LoomData.DataType.keys()[settings.data_type] )
		return

	# Per-Data domain: store a single value into Data.data_attrs (addressable as
	# "@data.<name>") rather than a per-point stream. The "@data." prefix routes
	# registerStream() to the per-data dictionary; a length-1 container is enough.
	var target_name : String = settings.name
	if settings.domain == AddAttributeNodeSettings.eDomain.PerData:
		target_name = LoomData.DataAttrPrefix + settings.name
		container.resize( 1 )
		container.fill( new_val )
	else:
		container.resize( out_size )
		container.fill( new_val )

	var err = out_data.registerStream( target_name, container, settings.data_type )
	if err:
		setError( err )
		return
	set_output( 0, out_data )
