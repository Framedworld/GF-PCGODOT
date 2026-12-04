@tool
class_name LoomSpawnNodesNodeSettings
extends LoomNodeSettings

@export_group("Spawn Nodes")

## Name of Godot Node class to spawn.
@export var node_class : String = "OmniLight3D"
## List of alternative Node class names to select from.
@export var node_class_variants : Array[String] = []
## Custom index selector attribute name.
@export var node_selector_attribute : String = ""
## If enabled, picks class variants randomly per point.
@export var randomize_node_variants : bool = false
## Scene tree parent path under which spawned nodes are grouped, relative to
## the owner. Empty: the owner itself.
## The path may lead outside the owner ("../Props", "/root/Main/Props"):
## instances can be added anywhere in the scene the graph runs in.
@export var spawn_parent_path : String = ""
## If enabled, deletes previously spawned node instances.
@export var clear_previous_instances : bool = true
## Node inside each spawned node that receives assign_attributes. Empty, or a
## path that does not resolve: the spawned node itself. The path must stay
## inside the spawned node ("../" and absolute paths are an error).
@export var assign_target_path : String = ""
## Map of point attributes to set as properties on spawned nodes.
@export var assign_attributes: Dictionary

@export_subgroup("Attribute Overrides")
## Point attribute name -> property path on each spawned node, applied after
## instancing (and after assign_attributes), with type coercion. Paths:
## "light_energy", "position:x" (nested), "Child:visible". A leading ':' forces
## the spawned node itself. Paths only reach nodes inside the spawned node
## ("../Player:position" does not resolve), and script, owner,
## scene_file_path and the flow_owner metadata can't be set.
@export var property_overrides : Dictionary = {}

@export_subgroup("Placement")
## Attribute holding the spawn parent per point (or per data, e.g. "@data.target"
## from Create Target Node): a Node3D reference, or a NodePath/String relative to
## the owner. Empty: spawn_parent_path is used.
@export var spawn_parent_attribute : String = ""
## Reuse this node's spawned nodes from the previous generation (same component,
## same class or script) instead of freeing and recreating them. Needs
## clear_previous_instances. Off by default.
@export var reuse_instances : bool = false

func _init():
	super._init()
	resource_name = "Spawn Nodes Settings"

func exposeParam(name : String) -> bool:
	if name == "node_selector_attribute":
		return node_class_variants.size() > 0 and not randomize_node_variants
	return true

func _get_attribute_selector_props() -> Array[Dictionary]:
	return [
		{ "prop": "spawn_parent_attribute", "port": 0 },
	]
