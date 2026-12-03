extends Node
class_name LoomNodeDebugDraw
## The viewport side of a node's debug toggle (D): draws the node's inspected
## output into the edited 3D scene, straight through the RenderingServer (no
## scene nodes are added to the user's scene).
##
## Two layers:
##  - point cubes: one MultiMesh instance per point, coloured by a modulation
##    stream (see compute_point_colors()), plus one slightly larger cube in the
##    selection colour over the row picked in the Data Inspector;
##  - debug lines: spatial shapes (splines, boxes, spheres, surfaces,
##    composites) and per-point bounds boxes, built by LoomDebugShapes and
##    uploaded as one PRIMITIVE_LINES mesh with vertex colours.
##
## Every rendering resource is freed when the helper leaves the tree or is
## deleted, and a layer with nothing to show is emptied rather than left with
## the previous evaluation's geometry.

## The widget whose output is drawn.
var node : LoomNodeWidget

## The 3D world the drawing goes to (see _resolve_debug_scenario()).
var scenario_rid : RID
## Point cubes: the MultiMesh and the instance placing it in the scenario.
var multimesh_rid : RID
var instance_rid : RID
var mesh_resource : Mesh = preload( "res://addons/pcgodot/resources/unit_cube.tres" )
## Colour of the inspected row's cube and bounds box.
var selection_color := Color.MAGENTA

## Debug lines: the mesh, its instance and its material.
var lines_mesh_rid : RID
var lines_instance_rid : RID
var lines_material : StandardMaterial3D
## What the last setupDraw() drew as lines (LoomDebugShapes.Lines), or null.
var last_lines = null

# The highlight cube is this much larger than the row's own cube.
const _SELECTION_GROWTH := 1.01

# Point colours computed for this setupDraw()'s bounds boxes, reused for the
# cubes so a bad debug_modulate_by is reported once.
var _line_point_colors := PackedColorArray()
var _line_point_colors_for : LoomData.Data = null
# _cubes_signature() of the cubes on screen ([] when none).
var _drawn_cubes : Array = []

func _ready() -> void:
	scenario_rid = _resolve_debug_scenario()

func _exit_tree() -> void:
	_release_all()

func _notification( what : int ) -> void:
	# A helper freed without ever leaving a tree (its widget was never added to
	# a graph) still owns rendering resources.
	if what == NOTIFICATION_PREDELETE:
		_release_all()

func _release_all() -> void:
	cleanup_multimesh_direct()
	cleanup_lines_direct()

# --- Entry point ----------------------------------------------------------------------

## Redraws the node's debug output (settings.debug_bulk / debug_output) when its
## debug toggle is on and the node is enabled.
func setupDraw() -> void:
	var s : LoomNodeSettings = node.settings
	if not s.debug_enabled or s.disabled:
		return
	_sync_instance_scenario()
	var out_data := _debug_output( s )
	if out_data == null:
		_trace( "no output to draw" )
		_release_all()
		return
	var has_points := out_data.hasStream( LoomData.AttrPosition )
	_setup_lines( out_data, has_points )
	if not has_points:
		# Shape-only Data: the lines are the whole debug draw.
		_clear_cubes()
		if out_data.shape == null:
			_trace( "the output has neither points nor a shape" )
		return
	var transforms := out_data.getTransformsStream()
	if transforms == null:
		_trace( "the output has no position/rotation/size streams" )
		_clear_cubes()
		return
	_upload_cubes( out_data, transforms )

# Clamps the debug bulk and output indices to what the node produced and
# returns that Data, or null when there is none.
func _debug_output( s : LoomNodeSettings ) -> LoomData.Data:
	var bulks : Array = node.generated_bulks
	s.debug_bulk = clampi( s.debug_bulk, 0, maxi( 0, bulks.size() - 1 ) )
	if s.debug_bulk >= bulks.size():
		return null
	var outputs : int = bulks[ s.debug_bulk ].size()
	s.debug_output = clampi( s.debug_output, 0, outputs - 1 )
	if s.debug_output < 0:
		return null
	return node.get_bulk_output( s.debug_bulk, s.debug_output )

