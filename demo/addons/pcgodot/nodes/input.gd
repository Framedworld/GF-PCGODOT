@tool
extends LoomNodeBase

## Graph input: puts the value of one graph parameter (or, as the "Inputs"
## node, of every parameter) on its output port.

func _init():
	meta_node = {
		"title" : "Input",
		"settings" : LoomInputNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Input", "graph parameter"],
		"category" : "Input",
		"tooltip" : "Makes a parameter of the graph available inside it: the value its owner node (or the calling graph) supplies, or the parameter's default.",
		"auto_register" : true,
		"hide_inputs" : true
	}

func is_multi_port() -> bool:
	if node_template == "input":
		if settings and settings.name != "in_val" and settings.name != "":
			return false
		return true
	return false

func getMeta() -> Dictionary:
	if is_multi_port():
		var outs = []
		var editor = getEditor()
		if editor and editor.current_resource:
			for param in editor.current_resource.in_params:
				if param:
					outs.append({
						"label": param.name,
						"data_type": param.data_type
					})
		meta_node.outs = outs
		meta_node.title = "Inputs"
	else:
		meta_node.title = "Input"
		if settings:
			meta_node.outs = [{ "label" : settings.name, "data_type" : settings.data_type }]
		else:
			meta_node.outs = [{ "label" : "Out", "data_type" : LoomData.DataType.Float }]
	return meta_node

func getTitle() -> String:
	if is_multi_port():
		return "Inputs"
	return settings.name

# --- Widget hooks (see node.gd) -----------------------------------------------

func widget_refresh(widget):
	if is_multi_port():
		return
	if widget.is_slot_enabled_right( 0 ):
		var color := getColorForFlowDataType( settings.data_type )
		widget.set_slot_color_right( 0, color )

func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	if prop_name == "data_type" or prop_name == "name":
		refreshFromSettings()

func widget_ready(_widget):
	if is_multi_port():
		var editor = getEditor()
		if editor and editor.current_resource:
			if not editor.current_resource.in_params_changed.is_connected(_on_in_params_changed):
				editor.current_resource.in_params_changed.connect(_on_in_params_changed)
			initFromScript()

func widget_exit_tree(_widget):
	if is_multi_port():
		var editor = getEditor()
		if editor and editor.current_resource:
			if editor.current_resource.in_params_changed.is_connected(_on_in_params_changed):
				editor.current_resource.in_params_changed.disconnect(_on_in_params_changed)

func _on_in_params_changed():
	initFromScript()

func widget_init(widget):
	if is_multi_port():
		var spacer = Control.new()
		spacer.custom_minimum_size.y = 4
		widget.add_child(spacer)
		
		var btn = Button.new()
		btn.text = "+ Add Input Parameter"
		btn.alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_CENTER
		btn.add_theme_font_size_override("font_size", 10)
		if not btn.pressed.is_connected(_on_add_input_pressed_deferred):
			btn.pressed.connect(_on_add_input_pressed_deferred)
		widget.add_child(btn)

func _on_add_input_pressed_deferred():
	call_deferred("_on_add_input_pressed")

func _on_add_input_pressed():
	var editor = getEditor()
	if editor and editor.current_resource:
		var index = 1
		var uname = "in_val"
		while editor._has_input_node_named(uname) or _has_in_param_named(editor.current_resource, uname):
			uname = "in_val_%d" % index
			index += 1
			
		var new_input = LoomGraphParameter.new()
		new_input.name = uname
		new_input.data_type = LoomData.DataType.Float
		editor.current_resource.in_params.append( new_input )
		if editor.has_method("notifyGraphParametersEdited"):
			editor.call_deferred("notifyGraphParametersEdited", "in_params")
		else:
			editor.current_resource.in_params_changed.emit()
			editor.call_deferred("queueSave")

func _has_in_param_named(res, uname: String) -> bool:
	for param in res.in_params:
		if param and param.name == uname:
			return true
	return false

func execute( ctx : LoomData.EvaluationContext ):
	if not ctx.graph:
		return
	var declared : Array = ctx.graph.in_params
	if is_multi_port():
		# One output port per declared parameter, in declaration order.
		for port in declared.size():
			var param = declared[port]
			if not param:
				continue
			var data := _data_for_param( ctx, param, param.name, "input parameter" )
			if data != null:
				set_output( port, data )
		return

	if declared.is_empty():
		setError( "Graph does not define any input" )
		return
	var wanted = ctx.graph.findInParamByName( settings.name )
	if not wanted:
		setError( "%s is not a valid input name of the flow graph" % settings.name )
		return
	var single := _data_for_param( ctx, wanted, settings.name, "input" )
	if single != null:
		set_output( 0, single )

