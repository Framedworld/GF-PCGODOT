@tool
class_name LoomScanNodesNodeSettings
extends LoomNodeSettings

@export_group("Scan Nodes")

## When set, only members of this scene tree group are considered, wherever
## they sit in the tree. Leave empty to walk the scene of the owner instead.
@export var group_name : String
## Keeps only the nodes whose name matches this pattern. Case is ignored;
## * stands for any run of characters and ? for a single one.
@export var filter_by_name : String
## Keeps only the nodes of this engine class or of a class derived from it.
@export var filter_by_class_name : String
## Walk the whole scene. When off, only the direct children of the scene root
## are looked at. Has no effect on a group search.
@export var recursive : bool = true
## Adds an attribute for every metadata entry found on the scanned nodes.
@export var import_metadata : bool = false
## Property paths to read from every node into attributes. Use ':' to step
## into a sub-object, as in mesh:size.
@export var import_properties : Array[ StringName ]
## Places each point on the centre of its node's bounding box and sizes it to
## that box, instead of using the node's origin and scale.
@export var size_to_bounds : bool = false

func _init():
	super._init()
	resource_name = "Scan Nodes Settings"
