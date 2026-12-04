@tool
extends LoomNodeBase

## Makes points from splines. The splines come either as Path3D nodes (a 'node'
## stream) or as spline spatial data. Points are placed along each curve, evenly
## spaced or at random, or they fill the area the curve encloses when seen from
## above (its outline in the XZ plane) with a grid, random or Poisson-disc
## pattern. Filled points can record their distance to the outline.

## Smallest spacing the node works with; smaller settings are raised to it.
const _MIN_INTERVAL := 0.1
## Margin added around an outline before grid lines are laid over it, so the
## first and last line never run exactly along its extreme points.
const _GRID_MARGIN := Vector2( 0.1, 0.1 )
## How often the random fill may miss before it gives up, per requested point.
const _MISSES_PER_POINT := 20
## Poisson-disc fill: placements tried around a point before it is retired, and
## draws spent on finding the very first point.
const _TRIES_PER_POINT := 30
const _TRIES_FOR_FIRST := 100

func _init():
	meta_node = {
		"title" : "Sample Spline",
		"settings" : LoomSampleSplineNodeSettings,
		"ins" : [{ "label": "Splines", "data_type": LoomData.DataType.NodePath }],	# Path3D 'node' stream or spline spatial data
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Spline Sampler"],
		"category" : "Sampler",
		"tooltip" : "Places points on Path3D curves or spline data, evenly spaced or at random. With 'fill curve' on,\nthe points cover the area enclosed by the curve in the XZ plane instead (grid, random or Poisson).",
	}

# ---------------------------------------------------------------------------
# Input

## What the samplers work on: a curve and the transform that takes it to where
## the points belong.
class _PlacedCurve:
	var curve : Curve3D
	var transform : Transform3D
	func _init( placed_curve : Curve3D, placement : Transform3D ) -> void:
		curve = placed_curve
		transform = placement

## The curve of a Path3D with its place in the world. A path that is not in the
## scene tree has no world transform, so its own transform has to do.
static func _placed_path( path : Path3D ) -> _PlacedCurve:
	return _PlacedCurve.new( path.curve, path.global_transform if path.is_inside_tree() else path.transform )

## The usable Path3D nodes of the 'node' stream, in stream order. Entries that
## are gone, are not a Path3D or have no curve are dropped, with one warning
## for all of them. Returns null, with the error set, when the stream is absent
## or of another type.
func _paths_from_stream( source : LoomData.Data ):
	var stream = source.streams.get( "node", null )
	if stream == null:
		setError( "Input has no 'node' stream" )
		return null
	if stream.data_type != LoomData.DataType.NodePath:
		var label = LoomData.DataType.find_key( stream.data_type )
		if label == null:
			label = str( stream.data_type )
		setError( "'node' stream must be NodePath/Node typed (got %s)" % [ label ] )
		return null
	var usable : Array[Path3D] = []
	for candidate in stream.container:
		if is_instance_valid( candidate ) and candidate is Path3D and candidate.curve != null:
			usable.append( candidate )
	var dropped : int = stream.container.size() - usable.size()
	if dropped == 1:
		push_warning( "Sample Spline '%s': skipped %d 'node' entr%s that %s not a live Path3D with a Curve3D" % [ name, dropped, "y", "is" ] )
	elif dropped > 1:
		push_warning( "Sample Spline '%s': skipped %d 'node' entr%s that %s not a live Path3D with a Curve3D" % [ name, dropped, "ies", "are" ] )
	return usable

## The splines to sample, each with a `curve` and a `transform`. Spatial data
## wins over streams: a spline shape, or a union of them, yields one entry per
## spline, and spline data without anything in it yields none. Returns null,
## with the error set, when the input holds no splines.
func _splines_of( source : LoomData.Data ):
	if source.shape != null:
		var from_shape : Array = []
		for part in source.shape.union_leaves():
			if not ( part is LoomSplineShape ):
				setError( "Sample Spline needs spline data; input shape is %s" % source.shape.get_type_name() )
				return null
			# A copy of the curve: sampling changes the bake interval for a
			# moment and shapes must not change.
			from_shape.append( _PlacedCurve.new( part.curve.duplicate( true ), part.transform ) )
		return from_shape
	if source.kind == LoomData.Kind.Spline and not source.streams.has( "node" ):
		return []
	var paths = _paths_from_stream( source )
	if paths == null:
		return null
	var from_paths : Array = []
	for path in paths:
		from_paths.append( _placed_path( path ) )
	return from_paths

# ---------------------------------------------------------------------------
# Outlines

## The curve flattened to a polygon in the XZ plane (x, z -> x, y).
static func _outline_of( curve : Curve3D ) -> PackedVector2Array:
	var corners := curve.tessellate( 2, 5 )
	var outline := PackedVector2Array()
	outline.resize( corners.size() )
	for at in corners.size():
		outline[at] = Vector2( corners[at].x, corners[at].z )
	return outline

