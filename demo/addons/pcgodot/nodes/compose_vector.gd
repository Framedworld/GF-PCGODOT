@tool
extends LoomNodeBase

## Builds a Vector3 (or Vector2 / Vector4) attribute out of scalar attributes,
## one per component; a component without an attribute takes a default value.

const LoomComposeVectorNodeSettings = preload("res://addons/pcgodot/nodes/compose_vector_settings.gd")

const _SCALAR_TYPES := [
	LoomData.DataType.Float, LoomData.DataType.Int, LoomData.DataType.Bool,
	LoomData.DataType.Int64, LoomData.DataType.Double,
]

func _init():
	meta_node = {
		"title" : "Compose Vector",
		"settings" : LoomComposeVectorNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Composes a Vector3 attribute from float attributes or default values.\nNote: the default output attribute is 'size', which overwrites the canonical point size stream.",
		"aliases" : ["Make Vector Attribute"],
		"category" : "Metadata",
	}

## The values of one component for `count` points, as doubles: read from the
## scalar attribute `attr_name` (a single value is shared by every point), or
## `fallback` when no attribute is named or the named one does not exist.
## Returns null after reporting an attribute that cannot be used.
func _component_values(in_data : LoomData.Data, attr_name : String, count : int, axis : String, fallback : float) -> Variant:
	var values := PackedFloat64Array()
	values.resize(count)
	var stream = in_data.findStream(attr_name) if attr_name != "" else null
	if stream == null:
		if attr_name != "":
			# A missing attribute is tolerated, but it is most often a typo.
			push_warning("Compose Vector: %s attribute '%s' not found — using the default component value" % [axis, attr_name])
		values.fill(fallback)
		return values
	if not _SCALAR_TYPES.has(stream.data_type):
		setError("%s attribute '%s' must be a Float/Int/Bool/Int64/Double stream" % [axis, attr_name])
		return null
	var source = stream.container
	var held : int = source.size()
	if held != count and held != 1:
		setError("%s attribute '%s' has %d values but input has %d points (expected %d or 1)" % [axis, attr_name, held, count, count])
		return null
	if held == 1:
		values.fill(float(source[0]))
	else:
		for i in count:
			values[i] = source[i]
	return values

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if in_data == null:
		return
	var count : int = in_data.size()
	var defaults : Vector3 = settings.default_value

	var found_x = _component_values(in_data, settings.x_attribute, count, "X", defaults.x)
	if found_x == null:
		return
	var found_y = _component_values(in_data, settings.y_attribute, count, "Y", defaults.y)
	if found_y == null:
		return
	var found_z = _component_values(in_data, settings.z_attribute, count, "Z", defaults.z)
	if found_z == null:
		return
	var xs : PackedFloat64Array = found_x
	var ys : PackedFloat64Array = found_y
	var zs : PackedFloat64Array = found_z

	var composed
	var composed_type : int
	match settings.output_type:
		LoomComposeVectorNodeSettings.eOutputType.Vector:
			var vectors := PackedVector3Array()
			vectors.resize(count)
			for i in count:
				vectors[i] = Vector3(xs[i], ys[i], zs[i])
			composed = vectors
			composed_type = LoomData.DataType.Vector
		LoomComposeVectorNodeSettings.eOutputType.Vector4:
			var found_w = _component_values(in_data, settings.w_attribute, count, "W", settings.default_w)
			if found_w == null:
				return
			var ws : PackedFloat64Array = found_w
			var vectors := PackedVector4Array()
			vectors.resize(count)
			for i in count:
				vectors[i] = Vector4(xs[i], ys[i], zs[i], ws[i])
			composed = vectors
			composed_type = LoomData.DataType.Vector4
		_:
			var vectors := PackedVector2Array()
			vectors.resize(count)
			for i in count:
				vectors[i] = Vector2(xs[i], ys[i])
			composed = vectors
			composed_type = LoomData.DataType.Vector2

	var out_data : LoomData.Data = in_data.duplicate()
	var refusal = out_data.registerStream(settings.out_attribute, composed, composed_type)
	if refusal:
		setError(refusal)
		return
	set_output(0, out_data)
