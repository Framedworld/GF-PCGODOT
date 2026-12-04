@tool
class_name LoomRemoveAttributeNodeSettings
extends LoomNodeSettings
## Settings of the Remove Attributes node.

@export_group("Remove Attribute")

## Stream names the node acts on. Each must be the exact name of a stream.
@export var names : Array[String] = []
## Off: the listed streams are deleted. On: the listed streams are the only ones kept.
@export var keep_selected_attributes : bool = false

func _init():
	super._init()
	resource_name = "Remove Attribute Settings"
