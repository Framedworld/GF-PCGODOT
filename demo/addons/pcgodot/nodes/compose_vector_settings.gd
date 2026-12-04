@tool
class_name LoomComposeVectorNodeSettings
extends LoomNodeSettings
## Settings of the Compose Vector node, which builds a vector attribute out of
## one scalar attribute per component.

@export_group("Compose Vector")
## Attribute that supplies the X component. Empty uses `default_value.x`.
@export var x_attribute: String = ""
## Attribute that supplies the Y component. Empty uses `default_value.y`.
@export var y_attribute: String = ""
## Attribute that supplies the Z component. Empty uses `default_value.z`.
@export var z_attribute: String = ""
## Components used where no attribute is given for X, Y or Z.
@export var default_value: Vector3 = Vector3.ONE
## Attribute that receives the composed vector.
@export var out_attribute: String = "size"

enum eOutputType {
	## Three components (X, Y, Z). This is what the node always produced before the other types existed.
	Vector,
	## Two components (X, Y).
	Vector2,
	## Four components (X, Y, Z, W).
	Vector4,
}

## Type of the composed attribute: Vector (the default), Vector2 or Vector4.
@export var output_type : eOutputType = eOutputType.Vector
## Attribute that supplies the W component. Only for a Vector4 output.
@export var w_attribute: String = ""
## W component used where no W attribute is given. Only for a Vector4 output.
@export var default_w: float = 0.0

func _init():
	super._init()
	resource_name = "Compose Vector Settings"
