@tool
extends LoomNodeBase

## Traces one physics ray per point and records where (and whether) it landed.

func _init():
	meta_node = {
		"title" : "Ray Cast",
		"settings" : LoomRayCastNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["World Ray Hit Query", "Raycast"],
		"category" : "Spatial",
		"queries_physics" : true,
		"tooltip" : "Traces a physics ray per point from the point position (the source attribute can be redefined).\n" +
					"The hit position, rotation, normal, distance, collider and hit flag can be stored as attributes.\n" +
					"Filter on the hit attribute (True / 1) to remove the points where the trace failed.\n"
	}

const _DEGENERATE_DIR_SQ := 0.0000001

## Reads the ray origins (a PackedVector3Array) from the source attribute, or
## returns null after reporting an error. `in_size` is the point count the
## stream has to match; a single value is shared by every point.
func _ray_origins( in_data : LoomData.Data, in_size : int ) -> Variant:
	var source_name : String = settings.from_attribute
	var origins = in_data.getContainerChecked( source_name, LoomData.DataType.Vector )
	if origins == null:
		setError( "Stream %s of type Vector not found in input data" % source_name )
		return null
	var count : int = origins.size()
	if count != in_size and count != 1:
		setError( "Source attribute '%s' must have %d values or 1 value (got %d)" % [ source_name, in_size, count ] )
		return null
	return origins

## Ray directions, ready to use: one entry per point, or a single shared entry.
## A direction too short to define a ray is stored as zero, which the trace loop
## skips. Returns null after reporting an error.
func _ray_directions( in_data : LoomData.Data, in_size : int ) -> Variant:
	if settings.direction_mode != LoomRayCastNodeSettings.eDirectionMode.FromAttribute:
		return PackedVector3Array( [ settings.dir ] )

	var attr_name : String = settings.direction_attribute.strip_edges()
	var stream = in_data.findStream( attr_name ) if attr_name != "" else null
	if stream == null:
		setError( "Direction mode is FromAttribute but direction stream is missing or invalid" )
		return null
	if stream.data_type != LoomData.DataType.Vector:
		setError( "Direction attribute '%s' must be Vector" % attr_name )
		return null
	var raw : PackedVector3Array = stream.container
	var count : int = raw.size()
	if count != in_size and count != 1:
		setError( "Direction attribute '%s' must have %d values or 1 value (got %d)" % [ attr_name, in_size, count ] )
		return null
	if not settings.normalize_direction:
		return raw
	var unit := PackedVector3Array()
	unit.resize( count )
	for i in count:
		var v : Vector3 = raw[i]
		unit[i] = v.normalized() if v.length_squared() > _DEGENERATE_DIR_SQ else Vector3.ZERO
	return unit

## Ray lengths: one per point or a single shared one, never negative when read
## from an attribute. Returns null after reporting an error.
func _ray_lengths( in_data : LoomData.Data, in_size : int ) -> Variant:
	var attr_name : String = settings.distance_attribute.strip_edges()
	if attr_name == "":
		return PackedFloat64Array( [ settings.max_distance ] )
	var stream = in_data.findStream( attr_name )
	if stream == null:
		setError( "Distance attribute '%s' not found" % attr_name )
		return null
	if stream.data_type != LoomData.DataType.Float and stream.data_type != LoomData.DataType.Int:
		setError( "Distance attribute '%s' must be Float or Int" % attr_name )
		return null
	var raw = stream.container
	var count : int = raw.size()
	if count != in_size and count != 1:
		setError( "Distance attribute '%s' must have %d values or 1 value (got %d)" % [ attr_name, in_size, count ] )
		return null
	var lengths := PackedFloat64Array()
	lengths.resize( count )
	for i in count:
		lengths[i] = maxf( 0.0, float( raw[i] ) )
	return lengths

## RIDs of the collision objects in the excluded group.
func _excluded_rids( scene : Node ) -> Array:
	var rids : Array = []
	var group_name : String = settings.exclude_nodes_group.strip_edges()
	if group_name == "" or scene.get_tree() == null:
		return rids
	for member in scene.get_tree().get_nodes_in_group( group_name ):
		var body := member as CollisionObject3D
		if body != null:
			rids.append( body.get_rid() )
	return rids

## The physics space rays are traced in, or null after reporting why there is none.
func _physics_space( ctx : LoomData.EvaluationContext, scene : Node ) -> PhysicsDirectSpaceState3D:
	if not scene:
		setError( "No scene root available to ray cast against" )
		return null
	if not scene.has_method( "get_world_3d" ):
		setError( "Scene root '%s' is not a Node3D — no 3D physics world to ray cast against" % scene.name )
		return null
	var world = scene.get_world_3d()
	if not world:
		setError( "Scene root has no 3D world to ray cast against" )
		return null
	return world.direct_space_state

