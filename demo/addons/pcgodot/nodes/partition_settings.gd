@tool
class_name LoomPartitionNodeSettings
extends LoomNodeSettings

@export_group("Partition")

## Attribute whose distinct values define the groups.
@export var attribute_name : String = "@last"
## Optional Int attribute that numbers the groups (0, 1, 2, ...) on their points. Empty: not written.
@export var out_partition_attribute : String

func _init():
	super._init()
	resource_name = "Partition"
