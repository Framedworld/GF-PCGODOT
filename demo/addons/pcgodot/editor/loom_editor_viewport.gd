@tool
extends RefCounted
## The 3D editor viewport as seen from the graph dock: where debug draws go
## ([method find_debug_world_node]) and moving the 3D view's orbit pivot onto a
## point picked in the Data Inspector ([method focus_viewport_on_point]).
##
## The focus runs over several frames: a hidden marker is placed at the point
## and selected, the 3D viewport's own "focus selection" is triggered, the
## result is checked and corrected from the camera if needed, and the user's
## selection is restored.

## Node3DEditorViewport::VIEW_CENTER_TO_SELECTION (node_3d_editor_plugin.h)
const SPATIAL_VIEW_CENTER_TO_SELECTION := 7
const VIEWPORT_FOCUS_MARKER_NAME := &"__FlowEditorViewportFocus"

var _viewport_focus_marker: Marker3D
var _pending_focus_world_position := Vector3.ZERO
var _focus_restore_selection: Array[Node] = []
var _e: LoomEditor


func _init(editor: LoomEditor) -> void:
	_e = editor


## Moves the 3D editor orbit pivot to [param world_position] while keeping view direction and distance.
## Engine path: focus_selection() sets cursor.pos only (distance unchanged). See node_3d_editor_plugin.cpp.
func focus_viewport_on_point(world_position: Vector3) -> bool:
	if not Engine.is_editor_hint():
		return false
	if not world_position.is_finite():
		return false
	EditorInterface.set_main_screen_editor("3D")
	_pending_focus_world_position = world_position
	_deferred_begin_viewport_focus.call_deferred()
	return true


func _deferred_begin_viewport_focus() -> void:
	var marker := _ensure_viewport_focus_marker(_pending_focus_world_position)
	if marker == null:
		_deferred_apply_viewport_focus_without_selection.call_deferred()
		return
	var selection := EditorInterface.get_selection()
	if selection == null:
		_deferred_apply_viewport_focus_without_selection.call_deferred()
		return
	_focus_restore_selection = selection.get_selected_nodes()
	selection.clear()
	selection.add_node(marker)
	_deferred_apply_viewport_focus.call_deferred()


func _deferred_apply_viewport_focus_without_selection() -> void:
	_focus_viewport_via_camera_basis(_pending_focus_world_position)


func _deferred_apply_viewport_focus() -> void:
	if not _invoke_spatial_editor_focus_selection():
		_focus_viewport_via_camera_basis(_pending_focus_world_position)
		_deferred_finish_viewport_focus.call_deferred()
	else:
		_deferred_verify_viewport_focus_alignment.call_deferred()


func _deferred_verify_viewport_focus_alignment() -> void:
	var measure := _measure_focus_alignment(_pending_focus_world_position)
	if float(measure.get("alignment_error", 0.0)) > 2.0:
		_focus_viewport_via_camera_basis(_pending_focus_world_position)
	_deferred_finish_viewport_focus.call_deferred()


func _deferred_finish_viewport_focus() -> void:
	var selection := EditorInterface.get_selection()
	if selection == null:
		_focus_restore_selection.clear()
		return
	selection.clear()
	for node in _focus_restore_selection:
		if is_instance_valid(node):
			selection.add_node(node)
	_focus_restore_selection.clear()


func _ensure_viewport_focus_marker(world_position: Vector3) -> Marker3D:
	var parent: Node = find_debug_world_node()
	if parent == null:
		parent = EditorInterface.get_edited_scene_root()
	if parent == null:
		return null
	if _viewport_focus_marker == null or not is_instance_valid(_viewport_focus_marker):
		var existing := parent.get_node_or_null(NodePath(str(VIEWPORT_FOCUS_MARKER_NAME)))
		if existing is Marker3D:
			_viewport_focus_marker = existing
		else:
			_viewport_focus_marker = Marker3D.new()
			_viewport_focus_marker.name = String(VIEWPORT_FOCUS_MARKER_NAME)
			parent.add_child(_viewport_focus_marker)
			if Engine.is_editor_hint() and parent == EditorInterface.get_edited_scene_root():
				_viewport_focus_marker.owner = parent
	_viewport_focus_marker.visible = false
	_viewport_focus_marker.global_position = world_position
	return _viewport_focus_marker


