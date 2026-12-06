# LoomNodeExtensionTest.gd
# Project node directories (pcgodot/node_directories), template aliases and
# metadata-driven node categories.
class_name LoomNodeExtensionTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")
const LoomNodeBaseScript = preload("res://addons/pcgodot/node.gd")

const EXT_DIR := "res://tests/fixtures/ext_nodes"
const EXT_TEMPLATE := "ext_fixture_value"
const SETTING := LoomNodeRegistry.SETTING_NODE_DIRECTORIES

var _had_setting := false
var _saved_setting = null
var _saved_aliases : Dictionary = {}

func before_test() -> void:
	_had_setting = ProjectSettings.has_setting(SETTING)
	_saved_setting = ProjectSettings.get_setting(SETTING) if _had_setting else null
	_saved_aliases = LoomNodeRegistry.template_aliases.duplicate()

func after_test() -> void:
	if _had_setting:
		ProjectSettings.set_setting(SETTING, _saved_setting)
	else:
		ProjectSettings.set_setting(SETTING, null)
	LoomNodeRegistry.unregister_node_directory(EXT_DIR)
	LoomNodeRegistry.template_aliases = _saved_aliases
	LoomNodeRegistry.reset_alias_warnings()

# ---------------------------------------------------------------------------
# Helpers

func _node_entry(node_name: String, template: String, settings: Dictionary = {}) -> Dictionary:
	return { "name": node_name, "template": template, "position": Vector2.ZERO, "settings": settings }

func _link(from_node: String, to_node: String) -> Dictionary:
	return { "from_node": from_node, "from_port": 0, "to_node": to_node, "to_port": 0 }

func _graph(nodes: Array, links: Array, version: int = LoomGraphMigrations.CURRENT_VERSION) -> LoomGraphResource:
	var graph := LoomGraphResource.new()
	graph.data = {
		"type": "flow_graph_nodes",
		"version": version,
		"min_pos": Vector2.ZERO,
		"nodes": nodes,
		"links": links,
		"frames": [],
	}
	return graph

func _evaluate(graph: LoomGraphResource) -> Dictionary:
	var ctx := LoomDataScript.EvaluationContext.new()
	var owner := LoomGraphNode3D.new()
	ctx.owner = owner
	var outputs := LoomNodeIO.evaluate_graph(graph, {}, ctx)
	owner.free()
	return outputs

func _ext_graph() -> LoomGraphResource:
	return _graph(
		[_node_entry("ext", EXT_TEMPLATE), _node_entry("out", "output", { "name": "result" })],
		[_link("ext", "out")])

# ---------------------------------------------------------------------------
# Node directories from project settings

func test_project_setting_directory_resolves_and_evaluates() -> void:
	assert_str(LoomNodeRegistry.get_node_script_path(EXT_TEMPLATE)).is_empty()
	var version_before := LoomNodeRegistry.get_version()

	ProjectSettings.set_setting(SETTING, PackedStringArray([EXT_DIR + "/"]))

	assert_int(LoomNodeRegistry.get_version()).is_greater(version_before)
	assert_bool(EXT_DIR in LoomNodeRegistry.get_node_directories()).is_true()
	assert_str(LoomNodeRegistry.get_node_script_path(EXT_TEMPLATE)).is_equal(EXT_DIR + "/" + EXT_TEMPLATE + ".gd")

	var outputs := _evaluate(_ext_graph())
	assert_bool(outputs.has("result")).is_true()
	var stream = outputs["result"].findStream("ext_value")
	assert_object(stream).is_not_null()
	assert_float(stream.container[0]).is_equal(42.0)

func test_removing_project_setting_directory_unregisters_it() -> void:
	ProjectSettings.set_setting(SETTING, PackedStringArray([EXT_DIR]))
	assert_str(LoomNodeRegistry.get_node_script_path(EXT_TEMPLATE)).is_not_empty()
	ProjectSettings.set_setting(SETTING, PackedStringArray())
	assert_str(LoomNodeRegistry.get_node_script_path(EXT_TEMPLATE)).is_empty()
	assert_bool(EXT_DIR in LoomNodeRegistry.get_node_directories()).is_false()

func test_project_setting_merges_with_registered_directories() -> void:
	LoomNodeRegistry.register_node_directory(EXT_DIR)
	ProjectSettings.set_setting(SETTING, PackedStringArray([EXT_DIR, LoomNodeRegistry.DEFAULT_NODE_DIRECTORY]))
	var directories := LoomNodeRegistry.get_node_directories()
	assert_str(directories[0]).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY)
	assert_int(directories.count(EXT_DIR)).is_equal(1)
	assert_int(directories.count(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY)).is_equal(1)

