@tool
class_name LoomRelaxNodeSettings
extends LoomNodeSettings

@export_group("Relax")

## Upper limit on the number of passes. Relaxation stops sooner once nothing moves.
@export var num_iterations := 10
## How far overlapping points are pushed in one pass.
@export var strength := 0.5
## Extra clearance added to the distance at which two points start to repel.
@export var padding := 0.0

func _init():
	super._init()
	resource_name = "Relax Settings"
