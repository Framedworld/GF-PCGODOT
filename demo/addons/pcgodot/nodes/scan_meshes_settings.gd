@tool
class_name LoomScanMeshesNodeSettings
extends LoomNodeSettings

@export_group("Scan Meshes")

## When set, only members of this scene tree group are considered, wherever
## they sit in the tree. Leave empty to walk the scene of the owner instead.
@export var group_name : String
## When set, a mesh instance is kept only if it has a metadata entry with this
## name whose value is true.
@export var required_meta_bool : StringName
## Walk the whole scene. When off, only the direct children of the scene root
## are looked at. Has no effect on a group search.
@export var recursive : bool = true

func _init():
	super._init()
	resource_name = "Scan Meshes Settings"