func _invoke_spatial_editor_focus_selection() -> bool:
	var spatial_viewport := _find_visible_spatial_editor_viewport()
	if spatial_viewport == null:
		return false
	# focus_selection is not exposed to ClassDB; _menu_option(VIEW_CENTER_TO_SELECTION) is the F-key path.
	if spatial_viewport.has_method("_menu_option"):
		spatial_viewport.call("_menu_option", SPATIAL_VIEW_CENTER_TO_SELECTION)
		return true
	var surface := _find_spatial_viewport_surface(spatial_viewport)
	if surface == null:
		return false
	surface.grab_focus()
	var shortcut: Shortcut = EditorInterface.get_editor_settings().get_shortcut("spatial_editor/focus_selection")
	if shortcut == null:
		return false
	for event in shortcut.events:
		if event is InputEventKey:
			var pressed_event := event.duplicate() as InputEventKey
			pressed_event.pressed = true
			surface.gui_input.emit(pressed_event)
			var released_event := event.duplicate() as InputEventKey
			released_event.pressed = false
			surface.gui_input.emit(released_event)
			return true
	return false


## Fallback when selection focus is unavailable: preserve camera basis, estimate orbit depth to target.
func _focus_viewport_via_camera_basis(world_position: Vector3) -> void:
	var camera := _get_active_spatial_editor_camera()
	if camera == null:
		return
	var xf := camera.global_transform
	var z_axis := xf.basis.z
	var distance := (xf.origin - world_position).dot(z_axis)
	if distance < 0.5:
		distance = maxf(8.0, xf.origin.distance_to(world_position))
	camera.global_transform = Transform3D(xf.basis, world_position + z_axis * distance)


func _measure_focus_alignment(target: Vector3) -> Dictionary:
	var camera := _get_active_spatial_editor_camera()
	if camera == null:
		return {"ok": false, "error": "no editor camera"}
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null:
		return {"ok": false, "error": "no editor viewport"}
	var center := viewport.size * 0.5
	var ray_origin := camera.project_ray_origin(center)
	var ray_dir := camera.project_ray_normal(center)
	var closest := ray_origin + ray_dir * ray_dir.dot(target - ray_origin)
	var alignment_error := closest.distance_to(target)
	var depth := (camera.global_position - target).dot(camera.global_transform.basis.z)
	return {
		"ok": true,
		"target": target,
		"alignment_error": alignment_error,
		"orbit_depth": depth,
		"camera_origin": camera.global_position,
	}


func _get_active_spatial_editor_camera() -> Camera3D:
	var spatial_viewport := _find_visible_spatial_editor_viewport()
	if spatial_viewport != null and spatial_viewport.has_method("get_camera_3d"):
		var viewport_camera: Camera3D = spatial_viewport.get_camera_3d()
		if viewport_camera != null:
			return viewport_camera
	for idx in range(4):
		var subviewport := EditorInterface.get_editor_viewport_3d(idx)
		if subviewport == null:
			continue
		var camera := subviewport.get_camera_3d()
		if camera != null:
			return camera
	return null


func _find_visible_spatial_editor_viewport() -> Node:
	var root := EditorInterface.get_editor_main_screen()
	return _find_visible_spatial_editor_viewport_descendant(root)


func _find_visible_spatial_editor_viewport_descendant(root: Node) -> Node:
	if root.get_class() == "Node3DEditorViewport" and (root as Control).is_visible_in_tree():
		return root
	for child in root.get_children():
		var match := _find_visible_spatial_editor_viewport_descendant(child)
		if match != null:
			return match
	return null


func _find_spatial_viewport_surface(spatial_viewport: Node) -> Control:
	var children := spatial_viewport.get_children()
	if children.size() >= 2 and children[1] is Control:
		return children[1] as Control
	return null


func find_debug_world_node() -> Node3D:
	if _e.resource_owner != null and _e.resource_owner is Node3D:
		return _e.resource_owner
	if not Engine.is_editor_hint():
		return null
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root is Node3D:
		return scene_root
	if scene_root == null:
		return null
	for candidate in scene_root.find_children("*", "Node3D", true, false):
		var node3d := candidate as Node3D
		if node3d != null:
			return node3d
	return null
