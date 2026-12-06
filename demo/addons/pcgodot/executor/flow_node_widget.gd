@tool
class_name LoomNodeWidget
extends GraphNode

## Editor widget of one flow graph node (the UPCGNode editor side).
##
## Owns one runtime element (`element`, a LoomNodeBase) and hosts all of the
## node's UI: port rows, theming, tooltips, debug draw, error text, the
## execution-time badge, slot types and colours. The members the graph editor
## has always used on nodes (settings, node_template, deps, dependants, dirty,
## generated_bulks, inputs, err, args_ports_by_name, show_disconnected_inputs,
## eval_id, scene_fingerprint, ...) and the element methods it calls are
## exposed here by delegation, so editor code reads the same as before. Any
## other element member is reachable through _get/_set as well, or directly as
## `widget.element.<member>`.
##
## Nodes that build UI implement the optional widget_* hooks documented at the
## top of node.gd; this class calls them.


## The runtime element shown by this widget.
var element : LoomNodeBase:
	set(new_value):
		_bind_element(new_value)
	get:
		return _element

var _element : LoomNodeBase = null
# Settings resource whose `changed` signal is connected to this widget.
var _watched_settings : LoomNodeSettings = null

# Render
var draw_debug : LoomNodeDebugDraw
var ui_scale = 1.0
var marker_radius : float = 9

var _no_conns : Array[Dictionary] = []

## Row of the inspected output highlighted by the debug draw (-1 = none).
var debug_row : int = -1

# Port layout the rows were last built from (port_signature()), or null before
# the first initFromScript(). refresh_ui() rebuilds the rows when the element's
# metadata no longer matches it (a mode setting such as use_bounding_shape or
# projection_mode changed the inputs), whatever path changed the setting.
var _built_port_signature = null
# Flow input and output counts of the last build (-1 before the first one).
var _built_num_flow_ins : int = -1
var _built_num_outs : int = -1

# --- Delegated element state ------------------------------------------------------

var settings : LoomNodeSettings:
	get: return _element.settings if _element else null
	set(v):
		if _element:
			_element.settings = v
var node_template : String:
	get: return _element.node_template if _element else ""
	set(v):
		if _element:
			_element.node_template = v
var meta_node : Dictionary:
	get: return _element.meta_node if _element else {}
	set(v):
		if _element:
			_element.meta_node = v
var deps : Array[Dictionary]:
	get: return _element.deps if _element else _no_conns
	set(v):
		if _element:
			_element.deps = v
var dependants : Array[Dictionary]:
	get: return _element.dependants if _element else _no_conns
	set(v):
		if _element:
			_element.dependants = v
var dirty : bool:
	get: return _element.dirty if _element else false
	set(v):
		if _element:
			_element.dirty = v
var generated_bulks : Array:
	get: return _element.generated_bulks if _element else []
	set(v):
		if _element:
			_element.generated_bulks = v
var num_generated_bulks : int:
	get: return _element.num_generated_bulks if _element else 0
	set(v):
		if _element:
			_element.num_generated_bulks = v
var input_bulks : Array:
	get: return _element.input_bulks if _element else []
	set(v):
		if _element:
			_element.input_bulks = v
var num_connected_bulks : int:
	get: return _element.num_connected_bulks if _element else 0
	set(v):
		if _element:
			_element.num_connected_bulks = v
var inputs:
	get: return _element.inputs if _element else []
	set(v):
		if _element:
			_element.inputs = v
var err : String:
	get: return _element.err if _element else ""
	set(v):
		if _element:
			_element.err = v
var args_ports_by_name:
	get: return _element.args_ports_by_name if _element else {}
	set(v):
		if _element:
			_element.args_ports_by_name = v
var show_disconnected_inputs : bool:
	get: return _element.show_disconnected_inputs if _element else false
	set(v):
		if _element:
			_element.show_disconnected_inputs = v
var eval_id : int:
	get: return _element.eval_id if _element else 0
	set(v):
		if _element:
			_element.eval_id = v
var scene_fingerprint : int:
	get: return _element.scene_fingerprint if _element else 0
	set(v):
		if _element:
			_element.scene_fingerprint = v
var has_scene_fingerprint : bool:
	get: return _element.has_scene_fingerprint if _element else false
	set(v):
		if _element:
			_element.has_scene_fingerprint = v
var num_in_ports : int:
	get: return _element.num_in_ports if _element else 0
	set(v):
		if _element:
			_element.num_in_ports = v
var num_out_ports : int:
	get: return _element.num_out_ports if _element else 0
	set(v):
		if _element:
			_element.num_out_ports = v
var num_ports : int:
	get: return _element.num_ports if _element else 0
	set(v):
		if _element:
			_element.num_ports = v
