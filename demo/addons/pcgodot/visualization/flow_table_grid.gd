@tool
class_name LoomTableGrid
extends ScrollContainer
## The body of the Data Inspector table. It draws only the rows that are on
## screen, so a table with a million rows costs the same as one with twenty.
##
## The owner supplies the geometry (`col_starts`, `col_widths`, `num_rows`) and
## two callbacks. For each visible column the grid calls `column_callback(cell)`
## once, so the owner can choose how that column is formatted, then
## `cell_contents(cell)` for every visible row; the callback fills `cell.text`
## (and may change the alignment or colour) and the grid draws it.
##
## The scene gives this node one child, "Contents", whose minimum size is the
## full size of the table: that is what makes the scroll bars cover every row.

## What the callbacks receive and fill in.
class Cell:
	var row : int = 0
	var col : int = 0
	var text : String = ""
	var alignment : HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
	var font_size : int = 16
	var color : Color = LoomStyle.TEXT

const TEXT_MARGIN := 4.0

## Left edge of every column plus one trailing entry for the right edge of the
## last column, in table content coordinates (the grid applies its own
## horizontal scroll when drawing).
var col_starts : Array[float] = []
var col_widths : Array[float] = []
var num_rows : int = 0
var line_height : int = 0
var font_size : int = 16
var selected_row : int = -1

var cell_contents : Callable
var column_callback : Callable

var stripe_color := Color(1, 1, 1, 0.025)
var selection_color := Color(LoomStyle.ACCENT_DEEP, 0.95)
var divider_color := Color(1, 1, 1, 0.05)

func _ready() -> void:
	if line_height <= 0:
		line_height = get_theme_default_font_size() + 1
	get_h_scroll_bar().value_changed.connect(_on_scrolled)
	get_v_scroll_bar().value_changed.connect(_on_scrolled)
	var inset := StyleBoxFlat.new()
	inset.bg_color = LoomStyle.INSET
	add_theme_stylebox_override("panel", inset)
	var contents := get_node_or_null("Contents") as Control
	if contents != null:
		contents.custom_minimum_size = Vector2(400, 20)

func _on_scrolled(_value: float) -> void:
	queue_redraw()

func _draw() -> void:
	if col_starts.size() < 2 or line_height <= 0 or num_rows <= 0:
		return
	var first_row := clampi(scroll_vertical / line_height, 0, num_rows)
	var last_row := mini(num_rows, first_row + int(ceil(size.y / line_height)) + 1)
	var top := float(first_row * line_height - scroll_vertical)

	var shift := -float(scroll_horizontal)
	_draw_row_backgrounds(first_row, last_row, top)
	for col in range(col_starts.size() - 1):
		_draw_column(col, first_row, last_row, top, shift)
	for x in col_starts:
		draw_line(Vector2(x + shift - 2, 0), Vector2(x + shift - 2, size.y), divider_color)

func _draw_row_backgrounds(first_row: int, last_row: int, top: float) -> void:
	for row in range(first_row, last_row):
		var band := Rect2(0, top + (row - first_row) * line_height, size.x, line_height)
		if row == selected_row:
			draw_rect(band, selection_color)
		elif row % 2 == 1:
			draw_rect(band, stripe_color)

func _draw_column(col: int, first_row: int, last_row: int, top: float, shift: float) -> void:
	var left := col_starts[col] + shift
	var width := col_widths[col] if col < col_widths.size() else 0.0
	if left > size.x or left + width < 0.0:
		return	# scrolled out of view

	var cell := Cell.new()
	cell.col = col
	cell.row = first_row
	cell.font_size = font_size
	if column_callback.is_valid():
		column_callback.call(cell)
	if not cell_contents.is_valid():
		return

	var font := get_theme_default_font()
	var baseline := float(line_height / 3 * 2)
	for row in range(first_row, last_row):
		cell.row = row
		cell_contents.call(cell)
		var at := Vector2(left + TEXT_MARGIN, top + (row - first_row) * line_height + baseline)
		draw_string(font, at, cell.text, cell.alignment, width - 2.0 * TEXT_MARGIN, cell.font_size, cell.color)
