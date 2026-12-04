@tool
class_name LoomFilterDataByAttributeNodeSettings
extends LoomNodeSettings
## Settings of the Filter Data By Attribute node.

@export_group("Filter Data By Attribute")

## Attribute to look for: a stream, a per-data attribute or a component such as position.x. A data that has it goes to 'Inside'.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Filter Data By Attribute Settings"