var rng : RandomNumberGenerator:
	get: return _element.rng if _element else null
var graph_seed : int:
	get: return _element.graph_seed if _element else 0

# Any other element member (node-specific vars) reads and writes through.
# Godot calls _get/_set before built-in properties, so `script`, which every
# Object has, is never forwarded: the widget keeps its own (get("script"),
# duplicate()).
func _get(property: StringName):
	if _element != null and property != &"script" and property in _element:
		return _element.get(property)
	return null

func _set(property: StringName, value) -> bool:
	if _element != null and property != &"script" and property in _element:
		_element.set(property, value)
		return true
	return false

# --- Delegated element methods ---------------------------------------------------

func getMeta() -> Dictionary:
	return _element.getMeta() if _element else {}

func getTitle() -> String:
	return _element.getTitle() if _element else title

func getLocalizedTitle() -> String:
	return _element.getLocalizedTitle() if _element else title

func getTooltip() -> String:
	return _element.getTooltip() if _element else ""

func getExposedParams():
	return _element.getExposedParams()

func exposedAsInputNode( prop ):
	return _element.exposedAsInputNode( prop )

func onPropChanged( prop_name : String ):
	_element.onPropChanged( prop_name )

func preExecute( ctx ):
	_element.preExecute( ctx )

func run( ctx ):
	_element.run( ctx )

func execute( ctx ):
	_element.execute( ctx )

func executedDisabled( ctx ):
	_element.executedDisabled( ctx )

func setError( new_err : String ):
	_element.setError( new_err )

func computeSceneFingerprint( ctx ) -> Variant:
	return _element.computeSceneFingerprint( ctx )

func get_bulk_output( bulk_idx : int, port_idx : int ):
	return _element.get_bulk_output( bulk_idx, port_idx )

func get_bulk_input( bulk_idx : int, port_idx : int ):
	return _element.get_bulk_input( bulk_idx, port_idx )

func get_optional_input( idx : int ):
	return _element.get_optional_input( idx )

func get_input( idx : int ):
	return _element.get_input( idx )

func set_output( port_idx : int, data ):
	_element.set_output( port_idx, data )

func getSettingValue( ctx, in_name : String, default_value = null ):
	return _element.getSettingValue( ctx, in_name, default_value )

func effective_seed() -> int:
	return _element.effective_seed()

func get_deterministic_color() -> Color:
	return _element.get_deterministic_color()

func _get_category_hue() -> float:
	return _element._get_category_hue()

func _get_meta_node_color():
	return _element._get_meta_node_color()

## True when the element (or this widget) implements `method`.
func element_has_method( method : StringName ) -> bool:
	return has_method( method ) or ( _element != null and _element.has_method( method ) )

# --- Element binding --------------------------------------------------------------

func _init():
	ignore_invalid_connection_type = true
	if not draw.is_connected( _on_draw ):
		draw.connect( _on_draw )
	if not renamed.is_connected( _sync_element_name ):
		renamed.connect( _sync_element_name )

func _bind_element( new_element : LoomNodeBase ) -> void:
	if _element == new_element:
		return
	if _element != null:
		_disconnect_element_signals( _element )
		_element._widget = null
	_watch_settings( null )
	_element = new_element
	if _element == null:
		return
	_element._widget = self
	if String( name ) != "":
		_element.name = name
	_element.error_changed.connect( _on_element_error_changed )
	_element.redraw_requested.connect( _on_element_redraw_requested )
	_element.refresh_requested.connect( _on_element_refresh_requested )
	_element.settings_replaced.connect( _on_element_settings_replaced )
	_watch_settings( _element.settings )

func _disconnect_element_signals( e : LoomNodeBase ) -> void:
	if e.error_changed.is_connected( _on_element_error_changed ):
		e.error_changed.disconnect( _on_element_error_changed )
	if e.redraw_requested.is_connected( _on_element_redraw_requested ):
		e.redraw_requested.disconnect( _on_element_redraw_requested )
	if e.refresh_requested.is_connected( _on_element_refresh_requested ):
		e.refresh_requested.disconnect( _on_element_refresh_requested )
	if e.settings_replaced.is_connected( _on_element_settings_replaced ):
		e.settings_replaced.disconnect( _on_element_settings_replaced )

func _watch_settings( new_settings : LoomNodeSettings ) -> void:
	if _watched_settings != null and _watched_settings.changed.is_connected( _on_settings_changed ):
		_watched_settings.changed.disconnect( _on_settings_changed )
	_watched_settings = new_settings
	if _watched_settings != null:
		_watched_settings.changed.connect( _on_settings_changed )

## Keeps element.name equal to this widget's name (GraphEdit addresses nodes,
## connections and ctx.gedit_nodes_by_name by it).
func _sync_element_name() -> void:
	if _element != null and _element.name != name:
		_element.name = name