func _trace( message : String ) -> void:
	if node.settings.trace:
		print( "Debug.Draw %s: %s" % [ node.name, message ] )

# --- Point cubes ---------------------------------------------------------------------

func cleanup_multimesh_direct() -> void:
	if instance_rid.is_valid():
		RenderingServer.free_rid( instance_rid )
	if multimesh_rid.is_valid():
		RenderingServer.free_rid( multimesh_rid )
	instance_rid = RID()
	multimesh_rid = RID()
	_drawn_cubes = []

## Creates the cube MultiMesh and its instance (with no cubes yet) when missing.
func create_multimesh_direct() -> void:
	if multimesh_rid.is_valid() and instance_rid.is_valid():
		return
	cleanup_multimesh_direct()
	_sync_instance_scenario()
	multimesh_rid = RenderingServer.multimesh_create()
	RenderingServer.multimesh_set_mesh( multimesh_rid, mesh_resource.get_rid() )
	instance_rid = RenderingServer.instance_create2( multimesh_rid, scenario_rid ) if scenario_rid.is_valid() else RenderingServer.instance_create()
	if not scenario_rid.is_valid():
		RenderingServer.instance_set_base( instance_rid, multimesh_rid )
		_trace( "no 3D scenario to draw into" )
	RenderingServer.instance_set_transform( instance_rid, Transform3D.IDENTITY )

func _clear_cubes() -> void:
	_drawn_cubes = []
	if multimesh_rid.is_valid():
		RenderingServer.multimesh_allocate_data( multimesh_rid, 0, RenderingServer.MULTIMESH_TRANSFORM_3D, true )

# What the cubes on screen were built from: when a redraw asks for the same
# cubes (a Data Inspector row click), only the highlight cube moves.
func _cubes_signature( out_data : LoomData.Data, count : int ) -> Array:
	var s : LoomNodeSettings = node.settings
	return [ out_data, count, s.debug_mode, s.debug_scale, s.debug_color, s.debug_modulate_by ]

func _upload_cubes( out_data : LoomData.Data, transforms : LoomData.TransformsStream ) -> void:
	var count := mini( transforms.positions.size(), mini( transforms.eulers.size(), transforms.sizes.size() ) )
	var row : int = node.debug_row
	var highlighted := row >= 0 and row < count
	var total := count + ( 1 if highlighted else 0 )
	var signature := _cubes_signature( out_data, count )
	create_multimesh_direct()
	var allocated := RenderingServer.multimesh_get_instance_count( multimesh_rid )
	if signature == _drawn_cubes and allocated == total:
		_line_point_colors_for = null
		_line_point_colors = PackedColorArray()
		if highlighted:
			_place_highlight( transforms, row, count )
		return
	if allocated != total:
		RenderingServer.multimesh_allocate_data( multimesh_rid, total, RenderingServer.MULTIMESH_TRANSFORM_3D, true )
	var started := Time.get_ticks_usec()
	# One loop per mode, everything it reads in locals: this runs per point.
	var mm := multimesh_rid
	var origins := transforms.positions
	var degrees := transforms.eulers
	if node.settings.debug_mode == LoomNodeSettings.eDebugMode.ABSOLUTE:
		var fixed := Vector3.ONE * node.settings.debug_scale
		for idx in range( count ):
			RenderingServer.multimesh_instance_set_transform( mm, idx, Transform3D( Basis.from_euler( degrees[idx] * PI / 180.0 ).scaled( fixed ), origins[idx] ) )
	else:
		var extents := transforms.sizes
		for idx in range( count ):
			RenderingServer.multimesh_instance_set_transform( mm, idx, Transform3D( Basis.from_euler( degrees[idx] * PI / 180.0 ), origins[idx] ).scaled_local( extents[idx] ) )
	if node.settings.trace:
		print( "Debug.Loop: %f (%d)" % [ Time.get_ticks_usec() - started, count ] )
	var colors := _cube_colors( out_data, count )
	for idx in range( count ):
		RenderingServer.multimesh_instance_set_color( mm, idx, colors[idx] )
	if highlighted:
		_place_highlight( transforms, row, count )
	_drawn_cubes = signature

