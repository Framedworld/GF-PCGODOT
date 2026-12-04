@tool
class_name LoomSampleSplineNodeSettings
extends LoomNodeSettings

@export_group("Sample Spline")

enum eSamplingMode {
	## Evenly spaced points from one end of the spline to the other.
	Uniform = 0,
	## A fixed number of points at random distances along the spline.
	Random = 1,
}

enum eFillMode {
	## Points on a square grid whose spacing is [member uniform_interval].
	Grid = 0,
	## [member num_random_samples] points at random positions inside the outline.
	Random = 1,
	## Random points that stay at least [member uniform_interval] apart (Poisson disc).
	Poisson = 2,
}

## How points are placed along the spline. Not used while [member fill_curve] is on.
@export var sampling_mode : eSamplingMode = eSamplingMode.Uniform:
	set( new_value ):
		sampling_mode = new_value
		notify_property_list_changed()

## Spacing of the generated points, in world units. Values below 0.1 are treated as 0.1.[br]
## - Along the spline (Uniform): distance between two consecutive points.[br]
## - Grid fill: distance between grid points.[br]
## - Poisson fill: smallest distance allowed between two points.
@export var uniform_interval : float = 0.2
## When on, the spline is read as a closed outline and the area inside it, seen from above (XZ plane), is covered with points.[br]
## When off, the points lie on the spline itself.
@export var fill_curve : bool = false:
	set( new_value ):
		fill_curve = new_value
		notify_property_list_changed()

## Pattern of the points inside the outline. Only used while [member fill_curve] is on.
@export var fill_mode : eFillMode = eFillMode.Grid:
	set( new_value ):
		fill_mode = new_value
		notify_property_list_changed()

## Uniform sampling along the spline only.[br]
## When on, the spacing is adjusted slightly so that the first and last point sit exactly on the two ends of the spline.[br]
## When off, the spacing is exactly [member uniform_interval] and the last point may stop short of the end.
@export var adjust_to_borders : bool = true
## Uniform sampling along the spline only.[br]
## When on, a point is placed halfway between each two consecutive samples instead of on the samples.[br]
## Such a point faces along its stretch of the spline and records the length of that stretch as its Z extent.
@export var sample_segments_centers : bool = false
## Only used while [member fill_curve] is on.[br]
## Name of a float attribute that receives the distance from each point to the nearest point of the outline.[br]
## Leave empty to skip the distance computation.
@export var distance_attribute : String = "distance"
## Number of points per spline for the random modes: [member sampling_mode] Random along the spline,[br]
## or [member fill_mode] Random inside the outline.
@export var num_random_samples : int = 10
## Compatibility switch for graphs made before points had bounds: the sampled
## extent goes into `size` as it used to, and no `bounds_min` / `bounds_max`
## streams are written. Leave off to get unit scale plus bounds.
@export var legacy_scale_from_extent : bool = false

func _init():
	super._init()
	resource_name = "Sample Spline Settings"

## Hides the parameters that the selected combination of modes does not read.
func exposeParam( name : String ) -> bool:
	var random_fill : bool = fill_curve and fill_mode == eFillMode.Random
	match name:
		"fill_mode":
			return fill_curve
		"sample_segments_centers":
			return not fill_curve
		"num_random_samples":
			return random_fill or sampling_mode == eSamplingMode.Random
		"uniform_interval":
			return sampling_mode == eSamplingMode.Uniform or ( fill_curve and not random_fill )
	return true
