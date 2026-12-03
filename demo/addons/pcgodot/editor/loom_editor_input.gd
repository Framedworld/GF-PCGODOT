@tool
extends RefCounted
## Mouse and keyboard handling of the graph dock: right-drag panning, clicks on
## wires, the canvas shortcuts, the dock-wide hotkeys that must win over the
## GraphEdit, undo/redo keys and the per-node toggles they trigger.
##
## Canvas shortcuts (GraphEdit focused, no modifier unless noted):
## X / Delete delete, A inspect (Shift+A add node), C comment, E disable,
## D debug draw, T trace, R re-run selection, F / Home zoom to fit,
## Ctrl+Z undo, Ctrl+Shift+Z / Ctrl+Y redo. Double-click a wire to insert a
## reroute, Ctrl/Alt+click a wire to remove it, right-click opens the menu and
## right-drag pans.

## Pixels the mouse must travel with the right button held before it pans
## instead of opening the context menu on release.
const PAN_THRESHOLD := 4.0

var _e: LoomEditor
var _pan_armed := false
var _pan_moved := false
var _pan_press_position := Vector2.ZERO
var _pan_press_scroll := Vector2.ZERO
## A right click this handler turned into a context menu; GraphEdit's own
## popup_request for the same click must be ignored.
var _swallow_popup_request := false


func _init(editor: LoomEditor) -> void:
	_e = editor


func consume_popup_suppression() -> bool:
	var swallowed := _swallow_popup_request
	_swallow_popup_request = false
	return swallowed


func _release_popup_suppression() -> void:
	_swallow_popup_request = false


# --- canvas input -------------------------------------------------------------

func handle_canvas_input(event: InputEvent) -> void:
	if _handle_pan(event):
		return
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		if _handle_left_click(click):
			_e.gedit.accept_event()
		return
	var key := event as InputEventKey
	if key != null and key.pressed:
		_handle_canvas_key(key)


## Right button: press arms a pan, motion past the threshold pans, a release
## without motion opens the context menu where it was clicked.
func _handle_pan(event: InputEvent) -> bool:
	var ge := _e.gedit
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_RIGHT:
		if button.pressed:
			_pan_armed = true
			_pan_moved = false
			_pan_press_position = button.position
			_pan_press_scroll = ge.scroll_offset
			ge.accept_event()
			return true
		if not _pan_armed:
			return false
		var dragged := _pan_moved or button.position.distance_to(_pan_press_position) >= PAN_THRESHOLD
		_pan_armed = false
		_pan_moved = false
		ge.accept_event()
		if not dragged:
			_swallow_popup_request = true
			_release_popup_suppression.call_deferred()
			_e._open_graph_context_menu(button.position)
		return true
	var motion := event as InputEventMouseMotion
	if motion == null or not _pan_armed:
		return false
	var travel := motion.position - _pan_press_position
	if _pan_moved or travel.length() >= PAN_THRESHOLD:
		_pan_moved = true
		ge.scroll_offset = _pan_press_scroll - travel
	ge.accept_event()
	return true


## Returns true when the click was used on a wire.
func _handle_left_click(click: InputEventMouseButton) -> bool:
	if not click.double_click:
		# Fix up anything stale before GraphEdit starts a selection or drag.
		_e.prepare_graph_for_interaction()
	var wants_reroute := click.double_click
	var wants_cut := click.ctrl_pressed or click.alt_pressed	# Alt: Unreal habit
	if not (wants_reroute or wants_cut):
		return false
	var wire = _e._wires.nearest_to(click.position)
	if wire == null:
		return false
	if wants_reroute:
		_e.insertRerouteOnConnection(wire.duplicate(), click.position)
		_e.update_status_bar("Inserted reroute")
	else:
		_e._on_graph_edit_disconnection_request(wire.from_node, wire.from_port, wire.to_node, wire.to_port)
		_e.update_status_bar("Disconnected %s → %s" % [wire.from_node, wire.to_node])
	return true


func _handle_canvas_key(key: InputEventKey) -> void:
	var bare := not (key.ctrl_pressed or key.alt_pressed or key.shift_pressed)
	if key.keycode == KEY_A:
		if key.shift_pressed:
			_e.openAddMenu()
			_e.gedit.accept_event()
		elif bare:
			toggle_inspect()
			_e.gedit.accept_event()
		return
	var action := _bare_key_action(key.keycode)
	if action.is_valid():
		# These letters do nothing with a modifier (GraphEdit keeps Ctrl+C etc.).
		if bare:
			action.call()
			_e.gedit.accept_event()
		return
	if key.ctrl_pressed and not key.alt_pressed:
		match key.keycode:
			KEY_Z:
				if step_history(key.shift_pressed):
					_e.accept_event()
			KEY_Y:
				if step_history(true):
					_e.accept_event()


func _bare_key_action(keycode: Key) -> Callable:
	match keycode:
		KEY_X, KEY_DELETE:
			return _e.deleteSelectedNodes
		KEY_C:
			return _e.addComment
		KEY_E:
			return toggle_disabled
		KEY_D:
			return toggle_debug
		KEY_T:
			return toggle_trace
		KEY_R:
			return rerun_selection
		KEY_F, KEY_HOME:
			return zoom_to_fit
	return Callable()