func _notification( what : int ) -> void:
	if what == NOTIFICATION_PARENTED or what == NOTIFICATION_ENTER_TREE:
		_sync_element_name()

## Replaces the element by a fresh instance of `script` (hot reload of a node
## script), keeping the node's identity, settings and port bookkeeping.
func rebind_script( script : Script ) -> void:
	var old := _element
	var fresh = script.new()
	var new_element := fresh as LoomNodeBase
	if new_element == null:
		push_error( "LoomNodeWidget: %s is not a LoomNodeBase script" % script.resource_path )
		return
	if old != null:
		new_element.name = old.name
		new_element.node_template = old.node_template
		new_element.settings = old.settings
		new_element.args_ports_by_name = old.args_ports_by_name
		new_element.show_disconnected_inputs = old.show_disconnected_inputs
		new_element.dirty = true
	element = new_element

func _on_element_error_changed( message : String ) -> void:
	if message:
		editor_state_changed.emit()
	if node_template != "reroute" and message.is_empty() == _styled_with_error:
		update_node_style()
	queue_redraw()

func _on_element_redraw_requested() -> void:
	queue_redraw()

func _on_element_refresh_requested() -> void:
	refresh_ui()

func _on_element_settings_replaced( _old_settings : LoomNodeSettings, new_settings : LoomNodeSettings ) -> void:
	_watch_settings( new_settings )

func _on_settings_changed():
	if _element:
		_element.dirty = true
	refreshFromSettings()
	var editor = getEditor()
	if editor:
		editor.queueRegen()

# --- Scene tree lifecycle ------------------------------------------------------------

func _ready():
	checkDrawDebug()
	redrawUI()
	update_node_style()
	if _element != null and _element.has_method( "widget_ready" ):
		_element.widget_ready( self )

func _exit_tree():
	if _element != null and _element.has_method( "widget_exit_tree" ):
		_element.widget_exit_tree( self )

func _gui_input(event: InputEvent) -> void:
	if _element != null and _element.has_method( "widget_gui_input" ) and _element.widget_gui_input( self, event ):
		return
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT or not click.pressed:
		return
	var editor = getEditor()
	if editor:
		# Let the editor fix up a half-applied graph state before the click acts on it.
		if editor.has_method( "prepare_graph_for_interaction" ):
			editor.prepare_graph_for_interaction()
		elif editor.has_method( "repair_graph_integrity" ):
			editor.repair_graph_integrity()
	_select_on_click( click )
	if editor:
		_flash_linked_variables( editor )
		if click.double_click:
			_open_subgraph( editor )

# A click selects this node: added to the selection with Shift or Ctrl,
# otherwise alone, except that clicking a node that is already selected keeps
# the multi-selection so the whole group can be dragged.
func _select_on_click( click : InputEventMouseButton ) -> void:
	var graph := get_parent() as GraphEdit
	if graph == null:
		return
	var additive := click.shift_pressed or click.ctrl_pressed or Input.is_key_pressed( KEY_SHIFT ) or Input.is_key_pressed( KEY_CTRL )
	if not additive and not selected:
		for other in graph.get_children():
			var node := other as GraphNode
			if node != null and node != self:
				node.selected = false
	selected = true

# Clicking a variable node briefly highlights its counterparts.
func _flash_linked_variables( editor ) -> void:
	var flash := ""
	if node_template == "set_variable":
		flash = "flash_linked_get_variable_nodes"
	elif node_template == "get_variable":
		flash = "flash_linked_set_variable_nodes"
	if flash != "" and editor.has_method( flash ):
		editor.call( flash, self )

# Double clicking a subgraph node opens its graph.
func _open_subgraph( editor ) -> void:
	if node_template != "subgraph" or settings == null or not ( "graph" in settings ) or settings.graph == null:
		return
	editor.setResourceToEdit( settings.graph, null )

func getEditor():
	# the graph editor is the first control above the canvas that has the editor's switches, however the
	# panels between them are nested
	var holder : Node = get_parent_control() as GraphEdit
	if holder == null:
		return null
	holder = holder.get_parent()
	while holder != null and not ( "color_nodes" in holder ):
		holder = holder.get_parent()
	return holder as Control

# --- Debug draw and output summaries ----------------------------------------------------

## Makes sure this widget has its LoomNodeDebugDraw child.
func checkDrawDebug():
	if is_instance_valid( draw_debug ) and draw_debug.get_parent() == self:
		return
	var helper := LoomNodeDebugDraw.new()
	helper.node = self
	add_child( helper )
	draw_debug = helper

func setupDrawDebug():
	checkDrawDebug()
	draw_debug.setupDraw()
	_cache_output_summaries()

