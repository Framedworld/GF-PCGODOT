@tool
extends LoomNodeBase

## Turns mesh instances into points, in world space. Depending on the mode the
## points are scattered at random over the surface (weighted by triangle area,
## by density or by count), or there is one per distinct vertex, or one per
## triangle. Each point is oriented along the surface normal and carries the
## normal, a density of one and a seed. Points near sharp or open edges can be
## dropped.

## Vertices closer than this (in mesh units) count as the same vertex.
const _WELD_GRID := 1000.0

func _init():
	meta_node = {
		"title" : "Sample Mesh",
		"settings" : LoomSampleMeshNodeSettings,
		"ins" : [{ "label": "Meshes", "data_type": LoomData.DataType.NodeMesh }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Mesh Sampler"],
		"category" : "Sampler",
		"tooltip" : "Creates points on the surface of meshes: scattered at random in proportion to triangle area,\none on each vertex, or one in the middle of each triangle. The points get density, seed and normal streams.",
	}

# ---------------------------------------------------------------------------
# Mesh access

## Corners of every triangle of the mesh in world space, three entries per
## triangle, surfaces in order. A surface stored without an index buffer is a
## plain triangle list, so its vertices are taken three at a time.
static func _world_corners( instance : MeshInstance3D ) -> PackedVector3Array:
	var to_world := instance.global_transform
	var corners := PackedVector3Array()
	var mesh := instance.mesh
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays( surface )
		var vertices : PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# The index slot holds null, not an empty array, on non-indexed surfaces.
		var raw_indices = arrays[Mesh.ARRAY_INDEX] if arrays.size() > Mesh.ARRAY_INDEX else null
		var from := corners.size()
		if raw_indices == null or raw_indices.is_empty():
			corners.resize( from + vertices.size() )
			for at in vertices.size():
				corners[from + at] = to_world * vertices[at]
		else:
			var indices : PackedInt32Array = raw_indices
			corners.resize( from + indices.size() )
			for at in indices.size():
				corners[from + at] = to_world * vertices[indices[at]]
	return corners

## Integer cell of a position on the weld grid.
static func _weld_cell( at : Vector3 ) -> Vector3i:
	return Vector3i( int( round( at.x * _WELD_GRID ) ), int( round( at.y * _WELD_GRID ) ), int( round( at.z * _WELD_GRID ) ) )

# ---------------------------------------------------------------------------
# The three ways of placing points. Each fills `points` and `normals` in step.

## Random points, spread evenly over the surface area. `wanted` is the number
## of points; when it is not positive the number follows from `per_area`
## (points per square unit) instead.
static func _scatter( instance : MeshInstance3D, wanted : int, per_area : float, seed_value : int, points : PackedVector3Array, normals : PackedVector3Array ) -> void:
	var generator := RandomNumberGenerator.new()
	generator.seed = seed_value

	var corners := _world_corners( instance )
	# Triangles without area can never be hit and are left out of the table.
	var first_corner := PackedInt32Array()
	var area_up_to := PackedFloat32Array()
	var areas := PackedFloat32Array()
	var surface_area := 0.0
	for start in range( 0, corners.size(), 3 ):
		var origin := corners[start]
		var area := 0.5 * ( corners[start + 1] - origin ).cross( corners[start + 2] - origin ).length()
		if area <= 0.0:
			continue
		first_corner.append( start )
		areas.append( area )
		surface_area += area
	if first_corner.is_empty() or surface_area <= 0.0:
		return

	if wanted <= 0 and per_area > 0.0:
		wanted = int( round( surface_area * per_area ) )
	if wanted <= 0:
		return

	var running := 0.0
	area_up_to.resize( areas.size() )
	for at in areas.size():
		running += areas[at]
		area_up_to[at] = running

	var from := points.size()
	points.resize( from + wanted )
	normals.resize( from + wanted )
	var last_triangle := area_up_to.size() - 1
	for at in wanted:
		# A position along the summed areas selects the triangle that covers it.
		var mark := generator.randf() * surface_area
		var below := 0
		var above := last_triangle
		while below != above:
			var middle := ( below + above ) / 2
			if area_up_to[middle] < mark:
				below = middle + 1
			else:
				above = middle
		var start := first_corner[below]
		var corner_a := corners[start]
		var corner_b := corners[start + 1]
		var corner_c := corners[start + 2]
		# Taking the square root of the first draw keeps the points from
		# crowding towards corner A.
		var away_from_a := sqrt( generator.randf() )
		var towards_c := generator.randf()
		points[from + at] = corner_a * ( 1.0 - away_from_a ) + corner_b * ( away_from_a * ( 1.0 - towards_c ) ) + corner_c * ( away_from_a * towards_c )
		# Front faces are wound clockwise, hence AC x AB for the outward normal.
		normals[from + at] = ( corner_c - corner_a ).cross( corner_b - corner_a ).normalized()

## One point per vertex position. Vertices that are repeated (along UV seams,
## hard edges or between surfaces) give a single point with the normal of the
## first one met.
static func _one_per_vertex( instance : MeshInstance3D, points : PackedVector3Array, normals : PackedVector3Array ) -> void:
	var to_world := instance.global_transform
	# Normals do not transform like positions once the scale is not uniform.
	var normal_to_world := to_world.basis.inverse().transposed()
	var taken_cells := {}
	var mesh := instance.mesh
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays( surface )
		var vertices : PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var stored_normals = arrays[Mesh.ARRAY_NORMAL]
		var normal_count : int = 0 if stored_normals == null else stored_normals.size()
		for at in vertices.size():
			var cell := _weld_cell( vertices[at] )
			if taken_cells.has( cell ):
				continue
			taken_cells[cell] = true
			points.append( to_world * vertices[at] )
			if at < normal_count:
				normals.append( ( normal_to_world * stored_normals[at] ).normalized() )
			else:
				normals.append( Vector3.UP )

## One point in the middle of every triangle that has a direction to face.
static func _one_per_face( instance : MeshInstance3D, points : PackedVector3Array, normals : PackedVector3Array ) -> void:
	var corners := _world_corners( instance )
	for start in range( 0, corners.size(), 3 ):
		var corner_a := corners[start]
		var corner_b := corners[start + 1]
		var corner_c := corners[start + 2]
		var facing := ( corner_c - corner_a ).cross( corner_b - corner_a )
		if facing.length_squared() <= 0.0:
			continue
		points.append( ( corner_a + corner_b + corner_c ) / 3.0 )
		normals.append( facing.normalized() )

# ---------------------------------------------------------------------------
# Hard edges

## The edges of the mesh that are not smooth, each as a pair of world space end
## points. An edge is hard when it belongs to one triangle only (a border), to
## more than two, or to two whose normals differ by `angle_threshold_deg`
## degrees or more. Edges are matched by welded end point positions.
static func get_hard_edges( mi : MeshInstance3D, angle_threshold_deg : float ) -> Array:
	if not mi.mesh:
		return []
	var corners := _world_corners( mi )
	# Per distinct edge, in order of first appearance: its end points, how many
	# triangles use it and the normals of the first two of them.
	var slot_of_edge := {}
	var end_points := []
	var uses := PackedInt32Array()
	var first_normal := PackedVector3Array()
	var second_normal := PackedVector3Array()
	for start in range( 0, corners.size(), 3 ):
		var normal := ( corners[start + 2] - corners[start] ).cross( corners[start + 1] - corners[start] ).normalized()
		for side in 3:
			var from := corners[start + side]
			var to := corners[start + ( side + 1 ) % 3]
			var from_cell := _weld_cell( from )
			var to_cell := _weld_cell( to )
			# The same edge is walked in opposite directions by its two triangles.
			var forward := from_cell < to_cell
			var edge_key := [ from_cell, to_cell ] if forward else [ to_cell, from_cell ]
			var slot : int = slot_of_edge.get( edge_key, -1 )
			if slot < 0:
				slot_of_edge[edge_key] = end_points.size()
				end_points.append( [ from, to ] if forward else [ to, from ] )
				uses.append( 1 )
				first_normal.append( normal )
				second_normal.append( Vector3.ZERO )
				continue
			uses[slot] += 1
			if uses[slot] == 2:
				second_normal[slot] = normal

	var smooth_below := deg_to_rad( angle_threshold_deg )
	var hard := []
	for slot in end_points.size():
		if uses[slot] == 2:
			var bend := acos( clampf( first_normal[slot].dot( second_normal[slot] ), -1.0, 1.0 ) )
			if not bend >= smooth_below:
				continue
		hard.append( end_points[slot] )
	return hard

## Whether `point` is nearer than `margin` to one of the `edges`.
static func _near_any_edge( point : Vector3, edges : Array, margin ) -> bool:
	for edge in edges:
		var from : Vector3 = edge[0]
		var along : Vector3 = edge[1] - from
		var length_squared := along.length_squared()
		var nearest := from
		if length_squared != 0.0:
			nearest = from + along * clampf( ( point - from ).dot( along ) / length_squared, 0.0, 1.0 )
		if ( point - nearest ).length() < margin:
			return true
	return false

# ---------------------------------------------------------------------------

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx, "Input 'Meshes'" )
	if source == null:
		return
	var instances = source.getContainerChecked( "node", LoomData.DataType.NodeMesh )
	if instances == null:
		setError( "Input are not meshes")
		return

	var wanted = getSettingValue( ctx, "num_samples" )
	var per_area = getSettingValue( ctx, "density" )
	var point_size = getSettingValue( ctx, "point_size" )
	var drop_near_edges = getSettingValue( ctx, "discard_hard_edges" )
	var edge_angle = getSettingValue( ctx, "hard_edge_angle_threshold" )
	var edge_margin = getSettingValue( ctx, "hard_edge_distance_threshold" )
	var mode : int = settings.mode
	# Only one of the two ways of choosing the count is active at a time.
	if mode == LoomSampleMeshNodeSettings.eMode.UseDensity:
		wanted = -1
	elif mode == LoomSampleMeshNodeSettings.eMode.UseNumSamples:
		per_area = -1.0

	var node_seed : int = effective_seed()
	var kept_points := PackedVector3Array()
	var kept_normals := PackedVector3Array()
	for slot in instances.size():
		var instance = instances[slot]
		if instance.mesh == null:
			continue
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		if mode == LoomSampleMeshNodeSettings.eMode.OnePerVertex:
			_one_per_vertex( instance, points, normals )
		elif mode == LoomSampleMeshNodeSettings.eMode.FaceCenters:
			_one_per_face( instance, points, normals )
		else:
			# Mixing the position in the input into the seed gives every mesh
			# a pattern of its own, even when the same mesh is listed twice.
			_scatter( instance, wanted, per_area, hash( [ node_seed, slot ] ) & 0x7fffffff, points, normals )

		var edges := []
		if drop_near_edges:
			edges = get_hard_edges( instance, edge_angle )
		if edges.is_empty():
			kept_points.append_array( points )
			kept_normals.append_array( normals )
			continue
		for at in points.size():
			if not _near_any_edge( points[at], edges, edge_margin ):
				kept_points.append( points[at] )
				kept_normals.append( normals[at] )

	var total := kept_points.size()
	var rotations := PackedVector3Array()
	rotations.resize( total )
	for at in total:
		rotations[at] = LoomData.basisToEuler( LoomData.basisFromNormal( kept_normals[at] ) )
	var sizes := PackedVector3Array()
	sizes.resize( total )
	sizes.fill( Vector3.ONE * point_size )
	var densities := PackedFloat32Array()
	densities.resize( total )
	densities.fill( 1.0 )

	var result := LoomData.Data.new()
	result.registerStream( LoomData.AttrPosition, kept_points, LoomData.DataType.Vector )
	result.registerStream( LoomData.AttrRotation, rotations, LoomData.DataType.Vector )
	result.registerStream( LoomData.AttrSize, sizes, LoomData.DataType.Vector )
	result.registerStream( LoomData.AttrDensity, densities, LoomData.DataType.Float )
	result.registerStream( LoomData.AttrSeed, LoomData.point_seed_stream( kept_points, node_seed ), LoomData.DataType.Int )
	result.registerStream( LoomData.AttrNormal, kept_normals, LoomData.DataType.Vector )
	set_output( 0, result )
