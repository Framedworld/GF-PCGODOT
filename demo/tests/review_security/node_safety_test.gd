# node_safety_test.gd
# Safety review fixes for nodes that allocate, spawn or edit scene nodes:
# count limits (LoomLimits), forbidden properties and instance-scoped paths
# (LoomSpawnUtil), Apply On Actor's change record, and the assert()s that
# release builds strip.
class_name LoomNodeSafetyTest extends GdUnitTestSuite

const H = preload("res://tests/nodes/support/point_node_harness.gd")
const S = preload("res://tests/spawn/spawn_test_support.gd")
const GridNode = preload("res://addons/pcgodot/nodes/grid.gd")
const DuplicateNode = preload("res://addons/pcgodot/nodes/duplicate_point.gd")
const CopyPointsNode = preload("res://addons/pcgodot/nodes/copy_points.gd")
const GrammarNode = preload("res://addons/pcgodot/nodes/grammar_expand.gd")
const SpawnScenesNode = preload("res://addons/pcgodot/nodes/spawn_scenes.gd")
const SpawnScenesSettings = preload("res://addons/pcgodot/nodes/spawn_scenes_settings.gd")
const SpawnNodesNode = preload("res://addons/pcgodot/nodes/spawn_nodes.gd")
const SpawnNodesSettings = preload("res://addons/pcgodot/nodes/spawn_nodes_settings.gd")
const SpawnMeshesNode = preload("res://addons/pcgodot/nodes/spawn_meshes.gd")
const SpawnMeshesSettings = preload("res://addons/pcgodot/nodes/spawn_meshes_settings.gd")
const ApplyOnActorNode = preload("res://addons/pcgodot/nodes/apply_on_actor.gd")
const ApplyOnActorSettings = preload("res://addons/pcgodot/nodes/apply_on_actor_settings.gd")
const ScanNodesNode = preload("res://addons/pcgodot/nodes/scan_nodes.gd")

var _owner : LoomGraphNode3D

func before_test() -> void:
	_owner = auto_free(LoomGraphNode3D.new())
	_owner.name = "SafetyOwner"
	add_child(_owner)

func after_test() -> void:
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, null)
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_SPAWNED, null)

# --- Limits --------------------------------------------------------------------

func test_limits_defaults_and_registration() -> void:
	assert_int(LoomLimits.max_points()).is_equal(10_000_000)
	assert_int(LoomLimits.max_spawned()).is_equal(1_000_000)
	assert_str(LoomLimits.check_points(10_000_000, "X")).is_empty()
	assert_str(LoomLimits.check_points(10_000_001, "X")).contains(LoomLimits.SETTING_MAX_POINTS)
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, 0)
	assert_str(LoomLimits.check_points(1e30, "X")).is_empty()
	LoomLimits.ensure_project_settings()
	assert_bool(ProjectSettings.has_setting(LoomLimits.SETTING_MAX_SPAWNED)).is_true()
	assert_bool(ProjectSettings.has_setting(LoomLimits.SETTING_ALLOW_USER_RESOURCES)).is_true()
	var plugin_source := FileAccess.get_file_as_string("res://addons/pcgodot/plugin.gd")
	assert_str(plugin_source).contains("LoomLimits.ensure_project_settings()")

func test_grid_refuses_an_overflowing_count_before_allocating() -> void:
	var s := LoomGridNodeSettings.new()
	s.x = 3_000_000
	s.y = 3_000_000
	s.z = 3_000_000
	var r := H.exec(GridNode, s, [])
	assert_str(r.err).contains("Grid 3000000 x 3000000 x 3000000 would create")
	assert_str(r.err).contains(LoomLimits.SETTING_MAX_POINTS)
	assert_int(r.bulks.size()).is_equal(0)
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, 8)
	s.x = 3
	s.y = 1
	s.z = 3
	assert_str(H.exec(GridNode, s, []).err).contains("would create 9 points, more than the limit of 8")
	s.z = 2
	var ok := H.exec(GridNode, s, [])
	assert_str(ok.err).is_empty()
	assert_int(H.port(ok).size()).is_equal(6)