func _cache_output_summaries():
	var output_summaries = []
	var meta := getMeta()
	var outs = meta.get("outs", [])
	for bulk_idx in range(generated_bulks.size()):
		var bulk = generated_bulks[bulk_idx]
		for port_idx in range(outs.size()):
			if port_idx >= bulk.size() or bulk[port_idx] == null:
				continue
			var out_data = bulk[port_idx] as LoomData.Data
			if out_data == null:
				continue
			var info := []
			for sname in out_data.streams.keys():
				var stream = out_data.streams[sname]
				var type_str = LoomData.DataType.keys()[stream.data_type] if stream.data_type < LoomData.DataType.size() else "?"
				info.append({"name": str(sname), "type": type_str, "count": stream.container.size()})
			while output_summaries.size() <= port_idx:
				output_summaries.append(null)
			output_summaries[port_idx] = {
				"points": out_data.size(),
				"streams": out_data.numFields(),
				"stream_info": info,
				"shape": shape_summary( out_data ),
			}
	set_meta("output_summaries", output_summaries)
	# Update tooltip with stream summary
	_update_data_tooltip()
	redrawUI()

func _update_data_tooltip():
	var output_summaries = get_meta("output_summaries", [])
	if output_summaries.is_empty():
		return
	var lines := []
	var meta := getMeta()
	var outs = meta.get("outs", [])
	for port_idx in range(mini(output_summaries.size(), outs.size())):
		var summary = output_summaries[port_idx]
		if summary == null:
			continue
		var port_label = _localized_node_text(str(outs[port_idx].get("label", "Out %d" % port_idx)))
		var shape_text : String = summary.get("shape", "")
		lines.append("%s: %d pts, %d streams%s" % [port_label, summary.points, summary.streams, ( ", " + shape_text ) if shape_text else ""])
		for si in summary.stream_info:
			lines.append("  · %s (%s)" % [si.name, si.type])
	if lines.size() > 0:
		tooltip_text = "\n".join(lines)

## Returns a formatted string summary of this node's primary output, for status bar display.
func get_data_summary() -> String:
	var output_summaries = get_meta("output_summaries", [])
	if output_summaries.is_empty() or output_summaries[0] == null:
		return ""
	var s = output_summaries[0]
	var parts := PackedStringArray()
	var shape_text : String = s.get("shape", "")
	if shape_text:
		parts.append(shape_text)
	for si in s.stream_info:
		parts.append("%s(%s)" % [si.name, si.type])
	return "%d pts — %s" % [s.points, ", ".join(parts)]

## "shape <class> (<kind>)" for a Data carrying a spatial shape, else "".
static func shape_summary( data : LoomData.Data ) -> String:
	if data == null or data.shape == null:
		return ""
	return "shape %s (%s)" % [ LoomDataTableModel.shape_class_name( data.shape ), LoomDataTableModel.kind_name( data.shape.get_kind() ) ]

func redrawUI():
	queue_redraw()

func refreshDebugMark():
	redrawUI()

func refreshInspectMark():
	redrawUI()

## Brightens the node by `amount` while it runs (red tint when it has an error).
func setActivity( amount : float ):
	if settings == null or settings.disabled:
		return
	var glow := 1.0 + amount
	modulate = Color( 1.0, 0.5, 0.5 ) if err else Color( glow, glow, glow, 1.0 )

func setExecTime(usec: int):
	set_meta("exec_time_usec", usec)
	if is_inside_tree():
		queue_redraw()

# --- Theming ----------------------------------------------------------------------------

func _clear_graph_node_stylebox_overrides():
	remove_theme_stylebox_override("panel")
	remove_theme_stylebox_override("panel_selected")
	remove_theme_stylebox_override("titlebar")
	remove_theme_stylebox_override("titlebar_selected")

## Header colour of this node: its own colour when it has one (set_variable, get_variable), else, with node
## colouring on, the project colour of its category or the category's colour, else a neutral header.
func _pick_header_color() -> Color:
	if _element != null and _element.has_method("_get_custom_node_color"):
		var own = _element.call("_get_custom_node_color")
		if own is Color:
			return LoomStyle.header_color_from(own)
	var editor = getEditor()
	var colored : bool = editor != null and "color_nodes" in editor and editor.color_nodes
	if not colored or _element == null:
		return LoomStyle.NEUTRAL_HEADER
	var project_color = _element._get_meta_node_color()
	if project_color is Color:
		return LoomStyle.header_color_from(project_color)
	var meta := getMeta()
	if meta.has("hue"):
		return LoomStyle.header_color_from(Color.from_hsv(_element._get_category_hue(), 0.7, 0.5))
	return LoomStyle.category_color(str(meta.get("category", "")), _element._get_category_hue())

