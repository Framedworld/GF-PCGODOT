@tool
class_name LoomSpawnScenesNodeSettings
extends LoomNodeSettings
## Settings of the Spawn Scenes node.

@export_group("Spawn Scenes")

## Scene instantiated on every point when nothing below picks another one.
@export var scene : PackedScene
## Resource attribute holding the PackedScene of each point. Points without a
## scene there fall back to the variants or to `scene`.
@export var scene_attribute : String
## Scenes to alternate between. Without a selector or randomizing, points take
## them in turn.
@export var scene_variants : Array[PackedScene] = []
## Relative weight of each variant, in the same order. Missing weights count 1.
@export var scene_variant_weights : Array[float] = []
## Attribute choosing the variant of each point: an Int is the variant index,
## a Float in 0..1 a position along the weights.
@export var scene_selector_attribute : String = ""
## Pick the variant of each point at random, by weight.
@export var randomize_scene_variants : bool = false
## Node path, relative to the owner, of the node the instances are added to.
## Empty: the owner itself.
## The path may lead outside the owner ("../Props", "/root/Main/Props"):
## instances can be added anywhere in the scene the graph runs in.
@export var spawn_parent_path : String = ""
## Remove what this node spawned in the previous generation before spawning.
@export var clear_previous_instances : bool = true
## Node inside each instance that receives assign_attributes. Empty: the
## instance root. The path must stay inside the instance ("../" and absolute
## paths are an error).
@export var assign_target_path : String = ""
## Property name -> point attribute. Each property is set to the point's value
## of the attribute, as is.
@export var assign_attributes: Dictionary

@export_subgroup("Attribute Overrides")
## Point attribute -> property path on the instance, the counterpart of
## Unreal's Spawn Actor property overrides. Applied after assign_attributes,
## converting the value to the property's type. Paths may be plain
## ("light_energy"), nested ("position:x"), on a child
## ("Child/Light:light_energy") or on a unique-name node
## ("%Mesh:material_override:albedo_color"); a leading ':' means the instance
## root. Paths only reach nodes inside the instance ("../Player:position" does
## not resolve), and script, owner, scene_file_path and the flow_owner
## metadata can't be set.
@export var property_overrides : Dictionary = {}

@export_subgroup("Placement")
## Attribute giving the parent node per point, or one for the whole data (for
## example "@data.target" written by Create Target Node). Its value is a Node3D
## or a node path relative to the owner. Empty: spawn_parent_path decides.
@export var spawn_parent_attribute : String = ""
## Keep the instances of the previous generation that come from the same
## PackedScene instead of freeing and instantiating them again. A kept instance
## gets its transform, name, assigned attributes and overrides again; any other
## state it picked up at runtime stays. Only with clear_previous_instances.
@export var reuse_instances : bool = false

func _init():
	super._init()
	resource_name = "Spawn Scenes Settings"

## Hides the variant options that have no effect with the current choices.
func exposeParam(name : String) -> bool:
	var has_variants : bool = not scene_variants.is_empty()
	match name:
		"scene_variant_weights":
			return has_variants
		"scene_selector_attribute":
			return has_variants and not randomize_scene_variants
	return true

func _get_attribute_selector_props() -> Array[Dictionary]:
	return [
		{ "prop": "spawn_parent_attribute", "port": 0 },
	]
