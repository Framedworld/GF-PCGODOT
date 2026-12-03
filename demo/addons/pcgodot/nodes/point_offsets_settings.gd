@tool
extends LoomNodeSettings

@export_group("Point Offsets")

## One child point is created per entry, displaced from the anchor by this amount.
@export var offsets : Array[Vector3] = [Vector3.ZERO]
## Euler rotation in degrees of each child. A shorter list repeats its last entry.
@export var rotations : Array[Vector3] = [Vector3.ZERO]
## Size of each child. A shorter list repeats its last entry.
@export var sizes : Array[Vector3] = [Vector3.ONE]
## On: offsets follow the orientation of the anchor. Off: offsets are world-space vectors.
@export var local_space : bool = true
## On: the child rotation is applied on top of the anchor orientation. Off: the angles are simply added to the anchor's angles.
@export var combine_rotation : bool = true
## Multiplies each offset by the size of the anchor.
@export var scale_offsets_by_anchor_size : bool = false
## Multiplies each child size by the size of the anchor.
@export var inherit_anchor_size : bool = false
## Int attribute that records which anchor a child belongs to. Empty: not written.
@export var parent_index_attribute : String = "parent_index"
## Int attribute that records which entry of the offsets list made the child. Empty: not written.
@export var offset_index_attribute : String = "offset_index"
## String attribute holding the label of the child's offset entry, or the entry number when there is no label. Empty: not written.
@export var label_attribute : String = "offset_label"
## Optional names for the entries of the offsets list, in the same order.
@export var labels : Array[String] = []

func _init():
	super._init()
	resource_name = "Point Offsets Settings"
