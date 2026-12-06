# Project settings saved under the old `flow_nodes/` prefix keep their values
# under the new `pcgodot/` names (LoomProjectSettings).
class_name LegacyProjectSettingsTest extends GdUnitTestSuite

const OLD := LoomProjectSettings.LEGACY_PREFIX
const NEW := LoomProjectSettings.PREFIX

var _saved : Dictionary = {}

func before_test() -> void:
	_saved.clear()
	for setting_name in LoomProjectSettings.NAMES:
		for full_name in [OLD + setting_name, NEW + setting_name]:
			if ProjectSettings.has_setting(full_name):
				_saved[full_name] = ProjectSettings.get_setting(full_name)
			ProjectSettings.set_setting(full_name, null)

func after_test() -> void:
	for setting_name in LoomProjectSettings.NAMES:
		for full_name in [OLD + setting_name, NEW + setting_name]:
			ProjectSettings.set_setting(full_name, _saved.get(full_name))

func test_every_addon_setting_uses_the_new_prefix() -> void:
	var declared := [
		LoomNodeRegistry.SETTING_NODE_DIRECTORIES,
		load("res://addons/pcgodot/nodes/runtime_quality_branch.gd").SETTING_QUALITY_LEVEL,
		LoomLimits.SETTING_MAX_POINTS,
		LoomLimits.SETTING_MAX_SPAWNED,
		LoomLimits.SETTING_ALLOW_USER_RESOURCES,
	]
	var listed := []
	for setting_name in LoomProjectSettings.NAMES:
		listed.append(NEW + setting_name)
	declared.sort()
	listed.sort()
	assert_array(listed).is_equal(declared)

func test_old_value_is_copied_to_the_new_name() -> void:
	ProjectSettings.set_setting(OLD + "quality_level", 3)
	var copied := LoomProjectSettings.adopt_legacy()
	assert_array(Array(copied)).is_equal(["quality_level"])
	assert_int(ProjectSettings.get_setting(NEW + "quality_level")).is_equal(3)

func test_new_value_wins_over_the_old_one() -> void:
	ProjectSettings.set_setting(OLD + "quality_level", 3)
	ProjectSettings.set_setting(NEW + "quality_level", 1)
	assert_array(Array(LoomProjectSettings.adopt_legacy())).is_empty()
	assert_int(ProjectSettings.get_setting(NEW + "quality_level")).is_equal(1)

func test_registering_keeps_an_old_value() -> void:
	ProjectSettings.set_setting(OLD + "node_directories", PackedStringArray(["res://tests/fixtures/ext_nodes"]))
	ProjectSettings.set_setting(OLD + "limits/max_points", 8)
	ProjectSettings.set_setting(OLD + "limits/allow_user_resource_paths", true)
	LoomNodeRegistry.ensure_project_setting()
	LoomLimits.ensure_project_settings()
	assert_array(Array(ProjectSettings.get_setting(LoomNodeRegistry.SETTING_NODE_DIRECTORIES))).is_equal(["res://tests/fixtures/ext_nodes"])
	assert_int(LoomLimits.max_points()).is_equal(8)
	assert_bool(LoomLimits.user_resources_allowed()).is_true()
	assert_int(LoomLimits.max_spawned()).is_equal(LoomLimits.DEFAULT_MAX_SPAWNED)

func test_remove_legacy_drops_the_old_names_and_keeps_the_values() -> void:
	ProjectSettings.set_setting(OLD + "limits/max_spawned_instances", 5)
	assert_bool(LoomProjectSettings.remove_legacy()).is_true()
	assert_bool(ProjectSettings.has_setting(OLD + "limits/max_spawned_instances")).is_false()
	assert_int(LoomLimits.max_spawned()).is_equal(5)
	assert_bool(LoomProjectSettings.remove_legacy()).is_false()
