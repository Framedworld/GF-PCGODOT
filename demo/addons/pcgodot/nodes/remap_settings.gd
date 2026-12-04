@tool
class_name LoomRemapNodeSettings
extends LoomNodeSettings

@export_group("Remap")

## Float attribute to read.
@export var in_name : String = "density"
## Attribute to write. '@in_name' overwrites the attribute that was read.
@export var out_name : String = "@in_name"
## Maps an input value (horizontal axis) to an output value (vertical axis).
@export var remap_curve : Curve

func _init():
	super._init()
	resource_name = "Remap Settings"
	# Start from the identity mapping: a straight line from (0, 0) to (1, 1).
	var identity := Curve.new()
	identity.add_point(Vector2.ZERO)
	identity.add_point(Vector2.ONE)
	remap_curve = identity
