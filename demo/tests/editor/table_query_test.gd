# table_query_test.gd
# LoomTableQuery sorts numeric and text columns with the engine's packed sort and
# filters with one loop per column; the rows must be exactly those of the
# reference rules (LoomDataTableModel.sort_less over sort_value, row_matches per
# row), stepped or threaded. Also covers the Data Inspector's frame-spread path for
# large tables and the table view's column handling.
class_name TableQueryTest extends GdUnitTestSuite

const INSPECTOR_SCENE := "res://addons/pcgodot/data_inspector.tscn"
const TABLE_SCENE := "res://addons/pcgodot/visualization/table_view.tscn"

func _data(n: int) -> LoomData.Data:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var d := LoomData.Data.new()
	var f := PackedFloat32Array()
	var i32 := PackedInt32Array()
	var i64 := PackedInt64Array()
	var dbl := PackedFloat64Array()
	var v3 := PackedVector3Array()
	var txt := PackedStringArray()
	var mixed := PackedStringArray()
	for i in n:
		var pick := rng.randi() % 5
		f.append([0.5, -0.0, 0.0, 2.0, -3.25][pick])
		i32.append([3, -7, 0, 20000000, 20000001][pick])
		i64.append([(1 << 40) + 1, 1 << 40, -5, 7, 0][pick])
		dbl.append([0.1, 0.1 + 1e-12, -1.0, 2.5, 0.0][pick])
		v3.append(Vector3(pick, -pick, 0.25 * pick))
		txt.append(["delta", "alpha", "", "Bravo", "alpha"][pick])
		mixed.append(["10", "9", "x", "", "-1"][pick])
	d.registerStream("f", f, LoomData.DataType.Float)
	d.registerStream("i32", i32, LoomData.DataType.Int)
	d.registerStream("i64", i64, LoomData.DataType.Int64)
	d.registerStream("dbl", dbl, LoomData.DataType.Double)
	d.registerStream("v3", v3, LoomData.DataType.Vector)
	d.registerStream("txt", txt, LoomData.DataType.String)
	d.registerStream("mixed", mixed, LoomData.DataType.String)
	d.registerStream("bcast", PackedFloat32Array([0.5]), LoomData.DataType.Float)
	return d

# The ordering rule, applied the slow way.
func _reference_sort(m: LoomDataTableModel, rows: Array[int], col: int, asc: bool) -> Array[int]:
	var keys := {}
	for r in rows:
		keys[r] = m.sort_value(col, r)
	var out : Array[int] = rows.duplicate()
	out.sort_custom(func(a, b): return LoomDataTableModel.sort_less(keys[a], keys[b], asc, a, b))
	return out

func _reference_filter(m: LoomDataTableModel, text: String) -> Array[int]:
	var out : Array[int] = []
	for r in m.row_count:
		if m.row_matches(r, text.to_lower()):
			out.append(r)
	return out

func test_sort_matches_the_reference_order_on_every_column() -> void:
	var m := LoomDataTableModel.new(_data(200))
	var rows : Array[int] = []
	rows.assign(range(m.row_count))
	rows.shuffle()
	for col in m.column_count():
		for asc in [true, false]:
			assert_array(m.sorted_rows(rows, col, asc)).override_failure_message("column %s asc %s" % [m.columns[col].title, asc]).is_equal(_reference_sort(m, rows, col, asc))

func test_filter_matches_the_reference_rows() -> void:
	var m := LoomDataTableModel.new(_data(200))
	for text in ["", "ALPHA", "0", "-", ".", "0.5", "20000001", "1099511627777", "0.100000", "inf", "x", "9", "nothing"]:
		assert_array(m.filtered_rows(text)).override_failure_message("filter '%s'" % text).is_equal(_reference_filter(m, text))

func test_stepped_and_threaded_queries_give_the_same_rows() -> void:
	var m := LoomDataTableModel.new(_data(3000))
	for col in [0, m.titles().find("txt"), m.titles().find("mixed"), m.titles().find("i64")]:
		var expected : Array[int] = _reference_sort(m, _reference_filter(m, "1"), col, false)
		var q := LoomTableQuery.new(m, "1", col, false)
		var steps := 0
		while not q.step(100, true):
			steps += 1
			OS.delay_usec(50)
		assert_int(steps).is_greater(0)
		assert_array(q.rows).is_equal(expected)

