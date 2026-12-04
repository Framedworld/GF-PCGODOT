@tool
class_name LoomAddAttributeNodeSettings
extends LoomNodeSettings
## Settings of the Add Attribute node: the attribute's name, where it lives,
## its type, and one constant per supported type (only the constant of the
## selected type is shown and used).

@export_group("Add Attribute")

## Where the new attribute is stored. Mirrors the @Points / @Data domains of
## Unreal's PCG.
enum eDomain {
	## One value per point: a stream as long as the input, filled with the constant.
	PerPoint,
	## One value for the whole Data, kept in its `data_attrs` and read
	## downstream with the "@data.<name>" selector.
	PerData,
}

## Name of the attribute to create.
@export var name : String = "new_attr"
## Whether the attribute is a per-point stream or a single value of the Data.
@export var domain : eDomain = eDomain.PerPoint
## Type of the attribute. It also decides which of the constants below is used.
@export var data_type : LoomData.DataType = LoomData.DataType.Float:
	set(new_value):
		data_type = new_value
		# The inspector shows a different constant for each type.
		notify_property_list_changed()

## Value written when the type is Bool.
@export var cte_bool: bool = false
## Value written when the type is Int.
@export var cte_int : int = 0
## Value written when the type is Float.
@export var cte_float : float = 0.0
## Value written when the type is Vector.
@export var cte_vector : Vector3 = Vector3.ZERO
## Value written when the type is Color.
@export var cte_color : Color = Color.WHITE
## Value written when the type is Resource.
@export var cte_resource : Resource
## Value written when the type is String.
@export var cte_string : String = ""
## Value written when the type is Quaternion.
@export var cte_quaternion : Quaternion = Quaternion.IDENTITY
## Value written when the type is Vector2.
@export var cte_vector2 : Vector2 = Vector2.ZERO
## Value written when the type is Vector4.
@export var cte_vector4 : Vector4 = Vector4.ZERO
## Value written when the type is Transform.
@export var cte_transform : Transform3D = Transform3D.IDENTITY
## Value written when the type is Int64.
@export var cte_int64 : int = 0
## Value written when the type is Double.
@export var cte_double : float = 0.0

func _init():
	super._init()
	resource_name = "Add Attribute"

## Hides every constant except the one that belongs to the selected type. With
## a data type that has no constant, all of them are hidden and the other
## properties (the data type among them) stay visible.
func exposeParam( param_name : String ) -> bool:
	if not param_name.begins_with( "cte_" ):
		return true
	var type_key = LoomData.DataType.find_key( data_type )
	return type_key != null and param_name == "cte_" + String( type_key ).to_lower()
