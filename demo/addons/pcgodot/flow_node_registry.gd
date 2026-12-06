@tool
extends Object
class_name LoomNodeRegistry

## Resolves node templates ("grid", "my_game_room_loop", ...) to node scripts.
##
## Templates are looked up, in order, in:
##   1. DEFAULT_NODE_DIRECTORY (the stock nodes shipped with the addon),
##   2. the directories listed in the project setting `pcgodot/node_directories`,
##   3. directories added at runtime with register_node_directory().
## The first directory containing `<template>.gd` wins, so projects cannot shadow a
## stock node by accident. The editor lists its node types through list_templates(),
## which resolves the same way and reports a script hidden by an earlier one.
##
## Template names starting with `input_` / `output_` are reserved for the
## per-parameter Input / Output nodes of a graph (they always resolve to the stock
## input.gd / output.gd); a third-party script with such a name is rejected.
##
## Renamed or removed templates can be kept loadable through `template_aliases`
## ("old_template" -> "new_template"); see docs/DEPRECATIONS.md.

const DEFAULT_NODE_DIRECTORY := "res://addons/pcgodot/nodes"

## Project setting holding extra node directories (PackedStringArray of res:// paths).
const SETTING_NODE_DIRECTORIES := "pcgodot/node_directories"

## Old template name -> new template name. Consulted by get_node_script_path when the
## requested template has no script of its own; the first use of each alias logs a
## deprecation warning. Stock aliases live in STOCK_TEMPLATE_ALIASES; projects may add
## their own at startup (LoomNodeRegistry.template_aliases["old"] = "new").
static var template_aliases : Dictionary = {}

## Aliases shipped with the addon. Empty until a stock template is renamed.
const STOCK_TEMPLATE_ALIASES := {}

static var _extra_node_directories: Array[String] = []
static var _settings_node_directories: Array[String] = []
static var _settings_raw := PackedStringArray()
static var _settings_loaded := false
static var _warned_aliases : Dictionary = {}
static var _version := 0
# "template|path" of conflicts list_templates() already reported.
static var _reported_conflicts : Dictionary = {}

## Prefixes of the per-parameter Input / Output node templates ("input_<param>").
const RESERVED_TEMPLATE_PREFIXES : Array[String] = ["input_", "output_"]

## Registers `pcgodot/node_directories` with the editor so it shows in
## Project Settings with a directory-list hint. Safe to call repeatedly; the value is
## only written when missing, and a value equal to the default is not saved to
## project.godot.
static func ensure_project_setting() -> void:
	LoomProjectSettings.adopt_legacy()
	if not ProjectSettings.has_setting(SETTING_NODE_DIRECTORIES):
		ProjectSettings.set_setting(SETTING_NODE_DIRECTORIES, PackedStringArray())
	ProjectSettings.set_initial_value(SETTING_NODE_DIRECTORIES, PackedStringArray())
	ProjectSettings.set_as_basic(SETTING_NODE_DIRECTORIES, true)
	ProjectSettings.add_property_info({
		"name": SETTING_NODE_DIRECTORIES,
		"type": TYPE_PACKED_STRING_ARRAY,
		"hint": PROPERTY_HINT_TYPE_STRING,
		"hint_string": "%d/%d:" % [TYPE_STRING, PROPERTY_HINT_DIR],
	})

static func register_node_directory(directory_path: String) -> void:
	var normalized := _normalize_directory_path(directory_path)
	if normalized.is_empty():
		return
	if normalized == DEFAULT_NODE_DIRECTORY:
		return
	if normalized in _extra_node_directories:
		return
	_extra_node_directories.append(normalized)
	_version += 1

static func unregister_node_directory(directory_path: String) -> void:
	var normalized := _normalize_directory_path(directory_path)
	var index := _extra_node_directories.find(normalized)
	if index == -1:
		return
	_extra_node_directories.remove_at(index)
	_version += 1

static func get_node_directories() -> Array[String]:
	_sync_project_setting()
	var directories: Array[String] = [DEFAULT_NODE_DIRECTORY]
	for directory_path in _settings_node_directories:
		if not directory_path in directories:
			directories.append(directory_path)
	for directory_path in _extra_node_directories:
		if not directory_path in directories:
			directories.append(directory_path)
	return directories

static func get_node_script_path(template_name: String) -> String:
	if template_name.begins_with("input_"):
		return DEFAULT_NODE_DIRECTORY + "/input.gd"
	if template_name.begins_with("output_"):
		return DEFAULT_NODE_DIRECTORY + "/output.gd"

	var script_path := _find_template_script(template_name)
	if not script_path.is_empty():
		return script_path

	var alias_target := alias_for_missing_template(template_name)
	if not alias_target.is_empty():
		return _find_template_script(alias_target)
	return ""

static func has_template_aliases() -> bool:
	return not template_aliases.is_empty() or not STOCK_TEMPLATE_ALIASES.is_empty()

## When `template_name` has no script of its own but is aliased to a template that
## does, returns that template (warning once per old name); otherwise "".
## Aliases only apply to missing templates, so a project that still ships a script
## under the old name keeps using it.
static func alias_for_missing_template(template_name: String) -> String:
	if template_name.is_empty() or not has_template_aliases():
		return ""
	if template_name.begins_with("input_") or template_name.begins_with("output_"):
		return ""
	var alias_target := resolve_template_alias(template_name)
	if alias_target == template_name:
		return ""
	if not _find_template_script(template_name).is_empty():
		return ""
	if _find_template_script(alias_target).is_empty():
		return ""
	if not _warned_aliases.has(template_name):
		_warned_aliases[template_name] = true
		push_warning("Flow node template '%s' is deprecated; using '%s'. Re-save the graph to update it. See docs/DEPRECATIONS.md." % [template_name, alias_target])
	return alias_target

