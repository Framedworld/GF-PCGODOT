@tool
class_name LoomSelectNodeSettings
extends LoomNodeSettings
## Settings of the Select node, which forwards input A or input B.

@export_group("Select")

## Off forwards input A, on forwards input B.
@export var select_b: bool = false
## Take the choice from an attribute of the input instead of from `select_b`.
@export var use_attribute: bool = false
## Attribute whose first value makes the choice (true forwards B). Used only with `use_attribute`.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Select Settings"