## Smallest rectangle around the outline; an empty one for an empty outline.
static func _box_of( outline : PackedVector2Array ) -> Rect2:
	if outline.is_empty():
		return Rect2()
	var low := outline[0]
	var high := outline[0]
	for corner in outline:
		low = low.min( corner )
		high = high.max( corner )
	return Rect2( low.x, low.y, high.x - low.x, high.y - low.y )

## A random position inside `box`.
static func _random_spot( box : Rect2, generator : RandomNumberGenerator ) -> Vector2:
	var x := generator.randf_range( box.position.x, box.end.x )
	var y := generator.randf_range( box.position.y, box.end.y )
	return Vector2( x, y )

# ---------------------------------------------------------------------------
# The three ways of filling an outline

## Grid points inside the outline. Horizontal lines `spacing` apart are cut with
## the outline; between each pair of cuts the line is covered with points
## `spacing` apart, starting on a multiple of the spacing so that neighbouring
## lines stay aligned.
func _grid_fill( curve : Curve3D, spacing : float ) -> PackedVector2Array:
	var outline := _outline_of( curve )
	var box := _box_of( outline )
	box.position -= _GRID_MARGIN
	box.end += _GRID_MARGIN

	var filled := PackedVector2Array()
	var cuts := PackedFloat32Array()
	var started := Time.get_ticks_usec()
	var line_count : int = round( box.size.y / spacing )
	var line_y := box.position.y
	for line in line_count:
		var line_from := Vector2( box.position.x, line_y )
		var line_to := Vector2( box.end.x, line_y )
		cuts.clear()
		var previous := outline[ outline.size() - 1 ]
		for corner in outline:
			var cut = Geometry2D.segment_intersects_segment( previous, corner, line_from, line_to )
			if cut != null:
				cuts.append( cut.x )
			previous = corner
		# An odd number of cuts means the line grazed a corner; inside and
		# outside cannot be told apart then, so the line is left empty.
		if cuts.size() > 0 and cuts.size() % 2 == 0:
			cuts.sort()
			for pair in range( 0, cuts.size(), 2 ):
				var x : float = round( cuts[pair] / spacing ) * spacing
				var span_end : float = round( cuts[pair + 1] / spacing ) * spacing
				for step in int( ( span_end - x ) / spacing ):
					filled.append( Vector2( x, line_y ) )
					x += spacing
				filled.append( Vector2( x, line_y ) )
		line_y += spacing
	if settings.trace: print( "spline.grid: %f" % [ Time.get_ticks_usec() - started ] )
	return filled

## Up to `wanted` random points inside the outline, found by drawing positions
## in its bounding box and keeping the hits.
static func _random_fill( outline : PackedVector2Array, wanted : int, generator : RandomNumberGenerator ) -> PackedVector2Array:
	var filled := PackedVector2Array()
	if outline.size() < 3:
		return filled
	var box := _box_of( outline )
	var draws_left := wanted * _MISSES_PER_POINT
	while filled.size() < wanted and draws_left > 0:
		draws_left -= 1
		var spot := _random_spot( box, generator )
		if Geometry2D.is_point_in_polygon( spot, outline ):
			filled.append( spot )
	return filled

## Random points inside the outline that keep at least `clearance` between each
## other (Bridson's Poisson-disc method). A lookup grid with cells small enough
## to hold one point each limits the distance checks to the surrounding cells.
static func _poisson_fill( outline : PackedVector2Array, clearance : float, generator : RandomNumberGenerator ) -> PackedVector2Array:
	var filled := PackedVector2Array()
	if outline.size() < 3:
		return filled
	var box := _box_of( outline )
	var cell := clearance / 1.41421356
	var cells_x := int( ceil( box.size.x / cell ) ) + 1
	var cells_y := int( ceil( box.size.y / cell ) ) + 1
	# Index of the point in each cell, column after column; -1 for a free cell.
	var occupant := PackedInt32Array()
	occupant.resize( cells_x * cells_y )
	occupant.fill( -1 )

	var have_first := false
	for attempt in _TRIES_FOR_FIRST:
		var spot := _random_spot( box, generator )
		if Geometry2D.is_point_in_polygon( spot, outline ):
			filled.append( spot )
			have_first = true
			break
	if not have_first:
		return filled
	var first_x := int( ( filled[0].x - box.position.x ) / cell )
	var first_y := int( ( filled[0].y - box.position.y ) / cell )
	occupant[first_x * cells_y + first_y] = 0

	# Points that may still have room for a neighbour.
	var open := PackedInt32Array( [ 0 ] )
	while not open.is_empty():
		var pick := generator.randi() % open.size()
		var around := filled[ open[pick] ]
		var placed := false
		for attempt in _TRIES_PER_POINT:
			var direction := generator.randf() * TAU
			var reach := generator.randf_range( clearance, 2.0 * clearance )
			var spot := around + Vector2( cos( direction ), sin( direction ) ) * reach
			if not box.has_point( spot ):
				continue
			if not Geometry2D.is_point_in_polygon( spot, outline ):
				continue
			var spot_x := int( ( spot.x - box.position.x ) / cell )
			var spot_y := int( ( spot.y - box.position.y ) / cell )
			var crowded := false
			for near_x in range( maxi( 0, spot_x - 2 ), mini( cells_x, spot_x + 3 ) ):
				for near_y in range( maxi( 0, spot_y - 2 ), mini( cells_y, spot_y + 3 ) ):
					var other := occupant[near_x * cells_y + near_y]
					if other >= 0 and ( spot - filled[other] ).length_squared() < clearance * clearance:
						crowded = true
						break
				if crowded:
					break
			if crowded:
				continue
			occupant[spot_x * cells_y + spot_y] = filled.size()
			open.append( filled.size() )
			filled.append( spot )
			placed = true
			break
		if not placed:
			open.remove_at( pick )
	return filled

