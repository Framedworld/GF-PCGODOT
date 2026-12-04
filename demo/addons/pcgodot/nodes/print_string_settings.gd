@tool
class_name LoomPrintStringNodeSettings
extends LoomNodeSettings
## Settings of the Print String node.

@export_group("Print String")

## Printed in front of every line this node logs.
@export var prefix_message: String = "Log:"
## Attribute whose values are printed. Empty: the number of points is printed.
@export var attribute_to_print: String = ""

func _init():
	super._init()
	resource_name = "Print String Settings"
