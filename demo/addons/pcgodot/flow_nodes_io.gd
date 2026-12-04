extends Node
class_name LoomNodeIO

## Graph persistence and evaluation entry points.
##
## Three areas live here: turning the dock's nodes, links and frames into the
## saved graph dictionary and back (the same dictionary, as JSON, is the
## clipboard format); the per-instance overrides and $param bindings applied to
## node settings; and the public evaluation API on top of LoomExecutor.

const LOAD_PROGRESS_CHUNK_SIZE := 8
const FAST_GRAPH_LOAD_NODE_THRESHOLD := 24

# Settings keys that are only written when non-empty, so graphs that never use the
# feature serialise exactly as before (no new key on every node).
const OMIT_WHEN_EMPTY_PROPS := { "bindings": true }

## Value of the "type" key that marks a dictionary as a saved graph / clipboard payload.
const GRAPH_DICT_TYPE := "flow_graph_nodes"

# What a frame gets when its saved entry lacks a size or a tint.
const _DEFAULT_FRAME_SIZE := Vector2(320, 200)
const _DEFAULT_FRAME_TINT := Color(1, 1, 1, 0.12)

# Prefixes of the per-parameter node templates ("input_<param>", "output_<param>").
const _DYNAMIC_TEMPLATE_PREFIXES: Array[String] = ["input_", "output_"]


# ---------------------------------------------------------------------------
# Settings <-> dictionary
# ---------------------------------------------------------------------------