# One cube, as the loops in _upload_cubes() place it. EXTENDS: the point's
# rotation and size. ABSOLUTE: its rotation and a fixed debug_scale.
func _cube_transform( transforms : LoomData.TransformsStream, idx : int ) -> Transform3D:
	var rotation := Basis.from_euler( transforms.eulers[idx] * PI / 180.0 )
	if node.settings.debug_mode == LoomNodeSettings.eDebugMode.ABSOLUTE:
		return Transform3D( rotation.scaled( Vector3.ONE * node.settings.debug_scale ), transforms.positions[idx] )
	return Transform3D( rotation, transforms.positions[idx] ).scaled_local( transforms.sizes[idx] )

# The extra cube after the points: the selected row's cube, slightly larger,
# in the selection colour.
func _place_highlight( transforms : LoomData.TransformsStream, row : int, slot : int ) -> void:
	var grown := _cube_transform( transforms, row ).scaled_local( Vector3.ONE * _SELECTION_GROWTH )
	RenderingServer.multimesh_instance_set_transform( multimesh_rid, slot, grown )
	RenderingServer.multimesh_instance_set_color( multimesh_rid, slot, selection_color )

# One colour per cube: the bounds boxes' colours when this draw computed them,
# else compute_point_colors(). A modulation stream shorter than the points
# leaves the remaining cubes in debug_color.
func _cube_colors( out_data : LoomData.Data, count : int ) -> PackedColorArray:
	var colors : PackedColorArray = _line_point_colors if _line_point_colors_for == out_data else compute_point_colors( out_data )
	_line_point_colors_for = null
	_line_point_colors = PackedColorArray()
	var known := colors.size()
	if known < count:
		colors.resize( count )
		for idx in range( known, count ):
			colors[idx] = node.settings.debug_color
	return colors

## Colour of each point cube: grey levels of the modulation stream (see
## _debug_modulation_stream), or debug_color for every point. With a
## modulation stream shorter than the Data, only its entries are coloured
## (the array is that long).
func compute_point_colors( out_data : LoomData.Data ) -> PackedColorArray:
	var instance_count := out_data.size()
	var stream = _debug_modulation_stream( out_data )
	if stream != null:
		var intensities := _stream_to_intensities( stream, instance_count )
		if not intensities.is_empty():
			return grayscale_colors( intensities, node.settings.debug_color.a )
	var out := PackedColorArray()
	out.resize( instance_count )
	out.fill( node.settings.debug_color )
	return out

# The stream the cubes are shaded by: debug_modulate_by when set (an error on
# the node when it is missing or of a type that cannot modulate), else the last
# stream added, else a well-known attribute, else the first usable stream.
func _debug_modulation_stream( out_data : LoomData.Data ):
	var explicit_name := String( node.settings.debug_modulate_by ).strip_edges()
	if explicit_name != "":
		var stream = out_data.findStream( explicit_name )
		if stream == null:
			node.setError( "Attribute %s not found for debug modulation" % explicit_name )
			return null
		if not _can_modulate_stream( stream ):
			node.setError( "Attribute %s must be bool, int, float, vector, or color to modulate debug" % explicit_name )
			return null
		return stream
	var candidates : Array = []
	var last_name := String( out_data.last_added_stream_name )
	if last_name != "" and not _is_debug_bookkeeping_stream( last_name ):
		candidates.append( last_name )
	candidates.append_array( PREFERRED_MODULATION_STREAMS )
	for stream_name in candidates:
		var stream = out_data.findStream( stream_name )
		if stream != null and _can_modulate_stream( stream ):
			return stream
	for stream_name in out_data.streams:
		var stream = out_data.streams[ stream_name ]
		if stream != null and not _is_debug_bookkeeping_stream( String( stream_name ) ) and _can_modulate_stream( stream ):
			return stream
	return null

## Attributes tried, in order, when neither debug_modulate_by nor the last
## added stream can shade the cubes.
const PREFERRED_MODULATION_STREAMS := [ "density", "weight", "noise", "value", "type" ]

