@tool
class_name LoomSelectPointsNodeSettings
extends LoomNodeSettings

@export_group("Select Points")

## Share of the input points that is kept, from 0 (none) to 1 (all).
@export_range(0.0, 1.0) var ratio : float = 0.2
## Numeric attribute that biases the choice: the larger a point's value, the likelier it is kept. Empty treats all points alike.
@export var weight_name : String

func _init():
	super._init()
	resource_name = "Select Points Settings"
