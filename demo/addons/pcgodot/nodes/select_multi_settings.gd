@tool
class_name LoomSelectMultiNodeSettings
extends LoomNodeSettings
## Settings of the Select (Multi) node, which forwards one of four inputs.

@export_group("Select Multi")

## Number of the input to forward, 0 to 3.
@export var index: int = 0
## Take the input number from an attribute instead of from `index`.
@export var use_attribute: bool = false
## Attribute whose first value is the input number. Used only with `use_attribute`.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Select Multi Settings"
