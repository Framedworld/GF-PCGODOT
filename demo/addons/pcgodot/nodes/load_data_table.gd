@tool
extends LoomNodeBase

const LoadDataTableSettings = preload("res://addons/pcgodot/nodes/load_data_table_settings.gd")

func _init():
	meta_node = {
		"title" : "Load Data Table",
		"settings" : LoadDataTableSettings,
		"ins" : [],
		"outs" : [{ "label" : "Rows" }],
		"aliases" : ["Load Data Table", "CSV", "data table"],
		"category" : "Input",
		"tooltip" : "Loads CSV/TSV-style rows as attribute-set data with typed columns.\nVector cells like \"1,2,3\" must be quoted when the delimiter is a comma.",
		# Warns once (push_warning) about a table imported as a translation:
		# threaded runs never run two such nodes at once (LoomNodeTraits).
		"logs" : true,
	}

func _delimiter() -> String:
	match settings.delimiter:
		LoadDataTableSettings.eDelimiter.Tab:
			return "\t"
		LoadDataTableSettings.eDelimiter.Semicolon:
			return ";"
		LoadDataTableSettings.eDelimiter.Pipe:
			return "|"
		_:
			return ","

func _parse_delimited_text(text : String, delimiter : String) -> Array:
	var rows : Array = []
	var row : Array[String] = []
	var cell := ""
	var in_quotes := false
	var i := 0
	while i < text.length():
		var ch := text.substr(i, 1)
		if ch == "\"":
			if in_quotes and i + 1 < text.length() and text.substr(i + 1, 1) == "\"":
				cell += "\""
				i += 1
			else:
				in_quotes = not in_quotes
		elif ch == delimiter and not in_quotes:
			row.append(cell)
			cell = ""
		elif (ch == "\n" or ch == "\r") and not in_quotes:
			if ch == "\r" and i + 1 < text.length() and text.substr(i + 1, 1) == "\n":
				i += 1
			row.append(cell)
			rows.append(row)
			row = []
			cell = ""
		else:
			cell += ch
		i += 1
	row.append(cell)
	rows.append(row)

	while not rows.is_empty():
		var last : Array = rows[rows.size() - 1]
		if last.size() == 1 and String(last[0]).strip_edges() == "":
			rows.pop_back()
		else:
			break
	return rows

func _clean_value(value : String) -> String:
	return value.strip_edges() if settings.trim_values else value

func _make_unique_headers(headers : Array[String]) -> Array[String]:
	var used := {}
	var out : Array[String] = []
	for i in range(headers.size()):
		var base := _clean_value(headers[i]).replace(" ", "_")
		if base == "":
			base = "column_%d" % i
		var candidate := base
		var suffix := 1
		while used.has(candidate):
			candidate = "%s_%d" % [base, suffix]
			suffix += 1
		used[candidate] = true
		out.append(candidate)
	return out

func _try_parse_vector(value : String) -> Dictionary:
	var v := _clean_value(value)
	if v == "":
		return { "ok": true, "value": Vector3.ZERO }
	if v.begins_with("(") and v.ends_with(")"):
		v = v.substr(1, v.length() - 2)
	v = v.replace(",", " ").replace(";", " ").replace("|", " ")
	var parts := v.split(" ", false)
	if parts.size() != 3:
		return { "ok": false, "value": Vector3.ZERO }
	for part in parts:
		if not String(part).is_valid_float():
			return { "ok": false, "value": Vector3.ZERO }
	return { "ok": true, "value": Vector3(float(parts[0]), float(parts[1]), float(parts[2])) }

func _infer_type(values : Array[String]) -> int:
	if not settings.infer_column_types:
		return LoomData.DataType.String
	var can_bool := true
	var can_int := true
	var can_float := true
	var can_vector := true
	for raw in values:
		var v := _clean_value(raw)
		if v == "":
			continue
		var lower := v.to_lower()
		if lower != "true" and lower != "false":
			can_bool = false
		if not v.is_valid_int():
			can_int = false
		if not v.is_valid_float():
			can_float = false
		if not _try_parse_vector(v).ok:
			can_vector = false
	if can_bool:
		return LoomData.DataType.Bool
	if can_int:
		return LoomData.DataType.Int
	if can_float:
		return LoomData.DataType.Float
	if can_vector:
		return LoomData.DataType.Vector
	return LoomData.DataType.String