var _header_color := LoomStyle.NEUTRAL_HEADER
var _styled_with_error := false
# What the last update_node_style() was computed from (see _restyle_if_needed()).
var _applied_style_key : Array = []

func update_node_style():
	if node_template == "reroute":
		custom_minimum_size = Vector2(42, 24)
		size = custom_minimum_size
		var empty_sb = StyleBoxEmpty.new()
		empty_sb.content_margin_left = 0
		empty_sb.content_margin_right = 0
		empty_sb.content_margin_top = 0
		empty_sb.content_margin_bottom = 0
		add_theme_stylebox_override("panel", empty_sb)
		add_theme_stylebox_override("panel_selected", empty_sb)
		add_theme_stylebox_override("titlebar", empty_sb)
		add_theme_stylebox_override("titlebar_selected", empty_sb)
		return

	_clear_graph_node_stylebox_overrides()
	_header_color = _pick_header_color()
	_styled_with_error = not err.is_empty()
	LoomStyle.style_node(self, _header_color, _styled_with_error)

	# The title is a Label in the title bar; style it directly (GraphNode's title_font does not reach it).
	var bold := _editor_bold_font()
	_applied_style_key = [ node_template, _header_color, _styled_with_error, bold ]
	var ink := LoomStyle.ink_on(_header_color)
	for part in get_titlebar_hbox().get_children():
		var label := part as Label
		if label == null:
			continue
		if bold != null:
			label.add_theme_font_override("font", bold)
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_color_override("font_color", ink)

	custom_minimum_size.x = 210
	add_theme_constant_override("separation", 4)

	self_modulate = Color.WHITE

# The editor's bold font, or null (in games, or outside the editor).
# Looked up by name: this script also runs in games, where the editor classes do not exist.
static func _editor_bold_font() -> Font:
	if not Engine.is_editor_hint() or not Engine.has_singleton(&"EditorInterface"):
		return null
	var editor_theme : Theme = Engine.get_singleton(&"EditorInterface").get_editor_theme()
	if editor_theme == null or not editor_theme.has_font("bold", "EditorFonts"):
		return null
	return editor_theme.get_font("bold", "EditorFonts")

# refresh_ui() runs after every settings edit; restyling builds new style
# boxes and overrides, so it only happens when something the style depends on
# changed. update_node_style() itself always restyles.
func _restyle_if_needed() -> void:
	var key := [ node_template, _pick_header_color() if node_template != "reroute" else LoomStyle.NEUTRAL_HEADER, not err.is_empty(), _editor_bold_font() ]
	if node_template == "reroute" or key != _applied_style_key:
		update_node_style()

# --- Refresh ----------------------------------------------------------------------------

## Editor entry point after settings changed. Runs the element's
## refreshFromSettings() (and any override in the node script), whose base
## implementation asks this widget to refresh_ui().
func refreshFromSettings():
	if _element != null:
		_element.refreshFromSettings()
	else:
		refresh_ui()

## Rebuilds the UI state derived from the settings, then calls the element's
## widget_refresh hook.
func refresh_ui():
	if settings == null:
		return
	redrawUI()
	refreshLocalizedText()
	modulate = Color( 0.7, 0.7, 0.7, 0.5 ) if settings.disabled else Color.WHITE
	_restyle_if_needed()
	if is_instance_valid( draw_debug ) and ( not settings.debug_enabled or settings.disabled ):
		draw_debug.cleanup_multimesh_direct()
		draw_debug.cleanup_lines_direct()
	_color_untyped_outputs()
	if _built_port_signature != null and port_signature() != _built_port_signature:
		initFromScript()
	if _element != null and _element.has_method( "widget_refresh" ):
		_element.widget_refresh( self )

## Whether outputs without a declared data type take the type of the node's
## `data_type` setting. Attribute nodes have such a setting for the attribute
## they write, not for the data they output.
func _outputs_follow_data_type_setting() -> bool:
	return settings != null and "data_type" in settings and node_template != "add_attribute" and node_template != "attribute_random"

# Untyped outputs follow the data_type setting, which may have just changed.
func _color_untyped_outputs() -> void:
	if not _outputs_follow_data_type_setting():
		return
	var outs : Array = getMeta().get( "outs", [] )
	for idx in range( outs.size() ):
		if outs[idx] and outs[idx].get( "data_type", LoomData.DataType.Invalid ) == LoomData.DataType.Invalid and is_slot_enabled_right( idx ):
			set_slot_color_right( idx, LoomNodeBase.getColorForFlowDataType( settings.data_type ) )
			set_slot_type_right( idx, settings.data_type )

## What the port rows are built from: the element's flow inputs and outputs
## (label and data type) and its exposed parameter names. Two equal signatures
## build the same rows; a different one means a mode setting changed the ports.
func port_signature() -> Array:
	if _element == null or settings == null:
		return []
	return _signature_from( getMeta(), getExposedParams() )

