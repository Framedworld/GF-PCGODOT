@tool
extends LoomNodeBase

const ApplyOnActorSettings = preload("res://addons/pcgodot/nodes/apply_on_actor_settings.gd")

## Apply On Actor edits nodes the graph did not create. To keep that safe:
##  * it never writes the properties in LoomSpawnUtil.FORBIDDEN_PROPERTIES
##    (script, owner, ...): the node reports an error instead;
##  * in the editor it only touches nodes of the edited scene, and records every
##    write in the editor's undo history (one entry per Apply On Actor node,
##    merged across consecutive regenerations), so Ctrl+Z restores the values
##    the nodes had before the graph ran.

## Writes of the last run: key -> [ object, indexed path, old value, new value ]
## (see LoomSpawnUtil.record_change). Kept for the undo entry and for tests.
var last_changes : Dictionary = {}

func _init():
	meta_node = {
		"title" : "Apply On Actor",
		"settings" : ApplyOnActorSettings,
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"is_final" : true,
		"tooltip" : "Applies point attributes and optional transforms onto existing scene nodes.\nWhen target count != point count, targets are reused cyclically (the last write wins).",
		"aliases" : ["Apply On Actor"],
		"category" : "Spawner",
	}

func _scene_root(ctx : LoomData.EvaluationContext) -> Node:
	if ctx.owner and ctx.owner.get_tree():
		return ctx.owner.get_tree().current_scene if ctx.owner.get_tree().current_scene else ctx.owner
	if Engine.is_editor_hint():
		return editor_edited_scene_root()
	return null

func _targets_from_stream(in_data : LoomData.Data) -> Array:
	var stream = in_data.findStream(settings.target_stream_attribute)
	if stream == null:
		return []
	if stream.data_type != LoomData.DataType.NodePath and stream.data_type != LoomData.DataType.NodeMesh:
		setError("Target stream '%s' must contain nodes" % settings.target_stream_attribute)
		return []
	var out : Array = []
	var num_valid := 0
	for value in stream.container:
		if value is Node:
			out.append(value)
			num_valid += 1
		else:
			out.append(null)
	if num_valid == 0 and not stream.container.is_empty():
		setError("Target stream '%s' contains no live Node references" % settings.target_stream_attribute)
		return []
	return out

func _targets_from_scene(root : Node) -> Array:
	if root == null:
		return []
	if settings.target_mode == ApplyOnActorSettings.eTargetMode.NodePath:
		if settings.target_node_path == NodePath():
			return []
		var node = root.get_node_or_null(settings.target_node_path)
		return [node] if node else []
	if settings.target_mode == ApplyOnActorSettings.eTargetMode.Group:
		var group : String = settings.group_name.strip_edges()
		if group == "":
			return []
		return root.get_tree().get_nodes_in_group(group)
	return []

func _resolve_assign_target(node : Node) -> Node:
	if node == null:
		return null
	if settings.target_child_path != NodePath():
		# Only a node inside the target: "../Other" would edit something the
		# target mode did not select.
		var child = node.get_node_or_null(settings.target_child_path)
		if LoomSpawnUtil.is_inside(node, child):
			return child
	return node

func _apply_transform(node : Node, in_data : LoomData.Data, idx : int) -> void:
	if not settings.apply_transform_to_node3d:
		return
	var node3d := node as Node3D
	if node3d == null:
		return
	var trs = in_data.getTransformsStream()
	if trs == null:
		return
	var placed : Transform3D = trs.atIndex(idx)
	LoomSpawnUtil.record_change(last_changes, node3d, &"global_transform", node3d.global_transform, placed)
	node3d.global_transform = placed

## In the editor, keeps only targets inside the edited scene (a group or a
## path could otherwise reach the editor's own nodes); reports how many were
## dropped. At runtime every target is kept.
func _targets_in_edited_scene(targets : Array) -> Array:
	if not Engine.is_editor_hint():
		return targets
	var scene_root := editor_edited_scene_root()
	var kept : Array = []
	var dropped := 0
	for target in targets:
		if target is Node and LoomSpawnUtil.is_inside(scene_root, target):
			kept.append(target)
		else:
			if target != null:
				dropped += 1
			kept.append(null)
	if dropped > 0:
		setError("%d target node(s) are outside the edited scene and were left unchanged" % dropped)
	return kept

