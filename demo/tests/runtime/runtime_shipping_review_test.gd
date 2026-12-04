# runtime_shipping_review_test.gd
#
# Review fixes for shipped games and the runtime component: resources found
# through ResourceLoader (exported .remap files), data-table export hints and
# the export plugin, NoiseTexture2D images at _ready, the refresh_inputs tool
# button not being stored, editor previews kept out of saved scenes, async
# cancellation and re-entrancy, typed last_errors, and small editor helpers.
class_name RuntimeShippingReviewTest extends GdUnitTestSuite

const LoomDataScript = preload("res://addons/pcgodot/flow_data.gd")
const LoadPCGDataAssetNode = preload("res://addons/pcgodot/nodes/load_pcg_data_asset.gd")
const LoadPCGDataAssetSettings = preload("res://addons/pcgodot/nodes/load_pcg_data_asset_settings.gd")
const LoadDataTableNode = preload("res://addons/pcgodot/nodes/load_data_table.gd")
const SampleTerrainLayersNode = preload("res://addons/pcgodot/nodes/sample_terrain_layers.gd")
const SampleTerrainLayersSettings = preload("res://addons/pcgodot/nodes/sample_terrain_layers_settings.gd")
const TextureSamplerNode = preload("res://addons/pcgodot/nodes/texture_sampler.gd")
const TextureSamplerSettings = preload("res://addons/pcgodot/nodes/texture_sampler_settings.gd")
const MergeAttrsNode = preload("res://addons/pcgodot/nodes/merge_attributes.gd")
const MergeAttrsSettings = preload("res://addons/pcgodot/nodes/merge_attributes_settings.gd")
const ExportPluginScript = preload("res://addons/pcgodot/editor/loom_export_plugin.gd")
const TabsScript = preload("res://addons/pcgodot/editor/loom_editor_tabs.gd")
const CollapseScript = preload("res://addons/pcgodot/editor/loom_editor_collapse.gd")
const TMP_DIR := "user://runtime_shipping_review"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(TMP_DIR)


func after_test() -> void:
	var dir := DirAccess.open(TMP_DIR)
	if dir != null:
		for file in dir.get_files():
			dir.remove(file)


# --- helpers -----------------------------------------------------------------

func _node(node_name : String, template : String, node_settings : Dictionary = {}) -> Dictionary:
	return { "name": StringName(node_name), "template": template, "settings": node_settings }


func _link(from_node : String, to_node : String) -> Dictionary:
	return { "from_node": StringName(from_node), "from_port": 0, "to_node": StringName(to_node), "to_port": 0 }


func _graph(nodes : Array, links : Array) -> LoomGraphResource:
	var g := LoomGraphResource.new()
	g.data = { "nodes": nodes, "links": links }
	return g


# grid -> `extra` attribute_random nodes -> spawn_meshes -> `extra` more -> output
func _long_spawn_graph(extra : int) -> LoomGraphResource:
	var nodes : Array = [ _node("grid", "grid", { "x": 2, "y": 1, "z": 2 }) ]
	var links : Array = []
	var previous := "grid"
	for i in extra:
		var n := "pre_%d" % i
		nodes.append(_node(n, "attribute_random", { "attribute_name": "r%d" % i, "random_seed": i }))
		links.append(_link(previous, n))
		previous = n
	nodes.append(_node("spawn", "spawn_meshes", { "use_vertex_colors": false }))
	links.append(_link(previous, "spawn"))
	previous = "spawn"
	for i in extra:
		var n := "post_%d" % i
		nodes.append(_node(n, "attribute_random", { "attribute_name": "q%d" % i, "random_seed": i }))
		links.append(_link(previous, n))
		previous = n
	nodes.append(_node("out", "output", { "name": "out_val" }))
	links.append(_link(previous, "out"))
	return _graph(nodes, links)


func _component(g : LoomGraphResource) -> LoomGraphNode3D:
	var c := LoomGraphNode3D.new()
	c.generate_on_ready = false
	c.graph = g
	add_child(c)
	return c


