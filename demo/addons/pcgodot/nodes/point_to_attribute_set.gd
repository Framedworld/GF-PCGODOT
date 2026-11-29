@tool
extends LoomNodeBase

const PointToAttributeSetNodeSettings = preload("res://addons/pcgodot/nodes/point_to_attribute_set_settings.gd")

func _init():
	meta_node = {
		"title" : "Point To Attribute Set",
		"settings" : PointToAttributeSetNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Point To Attribute Set"],
		"category" : "Metadata",
		"tooltip" : "Converts point data to attribute-set style data, optionally removing point transform streams.\nWith 'Drop Point Transform Streams' disabled the node is a plain copy.",
	}

func _clone_stream_container(stream : Dictionary):
	match stream.data_type:
		LoomData.DataType.Bool:
			return PackedByteArray(stream.container)
		LoomData.DataType.Int:
			return PackedInt32Array(stream.container)
		LoomData.DataType.Float:
			return PackedFloat32Array(stream.container)
		LoomData.DataType.Vector:
			return PackedVector3Array(stream.container)
		LoomData.DataType.Color:
			return PackedColorArray(stream.container)
		LoomData.DataType.String:
			return PackedStringArray(stream.container)
		_:
			return stream.container.duplicate()

func _copy_stream_if_present(out_data : LoomData.Data, source_name : StringName, target_name : String) -> String:
	if target_name.strip_edges() == "":
		return ""
	if not out_data.hasStream(source_name):
		return ""
	var source_stream = out_data.streams[source_name]
	var container = _clone_stream_container(source_stream)
	# registerStream returns null on success / an error String on failure; this
	# function's contract is "" == OK, so normalise the null (Godot 4.4+ errors on
	# returning Nil from a String-typed function).
	var err = out_data.registerStream(target_name, container, source_stream.data_type)
	return "" if err == null else str(err)

func execute(_ctx : LoomData.EvaluationContext):
	var in_data : LoomData.Data = require_input(0, _ctx)
	if in_data == null:
		return

	var out_data = in_data.duplicate()
	if not settings.drop_point_transform_streams:
		set_output(0, out_data)
		return

	if settings.preserve_transforms_as_attributes:
		var err = _copy_stream_if_present(out_data, LoomData.AttrPosition, settings.out_position_attribute_name)
		if err:
			setError(err)
			return
		err = _copy_stream_if_present(out_data, LoomData.AttrRotation, settings.out_rotation_attribute_name)
		if err:
			setError(err)
			return
		err = _copy_stream_if_present(out_data, LoomData.AttrSize, settings.out_size_attribute_name)
		if err:
			setError(err)
			return

	out_data.delStream(LoomData.AttrPosition)
	out_data.delStream(LoomData.AttrRotation)
	out_data.delStream(LoomData.AttrSize)

	set_output(0, out_data)
