# graph_io_tolerance_test.gd
# LoomNodeIO loading and saving at the edges: entries that cannot be restored
# are skipped while the rest of the graph loads, missing keys fall back to
# defaults, frames can be saved without nodes, and clipboard JSON restores
# typed vector/colour arrays.
class_name GraphIoToleranceTest extends GdUnitTestSuite

const EDITOR_SCENE := preload("res://addons/pcgodot/flow_editor.tscn")
const POINT_OFFSETS_SETTINGS := "res://addons/pcgodot/nodes/point_offsets_settings.gd"
const PLUGIN_PATH := "res://addons/pcgodot/plugin.gd"

var _editor : Control = null

func before_test() -> void:
	_editor = EDITOR_SCENE.instantiate()
	add_child(_editor)
	_editor.set_process(false)
	_editor.current_resource = LoomGraphResource.new()
	_editor.scanAvailableNodesIfNeeded()
	await get_tree().process_frame

func after_test() -> void:
	if is_instance_valid(_editor):
		_editor.clear_graph()
		remove_child(_editor)
		_editor.free()
	_editor = null
	await get_tree().process_frame

func _graph(nodes: Array, links: Array = [], frames: Array = []) -> Dictionary:
	return {
		"type": "flow_graph_nodes",
		"version": LoomGraphMigrations.CURRENT_VERSION,
		"min_pos": Vector2.ZERO,
		"nodes": nodes,
		"links": links,
		"frames": frames,
	}

func _link(from_node: String, to_node: String) -> Dictionary:
	return { "from_node": from_node, "from_port": 0, "to_node": to_node, "to_port": 0 }

func _names(nodes: Array) -> Array:
	return nodes.map(func(node): return String(node.name))

# --- loading ---------------------------------------------------------------------

func test_unknown_node_type_becomes_a_placeholder_and_the_rest_loads() -> void:
	var data := _graph([
		{ "name": "pts", "template": "grid", "position": Vector2.ZERO, "settings": {} },
		{ "name": "ghost", "template": "no_such_node_type", "position": Vector2(100, 0), "settings": {} },
		{ "name": "moved", "template": "transform_points", "position": Vector2(200, 0), "settings": {} },
	], [_link("pts", "ghost"), _link("pts", "moved")])
	var created = LoomNodeIO.create_nodes_from_dict(data, _editor, Vector2.ZERO)
	# The unknown node is kept as a "Missing:" placeholder (it used to be
	# dropped, and the next save deleted it), wired as saved.
	assert_array(_names(created)).is_equal(["pts", "ghost", "moved"])
	assert_str(_editor.gedit_nodes_by_name["ghost"].title).is_equal("Missing: no_such_node_type")
	var targets := []
	for wire in _editor.gedit.connections:
		targets.append(String(wire.to_node))
	targets.sort()
	assert_array(targets).is_equal(["ghost", "moved"])

func test_entries_with_missing_keys_use_defaults() -> void:
	var data := _graph([
		{ "name": "bare", "template": "grid" },
		{ "template": "grid", "position": Vector2.ZERO, "settings": {} },
		"not a node",
	], [{ "from_node": "bare" }], [{ "name": "note" }])
	data.erase("min_pos")
	var created = LoomNodeIO.create_nodes_from_dict(data, _editor)
	assert_array(_names(created)).is_equal(["bare"])
	assert_vector(created[0].position_offset).is_equal(Vector2.ZERO)
	assert_bool(_editor.gedit.connections.is_empty()).is_true()
	assert_int(_frames().size()).is_equal(1)

func test_data_without_node_or_link_lists_loads_as_empty() -> void:
	var created = LoomNodeIO.create_nodes_from_dict({ "type": "flow_graph_nodes", "version": LoomGraphMigrations.CURRENT_VERSION }, _editor, Vector2.ZERO)
	assert_array(created).is_empty()

func test_something_that_is_not_a_graph_creates_nothing() -> void:
	assert_array(LoomNodeIO.create_nodes_from_dict({ "type": "other" }, _editor, Vector2.ZERO)).is_empty()
	assert_array(LoomNodeIO.create_nodes_from_dict("text", _editor, Vector2.ZERO)).is_empty()
	assert_array(LoomNodeIO._paste_nodes_from_dict(null, _editor)).is_empty()

func test_loaded_port_table_is_not_shared_with_the_saved_data() -> void:
	var ports := { "x": { "port": 1, "connected": false } }
	var data := _graph([{ "name": "pts", "template": "grid", "position": Vector2.ZERO, "args_port": ports, "settings": {} }])
	var created = LoomNodeIO.create_nodes_from_dict(data, _editor, Vector2.ZERO)
	assert_bool(is_same(created[0].args_ports_by_name, ports)).is_false()
	assert_dict(ports).is_equal({ "x": { "port": 1, "connected": false } })

func test_paste_at_the_graph_origin_lands_on_the_origin() -> void:
	var data := _graph([{ "name": "pts", "template": "grid", "position": Vector2.ZERO, "settings": {} }])
	_editor.gedit.scroll_offset = Vector2(400, 300)
	var pasted = LoomNodeIO._paste_nodes_from_dict(data, _editor, Vector2.ZERO)
	assert_vector(pasted[0].position_offset).is_equal(Vector2.ZERO)
	assert_bool(pasted[0].selected).is_true()

# --- saving ----------------------------------------------------------------------

func _frames() -> Array:
	var frames := []
	for child in _editor.gedit.get_children():
		if child is GraphFrame and not child.has_meta("flow_retired"):
			frames.append(child)
	return frames

