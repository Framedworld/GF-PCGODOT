# table_view_scroll_test.gd
# LoomTableView keeps the column titles and the cells together: scrolling the
# cells sideways scrolls the titles (and back), the cell geometry stays in
# content coordinates, and a resized title moves every later column.
class_name TableViewScrollTest extends GdUnitTestSuite

const TABLE_SCENE := "res://addons/pcgodot/visualization/table_view.tscn"

func _table() -> LoomTableView:
	var holder := Control.new()
	holder.size = Vector2(300, 200)
	add_child(holder)
	auto_free(holder)
	var tv : LoomTableView = load(TABLE_SCENE).instantiate()
	holder.add_child(tv)
	tv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tv.clearColumns()
	for i in 8:
		tv.addColumn("column %d" % i, 120)
	tv.commitColumns()
	tv.num_rows = 50
	return tv

func test_titles_follow_the_cells_horizontally() -> void:
	var tv := _table()
	await get_tree().process_frame
	await get_tree().process_frame
	var grid : ScrollContainer = tv.get_node("ScrollContainer")
	var titles : ScrollContainer = tv.get_node("TitlesContainer")
	var starts_before := tv.col_starts.duplicate()
	assert_float(tv.get_node("ScrollContainer/Contents").custom_minimum_size.x).is_greater(600.0)
	grid.get_h_scroll_bar().value = 150
	assert_int(titles.scroll_horizontal).is_equal(150)
	titles.get_h_scroll_bar().value = 40
	assert_int(grid.scroll_horizontal).is_equal(40)
	await get_tree().process_frame
	# Scrolling does not move the columns in content coordinates.
	assert_array(tv.col_starts).is_equal(starts_before)

func test_resizing_a_title_moves_the_later_columns() -> void:
	var tv := _table()
	await get_tree().process_frame
	var third_before : float = tv.col_starts[3]
	var handle : LoomColumnSplitter = tv.get_node("%ColumnTitles").get_child(tv.columns[1].get_index() + 1)
	tv.columns[1].custom_minimum_size.x = 200
	handle.dragged.emit(80)
	await get_tree().process_frame
	assert_float(tv.col_starts[3]).is_equal_approx(third_before + 80.0, 1.0)
	assert_float(tv.col_widths[1]).is_equal_approx(200.0 + LoomTableView.CELL_TAIL, 1.0)
