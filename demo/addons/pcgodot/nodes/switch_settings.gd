@tool
class_name LoomSwitchNodeSettings
extends LoomNodeSettings
## Settings of the Switch node, which sends its input to one of four outputs.

@export_group("Switch")

## Number of the output that receives the input, 0 to 3.
@export var index: int = 0
## Take the output number from an attribute of the input instead of from `index`.
@export var use_attribute: bool = false
## Attribute whose first value is the output number. Used only with `use_attribute`.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Switch Settings"
