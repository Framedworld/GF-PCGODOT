@tool
class_name LoomSortNodeSettings
extends LoomNodeSettings
## Settings of the Sort node.

@export_group("Sort")

## Stream whose values give the order of the points (Float, Int or String).
@export var sort_by : String
## Off: smallest value first. On: largest value first.
@export var sort_descending : bool = false

func _init():
	super._init()
	resource_name = "Sort Settings"