## Writes into `distances`, for the points from index `first` on, how far each
## is from the nearest of `border`. Those are the points of one spline, measured
## against the outline of that same spline.
func _write_border_distance( positions : PackedVector3Array, first : int, border : PackedVector3Array, distances : PackedFloat32Array ) -> void:
	distances.resize( positions.size() )
	if border.is_empty() or first >= positions.size():
		return
	var started := Time.get_ticks_usec()
	var lookup = LoomAccel.point_index()
	lookup.build( border )
	if settings.trace: print( "spline.kdtree: %f (%d)" % [ Time.get_ticks_usec() - started, border.size() ] )

	started = Time.get_ticks_usec()
	var nearest : PackedInt32Array = lookup.nearest_many( positions.slice( first ) )
	for at in nearest.size():
		distances[first + at] = ( positions[first + at] - border[ nearest[at] ] ).length()
	if settings.trace: print( "spline.dist: %f" % [ Time.get_ticks_usec() - started ] )

func _fill_outlines( ctx : LoomData.EvaluationContext, splines : Array, spacing : float, result : LoomData.Data ) -> void:
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	# Created when the first spline is done, so that it follows the point streams.
	var distances = null
	for spline in splines:
		var curve : Curve3D = spline.curve
		var first_of_spline := positions.size()
		var pattern : int = getSettingValue( ctx, "fill_mode" )
		var flat_points : PackedVector2Array
		if pattern == LoomSampleSplineNodeSettings.eFillMode.Grid:
			flat_points = _grid_fill( curve, spacing )
		else:
			# Every spline restarts the sequence: its pattern does not depend
			# on what else is connected.
			var generator := RandomNumberGenerator.new()
			generator.seed = effective_seed()
			if pattern == LoomSampleSplineNodeSettings.eFillMode.Random:
				var wanted : int = getSettingValue( ctx, "num_random_samples" )
				flat_points = _random_fill( _outline_of( curve ), wanted, generator )
			elif pattern == LoomSampleSplineNodeSettings.eFillMode.Poisson:
				flat_points = _poisson_fill( _outline_of( curve ), spacing, generator )
			else:
				flat_points = _grid_fill( curve, spacing )

		var to_parent : Transform3D = spline.transform
		for flat_point in flat_points:
			positions.append( to_parent * Vector3( flat_point.x, 0.0, flat_point.y ) )
			rotations.append( Vector3.ZERO )

		if settings.distance_attribute:
			# The curve belongs to the scene (or to the input data), so the
			# bake interval is put back as soon as the border is read.
			var bake_before := curve.bake_interval
			curve.bake_interval = spacing * 2.0
			var border : PackedVector3Array = to_parent * curve.get_baked_points()
			curve.bake_interval = bake_before
			if distances == null:
				distances = result.addStream( settings.distance_attribute, LoomData.DataType.Float )
			_write_border_distance( positions, first_of_spline, border, distances )

	# Filled points all get the spacing as their extent.
	var extents := result.getVector3Container( LoomData.AttrSize )
	if extents.size() != positions.size():
		extents.resize( positions.size() )
		extents.fill( Vector3.ONE * spacing )

# ---------------------------------------------------------------------------
# Points along the curve

## Adds a point on `spline` at `distance` along its curve, turned to follow it.
static func _add_point_on_curve( spline, distance : float, extent : Vector3, positions : PackedVector3Array, rotations : PackedVector3Array, extents : PackedVector3Array ) -> void:
	var on_curve : Transform3D = spline.curve.sample_baked_with_rotation( distance )
	var facing : Basis = spline.transform.basis * on_curve.basis
	positions.append( spline.transform * on_curve.origin )
	rotations.append( LoomData.basisToEuler( facing ) )
	extents.append( extent )