func test_duplicate_point_and_copy_points_respect_the_limit() -> void:
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, 10)
	var d := S.points(4)
	var dup := LoomDuplicatePointNodeSettings.new()
	dup.iterations = 2
	assert_str(H.exec(DuplicateNode, dup, [d]).err).contains("Duplicate Point (4 points x 3) would create 12 points")
	dup.iterations = 1
	assert_str(H.exec(DuplicateNode, dup, [d]).err).is_empty()
	var copy := LoomCopyNodeSettings.new()
	copy.num_copies = 3
	var r := H.exec(CopyPointsNode, copy, [d])
	assert_str(r.err).contains("Copy (3 copies of 4 points) would create 12 points")
	assert_int(r.bulks.size()).is_equal(0)
	copy.num_copies = 2
	assert_str(H.exec(CopyPointsNode, copy, [d]).err).is_empty()

func _grammar_settings(grammar : String) -> Resource:
	var s = GrammarNode.new().meta_node.settings.new()
	var module := LoomGrammarModuleResourceData.new()
	module.symbol = "A"
	module.size = 1.0
	var modules : Array[LoomUserResourceData] = [module]
	s.modules = modules
	s.grammar = grammar
	return s

func test_grammar_nested_repeats_are_bounded() -> void:
	var span := S.points(1)
	span.getVector3Container(LoomData.AttrSize)[0] = Vector3(1, 1, 4)
	# Two billion symbols: refused at once instead of filling memory.
	var r := H.exec(GrammarNode, _grammar_settings("A:2000000000"), [span])
	assert_str(r.err).contains("expands to more than 10000000 points")
	assert_str(r.err).contains(LoomLimits.SETTING_MAX_POINTS)
	assert_int(r.bulks.size()).is_equal(0)
	# Repeated choices (several repeats in one grammar) count together.
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, 10)
	r = H.exec(GrammarNode, _grammar_settings("{A}:6 {[A,P]}:6"), [span])
	assert_str(r.err).contains("expands to more than 10 points")
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_POINTS, null)
	var ok := H.exec(GrammarNode, _grammar_settings("A:3"), [span])
	assert_str(ok.err).is_empty()
	assert_int(H.port(ok).size()).is_equal(3)

func test_spawners_respect_the_spawn_limit_before_spawning() -> void:
	ProjectSettings.set_setting(LoomLimits.SETTING_MAX_SPAWNED, 2)
	var scenes_settings = SpawnScenesSettings.new()
	scenes_settings.scene = _scene()
	var scenes = auto_free(SpawnScenesNode.new())
	scenes.name = "scenes"
	scenes.settings = scenes_settings
	S.run(scenes, S.points(3), _owner)
	assert_str(scenes.err).contains("Spawn Scenes would create 3 instances, more than the limit of 2")
	assert_int(S.spawned(_owner).size()).is_equal(0)
	var nodes_settings = SpawnNodesSettings.new()
	nodes_settings.node_class = "Node3D"
	var nodes = auto_free(SpawnNodesNode.new())
	nodes.name = "nodes"
	nodes.settings = nodes_settings
	S.run(nodes, S.points(3), _owner)
	assert_str(nodes.err).contains("Spawn Nodes would create 3 instances")
	var meshes_settings = SpawnMeshesSettings.new()
	meshes_settings.mesh = BoxMesh.new()
	var meshes = auto_free(SpawnMeshesNode.new())
	meshes.name = "meshes"
	meshes.settings = meshes_settings
	S.run(meshes, S.points(3), _owner)
	assert_str(meshes.err).contains("Spawn Meshes would create 3 instances")
	S.run(nodes, S.points(2), _owner)
	assert_str(nodes.err).is_empty()

# --- Paths and forbidden properties ------------------------------------------------

func test_forbidden_properties() -> void:
	for path in ["script", "owner", ":script", "Child:script", "material_override:script", "scene_file_path", "metadata/flow_owner"]:
		assert_str(LoomSpawnUtil.forbidden_property_reason(path, "P")).override_failure_message(path).contains("may not set")
	for path in ["position:x", "Light:light_energy", "%Mesh:material_override:albedo_color", "visible", "scripted_value"]:
		assert_str(LoomSpawnUtil.forbidden_property_reason(path, "P")).override_failure_message(path).is_empty()