func _content(c : Node) -> Array:
	return c.get_children().filter(func(child): return child.has_meta("flow_owner") and not child.is_queued_for_deletion())


func _run_node(node, settings, inputs : Array = []):
	node.name = "test_node"
	node.settings = settings
	node.inputs = inputs
	var ctx = LoomDataScript.EvaluationContext.new()
	var dummy := LoomGraphNode3D.new()
	ctx.owner = dummy
	node.preExecute(ctx)
	node.execute(ctx)
	dummy.free()
	return node


func _output(node) -> LoomData.Data:
	if node.generated_bulks.is_empty() or node.generated_bulks[0].is_empty():
		return null
	return node.generated_bulks[0][0]


func _fresh_noise_texture() -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.seed = 11
	t.noise = noise
	t.width = 32
	t.height = 32
	return t


# --- 1. Load PCG Data Asset finds resources through ResourceLoader -------------

func test_load_pcg_data_asset_finds_resource_known_only_to_resource_loader() -> void:
	# An exported .tres lives behind a .remap entry: FileAccess cannot see it
	# under its own path, ResourceLoader can. A resource cached under a path
	# that has no file on disk is the same situation in the editor.
	var script := GDScript.new()
	script.source_code = "extends Resource\nvar rows = [{\"a\": 1.0}, {\"a\": 2.0}]\n"
	assert_int(script.reload()).is_equal(OK)
	var asset := Resource.new()
	asset.set_script(script)
	var path := "res://runtime_shipping_review_virtual_asset.tres"
	asset.take_over_path(path)
	assert_bool(FileAccess.file_exists(path)).is_false()
	assert_bool(ResourceLoader.exists(path)).is_true()
	var s := LoadPCGDataAssetSettings.new()
	s.asset_path = path
	var node = _run_node(LoadPCGDataAssetNode.new(), s)
	assert_str(node.err).is_empty()
	assert_int(_output(node).size()).is_equal(2)


func test_load_pcg_data_asset_missing_json_names_the_export_filter() -> void:
	var s := LoadPCGDataAssetSettings.new()
	s.asset_path = "res://no_such_asset_anywhere.json"
	var node = _run_node(LoadPCGDataAssetNode.new(), s)
	assert_str(node.err).contains("no_such_asset_anywhere.json")
	assert_str(node.err).contains("*.json")


func test_load_pcg_data_asset_missing_resource_is_reported() -> void:
	var s := LoadPCGDataAssetSettings.new()
	s.asset_path = "res://no_such_asset_anywhere.tres"
	var node = _run_node(LoadPCGDataAssetNode.new(), s)
	assert_str(node.err).is_equal("PCG data asset path 'res://no_such_asset_anywhere.tres' was not found")


# --- 2. Data tables in exported games -------------------------------------------

func test_missing_table_message_explains_export_settings() -> void:
	var csv := LoadDataTableNode.missing_table_message("res://data/t.csv", false)
	assert_str(csv).contains("res://data/t.csv")
	assert_str(csv).contains("Keep File (exported as is)")
	var tsv := LoadDataTableNode.missing_table_message("res://data/t.tsv", false)
	assert_str(tsv).contains("*.tsv")
	assert_str(tsv).contains("Filters to export non-resource files")
	assert_str(LoadDataTableNode.missing_table_message("res://data/t.csv", true)).is_equal("Data table path 'res://data/t.csv' was not found")


func test_is_imported_as_translation_reads_the_import_file() -> void:
	var path := TMP_DIR + "/table.csv"
	FileAccess.open(path, FileAccess.WRITE).store_string("a,b\n1,2\n")
	assert_bool(LoadDataTableNode.is_imported_as_translation(path)).is_false()
	var cfg := ConfigFile.new()
	cfg.set_value("remap", "importer", "csv_translation")
	cfg.save(path + ".import")
	assert_bool(LoadDataTableNode.is_imported_as_translation(path)).is_true()
	cfg.set_value("remap", "importer", "keep")
	cfg.save(path + ".import")
	assert_bool(LoadDataTableNode.is_imported_as_translation(path)).is_false()
	assert_bool(LoadDataTableNode.is_imported_as_translation(TMP_DIR + "/table.tsv")).is_false()