func _sample_at_random( ctx : LoomData.EvaluationContext, splines : Array, spacing : float, result : LoomData.Data ) -> void:
	var per_spline : int = getSettingValue( ctx, "num_random_samples" )
	if per_spline <= 0:
		return
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	var extents := result.getVector3Container( LoomData.AttrSize )
	# One sequence runs through all splines, so two identical splines still
	# get different points.
	var generator := RandomNumberGenerator.new()
	generator.seed = effective_seed()
	var extent := Vector3.ONE * spacing
	for spline in splines:
		var length : float = spline.curve.get_baked_length()
		for sample in per_spline:
			_add_point_on_curve( spline, generator.randf() * length, extent, positions, rotations, extents )

func _sample_evenly( ctx : LoomData.EvaluationContext, splines : Array, spacing : float, result : LoomData.Data ) -> void:
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	var extents := result.getVector3Container( LoomData.AttrSize )
	var end_to_end : bool = getSettingValue( ctx, "adjust_to_borders" )
	var extent := Vector3.ONE * spacing
	for spline in splines:
		var curve : Curve3D = spline.curve
		# Baking at the requested spacing tells how many points fit. The curve
		# is not ours, so its own interval is restored below.
		var bake_before := curve.bake_interval
		curve.bake_interval = spacing
		var length := curve.get_baked_length()
		var point_count := curve.get_baked_points().size()
		# Number of gaps the length is divided into; fractional when the last
		# point is allowed to stop short of the end of the curve.
		var gaps : float = point_count - 1
		if not end_to_end:
			gaps = length / spacing
			point_count = int( gaps ) + 1

		if point_count > 0:
			if getSettingValue( ctx, "sample_segments_centers" ):
				# One point per stretch between two neighbouring samples.
				if point_count >= 2:
					var stretches := point_count - 1
					var from := Vector3.ZERO
					for mark in stretches + 1:
						var to : Vector3 = spline.transform * curve.sample_baked_with_rotation( mark * length / float( stretches ) ).origin
						if mark > 0:
							var along := to - from
							positions.append( ( from + to ) * 0.5 )
							rotations.append( LoomData.basisToEuler( Basis.looking_at( along ) ) )
							extents.append( Vector3( 1.0, 1.0, along.length() ) )
						from = to
			else:
				for sample in point_count:
					var distance := 0.0 if gaps <= 0.0 else sample * length / gaps
					_add_point_on_curve( spline, distance, extent, positions, rotations, extents )
		curve.bake_interval = bake_before

# ---------------------------------------------------------------------------

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx, "Input 'Splines'" )
	if source == null:
		return
	var given = _splines_of( source )
	if given == null:
		return
	# A curve needs two points before there is anything to sample or enclose.
	var splines : Array = []
	for spline in given:
		if spline.curve.point_count >= 2:
			splines.append( spline )

	var result := LoomData.Data.new()
	result.addCommonStreams( 0 )
	# The setting is left as the user typed it; only the value used here is raised.
	var spacing : float = getSettingValue( ctx, "uniform_interval" )
	if spacing < _MIN_INTERVAL:
		spacing = _MIN_INTERVAL

	if getSettingValue( ctx, "fill_curve" ):
		_fill_outlines( ctx, splines, spacing, result )
	else:
		var along_mode : int = getSettingValue( ctx, "sampling_mode" )
		if along_mode == LoomSampleSplineNodeSettings.eSamplingMode.Random:
			_sample_at_random( ctx, splines, spacing, result )
		else:
			_sample_evenly( ctx, splines, spacing, result )

	# Up to here `size` holds what each point stands for: the spacing, or the
	# length of its stretch. That is an extent, and it is handed over to the
	# bounds, leaving the scale at one so that spawned meshes keep their natural
	# size. Graphs from before bounds existed can ask for the old layout, with
	# the extent in `size` and no bounds streams at all.
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var extents := result.getVector3Container( LoomData.AttrSize )
	if positions.is_empty() and splines.size() < given.size():
		setError( "Input 'Splines' has no curve with at least two points" )
	if not getSettingValue( ctx, "legacy_scale_from_extent" ):
		result.setSymmetricBounds( extents )
		extents.fill( Vector3.ONE )

	var densities := PackedFloat32Array()
	densities.resize( positions.size() )
	densities.fill( 1.0 )
	result.registerStream( LoomData.AttrDensity, densities, LoomData.DataType.Float )
	result.registerStream( LoomData.AttrSeed, LoomData.point_seed_stream( positions, effective_seed() ), LoomData.DataType.Int )
	set_output( 0, result )
