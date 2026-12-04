@tool
class_name LoomSnapToGridNodeSettings
extends LoomNodeSettings

@export_group("Snap to Grid")
## Step per axis for positions, and for rotation or scale when their own step is zero.
@export var grid_size: Vector3 = Vector3.ONE * 2.0
## Round positions to the step.
@export var snap_position: bool = true
## Round rotations (Euler degrees) to the step.
@export var snap_rotation: bool = false:
	set(value):
		snap_rotation = value
		notify_property_list_changed()
## Round sizes to the step.
@export var snap_scale: bool = false:
	set(value):
		snap_scale = value
		notify_property_list_changed()
## Rotation step per axis, in degrees. All zero: use grid_size.
@export var rotation_grid_size: Vector3 = Vector3.ZERO
## Size step per axis. All zero: use grid_size.
@export var scale_grid_size: Vector3 = Vector3.ZERO

func exposeParam(name : String) -> bool:
	if name == "rotation_grid_size":
		return snap_rotation
	if name == "scale_grid_size":
		return snap_scale
	return true

func _init():
	super._init()
	resource_name = "Snap to Grid Settings"
