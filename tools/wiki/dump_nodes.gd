extends SceneTree
## Writes every stock node's ports, flags and settings as JSON, for make_node_pages.py.
##
##   godot --headless --path demo -s ../tools/wiki/dump_nodes.gd -- /tmp/nodes.json

const COMMON_SETTINGS := "res://addons/pcgodot/node_settings.gd"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Usage: -s dump_nodes.gd -- <output.json>")
		quit(1)
		return
	var common := {}
	for property in load(COMMON_SETTINGS).new().get_property_list():
		common[property.name] = true
	var nodes := {}
	var templates := LoomNodeRegistry.list_templates()
	for template in templates:
		nodes[template] = _describe(template, templates[template], common)
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	file.store_string(JSON.stringify(nodes, "\t"))
	file.close()
	print("%d nodes written to %s" % [nodes.size(), args[0]])
	quit()


func _describe(template: String, path: String, common: Dictionary) -> Dictionary:
	var node: LoomNodeBase = load(path).new()
	var settings_script: Script = node.meta_node.get("settings", load(COMMON_SETTINGS))
	node.settings = settings_script.new()
	var meta: Dictionary = node.getMeta()
	var exposed := {}
	if not meta.get("hide_inputs", false):
		for param in node.getExposedParams():
			exposed[str(param.name)] = true
	var settings := []
	for property in node.settings.get_property_list():
		if common.has(property.name) or not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if not (property.usage & PROPERTY_USAGE_STORAGE):
			continue
		settings.append({
			"name": property.name,
			"type": _type_name(property),
			"hint": property.hint,
			"hint_string": property.hint_string,
			"default": _value_text(node.settings.get(property.name)),
			"port": exposed.has(property.name),
			"visible": bool(property.usage & PROPERTY_USAGE_EDITOR),
		})
	var title := str(meta.get("title", "")).strip_edges()
	return {
		"title": title if title != "" else template.capitalize(),  # Reroute has a blank title
		"category": meta.get("category", "Utility"),
		"tooltip": meta.get("tooltip", ""),
		"aliases": meta.get("aliases", []),
		"ins": _labels(meta.get("ins", [])),
		"outs": _labels(meta.get("outs", [])),
		"in_menu": meta.get("auto_register", true),
		"settings_scripts": _script_chain(settings_script),
		"settings": settings,
	}


func _labels(ports: Array) -> Array:
	return ports.map(func(port): return str(port.get("label", "")))


## The settings script and the scripts it extends, below LoomNodeSettings.
func _script_chain(script: Script) -> Array:
	var chain := []
	while script != null and script.resource_path != COMMON_SETTINGS:
		chain.append(script.resource_path)
		script = script.get_base_script()
	return chain


func _type_name(property: Dictionary) -> String:
	if property.hint == PROPERTY_HINT_ENUM and property.type == TYPE_INT:
		return "enum"
	if property.type == TYPE_OBJECT:
		return property.hint_string if property.hint_string != "" else "Resource"
	return type_string(property.type)


func _value_text(value: Variant) -> String:
	if value is Resource:
		return value.resource_path.get_file() if value.resource_path != "" else value.get_class()
	if value is Array:
		value = Array(value, TYPE_NIL, &"", null)  # without the element type in the text
	return var_to_str(value).replace("\n", " ")