func _signature_from( meta : Dictionary, params : Array ) -> Array:
	if _element == null or settings == null:
		return []
	var ins := []
	for port in meta.get( "ins", [] ):
		ins.append( [ str( port.get( "label", "" ) ), int( port.get( "data_type", LoomData.DataType.Invalid ) ), str( port.get( "name", "" ) ) ] if port is Dictionary else null )
	var outs := []
	for port in meta.get( "outs", [] ):
		outs.append( [ str( port.get( "label", "" ) ), int( port.get( "data_type", LoomData.DataType.Invalid ) ) ] if port is Dictionary else null )
	var param_keys := []
	for param in params:
		param_keys.append( [ str( param.name ), int( param.get( "data_type", LoomData.DataType.Invalid ) ) ] )
	return [ ins, outs, param_keys, show_disconnected_inputs ]

func refreshLocalizedText() -> void:
	title = getLocalizedTitle()
	if get_meta("output_summaries", []).is_empty():
		tooltip_text = getTooltip()
	else:
		_update_data_tooltip()
	_refresh_connector_labels()

func _refresh_connector_labels() -> void:
	var meta := getMeta()
	var outs = meta.get("outs", [])
	var row_index := 0
	for child in get_children():
		var row := child as LoomPortRow
		if row == null:
			continue
		if row_index < num_in_ports and not row.port_info.is_empty():
			row.in_label.text = _localized_node_text(str(row.port_info.get("label", "")))
		elif row_index >= num_in_ports:
			row.in_label.text = ""
		if row_index < outs.size() and outs[row_index]:
			row.out_label.text = _localized_node_text(str(outs[row_index].get("label", "")))
		else:
			row.out_label.text = ""
		row_index += 1

func _localized_node_text(text: String) -> String:
	if text.is_empty():
		return text
	return LoomI18n.tn(text)

# --- Drawing -------------------------------------------------------------------------------

func _on_draw() -> void:
	if _element != null and _element.has_method( "widget_draw" ) and _element.widget_draw( self ):
		return
	if not settings:
		return
	if node_template != "reroute":
		LoomStyle.draw_node_shading( self, _header_color )
	if err:
		# The error message hangs under the node.
		var text_size : float = 16 * ui_scale
		draw_string( ThemeDB.fallback_font, Vector2( 0, size.y + text_size ), err, HORIZONTAL_ALIGNMENT_LEFT, -1, int( text_size ) )
	_draw_state_marks()
	draw_style_box( _HANDLE_STYLE, Rect2( ( size.x - 22.0 * ui_scale ) / 2.0, size.y - 3.0 * ui_scale, 22.0 * ui_scale, 3.0 * ui_scale ) )
	_draw_exec_badge()

# Small bar centred on the bottom edge.
static var _HANDLE_STYLE := _make_handle_style()

static func _make_handle_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color( 1.0, 1.0, 1.0, 0.07 )
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	return style

# Yellow dot on the top-left corner while the Data Inspector shows this node,
# cyan dot on the top-right corner while its debug draw is on. Divided by
# self_modulate so they keep their colour on a tinted node.
func _draw_state_marks() -> void:
	var radius : float = marker_radius * ui_scale
	if settings.inspect_enabled:
		draw_circle( Vector2.ZERO, radius, Color.YELLOW / self_modulate )
	if settings.debug_enabled:
		draw_circle( Vector2( size.x, 0 ), radius, Color.CYAN / self_modulate )

# Execution time of the last evaluation in the bottom-right corner of the
# body: hidden up to 100 µs, faint in µs, muted in ms, orange from 10 ms.
func _draw_exec_badge() -> void:
	var usec : int = get_meta( "exec_time_usec", 0 )
	if usec <= 100:
		return
	var text : String
	var ink : Color
	if usec < 1000:
		text = "%d µs" % usec
		ink = Color( LoomStyle.MUTED, 0.5 )
	else:
		text = "%.1f ms" % ( usec / 1000.0 )
		ink = Color( 1.0, 0.6, 0.2, 0.9 ) if usec >= 10000 else Color( LoomStyle.MUTED, 0.75 )
	var font := ThemeDB.fallback_font
	var font_size := int( 9 * ui_scale )
	var width := font.get_string_size( text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size ).x
	draw_string( font, Vector2( size.x - width - 10 * ui_scale, size.y - 6.0 * ui_scale ), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink )

# --- Ports ----------------------------------------------------------------------------------

## Draws every port as a ring, filled once a wire is attached (LoomRerouteWidget draws its own).
func _draw_port(slot_index: int, port_position: Vector2i, left: bool, color: Color) -> void:
	LoomStyle.draw_port(self, Vector2(port_position), color, _wired_slots(left).has(slot_index))

