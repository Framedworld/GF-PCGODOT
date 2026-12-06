@tool
class_name LoomProjectSettings
extends Object

## The addon's project settings live under `pcgodot/`. Before 2.0.0 they were
## under `flow_nodes/` (the Godot Flow name). A project saved with the old names
## keeps its values: they are copied to the new names when the addon first reads
## or registers a setting, and the editor plugin then removes the old names and
## saves project.godot once (migrate_and_save).

const PREFIX := "pcgodot/"
const LEGACY_PREFIX := "flow_nodes/"

## Every setting of the addon, without its prefix.
const NAMES : Array[String] = [
	"node_directories",
	"quality_level",
	"limits/max_points",
	"limits/max_spawned_instances",
	"limits/allow_user_resource_paths",
]

static var _adopted := false

## The value of `setting` (a full `pcgodot/...` name), or `default_value` when
## it is not set. Use this in place of ProjectSettings.get_setting so a value
## saved under the old prefix is found.
static func read( setting : String, default_value : Variant ) -> Variant:
	if not _adopted:
		adopt_legacy()
	return ProjectSettings.get_setting( setting, default_value )

## Copies each value saved under the old prefix to its new name, in memory,
## unless the new name already has a value. Call it before registering a
## setting (registering gives the new name its default). Returns the names
## copied, without prefix.
static func adopt_legacy() -> PackedStringArray:
	_adopted = true
	var copied := PackedStringArray()
	for setting_name in NAMES:
		var old_name := LEGACY_PREFIX + setting_name
		var new_name := PREFIX + setting_name
		if ProjectSettings.has_setting( old_name ) and not ProjectSettings.has_setting( new_name ):
			ProjectSettings.set_setting( new_name, ProjectSettings.get_setting( old_name ) )
			copied.append( setting_name )
	return copied

## Removes the old names from the project settings (in memory), after
## adopt_legacy() has copied their values. Returns true when there were any.
static func remove_legacy() -> bool:
	adopt_legacy()
	var found := false
	for setting_name in NAMES:
		var old_name := LEGACY_PREFIX + setting_name
		if ProjectSettings.has_setting( old_name ):
			ProjectSettings.set_setting( old_name, null )
			found = true
	return found

## Editor only: moves a project saved with the old names to the new ones and
## saves project.godot. Does nothing when the project has no old names.
static func migrate_and_save() -> void:
	if not remove_legacy():
		return
	var error := ProjectSettings.save()
	if error == OK:
		print( "PCGODOT: moved the project settings from flow_nodes/* to pcgodot/* and saved project.godot." )
	else:
		push_warning( "PCGODOT: could not save project.godot after moving flow_nodes/* settings to pcgodot/* (error %d)" % error )