## Types the debug draw can modulate by: numbers by value, vectors by length,
## colours by luminance.
const MODULATION_TYPES := [
	LoomData.DataType.Bool, LoomData.DataType.Int, LoomData.DataType.Float,
	LoomData.DataType.Int64, LoomData.DataType.Double,
	LoomData.DataType.Vector, LoomData.DataType.Vector2, LoomData.DataType.Vector4,
	LoomData.DataType.Quaternion, LoomData.DataType.Color,
]

static func _can_modulate_stream( stream ) -> bool:
	return MODULATION_TYPES.has( int( stream.data_type ) )

static func _stream_to_intensities( stream, instance_count : int ) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	var count : int = mini( instance_count, stream.container.size() )
	values.resize( count )
	match int( stream.data_type ):
		LoomData.DataType.Bool, LoomData.DataType.Int, LoomData.DataType.Float, LoomData.DataType.Int64, LoomData.DataType.Double:
			for idx in range( count ):
				values[idx] = _safe_float( stream.container[idx] )
		LoomData.DataType.Vector:
			for idx in range( count ):
				var v : Vector3 = stream.container[idx]
				values[idx] = v.length()
		LoomData.DataType.Vector2:
			for idx in range( count ):
				var v2 : Vector2 = stream.container[idx]
				values[idx] = _safe_float( v2.length() )
		LoomData.DataType.Vector4, LoomData.DataType.Quaternion:
			for idx in range( count ):
				var v4 : Vector4 = stream.container[idx]
				values[idx] = _safe_float( v4.length() )
		LoomData.DataType.Color:
			for idx in range( count ):
				var c : Color = stream.container[idx]
				values[idx] = c.get_luminance()
		_:
			return PackedFloat32Array()
	return values

## Grey level per value: the values normalised to their range (or clamped to
## 0..1 when they are all equal), mapped to 0.08..1, with `alpha`.
static func grayscale_colors( values : PackedFloat32Array, alpha : float ) -> PackedColorArray:
	var out := PackedColorArray()
	if values.is_empty():
		return out
	var low := INF
	var high := -INF
	for value in values:
		low = minf( low, value )
		high = maxf( high, value )
	var span := high - low
	out.resize( values.size() )
	for idx in range( values.size() ):
		var level : float = ( values[idx] - low ) / span if span > 0.00001 else clampf( values[idx], 0.0, 1.0 )
		var gray := lerpf( 0.08, 1.0, clampf( level, 0.0, 1.0 ) )
		out[idx] = Color( gray, gray, gray, alpha )
	return out

static func _safe_float( value ) -> float:
	var numeric := float( value )
	return 0.0 if is_nan( numeric ) or is_inf( numeric ) else numeric

const _BOOKKEEPING_STREAMS := [ "roomid", "index", "source_index", "parent_index", "offset_index" ]

# Streams that describe the points themselves rather than a value worth shading.
func _is_debug_bookkeeping_stream( stream_name : String ) -> bool:
	var lower := stream_name.to_lower()
	return lower == String( LoomData.AttrPosition ) or lower == String( LoomData.AttrRotation ) \
		or lower == String( LoomData.AttrSize ) or lower in _BOOKKEEPING_STREAMS

# --- Debug lines ------------------------------------------------------------------------

func cleanup_lines_direct() -> void:
	if lines_instance_rid.is_valid():
		RenderingServer.free_rid( lines_instance_rid )
	if lines_mesh_rid.is_valid():
		RenderingServer.free_rid( lines_mesh_rid )
	lines_instance_rid = RID()
	lines_mesh_rid = RID()
	last_lines = null

## Uploads `lines` (LoomDebugShapes.Lines) as the node's debug line mesh.
## Empty lines free the mesh.
func upload_lines( lines ) -> void:
	if lines == null or lines.points.is_empty():
		cleanup_lines_direct()
		last_lines = lines
		return
	if lines_mesh_rid.is_valid():
		RenderingServer.mesh_clear( lines_mesh_rid )
	else:
		lines_mesh_rid = RenderingServer.mesh_create()
	var arrays := []
	arrays.resize( Mesh.ARRAY_MAX )
	arrays[ Mesh.ARRAY_VERTEX ] = lines.points
	arrays[ Mesh.ARRAY_COLOR ] = lines.colors
	RenderingServer.mesh_add_surface_from_arrays( lines_mesh_rid, RenderingServer.PRIMITIVE_LINES, arrays )
	RenderingServer.mesh_surface_set_material( lines_mesh_rid, 0, _line_material().get_rid() )
	if not lines_instance_rid.is_valid():
		lines_instance_rid = RenderingServer.instance_create()
		RenderingServer.instance_set_base( lines_instance_rid, lines_mesh_rid )
		RenderingServer.instance_set_transform( lines_instance_rid, Transform3D.IDENTITY )
	if scenario_rid.is_valid():
		RenderingServer.instance_set_scenario( lines_instance_rid, scenario_rid )
	last_lines = lines

