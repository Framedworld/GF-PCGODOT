@tool
extends RefCounted
## Comment frames on the canvas: creating one around the selection (C),
## attaching and detaching nodes, fitting a frame to its nodes, rebuilding the
## frames from the resource, and retiring deleted frames.
##
## A deleted frame is not freed at once: GraphEdit still sorts its children a
## frame later and would touch a freed frame. It is hidden, renamed, marked
## [constant RETIRED_META] and freed a moment later; everything that walks the
## canvas skips retired frames.

const RETIRED_META := &"flow_retired"
const DEFAULT_TITLE := "My Comments..."
const DEFAULT_TINT := Color("#3d5a73")
## Size of a comment added with nothing selected.
const EMPTY_COMMENT_SIZE := Vector2(400, 250)

var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


static func is_retired(node: Node) -> bool:
	return node is GraphFrame and node.has_meta(RETIRED_META)


func live_frames() -> Array[GraphFrame]:
	var frames: Array[GraphFrame] = []
	for child in _e.gedit.get_children():
		if child is GraphFrame and not is_retired(child):
			frames.append(child)
	return frames


func has_frame(frame_name: StringName) -> bool:
	if String(frame_name).is_empty():
		return false
	var frame := _e.gedit.get_node_or_null(NodePath(frame_name)) as GraphFrame
	return frame != null and is_instance_valid(frame) and frame.get_parent() == _e.gedit and not is_retired(frame)


## [param rect] grown by the comment padding on every side.
func padded(rect: Rect2) -> Rect2:
	return rect.grow_individual(_e.comment_padding.x, _e.comment_padding.y, _e.comment_padding.x, _e.comment_padding.y)


## C: a comment frame around the selected nodes (which get attached to it), or
## a default-size one centred on the mouse when nothing is selected. One undo step.
func add_comment() -> GraphFrame:
	var before := _e.get_graph_snapshot()
	var wrapped := _e.getSelectedNodes()
	var area: Rect2
	if wrapped.is_empty():
		var mouse: Vector2 = _e.localToGraphCoords(_e.gedit.get_local_mouse_position())
		area = Rect2(mouse - EMPTY_COMMENT_SIZE * 0.5, EMPTY_COMMENT_SIZE)
	else:
		area = padded(_e.getRectOfNodes(wrapped))
	var frame := GraphFrame.new()
	frame.name = _e.getNewName("comment")
	frame.title = DEFAULT_TITLE
	frame.position_offset = area.position
	frame.size = area.size
	frame.tint_color = DEFAULT_TINT
	frame.tint_color_enabled = true
	_e.gedit.add_child(frame)
	_e._mark_status_counts_dirty()
	for node in wrapped:
		move_node_to(node.name, frame.name)
	fit_to_nodes(frame)
	_e.queueSave()
	_e.record_undo_action("Add Comment", before)
	return frame


func frame_at(graph_position: Vector2) -> GraphFrame:
	for frame in live_frames():
		if Rect2(frame.position_offset, frame.size).has_point(graph_position):
			return frame
	return null


## Attaches the selected nodes to [param frame] (moving them out of any other
## frame). Returns how many were attached.
func attach_selection(frame: GraphFrame) -> int:
	if frame == null:
		return 0
	var attached := 0
	for node in _e.getSelectedNodes():
		if is_instance_valid(node) and _e.gedit.get_element_frame(node.name) != frame and move_node_to(node.name, frame.name):
			attached += 1
	if attached > 0:
		_after_membership_change(frame)
	return attached


## Detaches the selected nodes that are in [param frame]. Returns how many.
func detach_selection(frame: GraphFrame) -> int:
	if frame == null:
		return 0
	var detached := 0
	for node in _e.getSelectedNodes():
		if is_instance_valid(node) and _e.gedit.get_element_frame(node.name) == frame:
			_e.gedit.detach_graph_element_from_frame(node.name)
			detached += 1
	if detached > 0:
		_after_membership_change(frame)
	return detached


func _after_membership_change(frame: GraphFrame) -> void:
	fit_to_nodes(frame)
	_e.queueSave()
	_e._mark_status_counts_dirty()


## Resizes [param frame] to wrap its attached nodes (left alone when it has none).
func fit_to_nodes(frame: GraphFrame) -> void:
	if frame == null:
		return
	var members: Array[GraphNode] = []
	for member_name in _e.gedit.get_attached_nodes_of_frame(frame.name):
		var member := _e.gedit.get_node_or_null(NodePath(member_name)) as GraphNode
		if member != null:
			members.append(member)
	if members.is_empty():
		return
	var area := padded(_e.getRectOfNodes(members))
	frame.position_offset = area.position
	frame.size = area.size