## `values` as one entry per point: a single shared value is repeated, anything
## else is cut or zero-padded to the point count.
static func _per_point( values : PackedVector3Array, in_size : int ) -> PackedVector3Array:
	var spread := PackedVector3Array()
	if values.size() == 1 and in_size > 1:
		spread.resize( in_size )
		spread.fill( values[0] )
		return spread
	spread.append_array( values )
	if spread.size() != in_size:
		spread.resize( in_size )
	return spread

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input( 0, ctx )
	if in_data == null:
		return
	if handleMissingOwner( ctx ):
		return
	var scene : Node = ctx.owner if ( ctx and ctx.owner ) else editor_edited_scene_root()
	var space := _physics_space( ctx, scene )
	if space == null:
		return

	var in_size : int = in_data.size()
	var found_origins = _ray_origins( in_data, in_size )
	if found_origins == null:
		return
	var found_directions = _ray_directions( in_data, in_size )
	if found_directions == null:
		return
	var found_lengths = _ray_lengths( in_data, in_size )
	if found_lengths == null:
		return
	var origins : PackedVector3Array = found_origins
	var directions : PackedVector3Array = found_directions
	var lengths : PackedFloat64Array = found_lengths

	# Misses keep the source position and the incoming rotation.
	var hit_positions := _per_point( origins, in_size )
	var rotations := PackedVector3Array()
	if in_data.hasStreamOfType( LoomData.AttrRotation, LoomData.DataType.Vector ):
		rotations = in_data.getContainerChecked( LoomData.AttrRotation, LoomData.DataType.Vector )
	rotations = _per_point( rotations, in_size )
	var normals := PackedVector3Array()
	normals.resize( in_size )
	normals.fill( Vector3.ZERO )
	var hit_flags := PackedByteArray()
	hit_flags.resize( in_size )
	hit_flags.fill( 0 )
	var hit_distances := PackedFloat32Array()
	hit_distances.resize( in_size )
	hit_distances.fill( 0.0 )
	var colliders : Array = []
	colliders.resize( in_size )

	var query := PhysicsRayQueryParameters3D.create( Vector3.ZERO, Vector3.ZERO )
	query.collision_mask = settings.collision_mask
	query.collide_with_bodies = settings.collide_with_bodies
	query.collide_with_areas = settings.collide_with_areas
	query.hit_from_inside = settings.hit_from_inside
	query.exclude = _excluded_rids( scene )

	var shared_origin : bool = origins.size() == 1
	var shared_direction : bool = directions.size() == 1
	var shared_length : bool = lengths.size() == 1
	for i in in_size:
		var reach : float = lengths[0 if shared_length else i]
		var heading : Vector3 = directions[0 if shared_direction else i]
		if reach <= 0.0 or heading.length_squared() <= _DEGENERATE_DIR_SQ:
			continue
		var start : Vector3 = origins[0 if shared_origin else i]
		query.from = start
		query.to = start + heading * reach
		var hit : Dictionary = space.intersect_ray( query )
		if hit.is_empty():
			continue
		var where : Vector3 = hit.position
		hit_positions[i] = where
		normals[i] = hit.normal
		hit_flags[i] = 1
		hit_distances[i] = start.distance_to( where )
		colliders[i] = hit.get( "collider", null )

	var out_data : LoomData.Data = in_data.duplicate()
	if settings.out_position_attribute:
		out_data.registerStream( settings.out_position_attribute, hit_positions )
	if settings.out_rotation_attribute:
		# A hit turns the point so that it stands on the surface it landed on.
		var upright := Vector3( 90, 0, 0 )
		for i in in_size:
			if hit_flags[i]:
				rotations[i] = LoomData.basisToEuler( LoomData.basisFromNormal( normals[i] ) ) + upright
		out_data.registerStream( settings.out_rotation_attribute, rotations )
	if settings.out_normal_attribute:
		out_data.registerStream( settings.out_normal_attribute, normals, LoomData.DataType.Vector )
	if settings.out_distance_attribute:
		out_data.registerStream( settings.out_distance_attribute, hit_distances, LoomData.DataType.Float )
	if settings.out_collider_attribute:
		out_data.registerStream( settings.out_collider_attribute, colliders, LoomData.DataType.NodePath )
	if settings.out_result_attribute:
		out_data.registerStream( settings.out_result_attribute, hit_flags )
	set_output( 0, out_data )
