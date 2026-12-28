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
		"settings" : LoomAddAttributeNodeSettings,
		"ins" : [{ "label": "In", "optional": true }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Adds an attribute with a constant value to the input data.\nWith no input connected, the output is a new data with one entry that holds only this attribute.\nThat is on purpose: chaining several Add Attribute nodes this way builds a one-row attribute set.\nAn input that is connected but has no entries stays empty.",
		"aliases" : ["Add Attribute", "Create Attribute"],
		"category" : "Metadata",
	}

func getTitle() -> String:
	return "%s - %s" % [ settings.name, LoomData._data_type_label( settings.data_type ) ]

## Only the constant of the selected data type can be driven from a port.
func exposedAsInputNode( prop ):
	if not prop.name.begins_with( "cte_" ):
		return false
	return _TYPES_WITH_CONSTANT.has( settings.data_type ) and prop.name == _constant_property()

func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	# A different data type exposes a different constant, so the ports change.
	if prop_name == "data_type":
		initFromScript()

func execute( ctx : LoomData.EvaluationContext ):
	if settings.name.strip_edges() == "":
		setError( "Attribute name can't be empty" )
		return
	var type_label : String = LoomData._data_type_label( settings.data_type )
	if LoomData.DataType.find_key( settings.data_type ) == null or settings.data_type == LoomData.DataType.Invalid:
		setError( "Attribute '%s' has no valid data type: choose a data type" % settings.name )
		return
	if not _TYPES_WITH_CONSTANT.has( settings.data_type ):
		setError( "Data type %s is not supported by Add Attribute" % type_label )
		return

	# The constant comes from its port when one is connected and from the
	# settings otherwise. A wired value can be of any type, so it is checked
	# (and converted where that is harmless) before it is written.
	var raw = getSettingValue( ctx, _constant_property() )
	var stored : Array = _to_stored_form( raw )
	if stored.is_empty():
		setError( "Attribute '%s' expects a %s constant but received a %s" % [ settings.name, type_label, _value_type_name( raw ) ] )
		return
	var constant = stored[ 0 ]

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
	var per_data : bool = settings.domain == LoomAddAttributeNodeSettings.eDomain.PerData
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

## Settings property holding the constant of the selected data type. Only
## meaningful for the types listed in _TYPES_WITH_CONSTANT.
func _constant_property() -> String:
	return "cte_" + LoomData._data_type_label( settings.data_type ).to_lower()

## `value` as the stream container of the selected type stores it, wrapped in
## a one-element array; an empty array when the value cannot stand for that
## type. Numbers convert between each other (Bool, Int, Int64, Float, Double);
## every other type must arrive as itself.
func _to_stored_form( value ) -> Array:
	var is_number : bool = value is bool or value is int or value is float
	match settings.data_type:
		LoomData.DataType.Bool:
			# Bool streams are byte arrays.
			return [ 1 if value else 0 ] if is_number else []
		LoomData.DataType.Int, LoomData.DataType.Int64:
			return [ int( value ) ] if is_number else []
		LoomData.DataType.Float, LoomData.DataType.Double:
			return [ float( value ) ] if is_number else []
		LoomData.DataType.Vector:
			return [ Vector3( value ) ] if value is Vector3 or value is Vector3i else []
		LoomData.DataType.Vector2:
			return [ Vector2( value ) ] if value is Vector2 or value is Vector2i else []
		LoomData.DataType.Vector4:
			return [ Vector4( value ) ] if value is Vector4 or value is Vector4i else []
		LoomData.DataType.Color:
			return [ value ] if value is Color else []
		LoomData.DataType.String:
			return [ String( value ) ] if value is String or value is StringName else []
		LoomData.DataType.Quaternion:
			return [ LoomData.quatToVec4( value ) ] if value is Quaternion else []
		LoomData.DataType.Transform:
			return [ value ] if value is Transform3D else []
		LoomData.DataType.Resource:
			return [ value ] if value == null or value is Resource else []
	return []

## Readable type of `value` for an error message.
static func _value_type_name( value ) -> String:
	if value is Object:
		return value.get_class()
	return type_string( typeof( value ) )