func test_register_node_directory_still_works_without_setting() -> void:
	LoomNodeRegistry.register_node_directory(EXT_DIR)
	assert_str(LoomNodeRegistry.get_node_script_path(EXT_TEMPLATE)).is_equal(EXT_DIR + "/" + EXT_TEMPLATE + ".gd")
	var outputs := _evaluate(_ext_graph())
	assert_bool(outputs.has("result")).is_true()

func test_stock_template_cannot_be_shadowed_by_project_directory() -> void:
	ProjectSettings.set_setting(SETTING, PackedStringArray([EXT_DIR]))
	assert_str(LoomNodeRegistry.get_node_script_path("grid")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/grid.gd")

func test_ensure_project_setting_registers_default() -> void:
	ProjectSettings.set_setting(SETTING, null)
	LoomNodeRegistry.ensure_project_setting()
	assert_bool(ProjectSettings.has_setting(SETTING)).is_true()
	var value = ProjectSettings.get_setting(SETTING)
	assert_bool(value is PackedStringArray).is_true()
	assert_int(value.size()).is_equal(0)
	# The default is registered as the initial value, so project.godot only stores
	# the setting once a project changes it.
	assert_that(ProjectSettings.property_get_revert(SETTING)).is_equal(PackedStringArray())

# ---------------------------------------------------------------------------
# Template aliases

func test_template_alias_resolves_to_new_template() -> void:
	LoomNodeRegistry.template_aliases["legacy_grid_points"] = "grid"
	assert_str(LoomNodeRegistry.get_node_script_path("legacy_grid_points")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/grid.gd")
	assert_str(LoomNodeRegistry.resolve_template_alias("legacy_grid_points")).is_equal("grid")
	assert_str(LoomNodeRegistry.resolve_template_alias("grid")).is_equal("grid")

func test_template_alias_chain_and_cycle() -> void:
	LoomNodeRegistry.template_aliases["legacy_a"] = "legacy_b"
	LoomNodeRegistry.template_aliases["legacy_b"] = "grid"
	assert_str(LoomNodeRegistry.get_node_script_path("legacy_a")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/grid.gd")
	LoomNodeRegistry.template_aliases["loop_x"] = "loop_y"
	LoomNodeRegistry.template_aliases["loop_y"] = "loop_x"
	assert_str(LoomNodeRegistry.get_node_script_path("loop_x")).is_empty()

func test_alias_does_not_replace_existing_template() -> void:
	LoomNodeRegistry.template_aliases["merge"] = "grid"
	assert_str(LoomNodeRegistry.get_node_script_path("merge")).is_equal(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/merge.gd")
	assert_str(LoomNodeRegistry.alias_for_missing_template("merge")).is_empty()

func test_aliased_graph_evaluates_and_migrates_template_name() -> void:
	LoomNodeRegistry.template_aliases["legacy_grid_points"] = "grid"
	var graph := _graph(
		[_node_entry("pts", "legacy_grid_points", { "x": 2, "y": 1, "z": 2, "random_seed": 7 }),
		 _node_entry("out", "output", { "name": "result" })],
		[_link("pts", "out")])
	var outputs := _evaluate(graph)
	assert_bool(outputs.has("result")).is_true()
	assert_int(outputs["result"].size()).is_equal(4)
	# Runtime never writes back to the resource.
	assert_str(graph.data.nodes[0].template).is_equal("legacy_grid_points")
	var migrated := LoomGraphMigrations.migrate(graph.data)
	assert_str(migrated.nodes[0].template).is_equal("grid")

# ---------------------------------------------------------------------------
# Categories come from node metadata

func test_every_stock_node_declares_a_known_category() -> void:
	var missing : Array[String] = []
	var dir := DirAccess.open(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY)
	assert_object(dir).is_not_null()
	for file_name in dir.get_files():
		if not file_name.ends_with(".gd") or file_name.ends_with("_settings.gd"):
			continue
		var script : Script = load(LoomNodeRegistry.DEFAULT_NODE_DIRECTORY + "/" + file_name)
		if script == null or not script.can_instantiate():
			continue
		var instance = script.new()
		if not (instance is LoomNodeBase):
			if instance is Node:
				instance.free()
			continue
		var category := String(instance.getMeta().get("category", ""))
		var key := LoomNodeBaseScript.normalize_category(category)
		if not LoomNodeBaseScript.CATEGORY_HUES.has(key):
			missing.append("%s (%s)" % [file_name, category])
	assert_array(missing).is_empty()

func test_category_hue_comes_from_metadata() -> void:
	var node = LoomNodeBaseScript.new()
	node.node_template = "bl_something"
	node.meta_node = { "category": "Filter" }
	assert_float(node._get_category_hue()).is_equal(LoomNodeBaseScript.CATEGORY_HUES["filter"])
	node.meta_node = { "category": "Control Flow" }
	assert_float(node._get_category_hue()).is_equal(LoomNodeBaseScript.CATEGORY_HUES["controlflow"])
	node.meta_node = { "category": "Generators" }
	assert_float(node._get_category_hue()).is_equal(LoomNodeBaseScript.CATEGORY_HUES["generator"])
	# Unknown or missing category -> stable hash of the template name.
	node.meta_node = {}
	var expected := float(node.node_template.hash() % 360) / 360.0
	assert_float(node._get_category_hue()).is_equal(expected)

func test_search_popup_prefers_meta_category() -> void:
	var popup := LoomAddNodePopup.new()
	assert_str(popup._get_category_for_template("grid", { "category": "Sampler" })).is_equal("Sampler")
	assert_str(popup._get_category_for_template("my_project_node", { "category": "My Game" })).is_equal("My Game")
	assert_str(popup._get_category_for_template("my_project_node", {})).is_equal("Utility")
	popup.free()

# ---------------------------------------------------------------------------
# Project category colour: meta_node.hue / meta_node.color

func _ext_instance(template: String) -> LoomNodeBase:
	LoomNodeRegistry.register_node_directory(EXT_DIR)
	var path := LoomNodeRegistry.get_node_script_path(template)
	assert_str(path).is_equal(EXT_DIR + "/" + template + ".gd")
	var node: LoomNodeBase = load(path).new()
	node.node_template = template
	return node

func test_fixture_node_with_meta_hue_gets_that_hue() -> void:
	var node := _ext_instance("ext_fixture_hued")
	assert_float(node._get_category_hue()).is_equal_approx(0.62, 0.00001)
	assert_object(node._get_meta_node_color()).is_null()

func test_meta_hue_is_shared_across_project_category_and_clamped() -> void:
	var a = LoomNodeBaseScript.new()
	a.node_template = "mygame_a"
	a.meta_node = { "category": "My Game", "hue": 0.4 }
	var b = LoomNodeBaseScript.new()
	b.node_template = "mygame_b"
	b.meta_node = { "category": "My Game", "hue": 0.4 }
	# Without the hue the two templates hash to different colours.
	assert_float(a._get_category_hue()).is_equal(b._get_category_hue())
	a.meta_node = { "category": "Filter", "hue": 1.7 }
	assert_float(a._get_category_hue()).is_equal(1.0)
	a.meta_node = { "category": "Filter", "hue": 1 }
	assert_float(a._get_category_hue()).is_equal(1.0)
	# A non-numeric hue is ignored: the category table applies.
	a.meta_node = { "category": "Filter", "hue": "red" }
	assert_float(a._get_category_hue()).is_equal(LoomNodeBaseScript.CATEGORY_HUES["filter"])

func test_fixture_node_with_meta_color_uses_its_hue_and_colour() -> void:
	var node := _ext_instance("ext_fixture_colored")
	var expected := Color(0.9, 0.3, 0.1)
	assert_object(node._get_meta_node_color()).is_equal(expected)
	assert_float(node._get_category_hue()).is_equal_approx(expected.h, 0.00001)

func _color_nodes_editor() -> Control:
	var script := GDScript.new()
	script.source_code = "extends Control\nvar color_nodes := true\nvar resource_owner = null\n"
	script.reload()
	var editor: Control = script.new()
	return editor

# LoomNodeWidget.update_node_style tints the title bar from meta_node.color (or the
# hue) when the editor colours nodes. getEditor() is the first ancestor of the
# GraphEdit that has the editor's color_nodes switch.
func _styled_titlebar(node: LoomNodeBase) -> StyleBox:
	var editor := _color_nodes_editor()
	var c1 := Control.new()
	var c2 := Control.new()
	var gedit := GraphEdit.new()
	editor.add_child(c1)
	c1.add_child(c2)
	c2.add_child(gedit)
	# Node scripts are runtime elements; the editor shows them through a widget.
	var widget := LoomNodeWidget.new()
	widget.element = node
	gedit.add_child(widget)
	add_child(editor)
	widget.update_node_style()
	var sb := widget.get_theme_stylebox("titlebar")
	editor.queue_free()
	return sb

func test_update_node_style_uses_meta_color() -> void:
	var node := _ext_instance("ext_fixture_colored")
	var sb := _styled_titlebar(node)
	assert_bool(sb is StyleBoxFlat).is_true()
	assert_object((sb as StyleBoxFlat).bg_color).is_equal(LoomStyle.header_color_from(Color(0.9, 0.3, 0.1)))

func test_update_node_style_uses_meta_hue() -> void:
	var node := _ext_instance("ext_fixture_hued")
	var sb := _styled_titlebar(node)
	assert_bool(sb is StyleBoxFlat).is_true()
	assert_bool((sb as StyleBoxFlat).bg_color.is_equal_approx(LoomStyle.header_color_from(Color.from_hsv(0.62, 0.7, 0.5)))).is_true()
