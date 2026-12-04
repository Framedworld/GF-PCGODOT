@tool
class_name LoomGridNodeSettings
extends LoomNodeSettings

@export_group("Grid")

## How many points the grid has along X.
@export_range( 0, 50 ) var x : int = 3
## How many points the grid has along Y.
@export_range( 0, 50 ) var y : int = 1
## How many points the grid has along Z.
@export_range( 0, 50 ) var z : int = 3
## Gap between neighbouring points, per axis.
@export var step : Vector3 = Vector3( 1.0, 1.0, 1.0 )
## Where the first grid point sits; the grid grows from here.
@export var origin : Vector3 = Vector3.ZERO
## Euler angles in degrees that turn the grid around its origin. Every point gets this rotation too.
@export var rotation : Vector3 = Vector3.ZERO
## Uniform size written to every point. It does not affect the spacing.
@export var size : float = 1.0

func _init():
	super._init()
	resource_name = "Grid Settings"