func test_export_plugin_lists_files_read_with_file_access() -> void:
	var inner := _graph([ _node("json", "load_pcg_data_asset", { "asset_path": "res://d/inner.json" }) ], [])
	var g := _graph([
		_node("table", "load_data_table", { "table_path": "res://d/table.csv" }),
		_node("tsv", "load_data_table", { "table_path": " res://d/table.tsv " }),
		_node("same", "load_data_table", { "table_path": "res://d/table.csv" }),
		_node("empty", "load_data_table", { "table_path": "" }),
		_node("json", "load_pcg_data_asset", { "asset_path": "res://d/asset.json" }),
		_node("tres", "load_pcg_data_asset", { "asset_path": "res://d/asset.tres" }),
		_node("forced", "load_pcg_data_asset", { "asset_path": "res://d/asset.data", "asset_format": 1 }),
		_node("sub", "subgraph", { "graph": inner }),
	], [])
	assert_array(Array(ExportPluginScript.data_files_of(g))).is_equal([
		"res://d/table.csv", "res://d/table.tsv", "res://d/asset.json", "res://d/asset.data" ])
	# A scene's component graph and the subgraph embedded in it are both found.
	var host := LoomGraphNode3D.new()
	host.graph = g
	var packed := PackedScene.new()
	packed.pack(host)
	host.free()
	var graphs := ExportPluginScript.graphs_in(packed)
	assert_int(graphs.size()).is_equal(2)
	assert_bool(graphs.has(inner)).is_true()
	assert_int(ExportPluginScript.graphs_in(g).size()).is_equal(2)
	assert_bool(ExportPluginScript.needs_export(TMP_DIR + "/x.csv")).is_false()
	assert_bool(ExportPluginScript.needs_export("res://no_such_table.csv")).is_false()


# --- 3. refresh_inputs is an editor-only tool button -----------------------------

func test_refresh_inputs_is_not_stored_in_scenes() -> void:
	var c := LoomGraphNode3D.new()
	var found := false
	for prop in c.get_property_list():
		if prop.name == "refresh_inputs":
			found = true
			assert_int(prop.usage & PROPERTY_USAGE_STORAGE).is_equal(0)
			assert_int(prop.usage & PROPERTY_USAGE_EDITOR).is_not_equal(0)
	assert_bool(found).is_true()
	var packed := PackedScene.new()
	packed.pack(c)
	var state := packed.get_state()
	for j in state.get_node_property_count(0):
		assert_str(String(state.get_node_property_name(0, j))).is_not_equal("refresh_inputs")
	c.free()


# --- 4. Editor previews of generate_on_ready components are not saved ------------

func test_output_is_transient_for_editor_preview_of_generate_on_ready() -> void:
	var c := LoomGraphNode3D.new()
	assert_bool(c.generate_on_ready).is_true()
	assert_bool(c.output_transient_in(true)).is_true()
	assert_bool(c.output_transient_in(false)).is_false()
	# Baking: generate_on_ready off keeps the preview in the saved scene.
	c.generate_on_ready = false
	assert_bool(c.output_transient_in(true)).is_false()
	c.transient_output = true
	assert_bool(c.output_transient_in(true)).is_true()
	assert_bool(c.output_transient_in(false)).is_true()
	# Outside the editor (tests, games) the runtime behaviour is unchanged.
	c.transient_output = false
	c.generate_on_ready = true
	assert_bool(c.is_output_transient()).is_false()
	var ctx := LoomNodeIO.make_context(c)
	assert_bool(LoomNodeBase.is_output_transient(ctx)).is_false()
	c.transient_output = true
	assert_bool(LoomNodeBase.is_output_transient(ctx)).is_true()
	c.free()


