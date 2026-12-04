@tool
class_name LoomRandomColorNodeSettings
extends LoomNodeSettings
## Settings of the Random Color node.

const _RANGE_PROPERTIES : Array[String] = [ "hue_min", "hue_max", "sat_min", "sat_max", "val_min", "val_max" ]

@export_group("Random Color")

## Color attribute that receives the result.
@export var out_name : String = "color"
## On: every point gets one of the palette colors. Off: the color is drawn from
## the hue, saturation and value ranges below.
@export var use_palette : bool = true:
	set(value):
		if use_palette != value:
			use_palette = value
			notify_property_list_changed()
## Colors to pick from when use_palette is on.
@export var palette : Array[Color] = [
	Color(1.0, 0.078, 0.576, 1.0), # pink
	Color(0.0, 0.749, 1.0, 1.0),   # cyan
	Color(1.0, 0.843, 0.0, 1.0)    # yellow
]

## Lower end of the hue range.
@export_range(0.0, 1.0) var hue_min : float = 0.0
## Upper end of the hue range.
@export_range(0.0, 1.0) var hue_max : float = 1.0
## Lower end of the saturation range.
@export_range(0.0, 1.0) var sat_min : float = 0.6
## Upper end of the saturation range.
@export_range(0.0, 1.0) var sat_max : float = 1.0
## Lower end of the value (brightness) range.
@export_range(0.0, 1.0) var val_min : float = 0.6
## Upper end of the value (brightness) range.
@export_range(0.0, 1.0) var val_max : float = 1.0

func _init():
	super._init()
	resource_name = "Random Color Settings"

## The inspector shows the palette or the ranges, whichever is in use.
func exposeParam(name : String) -> bool:
	if name == "palette":
		return use_palette
	if _RANGE_PROPERTIES.has( name ):
		return not use_palette
	return true
