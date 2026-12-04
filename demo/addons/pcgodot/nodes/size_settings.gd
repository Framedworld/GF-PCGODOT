@tool
class_name LoomSizeNodeSettings
extends LoomNodeSettings

@export_group("Size")

## Name of the Int attribute that holds the count.
@export var out_name : String = "count"

func _init():
	super._init()
	resource_name = "Size Settings"
