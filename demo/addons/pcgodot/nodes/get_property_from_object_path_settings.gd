@tool
class_name LoomGetPropertyFromObjectPathNodeSettings
extends LoomNodeSettings

@export_group("Get Property From Object Path")

## Objects to read, one output row each, in order. Node paths are resolved
## from the owner node (relative "Child/Sub", "../Sibling", "%UniqueName",
## absolute "/root/..."), then from the owner's scene root. Paths starting with
## res:// or uid:// are loaded as resources and need no owner. user:// paths
## are refused unless the project setting
## flow_nodes/limits/allow_user_resource_paths is on: a resource file can carry
## a script that runs when it loads, and user:// holds files the game did not
## ship.
@export var object_paths : PackedStringArray = PackedStringArray()
## Properties to read, with the same syntax as Scan Nodes' import_properties:
## "visible", "mesh:size", "material[0]:albedo_color". The attribute is named
## after the last path segment ("size", "albedo_color").
@export var property_paths : Array[ StringName ] = []
## String attribute receiving each row's object path. Empty disables it.
@export var path_attribute : String = "object_path"

func _init():
	super._init()
	resource_name = "Get Property From Object Path Settings"
