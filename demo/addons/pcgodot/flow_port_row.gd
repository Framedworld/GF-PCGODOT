@tool
class_name FlowPortRow
extends HBoxContainer
## One row of a graph node: an input label on the left, an output label on the
## right. The node widget fills in the texts and the slot colours; the editor
## listens to the hover signals to know which exposed parameter the pointer is on.

## The pointer entered / left the input label.
signal input_hover_started
signal input_hover_ended

## Description of the input this row shows (label, name, data_type, port, and
## is_parameter for an exposed setting). Empty for an output-only row.
var port_info : Dictionary = {}

var in_label : Label
var out_label : Label

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS

	in_label = Label.new()
	in_label.name = "LabelIn"
	in_label.mouse_filter = Control.MOUSE_FILTER_PASS
	in_label.mouse_entered.connect(input_hover_started.emit)
	in_label.mouse_exited.connect(input_hover_ended.emit)
	add_child(in_label)

	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.custom_minimum_size.x = 32
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(spacer)

	out_label = Label.new()
	out_label.name = "LabelOut"
	out_label.mouse_filter = Control.MOUSE_FILTER_PASS
	out_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(out_label)

## True when the input is an exposed setting, not a data pin.
func is_parameter() -> bool:
	return bool(port_info.get("is_parameter", false))

## The node widget this row belongs to.
func node_widget() -> FlowNodeWidget:
	return get_parent() as FlowNodeWidget
