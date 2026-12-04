@tool
class_name LoomNoiseNodeSettings
extends LoomNodeSettings

@export_group("Noise")

## Attribute that receives the noise.
@export var out_name : String = "density"
## Multiplier for the sampling coordinates. Larger values give finer detail.
@export var in_scale : float = 1.0
## Amount added to every result.
@export var noise_bias : float = 0.0
## Height of the noise: results run from the bias up to bias + amplitude.
@export var noise_amplitude : float = 1.0
## Vector attribute whose values are the sampling coordinates. Leave empty to sample at the point positions.
@export var sample_attribute : String = "position"

enum eOutputType {
	## One number per point.
	Float = 0,
	## Three independent numbers per point, as a vector.
	Vector3 = 1,
}

enum eMode {
	## The noise replaces whatever the attribute held.
	Override = 0,
	## The noise is summed with the values already in the attribute.
	Add = 1,
}

enum eSampleSpace {
	## All three coordinates are used.
	World3D = 0,
	## Only X and Z are used, so height makes no difference.
	XZ2D = 1,
}

enum eNoiseType {
	## Random lattice values, linearly blended.
	Value = 0,
	## Random lattice values, blended with a cubic curve.
	ValueCubic = 1,
	## Perlin gradient noise.
	Perlin = 2,
	## Cell pattern based on distance to scattered feature points (Worley).
	Cellular = 3,
	## Simplex gradient noise.
	Simplex = 4,
	## Simplex variant with softer results.
	SimplexSmooth = 5,
}

enum eFractalType {
	## A single layer.
	None = 0,
	## Layers are summed, each weaker and finer than the last (fBm).
	FBM = 1,
	## Layers are folded to form sharp ridges.
	Ridged = 2,
	## Layers are bounced between limits, which gives a banded look.
	PingPong = 3,
}

## Kind of attribute that is written.
@export var output_type : eOutputType = eOutputType.Float
## What happens to an attribute that already exists under the output name.
@export var mode : eMode = eMode.Override
## Which coordinates take part in sampling.
@export var sample_space : eSampleSpace = eSampleSpace.World3D
## Noise algorithm.
@export var noise_type : eNoiseType = eNoiseType.Value
## How several layers (octaves) of noise are combined.
@export var fractal_type : eFractalType = eFractalType.None:
	set(value):
		value = clampi(value, 0, eFractalType.size() - 1)
		if fractal_type != value:
			fractal_type = value
			notify_property_list_changed()
## Layer count. Values below one are treated as one.
@export var fractal_octaves : int = 4
## Frequency ratio from one layer to the next.
@export var fractal_lacunarity : float = 2.0
## Strength ratio from one layer to the next.
@export var fractal_gain : float = 0.5
## How hard the Ping-Pong fractal folds the signal.
@export var fractal_ping_pong_strength : float = 2.0

func _init():
	super._init()
	resource_name = "Noise Settings"

## Properties that only mean something once a fractal type is chosen.
const _FRACTAL_TUNING : Array[String] = ["fractal_octaves", "fractal_lacunarity", "fractal_gain", "fractal_ping_pong_strength"]

## The fractal tuning values stay hidden while no fractal is in use.
func exposeParam(name : String) -> bool:
	return fractal_type != eFractalType.None or not _FRACTAL_TUNING.has(name)

func _get_attribute_selector_props() -> Array[Dictionary]:
	return [
		{ "prop": "sample_attribute", "port": 0 },
	]