func test_overrides_stay_inside_the_spawned_instance() -> void:
	var outsider := Node3D.new()
	outsider.name = "Player"
	_owner.add_child(outsider)
	var s = SpawnNodesSettings.new()
	s.node_class = "Node3D"
	s.property_overrides = { "height": "../Player:position:y" }
	var node = auto_free(SpawnNodesNode.new())
	node.name = "nodes"
	node.settings = s
	var d := S.points(1)
	d.registerStream("height", PackedFloat32Array([42.0]), LoomData.DataType.Float)
	S.run(node, d, _owner)
	assert_float(outsider.position.y).is_equal(0.0)
	assert_str(node.err).contains("does not resolve")
	# Absolute paths too.
	s.property_overrides = { "height": "%s:position:y" % outsider.get_path() }
	S.run(node, d, _owner)
	assert_float(outsider.position.y).is_equal(0.0)
	# A forbidden property is refused up front.
	s.property_overrides = { "height": "script" }
	S.run(node, d, _owner)
	assert_str(node.err).contains("'script' property")

func test_assign_target_path_and_properties_are_checked() -> void:
	var s = SpawnScenesSettings.new()
	s.scene = _scene()
	s.assign_target_path = "../.."
	var node = auto_free(SpawnScenesNode.new())
	node.name = "scenes"
	node.settings = s
	S.run(node, S.points(1), _owner)
	assert_str(node.err).contains("must stay inside the spawned instance")
	assert_int(S.spawned(_owner).size()).is_equal(0)
	s.assign_target_path = ""
	s.assign_attributes = { "owner": "density" }
	S.run(node, S.points(1), _owner)
	assert_str(node.err).contains("'owner' property")
	var ns = SpawnNodesSettings.new()
	ns.node_class = "Node3D"
	ns.assign_target_path = "/root"
	var nodes = auto_free(SpawnNodesNode.new())
	nodes.name = "nodes"
	nodes.settings = ns
	S.run(nodes, S.points(1), _owner)
	assert_str(nodes.err).contains("must be relative to the spawned instance")
	# inner_receiver never returns a node outside the instance.
	var inst := Node3D.new()
	_owner.add_child(inst)
	assert_object(LoomSpawnUtil.inner_receiver(inst, "..")).is_same(inst)

# --- Apply On Actor ----------------------------------------------------------------

func _apply_node(s) -> LoomNodeBase:
	var node = ApplyOnActorNode.new()
	node.name = "apply"
	node.settings = s
	return auto_free(node)

## A scene whose root has a "Child" Node3D.
func _scene() -> PackedScene:
	var root := Node3D.new()
	root.name = "Unit"
	var child := Node3D.new()
	child.name = "Child"
	root.add_child(child)
	child.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	return packed

func _run_apply(node, input) -> void:
	node.inputs = [input]
	var ctx = H.make_ctx(_owner)
	node.preExecute(ctx)
	node.execute(ctx)

func test_apply_on_actor_refuses_forbidden_properties() -> void:
	var target := Node3D.new()
	target.name = "T"
	_owner.add_child(target)
	var s = ApplyOnActorSettings.new()
	s.target_mode = ApplyOnActorSettings.eTargetMode.NodePath
	s.target_node_path = _owner.get_tree().current_scene.get_path_to(target) if _owner.get_tree().current_scene else _owner.get_path_to(target)
	s.assign_attributes = { "script": "density" }
	var node = _apply_node(s)
	_run_apply(node, S.points(1))
	assert_str(node.err).contains("'script' property")
	assert_object(target.get_script()).is_null()
	s.assign_attributes = {}
	s.property_overrides = { "position": "owner" }
	_run_apply(node, S.points(1))
	assert_str(node.err).contains("'owner' property")
	assert_object(target.owner).is_null()