## The Data a graph parameter puts on its port, or null after reporting that
## its stream cannot be created (`role` names the parameter in that message).
## In order of preference: the data recorded for it when the graph was opened
## from a Subgraph or Loop node, a Data the owner passes for it, a plain value
## of the right type the owner passes, the parameter's default value. Plain
## values travel as a one-element stream called `stream_name`.
func _data_for_param( ctx : LoomData.EvaluationContext, param, stream_name : String, role : String ) -> LoomData.Data:
	var carrier := LoomData.Data.new()
	var slot = carrier.addStream( stream_name, param.data_type )
	if slot == null:
		setError( "Failed to create stream for %s '%s' (data_type %d)" % [ role, stream_name, param.data_type ] )
		return null
	var recorded := _data_fixture_for_input( ctx, param.name, param.data_type )
	if recorded != null:
		return recorded

	var value = param.get_default_value()
	var supplied : Dictionary = _owner_args( ctx )
	if supplied.has( param.name ):
		var given = supplied[param.name]
		if given is LoomData.Data:
			var adapted := _normalize_input_data( given, param.name, param.data_type )
			if adapted != null:
				return adapted
		elif LoomNodeBase.valueMatchesFlowDataType( given, param.data_type ):
			value = given
	slot.resize( 1 )
	LoomData.Data.writeValue( slot, 0, value, param.data_type )
	return carrier

# Graph input values of the evaluation's host. ctx.owner may be null or a plain
# Node3D without `args` (only LoomGraphNode3D carries them).
func _owner_args(ctx: LoomData.EvaluationContext) -> Dictionary:
	if ctx == null or ctx.owner == null:
		return {}
	var owner_args = ctx.owner.get("args")
	return owner_args if owner_args is Dictionary else {}

func _data_fixture_for_input(ctx: LoomData.EvaluationContext, input_name: String, input_type: LoomData.DataType) -> LoomData.Data:
	if ctx.owner == null:
		return null
	if not ctx.owner.has_meta("flow_debug_graph") or not ctx.owner.has_meta("flow_debug_input_data_map"):
		return null
	if not _debug_graph_matches(ctx.owner, ctx.graph):
		return null
	var data_map: Dictionary = ctx.owner.get_meta("flow_debug_input_data_map")
	var data_value = data_map.get(input_name, null)
	if not (data_value is LoomData.Data):
		return null
	return _normalize_input_data(data_value, input_name, input_type)

func _debug_graph_matches(owner: Object, graph: LoomGraphResource) -> bool:
	if owner == null or graph == null:
		return false
	var debug_graph = owner.get_meta("flow_debug_graph", null)
	if debug_graph == graph:
		return true
	var graph_path := String(graph.resource_path)
	if graph_path.is_empty():
		return false
	var debug_path := String(owner.get_meta("flow_debug_graph_path", ""))
	if not debug_path.is_empty() and debug_path == graph_path:
		return true
	if debug_graph is LoomGraphResource:
		var debug_graph_path := String(debug_graph.resource_path)
		return not debug_graph_path.is_empty() and debug_graph_path == graph_path
	return false

func _normalize_input_data(data: LoomData.Data, input_name: String, input_type: LoomData.DataType) -> LoomData.Data:
	var target := LoomData.Data.new()
	for stream_name in data.streams:
		var stream = data.streams[stream_name]
		target.registerStream(stream_name, stream.container, stream.data_type)
	# Tags, per-data attributes, kind and shape come along with the streams.
	target.copy_meta_from(data)
	if target.hasStreamOfType(input_name, input_type):
		return target
	if not target.hasStream(input_name):
		var preferred_stream = _first_stream_of_type(data, input_type)
		if preferred_stream != null:
			target.registerStream(input_name, preferred_stream.container, preferred_stream.data_type)
	if target.hasStreamOfType(input_name, input_type):
		return target
	if _has_any_stream_of_type(target, input_type):
		return target
	return null

func _first_stream_of_type(data: LoomData.Data, input_type: LoomData.DataType):
	if data.last_added_stream_name != "":
		var last_stream = data.findStream(data.last_added_stream_name)
		if last_stream != null and last_stream.data_type == input_type:
			return last_stream
	for stream in data.streams.values():
		if stream.data_type == input_type:
			return stream
	return null

func _has_any_stream_of_type(data: LoomData.Data, input_type: LoomData.DataType) -> bool:
	for stream in data.streams.values():
		if stream.data_type == input_type:
			return true
	return false