func test_transient_preview_bracket_nests() -> void:
	LoomNodeBase.begin_transient_preview()
	LoomNodeBase.begin_transient_preview()
	assert_int(LoomNodeBase._transient_preview_depth).is_equal(2)
	LoomNodeBase.end_transient_preview()
	LoomNodeBase.end_transient_preview()
	LoomNodeBase.end_transient_preview()
	assert_int(LoomNodeBase._transient_preview_depth).is_equal(0)


# --- 5. Async cancel and re-entrancy ----------------------------------------------

func test_generate_cancels_async_run_without_running_its_remaining_nodes() -> void:
	var c := _component(_long_spawn_graph(40))
	c.frame_budget_ms = 0.0
	var generated := []
	var cancelled := []
	c.generated.connect(func(outputs): generated.append(outputs))
	c.generation_cancelled.connect(func(): cancelled.append(true))
	c.generate_async()
	var evaluation = c._async_eval
	c._process(0.0)
	assert_int(evaluation.progress()).is_equal(1)
	var outputs := c.generate()
	# The async run stopped where it was: one node ran, then it was finalized.
	assert_int(evaluation.progress()).is_equal(1)
	assert_bool(evaluation.is_done()).is_true()
	assert_int(cancelled.size()).is_equal(1)
	assert_int(generated.size()).is_equal(1)
	assert_bool(outputs.has("out_val")).is_true()
	assert_bool(c.is_generating()).is_false()
	assert_int(_content(c).size()).is_equal(1)
	c.queue_free()


func test_generate_async_supersedes_running_async_run() -> void:
	var c := _component(_long_spawn_graph(5))
	c.frame_budget_ms = 0.0
	var cancelled := []
	var generated := []
	c.generation_cancelled.connect(func(): cancelled.append(true))
	c.generated.connect(func(outputs): generated.append(outputs))
	c.generate_async()
	var first = c._async_eval
	c._process(0.0)
	c.generate_async()
	assert_bool(first.is_done()).is_true()
	assert_int(first.progress()).is_equal(1)
	assert_int(cancelled.size()).is_equal(1)
	for i in 100:
		if not c.is_generating():
			break
		c._process(0.0)
	assert_int(generated.size()).is_equal(1)
	assert_int(_content(c).size()).is_equal(1)
	c.queue_free()


func test_cleanup_while_generating_frees_partial_content() -> void:
	var c := _component(_long_spawn_graph(5))
	c.frame_budget_ms = 0.0
	var generated := []
	var cancelled := []
	c.generated.connect(func(outputs): generated.append(outputs))
	c.generation_cancelled.connect(func(): cancelled.append(true))
	c.generate_async()
	var evaluation = c._async_eval
	# grid + 5 pre nodes + spawn: the spawner has run, the post nodes have not.
	for i in 7:
		c._process(0.0)
	assert_int(_content(c).size()).is_equal(1)
	c.cleanup()
	assert_int(_content(c).size()).is_equal(0)
	assert_bool(evaluation.is_done()).is_true()
	assert_int(evaluation.progress()).is_equal(7)
	assert_int(cancelled.size()).is_equal(1)
	assert_int(generated.size()).is_equal(0)
	assert_bool(c.is_generating()).is_false()
	assert_bool(c.cancel_generation()).is_false()
	c.queue_free()


func test_freeing_component_while_generating_releases_the_run() -> void:
	var c := _component(_long_spawn_graph(5))
	c.frame_budget_ms = 0.0
	c.generate_async()
	var evaluation = c._async_eval
	c._process(0.0)
	c.free()
	assert_bool(evaluation.is_done()).is_true()
	assert_int(evaluation.progress()).is_equal(1)


func test_cancel_does_not_report_overrides_of_skipped_nodes() -> void:
	var c := _component(_long_spawn_graph(3))
	c.frame_budget_ms = 0.0
	c.overrides = { "post_2/attribute_name": "zz" }
	c.generate_async()
	c._process(0.0)
	var evaluation = c._async_eval
	assert_bool(evaluation.executor.state.get("owns_override_hits", false)).is_true()
	assert_bool(c.cancel_generation()).is_true()
	assert_bool(evaluation.executor.state.get("owns_override_hits", true)).is_false()
	c.queue_free()


