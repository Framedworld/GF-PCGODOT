@tool
class_name LoomSanityCheckNodeSettings
extends LoomNodeSettings
## Settings of the Sanity Check Point Data node.

@export_group("Sanity Check")

## Numeric attribute to check. Empty: nothing is checked.
@export var attribute_name: String = "density"
## Smallest value that passes.
@export var min_value: float = 0.0
## Largest value that passes.
@export var max_value: float = 1.0

func _init():
	super._init()
	resource_name = "Sanity Check Settings"
