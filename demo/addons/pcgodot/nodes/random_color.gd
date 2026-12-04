@tool
extends LoomNodeBase
## Writes one colour per point into a Color stream. Colours come either from a
## fixed palette or from random hue / saturation / value ranges.

const LoomRandomColorNodeSettings = preload("res://addons/pcgodot/nodes/random_color_settings.gd")

func _init():
	meta_node = {
		"title": "Random Color",
		"category": "Metadata",
		"settings": LoomRandomColorNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"tooltip": "Assigns a random color to every point, picked from the palette or from the hue, saturation and value ranges.\nIf the input has a per-point 'seed' stream, each point's color is derived from its own seed, so it does not change when other points are added or removed.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if not source:
		return

	var result : LoomData.Data = source.duplicate()
	var point_count : int = source.size()
	var node_seed : int = effective_seed()

	var generator := RandomNumberGenerator.new()
	generator.seed = node_seed

	# With a usable seed stream every point reseeds the generator, which makes
	# its colour independent of how many points come before it.
	var seeds = source.getContainerChecked( LoomData.AttrSeed, LoomData.DataType.Int )
	var seed_count : int = seeds.size() if seeds != null else 0

	var swatches : Array[Color] = settings.palette
	var from_palette : bool = settings.use_palette and swatches.size() > 0
	var last_swatch : int = swatches.size() - 1

	var picked := PackedColorArray()
	picked.resize( point_count )
	for point in point_count:
		if seed_count > 0:
			generator.seed = int( seeds[ LoomData.bcast_idx( seed_count, point ) ] ) ^ node_seed
		if from_palette:
			picked[point] = swatches[ generator.randi_range( 0, last_swatch ) ]
		else:
			picked[point] = _random_hsv( generator )

	var failure = result.registerStream( settings.out_name, picked )
	if failure:
		setError( failure )
		return
	set_output( 0, result )

## Draws hue, then saturation, then value: the draw order is part of the
## node's output for a given seed.
func _random_hsv( generator : RandomNumberGenerator ) -> Color:
	var hue : float = generator.randf_range( settings.hue_min, settings.hue_max )
	var saturation : float = generator.randf_range( settings.sat_min, settings.sat_max )
	var brightness : float = generator.randf_range( settings.val_min, settings.val_max )
	return Color.from_hsv( hue, saturation, brightness, 1.0 )