## Slot indices of this node with a wire attached on the left (inputs) or right (outputs) side.
func _wired_slots(left: bool) -> Dictionary:
	var frame := Engine.get_process_frames()
	if frame != _wired_frame:
		_wired_frame = frame
		_wired_in = {}
		_wired_out = {}
		var graph := get_parent() as GraphEdit
		if graph != null:
			for connection in graph.get_connection_list_from_node(name):
				if StringName(connection.to_node) == name:
					_wired_in[get_input_port_slot(int(connection.to_port))] = true
				if StringName(connection.from_node) == name:
					_wired_out[get_output_port_slot(int(connection.from_port))] = true
	return _wired_in if left else _wired_out

var _wired_frame := -1
var _wired_in := {}
var _wired_out := {}

## (Re)builds the port rows from the element's metadata and exposed parameters,
## keeping existing wires on parameter ports, then calls the element's
## widget_init hook.
##
## Rows hold the flow inputs, then the exposed parameters (all of them while
## show_disconnected_inputs is on, else only those marked connected), on the
## left, and the outputs on the right; row i is slot i. Links into an input are
## matched by the input's name, so an input that moves to another slot keeps
## its links. Without an editor (a widget being created) only the flow inputs
## get rows.
func initFromScript():
	var meta := getMeta()
	var trace : bool = meta.get( "trace", false )
	var ins : Array = meta.get( "ins", [] )
	var outs : Array = meta.get( "outs", [] )
	var all_params : Array = getExposedParams()
	var editor = getEditor()

	var params : Array = _shown_params( all_params ) if editor else []
	var linked := _take_links_of_moving_inputs( editor, ins + params ) if editor else {}
	if trace:
		print( "%s initFromScript: editor %s, show_disconnected_inputs %s, %d of %d parameters shown, ports by name %s" % [ name, editor, show_disconnected_inputs, params.size(), all_params.size(), args_ports_by_name ] )
	if editor:
		_drop_links_to_removed_ports( editor, ins.size(), outs.size() )

	num_in_ports = ins.size() + params.size()
	num_out_ports = outs.size()
	num_ports = maxi( num_in_ports, num_out_ports )
	_remove_rows()
	args_ports_by_name = _build_rows( ins + params, outs, linked, trace )
	if not all_params.is_empty():
		var options := LoomPortOptions.new()
		options.set_expanded( show_disconnected_inputs )
		options.expanded_changed.connect( nodeOptionsChanged )
		add_child( options )
	# Let the graph lay the node out again at its new size.
	size = get_combined_minimum_size()
	if trace:
		for input_name in args_ports_by_name:
			print( "  %s : %s" % [ input_name, args_ports_by_name[ input_name ] ] )

	if editor:
		_relink_moved_inputs( editor, linked )
		editor.refreshSignalsInputArgs( self )

	_built_port_signature = _signature_from( meta, all_params )
	_built_num_flow_ins = ins.size()
	_built_num_outs = outs.size()
	if _element != null and _element.has_method( "widget_init" ):
		_element.widget_init( self )

# The links into every named input, by input name ({ port, sources }). Links
# of an input whose slot changes (or that goes away) are unplugged so the
# rebuild can plug them into the input's new slot; links of an input that
# keeps its slot stay as they are, in their order.
func _take_links_of_moving_inputs( editor, new_inputs : Array ) -> Dictionary:
	var new_slots := {}
	for idx in range( new_inputs.size() ):
		var port_info : Dictionary = new_inputs[ idx ]
		new_slots[ port_info.get( "name", port_info.get( "label" ) ) ] = idx
	var linked := {}
	for input_name in args_ports_by_name:
		var port : int = args_ports_by_name[ input_name ].port
		# A copy: disconnecting edits the editor's own list of sources.
		var sources : Array = editor.get_connected_sources( name, port ).duplicate()
		if sources.is_empty():
			continue
		linked[ input_name ] = { "port": port, "sources": sources }
		if new_slots.get( input_name, -1 ) != port:
			for source in sources:
				editor.disconnect_nodes( source[0], source[1], name, port )
	return linked

# The exposed parameters that get a row.
func _shown_params( all_params : Array ) -> Array:
	if show_disconnected_inputs:
		return all_params
	var shown := []
	for param in all_params:
		var known = args_ports_by_name.get( param.name )
		if known != null and known.connected:
			shown.append( param )
	return shown

