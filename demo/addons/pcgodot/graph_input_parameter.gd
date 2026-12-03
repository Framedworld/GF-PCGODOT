@tool
class_name LoomGraphParameter
extends Resource

## One input or output parameter of a graph: a name, a data type and, for
## inputs, the default value used when the caller passes none. The default
## lives in the `cte_*` property matching `data_type`; the others are ignored.

@export var name : String = "arg_name"
@export var data_type : LoomData.DataType = LoomData.DataType.Float:
	set(new_value):
		data_type = new_value
		emit_changed()
		notify_property_list_changed()

@export var cte_bool: bool = false
@export var cte_int: int = 0
@export var cte_float : float = 0.0
@export var cte_vector : Vector3 = Vector3.ZERO
@export var cte_resource : Resource
@export var cte_string : String = ""
# Extended types. Each property is named "cte_" + the lowercase DataType key,
# which is how the inspector plugin shows only the one matching data_type.
# Default values are not written to .tres files, so graphs saved before these
# properties existed load unchanged.
@export var cte_color : Color = Color.WHITE
@export var cte_quaternion : Quaternion = Quaternion.IDENTITY
@export var cte_vector2 : Vector2 = Vector2.ZERO
@export var cte_vector4 : Vector4 = Vector4.ZERO
@export var cte_transform : Transform3D = Transform3D.IDENTITY
## 64-bit integer (GDScript ints are 64-bit; stored in a PackedInt64Array).
@export var cte_int64 : int = 0
## Double precision real (GDScript floats are 64-bit; stored in a PackedFloat64Array).
@export var cte_double : float = 0.0

## The `cte_*` property that holds the default value of each data type.
const _VALUE_PROPERTIES := {
	LoomData.DataType.Bool: "cte_bool",
	LoomData.DataType.Int: "cte_int",
	LoomData.DataType.Float: "cte_float",
	LoomData.DataType.Vector: "cte_vector",
	LoomData.DataType.Resource: "cte_resource",
	LoomData.DataType.String: "cte_string",
	LoomData.DataType.Color: "cte_color",
	LoomData.DataType.Quaternion: "cte_quaternion",
	LoomData.DataType.Vector2: "cte_vector2",
	LoomData.DataType.Vector4: "cte_vector4",
	LoomData.DataType.Transform: "cte_transform",
	LoomData.DataType.Int64: "cte_int64",
	LoomData.DataType.Double: "cte_double",
}

## Name of the property that holds the default value of `type`, or "" when the
## type has no constant (NodeMesh, NodePath, Invalid).
static func value_property_name( type : int ) -> String:
	return _VALUE_PROPERTIES.get( type, "" )

## The default value for the current `data_type`; null when the type has none.
func get_default_value():
	var property := value_property_name( data_type )
	return null if property.is_empty() else get( property )
