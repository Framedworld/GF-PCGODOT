@tool
extends LoomNodeBase
## Instantiates a PackedScene at every input point: one real node tree per
## point, placed with the point's transform. Point attributes can be copied to
## properties of each instance.

## Seed spacing between neighbouring points when no seed stream exists.
const _INDEX_SEED_STRIDE := 1237

func _init():
	meta_node = {
		"title": "Spawn Scenes",
		"aliases": [ "Spawn Actor", "Scene Spawner" ],
		"category": "Spawner",
		"settings": LoomSpawnScenesNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"is_final": true,
		"tooltip": "Instantiates a whole scene on every point, where Spawn Meshes would draw a mesh.\nPoint attributes can be copied to properties of each instance.\nproperty_overrides maps a point attribute to a property path of the instance; the path may be nested.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var points : LoomData.Data = require_input( 0, ctx )
	if points == null:
		return
	if handleMissingOwner( ctx ):
		return
	var point_count : int = points.size()
	if point_count == 0:
		set_output( 0, points )
		return
	var too_many := LoomLimits.check_spawned( point_count, "Spawn Scenes" )
	if too_many != "":
		setError( too_many )
		return
	var unsafe := LoomSpawnUtil.check_assignments( settings.assign_attributes, settings.assign_target_path )
	if unsafe != "":
		setError( unsafe )
		return

	var listed_scenes = null
	var scene_attribute : String = settings.scene_attribute
	if scene_attribute:
		var listed = points.findStream( scene_attribute )
		if listed == null:
			setError( "Input does not have attribute '%s'" % scene_attribute )
			return
		if listed.data_type != LoomData.DataType.Resource:
			setError( "Attribute '%s' should be of type Resource Packed Scene" % scene_attribute )
			return
		listed_scenes = listed.container
		if listed_scenes.size() != point_count and listed_scenes.size() != 1:
			setError( "Scene attribute '%s' must have %d values or 1 value (got %d)" % [ scene_attribute, point_count, listed_scenes.size() ] )
			return

	var selector = null
	var selector_name : String = settings.scene_selector_attribute
	if selector_name.strip_edges() != "":
		selector = points.findStream( selector_name )
		if selector != null:
			if selector.data_type != LoomData.DataType.Int and selector.data_type != LoomData.DataType.Float:
				setError( "Scene selector attribute '%s' must be Int or Float" % selector_name )
				return
			var selector_count : int = selector.container.size()
			if selector_count != point_count and selector_count != 1:
				setError( "Scene selector attribute '%s' must have %d values or 1 value (got %d)" % [ selector_name, point_count, selector_count ] )
				return

	var choices : Array[PackedScene] = []
	for variant in settings.scene_variants:
		if variant != null:
			choices.append( variant )
	if choices.is_empty() and not settings.scene_variants.is_empty():
		setError( "Scene variants has only empty slots; assign a scene to at least one or clear the list" )
		return

	var host = ctx.owner
	if not host:
		# Only an editor preview gets here without an owner.
		if Engine.is_editor_hint():
			set_output( 0, points )
		else:
			setError( "Failed to find root" )
		return

	var poses = points.getTransformsStream()
	if poses == null:
		if is_ownerless_preview( ctx ):
			set_output( 0, points )
		else:
			setError( "Missing required streams %s/%s" % [ LoomData.AttrPosition, LoomData.AttrRotation ] )
		return

	var default_parent : Node3D = LoomSpawnUtil.resolve_path_parent( self, host, settings.spawn_parent_path )
	var point_parents : Array = []
	if settings.spawn_parent_attribute.strip_edges() != "":
		var resolved : Dictionary = LoomSpawnUtil.resolve_attribute_parents( self, points, settings.spawn_parent_attribute, host, default_parent )
		if not resolved.ok:
			return
		point_parents = resolved.parents

	var pool : LoomSpawnPool = _retire_previous( ctx, point_parents, default_parent )

	if not host.get_tree():
		_release_pool( pool )
		setError( "Invalid current scene" )
		return
	var scene_owner : Node = LoomSpawnUtil.scene_owner_for( host )

	# [ property name, container ] for every assigned attribute the input has.
	var assignments := []
	for property_name in settings.assign_attributes:
		var assigned = points.findStream( settings.assign_attributes[property_name] )
		if assigned:
			assignments.append( [ property_name, assigned.container ] )

	if choices.is_empty() and settings.scene != null:
		choices.append( settings.scene )
	var thresholds : PackedFloat64Array = _variant_thresholds()
	if choices.is_empty() and listed_scenes == null:
		_release_pool( pool )
		setError( "No scene source configured. Provide scene, scene_attribute, or scene_variants." )
		return

	var overrides : Array = []
	if not settings.property_overrides.is_empty():
		var prepared = LoomSpawnUtil.prepare_property_overrides( self, points, settings.property_overrides )
		if prepared == null:
			_release_pool( pool )
			return
		overrides = prepared
	# Collected per property path so each problem is reported once.
	var override_problems := {}

	# Random picks follow the points' own seeds when every point has one.
	var seeds = null
	var seed_stream = points.findStream( LoomData.AttrSeed )
	if seed_stream != null and seed_stream.data_type == LoomData.DataType.Int and seed_stream.container.size() == point_count:
		seeds = seed_stream.container

	var target_path : String = settings.assign_target_path.strip_edges()
	for point in point_count:
		var scene : PackedScene = _scene_for_point( point, listed_scenes, choices, thresholds, selector, seeds )
		if not scene:
			continue
		var parent : Node3D = default_parent if point_parents.is_empty() else point_parents[point]

		var pool_key := ""
		var instance : Node3D = null
		if pool != null:
			pool_key = "scene|" + LoomSpawnPool.resource_key( scene )
			instance = pool.take( pool_key, parent ) as Node3D
		var pooled : bool = instance != null
		if not pooled:
			var made = scene.instantiate()
			instance = made as Node3D
			if instance == null:
				if made:
					made.queue_free()
				_release_pool( pool )
				setError( "Instanced scene is not a Node3D at index %d" % point )
				return

		instance.transform = poses.atIndex( point )
		LoomSpawnUtil.set_spawned_name( instance, "Scene_%04d" % point )
		if pooled:
			LoomSpawnUtil.claim_spawned( self, instance, scene_owner, ctx )
		else:
			LoomSpawnUtil.add_spawned_child( parent, instance )
			assignSpawnOwner( instance, scene_owner, ctx )
			tagFlowContent( instance, ctx )
			if pool != null:
				LoomSpawnPool.tag( instance, pool_key )

		# Attributes go to the instance root unless a node inside it is named.
		var receiver : Node = LoomSpawnUtil.inner_receiver( instance, target_path )
		for assignment in assignments:
			var values = assignment[1]
			receiver.set( assignment[0], values[ point if values.size() > 1 else 0 ] )
		if not overrides.is_empty():
			LoomSpawnUtil.apply_property_overrides( instance, overrides, point, override_problems )

	_release_pool( pool )
	LoomSpawnUtil.report_override_problems( self, override_problems )
	if Engine.is_editor_hint():
		editor_mark_scene_unsaved()
	set_output( 0, points )

## Deals with what this node spawned in earlier generations, under the parents
## in use now and the ones used last time. Either frees it, or, when instances
## are reused, gathers it in a pool that is returned (null otherwise).
func _retire_previous( ctx : LoomData.EvaluationContext, point_parents : Array, default_parent : Node3D ) -> LoomSpawnPool:
	var parents : Array = LoomSpawnUtil.unique_parents( point_parents + previousContentParents( ctx ), default_parent )
	if not settings.clear_previous_instances:
		return null
	if settings.reuse_instances:
		return LoomSpawnPool.collect( self, parents, ctx )
	for parent in parents:
		removeOwnFlowContent( parent, ctx )
	return null

## Frees the pooled instances no point claimed.
func _release_pool( pool : LoomSpawnPool ) -> void:
	if pool != null:
		pool.release_unused()

## Running totals of the weights of the filled variant slots, in list order.
## An empty slot is dropped together with its weight, so the totals line up
## with the list of usable variants. A slot without a weight counts 1, a
## negative weight 0, and if nothing is left every slot counts 1.
func _variant_thresholds() -> PackedFloat64Array:
	var slots : Array = settings.scene_variants
	var given : Array = settings.scene_variant_weights
	var weights := PackedFloat64Array()
	var sum : float = 0.0
	for slot in slots.size():
		if slots[slot] == null:
			continue
		var weight : float = maxf( 0.0, float( given[slot] ) ) if slot < given.size() else 1.0
		weights.append( weight )
		sum += weight
	if sum <= 0.0:
		weights.fill( 1.0 )

	var thresholds := PackedFloat64Array()
	thresholds.resize( weights.size() )
	var running : float = 0.0
	for slot in weights.size():
		running += weights[slot]
		thresholds[slot] = running
	return thresholds

## Slot selected by `fraction` (0..1) of the total weight; the last slot when
## rounding leaves the fraction past the end, slot 0 when there are no weights.
static func _slot_at( thresholds : PackedFloat64Array, fraction : float ) -> int:
	var slot_count : int = thresholds.size()
	if slot_count == 0:
		return 0
	var total : float = thresholds[slot_count - 1]
	if total <= 0.0:
		return 0
	var mark : float = fraction * total
	for slot in slot_count:
		if mark <= thresholds[slot]:
			return slot
	return slot_count - 1

## The scene of one point. A scene listed for the point wins; then the
## variants: at random, by the selector attribute (an Int is the variant index,
## a Float a position along the weights), or in turn by point index.
func _scene_for_point( point : int, listed_scenes, choices : Array[PackedScene], thresholds : PackedFloat64Array, selector, seeds ):
	if listed_scenes != null:
		var listed := listed_scenes[ LoomData.bcast_idx( listed_scenes.size(), point ) ] as PackedScene
		if listed != null:
			return listed
	if choices.is_empty():
		return settings.scene

	if settings.randomize_scene_variants:
		var dice := RandomNumberGenerator.new()
		if seeds != null:
			dice.seed = int( seeds[point] ) ^ effective_seed()
		else:
			dice.seed = effective_seed() + point * _INDEX_SEED_STRIDE
		var drawn = _slot_at( thresholds, dice.randf() )
		return choices[drawn]

	if selector == null:
		return choices[ point % choices.size() ]
	var chosen = selector.container[ LoomData.bcast_idx( selector.container.size(), point ) ]
	if selector.data_type == LoomData.DataType.Int:
		return choices[ clampi( int( chosen ), 0, choices.size() - 1 ) ]
	var along = _slot_at( thresholds, clampf( float( chosen ), 0.0, 1.0 ) )
	return choices[along]
