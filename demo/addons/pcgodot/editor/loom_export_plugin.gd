@tool
extends EditorExportPlugin

## Adds the data files that graphs read with FileAccess to exported games.
##
## Load Data Table reads its .csv/.tsv/.txt with FileAccess, and Load PCG Data
## Asset does the same for .json. Godot does not export those files by default:
## a .csv is imported as a translation (only the generated .translation files
## are exported) and .tsv/.txt are not resources. For every exported graph
## (a graph resource file, or a graph saved inside a scene) this plugin adds
## the files its nodes name in their settings, as they are on disk. A path that
## is only known at runtime (bound to a graph parameter, set from code) is not
## seen here: export such files with the preset's non-resource filter.

const _GRAPH_EXTENSIONS: Array[String] = ["tres", "res", "tscn", "scn"]
const _TEXT_EXTENSIONS: Array[String] = ["tres", "tscn"]
# Node template -> settings key holding a FileAccess-read path.
const _PATH_SETTINGS := {
	"load_data_table": "table_path",
	"load_pcg_data_asset": "asset_path",
}

# Paths added during the current export (an export calls _export_file once per
# file; several graphs may name the same table).
var _added: Dictionary = {}

func _get_name() -> String:
	return "PCGODOT data files"

func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_added.clear()

func _export_end() -> void:
	_added.clear()

func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	var ext := path.get_extension().to_lower()
	if not _GRAPH_EXTENSIONS.has(ext):
		return
	# Cheap text check first, so exporting a project does not load every
	# scene and resource it has.
	if _TEXT_EXTENSIONS.has(ext):
		var text := FileAccess.get_file_as_string(path)
		var mentions := false
		for template in _PATH_SETTINGS:
			if text.contains(template):
				mentions = true
				break
		if not mentions:
			return
	var resource := ResourceLoader.load(path)
	for graph in graphs_in(resource):
		for file_path in data_files_of(graph):
			_include(file_path)

func _include(file_path: String) -> void:
	if _added.has(file_path):
		return
	_added[file_path] = true
	if not needs_export(file_path):
		return
	add_file(file_path, FileAccess.get_file_as_bytes(file_path), false)

## True when `file_path` exists and Godot would not export it as a plain file
## on its own: a .csv imported as a translation, a .tsv/.txt, a .json. A file
## imported with "Keep File (exported as is)" is already exported.
static func needs_export(file_path: String) -> bool:
	if not file_path.begins_with("res://") or not FileAccess.file_exists(file_path):
		return false
	var cfg := ConfigFile.new()
	if cfg.load(file_path + ".import") == OK and String(cfg.get_value("remap", "importer", "")) == "keep":
		return false
	return true

## The LoomGraphResources in `resource`: itself, or the graphs assigned to the
## nodes of a PackedScene, with the subgraphs embedded in their node settings.
static func graphs_in(resource: Resource) -> Array[LoomGraphResource]:
	var found: Array[LoomGraphResource] = []
	var seen := {}
	if resource is LoomGraphResource:
		_add_graph(resource, found, seen)
	elif resource is PackedScene:
		var state := (resource as PackedScene).get_state()
		for i in state.get_node_count():
			for j in state.get_node_property_count(i):
				var value = state.get_node_property_value(i, j)
				if value is LoomGraphResource:
					_add_graph(value, found, seen)
	return found

static func _add_graph(graph: LoomGraphResource, found: Array[LoomGraphResource], seen: Dictionary) -> void:
	if graph == null or seen.has(graph):
		return
	seen[graph] = true
	found.append(graph)
	var data = graph.data
	if not (data is Dictionary):
		return
	for node in data.get("nodes", []):
		if not (node is Dictionary) or not (node.get("settings") is Dictionary):
			continue
		for value in node["settings"].values():
			if value is LoomGraphResource:
				_add_graph(value, found, seen)

## The res:// paths of the files `graph`'s nodes read with FileAccess: Load
## Data Table tables and Load PCG Data Asset .json files (a .tres/.res asset
## is a resource and is exported by Godot).
static func data_files_of(graph: LoomGraphResource) -> PackedStringArray:
	var paths := PackedStringArray()
	if graph == null or not (graph.data is Dictionary):
		return paths
	for node in graph.data.get("nodes", []):
		if not (node is Dictionary):
			continue
		var key = _PATH_SETTINGS.get(String(node.get("template", "")))
		var settings = node.get("settings")
		if key == null or not (settings is Dictionary):
			continue
		var file_path := String(settings.get(key, "")).strip_edges()
		if file_path.is_empty():
			continue
		# asset_format 1 is Json; Auto (0) reads a .json path as JSON.
		if key == "asset_path" and file_path.get_extension().to_lower() != "json" and int(settings.get("asset_format", 0)) != 1:
			continue
		if not paths.has(file_path):
			paths.append(file_path)
	return paths
