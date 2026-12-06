@tool
class_name LoomTableView
extends VBoxContainer
## A scrolling table: a row of column titles above a LoomTableGrid that draws
## only the cells on screen.
##
## The owner declares the columns with clearColumns(), addColumn() for each one
## and commitColumns(), sets num_rows, and supplies the cell text through
## setColumnCallback() / setCellCallback() (see LoomTableGrid). A handle to the
## right of every title resizes that column. Declaring the same titles again
## keeps the existing title controls and any width the user dragged, so an
## owner that rebuilds its columns after every graph evaluation does not make
## the header flicker or forget the user's layout.
##
## Geometry is read from the title row after it has laid itself out, so the
## cells always line up with their titles without waiting a frame.

## Left click on a cell (also while dragging over the rows).
signal cell_clicked( row : int, col : int )
## Left double click on a row.
signal row_double_clicked( row : int )
## Left click on a column title.
signal title_clicked( col : int )

## The title row: the chrome colour with a hairline under it, quiet left-aligned titles over the cells' text.
const TITLE_BACKGROUND := LoomStyle.CHROME
const TITLE_FONT_SIZE := 12
## A column's cells start this far left of its title (the grid indents the text
## by the same amount, so text and title share their left edge)...
const CELL_LEAD := 4.0
## ...and end this far right of the title's left edge plus its width.
const CELL_TAIL := 2.0

## One title label per column; the last one is an empty filler whose left edge
## closes the last real column (and whose handle resizes it).
var columns : Array[ Label ] = []
## Left edge of every column (filler included) and each column's width, in
## table content coordinates (before horizontal scrolling).
var col_starts : Array[ float ] = []
var col_widths : Array[ float ] = []
## Number of rows the grid shows.
var num_rows : int = 0:
	set( value ):
		num_rows = maxi( 0, value )
		_apply_row_count()

var _title_style := StyleBoxFlat.new()
var _owner_column_callback : Callable
# [title, initial width] pairs declared since the last clearColumns().
var _declared : Array = []
# Width the user dragged, per column title.
var _dragged_widths := {}
# Pointer drag over the rows, and the cell it last reported.
var _dragging := false
var _drag_row := -1
var _drag_col := -1

@onready var _titles_scroll : ScrollContainer = $TitlesContainer
@onready var _title_row : HBoxContainer = %ColumnTitles
@onready var _grid : LoomTableGrid = $ScrollContainer
@onready var _contents : Control = $ScrollContainer/Contents

func _init() -> void:
	_title_style.bg_color = TITLE_BACKGROUND
	_title_style.border_color = LoomStyle.EDGE
	_title_style.border_width_bottom = 1
	_title_style.content_margin_top = 3
	_title_style.content_margin_bottom = 3

func _ready() -> void:
	_title_row.sort_children.connect( _read_geometry )
	_title_row.gui_input.connect( _on_column_titles_gui_input )
	_contents.mouse_filter = Control.MOUSE_FILTER_STOP
	_contents.gui_input.connect( _on_contents_gui_input )
	_grid.get_h_scroll_bar().value_changed.connect( _on_grid_scrolled )
	_titles_scroll.get_h_scroll_bar().value_changed.connect( _on_titles_scrolled )
	visibility_changed.connect( _on_visibility_changed )

# --- Columns ----------------------------------------------------------------------

## Starts a new column declaration; the grid shows nothing until commitColumns().
func clearColumns() -> void:
	_declared.clear()
	num_rows = 0

## Declares the next column, `initial_width` pixels wide at least (a column
## the user resized keeps that width instead).
func addColumn( text : String, initial_width : int ) -> void:
	_declared.append( [ text, initial_width ] )

## Applies the declared columns. Calling it again without clearColumns() keeps
## the same columns.
func commitColumns() -> void:
	if not is_node_ready():
		return
	var wanted : Array = _declared.duplicate()
	wanted.append( [ "", 0 ] )
	if not _titles_match( wanted ):
		_rebuild_titles( wanted )
	else:
		for idx in range( wanted.size() ):
			_size_title( columns[ idx ], wanted[ idx ][ 0 ], wanted[ idx ][ 1 ] )
	refreshUI()

func _titles_match( wanted : Array ) -> bool:
	if wanted.size() != columns.size():
		return false
	for idx in range( wanted.size() ):
		if not is_instance_valid( columns[ idx ] ) or columns[ idx ].text != wanted[ idx ][ 0 ]:
			return false
	return true

func _rebuild_titles( wanted : Array ) -> void:
	for child in _title_row.get_children():
		_title_row.remove_child( child )
		child.queue_free()
	columns.clear()
	for idx in range( wanted.size() ):
		if idx > 0:
			var handle := LoomColumnSplitter.new()
			handle.dragged.connect( _on_handle_dragged.bind( handle ) )
			_title_row.add_child( handle )
		var title := Label.new()
		title.text = wanted[ idx ][ 0 ]
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.add_theme_stylebox_override( "normal", _title_style )
		title.add_theme_color_override( "font_color", LoomStyle.MUTED )
		title.add_theme_font_size_override( "font_size", LoomStyle.px( TITLE_FONT_SIZE ) )
		_size_title( title, wanted[ idx ][ 0 ], wanted[ idx ][ 1 ] )
		_title_row.add_child( title )
		columns.append( title )

func _size_title( title : Label, text : String, initial_width : int ) -> void:
	if _dragged_widths.has( text ):
		title.clip_text = true
		title.custom_minimum_size.x = _dragged_widths[ text ]
	else:
		title.clip_text = false
		title.custom_minimum_size.x = initial_width

