@tool
class_name LoomCompositeShape
extends LoomSpatial

## Set operation of two shapes (UE `UPCGUnionData` / `UPCGIntersectionData` /
## `UPCGDifferenceData`). Nothing is sampled when the composite is built: the
## operands are kept and combined lazily per query, so a surface can be sampled
## inside a volume, outside another surface, etc. before any point exists.
##
## Density: LoomSpatial.combine_density(op, density_function, a(p), b(p)) with the
## same four density functions `difference` offers (Binary / Minimum / Multiply /
## Subtract).
##
## Kind: Difference keeps A's kind; Intersection is a Surface when either operand
## is a surface; Union is a Surface only when both operands are. Splines count
## as volumes (their tube) inside composites.
##
## Projection (surface composites): onto the surface operand (A for a difference,
## the surface side of an intersection, the nearest / top-most of both for a
## union), with the composite density at the hit.

var op : int = LoomSpatial.Op.Union
var a : LoomSpatial
var b : LoomSpatial
var density_function : int = LoomSpatial.DENSITY_BINARY

var _kind : int
var _bounds : AABB

func _init( operation : int = LoomSpatial.Op.Union, shape_a : LoomSpatial = null, shape_b : LoomSpatial = null, fn : int = LoomSpatial.DENSITY_BINARY ) -> void:
	op = operation
	a = shape_a
	b = shape_b
	density_function = fn
	# Not assert(): release builds strip it and a null operand would then
	# crash below. A missing operand counts as an empty volume.
	if a == null or b == null:
		push_error( "LoomCompositeShape needs two operands; a missing one counts as an empty volume" )
		if a == null:
			a = LoomPointsVolume.new()
		if b == null:
			b = LoomPointsVolume.new()
	_kind = _compute_kind()
	_bounds = _compute_bounds()
	_hash = hash( [ "composite", op, density_function, a.get_type_name(), a.content_hash(), b.get_type_name(), b.content_hash() ] )

## Union of `shapes` (nulls skipped): null for none, the shape itself for one.
## Built as a balanced tree (pairs, then pairs of pairs) so queries recurse
## log2(n) deep, not n deep: a left-deep chain of about a thousand operands
## exceeded GDScript's call depth. union_leaves() keeps the input order.
static func union_of( shapes : Array, fn : int = LoomSpatial.DENSITY_BINARY ) -> LoomSpatial:
	var level : Array = []
	for s in shapes:
		if s != null:
			level.append( s )
	if level.is_empty():
		return null
	while level.size() > 1:
		var next : Array = []
		for i in range( 0, level.size() - 1, 2 ):
			next.append( LoomCompositeShape.new( LoomSpatial.Op.Union, level[i], level[i + 1], fn ) )
		if level.size() % 2 == 1:
			next.append( level[level.size() - 1] )
		level = next
	return level[0]

static func _as_composite_kind( kind : int ) -> int:
	return LoomData.Kind.Surface if kind == LoomData.Kind.Surface else LoomData.Kind.Volume

func _compute_kind() -> int:
	var ka := _as_composite_kind( a.get_kind() )
	var kb := _as_composite_kind( b.get_kind() )
	match op:
		LoomSpatial.Op.Difference:
			return ka
		LoomSpatial.Op.Intersection:
			return LoomData.Kind.Surface if ( ka == LoomData.Kind.Surface or kb == LoomData.Kind.Surface ) else LoomData.Kind.Volume
		_:
			return LoomData.Kind.Surface if ( ka == LoomData.Kind.Surface and kb == LoomData.Kind.Surface ) else LoomData.Kind.Volume

func _compute_bounds() -> AABB:
	var ba := a.get_bounds()
	var bb := b.get_bounds()
	match op:
		LoomSpatial.Op.Difference:
			return ba
		LoomSpatial.Op.Union:
			return ba.merge( bb )
		_:
			# XZ: overlap of both. Y: a surface operand keeps its own height range
			# (surface footprints extend vertically); otherwise the overlap.
			var mn := Vector3( maxf( ba.position.x, bb.position.x ), 0.0, maxf( ba.position.z, bb.position.z ) )
			var mx := Vector3( minf( ba.end.x, bb.end.x ), 0.0, minf( ba.end.z, bb.end.z ) )
			var a_surf := a.get_kind() == LoomData.Kind.Surface
			var b_surf := b.get_kind() == LoomData.Kind.Surface
			if a_surf:
				mn.y = ba.position.y
				mx.y = ba.end.y
			elif b_surf:
				mn.y = bb.position.y
				mx.y = bb.end.y
			else:
				mn.y = maxf( ba.position.y, bb.position.y )
				mx.y = minf( ba.end.y, bb.end.y )
			if mx.x < mn.x or mx.y < mn.y or mx.z < mn.z:
				return AABB( mn, Vector3.ZERO )
			return AABB( mn, mx - mn )

func get_kind() -> int:
	return _kind

func get_type_name() -> String:
	return "%s Composite" % LoomSpatial.Op.keys()[op]

func get_bounds() -> AABB:
	return _bounds

func union_leaves() -> Array:
	if op != LoomSpatial.Op.Union:
		return [ self ]
	var out := a.union_leaves()
	out.append_array( b.union_leaves() )
	return out

func sample_density( world_pos : Vector3 ) -> float:
	var da := a.sample_density( world_pos )
	if da <= 0.0 and op != LoomSpatial.Op.Union:
		return 0.0
	return LoomSpatial.combine_density( op, density_function, da, b.sample_density( world_pos ) )

## Paint layers of the surface operand: A for a difference, the surface side of
## an intersection, A's (else B's) for a union.
func get_layers() -> LoomSurfaceLayers:
	match op:
		LoomSpatial.Op.Difference:
			return a.get_layers()
		LoomSpatial.Op.Intersection:
			if a.get_kind() != LoomData.Kind.Surface and b.get_kind() == LoomData.Kind.Surface:
				return b.get_layers()
			return a.get_layers()
		_:
			var la := a.get_layers()
			return la if la != null else b.get_layers()

## The operand(s) that carry the surface for projection.
func _surface_operands() -> Array:
	if _kind != LoomData.Kind.Surface:
		return []
	match op:
		LoomSpatial.Op.Difference:
			return [ a ]
		LoomSpatial.Op.Intersection:
			return [ a ] if a.get_kind() == LoomData.Kind.Surface else [ b ]
		_:
			return [ a, b ]

func _with_density( hit : Dictionary ) -> Dictionary:
	if hit.is_empty():
		return {}
	return { "position": hit.position, "normal": hit.normal, "density": sample_density( hit.position ) }

func project( world_pos : Vector3 ) -> Dictionary:
	var best := {}
	var best_d := INF
	for s in _surface_operands():
		var hit : Dictionary = s.project( world_pos )
		if hit.is_empty():
			continue
		var d : float = world_pos.distance_squared_to( hit.position )
		if d < best_d:
			best_d = d
			best = hit
	return _with_density( best )

func project_vertical( x : float, z : float ) -> Dictionary:
	var best := {}
	for s in _surface_operands():
		var hit : Dictionary = s.project_vertical( x, z )
		if hit.is_empty():
			continue
		if best.is_empty() or hit.position.y > best.position.y:
			best = hit
	return _with_density( best )