## The frame context menu's "Add / Remove Selected Nodes", each one undo step
## when it changed something.
func on_menu(menu_id: int, frame: GraphFrame) -> void:
	if frame == null:
		return
	var before := _e.get_graph_snapshot()
	if menu_id == LoomEditor.IDM_FRAME_ADD_SELECTED_NODES:
		var added := attach_selection(frame)
		_e.update_status_bar(LoomI18n.t("Added %d nodes to comment") % added if added > 0 else LoomI18n.t("No nodes added to comment"))
		if added > 0:
			_e.record_undo_action("Add Nodes to Comment", before)
	elif menu_id == LoomEditor.IDM_FRAME_REMOVE_SELECTED_NODES:
		var removed := detach_selection(frame)
		_e.update_status_bar(LoomI18n.t("Removed %d nodes from comment") % removed if removed > 0 else LoomI18n.t("No nodes removed from comment"))
		if removed > 0:
			_e.record_undo_action("Remove Nodes from Comment", before)


# --- attachments ------------------------------------------------------------------

func is_node_in(node_name: StringName, frame: GraphFrame) -> bool:
	return frame != null and _e._has_graph_node(node_name) and _e.gedit.get_element_frame(node_name) == frame


## Attaches a free-standing node to a live frame, once per [param seen] set
## (a node listed by two frames goes to the first). Returns true when attached.
func attach_if_free(node_name: StringName, frame_name: StringName, seen: Dictionary) -> bool:
	if seen.has(node_name) or not (_e._has_graph_node(node_name) and has_frame(frame_name)):
		return false
	if _e.gedit.get_element_frame(node_name) != null:
		return false
	_e.gedit.attach_graph_element_to_frame(node_name, frame_name)
	seen[node_name] = true
	return true


## Moves a node into another frame (out of the one it is in). Returns true when moved.
func move_node_to(node_name: StringName, frame_name: StringName) -> bool:
	if not (_e._has_graph_node(node_name) and has_frame(frame_name)):
		return false
	var target := _e.gedit.get_node_or_null(NodePath(frame_name)) as GraphFrame
	var current := _e.gedit.get_element_frame(node_name)
	if current == target:
		return false
	if current != null:
		_e.gedit.detach_graph_element_from_frame(node_name)
	return attach_if_free(node_name, frame_name, {})


## Frame members GraphEdit still lists although the node is gone or elsewhere.
func stale_attachments() -> Array:
	var stale: Array = []
	for frame in live_frames():
		for member_name in _e.gedit.get_attached_nodes_of_frame(frame.name):
			if not is_node_in(member_name, frame):
				stale.append({"frame": String(frame.name), "node": String(member_name)})
	return stale


func detach_node_everywhere(node_name: StringName) -> void:
	if String(node_name).is_empty():
		return
	for frame in live_frames():
		if _e.gedit.get_attached_nodes_of_frame(frame.name).has(node_name):
			_e.gedit.detach_graph_element_from_frame(node_name)


func _detach_members(frame: GraphFrame) -> void:
	if frame == null or not is_instance_valid(frame) or frame.get_parent() != _e.gedit:
		return
	for member_name in _e.gedit.get_attached_nodes_of_frame(frame.name):
		if _e._has_graph_node(member_name) and _e.gedit.get_element_frame(member_name) == frame:
			_e.gedit.detach_graph_element_from_frame(member_name)


## Rebuilds every frame from the resource's "frames" (replacing the canvas
## frames). Returns the number of frames in the resource.
func rebuild_from_resource() -> int:
	var graph := _e.current_resource
	if graph == null or graph.data.is_empty():
		return 0
	var described: Array = graph.data.get("frames", [])
	var existing := live_frames()
	if described.is_empty() and existing.is_empty():
		return 0
	var offset := _e._resource_paste_offset()
	for frame in existing:
		retire(frame)
	var seen := {}
	for entry in described:
		var frame := GraphFrame.new()
		frame.name = entry.get("name", "CommentFrame")
		frame.title = entry.get("title", "")
		frame.position_offset = (LoomNodeIO._parse_vector2(entry.get("position", Vector2.ZERO)) + offset) * _e.ui_scale
		frame.size = LoomNodeIO._parse_vector2(entry.get("size", Vector2(320, 200)))
		frame.tint_color = LoomNodeIO._parse_color(entry.get("tint_color", Color(1, 1, 1, 0.12)))
		frame.tint_color_enabled = true
		_e.gedit.add_child(frame)
		for member_name in entry.get("attached", []):
			attach_if_free(StringName(member_name), frame.name, seen)
	return described.size()


## Takes a frame off the canvas; see the class description.
func retire(frame: GraphFrame) -> void:
	if frame == null or not is_instance_valid(frame):
		return
	if frame.get_parent() != _e.gedit:
		frame.queue_free()
		return
	_detach_members(frame)
	_e.retired_graph_frame_counter += 1
	frame.selected = false
	frame.visible = false
	frame.set_meta(RETIRED_META, true)
	frame.name = StringName("__retired_flow_frame_%d" % _e.retired_graph_frame_counter)
	_free_later.call_deferred(frame)


func _free_later(frame: GraphFrame) -> void:
	# The dock may be gone by now (closed editor, freed test dock).
	if not is_instance_valid(_e):
		return
	var tree := _e.get_tree()
	if tree != null:
		await tree.create_timer(1.0).timeout
	if not is_instance_valid(frame) or not is_instance_valid(_e):
		return
	if frame.get_parent() == _e.gedit:
		_e.gedit.remove_child(frame)
	frame.queue_free()
