@tool
extends LoomNodeSettings

@export_group("Difference")

enum eOperation {
	## Removes points in A that overlap with points in B.
	A_Minus_B,
	## Removes points in B that overlap with points in A.
	B_Minus_A,
	## Keeps only points that overlap between A and B.
	Intersection,
	## Combines points from both A and B.
	Union,
	## Keeps points in A or B but not in both.
	SymmetricDifference,
}

enum eOverlapSource {
	## Uses the legacy boolean flag to resolve overlap selection.
	LegacyKeepAFlag,
	## Selects overlapping points from A.
	FromA,
	## Selects overlapping points from B.
	FromB,
	## Merges properties of both overlapping points.
	MergeAAndB,
}

enum eDensityFunction {
	## Applies a hard binary overlap culling.
	Binary,
	## Applies a minimum-based density attenuation.
	Minimum,
	## Multiplies overlapping densities.
	Multiply,
	## Subtracts overlapping densities.
	Subtract,
}

enum eOverlapMode {
	## A point is its position: the shape's density at the point centre decides.
	PointCenter,
	## A point is its bounds box (UE point-versus-volume): the shape is evaluated
	## over the box (exactly for axis-aligned boxes and spheres, else at the
	## centre, 8 corners and 6 face centres), so a large point whose centre is
	## outside a shape but whose bounds overlap it is removed or attenuated.
	BoundsBox,
}


## Chooses the set difference or boolean operation to perform between Input A and Input B.
@export var operation : eOperation = eOperation.A_Minus_B:
	set(value):
		value = clampi(value, 0, eOperation.size() - 1)
		if operation != value:
			operation = value
			notify_property_list_changed()

## When performing a Union operation, if enabled, preserves points from Input A when they overlap with Input B.
@export var keep_a_on_union_overlap : bool = true:
	set(value):
		keep_a_on_union_overlap = value
		emit_changed()

## Determines which source points to preserve on Union overlap.
@export var union_overlap_source : eOverlapSource = eOverlapSource.LegacyKeepAFlag:
	set(value):
		value = clampi(value, 0, eOverlapSource.size() - 1)
		union_overlap_source = value
		notify_property_list_changed()

## Determines which source point data to use for overlapping points during an Intersection operation.
@export var intersection_overlap_source : eOverlapSource = eOverlapSource.FromA:
	set(value):
		value = clampi(value, 0, eOverlapSource.size() - 1)
		intersection_overlap_source = value
		notify_property_list_changed()

## How overlapped points are resolved. Binary (default) hard-removes them (legacy behavior). Minimum/Multiply/Subtract instead keep them with reduced density computed from box interpenetration (shaped by steepness when present), leaving culling to a downstream density_filter.[br]
## With spatial data (shapes) it also sets how densities combine for every operation: shape with shape builds a composite using it, points with a shape are filtered (Binary) or density-attenuated by the shape's density.
@export var density_function : eDensityFunction = eDensityFunction.Binary:
	set(value):
		value = clampi(value, 0, eDensityFunction.size() - 1)
		density_function = value
		emit_changed()

## Points against spatial data (a shape on the other input): test each point as
## its centre, or as its bounds box (bounds_min/bounds_max when present, else
## size) with the point's steepness shaping partial overlaps, as point-versus-point
## overlaps already do. Two point inputs ignore this setting.
@export var overlap_mode : eOverlapMode = eOverlapMode.BoundsBox:
	set(value):
		value = clampi(value, 0, eOverlapMode.size() - 1)
		overlap_mode = value
		emit_changed()

func _init():
	super._init()
	resource_name = "Difference Settings"

func exposeParam(name : String) -> bool:
	if name == "keep_a_on_union_overlap":
		return operation == eOperation.Union and union_overlap_source == eOverlapSource.LegacyKeepAFlag
	if name == "union_overlap_source":
		return operation == eOperation.Union
	if name == "intersection_overlap_source":
		return operation == eOperation.Intersection
	# density_function stays visible for every operation: once spatial data is
	# involved (composites, points against a shape) all operations use it; for two
	# point inputs only the subtractive operations do.
	return true
