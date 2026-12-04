@tool
class_name LoomTransformNodeSettings
extends LoomNodeSettings

@export_group("Transform")

## Lower end of the random offset, per axis, in the point's own frame.
@export var offset_min := Vector3(0,0,0)
## Upper end of the random offset.
@export var offset_max := Vector3(0,0,0)
## Lower end of the random rotation, in degrees per axis.
@export var rotation_min := Vector3(0,0,0)
## Upper end of the random rotation.
@export var rotation_max := Vector3(0,0,0)
## On: the random rotation is applied on top of the point's orientation. Off: the angles are added to the point's angles. This concerns the rotation only; the offset is always applied in the point's own frame.
@export var rotation_local_space := false
## Lower end of the random size multiplier.
@export var scale_min := Vector3(1,1,1)
## Upper end of the random size multiplier.
@export var scale_max := Vector3(1,1,1)
## On: one multiplier, taken from the X range, scales all three axes. Off: each axis gets its own.
@export var uniform_scale := true

func _init():
	super._init()
	resource_name = "Transform Settings"
