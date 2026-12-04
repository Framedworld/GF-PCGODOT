@tool
class_name LoomSamplePointsNodeSettings
extends LoomNodeSettings

@export_group("Sample Points")

enum eDistribution {
	## Points on the corners of a regular lattice.
	UniformGrid,
	## An even but irregular spread in the horizontal plane (quasi-random sequence).
	QuasiRandom2D,
	## The same spread with a random height inside the point's volume.
	QuasiRandom3D,
	## A blue-noise spread in the horizontal plane: irregular, without clumps.
	BlueNoise2D,
}

## Layout of the points generated inside every input point.
@export var distribution : eDistribution = eDistribution.QuasiRandom2D:
	set(value):
		if distribution != value:
			distribution = value
			# The inspector shows a different set of parameters per layout.
			notify_property_list_changed()

## Distance between neighbouring grid points, in world units. The number of
## points along an axis is the extent of the input point divided by this.
## 'UniformGrid' only.
@export var sampling_distance : float = 0.2
## Upper limit for the number of grid points along X; zero or less gives no
## points. 'UniformGrid' only.
@export var max_x : int = 32
## Upper limit for the number of grid points along Y; zero or less gives no
## points. 'UniformGrid' only.
@export var max_y : int = 32
## Upper limit for the number of grid points along Z; zero or less gives no
## points. 'UniformGrid' only.
@export var max_z : int = 32
## Extent recorded for each grid point, as a multiple of 'sampling_distance'.
## 'UniformGrid' only.
@export var new_size_factor : float = 1.0

## Shifts the quasi-random sequence; values between 0.0 and 1.0 cover every
## possible shift. Quasi-random layouts only: the blue-noise layout ignores it.
@export var phase : float = 0.0
## Uniform scale of the generated points. Quasi-random and blue-noise layouts.
@export var size : float = 1.0
## Name of an integer attribute that receives the index of the group each point
## belongs to. Nothing is written when empty. Quasi-random layouts only.
@export var out_group_id : String
## Number of points per group. Every input point generates the sum of these
## counts; the first count goes to group 0, the next to group 1, and so on.
## Quasi-random layouts only.
@export var groups : Array[int] = [ 32 ]

## Number of blue-noise positions tried per input point. Positions that land
## outside the input point's extent are dropped, so fewer points may come out.
## 'BlueNoise2D' only.
@export var num_samples : int = 64
## Compatibility switch for graphs made before points had bounds: the sampled
## extent goes into `size` as it used to, and no `bounds_min` / `bounds_max`
## streams are written. Leave off to get unit scale plus bounds.
@export var legacy_scale_from_extent : bool = false
## Copies the attributes of each input point onto the points generated from it.
## The streams this node writes itself are excluded: position, rotation,
## rotation_quat, size, bounds_min, bounds_max, density, seed and the group id.
## One-element (broadcast) streams are passed on unchanged.
@export var inherit_attributes : bool = false

func _init():
	super._init()
	resource_name = "Sample Points Settings"

func isUniformGridParam( name : String ) -> bool:
	return name.begins_with( "max_" ) or name in [ "sampling_distance", "new_size_factor" ]

func isQuasiRandomParam( name : String ) -> bool:
	return name in [ "phase", "size", "out_group_id", "groups" ]

func isBlueNoiseParam( name : String ) -> bool:
	return name in [ "num_samples", "size" ]

## Inspector visibility. Parameters that belong to no particular layout are
## always shown; the others only while a layout that reads them is selected.
func exposeParam( name : String ) -> bool:
	match distribution:
		eDistribution.UniformGrid:
			return not isQuasiRandomParam( name )
		eDistribution.BlueNoise2D:
			return isBlueNoiseParam( name ) or not ( isQuasiRandomParam( name ) or isUniformGridParam( name ) )
	return not isUniformGridParam( name )
