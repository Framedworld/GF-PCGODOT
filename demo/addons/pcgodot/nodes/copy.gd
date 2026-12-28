@tool
extends LoomNodeBase

## Repeats points along a step transform, or stamps a source point set onto
## every target point.

func _init():
	meta_node = {
		"title" : "Copy",
		"settings" : LoomCopyNodeSettings,
		"ins" : [{ "label": "Source" }, { "label": "Targets" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" :"Copies points using linear repeat offsets or source-to-target placement mode.\nSourceToTargets: 'Attribute Inheritance' picks which input's attributes the copies carry\n(SourceOnly by default; SourceFirst / TargetFirst merge both, the named side winning collisions; TargetOnly).\nTransforms are always composed from source and target regardless of that setting.",
		"category" : "Spatial",
	}

## LinearCopies mode: the whole input repeated `num_copies` times, copy after
## copy. Copy n is moved by the step transform (translation + rotation settings)
## applied n times, in the local frame of each point, so copy 0 stays in place.
## Returns null after reporting an error.
func _linear_copy(ctx : LoomData.EvaluationContext, in_data : LoomData.Data) -> LoomData.Data:
	var copies : int = getSettingValue(ctx, "num_copies")
	if settings.trace:
		print("Copy.num_copies %d" % [copies])
	if copies <= 0:
		return LoomData.Data.new()
	var too_many := LoomLimits.check_points(LoomLimits.product([copies, in_data.size()]), "Copy (%d copies of %d points)" % [copies, in_data.size()])
	if too_many != "":
		setError(too_many)
		return null

	var out_data := LoomData.Data.new()
	for key in in_data.streams:
		var source = in_data.streams[key]
		# The type is passed along because Array-backed streams (resources,
		# nodes) cannot have it inferred from an empty container.
		var repeated = out_data.newContainerOfType(source.data_type)
		if repeated == null:
			setError("Failed to allocate stream '%s'" % key)
			return null
		var refusal = out_data.registerStream(key, repeated, source.data_type)
		if refusal:
			setError(refusal)
			return null
		for _n in copies:
			repeated.append_array(source.container)

	var per_copy : int = in_data.size()
	var placements := in_data.getTransformsStream()
	if placements:
		_offset_copies(ctx, out_data, placements, copies, per_copy)

	if settings.generate_copy_id.strip_edges() != "":
		var ids := PackedInt32Array()
		ids.resize(copies * per_copy)
		for n in range(1, copies):
			var first : int = n * per_copy
			for at in range(first, first + per_copy):
				ids[at] = n
		out_data.registerStream(settings.generate_copy_id, ids)
	return out_data

## Moves the points of every copy in `out_data` (laid out copy after copy,
## `per_copy` points each) by the accumulated step transform of that copy.
func _offset_copies(ctx : LoomData.EvaluationContext, out_data : LoomData.Data, placements : LoomData.TransformsStream, copies : int, per_copy : int) -> void:
	var step := Transform3D(LoomData.eulerToBasis(getSettingValue(ctx, "rotation")), getSettingValue(ctx, "translation"))
	var offsets : Array[Transform3D] = []
	offsets.resize(copies)
	var reached := Transform3D.IDENTITY
	for n in copies:
		offsets[n] = reached
		reached = reached * step

	var positions := out_data.getVector3Container(LoomData.AttrPosition)
	var eulers := out_data.getVector3Container(LoomData.AttrRotation)
	var write_eulers : bool = eulers.size() == copies * per_copy
	# With a quaternion rotation stream the copies turn through it as well;
	# readers prefer it over the Euler stream.
	var quats := out_data.getVector4Container(LoomData.AttrRotationQuat)
	var write_quats : bool = placements.use_quats and quats.size() == copies * per_copy
	var turns : Array[Quaternion] = []
	if write_quats:
		for n in copies:
			turns.append(offsets[n].basis.get_rotation_quaternion())

	for j in per_copy:
		var placed := placements.atIndex(j)
		var facing := LoomData.vec4ToQuat(placements.quats[j]) if write_quats else Quaternion.IDENTITY
		var at : int = j
		for n in copies:
			var moved : Transform3D = placed * offsets[n]
			positions[at] = moved.origin
			if write_eulers:
				eulers[at] = LoomData.basisToEuler(moved.basis)
			if write_quats:
				quats[at] = LoomData.quatToVec4(facing * turns[n])
			at += per_copy

func _pick_source_index(target_idx : int, source_size : int, point_seed : int = 0, use_point_seed : bool = false) -> int:
	if source_size <= 0:
		return 0
	if settings.source_selection == LoomCopyNodeSettings.eSourceSelection.RandomDeterministic:
		var local_rng := RandomNumberGenerator.new()
		# Per-point seed consumption (UE $Seed parity): prefer the target point's
		# own seed when its data carries a seed stream; legacy spacing otherwise.
		if use_point_seed:
			local_rng.seed = point_seed ^ effective_seed()
		else:
			local_rng.seed = effective_seed() + target_idx * 7919
		return local_rng.randi_range(0, source_size - 1)
	return target_idx % source_size

## Streams describing the point transform/extent. They are always produced by
## the transform composition below (from the source pick + target), never by
## attribute inheritance: a target rotation_quat, for instance, would otherwise
## win over the recomputed Euler rotation downstream.
const TRANSFORM_STREAMS := [
	LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrRotationQuat,
	LoomData.AttrSize, LoomData.AttrBoundsMin, LoomData.AttrBoundsMax,
]

## Applies UE-style attribute inheritance to `out_data` (the source points already
## picked per target, so row i corresponds to target point i).
func _apply_attribute_inheritance(out_data : LoomData.Data, targets_data : LoomData.Data, mode : int) -> void:
	if mode == LoomCopyNodeSettings.eAttributeInheritance.SourceOnly:
		return
	if mode == LoomCopyNodeSettings.eAttributeInheritance.TargetOnly:
		for stream_name in out_data.streams.keys():
			if not TRANSFORM_STREAMS.has(StringName(stream_name)):
				out_data.streams.erase(stream_name)
		out_data.data_attrs = {}
	var target_wins : bool = mode != LoomCopyNodeSettings.eAttributeInheritance.SourceFirst
	for stream_name in targets_data.streams:
		if TRANSFORM_STREAMS.has(StringName(stream_name)):
			continue
		var exists : bool = out_data.streams.has(stream_name)
		if exists and not target_wins:
			continue
		var tstream = targets_data.streams[stream_name]
		# Target rows map 1:1 onto output rows; broadcast (length-1) stays broadcast.
		var container = tstream.container.duplicate()
		if exists:
			# Replace in place: keeps the stream's position and avoids the
			# "Stream name conflict" warning when the types differ on purpose.
			out_data.streams[stream_name] = {
				"container" : container,
				"name" : stream_name,
				"data_type" : tstream.data_type,
			}
		else:
			out_data.registerStream(stream_name, container, tstream.data_type)
	for attr_name in targets_data.data_attrs:
		if out_data.data_attrs.has(attr_name) and not target_wins:
			continue
		out_data.data_attrs[attr_name] = targets_data.data_attrs[attr_name].duplicate(true)

func _source_to_targets_copy(source_data : LoomData.Data, targets_data : LoomData.Data) -> LoomData.Data:
	var source_size = source_data.size()
	var target_size = targets_data.size()
	if source_size == 0 or target_size == 0:
		return LoomData.Data.new()

	var target_seeds = targets_data.getContainerChecked(LoomData.AttrSeed, LoomData.DataType.Int)
	if target_seeds != null and target_seeds.size() != target_size:
		target_seeds = null

	var selected_source := PackedInt32Array()
	selected_source.resize(target_size)
	for i in range(target_size):
		selected_source[i] = _pick_source_index(i, source_size, target_seeds[i] if target_seeds != null else 0, target_seeds != null)

	var out_data = source_data.filter(selected_source)
	_apply_attribute_inheritance(out_data, targets_data, settings.attribute_inheritance)
	var source_trs = source_data.getTransformsStream()
	var target_trs = targets_data.getTransformsStream()
	if source_trs == null or target_trs == null:
		push_warning("Copy: SourceToTargets needs %s/%s/%s on both inputs — copies keep their source transforms" % [LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrSize])
	if source_trs and target_trs:
		var out_pos = out_data.getVector3Container(LoomData.AttrPosition)
		var out_rot = out_data.getVector3Container(LoomData.AttrRotation)
		var out_size = out_data.getVector3Container(LoomData.AttrSize)

		for i in range(target_size):
			var src_idx = selected_source[i]
			var src_tr = source_trs.atIndex(src_idx)
			var tgt_tr = target_trs.atIndex(i)

			var final_tr : Transform3D
			if settings.combine_source_with_target_transform:
				final_tr = tgt_tr * src_tr
			else:
				final_tr = tgt_tr

			out_pos[i] = final_tr.origin
			out_rot[i] = LoomData.basisToEuler(final_tr.basis)
			if settings.inherit_target_scale:
				out_size[i] = target_trs.sizes[i]

	if settings.generate_copy_id.strip_edges() != "":
		var copy_ids := PackedInt32Array()
		copy_ids.resize(target_size)
		for i in range(target_size):
			copy_ids[i] = selected_source[i]
		out_data.registerStream(settings.generate_copy_id, copy_ids, LoomData.DataType.Int)

	if settings.write_target_index_attribute.strip_edges() != "":
		var target_ids := PackedInt32Array()
		target_ids.resize(target_size)
		for i in range(target_size):
			target_ids[i] = i
		out_data.registerStream(settings.write_target_index_attribute, target_ids, LoomData.DataType.Int)

	return out_data

## Targets is only read in SourceToTargets mode.
func is_input_required( port : int ) -> bool:
	if port == 1:
		return settings.mode == LoomCopyNodeSettings.eMode.SourceToTargets
	return super.is_input_required( port )

func execute(ctx : LoomData.EvaluationContext):
	var in_data : LoomData.Data = require_input(0, ctx, "Source input")
	if in_data == null:
		return

	if settings.mode == LoomCopyNodeSettings.eMode.SourceToTargets:
		var targets_data : LoomData.Data = get_optional_input(1)
		if targets_data == null:
			if is_ownerless_preview(ctx):
				set_output(0, LoomData.Data.new())
				return
			setError("Targets input is required for SourceToTargets mode")
			return
		set_output(0, _source_to_targets_copy(in_data, targets_data))
		return

	var copied = _linear_copy(ctx, in_data)
	if copied == null:
		return
	set_output(0, copied)