func _line_material() -> StandardMaterial3D:
	if lines_material == null:
		lines_material = StandardMaterial3D.new()
		lines_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lines_material.vertex_color_use_as_albedo = true
		lines_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return lines_material

## Options LoomDebugShapes.build_for_data() gets from the node's debug
## settings: debug_color for shapes, the point cube colours (modulation) for
## bounds boxes, bounds boxes only in EXTENDS mode, the inspected row.
func line_options( out_data : LoomData.Data, has_points : bool ) -> Dictionary:
	var s = node.settings
	var extends_mode : bool = s.debug_mode == LoomNodeSettings.eDebugMode.EXTENDS
	var draw_bounds := extends_mode and has_points and LoomDebugShapes.has_point_bounds( out_data )
	return {
		"color": s.debug_color,
		"draw_point_bounds": draw_bounds,
		"point_colors": _point_colors_for_lines( out_data ) if draw_bounds else PackedColorArray(),
		"selected_row": node.debug_row,
		"selection_color": selection_color,
	}

func _point_colors_for_lines( out_data : LoomData.Data ) -> PackedColorArray:
	_line_point_colors = compute_point_colors( out_data )
	_line_point_colors_for = out_data
	return _line_point_colors

func _setup_lines( out_data : LoomData.Data, has_points : bool ) -> void:
	var lines = LoomDebugShapes.build_for_data( out_data, line_options( out_data, has_points ) )
	if node.settings.trace and lines.truncated:
		print( "Debug.Lines truncated: %s" % ", ".join( lines.notes ) )
	upload_lines( lines )

# --- Scenario -------------------------------------------------------------------------------

# Follows the edited scene: the cubes and lines move to its world when it changed.
func _sync_instance_scenario() -> void:
	var resolved := _resolve_debug_scenario()
	if resolved.is_valid():
		scenario_rid = resolved
	if not scenario_rid.is_valid():
		return
	for instance in [ instance_rid, lines_instance_rid ]:
		if instance.is_valid():
			RenderingServer.instance_set_scenario( instance, scenario_rid )

# The world of the graph's owner node, else of the editor's debug world node,
# else of the edited scene (or its first 3D node), else of this viewport.
func _resolve_debug_scenario() -> RID:
	var candidates : Array = []
	var editor = node.getEditor() if node else null
	if editor:
		if editor.resource_owner is Node3D:
			candidates.append( editor.resource_owner )
		if editor.has_method( "find_debug_world_node" ):
			candidates.append( editor.call( "find_debug_world_node" ) )
	for candidate in candidates:
		var world := _world_of( candidate )
		if world.is_valid():
			return world
	# Named through Engine's singleton table: exported builds lack EditorInterface
	# and would fail to parse a direct reference, even behind is_editor_hint().
	if Engine.is_editor_hint() and Engine.has_singleton( &"EditorInterface" ):
		var scene_root := Engine.get_singleton( &"EditorInterface" ).call( "get_edited_scene_root" ) as Node
		var world := _world_of( scene_root )
		if world.is_valid():
			return world
		if scene_root != null:
			for nested in scene_root.find_children( "*", "Node3D", true, false ):
				world = _world_of( nested )
				if world.is_valid():
					return world
	var viewport := get_viewport()
	if viewport and viewport.get_world_3d():
		return viewport.get_world_3d().scenario
	return RID()

static func _world_of( candidate ) -> RID:
	var spatial := candidate as Node3D
	if spatial != null and spatial.is_inside_tree() and spatial.get_world_3d():
		return spatial.get_world_3d().scenario
	return RID()