## Records the writes of this run as one editor undo entry, merged with the
## previous entry of this node, so undo restores the values from before the
## first of several consecutive regenerations. No-op outside the editor.
func _commit_undo() -> void:
	if last_changes.is_empty():
		return
	var ei := editor_interface()
	if ei == null or not ei.has_method("get_editor_undo_redo"):
		return
	var undo_redo = ei.call("get_editor_undo_redo")
	if undo_redo == null:
		return
	undo_redo.create_action("Apply On Actor '%s'" % name, UndoRedo.MERGE_ENDS)
	var changes : Array = last_changes.values()
	for change in changes:
		if not is_instance_valid(change[0]):
			continue
		if change[1] is StringName:
			undo_redo.add_do_property(change[0], change[1], change[3])
		else:
			undo_redo.add_do_method(change[0], "set_indexed", change[1], change[3])
	# Undo runs its steps in the order they are added: newest first, so a
	# nested write (position:y) is undone before the whole value it sits in
	# (global_transform) gets its original back.
	changes.reverse()
	for change in changes:
		if not is_instance_valid(change[0]):
			continue
		if change[1] is StringName:
			undo_redo.add_undo_property(change[0], change[1], change[2])
		else:
			undo_redo.add_undo_method(change[0], "set_indexed", change[1], change[2])
	# The values are already set; committing must not set them again.
	undo_redo.commit_action(false)

func execute(ctx : LoomData.EvaluationContext):
	var in_data : LoomData.Data = require_input(0, ctx)
	if in_data == null:
		return
	if handleMissingOwner(ctx):
		return
	var in_size := in_data.size()
	if in_size == 0:
		set_output(0, in_data)
		return

	last_changes = {}
	for prop_name in settings.assign_attributes.keys():
		var refused := LoomSpawnUtil.forbidden_property_reason(String(prop_name), "Assigned property")
		if refused != "":
			setError(refused)
			return

	var root := _scene_root(ctx)
	var targets : Array = _targets_from_stream(in_data) if settings.target_mode == ApplyOnActorSettings.eTargetMode.FromNodeStream else _targets_from_scene(root)
	if targets.is_empty():
		setError("No target nodes found for Apply On Actor")
		return
	targets = _targets_in_edited_scene(targets)

	var streams_to_assign : Array = []
	for prop_name in settings.assign_attributes.keys():
		var stream_name : String = String(settings.assign_attributes[prop_name]).strip_edges()
		if stream_name == "":
			continue
		var stream = in_data.findStream(stream_name)
		if stream == null:
			continue
		var stream_size : int = stream.container.size()
		if stream_size != in_size and stream_size != 1:
			push_warning("Apply On Actor: stream '%s' has %d values but input has %d points — out-of-range points are skipped" % [stream_name, stream_size, in_size])
		streams_to_assign.append({ "property": String(prop_name), "stream": stream })

	var overrides : Array = []
	if not settings.property_overrides.is_empty():
		var prepared = LoomSpawnUtil.prepare_property_overrides(self, in_data, settings.property_overrides)
		if prepared == null:
			return
		overrides = prepared
	var override_problems := {}
	# In the editor an override path ("../../x") may not leave the edited scene.
	var edited_root : Node = editor_edited_scene_root() if Engine.is_editor_hint() else null

	for i in range(in_size):
		var target_idx : int = i if targets.size() == in_size else i % targets.size()
		var target = _resolve_assign_target(targets[target_idx])
		if target == null:
			continue
		_apply_transform(target, in_data, i)
		for item in streams_to_assign:
			var stream = item.stream
			var read_idx : int = LoomData.bcast_idx(stream.container.size(), i)
			if read_idx < stream.container.size():
				var value = stream.container[read_idx]
				LoomSpawnUtil.record_change(last_changes, target, StringName(item.property), target.get(item.property), value)
				target.set(item.property, value)
		# Property overrides resolve from the target actor itself (not
		# target_child_path), like Spawn Scenes resolves from the instance root.
		if not overrides.is_empty() and targets[target_idx] is Node:
			LoomSpawnUtil.apply_property_overrides(targets[target_idx], overrides, i, override_problems, false, last_changes, edited_root)
	LoomSpawnUtil.report_override_problems(self, override_problems)
	_commit_undo()

	if Engine.is_editor_hint():
		editor_mark_scene_unsaved()
	set_output(0, in_data)
