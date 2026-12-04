@tool
class_name LoomAssetsNodeSettings
extends LoomNodeSettings
## Settings of the Assets node.

@export_group("Assets")

## The rows of the table. Each entry is a LoomUserResourceData (usually a
## project subclass); its exported properties become the output attributes.
@export var assets : Array[ LoomUserResourceData ] = []

func _init():
	super._init()
	resource_name = "Assets Settings"
