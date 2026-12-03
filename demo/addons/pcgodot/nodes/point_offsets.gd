@tool
extends LoomNodeBase
## Expands every input point (an "anchor") into a fixed pattern of child
## points. The pattern is a list of offsets, each with an optional rotation,
## size and label. Children inherit all attributes of their anchor and are
## emitted anchor by anchor, in pattern order.

const PointOffsetsNodeSettings = preload("res://addons/pcgodot/nodes/point_offsets_settings.gd")

func _init():
	meta_node = {
		"title" : "Point Offsets",
		"settings" : PointOffsetsNodeSettings,
		"ins" : [{ "label": "Anchors" }],
		"outs" : [{ "label" : "Points" }],
		"tooltip" : "Places a set of child points around every input point, at offsets given in the anchor's local space or in world space. Handy for sockets, table dressing, seating plans and repeated groups of props.\nWhen the rotations, sizes or labels lists are shorter than the offsets list, their last entry is reused.\nThree bookkeeping attributes are written by default: parent_index (Int, which anchor the child came from),\noffset_index (Int, position in the offsets list) and offset_label (String, the label of that offset, or its index when it has none).\nEmpty an attribute name to leave that attribute out.",
		"aliases" : ["children", "sockets", "local offsets", "scatter children"],
		"category" : "Spatial",
	}

func execute(ctx : LoomData.EvaluationContext):
	var anchors : LoomData.Data = require_input(0, ctx, "Anchors input")
	if anchors == null:
		return
	var anchor_count : int = anchors.size()
	if anchor_count == 0:
		set_output(0, LoomData.Data.new())
		return
	var frames := anchors.getTransformsStream()
	if frames == null:
		if is_ownerless_preview(ctx):
			set_output(0, LoomData.Data.new())
		else:
			setError("Anchors must provide position, rotation, and size streams")
		return
	var pattern_size : int = settings.offsets.size()
	if pattern_size == 0:
		set_output(0, LoomData.Data.new())
		return

	for key in anchors.streams:
		var held : int = anchors.streams[key].container.size()
		if held != anchor_count and held != 1:
			setError("Anchors stream %s must have %d values or 1 value (got %d)" % [anchors.streams[key].name, anchor_count, held])
			return

	var child_count : int = anchor_count * pattern_size
	var children := _repeat_streams(anchors, anchor_count, pattern_size)
	var child_positions : PackedVector3Array = children.cloneStream(LoomData.AttrPosition)
	var child_rotations : PackedVector3Array = children.cloneStream(LoomData.AttrRotation)
	var child_sizes : PackedVector3Array = children.cloneStream(LoomData.AttrSize)

	var with_parent : bool = settings.parent_index_attribute.strip_edges() != ""
	var with_slot : bool = settings.offset_index_attribute.strip_edges() != ""
	var with_label : bool = settings.label_attribute.strip_edges() != ""
	var parent_of := PackedInt32Array()
	var slot_of := PackedInt32Array()
	var label_of := PackedStringArray()
	if with_parent:
		parent_of.resize(child_count)
	if with_slot:
		slot_of.resize(child_count)
	if with_label:
		label_of.resize(child_count)

	var anchor_positions : PackedVector3Array = frames.positions
	var anchor_eulers : PackedVector3Array = frames.eulers
	var anchor_sizes : PackedVector3Array = frames.sizes
	# The anchor orientation is the same for all of its children: build it once.
	var anchor_bases : Array[Basis] = []
	anchor_bases.resize(anchor_count)
	for a : int in anchor_count:
		anchor_bases[a] = LoomData.eulerToBasis(anchor_eulers[a])

	var in_anchor_space : bool = settings.local_space
	var compose_rotation : bool = settings.combine_rotation
	var stretch_offsets : bool = settings.scale_offsets_by_anchor_size
	var multiply_size : bool = settings.inherit_anchor_size
	var labels : Array[String] = settings.labels

	# One pattern entry at a time, so everything that belongs to the entry is
	# looked up once and then applied to every anchor. Child (anchor a, entry
	# k) lives at index a * pattern_size + k.
	for k : int in pattern_size:
		var shift : Vector3 = settings.offsets[k]
		var turn := _entry_or_last(settings.rotations, k, Vector3.ZERO)
		var turn_basis := LoomData.eulerToBasis(turn)
		var extent := _entry_or_last(settings.sizes, k, Vector3.ONE)
		var label : String = labels[k] if k < labels.size() else str(k)
		var child : int = k
		for a : int in anchor_count:
			var size_a : Vector3 = anchor_sizes[a]
			var basis_a : Basis = anchor_bases[a]
			var reach : Vector3 = shift * size_a if stretch_offsets else shift
			child_positions[child] = anchor_positions[a] + (basis_a * reach if in_anchor_space else reach)
			if compose_rotation:
				# Radians back to the degrees the rotation stream stores.
				var radians : Vector3 = (basis_a * turn_basis).get_euler()
				child_rotations[child] = Vector3(rad_to_deg(radians.x), rad_to_deg(radians.y), rad_to_deg(radians.z))
			else:
				child_rotations[child] = anchor_eulers[a] + turn
			child_sizes[child] = size_a * extent if multiply_size else extent
			if with_parent:
				parent_of[child] = a
			if with_slot:
				slot_of[child] = k
			if with_label:
				label_of[child] = label
			child += pattern_size

	if with_parent:
		children.registerStream(settings.parent_index_attribute, parent_of, LoomData.DataType.Int)
	if with_slot:
		children.registerStream(settings.offset_index_attribute, slot_of, LoomData.DataType.Int)
	if with_label:
		children.registerStream(settings.label_attribute, label_of, LoomData.DataType.String)
	set_output(0, children)

## Copy of `anchors` in which every value appears `repeats` times in a row, so
## each child starts out with its anchor's attributes. A single-value
## (broadcast) stream is spread over all children. Tags are carried over.
func _repeat_streams(anchors : LoomData.Data, anchor_count : int, repeats : int) -> LoomData.Data:
	var repeated := LoomData.Data.new()
	for key in anchors.streams:
		var stream : Dictionary = anchors.streams[key]
		var from = stream.container
		var from_size : int = from.size()
		var column = LoomData.Data.newContainerOfType(stream.data_type)
		column.resize(anchor_count * repeats)
		for a : int in anchor_count:
			var value = from[LoomData.bcast_idx(from_size, a)]
			var first : int = a * repeats
			for k : int in repeats:
				column[first + k] = value
		repeated.registerStream(stream.name, column, stream.data_type)
	repeated.tags = anchors.tags.duplicate()
	return repeated

## Entry `index` of a per-offset list. Lists shorter than the pattern repeat
## their last entry; an empty list means `fallback` for every offset.
func _entry_or_last(entries : Array[Vector3], index : int, fallback : Vector3) -> Vector3:
	if entries.is_empty():
		return fallback
	return entries[mini(index, entries.size() - 1)]