func test_frames_without_nodes_save_and_reload() -> void:
	var frame := GraphFrame.new()
	frame.name = "note"
	frame.title = "Only a note"
	_editor.gedit.add_child(frame)
	frame.position_offset = Vector2(120, 80) * _editor.ui_scale
	frame.size = Vector2(300, 150)

	LoomNodeIO.saveToResource(_editor)
	var data : Dictionary = _editor.current_resource.data
	assert_array(data.nodes).is_empty()
	assert_vector(data.min_pos).is_equal(Vector2(120, 80))
	assert_vector(data.frames[0].position).is_equal(Vector2.ZERO)

	_editor.clear_graph()
	await get_tree().process_frame
	LoomNodeIO.loadFromResource(_editor)
	var restored := _frames()
	assert_int(restored.size()).is_equal(1)
	assert_str(restored[0].title).is_equal("Only a note")
	assert_vector(restored[0].position_offset).is_equal(Vector2(120, 80) * _editor.ui_scale)

func test_empty_graph_saves_a_null_origin() -> void:
	LoomNodeIO.saveToResource(_editor)
	var data : Dictionary = _editor.current_resource.data
	assert_bool(data.has("min_pos")).is_true()
	assert_that(data.min_pos).is_null()
	assert_array(data.nodes).is_empty()
	assert_array(data.links).is_empty()
	assert_array(data.frames).is_empty()

# --- settings <-> dictionary -----------------------------------------------------

func test_clipboard_json_restores_typed_vector_and_colour_arrays() -> void:
	var offsets : Resource = load(POINT_OFFSETS_SETTINGS).new()
	offsets.offsets.assign([Vector3(1, 2, 3), Vector3(-0.5, 0, 4)])
	var colors := LoomRandomColorNodeSettings.new()
	colors.palette.assign([Color(1, 0, 0, 1), Color(0.25, 0.5, 0.75, 0.5)])

	var offsets_json = JSON.parse_string(JSON.stringify(LoomNodeIO.resource_to_dict(offsets)))
	var colors_json = JSON.parse_string(JSON.stringify(LoomNodeIO.resource_to_dict(colors)))
	var offsets_back : Resource = load(POINT_OFFSETS_SETTINGS).new()
	var colors_back := LoomRandomColorNodeSettings.new()
	LoomNodeIO.dict_to_resource(offsets_json, offsets_back)
	LoomNodeIO.dict_to_resource(colors_json, colors_back)

	assert_bool(offsets_back.offsets.is_typed()).is_true()
	assert_array(offsets_back.offsets).is_equal([Vector3(1, 2, 3), Vector3(-0.5, 0, 4)])
	assert_array(colors_back.palette).is_equal([Color(1, 0, 0, 1), Color(0.25, 0.5, 0.75, 0.5)])
	# The replay list used by the runtime carries the decoded items too.
	for step in LoomNodeIO.settings_assignments(offsets_json, load(POINT_OFFSETS_SETTINGS).new()):
		if step[0] == "offsets":
			assert_bool(step[2]).is_true()
			assert_array(step[1]).is_equal([Vector3(1, 2, 3), Vector3(-0.5, 0, 4)])

func test_unreadable_vector_or_colour_keeps_the_current_value() -> void:
	var colors := LoomRandomColorNodeSettings.new()
	var frame_like := { "position": "garbage", "tint": "(1, 2)" }
	assert_vector(LoomNodeIO._parse_vector2(frame_like.position)).is_equal(Vector2.ZERO)
	assert_that(LoomNodeIO._parse_color(frame_like.tint)).is_equal(Color.WHITE)
	assert_that(LoomNodeIO._parse_color("(0.1, 0.2, 0.3)")).is_equal(Color(0.1, 0.2, 0.3, 1.0))
	assert_vector(LoomNodeIO._parse_vector2(null)).is_equal(Vector2.ZERO)
	assert_vector(LoomNodeIO._parse_vector2("(3.5, -2)")).is_equal(Vector2(3.5, -2))
	# Nothing to write, nothing to break.
	LoomNodeIO.dict_to_resource({}, colors)
	LoomNodeIO.dict_to_resource({ "palette": [] }, null)
	assert_dict(LoomNodeIO.resource_to_dict(null)).is_empty()

# --- plugin helpers --------------------------------------------------------------

func test_plugin_scene_membership_and_first_graph_node() -> void:
	var plugin : Script = load(PLUGIN_PATH)
	var root := LoomGraphNode3D.new()
	var child := Node3D.new()
	var nested := LoomGraphNode3D.new()
	root.add_child(child)
	child.add_child(nested)
	var other_root := Node3D.new()
	var first := LoomGraphNode3D.new()
	var second := LoomGraphNode3D.new()
	other_root.add_child(Node3D.new())
	other_root.add_child(first)
	other_root.add_child(second)

	assert_bool(plugin.node_is_in_scene(root, root)).is_true()
	assert_bool(plugin.node_is_in_scene(nested, root)).is_true()
	assert_bool(plugin.node_is_in_scene(first, root)).is_false()
	assert_bool(plugin.node_is_in_scene(null, root)).is_false()
	assert_object(plugin.first_graph_node_of_scene(root)).is_same(root)
	assert_object(plugin.first_graph_node_of_scene(other_root)).is_same(first)
	assert_object(plugin.first_graph_node_of_scene(child)).is_same(nested)
	assert_object(plugin.first_graph_node_of_scene(nested)).is_same(nested)
	assert_object(plugin.first_graph_node_of_scene(other_root.get_child(0))).is_null()
	assert_object(plugin.first_graph_node_of_scene(null)).is_null()

	root.free()
	other_root.free()