## Follows template_aliases (then STOCK_TEMPLATE_ALIASES) until a template with no
## further alias is reached. Returns `template_name` unchanged when it has no alias.
static func resolve_template_alias(template_name: String) -> String:
	var current := template_name
	var seen := {}
	while not seen.has(current):
		seen[current] = true
		var next = template_aliases.get(current, STOCK_TEMPLATE_ALIASES.get(current, null))
		if next == null or String(next).is_empty():
			break
		current = String(next)
	return current

## Clears the one-time alias warnings (tests use this to observe the warning again).
static func reset_alias_warnings() -> void:
	_warned_aliases.clear()

## True when [param template_name] starts with a prefix reserved for graph
## parameter nodes (see RESERVED_TEMPLATE_PREFIXES).
static func is_reserved_template_name(template_name: String) -> bool:
	for prefix in RESERVED_TEMPLATE_PREFIXES:
		if template_name.begins_with(prefix):
			return true
	return false

## Every node template the node directories provide, resolved exactly like
## get_node_script_path(): template -> script path, the first directory wins.
## Scripts named *_settings.gd hold settings resources and are not templates.
## A script whose template an earlier directory already provides, and a
## script outside DEFAULT_NODE_DIRECTORY whose name starts with a reserved
## prefix, are left out; with [param report] each such script is reported once
## per session with push_error.
static func list_templates(report: bool = false) -> Dictionary:
	var templates := {}
	for directory_path in get_node_directories():
		var is_stock := directory_path == DEFAULT_NODE_DIRECTORY
		for template in _templates_in_directory(directory_path):
			var script_path := "%s/%s.gd" % [directory_path, template]
			if not is_stock and is_reserved_template_name(template):
				if report:
					_report_conflict(template, script_path, "Node script %s is ignored: template names starting with %s are reserved for graph parameter nodes; rename the script" % [script_path, " or ".join(RESERVED_TEMPLATE_PREFIXES)])
				continue
			if templates.has(template):
				if report:
					_report_conflict(template, script_path, "Node script %s is ignored: template '%s' is already provided by %s (the first node directory wins); rename one of the scripts" % [script_path, template, templates[template]])
				continue
			templates[template] = script_path
	return templates

# Template names (script base names) of one node directory, sorted. Works in
# the editor (DirAccess) and in exported games, where scripts may be listed
# under their remapped names.
static func _templates_in_directory(directory_path: String) -> PackedStringArray:
	var listing := PackedStringArray()
	if DirAccess.dir_exists_absolute(directory_path):
		listing = DirAccess.get_files_at(directory_path)
	if listing.is_empty():
		listing = ResourceLoader.list_directory(directory_path)
	var found := {}
	for entry in listing:
		var file_name := String(entry).strip_edges()
		if file_name.begins_with("."):
			continue
		file_name = file_name.trim_suffix(".remap")
		if file_name.ends_with(".gdc"):
			file_name = file_name.trim_suffix(".gdc") + ".gd"
		if not file_name.ends_with(".gd"):
			continue
		var template := file_name.get_basename()
		if template.ends_with("_settings") or template.is_empty():
			continue
		if ResourceLoader.exists("%s/%s" % [directory_path, file_name], "Script"):
			found[template] = true
	var templates := PackedStringArray(found.keys())
	templates.sort()
	return templates

static func _report_conflict(template: String, script_path: String, message: String) -> void:
	var key := "%s|%s" % [template, script_path]
	if _reported_conflicts.has(key):
		return
	_reported_conflicts[key] = true
	push_error(message)

## Forgets which conflicts list_templates() reported (tests use this).
static func reset_conflict_reports() -> void:
	_reported_conflicts.clear()

static func get_version() -> int:
	_sync_project_setting()
	return _version

static func _find_template_script(template_name: String) -> String:
	if template_name.is_empty():
		return ""
	for directory_path in get_node_directories():
		# Reserved names only ever come from the stock directory (list_templates()
		# rejects them elsewhere), so the editor and games agree.
		if directory_path != DEFAULT_NODE_DIRECTORY and is_reserved_template_name(template_name):
			continue
		var script_path := "%s/%s.gd" % [directory_path, template_name]
		if ResourceLoader.exists(script_path, "Script"):
			return script_path
	return ""

## Re-reads the project setting when its value changed (Project Settings edit, a test,
## or a game changing it at startup) and bumps the registry version so the editor
## rescans. Cheap when nothing changed: one get_setting and one array compare.
static func _sync_project_setting() -> void:
	var raw = LoomProjectSettings.read(SETTING_NODE_DIRECTORIES, PackedStringArray())
	var packed := PackedStringArray()
	if raw is PackedStringArray or raw is Array:
		for entry in raw:
			packed.append(str(entry))
	elif raw is String and not String(raw).strip_edges().is_empty():
		packed = String(raw).split(",", false)
	if _settings_loaded and packed == _settings_raw:
		return
	_settings_loaded = true
	_settings_raw = packed
	var normalized: Array[String] = []
	for entry in packed:
		var directory_path := _normalize_directory_path(entry)
		if directory_path.is_empty() or directory_path == DEFAULT_NODE_DIRECTORY:
			continue
		if directory_path in normalized:
			continue
		normalized.append(directory_path)
	if normalized != _settings_node_directories:
		_settings_node_directories = normalized
		_version += 1

static func _normalize_directory_path(directory_path: String) -> String:
	var normalized := directory_path.strip_edges().replace("\\", "/")
	while normalized.ends_with("/"):
		normalized = normalized.trim_suffix("/")
	return normalized