func test_generate_and_cleanup_are_refused_inside_own_synchronous_run() -> void:
	var c := _component(_long_spawn_graph(1))
	c.generate()
	assert_int(_content(c).size()).is_equal(1)
	# As if a spawned scene's _ready called back into the component.
	c._generating_sync = true
	assert_dict(c.generate()).is_empty()
	c.cleanup()
	assert_int(_content(c).size()).is_equal(1)
	c._generating_sync = false
	c.cleanup()
	assert_int(_content(c).size()).is_equal(0)
	c.queue_free()


func test_last_errors_is_typed() -> void:
	var c := _component(_graph(
		[ _node("table", "load_data_table", { "table_path": "res://no_such_table_ever.csv" }), _node("out", "output", { "name": "out_val" }) ],
		[ _link("table", "out") ]))
	c.generate()
	assert_int(c.last_errors.size()).is_equal(1)
	assert_int(c.last_errors.get_typed_builtin()).is_equal(TYPE_DICTIONARY)
	assert_str(c.last_errors[0].template).is_equal("load_data_table")
	assert_str(c.last_errors[0].node).is_equal("table")
	assert_str(c.last_errors[0].message).contains("no_such_table_ever.csv")
	c.queue_free()


# --- 6. NoiseTexture2D before its image is generated ------------------------------

func test_noise_texture_image_matches_generated_texture() -> void:
	var t := _fresh_noise_texture()
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.1, 0.2, 0.9))
	ramp.set_color(1, Color(1.0, 0.5, 0.0))
	t.color_ramp = ramp
	t.seamless = true
	# Generated on a worker thread: not readable yet.
	assert_object(t.get_image()).is_null()
	var built := LoomTextureImage.image_of(t)
	assert_object(built).is_not_null()
	for i in 200:
		if t.get_image() != null:
			break
		await get_tree().process_frame
	var real := t.get_image()
	assert_object(real).is_not_null()
	assert_int(built.get_format()).is_equal(real.get_format())
	assert_bool(built.get_data() == real.get_data()).is_true()


func test_sample_terrain_layers_reads_fresh_noise_texture() -> void:
	var entry := LoomTerrainLayerEntry.new()
	entry.layer_name = "grass"
	entry.texture = _fresh_noise_texture()
	var s := SampleTerrainLayersSettings.new()
	s.use_world_xz = true
	s.world_min = Vector2(-10, -10)
	s.world_max = Vector2(10, 10)
	s.layers.clear()
	s.layers.append(entry)
	var d := LoomDataScript.Data.new()
	d.registerStream(LoomData.AttrPosition, PackedVector3Array([Vector3.ZERO, Vector3(5, 0, 5)]), LoomData.DataType.Vector)
	var node = _run_node(SampleTerrainLayersNode.new(), s, [d])
	assert_str(node.err).is_empty()
	assert_object(_output(node)).is_not_null()


func test_texture_sampler_reads_fresh_noise_texture_and_names_bad_textures() -> void:
	var s := TextureSamplerSettings.new()
	s.texture = _fresh_noise_texture()
	var d := LoomDataScript.Data.new()
	d.registerStream(LoomData.AttrPosition, PackedVector3Array([Vector3.ZERO]), LoomData.DataType.Vector)
	var node = _run_node(TextureSamplerNode.new(), s, [d])
	assert_str(node.err).is_empty()
	s.texture = PlaceholderTexture2D.new()
	node = _run_node(TextureSamplerNode.new(), s, [d])
	assert_str(node.err).contains("PlaceholderTexture2D")
	var empty_noise := NoiseTexture2D.new()
	assert_str(LoomTextureImage.missing_reason(empty_noise)).contains("no noise")


func test_splat_layer_reads_fresh_noise_texture() -> void:
	var layer := LoomTerrainSplatLayer.new()
	layer.texture = _fresh_noise_texture()
	var image := layer.get_layer_image()
	assert_object(image).is_not_null()
	assert_int(image.get_width()).is_equal(32)


# --- 8. Small items -----------------------------------------------------------------

