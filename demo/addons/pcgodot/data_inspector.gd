@tool
extends Control
## The Data Inspector: a spreadsheet of one port of the inspected graph node.
##
## The slot selector picks an output or input port of the node, the bulk
## selector one of its bulks. The table (LoomTableView) shows one row per point
## with the row number first and one column per stream component, as
## LoomDataTableModel lays them out. A text filter keeps the rows whose text
## contains it, a click on a title sorts by that column (again to reverse), a
## click on a row selects it for the node's debug draw and a double click also
## frames it in the 3D viewport. Sorting and filtering never touch the data.
##
## Only the cells on screen are formatted. Filtering and sorting a large table
## are spread over frames (LoomTableQuery), the final sort on a worker thread,
## so the editor stays responsive; the table keeps its previous rows until the
## new ones are ready and the stats line shows the progress.

## Kept for saved scenes that set it; changing it refreshes the table.
@export var data_ex : int = 0:
	set( new_value ):
		data_ex = new_value
		refresh()

## A table with more cells than this filters and sorts over several frames.
const SYNC_CELL_LIMIT := 50000
## Time spent on a running filter or sort per frame.
const FRAME_BUDGET_USEC := 6000
## Title width: text width plus padding, at least MIN_TITLE_WIDTH (shape
## summary columns hold long texts and get SHAPE_TITLE_WIDTH).
const TITLE_FONT_SIZE := 12
const TITLE_PADDING := 16
const MIN_TITLE_WIDTH := 60
const SHAPE_TITLE_WIDTH := 150

@onready var tv : LoomTableView = %LoomTableView
@onready var slot_selector : OptionButton = %SlotSelector
@onready var bulk_selector : OptionButton = %BulkSelector

## The inspected node, or null.
var node : LoomNodeWidget
## The Data shown, its table model and the model's column titles.
var data : LoomData.Data
var model : LoomDataTableModel
var col_titles : Array[String] = []
var col_streams_names : Array[String] = []
var num_rows : int = 0
var num_cols : int = 0
## Data row shown at each table row, after filtering and sorting.
var visible_rows : Array[int] = []

## Table column the rows are sorted by (0 = row number, -1 = data order).
## View-only: the data is never reordered.
var sort_col : int = -1
var sort_ascending : bool = true

## Which port and bulk of the node is shown.
var current_bulk_index := 0
var current_port_index := 0
var is_output : bool = true

## Container of the column being drawn (read by LoomTableView's generic cell
## formatter through _container_index_for_cell()).
var container

var _flow_editor : LoomEditor
var _filter := ""
var _query : LoomTableQuery
# Superseded queries whose worker-thread sort has not finished yet.
var _retired_queries : Array[LoomTableQuery] = []

func _ready() -> void:
	tv.cell_clicked.connect( onCellClicked )
	tv.row_double_clicked.connect( _on_table_row_double_clicked )
	tv.title_clicked.connect( onTitleClicked )
	%BtnRefresh.pressed.connect( _on_btn_refresh_pressed )
	slot_selector.item_selected.connect( _on_slot_selector_item_selected )
	bulk_selector.item_selected.connect( _on_bulk_selector_item_selected )
	%FilterEdit.text_changed.connect( _on_filter_edit_text_changed )
	set_process( false )
	_apply_look()
	refresh_localized_text()

# The header row in the toolbar's manner: a refresh button with the editor's icon, the node's name, the port and
# bulk drop-downs and the filter as dark fields, the row count quiet on the right. (Not while this scene itself
# is open for editing, so the styles are not saved into it.)
func _apply_look() -> void:
	if Engine.is_editor_hint() and is_inside_tree() and get_tree().edited_scene_root == self:
		return
	var row := $VBoxContainer/HBoxContainer as HBoxContainer
	row.add_theme_constant_override( "separation", LoomStyle.px( 6 ) )
	$VBoxContainer.add_theme_constant_override( "separation", LoomStyle.px( 4 ) )
	var refresh_button := %BtnRefresh as Button
	LoomStyle.style_tool( refresh_button )
	var icon := LoomIcons.get_icon( "Reload" )
	if icon != null:
		refresh_button.icon = icon
		refresh_button.text = ""
	var title := %LabelTitle as Label
	title.add_theme_color_override( "font_color", LoomStyle.ACCENT )
	title.add_theme_font_size_override( "font_size", LoomStyle.px( 13 ) )
	# (a label that may shorten its text asks for no width: give the node's name room before the fields)
	title.custom_minimum_size.x = LoomStyle.px( 150 )
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_stretch_ratio = 0.5
	for field in [ slot_selector, bulk_selector, %FilterEdit ]:
		LoomStyle.style_field( field )
	var search := LoomIcons.get_icon( "Search" )
	if search != null:
		( %FilterEdit as LineEdit ).right_icon = search
	var stats := %LabelStats as Label
	stats.add_theme_color_override( "font_color", LoomStyle.MUTED )
	stats.add_theme_font_size_override( "font_size", LoomStyle.px( 12 ) )