func _register_column(out : LoomData.Data, name : String, values : Array[String]) -> void:
	var data_type := _infer_type(values)
	match data_type:
		LoomData.DataType.Bool:
			var c := PackedByteArray()
			c.resize(values.size())
			for i in range(values.size()):
				c[i] = 1 if _clean_value(values[i]).to_lower() == "true" else 0
			out.registerStream(name, c, LoomData.DataType.Bool)
		LoomData.DataType.Int:
			var c := PackedInt32Array()
			c.resize(values.size())
			for i in range(values.size()):
				var v := _clean_value(values[i])
				c[i] = int(v) if v != "" else 0
			out.registerStream(name, c, LoomData.DataType.Int)
		LoomData.DataType.Float:
			var c := PackedFloat32Array()
			c.resize(values.size())
			for i in range(values.size()):
				var v := _clean_value(values[i])
				c[i] = float(v) if v != "" else 0.0
			out.registerStream(name, c, LoomData.DataType.Float)
		LoomData.DataType.Vector:
			var c := PackedVector3Array()
			c.resize(values.size())
			for i in range(values.size()):
				c[i] = _try_parse_vector(values[i]).value
			out.registerStream(name, c, LoomData.DataType.Vector)
		_:
			var c := PackedStringArray()
			c.resize(values.size())
			for i in range(values.size()):
				c[i] = _clean_value(values[i])
			out.registerStream(name, c, LoomData.DataType.String)

# Table paths already warned about (see _warn_translation_import_once).
static var _warned_translation_paths : Dictionary = {}
static var _warned_mutex := Mutex.new()

## Error text for a table file that does not exist. Outside the editor it
## explains the export settings: Godot imports a .csv as a translation by
## default (the .csv itself is then not in the exported game), and .tsv/.txt
## files are only exported when the preset's non-resource filter lists them.
static func missing_table_message(path : String, in_editor : bool) -> String:
	if in_editor:
		return "Data table path '%s' was not found" % path
	var hint := ""
	if path.get_extension().to_lower() == "csv":
		hint = "select the .csv in the FileSystem dock, set Import As to \"Keep File (exported as is)\" in the Import dock and click Reimport"
	else:
		hint = "add *.%s to the export preset's \"Filters to export non-resource files\" (Resources tab)" % path.get_extension().to_lower()
	return "Data table path '%s' was not found in the exported game: %s, then export again" % [path, hint]

## True when `path` is a .csv that Godot imports as a translation (the
## default importer for .csv), read from its .import file.
static func is_imported_as_translation(path : String) -> bool:
	if path.get_extension().to_lower() != "csv":
		return false
	var cfg := ConfigFile.new()
	if cfg.load(path + ".import") != OK:
		return false
	return String(cfg.get_value("remap", "importer", "")) == "csv_translation"

# Editor only: tells the user once per path, before they export, that a table
# imported as a translation is not exported as a file by default.
static func _warn_translation_import_once(path : String) -> void:
	_warned_mutex.lock()
	var already : bool = _warned_translation_paths.has(path)
	_warned_translation_paths[path] = true
	_warned_mutex.unlock()
	if already or not is_imported_as_translation(path):
		return
	push_warning("Load Data Table: '%s' is imported as a translation, so Godot does not export the .csv itself. PCGODOT adds tables named in graph settings to exports; for a path set at runtime, select the file in the FileSystem dock, set Import As to \"Keep File (exported as is)\" in the Import dock and click Reimport" % path)

func execute(_ctx : LoomData.EvaluationContext):
	var path : String = settings.table_path.strip_edges()
	if path == "":
		set_output(0, LoomData.Data.new())
		return
	if not FileAccess.file_exists(path):
		setError(missing_table_message(path, Engine.is_editor_hint()))
		return
	if Engine.is_editor_hint():
		_warn_translation_import_once(path)
	var text := FileAccess.get_file_as_string(path)
	var rows := _parse_delimited_text(text, _delimiter())
	if rows.is_empty():
		set_output(0, LoomData.Data.new())
		return

	var headers : Array[String] = []
	var start_row := 0
	if settings.first_row_is_header:
		for h in rows[0]:
			headers.append(String(h))
		start_row = 1
	else:
		var width := 0
		for row in rows:
			width = maxi(width, row.size())
		for i in range(width):
			headers.append("column_%d" % i)
	headers = _make_unique_headers(headers)

	var row_count = max(0, rows.size() - start_row)
	var columns : Array = []
	columns.resize(headers.size())
	for i in range(headers.size()):
		var col : Array[String] = []
		col.resize(row_count)
		columns[i] = col

	for r in range(row_count):
		var row : Array = rows[start_row + r]
		for c in range(headers.size()):
			columns[c][r] = String(row[c]) if c < row.size() else ""

	var out := LoomData.Data.new()
	for c in range(headers.size()):
		_register_column(out, headers[c], columns[c])

	if settings.add_row_index and settings.row_index_attribute.strip_edges() != "":
		var idxs := PackedInt32Array()
		idxs.resize(row_count)
		for i in range(row_count):
			idxs[i] = i
		out.registerStream(settings.row_index_attribute, idxs, LoomData.DataType.Int)
	if settings.add_source_path and settings.source_path_attribute.strip_edges() != "":
		var paths := PackedStringArray()
		paths.resize(row_count)
		for i in range(row_count):
			paths[i] = path
		out.registerStream(settings.source_path_attribute, paths, LoomData.DataType.String)

	set_output(0, out)