func test_spawn_pool_collects_each_child_once_in_order() -> void:
	var c := _component(_long_spawn_graph(0))
	var parent := Node3D.new()
	c.add_child(parent)
	var ctx := LoomNodeIO.make_context(c)
	var element = load("res://addons/pcgodot/nodes/spawn_nodes.gd").new()
	element.name = "spawn"
	var kids : Array[Node] = []
	for i in 6:
		var kid := Node3D.new()
		parent.add_child(kid)
		element.tagFlowContent(kid, ctx)
		LoomSpawnPool.tag(kid, "k%d" % (i % 2))
		kids.append(kid)
	# The same parent listed twice collects every child once.
	var pool := LoomSpawnPool.collect(element, [parent, parent], ctx)
	assert_int(pool.size()).is_equal(6)
	assert_object(pool.take("k0", parent)).is_same(kids[0])
	assert_object(pool.take("k0", parent)).is_same(kids[2])
	assert_object(pool.take("k1", parent)).is_same(kids[1])
	assert_object(pool.take("k0", parent)).is_same(kids[4])
	assert_object(pool.take("k0", parent)).is_null()
	assert_int(pool.release_unused()).is_equal(2)
	c.queue_free()


func test_merge_by_index_reports_overridden_attributes_once() -> void:
	var a := LoomDataScript.Data.new()
	a.registerStream("x", PackedFloat32Array([1, 2]), LoomData.DataType.Float)
	var b := LoomDataScript.Data.new()
	b.registerStream("x", PackedFloat32Array([3, 4]), LoomData.DataType.Float)
	var r : Dictionary = MergeAttrsNode.merge_entries([a, b], MergeAttrsSettings.eMode.ByIndex, true)
	assert_array(Array(r.overridden)).is_equal(["x"])
	var node = MergeAttrsNode.new()
	node.name = "merge_review_once"
	MergeAttrsNode._warned_overrides.clear()
	node._warn_overridden_once(PackedStringArray(["x"]))
	node._warn_overridden_once(PackedStringArray(["x"]))
	assert_int(MergeAttrsNode._warned_overrides.size()).is_equal(1)


func test_dialog_start_dir_falls_back_to_res() -> void:
	var tabs = TabsScript.new(null)
	assert_str(tabs.dialog_start_dir()).is_equal("res://")
	tabs.last_graph_open_dir = "res://no_such_folder_for_graphs"
	assert_str(tabs.dialog_start_dir()).is_equal("res://")
	tabs.last_graph_open_dir = "res://demos"
	assert_str(tabs.dialog_start_dir()).is_equal("res://demos")


func test_collapse_undo_removes_unused_subgraph_file_and_redo_restores_it() -> void:
	var collapse = CollapseScript.new(null)
	var path := TMP_DIR + "/subgraph_collapsed.tres"
	var g := LoomGraphResource.new()
	assert_int(ResourceSaver.save(g, path)).is_equal(OK)
	var bytes := FileAccess.get_file_as_bytes(path)
	assert_bool(collapse.remove_subgraph_file(path, bytes)).is_true()
	assert_bool(FileAccess.file_exists(path)).is_false()
	collapse.restore_subgraph_file(path, bytes)
	assert_bool(FileAccess.get_file_as_bytes(path) == bytes).is_true()
	# Edited since the collapse wrote it: kept.
	FileAccess.open(path, FileAccess.WRITE).store_string("edited")
	assert_bool(collapse.remove_subgraph_file(path, bytes)).is_false()
	assert_bool(FileAccess.file_exists(path)).is_true()


func test_collapse_reference_scan_finds_dependent_scenes() -> void:
	var users : PackedStringArray = CollapseScript.referencing_files("res://addons/pcgodot/flow_node.gd")
	assert_bool(users.has("res://demos/demo_flashy_colonnade.tscn")).is_true()
	users = CollapseScript.referencing_files("res://addons/pcgodot/flow_node.gd", ["res://demos/demo_flashy_colonnade.tscn"])
	assert_bool(users.has("res://demos/demo_flashy_colonnade.tscn")).is_false()
