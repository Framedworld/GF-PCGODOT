@tool
class_name FilterDataByAttributeNodeSettings
extends LoomNodeSettings
## Settings of the Filter Data By Attribute node.

@export_group("Filter Data By Attribute")

## Stream to look for. A data that has a stream with this name goes to 'Inside'.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Filter Data By Attribute Settings"
