@tool
class_name LoomReduceNodeSettings
extends LoomNodeSettings

@export_group("Reduce")

## Attribute to summarise (Float, Int or Vector).
@export var in_name : String
## Start of the three output names (<prefix>_min, _max, _avg). Empty uses the attribute name, with dots turned into underscores.
@export var out_prefix : String

func _init():
	super._init()
	resource_name = "Reduce Settings"
