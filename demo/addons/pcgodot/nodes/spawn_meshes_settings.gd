@tool
class_name LoomSpawnMeshesNodeSettings
extends LoomNodeSettings
## Settings of the Spawn Meshes node.

@export_group("Spawn Meshes")

## Mesh drawn on every point when nothing below picks another one.
@export var mesh : Mesh = preload( "res://addons/pcgodot/resources/unit_cube.tres" )
## Resource attribute holding the mesh of each point. Points without a mesh
## there fall back to the variants or to `mesh`.
@export var mesh_attribute : String
## Meshes to alternate between. Without a selector or randomizing, points take
## them in turn.
@export var mesh_variants : Array[Mesh] = []
## Relative weight of each variant, in the same order. Missing weights count 1.
@export var mesh_variant_weights : Array[float] = []
## Attribute choosing the variant of each point: an Int is the variant index,
## a Float in 0..1 a position along the weights.
@export var mesh_selector_attribute : String = ""
## Pick the variant of each point at random, by weight. The pick is stable for
## a given seed.
@export var randomize_mesh_variants : bool = false
## Color attribute applied as per-instance color.
@export var color_attribute : String = "color"
## Use color_attribute, when the input has it, to tint the instances.
@export var use_vertex_colors : bool = true
## Node path, relative to the owner, of the node the instances are added to.
## Empty: the owner itself.
## The path may lead outside the owner ("../Props", "/root/Main/Props"):
## instances can be added anywhere in the scene the graph runs in.
@export var spawn_parent_path : String = ""
## Remove what this node spawned in the previous generation before spawning.
@export var clear_previous_instances : bool = true

@export_subgroup("Mesh Entries")
## Mesh entries, the counterpart of Unreal's Static Mesh Spawner entries: each
## has its own mesh, weight, material, shadow mode, visibility range, layers,
## GI mode, custom data and collision. As soon as the list has an entry it
## replaces mesh, mesh_attribute and mesh_variants as the source of meshes.
@export var mesh_entries : Array[LoomMeshSpawnEntry] = []
## How a point chooses its entry: at random by weight (stable per point), by an
## index attribute, by a name attribute, or in turn by point index.
@export var entry_selection : LoomSpawnUtil.eEntrySelection = LoomSpawnUtil.eEntrySelection.Weighted
## The attribute the Attribute Index and Attribute Name selections read.
@export var entry_attribute : String = ""

@export_subgroup("Placement")
## Attribute giving the parent node per point, or one for the whole data (for
## example "@data.target" written by Create Target Node). Its value is a Node3D
## or a node path relative to the owner. Empty: spawn_parent_path decides.
@export var spawn_parent_attribute : String = ""
## Keep the MultiMeshInstance3D nodes of the previous generation and refill
## them when the mesh, material and render settings still match, instead of
## freeing and recreating them. Only with clear_previous_instances.
@export var reuse_instances : bool = false

func _init():
	super._init()
	resource_name = "Spawn Meshes Settings"

## Hides the options that have no effect with the current choices.
func exposeParam(name : String) -> bool:
	var has_variants : bool = not mesh_variants.is_empty()
	var has_entries : bool = not mesh_entries.is_empty()
	match name:
		"mesh_variant_weights":
			return has_variants
		"mesh_selector_attribute":
			return has_variants and not randomize_mesh_variants
		"entry_selection":
			return has_entries
		"entry_attribute":
			return has_entries and entry_selection in [ LoomSpawnUtil.eEntrySelection.AttributeIndex, LoomSpawnUtil.eEntrySelection.AttributeName ]
	return true

func _get_attribute_selector_props() -> Array[Dictionary]:
	return [
		{ "prop": "entry_attribute", "port": 0 },
		{ "prop": "spawn_parent_attribute", "port": 0 },
	]
