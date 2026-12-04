@tool
class_name LoomSampleMeshNodeSettings
extends LoomNodeSettings

@export_group("Sample Mesh")

enum eMode {
	## Random points; their number follows from the surface area and 'density'.
	UseDensity,
	## Random points; exactly 'num_samples' of them per mesh.
	UseNumSamples,
	## A point on every vertex position of the mesh.
	OnePerVertex,
	## A point in the middle of every triangle.
	FaceCenters,
}

## How points are placed on each input mesh.
@export var mode : eMode = eMode.UseDensity
## Points per square unit of surface, measured in world space, so a scaled-up
## mesh receives more points. The count is rounded to the nearest whole number.
## Used by the 'UseDensity' mode only.
@export var density : float = 0.5
## Number of points scattered over each mesh. Larger triangles receive
## proportionally more of them. Used by the 'UseNumSamples' mode only.
@export var num_samples : int = 100
## Scale given to every point, the same on all three axes.
@export var point_size : float = 1.0

@export_group("Hard Edges")
## Removes the points that lie close to a hard edge of their mesh. Hard edges
## are open borders, edges shared by more than two triangles, and creases at
## least as sharp as 'hard_edge_angle_threshold'.
@export var discard_hard_edges : bool = false:
	set( new_value ):
		discard_hard_edges = new_value
		notify_property_list_changed()
## Angle in degrees between the normals of two neighbouring triangles from
## which their shared edge counts as hard.
@export var hard_edge_angle_threshold : float = 45.0
## Points nearer than this to a hard edge, in world units, are removed.
@export var hard_edge_distance_threshold : float = 0.1

func _init():
	super._init()
	resource_name = "Sample Mesh Settings"

## Hides the parameters the current mode and switches do not use.
func exposeParam( name : String ) -> bool:
	match name:
		"density":
			return mode == eMode.UseDensity
		"num_samples":
			return mode == eMode.UseNumSamples
		"hard_edge_angle_threshold", "hard_edge_distance_threshold":
			return discard_hard_edges
	return true
