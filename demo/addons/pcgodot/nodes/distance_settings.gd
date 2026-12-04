@tool
class_name LoomDistanceNodeSettings
extends LoomNodeSettings

@export_group("Distance")

## When above zero, distances are divided by this value and capped at 1.0: a point this far away or farther reads 1.0. Zero leaves distances in world units, uncapped.
@export var max_distance : float = 0.0

var HiddenFromThisPoint := true
## Float attribute that receives the distance.
@export var out_name : String = "distance"
## Vector attribute of the In points to measure from.
@export var in_nameA : String = LoomData.AttrPosition
## Vector attribute of the Target points to measure to.
@export var in_nameB : String = LoomData.AttrPosition

func _init():
	super._init()
	resource_name = "Distance Settings"
