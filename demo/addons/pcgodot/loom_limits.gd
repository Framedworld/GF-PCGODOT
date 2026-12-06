@tool
class_name LoomLimits
extends Object

## Size limits that stop a graph from asking for more points or spawned
## instances than a machine can hold. A graph pasted from the clipboard or
## downloaded with an asset can set counts like Grid 100000 x 100000 x 100000;
## nodes that multiply counts check the result against these limits before
## they allocate anything and report an error instead.
##
## Both limits are project settings (Project Settings > pcgodot > limits);
## 0 means unlimited. The defaults are far above what any shipped graph uses.
## The samplers keep their own per-node cap (max_candidates, default
## LoomSpatial.DEFAULT_MAX_CANDIDATES), which stays below max_points.

## Most points one node may create (Grid, Duplicate Point, Copy / Copy Points,
## Grammar Expand).
const SETTING_MAX_POINTS := "pcgodot/limits/max_points"
## Most instances one spawner node may create in one run (Spawn Scenes,
## Spawn Nodes, Spawn Meshes).
const SETTING_MAX_SPAWNED := "pcgodot/limits/max_spawned_instances"

## Whether Get Property From Object Path, Load PCG Data Asset (resource
## format), Points From Imported Scene / Load Alembic File and Compute Kernel
## (shader file) may load user:// resources or absolute file paths. Off by
## default: user:// holds files written at runtime (downloads, saves, mods),
## and loading a .tres / .res runs any script embedded in it. res:// and
## uid:// (the project's own files) are always allowed.
const SETTING_ALLOW_USER_RESOURCES := "pcgodot/limits/allow_user_resource_paths"

const DEFAULT_MAX_POINTS := 10_000_000
const DEFAULT_MAX_SPAWNED := 1_000_000

## Registers both limits with the editor so they show in Project Settings.
## Safe to call repeatedly; the defaults are not written to project.godot.
static func ensure_project_settings() -> void:
	LoomProjectSettings.adopt_legacy()
	_register( SETTING_MAX_POINTS, DEFAULT_MAX_POINTS )
	_register( SETTING_MAX_SPAWNED, DEFAULT_MAX_SPAWNED )
	if not ProjectSettings.has_setting( SETTING_ALLOW_USER_RESOURCES ):
		ProjectSettings.set_setting( SETTING_ALLOW_USER_RESOURCES, false )
	ProjectSettings.set_initial_value( SETTING_ALLOW_USER_RESOURCES, false )
	ProjectSettings.add_property_info( { "name": SETTING_ALLOW_USER_RESOURCES, "type": TYPE_BOOL } )

static func _register( setting : String, default_value : int ) -> void:
	if not ProjectSettings.has_setting( setting ):
		ProjectSettings.set_setting( setting, default_value )
	ProjectSettings.set_initial_value( setting, default_value )
	ProjectSettings.add_property_info( {
		"name": setting,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "0,1000000000,1,or_greater",
	} )

## True when user:// resource paths may be loaded (see SETTING_ALLOW_USER_RESOURCES).
static func user_resources_allowed() -> bool:
	return bool( LoomProjectSettings.read( SETTING_ALLOW_USER_RESOURCES, false ) )

## "" when the resource at `path` may be loaded, else the error to report.
## res:// and uid:// paths are always allowed; a user:// path, or an absolute
## file system path (which load() also accepts), only while
## SETTING_ALLOW_USER_RESOURCES is on. `subject` names what the path is for,
## e.g. "Object" or "PCG data asset".
static func user_resource_refusal( path : String, subject : String ) -> String:
	if path.begins_with( "res://" ) or path.begins_with( "uid://" ) or user_resources_allowed():
		return ""
	if path.begins_with( "user://" ):
		return "%s '%s' is a user:// path; turn on the project setting %s to load it" % [ subject, path, SETTING_ALLOW_USER_RESOURCES ]
	return "%s '%s' is outside the project (not res:// or uid://); turn on the project setting %s to load it" % [ subject, path, SETTING_ALLOW_USER_RESOURCES ]

## The point limit, 0 when unlimited.
static func max_points() -> int:
	return maxi( 0, int( LoomProjectSettings.read( SETTING_MAX_POINTS, DEFAULT_MAX_POINTS ) ) )

## The spawned instance limit, 0 when unlimited.
static func max_spawned() -> int:
	return maxi( 0, int( LoomProjectSettings.read( SETTING_MAX_SPAWNED, DEFAULT_MAX_SPAWNED ) ) )

## "" when `count` points fit the point limit, else the error to report.
## `count` is a float so callers can pass a product that would overflow an int.
static func check_points( count : float, what : String ) -> String:
	return _check( count, max_points(), what, "points", SETTING_MAX_POINTS )

## "" when `count` instances fit the spawn limit, else the error to report.
static func check_spawned( count : float, what : String ) -> String:
	return _check( count, max_spawned(), what, "instances", SETTING_MAX_SPAWNED )

## Product of `factors` as a float (no integer overflow), for check_points.
static func product( factors : Array ) -> float:
	var total := 1.0
	for factor in factors:
		total *= float( factor )
	return total

static func _check( count : float, limit : int, what : String, unit : String, setting : String ) -> String:
	if limit <= 0 or count <= float( limit ):
		return ""
	return "%s would create %s %s, more than the limit of %d (project setting %s, 0 = unlimited)" % [
		what, String.num( count, 0 ) if count < 1e18 else String.num_scientific( count ), unit, limit, setting ]
