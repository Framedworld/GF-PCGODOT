@tool
extends EditorInspectorPlugin

## Inspector plugin for LoomGraphParameter: shows the name, the data type and
## the one `cte_*` default that matches the data type, and hides the rest.

const _ALWAYS_SHOWN := [ "name", "data_type" ]

func _can_handle(obj: Object) -> bool:
	if LoomInspectorPropertyPolicy.is_creating_default_editor(obj):
		return false
	return obj is LoomGraphParameter

func _parse_property(object: Object, type: Variant.Type, name: String, hint_type: PropertyHint, hint_string: String, usage_flags, wide: bool):
	var parameter := object as LoomGraphParameter
	if parameter == null:
		return false
	var shown := name in _ALWAYS_SHOWN or name == LoomGraphParameter.value_property_name( parameter.data_type )
	if not shown:
		# Returning true tells the inspector the property is taken care of: no row.
		return true
	var label := LoomI18n.t(LoomInspectorPropertyPolicy.format_label(name))
	return _add_localized_property_editor(object, type, name, hint_type, hint_string, usage_flags, wide, label)

func _add_localized_property_editor(
	object: Object,
	type: Variant.Type,
	name: String,
	hint_type: PropertyHint,
	hint_string: String,
	usage_flags,
	wide: bool,
	label: String,
) -> bool:
	return LoomInspectorPropertyPolicy.add_localized_property_editor(
		self,
		object,
		type,
		name,
		hint_type,
		hint_string,
		usage_flags,
		wide,
		label
	)