# Plugs the links of inputs that moved into their new slot. Links of an input
# that no longer exists (a mode setting removed it) stay unplugged. The node
# is marked for re-evaluation whenever it had input links, and the graph for
# saving.
func _relink_moved_inputs( editor, linked : Dictionary ) -> void:
	for input_name in linked:
		var entry = args_ports_by_name.get( input_name )
		if entry != null and entry.port != linked[ input_name ].port:
			for source in linked[ input_name ].sources:
				editor.connect_nodes( source[0], source[1], name, entry.port )
		editor.queueSave()
	if not linked.is_empty():
		dirty = true

# Frees every child but the debug draw helper (port rows, the options strip and
# whatever widget_init hooks added) and clears the slots.
func _remove_rows() -> void:
	clear_all_slots()
	for child in get_children():
		if child != draw_debug:
			remove_child( child )
			child.queue_free()

# One LoomPortRow per port; returns the new args_ports_by_name (input name ->
# { port, connected }, connected meaning the input had links before).
func _build_rows( inputs : Array, outs : Array, linked : Dictionary, trace : bool ) -> Dictionary:
	var ports_by_name := {}
	for idx in range( num_ports ):
		var row := LoomPortRow.new()
		add_child( row )
		row.custom_minimum_size.y = PORT_ROW_HEIGHT
		for label in [ row.in_label, row.out_label ]:
			LoomStyle.style_port_label( label )
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.in_label.text = ""
		row.out_label.text = ""
		if idx < inputs.size():
			var port_info : Dictionary = inputs[ idx ]
			var input_name = port_info.get( "name", port_info.get( "label" ) )
			row.in_label.text = _localized_node_text( str( port_info.get( "label", "" ) ) )
			set_slot_enabled_left( idx, true )
			var in_type := _port_data_type( port_info, false )
			if in_type != LoomData.DataType.Invalid:
				set_slot_color_left( idx, LoomNodeBase.getColorForFlowDataType( in_type ) )
				set_slot_type_left( idx, in_type )
			port_info.port = idx
			row.port_info = port_info
			ports_by_name[ input_name ] = { "port": idx, "connected": linked.has( input_name ) }
			if trace:
				print( "%s : input %s on slot %d" % [ name, input_name, idx ] )
		if idx < outs.size() and outs[ idx ]:
			row.out_label.text = _localized_node_text( str( outs[ idx ].get( "label", "" ) ) )
			set_slot_enabled_right( idx, true )
			var out_type := _port_data_type( outs[ idx ], true )
			if out_type != LoomData.DataType.Invalid:
				set_slot_color_right( idx, LoomNodeBase.getColorForFlowDataType( out_type ) )
				set_slot_type_right( idx, out_type )
	return ports_by_name

## Row height of every port (the node design's port pitch).
const PORT_ROW_HEIGHT := 26

# A port's data type: its declared data_type, else the one of its GDScript
# `type`, else (outputs only) the node's data_type setting.
func _port_data_type( port_info : Dictionary, is_output : bool ) -> int:
	var declared = port_info.get( "data_type" )
	var data_type : int = declared if declared is int else LoomData.DataType.Invalid
	if data_type == LoomData.DataType.Invalid and port_info.has( "type" ):
		data_type = LoomNodeBase.getFlowDataTypeFromGdScriptType( port_info.type )
	if data_type == LoomData.DataType.Invalid and is_output and _outputs_follow_data_type_setting():
		data_type = settings.data_type
	return data_type

## Disconnects links into flow inputs [num_ins, previous count) and out of
## outputs [num_outs, previous count). Only runs after a first build.
func _drop_links_to_removed_ports( flow_editor, num_ins : int, num_outs : int ) -> void:
	var dropped := false
	if _built_num_flow_ins > num_ins:
		for port in range( num_ins, _built_num_flow_ins ):
			for conn in flow_editor.get_connected_sources( name, port ).duplicate():
				flow_editor.disconnect_nodes( conn[0], conn[1], name, port )
				dropped = true
	if _built_num_outs > num_outs and "gedit" in flow_editor and flow_editor.gedit != null:
		for conn in flow_editor.gedit.get_connection_list():
			if conn.from_node == name and conn.from_port >= num_outs:
				flow_editor.disconnect_nodes( conn.from_node, conn.from_port, conn.to_node, conn.to_port )
				dropped = true
	if dropped and flow_editor.has_method( "queueSave" ):
		flow_editor.queueSave()

## Marks each named input connected or not from the editor's current links.
func refreshConnectionFlags( ):
	var editor = getEditor()
	if editor == null:
		return
	for input_name in args_ports_by_name:
		var entry = args_ports_by_name[ input_name ]
		entry.connected = editor.is_node_port_connected( name, entry.port )

func nodeOptionsChanged( expanded : bool ):
	if show_disconnected_inputs == expanded:
		return
	show_disconnected_inputs = expanded
	refreshConnectionFlags( )
	initFromScript()
	setupDrawDebug()
