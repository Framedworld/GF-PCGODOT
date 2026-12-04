@tool
extends LoomNodeBase
## Writes a coherent-noise attribute. Each point samples a FastNoiseLite field
## at its position (or at another Vector attribute), the sample is brought into
## 0..1 and then scaled and biased. The result replaces the target attribute
## or is added to it.

## Offsets between the three samples that make up a Vector3 noise value.
const CHANNEL_SHIFT_Y := Vector3(100.0, 100.0, 100.0)
const CHANNEL_SHIFT_Z := Vector3(200.0, 200.0, 200.0)

func _init():
	meta_node = {
		"title" : "Noise",
		"settings" : LoomNoiseNodeSettings,
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Spatial Noise"],
		"category" : "Density",
		"tooltip" : "Fills an attribute with noise sampled at each point.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var source : LoomData.Data = require_input(0, ctx)
	if source == null:
		return
	var result : LoomData.Data = source.duplicate()
	var count : int = source.size()

	var coords := _sampling_coordinates(source)
	if coords.size() != count:
		setError("Noise source attribute '%s' must be a Vector stream with %d values (or 1 for broadcast)" % [settings.sample_attribute, count])
		return

	var field := _build_field()
	var target : String = settings.out_name

	# Add mode needs something to add to: a stream holding one value per point
	# or a single broadcast value. Anything else is replaced.
	var base = result.findStream(target)
	if base != null and settings.mode == LoomNoiseNodeSettings.eMode.Add:
		var base_size : int = base.container.size()
		if base_size != count and base_size != 1:
			push_warning("Noise '%s': existing stream '%s' has %d values but input has %d points — Add mode falls back to Override" % [name, target, base_size, count])
			base = null
	else:
		base = null

	var values
	if settings.output_type == LoomNoiseNodeSettings.eOutputType.Vector3:
		values = _vector_noise(field, coords)
	else:
		values = _scalar_noise(field, coords)
	if base != null:
		values = _added_to(base, values)

	var problem = result.registerStream(target, values)
	if problem:
		setError(problem)
		return
	set_output(0, result)

## Where each point samples the field: the chosen Vector attribute (a single
## value is repeated for every point), falling back to the point positions.
func _sampling_coordinates(source : LoomData.Data) -> PackedVector3Array:
	var attribute : String = settings.sample_attribute.strip_edges()
	if attribute == "":
		attribute = LoomData.AttrPosition
	var stream = source.findStream(attribute)
	if stream and stream.data_type == LoomData.DataType.Vector:
		var count : int = source.size()
		var held : PackedVector3Array = stream.container
		if held.size() == count:
			return held
		if held.size() == 1 and count > 0:
			var repeated := PackedVector3Array()
			repeated.resize(count)
			repeated.fill(held[0])
			return repeated
	return source.getVector3Container(LoomData.AttrPosition)

func _build_field() -> FastNoiseLite:
	var field := FastNoiseLite.new()
	field.seed = effective_seed()
	field.noise_type = _engine_noise_type()
	field.fractal_type = _engine_fractal_type()
	field.fractal_octaves = maxi(1, settings.fractal_octaves)
	field.fractal_lacunarity = settings.fractal_lacunarity
	field.fractal_gain = settings.fractal_gain
	field.fractal_ping_pong_strength = settings.fractal_ping_pong_strength
	return field

## The settings enums are saved as ints with their own numbering, so they are
## translated rather than cast. Unknown values use the first engine option.
func _engine_noise_type() -> int:
	var by_setting := {
		LoomNoiseNodeSettings.eNoiseType.Value : FastNoiseLite.TYPE_VALUE,
		LoomNoiseNodeSettings.eNoiseType.ValueCubic : FastNoiseLite.TYPE_VALUE_CUBIC,
		LoomNoiseNodeSettings.eNoiseType.Perlin : FastNoiseLite.TYPE_PERLIN,
		LoomNoiseNodeSettings.eNoiseType.Cellular : FastNoiseLite.TYPE_CELLULAR,
		LoomNoiseNodeSettings.eNoiseType.Simplex : FastNoiseLite.TYPE_SIMPLEX,
		LoomNoiseNodeSettings.eNoiseType.SimplexSmooth : FastNoiseLite.TYPE_SIMPLEX_SMOOTH,
	}
	return by_setting.get(settings.noise_type, FastNoiseLite.TYPE_VALUE)

func _engine_fractal_type() -> int:
	var by_setting := {
		LoomNoiseNodeSettings.eFractalType.None : FastNoiseLite.FRACTAL_NONE,
		LoomNoiseNodeSettings.eFractalType.FBM : FastNoiseLite.FRACTAL_FBM,
		LoomNoiseNodeSettings.eFractalType.Ridged : FastNoiseLite.FRACTAL_RIDGED,
		LoomNoiseNodeSettings.eFractalType.PingPong : FastNoiseLite.FRACTAL_PING_PONG,
	}
	return by_setting.get(settings.fractal_type, FastNoiseLite.FRACTAL_NONE)

## One field sample for `at`, mapped from the engine's -1..1 to the configured
## bias + 0..amplitude range.
func _shaped_sample(field : FastNoiseLite, at : Vector3, flat : bool, bias : float, amplitude : float) -> float:
	var raw : float = field.get_noise_2d(at.x, at.z) if flat else field.get_noise_3d(at.x, at.y, at.z)
	return bias + clampf((raw + 1.0) * 0.5, 0.0, 1.0) * amplitude

func _scalar_noise(field : FastNoiseLite, coords : PackedVector3Array) -> PackedFloat32Array:
	var flat : bool = settings.sample_space == LoomNoiseNodeSettings.eSampleSpace.XZ2D
	var zoom : float = settings.in_scale
	var bias : float = settings.noise_bias
	var amplitude : float = settings.noise_amplitude
	var values := PackedFloat32Array()
	values.resize(coords.size())
	for i : int in coords.size():
		values[i] = _shaped_sample(field, coords[i] * zoom, flat, bias, amplitude)
	return values

## Three decorrelated samples per point, taken at shifted coordinates.
func _vector_noise(field : FastNoiseLite, coords : PackedVector3Array) -> PackedVector3Array:
	var flat : bool = settings.sample_space == LoomNoiseNodeSettings.eSampleSpace.XZ2D
	var zoom : float = settings.in_scale
	var bias : float = settings.noise_bias
	var amplitude : float = settings.noise_amplitude
	var values := PackedVector3Array()
	values.resize(coords.size())
	for i : int in coords.size():
		var at : Vector3 = coords[i] * zoom
		values[i] = Vector3(
			_shaped_sample(field, at, flat, bias, amplitude),
			_shaped_sample(field, at + CHANNEL_SHIFT_Y, flat, bias, amplitude),
			_shaped_sample(field, at + CHANNEL_SHIFT_Z, flat, bias, amplitude))
	return values

## Sum of the existing stream `base` and the fresh noise. The sum is a Vector
## stream as soon as either side is one; a scalar is spread over the three
## components. An Int stream that receives scalar noise stays Int, with the
## sums rounded to the nearest whole number. Streams of any other type cannot
## be added to.
func _added_to(base : Dictionary, noise):
	var base_is_vector : bool = base.data_type == LoomData.DataType.Vector
	var base_is_int : bool = base.data_type == LoomData.DataType.Int
	if not base_is_vector and not base_is_int and base.data_type != LoomData.DataType.Float:
		push_warning("Noise '%s': Add mode only supports Float/Int/Vector streams — '%s' is overridden" % [name, settings.out_name])
		return noise
	var held = base.container
	var held_size : int = held.size()
	var count : int = noise.size()
	if noise is PackedFloat32Array and base_is_int:
		var whole_sums := PackedInt32Array()
		whole_sums.resize(count)
		for i : int in count:
			whole_sums[i] = roundi(float(held[LoomData.bcast_idx(held_size, i)]) + noise[i])
		return whole_sums
	if noise is PackedFloat32Array and not base_is_vector:
		var sums := PackedFloat32Array()
		sums.resize(count)
		for i : int in count:
			sums[i] = held[LoomData.bcast_idx(held_size, i)] + noise[i]
		return sums
	var noise_is_vector : bool = noise is PackedVector3Array
	var vector_sums := PackedVector3Array()
	vector_sums.resize(count)
	for i : int in count:
		var before = held[LoomData.bcast_idx(held_size, i)]
		var extra = noise[i]
		if not base_is_vector:
			before = Vector3(before, before, before)
		if not noise_is_vector:
			extra = Vector3(extra, extra, extra)
		vector_sums[i] = before + extra
	return vector_sums