## The stored properties of `resource` as a name -> value dictionary, in
## property-list order. Editor-only properties (LoomNodeAssets.discarded_props)
## are left out, and so is an empty value of a key in OMIT_WHEN_EMPTY_PROPS.
## Containers are returned by reference, not copied.
static func resource_to_dict(resource: Resource) -> Dictionary:
	var saved := {}
	if resource == null:
		return saved
	var editor_only: Dictionary = LoomNodeAssets.discarded_props
	for info in resource.get_property_list():
		if (info.usage & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var key = info.name
		if editor_only.has(key):
			continue
		var stored = resource.get(key)
		if stored is Dictionary and stored.is_empty() and OMIT_WHEN_EMPTY_PROPS.has(key):
			continue
		saved[key] = stored
	return saved

## The numbers of a "(a, b, c)" string, as written by str() for vectors and
## colours and therefore found in clipboard JSON.
static func split_floats(in_str : String) -> Array:
	var numbers := []
	for token in in_str.lstrip("(").rstrip(")").split(","):
		numbers.append(token.to_float())
	return numbers

# The float components of a saved vector/colour string when it holds at least
# `minimum` of them; an empty array otherwise.
static func _components_of(text: String, minimum: int) -> Array:
	var numbers := split_floats(text)
	return numbers if numbers.size() >= minimum else []

# Decodes a saved value into the builtin `type` (TYPE_VECTOR2, TYPE_VECTOR3 or
# TYPE_COLOR). Returns [decoded] or, when the value cannot be read as that
# type, [].
static func _decode_builtin(value, type: int) -> Array:
	var value_type := typeof(value)
	if value_type == type:
		return [value]
	var numbers := []
	if value_type == TYPE_STRING or value_type == TYPE_STRING_NAME:
		numbers = _components_of(String(value), 3 if type == TYPE_COLOR else (2 if type == TYPE_VECTOR2 else 3))
		if numbers.is_empty():
			return []
	match type:
		TYPE_VECTOR2:
			if not numbers.is_empty():
				return [Vector2(numbers[0], numbers[1])]
			if value_type == TYPE_VECTOR2I:
				return [Vector2(value)]
		TYPE_VECTOR3:
			if not numbers.is_empty():
				return [Vector3(numbers[0], numbers[1], numbers[2])]
			if value_type == TYPE_VECTOR3I:
				return [Vector3(value)]
		TYPE_COLOR:
			# A colour saved without alpha is opaque.
			if numbers.size() >= 4:
				return [Color(numbers[0], numbers[1], numbers[2], numbers[3])]
			if numbers.size() == 3:
				return [Color(numbers[0], numbers[1], numbers[2])]
	return []

static func _decode_or(value, type: int, fallback):
	var decoded := _decode_builtin(value, type)
	if decoded.is_empty():
		push_warning("PCGODOT: cannot read %s as a %s; using %s." % [var_to_str(value), type_string(type), str(fallback)])
		return fallback
	return decoded[0]

## A saved colour (a Color, or its "(r, g, b, a)" clipboard string) as a Color.
## Anything else warns and yields opaque white.
static func _parse_color(value) -> Color:
	if value is Color:
		return value
	return _decode_or(value, TYPE_COLOR, Color.WHITE)

## A saved position or size (a Vector2, or its "(x, y)" clipboard string) as a
## Vector2. A missing value (null) is the origin; anything else warns and
## yields the origin too.
static func _parse_vector2(value) -> Vector2:
	if value is Vector2:
		return value
	if value == null:
		return Vector2.ZERO
	return _decode_or(value, TYPE_VECTOR2, Vector2.ZERO)

static func _parse_vector3(value) -> Vector3:
	if value is Vector3:
		return value
	return _decode_or(value, TYPE_VECTOR3, Vector3.ZERO)

# Items for a typed array of vectors or colours, with clipboard strings decoded
# to the element type. Returns `items` itself when there is nothing to decode.
static func _decode_typed_items(items: Array, element_type: int) -> Array:
	if element_type != TYPE_VECTOR2 and element_type != TYPE_VECTOR3 and element_type != TYPE_COLOR:
		return items
	var has_text := false
	for item in items:
		if item is String:
			has_text = true
			break
	if not has_text:
		return items
	var decoded_items := []
	for item in items:
		var decoded := _decode_builtin(item, element_type)
		# An unreadable entry is passed on as is: the typed array rejects it loudly.
		decoded_items.append(item if decoded.is_empty() else decoded[0])
	return decoded_items

# How one saved value reaches property `info` of `resource`:
# [property, value, is_typed_array], or [] when the value is unusable and the
# property keeps what it has. A typed array entry means "clear the property's
# own array and append these items", which keeps the array's element type.
static func _plan_assignment(resource: Resource, info: Dictionary, value) -> Array:
	var type: int = info.type
	if type == TYPE_COLOR or type == TYPE_VECTOR2 or type == TYPE_VECTOR3:
		if type == TYPE_VECTOR2 and value == null:
			return [info.name, Vector2.ZERO, false]
		var decoded := _decode_builtin(value, type)
		if decoded.is_empty():
			push_warning("PCGODOT: saved value %s of setting '%s' is not a %s; keeping the current value." % [var_to_str(value), info.name, type_string(type)])
			return []
		return [info.name, decoded[0], false]
	if type == TYPE_ARRAY and value is Array:
		var own_array = resource.get(info.name)
		if own_array != null and own_array.is_typed():
			return [info.name, _decode_typed_items(value, own_array.get_typed_builtin()), true]
	return [info.name, value, false]

## Writes the saved values in `data` (as produced by resource_to_dict, possibly
## after a JSON round trip) into the properties of `resource` that have the
## same name. Vector and colour strings are decoded; typed arrays are refilled
## in place so they keep their element type. Keys without a matching property
## are ignored, and so are editor-only properties.
static func dict_to_resource(data: Dictionary, resource: Resource) -> void:
	if resource == null or data.is_empty():
		return
	var editor_only: Dictionary = LoomNodeAssets.discarded_props
	for info in resource.get_property_list():
		var key = info.name
		if not data.has(key) or editor_only.has(key):
			continue
		var step := _plan_assignment(resource, info, data[key])
		if step.is_empty():
			continue
		if step[2]:
			var own_array: Array = resource.get(key)
			# Refilling an array from itself would only empty it.
			if is_same(own_array, step[1]):
				continue
			own_array.clear()
			for item in step[1]:
				own_array.append(item)
		else:
			resource.set(key, step[1])

## The writes dict_to_resource(data, resource) makes, as a list to replay on
## fresh instances of the same settings class (LoomCompiledGraph): one
## [property, value, is_typed_array] per saved property, in property-list order,
## with Color / Vector2 / Vector3 strings already parsed. A typed array entry
## means "clear the instance's own typed array and append these items".
static func settings_assignments(data: Dictionary, resource: Resource) -> Array:
	var assignments := []
	if resource == null or data.is_empty():
		return assignments
	var editor_only: Dictionary = LoomNodeAssets.discarded_props
	for info in resource.get_property_list():
		if not data.has(info.name) or editor_only.has(info.name):
			continue
		var step := _plan_assignment(resource, info, data[info.name])
		if not step.is_empty():
			assignments.append(step)
	return assignments

static func _stabilize_missing_seed(settings_res: Resource, node_name: String, template: String, serialized_settings: Dictionary) -> void:
	if settings_res == null:
		return
	if not ("random_seed" in settings_res):
		return
	if serialized_settings.has("random_seed"):
		return
	# Legacy graph entries may miss random_seed. Use a deterministic fallback per node
	# so repeated evaluate_graph calls (analyze/debug) remain stable.
	var seed_hash := hash("%s::%s" % [template, node_name])
	var stable_seed := int(seed_hash & 0x7fffffff)
	if stable_seed == 0:
		stable_seed = 1
	settings_res.set("random_seed", stable_seed)


# ---------------------------------------------------------------------------
# Node templates of graph parameters
# ---------------------------------------------------------------------------

static func _settings_name(settings) -> String:
	if settings == null:
		return ""
	if settings is Dictionary:
		return str(settings.get("name", ""))
	if settings is Object and "name" in settings:
		return str(settings.name)
	return ""

# An input/output parameter node is saved under the template of the parameter
# its settings name ("input_<name>"), whatever template it was created from.
static func _canonical_dynamic_node_template(node_template: String, settings) -> String:
	var param_name := _settings_name(settings)
	if param_name.is_empty():
		return node_template
	for prefix in _DYNAMIC_TEMPLATE_PREFIXES:
		if node_template.begins_with(prefix):
			return prefix + param_name
	return node_template

static func _serialized_node_template(node) -> String:
	return _canonical_dynamic_node_template(str(node.node_template), node.settings)

static func _template_for_load(in_node: Dictionary, editor: Control) -> String:
	var node_template := str(in_node.get("template", ""))
	var canonical_template := _canonical_dynamic_node_template(
		node_template,
		in_node.get("settings", {})
	)
	if editor.has_method("ensureNodeTypeRegistered"):
		editor.ensureNodeTypeRegistered(canonical_template)
	return canonical_template

static func _normalize_loaded_node_template(node, editor: Control) -> void:
	if node == null:
		return
	if editor.has_method("normalizeDynamicNodeTemplate"):
		editor.normalizeDynamicNodeTemplate(node)


# ---------------------------------------------------------------------------
# Dock -> dictionary (save, copy, undo snapshots)
# ---------------------------------------------------------------------------

# Top-left corner of `elements` in unscaled graph coordinates, or null when
# there are none.
static func _top_left_of(elements, ui_scale):
	var corner = null
	for element in elements:
		var pos: Vector2 = element.position_offset / ui_scale
		corner = pos if corner == null else Vector2(minf(corner.x, pos.x), minf(corner.y, pos.y))
	return corner

# The node's parameter-port table with every "connected" flag brought up to
# date from the editor's link bookkeeping. A copy: the node's own table is
# left alone.
static func _args_ports_snapshot(node, editor: Control) -> Dictionary:
	var ports: Dictionary = node.args_ports_by_name.duplicate(true)
	for arg_name in ports:
		var entry = ports[arg_name]
		entry.connected = editor.is_node_port_connected(node.name, entry.port)
	return ports

## Widget meta: saved settings keys the node's settings class does not declare
## (a graph saved by a newer PCGODOT, a custom node that lost a property),
## name -> saved value. Kept from load to save so they are not lost.
const UNKNOWN_SETTINGS_META := &"loom_unknown_settings"

static var _warned_unknown_settings : Dictionary = {}

# The saved entry a missing-template placeholder keeps, or null for real nodes.
static func _missing_node_entry(node):
	var element = node.get("element") if node is Object else null
	if element is Object and "missing_entry" in element:
		return element.missing_entry
	return null

# `saved` plus the node's unknown settings keys (UNKNOWN_SETTINGS_META) it does
# not already hold.
static func _with_unknown_settings(saved: Dictionary, node) -> Dictionary:
	if not (node is Object) or not node.has_meta(UNKNOWN_SETTINGS_META):
		return saved
	var unknown = node.get_meta(UNKNOWN_SETTINGS_META)
	if unknown is Dictionary:
		for key in unknown:
			if not saved.has(key):
				saved[key] = unknown[key]
	return saved

# The keys of `saved_settings` that `settings` has no property for.
static func _unknown_settings(saved_settings: Dictionary, settings: Resource) -> Dictionary:
	var unknown := {}
	if settings == null or saved_settings.is_empty():
		return unknown
	var known := {}
	for info in settings.get_property_list():
		known[info.name] = true
	for key in saved_settings:
		if not known.has(str(key)):
			unknown[key] = saved_settings[key]
	return unknown

# The format version to stamp on saved data: CURRENT_VERSION, or the version of
# the graph being edited when a newer PCGODOT saved it (never lowered, so the
# newer version still knows what it reads).
static func _saved_format_version(editor) -> int:
	var version := LoomGraphMigrations.CURRENT_VERSION
	var graph = editor.get("current_resource") if editor is Object else null
	if graph is LoomGraphResource and graph.data is Dictionary and not graph.data.is_empty():
		version = maxi(version, LoomGraphMigrations.get_version(graph.data))
	return version

## The saved form of `nodes` and `frames` of the dock `editor`: the `data`
## dictionary of a LoomGraphResource and, as JSON, the clipboard payload.
## Positions are relative to the top-left node ("min_pos", in unscaled graph
## coordinates; the top-left frame when there are no nodes, null when there is
## nothing). Only links between two of the given nodes are included.
static func nodes_as_dict( nodes, frames, editor : Control ):
	var ui_scale = editor.ui_scale
	var gedit: GraphEdit = editor.gedit
	var origin = _top_left_of(nodes, ui_scale)

	var included := {}
	var saved_nodes := []
	for node in nodes:
		included[node.name] = true
		var position: Vector2 = ( node.position_offset / ui_scale ) - origin
		var raw_entry = _missing_node_entry(node)
		if raw_entry != null:
			# A node whose template is missing is written back exactly as it was
			# loaded; only where it is and what it is called can change.
			var kept: Dictionary = raw_entry.duplicate(true)
			kept["position"] = position
			kept["name"] = node.name
			saved_nodes.append(kept)
			continue
		saved_nodes.append({
			"position" : position,
			"name" : node.name,
			"template" : _serialized_node_template(node),
			"show_disconnected_inputs" : node.show_disconnected_inputs,
			"args_port" : _args_ports_snapshot(node, editor),
			"settings" : _with_unknown_settings(resource_to_dict( node.settings ), node),
		})

	var saved_links := []
	if not included.is_empty():
		for link in gedit.connections:
			if included.has(link.from_node) and included.has(link.to_node):
				saved_links.append(link)

	# Frames on their own (nothing else selected, or a graph of notes only)
	# are placed relative to the top-left frame.
	var frame_origin = origin if origin != null else _top_left_of(frames, ui_scale)
	var saved_frames := []
	for frame in frames:
		var attached : Array[StringName] = gedit.get_attached_nodes_of_frame(frame.name)
		saved_frames.append({
			"position" : ( frame.position_offset / ui_scale ) - frame_origin,
			"size" : frame.size,
			"name" : frame.name,
			"tint_color" : frame.tint_color,
			"title" : frame.title,
			"attached" : attached,
		})

	return {
		"type" : GRAPH_DICT_TYPE,
		"version" : _saved_format_version(editor),
		"min_pos" : frame_origin,
		"nodes" : saved_nodes,
		"links" : saved_links,
		"frames" : saved_frames,
	}


# ---------------------------------------------------------------------------
# Dictionary -> dock (load, paste, undo restore)
# ---------------------------------------------------------------------------

# Bookkeeping of one create_nodes_from_dict run.
class _LoadSession:
	extends RefCounted

	var editor: Control
	## Added to every saved position (unscaled graph coordinates).
	var offset := Vector2.ZERO
	## Widgets created so far, in saved order.
	var created: Array = []
	## Saved node name -> name the node got in the dock.
	var live_names := {}
	## Renamed set_variable names (saved -> unique), for the get_variable nodes.
	var variable_renames := {}
	## Nodes already attached to a frame during this run.
	var framed := {}
	## The widget being built and its saved entry, between the build phases.
	var pending_node = null
	var pending_entry: Dictionary = {}
	var pending_live_name := ""
	var pending_template := ""
	## The saved links of the payload (placeholders take their ports from them).
	var saved_links: Array = []


# Checks a payload and brings it to the current graph format. Returns {} (after
# reporting) when it is not a saved graph.
static func _usable_graph_dict(dict) -> Dictionary:
	if not (dict is Dictionary) or dict.get("type", null) != GRAPH_DICT_TYPE:
		push_error("Invalid dict to paste nodes from")
		return {}
	# Data of a newer PCGODOT is used as is; the graph's own load already warned
	# (migrate_resource_for_editor).
	if LoomGraphMigrations.get_version(dict) > LoomGraphMigrations.CURRENT_VERSION:
		return dict
	# Clipboard JSON (and resources loaded outside loadFromResource) may predate the
	# current graph format. No-op when already current.
	return LoomGraphMigrations.migrate(dict)

# The array stored under `key`, or an empty one (with a warning) when the key
# holds something else. A missing key is simply empty.
static func _saved_list(dict: Dictionary, key: String) -> Array:
	var value = dict.get(key, null)
	if value is Array:
		return value
	if value != null:
		push_warning("PCGODOT: graph data key '%s' should be an Array, got %s; ignored." % [key, type_string(typeof(value))])
	return []

static func _begin_load(editor: Control, paste_offset, graph: Dictionary = {}) -> _LoadSession:
	var session := _LoadSession.new()
	session.editor = editor
	session.offset = _parse_vector2(paste_offset)
	# Read quietly: the links are checked (and reported) when they are restored.
	var links = graph.get("links", null)
	if links is Array:
		session.saved_links = links
	return session

# The number of input and output ports the saved links use on node
# `saved_name`: [inputs, outputs].
static func _linked_port_counts(saved_links: Array, saved_name) -> Array:
	var ins := 0
	var outs := 0
	for link in saved_links:
		if not (link is Dictionary):
			continue
		var to_port = link.get("to_port")
		var from_port = link.get("from_port")
		if str(link.get("to_node", "")) == str(saved_name) and (to_port is int or to_port is float):
			ins = maxi(ins, int(to_port) + 1)
		if str(link.get("from_node", "")) == str(saved_name) and (from_port is int or from_port is float):
			outs = maxi(outs, int(from_port) + 1)
	return [mini(ins, 64), mini(outs, 64)]

# Phase 1 of a node: create the widget under the saved name (or a fresh name
# when that one is taken) and place it. A node whose template is missing
# becomes a placeholder that keeps its saved entry (see loom_missing_node.gd).
# Returns false, after reporting, when the entry cannot become a node.
static func _spawn_saved_node(session: _LoadSession, entry) -> bool:
	session.pending_node = null
	var raw_name = entry.get("name") if entry is Dictionary else null
	if not (raw_name is String or raw_name is StringName) or String(raw_name).is_empty():
		push_error("PCGODOT: skipped a saved node without a name: %s" % str(entry).left(120))
		return false
	var editor := session.editor
	var saved_name = raw_name
	var template := _template_for_load(entry, editor)
	if session.live_names.has(saved_name):
		push_warning("PCGODOT: the graph has more than one node named '%s'; links use the first one" % saved_name)
	var live_name = saved_name
	if editor.gedit_nodes_by_name.has(saved_name):
		live_name = editor.getNewName(template)
	var node = null
	var known: bool = not ("node_types" in editor) or editor.node_types.has(template)
	if known:
		# Built without its ports: they are built once, in phase 3, from the saved settings.
		node = editor.addNodeFromTemplate(template, live_name, null, false)
	elif "_nodes" in editor and editor._nodes != null:
		var ports := _linked_port_counts(session.saved_links, saved_name)
		node = editor._nodes.build_placeholder(template, live_name, entry, ports[0], ports[1])
		if node:
			push_error("PCGODOT: node '%s' uses node template '%s', which was not found. It is kept as a placeholder (its settings and wires are saved unchanged) and does not run; install or register the addon that provides it" % [saved_name, template])
	if not node:
		push_error("PCGODOT: node '%s' (template '%s') could not be created and was skipped." % [saved_name, template])
		return false
	node.position_offset = (_parse_vector2(entry.get("position")) + session.offset) * editor.ui_scale
	node.show_disconnected_inputs = entry.get("show_disconnected_inputs", false)
	var saved_ports = entry.get("args_port", null)
	# A copy: the widget updates this table in place, and the saved entry may be
	# the resource's own data or an undo snapshot.
	node.args_ports_by_name = saved_ports.duplicate(true) if saved_ports is Dictionary else {}
	session.pending_node = node
	session.pending_entry = entry
	session.pending_live_name = String(live_name)
	session.pending_template = template
	if not session.live_names.has(saved_name):
		session.live_names[saved_name] = live_name
	return true

# Phase 2: the saved settings.
static func _restore_saved_settings(session: _LoadSession) -> void:
	var node = session.pending_node
	var entry := session.pending_entry
	var editor := session.editor
	if _missing_node_entry(node) != null:
		# A placeholder keeps the saved settings as they are (in its entry).
		return
	var saved_settings = entry.get("settings", null)
	if not (saved_settings is Dictionary):
		if saved_settings != null:
			push_warning("PCGODOT: settings of node '%s' are not a Dictionary; defaults used." % str(entry.name))
		saved_settings = {}
	dict_to_resource(saved_settings, node.settings)
	var unknown := _unknown_settings(saved_settings, node.settings)
	if not unknown.is_empty():
		node.set_meta(UNKNOWN_SETTINGS_META, unknown.duplicate(true))
		var message := "PCGODOT: node '%s' (template '%s') has saved settings this version does not know: %s. They are kept unchanged when the graph is saved but have no effect" % [str(entry.name), session.pending_template, ", ".join(PackedStringArray(unknown.keys().map(func(k): return str(k))))]
		# Undo, redo and paste rebuild nodes too: warn once per session.
		if not _warned_unknown_settings.has(message):
			_warned_unknown_settings[message] = true
			push_warning(message)
	# Same per-node fallback seed the runtime evaluator uses, so the dock
	# previews what a LoomGraphNode3D generates for graphs saved without it.
	_stabilize_missing_seed(node.settings, session.pending_live_name, session.pending_template, saved_settings)
	_normalize_loaded_node_template(node, editor)
	_ensure_unique_set_variable_name(node, editor, session.variable_renames)
	# The inspected node is a property of the session, never of the saved graph.
	node.settings.inspect_enabled = false

# Phase 3: build the ports and the settings-driven UI.
static func _finish_saved_node(session: _LoadSession) -> void:
	var node = session.pending_node
	node.initFromScript()
	node.refreshFromSettings()
	session.editor.refreshSignalsInputArgs(node)
	session.created.append(node)
	session.pending_node = null

static func _restore_saved_link(session: _LoadSession, link) -> void:
	if not (link is Dictionary) or not link.has_all(["from_node", "from_port", "to_node", "to_port"]):
		push_error("PCGODOT: skipped a saved link that is not a Dictionary with from_node, from_port, to_node and to_port: %s" % str(link).left(120))
		return
	var ports_ok: bool = (link.from_port is int or link.from_port is float) and (link.to_port is int or link.to_port is float)
	var names_ok: bool = (link.from_node is String or link.from_node is StringName) and (link.to_node is String or link.to_node is StringName)
	if not ports_ok or not names_ok:
		push_error("PCGODOT: skipped a saved link with node names or ports of the wrong type: %s" % str(link).left(120))
		return
	var from_name = session.live_names.get(link.from_node, null)
	var to_name = session.live_names.get(link.to_node, null)
	if from_name == null or to_name == null:
		push_warning("PCGODOT: skipped a saved link to node '%s', which the graph does not have" % (link.from_node if from_name == null else link.to_node))
		return
	session.editor.connect_nodes(from_name, int(link.from_port), to_name, int(link.to_port))

static func _restore_saved_frame(session: _LoadSession, entry) -> void:
	if not (entry is Dictionary):
		push_error("PCGODOT: skipped a saved frame that is not a Dictionary: %s" % str(entry).left(120))
		return
	var editor := session.editor
	var frame := GraphFrame.new()
	if entry.has("name"):
		frame.name = entry.name
	frame.title = str(entry.get("title", ""))
	frame.position_offset = (_parse_vector2(entry.get("position")) + session.offset) * editor.ui_scale
	frame.size = _parse_vector2(entry.get("size", _DEFAULT_FRAME_SIZE))
	frame.tint_color = _parse_color(entry.get("tint_color", _DEFAULT_FRAME_TINT))
	frame.tint_color_enabled = true
	editor.gedit.add_child(frame)
	var members = entry.get("attached", null)
	if members is Array:
		for saved_name in members:
			_attach_graph_node_to_frame_if_available(editor, session.live_names.get(saved_name, null), frame.name, session.framed)

static func _end_load(session: _LoadSession) -> Array:
	var editor := session.editor
	if editor.has_method("refreshVariableNodes"):
		editor.refreshVariableNodes()
	if editor.has_method("repair_graph_integrity"):
		editor.repair_graph_integrity()
	return session.created

static func _ensure_unique_set_variable_name(node, editor: Control, variable_name_remaps: Dictionary) -> void:
	if node == null or node.node_template != "set_variable" or node.settings == null or not ("variable_name" in node.settings):
		return
	var original_name := String(node.settings.variable_name).strip_edges()
	if not editor.has_method("ensureSetVariableNameUnique"):
		return
	var unique_name := String(editor.ensureSetVariableNameUnique(node, false))
	if not original_name.is_empty() and unique_name != original_name:
		variable_name_remaps[original_name] = unique_name

static func _remap_get_variable_names(nodes: Array, variable_name_remaps: Dictionary) -> void:
	if variable_name_remaps.is_empty():
		return
	for node in nodes:
		if node == null or node.node_template != "get_variable" or node.settings == null or not ("variable_name" in node.settings):
			continue
		var variable_name := String(node.settings.variable_name).strip_edges()
		if not variable_name_remaps.has(variable_name):
			continue
		node.settings.variable_name = variable_name_remaps[variable_name]
		node.refreshFromSettings()

## Adds the nodes, links and frames of a saved graph dictionary to the dock
## `editor`, `paste_offset` (unscaled graph coordinates, default the origin)
## away from their saved positions. A node whose name is taken gets a new one;
## links and frame membership follow the rename. An entry that cannot be
## restored (unknown node type, missing keys) is reported and skipped; the rest
## still loads. Returns the created node widgets, in saved order.
static func create_nodes_from_dict( dict, editor : Control, paste_offset = null):
	var graph := _usable_graph_dict(dict)
	if graph.is_empty():
		return []
	var session := _begin_load(editor, paste_offset, graph)
	for entry in _saved_list(graph, "nodes"):
		if _spawn_saved_node(session, entry):
			_restore_saved_settings(session)
			_finish_saved_node(session)
	_remap_get_variable_names(session.created, session.variable_renames)
	for link in _saved_list(graph, "links"):
		_restore_saved_link(session, link)
	for entry in _saved_list(graph, "frames"):
		_restore_saved_frame(session, entry)
	return _end_load(session)

## create_nodes_from_dict() for big graphs: the same result, built across
## frames, with `progress_callback(message: String, percent: float)` awaited
## as it advances from `start_progress` to `end_progress`. Graphs of up to
## FAST_GRAPH_LOAD_NODE_THRESHOLD nodes are built in one go without callbacks.
static func create_nodes_from_dict_with_progress(dict, editor: Control, paste_offset = null, progress_callback: Callable = Callable(), start_progress := 45.0, end_progress := 92.0) -> Array:
	var graph := _usable_graph_dict(dict)
	if graph.is_empty():
		return []
	var saved_nodes := _saved_list(graph, "nodes")
	if saved_nodes.size() <= FAST_GRAPH_LOAD_NODE_THRESHOLD:
		return create_nodes_from_dict(graph, editor, paste_offset)
	var saved_links := _saved_list(graph, "links")
	var saved_frames := _saved_list(graph, "frames")

	# Four steps per node (announce, create, settings, ports), one per link and frame.
	var total := maxi(saved_nodes.size() * 4 + saved_links.size() + saved_frames.size(), 1)
	var done := 0
	var session := _begin_load(editor, paste_offset, graph)

	for entry in saved_nodes:
		for phase in 4:
			match phase:
				1:
					if not _spawn_saved_node(session, entry):
						# Account for the phases this entry will not go through.
						done += 3
						break
				2:
					_restore_saved_settings(session)
				3:
					_finish_saved_node(session)
			done += 1
			if _should_report_load_progress(done, total):
				await _report_load_progress(progress_callback, "Building Graph...", done, total, start_progress, end_progress)

	_remap_get_variable_names(session.created, session.variable_renames)

	for link in saved_links:
		_restore_saved_link(session, link)
		done += 1
		if _should_report_load_progress(done, total):
			await _report_load_progress(progress_callback, "Connecting Nodes...", done, total, start_progress, end_progress)

	for entry in saved_frames:
		_restore_saved_frame(session, entry)
		done += 1
		if _should_report_load_progress(done, total):
			await _report_load_progress(progress_callback, "Restoring Frames...", done, total, start_progress, end_progress)

	return _end_load(session)

static func _can_attach_graph_node(editor: Control, node_name: StringName) -> bool:
	if String(node_name).is_empty():
		return false
	if editor.has_method("_has_graph_node"):
		return editor._has_graph_node(node_name)
	var gedit: GraphEdit = editor.gedit
	if gedit == null:
		return false
	var node: GraphNode = gedit.get_node_or_null(NodePath(node_name)) as GraphNode
	return node != null and is_instance_valid(node) and node.get_parent() == gedit

static func _attach_graph_node_to_frame_if_available(
	editor: Control,
	node_name,
	frame_name: StringName,
	attached_names: Dictionary
) -> bool:
	if node_name == null:
		return false
	var attach_name := StringName(node_name)
	if attached_names.has(attach_name):
		return false
	if editor.has_method("_attach_graph_node_to_frame_if_available"):
		return editor._attach_graph_node_to_frame_if_available(attach_name, frame_name, attached_names)
	if not _can_attach_graph_node(editor, attach_name):
		return false
	var frame: GraphFrame = editor.gedit.get_node_or_null(NodePath(frame_name)) as GraphFrame
	if frame == null or frame.get_parent() != editor.gedit:
		return false
	if editor.gedit.get_element_frame(attach_name) != null:
		return false
	editor.gedit.attach_graph_element_to_frame(attach_name, frame_name)
	attached_names[attach_name] = true
	return true


# ---------------------------------------------------------------------------
# Clipboard
# ---------------------------------------------------------------------------

# Adds the payload's nodes at `at_graph_coords` (default: under the mouse) and
# makes them the selection. Returns the new node widgets.
static func _paste_nodes_from_dict( dict, editor : Control, at_graph_coords = null):
	if not (dict is Dictionary):
		return []
	var target: Vector2
	if at_graph_coords is Vector2:
		target = at_graph_coords
	else:
		target = editor.localToGraphCoords(editor.get_local_mouse_position())
	var pasted: Array = create_nodes_from_dict(dict, editor, target)
	for node in editor.getSelectedNodes():
		node.selected = false
	for node in pasted:
		node.selected = true
	return pasted

## Puts the selected nodes and frames on the system clipboard as JSON.
static func copySelectionToClipboard( editor : Control ):
	var payload = nodes_as_dict(editor.getSelectedNodes(), editor.getSelectedFrames(), editor)
	DisplayServer.clipboard_set(JSON.stringify(payload, "\t"))

## Pastes the clipboard's nodes under the mouse. Clipboard text that is not
## JSON is ignored. Returns true when a graph payload was pasted (the caller
## records the undo step).
static func pasteNodeFromClipboard( editor : Control ) -> bool:
	return pasteNodesFromText(editor, DisplayServer.clipboard_get())

## Pastes the graph payload [param text] (clipboard JSON) under the mouse.
## Returns true when it was a graph payload; other text is ignored.
static func pasteNodesFromText( editor : Control, text : String ) -> bool:
	if text.strip_edges().is_empty():
		return false
	# JSON.parse_string() logs an engine error for ordinary, non-graph clipboard text.
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return false
	if not (parser.data is Dictionary) or parser.data.get("type", null) != GRAPH_DICT_TYPE:
		return false
	_paste_nodes_from_dict(parser.data, editor)
	return true

## Copies the selected nodes and frames next to the mouse, without touching
## the clipboard. Returns false when nothing is selected.
static func duplicateSelecteddNodes( editor : Control ) -> bool:
	var nodes: Array = editor.getSelectedNodes()
	var frames: Array = editor.getSelectedFrames()
	if nodes.is_empty() and frames.is_empty():
		return false
	_paste_nodes_from_dict(nodes_as_dict(nodes, frames, editor), editor)
	return true


# ---------------------------------------------------------------------------
# Graph resource <-> dock
# ---------------------------------------------------------------------------

## Writes the dock's graph, view and name counter into its current resource.
static func saveToResource( editor : Control ):
	var target = editor.current_resource
	if target == null:
		return
	var gedit: GraphEdit = editor.gedit
	var nodes := []
	var frames := []
	for child in gedit.get_children():
		if child is GraphNode:
			nodes.append(child)
		elif child is GraphFrame and not child.has_meta("flow_retired"):
			frames.append(child)
	target.data = nodes_as_dict(nodes, frames, editor)
	target.view_zoom = gedit.zoom
	target.view_offset = gedit.scroll_offset
	target.new_name_counter = editor.new_name_counter

## Editor load: upgrades an old graph resource in memory to the current format and,
## when a migration changed its nodes, marks it dirty so the next save writes them.
## An upgrade that only bumps the version stamp leaves the graph unmodified: the
## stamp is written with the next real save (nodes_as_dict always writes the
## current version), and a freshly opened tab must not show as modified. Returns
## true when the resource data changed.
static func migrate_resource_for_editor(editor: Control, resource: LoomGraphResource) -> bool:
	if resource == null or resource.data.is_empty():
		return false
	var migrated: Dictionary = LoomGraphMigrations.migrate(resource.data, LoomCompiledGraph.graph_label_of(resource))
	if is_same(migrated, resource.data):
		return false
	var content_changed := not _same_except_version(migrated, resource.data)
	resource.data = migrated
	if content_changed and editor != null and editor.has_method("queueSave"):
		editor.queueSave()
	return true

static func _same_except_version(a: Dictionary, b: Dictionary) -> bool:
	var a_rest := a.duplicate()
	var b_rest := b.duplicate()
	a_rest.erase("version")
	b_rest.erase("version")
	return a_rest == b_rest

# The input_* / output_* node types of the graph's parameters must exist
# before its nodes are created.
static func _register_parameter_node_types(editor: Control, resource) -> void:
	for param in resource.in_params:
		editor.registerInputNodeType(param)
	if "out_params" in resource:
		for param in resource.out_params:
			editor.registerOutputNodeType(param)

static func _has_graph_data(resource) -> bool:
	return resource.data is Dictionary and not resource.data.is_empty()

# The saved view and name counter, and a clean inspector: the last step of a load.
static func _restore_view_state(editor: Control, resource) -> void:
	editor.gedit.zoom = resource.view_zoom
	editor.gedit.scroll_offset = resource.view_offset
	editor.new_name_counter = resource.new_name_counter
	editor.data_inspector.setNode(null)
	if editor.has_method("repair_graph_integrity"):
		editor.repair_graph_integrity()

## Fills the (empty) dock from its current resource: migrates old data,
## registers the parameter node types, builds the graph and restores the view.
static func loadFromResource( editor : Control ):
	var source = editor.current_resource
	if source == null:
		return
	migrate_resource_for_editor(editor, source)
	_register_parameter_node_types(editor, source)
	if _has_graph_data(source):
		create_nodes_from_dict(source.data, editor, _parse_vector2(source.data.get("min_pos")))
	_restore_view_state(editor, source)

## loadFromResource() with progress reporting for big graphs; see
## create_nodes_from_dict_with_progress(). Small graphs load in one go.
static func loadFromResourceWithProgress(editor: Control, progress_callback: Callable = Callable()) -> void:
	var source = editor.current_resource
	if source == null:
		return
	if editor.has_method("_should_use_fast_graph_load") and editor._should_use_fast_graph_load(source):
		loadFromResource(editor)
		return
	migrate_resource_for_editor(editor, source)

	await _call_load_progress(progress_callback, "Registering Parameters...", 45.0)
	_register_parameter_node_types(editor, source)
	if _has_graph_data(source):
		await create_nodes_from_dict_with_progress(source.data, editor, _parse_vector2(source.data.get("min_pos")), progress_callback, 48.0, 90.0)

	await _call_load_progress(progress_callback, "Restoring View...", 92.0)
	_restore_view_state(editor, source)

static func _should_report_load_progress(completed_steps: int, total_steps: int) -> bool:
	if completed_steps == total_steps:
		return true
	if total_steps <= FAST_GRAPH_LOAD_NODE_THRESHOLD * 4:
		return false
	var chunk := maxi(total_steps / 20, LOAD_PROGRESS_CHUNK_SIZE)
	return completed_steps % chunk == 0

static func _report_load_progress(progress_callback: Callable, message: String, completed_steps: int, total_steps: int, start_progress: float, end_progress: float) -> void:
	var ratio := float(completed_steps) / float(maxi(total_steps, 1))
	await _call_load_progress(progress_callback, message, lerpf(start_progress, end_progress, ratio))

static func _call_load_progress(progress_callback: Callable, message: String, value: float) -> void:
	if progress_callback.is_valid():
		await progress_callback.call(message, value)

static func _node_variable_name(node) -> String:
	return LoomVariableEval.variable_name_from_node(node)

static func _inherit_flow_variables(target_ctx: LoomData.EvaluationContext, parent_ctx: LoomData.EvaluationContext) -> void:
	target_ctx.variables.clear()
	if parent_ctx == null:
		return
	for var_name in parent_ctx.variables.keys():
		target_ctx.variables[var_name] = parent_ctx.variables[var_name]


static func _publish_flow_variables(child_ctx: LoomData.EvaluationContext, parent_ctx: LoomData.EvaluationContext) -> void:
	if parent_ctx == null:
		return
	for var_name in child_ctx.variables.keys():
		parent_ctx.variables[var_name] = child_ctx.variables[var_name]
	LoomVariableEval._mirror_variables_to_runtime(parent_ctx)


static func _publish_runtime_params(child_ctx: LoomData.EvaluationContext, parent_ctx: LoomData.EvaluationContext, local_params: Dictionary) -> void:
	if parent_ctx == null:
		return
	for key in child_ctx.runtime_params.keys():
		var runtime_key := str(key)
		if _is_local_runtime_param(runtime_key) or local_params.has(runtime_key):
			continue
		parent_ctx.runtime_params[runtime_key] = child_ctx.runtime_params[key]


static func _is_local_runtime_param(runtime_key: String) -> bool:
	return runtime_key in [
		"__eval_depth",
		"debug_enabled",
		"flow_analyze_node",
		"flow_suppress_preview_side_effects",
		"flow_suppress_seed_advance",
		# Mirrored from ctx.seed per evaluation; a loop iteration's derived seed
		# must never leak into the parent context.
		"seed",
	]


static func _is_topo_final_root(node: LoomNodeBase) -> bool:
	if node.node_template == "output" or node.node_template.begins_with("output_"):
		return true
	if node.settings.inspect_enabled or node.settings.debug_enabled:
		return true
	if not node.getMeta().get("is_final", false):
		return false
	# Subgraph nodes with downstream consumers are reached through those consumers.
	# A terminal subgraph is itself the execution root for graphs that intentionally
	# end at subgraph side effects instead of output nodes.
	if node.node_template == "subgraph":
		for conn in node.deps:
			if not conn.get("virtual_variable", false):
				return node.dependants.is_empty()
	return true


static func _needs_input_order_stabilization(node: LoomNodeBase) -> bool:
	if node.node_template == "subgraph":
		return true
	# Final nodes that also consume other nodes' outputs can be scheduled too early
	# when multiple finals are merged; only adjust nodes that still have in-graph wires.
	if node.getMeta().get("is_final", false):
		for conn in node.deps:
			if not conn.get("virtual_variable", false):
				return true
	return false


static func _stabilize_consumer_input_order(ordered_nodes: Array) -> void:
	var index_by_name: Dictionary = {}
	for index in range(ordered_nodes.size()):
		index_by_name[ordered_nodes[index].name] = index
	var changed := true
	while changed:
		changed = false
		for node in ordered_nodes:
			if not _needs_input_order_stabilization(node):
				continue
			var node_index: int = int(index_by_name.get(node.name, -1))
			if node_index < 0:
				continue
			for conn in node.deps:
				if conn.get("virtual_variable", false):
					continue
				var src_index: int = int(index_by_name.get(conn.from_node, -1))
				if src_index < 0 or src_index < node_index:
					continue
				ordered_nodes.remove_at(node_index)
				ordered_nodes.insert(src_index + 1, node)
				for reorder_index in range(ordered_nodes.size()):
					index_by_name[ordered_nodes[reorder_index].name] = reorder_index
				changed = true
				break
			if changed:
				break


static func _stabilize_variable_execution_order(ordered_nodes: Array) -> void:
	var index_by_name: Dictionary = {}
	for index in range(ordered_nodes.size()):
		index_by_name[ordered_nodes[index].name] = index
	var changed := true
	while changed:
		changed = false
		for node in ordered_nodes:
			if node.node_template != "get_variable":
				continue
			for conn in node.deps:
				if not conn.get("virtual_variable", false):
					continue
				var set_index: int = int(index_by_name.get(conn.from_node, -1))
				var get_index: int = int(index_by_name.get(node.name, -1))
				if set_index < 0 or get_index < 0 or set_index < get_index:
					continue
				ordered_nodes.remove_at(get_index)
				ordered_nodes.insert(set_index, node)
				for reorder_index in range(ordered_nodes.size()):
					index_by_name[ordered_nodes[reorder_index].name] = reorder_index
				changed = true
				break
			if changed:
				break


static func _add_virtual_variable_dependencies(node_list: Array) -> void:
	var set_nodes_by_name := {}
	for node in node_list:
		if node.node_template != "set_variable":
			continue
		var variable_name := _node_variable_name(node)
		if variable_name.is_empty():
			continue
		if not set_nodes_by_name.has(variable_name):
			set_nodes_by_name[variable_name] = []
		set_nodes_by_name[variable_name].append(node)

	for node in node_list:
		if node.node_template != "get_variable":
			continue
		var variable_name := _node_variable_name(node)
		if variable_name.is_empty() or not set_nodes_by_name.has(variable_name):
			continue
		var set_nodes : Array = set_nodes_by_name[variable_name].duplicate()
		set_nodes.reverse()
		for set_node in set_nodes:
			var conn = {
				"from_node": set_node.name,
				"from_port": 0,
				"to_node": node.name,
				"to_port": -1,
				"virtual_variable": true,
			}
			set_node.dependants.append(conn)
			node.deps.append(conn)


## Shared execution order for evaluate_graph() and the editor's evalGraph():
## every enabled root (outputs, inspected/debugged nodes, final nodes) preceded
## by everything it depends on, depth first in `node_list` order, each node once.
## A dependency cycle is reported and cut where it closes.
## node_list entries must already have physical deps; call _add_virtual_variable_dependencies first when needed.
static func build_execution_order(node_list: Array, instances_by_name: Dictionary) -> Array:
	var ordered_nodes: Array = []
	var placed: Dictionary = {}
	for node in node_list:
		if node.settings != null and node.settings.disabled:
			continue
		if _is_topo_final_root(node):
			_append_with_dependencies(node, instances_by_name, placed, {}, ordered_nodes)
	_stabilize_variable_execution_order(ordered_nodes)
	_stabilize_consumer_input_order(ordered_nodes)
	return ordered_nodes


# Post-order walk behind build_execution_order(). `placed` holds the names
# already in `ordered_nodes`, `open_path` the names on the current dependency
# path (per root).
static func _append_with_dependencies(node, instances_by_name: Dictionary, placed: Dictionary, open_path: Dictionary, ordered_nodes: Array) -> void:
	var node_name = node.name
	if placed.has(node_name):
		return
	if open_path.has(node_name):
		push_warning("Circular dependency detected involving node: " + node_name)
		return
	open_path[node_name] = true
	for conn in node.deps:
		var source = instances_by_name.get(conn.from_node)
		if source:
			_append_with_dependencies(source, instances_by_name, placed, open_path, ordered_nodes)
	open_path.erase(node_name)
	placed[node_name] = true
	ordered_nodes.append(node)


# Runtime args (e.g. LoomGraphNode3D.args) may hold raw primitives instead of
# LoomData.Data. Wrap supported primitives into a single-entry Data whose
# stream is named after the input param, so graph-input constants work at
# runtime. Falsy primitives (0, 0.0, "") are valid values — hence the explicit
# null/type checks instead of truthiness.
#
# Supported raw values: bool, int, float, String, Vector2 (and Vector2i),
# Vector3, Vector4, Quaternion, Color, Transform3D and Resources. The stream
# type comes from the value (LoomNodeBase.getFlowDataTypeFromObject). When the
# caller knows the graph parameter's type (`param_type`) and the value feeds it
# as is (LoomNodeBase.valueMatchesFlowDataType: an int for an Int64 parameter, a
# float for a Double one, a Vector4 for a Quaternion one), the parameter's type
# is used instead. An int fed into a Float parameter still arrives as Int.
static func _coerce_input_data(val, input_name: String, param_type: int = LoomData.DataType.Invalid):
	if val == null:
		return null
	if val is LoomData.Data:
		return val
	var data_type = LoomNodeBase.getFlowDataTypeFromObject(val)
	if data_type == LoomData.DataType.Invalid:
		push_warning("evaluate_graph: input '%s' got unsupported runtime value of type %s — expected LoomData.Data or bool/int/float/String/Vector2/Vector3/Vector4/Quaternion/Color/Transform3D/Resource" % [input_name, type_string(typeof(val))])
		return null
	if param_type != LoomData.DataType.Invalid and param_type != data_type and LoomNodeBase.valueMatchesFlowDataType(val, param_type):
		data_type = param_type
	# An input named like a canonical attribute (density, seed, ...) takes that
	# attribute's numeric type, so `{"density": 1}` still registers as Float.
	data_type = LoomData.canonical_numeric_type(input_name, data_type)
	var data = load("res://addons/pcgodot/flow_data.gd").Data.new()
	var container = data.addStream(input_name, data_type)
	if container == null:
		push_warning("evaluate_graph: could not wrap runtime input '%s' (data_type %d)" % [input_name, data_type])
		return null
	container.resize(1)
	# Use the typed writer rather than `container[0] = val`: primitive streams are
	# backed by Packed*Array (PackedByteArray for Bool, PackedInt32Array for Int,
	# PackedStringArray for String, ...). Direct subscript assignment of a raw
	# bool/int/String into the wrong packed type crashes or silently coerces the
	# runtime feed — the original primitive-graph-input bug. writeValue() casts to
	# the container's element type, matching the generic-input default-value path.
	LoomData.Data.writeValue(container, 0, val, data_type)
	return data

# ---------------------------------------------------------------------------
# Per-instance overrides and $param bindings (RUNTIME_API_P0 §4).
#
# Precedence for a node setting at evaluation time, highest first:
#   1. a wired parameter port (getSettingValue reads the connected input at
#      execute time, so it wins over whatever is written here)
#   2. a per-instance override  (ctx.overrides, from LoomGraphNode3D.overrides)
#   3. a $param binding         (LoomNodeSettings.bindings)
#   4. the value saved in the graph resource
# ---------------------------------------------------------------------------

## Meta key on an EvaluationContext holding the Dictionary of override keys that
## matched at least one node anywhere in the current evaluation tree.
const OVERRIDE_HITS_META := &"flow_override_hits"

## True when `settings` could be changed by apply_setting_bindings under `ctx`:
## the context carries overrides or the settings declare bindings. Cheap; lets the
## evaluators skip all binding work for graphs that use neither.
static func has_setting_bindings(settings: Resource, ctx: LoomData.EvaluationContext) -> bool:
	if settings == null:
		return false
	if ctx != null and ctx.overrides != null and not ctx.overrides.is_empty():
		return true
	if not ("bindings" in settings):
		return false
	var bindings = settings.get("bindings")
	return bindings is Dictionary and not bindings.is_empty()

## Applies the context's per-instance overrides, then the node's $param bindings,
## to `target_settings` (default: node_instance.settings). Overrides are keyed
## "<node_name>/<property>", optionally prefixed "<graph basename>:" to target one
## subgraph; a property set by an override is not rebound. A setting name may also
## address one entry of a Dictionary-typed setting as "<dict_property>/<key>"
## (e.g. binding "args/theme", override "node/args/theme"); on an Expression node a
## bare name that is an existing key of its `args` resolves to "args/<name>". Bindings resolve
## "property" -> "param" against input_data_map, then ctx.runtime_params, then
## ctx.variables (a LoomData.Data value yields its first element), then the default
## of `graph`'s declared input of that name (graph.in_params). A missing
## parameter keeps the saved value silently; a value that cannot be assigned to the
## property keeps it with a warning. Does not call refreshFromSettings.
## Returns true when at least one setting was written.
static func apply_setting_bindings(node_instance, graph: LoomGraphResource, ctx: LoomData.EvaluationContext, input_data_map: Dictionary = {}, target_settings: Resource = null) -> bool:
	node_instance = _as_element(node_instance)
	if node_instance == null or ctx == null:
		return false
	var settings: Resource = target_settings if target_settings != null else node_instance.settings
	if settings == null:
		return false
	var node_name := String(node_instance.name)
	var changed := false
	var overridden := {}

	if ctx.overrides != null and not ctx.overrides.is_empty():
		var graph_name := graph_basename(graph)
		# get_meta with a null default still errors on a missing key: check first.
		var hits = ctx.get_meta(OVERRIDE_HITS_META) if ctx.has_meta(OVERRIDE_HITS_META) else null
		for key in ctx.overrides:
			var target := _parse_override_key(str(key))
			if target.is_empty() or target.node != node_name:
				continue
			if not target.scope.is_empty() and target.scope != graph_name:
				continue
			var override_target := _resolve_setting_target(settings, target.prop)
			if override_target.is_empty():
				continue
			if hits is Dictionary:
				hits[key] = true
			if _assign_setting_target(settings, override_target, ctx.overrides[key], node_name, "override '%s'" % key):
				changed = true
				overridden[override_target.id] = true

	if "bindings" in settings:
		var bindings = settings.get("bindings")
		if bindings is Dictionary and not bindings.is_empty():
			for prop in bindings:
				var prop_name := str(prop)
				var param_name := str(bindings[prop]).strip_edges().trim_prefix("$")
				if prop_name.is_empty() or param_name.is_empty():
					continue
				var binding_target := _resolve_setting_target(settings, prop_name)
				if binding_target.is_empty():
					push_warning("Flow: node '%s' binds unknown setting '%s' to '$%s'; ignored." % [node_name, prop_name, param_name])
					continue
				if overridden.has(binding_target.id):
					continue
				var resolved := _resolve_binding_param(param_name, ctx, input_data_map, graph)
				if resolved.is_empty():
					continue
				if _assign_setting_target(settings, binding_target, resolved[0], node_name, "binding '$%s'" % param_name):
					changed = true
	return changed

## Editor evaluation path: when overrides/bindings apply to `node`, swaps a scratch
## duplicate of its settings in (the authored resource is never written, so it is
## never dirtied, saved or re-emitted as changed) and returns the authored settings
## to hand back to end_scratch_setting_bindings() after the node ran. Returns null,
## leaving the node untouched, when nothing applies.
## `node` is a LoomNodeBase element or the editor's LoomNodeWidget showing one.
static func begin_scratch_setting_bindings(node, graph: LoomGraphResource, ctx: LoomData.EvaluationContext, input_data_map: Dictionary = {}) -> Resource:
	node = _as_element(node)
	if node == null or node.settings == null or not has_setting_bindings(node.settings, ctx):
		return null
	var authored: Resource = node.settings
	var scratch: Resource = authored.duplicate()
	if not apply_setting_bindings(node, graph, ctx, input_data_map, scratch):
		return null
	node.settings = scratch
	return authored

## Restores the settings returned by begin_scratch_setting_bindings(). No-op on null.
static func end_scratch_setting_bindings(node, authored: Resource) -> void:
	node = _as_element(node)
	if node == null or authored == null or not is_instance_valid(node):
		return
	node.settings = authored

## The runtime element behind `node`: the element itself, or the element of an
## editor widget (LoomNodeWidget, a GraphNode). Null for anything else.
static func _as_element(node) -> LoomNodeBase:
	if node is GraphNode:
		node = node.get("element")
	return node as LoomNodeBase

## Name used for "<graph>:" override prefixes: the graph file's basename
## ("res://graphs/style_room_default.tres" -> "style_room_default"). Graphs without
## a file of their own (in-memory or embedded) fall back to their resource_name.
static func graph_basename(graph: Resource) -> String:
	if graph == null:
		return ""
	var path := graph.resource_path
	if path.is_empty() or path.contains("::"):
		return String(graph.resource_name)
	return path.get_file().get_basename()

static func _is_bindable_setting(settings: Resource, prop: String) -> bool:
	if prop == "bindings" or LoomNodeAssets.discarded_props.has(prop):
		return false
	return prop in settings

## Resolves a binding/override setting name to what it writes:
##   "<property>"              -> { prop, id }            a plain setting property
##   "<dict_property>/<key>"   -> { prop, key, id }       one entry of a Dictionary setting
##   "<name>" on an Expression -> { prop: "args", key, id } when <name> is an existing args key
## `id` is the canonical "<prop>" / "<prop>/<key>" form (an override on an id stops a
## binding on the same id). Returns {} when the name matches none of these.
static func _resolve_setting_target(settings: Resource, name: String) -> Dictionary:
	if name.is_empty():
		return {}
	if _is_bindable_setting(settings, name):
		return { "prop": name, "id": name }
	var slash := name.find("/")
	if slash > 0 and slash < name.length() - 1:
		var dict_prop := name.substr(0, slash)
		var key := name.substr(slash + 1)
		if _is_bindable_setting(settings, dict_prop) and settings.get(dict_prop) is Dictionary:
			return { "prop": dict_prop, "key": key, "id": name }
		return {}
	if settings is LoomExpressionNodeSettings:
		var args = settings.get("args")
		if args is Dictionary and _dict_key_matching(args, name) != null:
			return { "prop": "args", "key": name, "id": "args/" + name }
	return {}

# The key of `dict` whose string form is `key` (String or StringName keys), or null.
static func _dict_key_matching(dict: Dictionary, key: String):
	if dict.has(key):
		return key
	for k in dict:
		if str(k) == key:
			return k
	return null

# Writes `value` into the setting described by a _resolve_setting_target() result.
# A Dictionary entry is coerced to the type of the entry it replaces (any value when
# the key is new) and written into a fresh copy of the Dictionary, never in place:
# the editor's scratch settings duplicate shares its containers with the authored one.
static func _assign_setting_target(settings: Resource, target: Dictionary, value, node_name: String, source_label: String) -> bool:
	if not target.has("key"):
		return _assign_setting(settings, target.prop, value, node_name, source_label)
	var dict = settings.get(target.prop)
	if not (dict is Dictionary):
		return false
	var existing_key = _dict_key_matching(dict, target.key)
	var current = dict[existing_key] if existing_key != null else null
	var coerced := _coerce_setting_value(value, { "type": typeof(current) }, current)
	if coerced.is_empty():
		push_warning("Flow: %s cannot assign %s value %s to setting '%s' (%s) of node '%s'; keeping the saved value." % [
			source_label, type_string(typeof(value)), str(value), target.id, type_string(typeof(current)), node_name])
		return false
	var updated: Dictionary = dict.duplicate()
	updated[existing_key if existing_key != null else target.key] = coerced[0]
	settings.set(target.prop, updated)
	return true

static func _parse_override_key(key: String) -> Dictionary:
	var scope := ""
	var rest := key
	var colon := key.find(":")
	if colon >= 0:
		scope = key.substr(0, colon)
		rest = key.substr(colon + 1)
	# "<node>/<property>" or "<node>/<dict_property>/<key>": the node name is up to
	# the first "/", the rest is the setting name (see _resolve_setting_target).
	var slash := rest.find("/")
	if slash <= 0 or slash >= rest.length() - 1:
		return {}
	return { "scope": scope, "node": rest.substr(0, slash), "prop": rest.substr(slash + 1) }

# Context the bindings of one graph level resolve against: what the child ctx
# built later in _build_evaluation_state will hold (parent overrides, parent +
# local runtime params, inherited variables), without copying anything deeply.
static func _binding_scope_context(graph: LoomGraphResource, parent_ctx: LoomData.EvaluationContext, runtime_params: Dictionary, override_hits: Dictionary) -> LoomData.EvaluationContext:
	var scope = load("res://addons/pcgodot/flow_data.gd").EvaluationContext.new()
	scope.graph = graph
	scope.owner = parent_ctx.owner
	scope.overrides = parent_ctx.overrides
	var parent_params: Dictionary = parent_ctx.runtime_params if parent_ctx.runtime_params else {}
	scope.runtime_params = parent_params.merged(runtime_params, true)
	scope.variables = parent_ctx.variables
	scope.set_meta(OVERRIDE_HITS_META, override_hits)
	return scope

# Returns [value] when `param_name` resolves, [] when it is absent everywhere.
# Sources, first hit wins: input_data_map, ctx.runtime_params, ctx.variables, then
# the default of the graph's own declared input (`graph.in_params`) of that name,
# so one declared graph input can single-source a knob in dock previews (which
# feed no inputs) as well as at runtime.
static func _resolve_binding_param(param_name: String, ctx: LoomData.EvaluationContext, input_data_map: Dictionary, graph: LoomGraphResource = null) -> Array:
	for source in [input_data_map, ctx.runtime_params, ctx.variables]:
		if source == null or not source.has(param_name):
			continue
		var value = source[param_name]
		if value is LoomData.Data:
			value = _first_value_of(value, param_name)
		if value != null:
			return [value]
	if graph != null:
		for param in graph.in_params:
			if param != null and param.name == param_name:
				var default_value = param.get_default_value()
				if default_value != null:
					return [default_value]
				break
	return []

# Element 0 of stream `name` (or of the per-data attribute `name` / "@data.<name>").
# A Data holding exactly one stream yields that stream's first element whatever its
# name, mirroring how the graph-input feed treats a Data's main stream. Bool streams
# are stored as bytes and come back as bool. Returns null when nothing matches.
static func _first_value_of(data: LoomData.Data, name: String):
	if data == null:
		return null
	var attr_name := name.trim_prefix(LoomData.DataAttrPrefix)
	if not data.streams.has(name) and data.data_attrs.has(attr_name):
		return data.data_attrs[attr_name].get("value", null)
	var stream = data.streams.get(name, null)
	if stream == null and data.streams.size() == 1:
		stream = data.streams.values()[0]
	if stream == null or stream.container == null or stream.container.size() == 0:
		return null
	var value = stream.container[0]
	if stream.data_type == LoomData.DataType.Bool:
		return bool(value)
	return value

# Writes `value` into settings[prop] when the types are compatible (with int<->float
# and String<->StringName coercion); otherwise warns and keeps the current value.
static func _assign_setting(settings: Resource, prop: String, value, node_name: String, source_label: String) -> bool:
	var info := {}
	for p in settings.get_property_list():
		if p.name == prop:
			info = p
			break
	if info.is_empty():
		return false
	var coerced := _coerce_setting_value(value, info, settings.get(prop))
	if coerced.is_empty():
		push_warning("Flow: %s cannot assign %s value %s to setting '%s' (%s) of node '%s'; keeping the saved value." % [
			source_label, type_string(typeof(value)), str(value), prop, type_string(int(info.type)), node_name])
		return false
	settings.set(prop, coerced[0])
	return true

# Returns [coerced_value] or [] when `value` cannot be assigned to the property.
static func _coerce_setting_value(value, info: Dictionary, current) -> Array:
	var target_type := int(info.type)
	var value_type := typeof(value)
	if target_type == TYPE_NIL:
		return [value]
	match target_type:
		TYPE_FLOAT:
			if value_type == TYPE_FLOAT or value_type == TYPE_INT:
				return [float(value)]
		TYPE_INT:
			if value_type == TYPE_INT:
				return [value]
			if value_type == TYPE_FLOAT:
				return [int(value)]
		TYPE_STRING:
			if value_type == TYPE_STRING or value_type == TYPE_STRING_NAME:
				return [String(value)]
		TYPE_STRING_NAME:
			if value_type == TYPE_STRING or value_type == TYPE_STRING_NAME:
				return [StringName(value)]
		TYPE_VECTOR2:
			if value_type == TYPE_VECTOR2 or value_type == TYPE_VECTOR2I:
				return [Vector2(value)]
		TYPE_VECTOR3:
			if value_type == TYPE_VECTOR3 or value_type == TYPE_VECTOR3I:
				return [Vector3(value)]
		TYPE_ARRAY:
			if value_type == TYPE_ARRAY:
				if current is Array and current.is_typed():
					# Build a fresh array of the property's element type; never
					# mutate `current` (the editor's scratch duplicate may share it).
					var element_type: int = current.get_typed_builtin()
					var typed: Array = current.duplicate()
					typed.clear()
					for item in value:
						if element_type == TYPE_OBJECT:
							if item != null and not (item is Object):
								return []
						elif typeof(item) != element_type:
							return []
						typed.append(item)
					return [typed]
				return [value]
		TYPE_OBJECT:
			if value == null:
				return [null]
			if value_type != TYPE_OBJECT:
				return []
			var class_hint := str(info.get("hint_string", ""))
			if int(info.get("hint", 0)) == PROPERTY_HINT_RESOURCE_TYPE and not class_hint.is_empty():
				if not _object_is_class(value, class_hint):
					return []
			return [value]
		_:
			if value_type == target_type:
				return [value]
	return []

static func _object_is_class(value: Object, class_hint: String) -> bool:
	for class_name_hint in class_hint.split(","):
		var wanted := class_name_hint.strip_edges()
		if wanted.is_empty() or value.is_class(wanted):
			return true
		var script: Script = value.get_script()
		while script != null:
			if String(script.get_global_name()) == wanted:
				return true
			script = script.get_base_script()
	return false

# Reports, once per evaluation tree, every override key that matched no node.
static func _warn_unmatched_overrides(overrides: Dictionary, hits: Dictionary) -> void:
	if overrides == null or overrides.is_empty():
		return
	for key in overrides:
		if not hits.has(key):
			push_warning("Flow: override '%s' matched no node setting in this evaluation (expected \"[graph:]node_name/property\" or \"[graph:]node_name/dict_property/key\")." % str(key))

# ---------------------------------------------------------------------------
# Evaluator (docs/PARITY_ROUND2.md WP1). The work lives in
# executor/flow_executor.gd (LoomExecutor) on top of a cached
# executor/flow_compiled_graph.gd (LoomCompiledGraph). The functions below keep
# the historical entry points and their signatures:
#
#   evaluate_graph()          synchronous (threaded when the context asks)
#   begin_evaluation()        resumable, time-sliced GraphEvaluation
#   evaluate_graph_snapshot() golden-output snapshot
#   _build_evaluation_state / _execute_single_node / _finalize_evaluation
#                             the three phases, for callers that drive them
# ---------------------------------------------------------------------------

# Phase 1: elements from the compiled graph + context + input feed. Returns a
# state Dictionary ("graph", "parent_ctx", "instances", "node_list",
# "ordered_nodes", "ctx", ...).
static func _build_evaluation_state(graph: LoomGraphResource, input_data_map: Dictionary, parent_ctx: LoomData.EvaluationContext, runtime_params: Dictionary, depth: int) -> Dictionary:
	return LoomExecutor.build_state(graph, input_data_map, parent_ctx, runtime_params, depth)


# Phase 2 (one node).
static func _execute_single_node(node, instances: Dictionary, graph: LoomGraphResource, ctx: LoomData.EvaluationContext) -> void:
	LoomExecutor.execute_node(node, instances, graph, ctx)


# Phase 3: collect outputs, publish variables, release the elements.
static func _finalize_evaluation(state: Dictionary) -> Dictionary:
	return LoomExecutor.finalize_state(state)


## Build a root EvaluationContext (docs/RUNTIME_API_P0.md §3).
## `owner` may be null for owner-less evaluation. Any Node3D can host the
## evaluation (spawned content is parented under it and tagged with its
## instance id); a LoomGraphNode3D additionally contributes its `overrides`,
## and its `threaded` / `output_cache` options (LoomExecutor.THREADED_META /
## OUTPUT_CACHE_META on the context).
## `params` become ctx.runtime_params, with "seed" mirrored from `seed`.
## `overrides` ("node_name/property" -> value) are merged over the owner's.
## eval_id starts at 0 here; nested evaluations copy the parent's verbatim.
static func make_context(owner : Node3D = null, seed : int = 0, params : Dictionary = {},
		overrides : Dictionary = {}) -> LoomData.EvaluationContext:
	var ctx = load("res://addons/pcgodot/flow_data.gd").EvaluationContext.new()
	ctx.owner = owner
	ctx.component_id = owner.get_instance_id() if owner != null else 0
	var merged_overrides := {}
	if owner != null:
		var owner_overrides = owner.get("overrides")
		if owner_overrides is Dictionary:
			merged_overrides = owner_overrides.duplicate()
		if owner.get("threaded") == true:
			ctx.set_meta(LoomExecutor.THREADED_META, true)
		if owner.get("output_cache") == true:
			ctx.set_meta(LoomExecutor.OUTPUT_CACHE_META, true)
	if overrides:
		merged_overrides.merge(overrides, true)
	ctx.overrides = merged_overrides
	ctx.seed = seed
	ctx.eval_id = 0
	ctx.gedit_nodes_by_name = {}
	ctx.runtime_params = params.duplicate(true) if params else {}
	ctx.runtime_params["seed"] = seed
	return ctx

## Errors raised (LoomNodeBase.setError) during the most recent top-level
## LoomNodeIO.evaluate() or LoomGraphNode3D.generate()/generate_async(), in the
## order they were raised, nested subgraph and loop evaluations included:
## [{ "node": <node name>, "template": <template>, "message": <text> }, ...].
## Reset at the start of every top-level evaluation; empty when nothing failed.
static var last_errors : Array = []

# Error log of the synchronous top-level evaluation in progress (null otherwise).
static var _sync_error_log = null

## Runs `graph` from the root context `ctx` (depth 0) and collects every node
## error into `ctx`'s error log. Sets last_errors and returns
## { "outputs": Dictionary, "errors": Array }. Used by evaluate() and
## LoomGraphNode3D.generate(). A nested call (a node that calls evaluate())
## also reports its errors to the evaluation around it.
static func evaluate_collecting_errors(graph : LoomGraphResource, input_data_map : Dictionary, ctx : LoomData.EvaluationContext) -> Dictionary:
	var error_log := start_error_log(ctx)
	var outer = _sync_error_log
	_sync_error_log = error_log
	var outputs := evaluate_graph(graph, input_data_map, ctx, {}, 0)
	_sync_error_log = outer
	if outer is Array:
		outer.append_array(error_log)
	last_errors = error_log
	return { "outputs": outputs, "errors": error_log }

## Attaches a fresh error log to the root context `ctx`, resets last_errors to
## it and returns it. The async path (LoomGraphNode3D.generate_async) calls this
## before begin_evaluation().
static func start_error_log(ctx : LoomData.EvaluationContext) -> Array:
	var error_log : Array = []
	ctx.set_meta(LoomNodeBase.ERROR_LOG_META, error_log)
	last_errors = error_log
	return error_log

## One-call evaluation: builds a context with make_context() and runs
## evaluate_graph(). `inputs` maps graph input names to LoomData.Data or plain
## values (float/int/bool/String/Vector3/Color). Returns the graph outputs,
## name -> LoomData.Data. With `owner == null`, owner-dependent nodes
## (spawners, scene scanners, apply_on_actor) report an error and pass their
## input through. The run's node errors are in LoomNodeIO.last_errors.
static func evaluate(graph : LoomGraphResource, inputs : Dictionary = {}, seed : int = 0,
		params : Dictionary = {}, owner : Node3D = null, overrides : Dictionary = {}) -> Dictionary:
	if graph == null:
		last_errors = []
		push_warning("LoomNodeIO.evaluate: graph is null")
		return {}
	var ctx := make_context(owner, seed, params, overrides)
	return evaluate_collecting_errors(graph, inputs.duplicate() if inputs else {}, ctx).outputs


## Synchronous graph evaluation — the default runtime path. Same phases, order,
## side effects and return value as always; the graph is parsed once
## (LoomCompiledGraph) and reused. Nested subgraph/loop nodes keep calling
## this. Runs threaded when `parent_ctx` carries LoomExecutor.THREADED_META.
static func evaluate_graph(graph: LoomGraphResource, input_data_map: Dictionary, parent_ctx: LoomData.EvaluationContext, runtime_params: Dictionary = {}, depth: int = 0) -> Dictionary:
	return LoomExecutor.evaluate(graph, input_data_map, parent_ctx, runtime_params, depth)


## Dynamic subgraph (loop / subgraph `graph_attribute`): resolves one attribute
## value to a graph. A LoomGraphResource is used as is; a String (or
## StringName) is a resource path loaded through ResourceLoader (which returns
## the already-loaded object, so LoomCompiledGraph.for_graph reuses its
## compiled form); an empty String means `default_graph`. Returns
## { "graph": LoomGraphResource or null, "error": String } with a readable
## error when the value names no usable graph. `memo` (optional) maps each
## resolved String path to its result, so one node run loads and validates a
## path once and keeps the loaded graph alive across its iterations.
static func resolve_graph_reference(value, default_graph: LoomGraphResource = null, memo = null) -> Dictionary:
	if value is LoomGraphResource:
		return { "graph": value, "error": "" }
	if value is String or value is StringName:
		var path := String(value).strip_edges()
		if path == "":
			if default_graph != null:
				return { "graph": default_graph, "error": "" }
			return { "graph": null, "error": "graph path is empty and no default graph is assigned" }
		if memo is Dictionary and memo.has(path):
			return memo[path]
		var result := { "graph": null, "error": "" }
		if not ResourceLoader.exists(path):
			result.error = "graph not found: %s" % path
		else:
			var loaded = ResourceLoader.load(path)
			if loaded is LoomGraphResource:
				result.graph = loaded
			else:
				result.error = "%s is not a LoomGraphResource" % path
		if memo is Dictionary:
			memo[path] = result
		return result
	if value == null:
		return { "graph": null, "error": "no graph value" }
	if value is Object:
		return { "graph": null, "error": "value is a %s, not a LoomGraphResource or a path" % value.get_class() }
	return { "graph": null, "error": "value %s is not a LoomGraphResource or a path" % type_string(typeof(value)) }


## OPT-IN resumable evaluation (PARITY_ROADMAP async stage 2).
## Returns a GraphEvaluation the caller drives across frames via step(budget_ms).
## The work, ordering and side effects are identical to evaluate_graph(); only
## phase 2 (node execution) is spread over multiple calls. Returns null on the
## recursion-guard trip, matching evaluate_graph's {} early-out.
static func begin_evaluation(graph: LoomGraphResource, input_data_map: Dictionary, parent_ctx: LoomData.EvaluationContext, runtime_params: Dictionary = {}, depth: int = 0):
	var executor := LoomExecutor.new()
	executor.mode = LoomExecutor.Mode.TIME_SLICED
	if not executor.begin(graph, input_data_map, parent_ctx, runtime_params, depth):
		return null
	return GraphEvaluation.new(executor)


## Resumable, time-sliced driver: a compatibility wrapper over a LoomExecutor
## in TIME_SLICED mode.
##
## Lifecycle:
##   var ev = LoomNodeIO.begin_evaluation(graph, args, ctx)
##   while ev != null and not ev.is_done():
##       ev.step(frame_budget_ms)   # run nodes until the ms budget is spent
##   var outputs = ev.outputs       # populated once is_done() is true
##
## Granularity is one node: a step never interrupts a node mid-run (a single
## heavy node can still overrun the budget). Finalize (output collection,
## variable publishing, element release) runs automatically when the last node
## completes, so the same teardown guarantees as the synchronous path hold.
class GraphEvaluation:
	extends RefCounted

	var executor: LoomExecutor
	## The evaluation state built by LoomExecutor.build_state.
	var _state: Dictionary
	## Node name -> element, and the ordered element list (emptied on finalize).
	var _instances: Dictionary
	var _ordered: Array
	var outputs: Dictionary = {}

	func _init(new_executor: LoomExecutor) -> void:
		executor = new_executor
		_state = executor.state
		_instances = _state["instances"]
		_ordered = _state["ordered_nodes"]

	## Total nodes in the ordered execution list.
	func node_count() -> int:
		return executor.node_count()

	## Nodes executed so far (for progress reporting / proximity scheduling later).
	func progress() -> int:
		return executor.progress()

	## True once every node has run and finalize has published outputs.
	func is_done() -> bool:
		return executor.is_done()

	## Execute ordered nodes until `budget_ms` of wall-clock time is spent this
	## call, then return so the host can yield the frame. Resumes from where it
	## left off next call. Always makes forward progress (at least one node per
	## call) so a tiny/zero budget cannot deadlock. Returns true when the whole
	## graph is finished (outputs are then populated).
	func step(budget_ms: float = 4.0) -> bool:
		var finished := executor.step(budget_ms)
		if finished:
			outputs = executor.outputs
		return finished

	## Run the remainder synchronously (e.g. on teardown / forced completion),
	## still finalizing exactly once.
	func run_to_completion() -> Dictionary:
		while not executor.is_done():
			executor.step(1.0e12)
		outputs = executor.outputs
		return outputs


# ---------------------------------------------------------------------------
# Golden-output snapshot (used by tests/golden; see tests/golden/README.md).
#
# Self-contained on purpose: it only drives the evaluator phases above and
# never changes their behaviour. evaluate_graph_snapshot() runs exactly what
# evaluate_graph() runs (same build, same ordered execution, same finalize and
# element release) but, before the elements are released, records a summary
# of every node's generated bulks. A regression can then be pinned to the
# first node whose output drifted instead of only to the graph outputs.
# ---------------------------------------------------------------------------

## Float quantization for snapshot hashes: values are rounded to 1/1000 before
## hashing so last-bit float noise (different CPUs, compilers, engine minor
## versions) does not register as a regression.
const SNAPSHOT_FLOAT_QUANTUM := 1000.0

## Evaluates `graph` like evaluate_graph() and returns
##   { node_name: [ bulk_0 [ port_0 summary, port_1 summary, ... ], bulk_1 [...] ] }
## for EVERY node instanced from the graph (a node that did not execute maps to
## []; an unset port maps to null). Summaries come from snapshot_summarize_data().
## When `outputs_out` is a Dictionary it receives the graph outputs that
## evaluate_graph() would have returned.
static func evaluate_graph_snapshot(graph: LoomGraphResource, input_data_map: Dictionary, parent_ctx: LoomData.EvaluationContext, runtime_params: Dictionary = {}, depth: int = 0, outputs_out = null) -> Dictionary:
	var executor := LoomExecutor.new()
	if parent_ctx != null and parent_ctx.get_meta(LoomExecutor.THREADED_META, false):
		executor.mode = LoomExecutor.Mode.THREADED
	if not executor.begin(graph, input_data_map, parent_ctx, runtime_params, depth):
		return {}
	var node_list : Array = executor.state["node_list"].duplicate()
	# Execute without finalizing, so the elements' bulks can be read first.
	if executor.mode == LoomExecutor.Mode.THREADED:
		executor._run_threaded()
	else:
		for node in executor.state["ordered_nodes"]:
			executor._run_element(node)
	var snapshot := {}
	for node in node_list:
		var bulks := []
		for bulk in node.generated_bulks:
			var ports := []
			for port_data in bulk:
				if port_data is LoomData.Data:
					ports.append(snapshot_summarize_data(port_data))
				else:
					ports.append(null)
			bulks.append(ports)
		snapshot[str(node.name)] = bulks
	var outputs := executor.finalize()
	if outputs_out is Dictionary:
		outputs_out.clear()
		for key in outputs:
			outputs_out[key] = outputs[key]
	return snapshot

## Stable, JSON-friendly summary of a Data: point count, kind, sorted tags,
## per-data attributes and, per stream (sorted by name): name, data_type,
## element count and a content hash.
static func snapshot_summarize_data(data: LoomData.Data) -> Dictionary:
	var names := []
	for stream_name in data.streams.keys():
		names.append(str(stream_name))
	names.sort()
	var streams := []
	for stream_name in names:
		var stream = data.streams[stream_name]
		streams.append({
			"name": stream_name,
			"data_type": int(stream.data_type),
			"count": stream.container.size(),
			"hash": snapshot_hash_container(stream.container),
		})
	var tags := []
	for tag in data.tags:
		tags.append(str(tag))
	tags.sort()
	var attr_names := []
	for attr_name in data.data_attrs.keys():
		attr_names.append(str(attr_name))
	attr_names.sort()
	var attrs := {}
	for attr_name in attr_names:
		var record = data.data_attrs[attr_name]
		var value = record.get("value", null) if record is Dictionary else record
		var data_type = int(record.get("data_type", -1)) if record is Dictionary else -1
		attrs[attr_name] = { "data_type": data_type, "hash": snapshot_hash_container([value]) }
	return {
		"size": data.size(),
		"kind": int(data.kind),
		"tags": tags,
		"data_attrs": attrs,
		"streams": streams,
	}

## Content hash (16 hex chars of SHA-256) of a stream container. Integer, bool
## and string containers hash their exact contents; float-based containers are
## quantized with SNAPSHOT_FLOAT_QUANTUM first; Resource/Node arrays hash only
## resource_path (or class) per element, never object identity.
static func snapshot_hash_container(container) -> String:
	var hctx := HashingContext.new()
	hctx.start(HashingContext.HASH_SHA256)
	var bytes := PackedByteArray()
	if container is PackedByteArray:
		bytes = container
	elif container is PackedInt32Array or container is PackedInt64Array:
		bytes = container.to_byte_array()
	elif container is PackedStringArray:
		bytes = ("\u001f".join(container)).to_utf8_buffer()
	elif container is PackedFloat32Array or container is PackedFloat64Array:
		var q := PackedInt64Array()
		q.resize(container.size())
		for i in range(container.size()):
			q[i] = _snapshot_quantize(container[i])
		bytes = q.to_byte_array()
	elif container is PackedVector2Array or container is PackedVector3Array or container is PackedVector4Array or container is PackedColorArray:
		var comps := 2
		if container is PackedVector3Array:
			comps = 3
		elif container is PackedVector4Array or container is PackedColorArray:
			comps = 4
		var q := PackedInt64Array()
		q.resize(container.size() * comps)
		var k := 0
		for i in range(container.size()):
			var v = container[i]
			for c in range(comps):
				q[k] = _snapshot_quantize(v[c])
				k += 1
		bytes = q.to_byte_array()
	elif container is Array:
		var tokens := PackedStringArray()
		for value in container:
			tokens.append(_snapshot_value_token(value))
		bytes = ("\u001f".join(tokens)).to_utf8_buffer()
	else:
		bytes = _snapshot_value_token(container).to_utf8_buffer()
	if bytes.size() > 0:
		hctx.update(bytes)
	return hctx.finish().hex_encode().substr(0, 16)

static func _snapshot_quantize(v: float) -> int:
	if is_nan(v):
		return -9223372036854775807
	if is_inf(v):
		return 9223372036854775807 if v > 0.0 else -9223372036854775806
	return int(round(v * SNAPSHOT_FLOAT_QUANTUM))

static func _snapshot_value_token(value) -> String:
	if typeof(value) == TYPE_NIL:
		return "null"
	if typeof(value) == TYPE_OBJECT:
		if not is_instance_valid(value):
			return "null"
		if value is Resource and not value.resource_path.is_empty():
			return value.resource_path
		return "<%s>" % value.get_class()
	match typeof(value):
		TYPE_FLOAT:
			return str(_snapshot_quantize(value))
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION:
			var parts := PackedStringArray()
			var n := 4
			if typeof(value) == TYPE_VECTOR2:
				n = 2
			elif typeof(value) == TYPE_VECTOR3:
				n = 3
			for c in range(n):
				parts.append(str(_snapshot_quantize(value[c])))
			return ",".join(parts)
	return var_to_str(value)