func test_row_number_sort() -> void:
	var m := LoomDataTableModel.new(_data(50))
	var down := LoomTableQuery.new(m, "", LoomTableQuery.SORT_BY_ROW, false).run()
	assert_int(down[0]).is_equal(49)
	assert_int(down[49]).is_equal(0)


# --- Inspector over many frames -----------------------------------------------------

func _widget(data: LoomData.Data) -> LoomNodeWidget:
	var element : LoomNodeBase = load(LoomNodeRegistry.get_node_script_path("copy")).new()
	element.node_template = "copy"
	element.settings = element.getMeta().settings.new()
	var widget : LoomNodeWidget = auto_free(LoomNodeWidget.new())
	widget.name = "inspected"
	widget.element = element
	element.generated_bulks = [[data]]
	add_child(widget)
	return widget

func test_large_table_sorts_and_filters_over_frames() -> void:
	var d := _data(12000)
	var inspector = auto_free(load(INSPECTOR_SCENE).instantiate())
	add_child(inspector)
	var widget := _widget(d)
	inspector.setNode(widget)
	inspector.refresh()
	assert_int(inspector.visible_rows.size()).is_equal(12000)
	var col : int = inspector.col_titles.find("txt") + 1
	inspector.onTitleClicked(col)
	assert_bool(inspector.is_busy()).is_true()
	while inspector.is_busy():
		await get_tree().process_frame
	var m := LoomDataTableModel.new(d)
	var all : Array[int] = []
	all.assign(range(12000))
	assert_array(inspector.visible_rows).is_equal(_reference_sort(m, all, col - 1, true))
	# Select a row; the highlight follows that data row through the next sort.
	inspector.onCellClicked(5, 0)
	var data_row : int = inspector.visible_rows[5]
	inspector.get_node("%FilterEdit").text = "alpha"
	inspector._on_filter_edit_text_changed("alpha")
	while inspector.is_busy():
		await get_tree().process_frame
	assert_array(inspector.visible_rows).is_equal(_reference_sort(m, _reference_filter(m, "alpha"), col - 1, true))
	var grid = inspector.tv.get_node("ScrollContainer")
	assert_int(grid.selected_row).is_equal(inspector.visible_rows.find(data_row))
	# A refresh while a sort runs drops it without errors.
	inspector.onTitleClicked(col)
	inspector.refresh()
	while inspector.is_busy():
		await get_tree().process_frame
	assert_int(inspector.visible_rows.size()).is_equal(_reference_filter(m, "alpha").size())


# --- Table view -----------------------------------------------------------------------

func test_columns_are_kept_across_identical_rebuilds() -> void:
	var tv : LoomTableView = auto_free(load(TABLE_SCENE).instantiate())
	add_child(tv)
	for i in 3:
		tv.clearColumns()
		tv.addColumn("#", 20)
		tv.addColumn("a", 60)
		tv.commitColumns()
		tv.commitColumns()
	# Two columns plus the filler, whatever the number of commits.
	assert_int(tv.columns.size()).is_equal(3)
	var first : Label = tv.columns[1]
	# A width the user dragged survives a rebuild with other titles in between.
	var handle : LoomColumnSplitter = tv.get_node("%ColumnTitles").get_child(first.get_index() + 1)
	first.custom_minimum_size.x = 140
	handle.dragged.emit(80)
	tv.clearColumns()
	tv.addColumn("b", 60)
	tv.commitColumns()
	tv.clearColumns()
	tv.addColumn("#", 20)
	tv.addColumn("a", 60)
	tv.commitColumns()
	assert_float(tv.columns[1].custom_minimum_size.x).is_equal(140.0)
	await get_tree().process_frame
	# Geometry follows the laid out titles.
	assert_int(tv.col_starts.size()).is_equal(3)
	assert_float(tv.col_starts[1]).is_equal(tv.columns[1].position.x - LoomTableView.CELL_LEAD)
	assert_int(tv.findColAtX(tv.col_starts[1] + 1.0)).is_equal(1)
	assert_int(tv.findColAtX(99999.0)).is_equal(1)

func test_index_column_is_wide_enough_for_the_row_numbers() -> void:
	var inspector = auto_free(load(INSPECTOR_SCENE).instantiate())
	add_child(inspector)
	inspector.setNode(_widget(_data(1500)))
	inspector.refresh()
	var index_title : Label = inspector.tv.columns[0]
	var digits : float = inspector.get_theme_default_font().get_string_size("1499", HORIZONTAL_ALIGNMENT_LEFT, -1, inspector.get_theme_default_font_size()).x
	assert_float(index_title.custom_minimum_size.x).is_greater(digits)
