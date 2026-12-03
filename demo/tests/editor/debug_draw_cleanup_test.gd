# debug_draw_cleanup_test.gd
# LoomNodeDebugDraw empties its layers when the node has nothing (left) to draw,
# instead of leaving the previous evaluation's cubes and lines in the viewport,
# and frees its rendering resources when it leaves the tree.
class_name DebugDrawCleanupTest extends GdUnitTestSuite

func _points(n: int) -> LoomData.Data:
	var d := LoomData.Data.new()
	d.addCommonStreams(n)
	var ext := PackedVector3Array()
	ext.resize(n)
	ext.fill(Vector3.ONE)
	d.setSymmetricBounds(ext)
	return d

func _widget(data: LoomData.Data) -> LoomNodeWidget:
	var element : LoomNodeBase = load(LoomNodeRegistry.get_node_script_path("copy")).new()
	element.node_template = "copy"
	element.settings = element.getMeta().settings.new()
	var widget : LoomNodeWidget = auto_free(LoomNodeWidget.new())
	widget.name = "dbg"
	widget.element = element
	element.generated_bulks = [[data]]
	widget.settings.debug_enabled = true
	add_child(widget)
	return widget

func test_a_node_without_output_clears_its_debug_draw() -> void:
	var widget := _widget(_points(4))
	widget.setupDrawDebug()
	var draw := widget.draw_debug
	assert_bool(draw.multimesh_rid.is_valid()).is_true()
	assert_bool(draw.lines_mesh_rid.is_valid()).is_true()
	widget.element.generated_bulks = []
	widget.setupDrawDebug()
	assert_bool(draw.multimesh_rid.is_valid()).is_false()
	assert_bool(draw.lines_mesh_rid.is_valid()).is_false()
	# An empty bulk (no output port) is not an error either.
	widget.element.generated_bulks = [[]]
	widget.setupDrawDebug()
	assert_bool(draw.multimesh_rid.is_valid()).is_false()

func test_leaving_the_tree_frees_the_render_resources() -> void:
	var widget := _widget(_points(3))
	widget.setupDrawDebug()
	var draw := widget.draw_debug
	assert_bool(draw.instance_rid.is_valid()).is_true()
	remove_child(widget)
	assert_bool(draw.instance_rid.is_valid()).is_false()
	assert_bool(draw.multimesh_rid.is_valid()).is_false()
	assert_bool(draw.lines_instance_rid.is_valid()).is_false()

func test_a_selected_row_out_of_range_is_ignored() -> void:
	var widget := _widget(_points(3))
	widget.debug_row = -5
	widget.setupDrawDebug()
	widget.debug_row = 3
	widget.setupDrawDebug()
	assert_bool(widget.draw_debug.multimesh_rid.is_valid()).is_true()
