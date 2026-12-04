@tool
class_name LoomDecomposeVectorNodeSettings
extends LoomNodeSettings

@export_group("Decompose Vector")
## The name of the vector attribute stream to decompose (Vector2, Vector3, Vector4,
## Quaternion or Color).
@export var in_attribute: String = "position"
## The name of the float attribute stream to store the X component in.
@export var x_attribute: String = "x"
## The name of the float attribute stream to store the Y component in.
@export var y_attribute: String = "y"
## The name of the float attribute stream to store the Z component in.
@export var z_attribute: String = "z"
## The name of the float attribute stream to store the W component in (Vector4, Quaternion and
## Color inputs only; Color components are r, g, b, a).
@export var w_attribute: String = "w"

func _init():
	super._init()
	resource_name = "Decompose Vector Settings"

func _get_attribute_selector_props() -> Array[Dictionary]:
	return [
		{ "prop": "in_attribute", "port": 0 },
	]