## Undo (or redo) in the history the dock records its actions in. Returns
## false when there is no undo manager (the key is then left to others).
func step_history(redo: bool) -> bool:
	var manager := _e.undo_redo
	if manager == null:
		return false
	var context: Object = _e._undo_context()
	if context != null:
		var history := manager.get_history_undo_redo(manager.get_object_history_id(context))
		if history != null:
			if redo:
				history.redo()
			else:
				history.undo()
	return true


# --- dock-wide hotkeys ----------------------------------------------------------

## Hotkeys handled in [method Node._input], before the GraphEdit consumes them:
## D debug draw (Alt+D clears all), A inspect, Shift+A add node, T trace,
## E disable. Only while the dock is visible, focus is in it (or nowhere) and
## no text field is being typed in.
func handle_hotkey(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if not (_e.visible and _e.is_visible_in_tree()) or not _focus_allows_hotkeys():
		return
	match key.keycode:
		KEY_D:
			# Ctrl+D is GraphEdit's duplicate; leave it to the canvas.
			if key.ctrl_pressed:
				return
			if key.alt_pressed:
				clear_all_debug()
			else:
				toggle_debug()
		KEY_A:
			if key.ctrl_pressed:
				return
			# Shift+A is the documented "add node" shortcut; plain A inspects.
			if key.shift_pressed:
				_e.openAddMenu()
			else:
				toggle_inspect()
		KEY_T:
			toggle_trace()
		KEY_E:
			toggle_disabled()
		_:
			return
	_e.get_viewport().set_input_as_handled()


func _focus_allows_hotkeys() -> bool:
	var focused := _e.get_viewport().gui_get_focus_owner()
	if focused == null:
		return true
	if focused is LineEdit or focused is TextEdit or focused.get_parent() is SpinBox:
		return false
	return _e.is_ancestor_of(focused)


# --- per-node toggles -----------------------------------------------------------

## The node under the mouse, front-most first, or null.
func node_under_cursor() -> LoomNodeWidget:
	var ge := _e.gedit
	var graph_point := (ge.get_local_mouse_position() + ge.scroll_offset) / ge.zoom
	var children := ge.get_children()
	for i in range(children.size() - 1, -1, -1):
		var node := children[i] as LoomNodeWidget
		if node != null and Rect2(node.position_offset, node.size).has_point(graph_point):
			return node
	return null


## Hotkeys act on the hovered node, or on the selection when nothing is hovered.
func hotkey_targets() -> Array:
	var hovered := node_under_cursor()
	return [hovered] if hovered != null else _e.getSelectedNodes()


## Sets [param property] of every target's settings to the opposite of the first
## target's value and reports it in the status line. Returns the targets.
func _flip_on_targets(property: StringName, on_text: String, off_text: String) -> Array:
	var targets := hotkey_targets()
	if targets.is_empty():
		return targets
	var first_settings = targets[0].settings
	var enable: bool = not first_settings.get(property) if first_settings else true
	var titles := PackedStringArray()
	for node in targets:
		if node is LoomNodeWidget and node.settings:
			node.settings.set(property, enable)
			node.dirty = true
			node.refreshFromSettings()
			titles.append(node.settings.title)
	_e.update_status_bar("%s: %s" % [on_text if enable else off_text, ", ".join(titles)])
	_e.queueRegen()
	return targets


func toggle_debug() -> void:
	var targets := _flip_on_targets(&"debug_enabled", "Debug ON", "Debug OFF")
	if not targets.is_empty():
		_e._refresh_inspector_if_showing_nodes(targets)


func toggle_trace() -> void:
	_flip_on_targets(&"trace", "Trace ON", "Trace OFF")


func toggle_disabled() -> void:
	_flip_on_targets(&"disabled", "DISABLED", "ENABLED")


func clear_all_debug() -> void:
	var cleared: Array = []
	for node in _e.getAllNodes():
		if node.settings and node.settings.debug_enabled:
			node.settings.debug_enabled = false
			node.dirty = true
			node.refreshFromSettings()
			cleared.append(node)
	_e.update_status_bar("Debug cleared on %d nodes" % cleared.size())
	_e._refresh_inspector_if_showing_nodes(cleared)
	_e.queueRegen()


## A: the hovered node's data, or the selection's.
func toggle_inspect() -> void:
	var hovered := node_under_cursor()
	if hovered != null:
		_e.analyzeNode(hovered)
	else:
		_e.analyzeSelection()


## R: re-runs the selected nodes (and what depends on them) now.
func rerun_selection() -> void:
	for node in _e.getSelectedNodes():
		node.dirty = true
	_e.evalGraph()


## Zooms and scrolls so every node is in view (F / Home).
func zoom_to_fit() -> void:
	var ge := _e.gedit
	var bounds := Rect2()
	var has_bounds := false
	for child in ge.get_children():
		var node := child as GraphNode
		if node == null:
			continue
		var rect := Rect2(node.position_offset, node.size)
		bounds = bounds.merge(rect) if has_bounds else rect
		has_bounds = true
	if not has_bounds or bounds.size.x <= 0.0:
		return
	var margin := Vector2(200.0, 200.0)
	var fit := ge.size / (bounds.size + margin)
	ge.zoom = clampf(minf(fit.x, fit.y), 0.1, 2.0)
	ge.scroll_offset = bounds.get_center() * ge.zoom - ge.size * 0.5
