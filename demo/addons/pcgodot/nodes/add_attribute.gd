@tool
extends LoomNodeBase
## Adds an attribute holding one constant value to the incoming Data, either as
## a per-point stream (every point gets the value) or as a single per-data
## value. With nothing connected it starts a new one-row Data, so a chain of
## these nodes builds an attribute set from scratch.

## The data types that have a matching `cte_<type>` property in the settings.
const _TYPES_WITH_CONSTANT : Array[int] = [
	LoomData.DataType.Bool,
	LoomData.DataType.Int,
	LoomData.DataType.Float,
	LoomData.DataType.Vector,
	LoomData.DataType.Color,
	LoomData.DataType.String,
	LoomData.DataType.Resource,
	LoomData.DataType.Quaternion,
	LoomData.DataType.Vector2,
	LoomData.DataType.Vector4,
	LoomData.DataType.Transform,
	LoomData.DataType.Int64,
	LoomData.DataType.Double,
]

func _init():
	meta_node = {
		"title" : "Add Attribute",
		"settings" : AddAttributeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Adds an attribute with a constant value to the input data.\nWith no input connected, the output is a new data with one entry that holds only this attribute.\nThat is on purpose: chaining several Add Attribute nodes this way builds a one-row attribute set.\nAn input that is connected but has no entries stays empty.",
		"aliases" : ["Add Attribute", "Create Attribute"],
		"category" : "Metadata",
	}

func getTitle() -> String:
	return "%s - %s" % [ settings.name, LoomData.DataType.keys()[ settings.data_type ] ]

## Only the constant of the selected data type can be driven from a port.
func exposedAsInputNode( prop ):
	if not prop.name.begins_with( "cte_" ):
		return false
	var type_label : String = LoomData.DataType.keys()[ settings.data_type ]
	return prop.name == "cte_" + type_label.to_lower()

func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	# A different data type exposes a different constant, so the ports change.
	if prop_name == "data_type":
		initFromScript()

func execute( ctx : LoomData.EvaluationContext ):
	if settings.name.strip_edges() == "":
		setError( "Attribute name can't be empty" )
		return
	var type_label : String = LoomData.DataType.keys()[ settings.data_type ]
	if not _TYPES_WITH_CONSTANT.has( settings.data_type ):
		setError( "Data type %s is not supported by Add Attribute" % type_label )
		return

	# The constant comes from its port when one is connected and from the
	# settings otherwise; a few types are stored in another form than they
	# are edited in.
	var constant = getSettingValue( ctx, "cte_" + type_label.to_lower() )
	match settings.data_type:
		LoomData.DataType.Bool:
			constant = 1 if constant else 0
		LoomData.DataType.Quaternion:
			constant = LoomData.quatToVec4( constant )
		LoomData.DataType.Int64:
			constant = int( constant )
		LoomData.DataType.Double:
			constant = float( constant )

	var values = LoomData.Data.newContainerOfType( settings.data_type )
	if values == null:
		setError( "Failed to create a container of type %s" % type_label )
		return

	# No input at all is the start of a schema row: one entry. A connected
	# input keeps its own entry count, even when that count is zero.
	var upstream : LoomData.Data = get_optional_input( 0 )
	var result : LoomData.Data = upstream.duplicate() if upstream else LoomData.Data.new()
	var entry_count : int = upstream.size() if upstream else 1

	# A name starting with the per-data prefix makes registerStream() store the
	# first element as a value of the Data itself, so one element is all it needs.
	var per_data : bool = settings.domain == AddAttributeNodeSettings.eDomain.PerData
	var attribute_name : String = settings.name
	if per_data:
		attribute_name = LoomData.DataAttrPrefix + attribute_name
	values.resize( 1 if per_data else entry_count )
	values.fill( constant )

	var refusal = result.registerStream( attribute_name, values, settings.data_type )
	if refusal:
		setError( refusal )
		return
	set_output( 0, result )