# A sort may still run on a worker thread for this inspector: wait for it
# before the queries go away. (Leaving the tree only pauses _process().)
func _notification( what : int ) -> void:
	if what == NOTIFICATION_PREDELETE:
		_drop_query()
		for query in _retired_queries:
			query.collect_abandoned( true )
		_retired_queries.clear()

func set_flow_editor( editor : LoomEditor ) -> void:
	_flow_editor = editor

## Inspects `new_node`. Its inspect mark goes on, the previous node's goes off.
## Passing the node already inspected (or null) stops inspecting.
func setNode( new_node : LoomNodeWidget ) -> void:
	var previous := node
	if previous:
		%LabelTitle.text = "..."
		if previous.settings:
			previous.settings.inspect_enabled = false
			previous.refreshFromSettings()
	if new_node and new_node != previous:
		node = new_node
		%LabelTitle.text = _node_title( node )
		node.settings.inspect_enabled = true
		current_bulk_index = node.settings.debug_bulk
		node.setupDrawDebug()
	else:
		node = null
		refresh()
	populateSlots()

static func _node_title( widget : LoomNodeWidget ) -> String:
	return widget.getLocalizedTitle() if widget.has_method( "getLocalizedTitle" ) else widget.get_title()

## True while a filter or sort is still being computed over several frames.
func is_busy() -> bool:
	return _query != null

# --- Table contents ---------------------------------------------------------------------------

## Re-reads the selected port of the node and rebuilds the table.
func refresh() -> void:
	if tv == null:
		return
	_drop_query()
	var previous_rows := num_rows
	data = _selected_data()
	model = LoomDataTableModel.new( data ) if data != null else null
	col_titles = model.titles() if model else ( [] as Array[String] )
	col_streams_names = model.stream_names() if model else ( [] as Array[String] )
	num_rows = model.row_count if model else 0
	num_cols = col_titles.size()
	if has_node( "%FilterEdit" ):
		_filter = %FilterEdit.text
	_declare_columns()
	_show_stats()
	# Rows of the previous table that still exist stay on screen until the
	# new filter and sort are ready.
	if num_rows < previous_rows:
		var kept : Array[int] = []
		kept.assign( visible_rows.filter( func( r : int ) -> bool: return r < num_rows ) )
		visible_rows = kept
	_run_query( LoomTableQuery.new( model, _filter, _model_sort_column(), sort_ascending ) )

# The Data of the selected port and bulk, or null. Keeps the node's debug draw
# on the bulk shown.
func _selected_data() -> LoomData.Data:
	if node == null:
		return null
	if not is_output:
		return node.get_bulk_input( current_bulk_index, current_port_index )
	var bulks : Array = node.generated_bulks
	if current_bulk_index >= bulks.size():
		current_bulk_index = 0
	if node.settings.debug_bulk != current_bulk_index:
		node.settings.debug_bulk = current_bulk_index
		node.setupDrawDebug()
	# A node that has not run yet has no bulk to show (get_bulk_output() would
	# report an error and return the same empty Data).
	if bulks.is_empty() or current_port_index >= bulks[ current_bulk_index ].size():
		return LoomData.Data.new()
	return node.get_bulk_output( current_bulk_index, current_port_index )

func _declare_columns() -> void:
	tv.clearColumns()
	tv.setColumnCallback( _on_column_begins )
	if model != null:
		var row_font_size := get_theme_default_font_size()
		tv.setRowHeight( row_font_size )
		tv.addColumn( "#", _index_column_width( row_font_size ) )
		var title_font := ThemeDB.fallback_font
		for title in col_titles:
			var text_width := title_font.get_string_size( title, HORIZONTAL_ALIGNMENT_LEFT, -1, TITLE_FONT_SIZE ).x
			var width := maxi( int( text_width ) + TITLE_PADDING, MIN_TITLE_WIDTH )
			tv.addColumn( title, maxi( width, SHAPE_TITLE_WIDTH ) if model.is_shape_summary else width )
	tv.commitColumns()

# Wide enough for the largest row number.
func _index_column_width( font_size : int ) -> int:
	var widest := str( maxi( 0, num_rows - 1 ) )
	return int( get_theme_default_font().get_string_size( widest, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size ).x ) + TITLE_PADDING

