@tool
class_name FlowColumnSplitter
extends ColorRect
## A thin vertical handle between two column titles. Dragging it resizes the
## control just before it in the parent container.

## Emitted while dragging, with the change in width since the last event.
signal dragged(amount: int)

const HANDLE_WIDTH := 5
const MIN_COLUMN_WIDTH := 10.0

var _grab_x := 0.0
var _grab_width := 0.0
var _dragging := false

func _init() -> void:
	custom_minimum_size.x = HANDLE_WIDTH
	mouse_default_cursor_shape = Control.CURSOR_HSIZE

func _column() -> Control:
	var index := get_index()
	if index <= 0 or get_parent() == null:
		return null
	return get_parent().get_child(index - 1) as Control

func _gui_input(event: InputEvent) -> void:
	var mouse_button := event as InputEventMouseButton
	if mouse_button != null and mouse_button.button_index == MOUSE_BUTTON_LEFT:
		_dragging = mouse_button.pressed
		var column := _column()
		if _dragging and column != null:
			_grab_x = mouse_button.global_position.x
			_grab_width = column.size.x
			if column is Label:
				column.clip_text = true
		accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		var column := _column()
		if column == null:
			return
		var before := column.custom_minimum_size.x
		column.custom_minimum_size.x = maxf(MIN_COLUMN_WIDTH, _grab_width + motion.global_position.x - _grab_x)
		dragged.emit(int(column.custom_minimum_size.x - before))
		accept_event()
