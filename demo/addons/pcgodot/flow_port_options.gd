@tool
class_name LoomPortOptions
extends HBoxContainer
## The strip under a node's ports with the chevron that shows or hides the
## inputs nothing is connected to.

signal expanded_changed(expanded: bool)

const CHEVRON_DOWN := preload("res://addons/pcgodot/resources/arrow_down.png")
const CHEVRON_UP := preload("res://addons/pcgodot/resources/arrow_up.png")

var _toggle : TextureButton

func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS

	_toggle = TextureButton.new()
	_toggle.name = "ToggleButton"
	_toggle.toggle_mode = true
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.texture_normal = CHEVRON_DOWN
	_toggle.texture_pressed = CHEVRON_UP
	_toggle.stretch_mode = TextureButton.STRETCH_KEEP_CENTERED
	_toggle.custom_minimum_size.y = 16
	_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toggle.toggled.connect(expanded_changed.emit)
	add_child(_toggle)

## Sets the chevron without emitting expanded_changed.
func set_expanded(expanded: bool) -> void:
	_toggle.set_pressed_no_signal(expanded)

func is_expanded() -> bool:
	return _toggle.button_pressed