func _show_stats() -> void:
	if not has_node( "%LabelStats" ):
		return
	var text := model.summary_text() if model != null else ""
	if _query != null:
		text += " · %s %d%%" % [ LoomI18n.t( "working" ), int( 100.0 * _query.progress() ) ]
	%LabelStats.text = text

# The grid draws column by column: pick the formatter of the column about to
# be drawn. Column 0 is the row number, then the model's columns; the trailing
# filler column gets no formatter, so the grid skips it.
func _on_column_begins( cell : LoomTableGrid.Cell ) -> void:
	cell.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if cell.col == 0:
		tv.setCellCallback( _row_number_cell )
		return
	var model_col := cell.col - 1
	if model == null or model_col >= model.column_count():
		container = null
		tv.setCellCallback( Callable() )
		return
	var column : LoomDataTableModel.Column = model.columns[ model_col ]
	container = column.container
	cell.alignment = column.alignment
	tv.setCellCallback( _model_cell )

func _row_number_cell( cell : LoomTableGrid.Cell ) -> void:
	cell.text = str( _real_row( cell.row ) )

func _model_cell( cell : LoomTableGrid.Cell ) -> void:
	cell.text = model.cell_text( cell.col - 1, _real_row( cell.row ) ) if model != null else ""

## Data row shown at table row `table_row`.
func _real_row( table_row : int ) -> int:
	return visible_rows[ table_row ] if table_row >= 0 and table_row < visible_rows.size() else table_row

func _container_index_for_cell( table_row : int ) -> int:
	return LoomDataTableModel.value_index( container, _real_row( table_row ) ) if container != null else -1

# --- Filtering and sorting ----------------------------------------------------------------------

func _model_sort_column() -> int:
	if sort_col < 0:
		return LoomTableQuery.NO_SORT
	return LoomTableQuery.SORT_BY_ROW if sort_col == 0 else sort_col - 1

func _on_filter_edit_text_changed( new_text : String ) -> void:
	_filter = new_text
	_drop_query()
	_run_query( LoomTableQuery.new( model, _filter, _model_sort_column(), sort_ascending ) )

## Sorts by table column `col`; the same column again reverses the order.
func onTitleClicked( col : int ) -> void:
	if col < 0 or data == null:
		return
	if sort_col == col:
		sort_ascending = not sort_ascending
	else:
		sort_col = col
		sort_ascending = true
	# The rows shown are the filtered ones unless a filter is still running.
	var rows_are_current := _query == null
	_drop_query()
	if rows_are_current:
		_run_query( LoomTableQuery.new( model, "", _model_sort_column(), sort_ascending, visible_rows ) )
	else:
		_run_query( LoomTableQuery.new( model, _filter, _model_sort_column(), sort_ascending ) )

## Sorts the rows shown by the current sort column, at once.
func apply_sort() -> void:
	if sort_col < 0 or data == null or visible_rows.is_empty():
		return
	var rows_are_current := _query == null
	_drop_query()
	if rows_are_current:
		_set_rows( LoomTableQuery.new( model, "", _model_sort_column(), sort_ascending, visible_rows ).run() )
	else:
		_set_rows( LoomTableQuery.new( model, _filter, _model_sort_column(), sort_ascending ).run() )

# Small tables, or a query with nothing to filter or sort, finish here; others
# continue in _process().
func _run_query( query : LoomTableQuery ) -> void:
	var trivial := _filter.is_empty() and sort_col < 0
	if model == null or trivial or num_rows * ( num_cols + 1 ) <= SYNC_CELL_LIMIT:
		_set_rows( query.run() )
		return
	_query = query
	set_process( true )
	_show_stats()

func _process( _delta : float ) -> void:
	if _query != null and _query.step( FRAME_BUDGET_USEC, true ):
		var finished := _query
		_query = null
		_set_rows( finished.rows )
		_show_stats()
	elif _query != null:
		_show_stats()
	var running : Array[LoomTableQuery] = []
	running.assign( _retired_queries.filter( func( q : LoomTableQuery ) -> bool: return not q.collect_abandoned( false ) ) )
	_retired_queries = running
	if _query == null and _retired_queries.is_empty():
		set_process( false )

func _drop_query() -> void:
	if _query == null:
		return
	_query.abandon()
	if _query.is_sorting_on_thread():
		_retired_queries.append( _query )
	_query = null

func _set_rows( rows : Array[int] ) -> void:
	visible_rows = rows
	tv.num_rows = visible_rows.size()
	_show_selection()
	tv.refreshUI()