func test_apply_on_actor_records_original_values() -> void:
	var a := Node3D.new()
	a.name = "A"
	a.position = Vector3(1, 2, 3)
	_owner.add_child(a)
	var b := Node3D.new()
	b.name = "B"
	_owner.add_child(b)
	var s = ApplyOnActorSettings.new()
	s.target_mode = ApplyOnActorSettings.eTargetMode.FromNodeStream
	s.apply_transform_to_node3d = true
	s.assign_attributes = { "visible": "on" }
	s.property_overrides = { "height": "position:y" }
	var d := S.points(3)
	d.getVector3Container(LoomData.AttrPosition)[0] = Vector3(10, 0, 0)
	d.getVector3Container(LoomData.AttrPosition)[2] = Vector3(30, 0, 0)
	var targets := Array([a, b, a], TYPE_OBJECT, "Node", null)
	d.registerStream("node", targets, LoomData.DataType.NodeMesh)
	d.registerStream("on", PackedByteArray([0, 0, 0]), LoomData.DataType.Bool)
	d.registerStream("height", PackedFloat32Array([5.0, 6.0, 7.0]), LoomData.DataType.Float)
	var node = _apply_node(s)
	_run_apply(node, d)
	assert_str(node.err).is_empty()
	assert_vector(a.position).is_equal(Vector3(30, 7, 0))
	# A was written twice: the record keeps its first old value and last new one.
	var found := 0
	for change in node.last_changes.values():
		if change[0] == a and String(change[1]) == "global_transform":
			assert_vector(change[2].origin).is_equal(Vector3(1, 2, 3))
			assert_vector(change[3].origin).is_equal(Vector3(30, 0, 0))
			found += 1
		if change[0] == a and String(change[1]) == "visible":
			assert_bool(change[2]).is_true()
			found += 1
		if change[0] == a and change[1] is NodePath and String(change[1]) == "position:y":
			assert_float(change[2]).is_equal(0.0)
			assert_float(change[3]).is_equal(7.0)
			found += 1
	assert_int(found).is_equal(3)
	# Restoring the record, newest first as the undo entry does, puts the
	# nodes back.
	var newest_first : Array = node.last_changes.values()
	newest_first.reverse()
	for change in newest_first:
		if change[1] is StringName:
			change[0].set(change[1], change[2])
		else:
			change[0].set_indexed(change[1], change[2])
	assert_vector(a.position).is_equal(Vector3(1, 2, 3))
	assert_bool(a.visible).is_true()

func test_apply_on_actor_child_path_stays_inside_the_target() -> void:
	var target := Node3D.new()
	target.name = "T"
	_owner.add_child(target)
	var sibling := Node3D.new()
	sibling.name = "Sibling"
	_owner.add_child(sibling)
	var s = ApplyOnActorSettings.new()
	s.target_mode = ApplyOnActorSettings.eTargetMode.FromNodeStream
	s.target_child_path = NodePath("../Sibling")
	s.assign_attributes = { "visible": "on" }
	var d := S.points(1)
	d.registerStream("node", Array([target], TYPE_OBJECT, "Node", null), LoomData.DataType.NodeMesh)
	d.registerStream("on", PackedByteArray([0]), LoomData.DataType.Bool)
	_run_apply(_apply_node(s), d)
	assert_bool(sibling.visible).is_true()
	assert_bool(target.visible).is_false()

# --- Stripped asserts ------------------------------------------------------------------

func test_scan_nodes_reports_an_unstorable_metadata_key() -> void:
	var node = auto_free(ScanNodesNode.new())
	node.name = "scan"
	node.settings = node.meta_node.settings.new()
	var holder := Node3D.new()
	holder.set_meta("weight", 2.0)
	_owner.add_child(holder)
	# A Data whose findStream finds nothing, compiled at run time: an inner
	# class extending LoomData.Data makes the suite scan load it too early.
	var script := GDScript.new()
	script.source_code = "extends LoomData.Data\nfunc findStream(_name : String):\n\treturn null\n"
	assert_int(script.reload()).is_equal(OK)
	var target = script.new()
	node._import_metadata(target, [holder])
	assert_str(node.err).contains("Metadata 'weight'")

func test_composite_shape_with_a_missing_operand_does_not_crash() -> void:
	var box := LoomBoxVolume.new()
	var holder := {}
	await assert_error(func(): holder.shape = LoomCompositeShape.new(LoomSpatial.Op.Union, box, null)) \
		.is_push_error("LoomCompositeShape needs two operands; a missing one counts as an empty volume")
	assert_float(holder.shape.sample_density(Vector3.ZERO)).is_equal(1.0)
	assert_float(holder.shape.sample_density(Vector3(5, 5, 5))).is_equal(0.0)