# A handle resized the title just before it: remember the width under that
# title so a rebuild keeps it.
func _on_handle_dragged( _amount : int, handle : LoomColumnSplitter ) -> void:
	var index := handle.get_index() - 1
	var title := _title_row.get_child( index ) as Label if index >= 0 else null
	if title != null:
		_dragged_widths[ title.text ] = title.custom_minimum_size.x

# Called after the title row laid out its children: the column geometry
# follows the titles' actual rectangles.
func _read_geometry() -> void:
	col_starts.clear()
	col_widths.clear()
	for title in columns:
		if not is_instance_valid( title ):
			continue
		col_starts.append( title.position.x - CELL_LEAD )
		col_widths.append( title.size.x + CELL_TAIL )
	_grid.col_starts = col_starts
	_grid.col_widths = col_widths
	_contents.custom_minimum_size.x = _title_row.size.x
	_grid.queue_redraw()

## Re-reads the column geometry and redraws the cells.
func refreshUI() -> void:
	if not is_node_ready():
		return
	_title_row.queue_sort()
	_apply_row_count()
	_grid.queue_redraw()

func _apply_row_count() -> void:
	if not is_node_ready():
		return
	_grid.num_rows = num_rows
	_contents.custom_minimum_size.y = num_rows * _grid.line_height
	_grid.queue_redraw()

# --- Scrolling ------------------------------------------------------------------------

func _on_grid_scrolled( value : float ) -> void:
	_titles_scroll.scroll_horizontal = int( value )

func _on_titles_scrolled( value : float ) -> void:
	_grid.scroll_horizontal = int( value )

func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		refreshUI()

# --- Cells ----------------------------------------------------------------------------

## Formatter the grid calls for every visible cell of the current column.
func setCellCallback( new_cell_callback : Callable ) -> void:
	_grid.cell_contents = new_cell_callback

## Callback the grid calls once per visible column before its cells; it may pick
## that column's formatter with setCellCallback().
func setColumnCallback( new_callback : Callable ) -> void:
	_owner_column_callback = new_callback
	_grid.column_callback = _on_column_begins

# Every column starts with the generic formatter, so a column whose type the
# owner does not format shows str(value) instead of running the previous
# column's typed formatter on a value of another type.
func _on_column_begins( cell ) -> void:
	_grid.cell_contents = _generic_cell_contents
	if _owner_column_callback.is_valid():
		_owner_column_callback.call( cell )

# Generic formatter: str() of the owner's current `container` entry for the
# row, mapped through the owner's _container_index_for_cell() when it has one.
# Duck-typed so the table needs to know nothing about the owner's data.
func _generic_cell_contents( cell ) -> void:
	cell.text = ""
	var source : Object = _owner_column_callback.get_object() if _owner_column_callback.is_valid() else null
	if source == null or not is_instance_valid( source ):
		return
	var values = source.get( "container" )
	var indexable : bool = values is Array or typeof( values ) >= TYPE_PACKED_BYTE_ARRAY
	if not indexable:
		return
	var at = source._container_index_for_cell( cell.row ) if source.has_method( "_container_index_for_cell" ) else cell.row
	if not ( at is int ) or at < 0 or at >= values.size():
		return
	cell.text = _value_text( values[ at ] )

static func _value_text( value ) -> String:
	if not ( value is Object ):
		return str( value )
	if not is_instance_valid( value ):
		return ""
	return str( value.get( "resource_path" ) ) if value is Resource else str( value.get( "name" ) )

## Highlights table row `new_row` (-1 for none).
func setSelectedRow( new_row : int ) -> void:
	_grid.selected_row = new_row
	_grid.queue_redraw()

## Font size of the cells; rows are 1.4 times as tall.
func setRowHeight( new_height : float ) -> void:
	_grid.font_size = int( new_height )
	_grid.line_height = int( new_height * 1.4 )
	_apply_row_count()

# --- Pointer ------------------------------------------------------------------------

## Column under content x coordinate `ex` (the filler area counts as the last
## column), or -1 when there are no columns.
func findColAtX( ex : float ) -> int:
	var last_column := col_starts.size() - 2
	if last_column < 0:
		return -1
	var col := 0
	while col < last_column and ex >= col_starts[ col + 1 ]:
		col += 1
	return col

func _row_at( content_y : float ) -> int:
	if _grid.line_height <= 0:
		return -1
	var row := int( floor( content_y / float( _grid.line_height ) ) )
	return row if row >= 0 and row < num_rows else -1

func _on_contents_gui_input( event : InputEvent ) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed and button.double_click:
			var row := _row_at( button.position.y )
			if row >= 0:
				row_double_clicked.emit( row )
				accept_event()
		elif button.pressed:
			_dragging = true
			_drag_row = -1
			_drag_col = -1
			_report_cell( button.position )
		elif _dragging:
			_report_cell( button.position )
			_dragging = false
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_report_cell( motion.position )

# Emits cell_clicked for the cell at `at`, except during a drag when it is the
# cell already reported (selecting a row can be costly for the owner).
func _report_cell( at : Vector2 ) -> void:
	var row := _row_at( at.y )
	if row < 0:
		return
	var col := maxi( 0, findColAtX( at.x ) )
	if row == _drag_row and col == _drag_col:
		return
	_drag_row = row
	_drag_col = col
	cell_clicked.emit( row, col )

func _on_column_titles_gui_input( event : InputEvent ) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
		title_clicked.emit( findColAtX( button.position.x ) )