# Keeps the highlight on the data row the node's debug draw shows, wherever
# filtering and sorting put it.
func _show_selection() -> void:
	var selected := node.debug_row if node != null else -1
	tv.setSelectedRow( visible_rows.find( selected ) if selected >= 0 else -1 )

# --- Row selection ------------------------------------------------------------------------

## Selects table row `row`: the node's debug draw highlights its data row.
func onCellClicked( row : int, _col : int ) -> void:
	tv.setSelectedRow( row )
	if node:
		node.debug_row = _real_row( row )
		node.setupDrawDebug()

func _on_table_row_double_clicked( row : int ) -> void:
	if row < 0:
		return
	onCellClicked( row, 0 )
	if row >= visible_rows.size():
		return
	var world_position = _get_row_world_position( visible_rows[ row ] )
	if world_position == null:
		return
	var editor := _get_flow_editor()
	if editor and editor.has_method( "focus_viewport_on_point" ):
		editor.focus_viewport_on_point( world_position )

## Where data row `real_row` is in the world, or null: a shape summary row's
## bounds centre, else the row's position, else its value in the first Vector
## stream that has one, else its transform's origin.
func _get_row_world_position( real_row : int ) -> Variant:
	if data == null or real_row < 0:
		return null
	if model != null and model.is_shape_summary:
		return model.row_world_position( real_row )
	var longest := 0
	for stream in data.streams.values():
		if stream.get( "container", [] ) != null:
			longest = maxi( longest, stream.get( "container", [] ).size() )
	if real_row >= longest:
		return null
	var candidates : Array = []
	if data.hasStream( LoomData.AttrPosition ):
		candidates.append( LoomData.AttrPosition )
	for stream_name in data.streams:
		if data.streams[ stream_name ].data_type == LoomData.DataType.Vector:
			candidates.append( stream_name )
	for stream_name in candidates:
		var vectors := data.getVector3Container( stream_name )
		if real_row < vectors.size():
			return vectors[ real_row ]
	var transforms := data.getTransformsStream()
	if transforms != null and real_row < transforms.positions.size():
		return transforms.positions[ real_row ]
	return null

func _get_flow_editor() -> LoomEditor:
	if _flow_editor != null:
		return _flow_editor
	if node and node.has_method( "getEditor" ) and node.getEditor() is LoomEditor:
		return node.getEditor()
	var current : Node = self
	while current != null and not ( current is LoomEditor ):
		current = current.get_parent()
	return current as LoomEditor

# --- Port and bulk selectors ------------------------------------------------------------------

func refresh_localized_text() -> void:
	%BtnRefresh.tooltip_text = LoomI18n.t( "Refresh data" )
	%FilterEdit.placeholder_text = LoomI18n.t( "Filter rows..." )
	if node:
		%LabelTitle.text = _node_title( node )
	populateSlots()
	refresh()

func _on_btn_refresh_pressed() -> void:
	refresh()

func _on_slot_selector_item_selected( index : int ) -> void:
	if not node:
		return
	var outputs : int = node.getMeta().outs.size()
	is_output = index < outputs
	current_port_index = index if is_output else index - outputs
	current_bulk_index = 0
	populateBulks()
	refresh()

func _on_bulk_selector_item_selected( index : int ) -> void:
	current_bulk_index = index
	refresh()

## Lists the node's output ports, then its input ports, and selects the one
## shown (the first output when that port no longer exists).
func populateSlots() -> void:
	slot_selector.clear()
	if not node:
		return
	var meta := node.getMeta()
	var labels : Array = []
	for port in meta.outs:
		labels.append( port.label )
	for port in meta.ins:
		labels.append( port.label )
	for idx in range( labels.size() ):
		slot_selector.add_item( LoomI18n.tn( labels[ idx ] ), idx )
	var shown : int = current_port_index if is_output else meta.outs.size() + current_port_index
	if current_port_index < 0 or shown >= labels.size() or ( not is_output and current_port_index >= meta.ins.size() ):
		is_output = true
		current_port_index = 0
		shown = 0
	if shown < labels.size():
		slot_selector.select( shown )
	populateBulks()

## Lists the bulks of the selected side and selects the current one.
func populateBulks() -> void:
	bulk_selector.clear()
	var count : int = node.generated_bulks.size() if is_output else node.input_bulks.size()
	var label := LoomI18n.t( "Out Bulk %d" ) if is_output else LoomI18n.t( "In Bulk %d" )
	for idx in range( count ):
		bulk_selector.add_item( label % [ idx ], idx )
	if count > 0:
		current_bulk_index = clampi( current_bulk_index, 0, count - 1 )
		bulk_selector.select( current_bulk_index )
