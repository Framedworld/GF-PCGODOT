extends Object
class_name LoomData

# Typed loops over stream containers (gather, components, derived streams).
const _Columns := preload("res://addons/pcgodot/flow_data_columns.gd")

# Defines the DataTypes and Data class that is passed between nodes
# A LoomData.Data is basically a dict of streams, where each stream is:
#   Container: Continuous typed array of the actual data stored
#   data_type
#   name
# The storage is column oriented, not row oriented

enum DataType {
	Bool,
	Int,
	Float,
	Vector,
	String,
	Resource,
	NodeMesh,
	NodePath,
	Color,
	Quaternion,		# Rotation as a unit quaternion, stored as a Vector4 (x,y,z,w)
	# Extended attribute types (UE PCG parity). Values are explicit so saved
	# graphs keep their meaning; keys()[value] stays valid for 0..Double.
	Vector2 = 10,	# PackedVector2Array
	Vector4 = 11,	# PackedVector4Array. Inference maps PackedVector4Array to Quaternion, so register Vector4 explicitly
	Transform = 12,	# Array[Transform3D] (typed Array)
	Int64 = 13,		# PackedInt64Array
	Double = 14,	# PackedFloat64Array
	Invalid = 999
}

# Spatial data type lattice marker. A Data is a bag of point streams by default;
# `kind` says what the data *represents* so consumers (e.g. filter_data_by_type)
# can classify it honestly instead of heuristically. When a Data carries a
# LoomSpatial `shape` (spatial/flow_spatial.gd), `kind` follows shape.get_kind().
# Absent/Points = identical to historical behavior, so existing .tres / graphs
# are untouched.
enum Kind {
	Points,     # default: per-point streams
	Spline,     # spline data (LoomSplineShape, or a NodePath 'node' stream)
	Surface,    # surface data (LoomPolygonSurface / LoomMeshSurface / LoomHeightfieldSurface / surface composites)
	Volume,     # volume data (LoomBoxVolume / LoomSphereVolume / LoomMeshVolume / volume composites)
	AttrSet     # an attribute set with no spatial role
}

# Selector prefix for the per-data attribute domain (UE @Data parity). A stream
# name beginning with this prefix addresses `data_attrs` instead of a per-point
# stream. See findStream()/registerStream().
const DataAttrPrefix : String = "@data."

const AttrPosition : StringName = &"position"
const AttrRotation : StringName = &"rotation"
const AttrSize     : StringName = &"size"
# Optional canonical stream: when present it WINS over AttrRotation (Euler) for
# building point bases (see getTransformsStream). Stored as DataType.Quaternion
# (PackedVector4Array of x,y,z,w). Absent by default — Euler stays the default
# authoring representation and existing graphs are unaffected.
const AttrRotationQuat : StringName = &"rotation_quat"
const AttrDensity  : StringName = &"density"	# Float, 0..1, soft existence probability (UE $Density)
const AttrSeed     : StringName = &"seed"		# Int, per-point deterministic seed (UE $Seed)
const AttrNormal   : StringName = &"normal"		# Vector, surface normal where known
# Optional bounds/steepness attributes (UE PCG parity). When these streams are
# absent, consumers MUST behave exactly as before (deriving symmetric bounds
# from `size`), so existing graphs are byte-for-byte unchanged.
const AttrBoundsMin : StringName = &"bounds_min"	# Vector, per-point local-space min corner of the bounds box
const AttrBoundsMax : StringName = &"bounds_max"	# Vector, per-point local-space max corner of the bounds box
const AttrSteepness : StringName = &"steepness"		# Float, 0..1, hardness of the point volume edge (UE $Steepness; 1 = binary box)

## Canonical point attributes and the only DataType each may be registered with.
## Data.registerStream refuses (push_error + returns the error string) a
## registration of one of these names with any other type, so a graph that
## writes, say, a Float `rotation` fails loudly instead of breaking orientation.
const CANONICAL_ATTRIBUTE_TYPES := {
	&"position": DataType.Vector,
	&"rotation": DataType.Vector,		# Euler angles in degrees
	&"size": DataType.Vector,
	&"rotation_quat": DataType.Quaternion,
	&"density": DataType.Float,
	&"seed": DataType.Int,
	&"normal": DataType.Vector,
	&"bounds_min": DataType.Vector,
	&"bounds_max": DataType.Vector,
	&"steepness": DataType.Float,
}

## Error message for registering canonical attribute `name` as `data_type`, or ""
## when `name` is not canonical or the type is the canonical one.
static func canonical_type_error( name : String, data_type : DataType ) -> String:
	var expected = CANONICAL_ATTRIBUTE_TYPES.get( name )
	if expected == null or expected == data_type:
		return ""
	return "Attribute '%s' is canonical and must be %s, not %s; registration refused. Write the value to another attribute name." % [
		name, DataType.find_key( expected ), _data_type_label( data_type ) ]

## `data_type`, or the canonical type of attribute `name` when both are numeric
## (Int <-> Float), so an inferred `{"density": 1}` or `seed = 5.0` registers.
static func canonical_numeric_type( name : String, data_type : DataType ) -> DataType:
	var expected = CANONICAL_ATTRIBUTE_TYPES.get( name )
	if expected == DataType.Float and ( data_type == DataType.Int or data_type == DataType.Int64 or data_type == DataType.Double ):
		return DataType.Float
	if expected == DataType.Int and ( data_type == DataType.Float or data_type == DataType.Int64 or data_type == DataType.Double ):
		return DataType.Int
	return data_type

## UE-style `$Name` selector aliases (case-insensitive) for the canonical
## streams. They only add names: a stream literally named "$Foo" still wins,
## and every other selector resolves exactly as before. Component access works
## on an alias ("$Position.X" reads position.X).
const SELECTOR_ALIASES := {
	"$position": "position",
	"$rotation": "rotation",
	"$scale": "size",
	"$density": "density",
	"$seed": "seed",
	"$boundsmin": "bounds_min",
	"$boundsmax": "bounds_max",
	"$steepness": "steepness",
	"$color": "color",
	"$index": "index",
}

## The canonical name `selector` aliases ("$Scale.x" -> "size.x"), or "" when
## it is not an alias.
static func resolveSelectorAlias( selector : String ) -> String:
	if not selector.begins_with( "$" ):
		return ""
	var dot := selector.find( "." )
	var root := selector if dot == -1 else selector.substr( 0, dot )
	var target = SELECTOR_ALIASES.get( root.to_lower(), null )
	if target == null:
		return ""
	return String( target ) + ( "" if dot == -1 else selector.substr( dot ) )

static func _data_type_label( data_type : DataType ) -> String:
	var key = DataType.find_key( data_type )
	return String( key ) if key != null else str( data_type )

# Per-evaluation state shared by every node of one graph evaluation. Build one
# with LoomNodeIO.make_context(); nested subgraph/loop evaluations derive a
# child context from it (see LoomNodeIO._build_evaluation_state).
class EvaluationContext:
	## The host of this evaluation: normally a LoomGraphNode3D, but any Node3D
	## works as the spawn parent / scene anchor (component features such as
	## args, transient_output and overrides are read only when present).
	## MAY BE NULL (owner-less evaluation via LoomNodeIO.evaluate); nodes that
	## need a scene (spawners, scanners, apply_on_actor) then report an error
	## and pass their input through.
	var owner : Node3D
	## Evaluation counter (the editor bumps it per regen). Never a seed.
	var eval_id : int = 0
	## Graph seed. 0 = legacy: every node uses its own settings.random_seed.
	## Otherwise each node derives hash([seed, random_seed]) & 0x7fffffff.
	var seed : int = 0
	## owner.get_instance_id(), or 0. Stamped into spawned nodes' flow_owner
	## meta so components sharing a spawn parent never clean up each other.
	var component_id : int = 0
	var graph : LoomGraphResource
	var gedit_nodes_by_name : Dictionary
	## Always contains "seed" mirrored from `seed` once the evaluator built it.
	var runtime_params : Dictionary = {}
	var variables : Dictionary = {}
	## Per-instance node setting overrides, "node_name/property" -> value.
	var overrides : Dictionary = {}
	## True only for the editor dock's live preview (flow_editor.gd sets it);
	## nested subgraph/loop evaluations inherit it. In a preview with no owner
	## (a graph opened on its own) nodes stay silent about missing inputs and
	## the missing owner and emit empty Data (LoomNodeBase.is_ownerless_preview).
	## Runtime callers, @tool scripts included, leave it false and get real errors.
	var preview : bool = false
	# --- Hierarchical (world) generation, set by LoomWorld3D (WP5) -------------
	# All zero / false outside world generation. Nested subgraph and loop
	# evaluations inherit them (LoomExecutor.build_state).
	## Execution bounds of the current cell: the cell box intersected with the
	## world bounds (the whole world bounds on the Unbounded level). World space.
	var bounds : AABB = AABB()
	## True while a LoomWorld3D cell (or its Unbounded run) is being generated.
	var has_bounds : bool = false
	## Cell size of the current level in world units (a power of two); 0 on the
	## Unbounded level and outside world generation.
	var grid_size : float = 0.0
	## Cell coordinate on the XZ plane: floor(x / grid_size), floor(z / grid_size).
	var cell_coord : Vector2i = Vector2i.ZERO
	## Depth of the current level: 1 for the coarsest grid level of the graph,
	## increasing toward finer levels; 0 on the Unbounded level and outside
	## world generation.
	var hierarchy_level : int = 0

## Deterministic per-point seed (UE $Seed parity): hashes the position
## quantized per component at *1000 (the same quantization mutate_seed.gd
## uses, so both produce agreeing values) combined with the node seed.
## Result is masked to a positive 31-bit int so it fits a PackedInt32Array.
static func point_seed( pos : Vector3, node_seed : int ) -> int:
	var px = int(round(pos.x * 1000.0))
	var py = int(round(pos.y * 1000.0))
	var pz = int(round(pos.z * 1000.0))
	return hash([px, py, pz, node_seed]) & 0x7fffffff

## point_seed( positions[i], node_seed ) for every position, as a seed stream.
## One key array is reused for the whole loop instead of a new four-element
## Array per point (the hash of an Array depends only on its elements, so the
## values are identical); about 40% cheaper than calling point_seed per point.
static func point_seed_stream( positions : PackedVector3Array, node_seed : int ) -> PackedInt32Array:
	var out := PackedInt32Array()
	var count := positions.size()
	out.resize( count )
	var key := [ 0, 0, 0, node_seed ]
	for i in count:
		var pos : Vector3 = positions[i]
		key[0] = int( round( pos.x * 1000.0 ) )
		key[1] = int( round( pos.y * 1000.0 ) )
		key[2] = int( round( pos.z * 1000.0 ) )
		out[i] = hash( key ) & 0x7fffffff
	return out

## Broadcast convention: a stream whose container holds a single element is a
## "broadcast" stream — that one value applies to every point. Streams with
## more than one element are read per point. Use this helper to compute the
## read index into a container that may be broadcast.
static func bcast_idx( container_size : int, i : int ) -> int:
	return i if container_size > 1 else 0

## Resolve the deterministic per-point RNG seed for point `i` (UE $Seed parity).
## Preference order, so randomness is reorder-/count-stable wherever possible:
##   1. an explicit per-point seed stream (the point's own $Seed), xored with the node seed
##   2. a hash of the point's position (same quantization as point_seed)
##   3. index arithmetic — last resort when neither seed nor position exists
## Both `point_seeds` and `positions` may be null or broadcast (size 1).
static func resolve_seed( point_seeds, positions, i : int, node_seed : int ) -> int:
	if point_seeds != null and point_seeds.size() > 0:
		return int(point_seeds[bcast_idx(point_seeds.size(), i)]) ^ node_seed
	if positions != null and positions.size() > 0:
		return point_seed( positions[bcast_idx(positions.size(), i)], node_seed )
	return node_seed + i * 256

## An orthonormal basis with one axis along `normal`: +Z by default, +Y when
## `axis` is "y", +X when it is "x". The two other axes are derived from `up`;
## when `up` is (nearly) parallel to the normal a world axis stands in for it.
## A zero or non-finite normal gives the identity.
static func basisFromNormal(normal: Vector3, up: Vector3 = Vector3.UP, axis: String = "z") -> Basis:
	var along := normal.normalized()
	# normalized() leaves a vector it cannot normalise at exactly zero.
	if along == Vector3.ZERO or not along.is_finite():
		return Basis.IDENTITY
	var reference := up
	if absf( along.dot( up ) ) > 0.999:
		reference = Vector3.RIGHT if absf( along.y ) >= 0.9 else Vector3.UP
	var side := reference.cross( along ).normalized()
	var third := along.cross( side )
	if axis == "x":
		return Basis( along, side, third ).orthonormalized()
	if axis == "y":
		return Basis( side, along, third ).orthonormalized()
	return Basis( side, third, along ).orthonormalized()

## Euler angles of `basis` in degrees (the order Basis.get_euler() uses).
static func basisToEuler( basis : Basis ) -> Vector3:
	var radians := basis.get_euler()
	return Vector3( rad_to_deg( radians.x ), rad_to_deg( radians.y ), rad_to_deg( radians.z ) )

## The basis for Euler angles given in degrees; inverse of basisToEuler.
static func eulerToBasis( euler : Vector3) -> Basis:
	return Basis.from_euler( Vector3( deg_to_rad( euler.x ), deg_to_rad( euler.y ), deg_to_rad( euler.z ) ) )

# --- Quaternion helpers ---------------------------------------------------
# A Quaternion stream stores each rotation as a Vector4 (x,y,z,w) so it can live
# in a PackedVector4Array container. These convert between that storage form and
# Godot's Quaternion/Basis without any degree<->radian round-trips.

static func vec4ToQuat( v : Vector4 ) -> Quaternion:
	return Quaternion( v.x, v.y, v.z, v.w )

static func quatToVec4( q : Quaternion ) -> Vector4:
	return Vector4( q.x, q.y, q.z, q.w )

static func quatToBasis( q : Quaternion ) -> Basis:
	return Basis( q )

static func basisToQuat( basis : Basis ) -> Quaternion:
	return basis.orthonormalized().get_rotation_quaternion()

# Euler (degrees) <-> Quaternion bridges, layered on the existing Euler helpers
# so both representations agree.
static func eulerToQuat( euler : Vector3 ) -> Quaternion:
	return eulerToBasis( euler ).get_rotation_quaternion()

static func quatToEuler( q : Quaternion ) -> Vector3:
	return basisToEuler( Basis( q ) )

## Read-only view of the position / rotation / size streams of one Data as
## per-point transforms. Built by Data.getTransformsStream(), which guarantees
## the arrays have the same length.
class TransformsStream:
	var positions : PackedVector3Array
	var eulers : PackedVector3Array
	var sizes : PackedVector3Array
	# When an AttrRotationQuat stream is present, getTransformsStream fills these
	# and sets use_quats = true. The quaternion path then WINS over the Euler one.
	# When absent (the default), use_quats stays false and behavior is identical
	# to the historical Euler-only path.
	var quats : PackedVector4Array
	var use_quats : bool = false

	# The bodies of LoomData.eulerToBasis and quatToBasis(vec4ToQuat()) are
	# inlined below (bit-identical: the same engine calls on the same values);
	# the nested static calls cost more than the basis itself.
	func basisAt( id: int ) -> Basis:
		if use_quats:
			var q : Vector4 = quats[id]
			return Basis( Quaternion( q.x, q.y, q.z, q.w ) )
		var e : Vector3 = eulers[id]
		return Basis.from_euler( Vector3( deg_to_rad( e.x ), deg_to_rad( e.y ), deg_to_rad( e.z ) ) )

	## Transform of point `id`: its rotation scaled by its size, at its position.
	func atIndex( id: int ) -> Transform3D:
		var basis : Basis
		if use_quats:
			var q : Vector4 = quats[id]
			basis = Basis( Quaternion( q.x, q.y, q.z, q.w ) )
		else:
			var e : Vector3 = eulers[id]
			basis = Basis.from_euler( Vector3( deg_to_rad( e.x ), deg_to_rad( e.y ), deg_to_rad( e.z ) ) )
		return Transform3D( basis.scaled( sizes[id] ), positions[id] )

	## Transform of point `id` with the uniform `scale` in place of its size.
	func atIndexAbsScale( id: int, scale: float ) -> Transform3D:
		return Transform3D( basisAt( id ).scaled( Vector3( scale, scale, scale ) ), positions[id] )

	func size() -> int:
		return positions.size()

## What nodes pass to each other: a table of points stored by column. Each
## entry of `streams` is one column, a Dictionary { container, name, data_type }
## whose container holds one value per point (or a single value that applies
## to every point).
class Data:
	var streams : Dictionary = {}
	var last_added_stream_name : String
	var tags : PackedStringArray = PackedStringArray()
	# Per-data attribute domain (UE @Data parity). Maps attribute name -> a small
	# record { value, data_type }. Addressed via the "@data." selector prefix in
	# findStream()/registerStream(). Absent/empty == historical behavior.
	var data_attrs : Dictionary = {}
	# Spatial data type lattice marker. Defaults to Points so absent == today.
	var kind : Kind = Kind.Points
	# Deferred spatial description (a LoomSpatial: spline, surface, volume, composite)
	# carried alongside — or instead of — point streams. null for plain point data.
	# Shapes are immutable value objects, so copies share the reference. A
	# shape-bearing Data may have zero points. Setting a shape makes `kind` follow
	# shape.get_kind(); clearing it (null) leaves `kind` as it was.
	var shape : LoomSpatial = null:
		set( value ):
			shape = value
			if value != null:
				kind = value.get_kind() as Kind

	## A zero-point Data carrying `spatial` (kind follows the shape).
	static func from_shape( spatial : LoomSpatial ) -> Data:
		var d := Data.new()
		d.shape = spatial
		return d

	## True when this Data carries a spatial shape.
	func has_shape() -> bool:
		return shape != null

	## Copies everything that is not a per-point stream from `src`: tags, per-data
	## attributes, the kind marker and the spatial shape. EVERY site that rebuilds a
	## Data from another one (filter, duplicate, graph boundaries, output nodes) must
	## go through this, so new metadata added here reaches all of them at once.
	func copy_meta_from( src : Data ) -> Data:
		tags = src.tags.duplicate()
		data_attrs = src.data_attrs.duplicate( true )
		# Shape first: its setter derives kind; then copy the source kind verbatim.
		shape = src.shape
		kind = src.kind
		return self

	## Stable hash of the whole Data: stream order, names, types and contents, tags,
	## per-data attributes, kind and shape. Equal content gives an equal hash across
	## processes for plain values; object-valued elements hash by resource path (or
	## instance id when unsaved), so two Data are only "equal" if they reference the
	## same objects. Used as a cache key, never for security.
	func content_hash() -> int:
		var h : int = hash( [ int(kind), last_added_stream_name, Array( tags ) ] )
		for stream_name in streams:
			var stream : Dictionary = streams[stream_name]
			h = hash( [ h, stream_name, int(stream.data_type), _container_content_hash( stream.container ) ] )
		for attr_name in data_attrs:
			var rec = data_attrs[attr_name]
			var value = rec.get( "value", null ) if rec is Dictionary else rec
			h = hash( [ h, attr_name, _value_content_hash( value ) ] )
		if shape != null:
			h = hash( [ h, shape.get_type_name(), shape.content_hash() ] )
		return h

	static func _value_content_hash( value ) -> int:
		if value is Object:
			if not is_instance_valid( value ):
				return 0
			if value is Resource and value.resource_path != "":
				return hash( value.resource_path )
			return value.get_instance_id()
		return hash( value )

	static func _container_content_hash( container ) -> int:
		if container is Array:
			var h : int = container.size()
			for element in container:
				h = hash( [ h, _value_content_hash( element ) ] )
			return h
		return hash( container )


	## Variant type of the packed array behind each DataType that is stored in
	## one. The types missing here (Resource, NodeMesh, NodePath, Transform) are
	## stored in an Array.
	const _PACKED_STORAGE := {
		DataType.Bool : TYPE_PACKED_BYTE_ARRAY,
		DataType.Int : TYPE_PACKED_INT32_ARRAY,
		DataType.Float : TYPE_PACKED_FLOAT32_ARRAY,
		DataType.Vector : TYPE_PACKED_VECTOR3_ARRAY,
		DataType.String : TYPE_PACKED_STRING_ARRAY,
		DataType.Color : TYPE_PACKED_COLOR_ARRAY,
		DataType.Quaternion : TYPE_PACKED_VECTOR4_ARRAY,
		DataType.Vector2 : TYPE_PACKED_VECTOR2_ARRAY,
		DataType.Vector4 : TYPE_PACKED_VECTOR4_ARRAY,
		DataType.Int64 : TYPE_PACKED_INT64_ARRAY,
		DataType.Double : TYPE_PACKED_FLOAT64_ARRAY,
	}

	## The DataType a packed array stands for when none is declared with it.
	## PackedVector4Array reads as Quaternion; Vector4 must be declared.
	const _INFERRED_TYPES := {
		TYPE_PACKED_BYTE_ARRAY : DataType.Bool,
		TYPE_PACKED_INT32_ARRAY : DataType.Int,
		TYPE_PACKED_FLOAT32_ARRAY : DataType.Float,
		TYPE_PACKED_VECTOR3_ARRAY : DataType.Vector,
		TYPE_PACKED_STRING_ARRAY : DataType.String,
		TYPE_PACKED_COLOR_ARRAY : DataType.Color,
		TYPE_PACKED_VECTOR4_ARRAY : DataType.Quaternion,
		TYPE_PACKED_VECTOR2_ARRAY : DataType.Vector2,
		TYPE_PACKED_INT64_ARRAY : DataType.Int64,
		TYPE_PACKED_FLOAT64_ARRAY : DataType.Double,
	}

	## A new empty container for streams of `data_type`: a packed array, or a
	## typed Array for object and transform streams. Null (after an error) for
	## a value that is not a storable DataType.
	static func newContainerOfType( data_type : DataType ):
		var packed_type : int = _PACKED_STORAGE.get( data_type, TYPE_NIL )
		if packed_type != TYPE_NIL:
			return type_convert( [], packed_type )
		match data_type:
			DataType.Resource:
				return Array( [], TYPE_OBJECT, &"Resource", null )
			DataType.NodeMesh, DataType.NodePath:
				return Array( [], TYPE_OBJECT, &"Node", null )
			DataType.Transform:
				return Array( [], TYPE_TRANSFORM3D, &"", null )
		push_error( "newContainerOfType(%d) type not supported" % data_type )
		return null

	static func writeValue( container, index : int, value, data_type : DataType ) -> void:
		match data_type:
			DataType.Bool:
				var typed_container : PackedByteArray = container
				typed_container[index] = 1 if bool(value) else 0
			DataType.Int:
				var typed_container : PackedInt32Array = container
				typed_container[index] = int(value)
			DataType.Float:
				var typed_container : PackedFloat32Array = container
				typed_container[index] = float(value)
			DataType.Vector:
				var typed_container : PackedVector3Array = container
				typed_container[index] = value
			DataType.String:
				var typed_container : PackedStringArray = container
				typed_container[index] = str(value)
			DataType.Resource:
				var typed_container : Array = container
				typed_container[index] = value
			DataType.NodeMesh:
				var typed_container : Array = container
				typed_container[index] = value
			DataType.NodePath:
				var typed_container : Array = container
				typed_container[index] = value
			DataType.Color:
				var typed_container : PackedColorArray = container
				typed_container[index] = value
			DataType.Quaternion:
				var typed_container : PackedVector4Array = container
				if value is Quaternion:
					typed_container[index] = LoomData.quatToVec4( value )
				else:
					typed_container[index] = value
			DataType.Vector2:
				var typed_container : PackedVector2Array = container
				if value is Vector2 or value is Vector2i:
					typed_container[index] = Vector2( value )
				else:
					push_error( "writeValue(Vector2): cannot store a %s" % type_string( typeof( value ) ) )
			DataType.Vector4:
				var typed_container : PackedVector4Array = container
				if value is Vector4 or value is Vector4i:
					typed_container[index] = Vector4( value )
				elif value is Quaternion:
					typed_container[index] = LoomData.quatToVec4( value )
				elif value is Color:
					typed_container[index] = Vector4( value.r, value.g, value.b, value.a )
				else:
					push_error( "writeValue(Vector4): cannot store a %s" % type_string( typeof( value ) ) )
			DataType.Transform:
				var typed_container : Array = container
				if value is Transform3D:
					typed_container[index] = value
				elif value is Basis:
					typed_container[index] = Transform3D( value, Vector3.ZERO )
				else:
					push_error( "writeValue(Transform): cannot store a %s" % type_string( typeof( value ) ) )
			DataType.Int64:
				var typed_container : PackedInt64Array = container
				typed_container[index] = int(value)
			DataType.Double:
				var typed_container : PackedFloat64Array = container
				typed_container[index] = float(value)
			_:
				push_error( "writeValue(%d) type not supported" % [ data_type ])

	## The DataType to register `container` with when the caller declares none,
	## or Invalid when the container says too little (an untyped Array, a value
	## that is not a container).
	static func _inferContainerType( container ) -> DataType:
		var inferred = _INFERRED_TYPES.get( typeof( container ) )
		if inferred != null:
			return inferred
		if container is Array and container.get_typed_builtin() == TYPE_TRANSFORM3D:
			return DataType.Transform
		return DataType.Invalid

	## True when `container` is the storage newContainerOfType( data_type )
	## creates. Resource / NodeMesh / NodePath accept any Array (historically
	## untyped arrays are registered for them); Transform accepts a typed
	## Array[Transform3D] or an untyped Array holding only Transform3D values;
	## Vector4 and Quaternion share PackedVector4Array.
	static func containerMatchesType( container, data_type : DataType ) -> bool:
		match data_type:
			DataType.Bool:
				return container is PackedByteArray
			DataType.Int:
				return container is PackedInt32Array
			DataType.Float:
				return container is PackedFloat32Array
			DataType.Vector:
				return container is PackedVector3Array
			DataType.String:
				return container is PackedStringArray
			DataType.Resource, DataType.NodeMesh, DataType.NodePath:
				return container is Array
			DataType.Color:
				return container is PackedColorArray
			DataType.Quaternion, DataType.Vector4:
				return container is PackedVector4Array
			DataType.Vector2:
				return container is PackedVector2Array
			DataType.Transform:
				if not ( container is Array ):
					return false
				if container.get_typed_builtin() == TYPE_TRANSFORM3D:
					return true
				if container.is_typed():
					return false
				for element in container:
					if not ( element is Transform3D ):
						return false
				return true
			DataType.Int64:
				return container is PackedInt64Array
			DataType.Double:
				return container is PackedFloat64Array
		return false

	## The extended attribute types (Vector2, Vector4, Transform, Int64, Double).
	## registerStream refuses a container that does not match one of these
	## types instead of storing a mistyped stream.
	static func isExtendedType( data_type : DataType ) -> bool:
		return data_type == DataType.Vector2 or data_type == DataType.Vector4 \
			or data_type == DataType.Transform or data_type == DataType.Int64 \
			or data_type == DataType.Double

	## One-element Data holding `value` in stream `name` (e.g. to feed a graph
	## input or a runtime parameter). The type is inferred from the value when
	## `data_type` is Invalid.
	static func scalar( name : String, value, data_type : DataType = DataType.Invalid ) -> Data:
		var data := Data.new()
		if data_type == DataType.Invalid:
			data_type = LoomData.canonical_numeric_type( name, _inferValueType( value ) )
		if data_type == DataType.Invalid:
			push_warning( "Data.scalar('%s'): unsupported value type %s" % [ name, type_string( typeof( value ) ) ] )
			return data
		var new_container = data.addStream( name, data_type )
		if new_container == null:
			return data
		new_container.resize( 1 )
		writeValue( new_container, 0, value, data_type )
		return data

	# Same mapping as LoomNodeBase.getFlowDataTypeFromObject (kept local so
	# flow_data.gd does not depend on node.gd), plus StringName, Quaternion and
	# Node values.
	static func _inferValueType( value ) -> DataType:
		match typeof( value ):
			TYPE_BOOL:
				return DataType.Bool
			TYPE_INT:
				return DataType.Int
			TYPE_FLOAT:
				return DataType.Float
			TYPE_STRING, TYPE_STRING_NAME:
				return DataType.String
			TYPE_VECTOR3:
				return DataType.Vector
			TYPE_COLOR:
				return DataType.Color
			TYPE_QUATERNION, TYPE_VECTOR4:
				return DataType.Quaternion
			TYPE_VECTOR2, TYPE_VECTOR2I:
				return DataType.Vector2
			TYPE_TRANSFORM3D:
				return DataType.Transform
		if value is Resource:
			return DataType.Resource
		if value is Node:
			return DataType.NodeMesh
		return DataType.Invalid

	# findStream without the push_error noise for absent streams, so the
	# convenience readers fall back to their defaults silently.
	func _findStreamQuiet( name : String ):
		if name == "":
			return null
		var stored = streams.get( name )
		if stored != null and not name.contains( "." ) and not _is_selector_keyword( name ):
			return stored
		if name == "@last":
			if last_added_stream_name == "":
				return null
			return findStream( name )
		if name.begins_with( DataAttrPrefix ):
			return findStream( name )
		var translated : String = translateStreamName( name )
		var parts := translated.split( "." )
		if parts.size() > 2:
			return null
		if parts.size() == 2:
			var root = findStream( parts[0] )
			if root == null or getSubStreamIndex( parts[1] ) == -1:
				return null
			if getSubStreamIndex( parts[1] ) >= _componentCount( root.data_type ):
				return null
		return findStream( name )

	static func _readElement( stream : Dictionary, index : int ):
		var value = stream.container[ index ]
		if stream.data_type == DataType.Bool:
			return bool( value )
		return value

	## Element 0 of stream `name`, else the per-data attribute `name`, else
	## `default`. Accepts every selector findStream accepts ("@last",
	## "position.x", "@data.foo", "Yaw").
	func first( name : String, default = null ):
		return value_at( name, 0, default )

	## Value of stream `name` for point `i`, honouring broadcast: a one-element
	## stream (and a per-data attribute, "@data.<name>" or a plain name with no
	## stream) applies to every point (LoomData.bcast_idx). Returns `default`
	## when the name resolves to nothing or `i` is outside the stream. Bool
	## streams come back as bool, like first(). Same selectors as first().
	func value_at( name : String, i : int, default = null ):
		# A component of a stored stream ("position.x") is read from the parent
		# element. Going through findStream would build the whole component
		# stream for this one value, which makes a per-point loop quadratic.
		var dot := name.find( "." )
		if dot > 0:
			var root_name := name.substr( 0, dot )
			var root = streams.get( root_name )
			if root != null and not root_name.begins_with( "$" ) and not _is_selector_keyword( root_name ):
				var slot : int = getSubStreamIndex( name.substr( dot + 1 ) )
				var root_count : int = root.container.size()
				if slot != -1 and slot < _componentCount( root.data_type ) and root_count > 0:
					var root_idx := LoomData.bcast_idx( root_count, i )
					if i < 0 or root_idx >= root_count:
						return default
					return root.container[ root_idx ][ slot ]
		var stream = _findStreamQuiet( name )
		if stream != null and stream.container.size() > 0:
			var count : int = stream.container.size()
			var idx := LoomData.bcast_idx( count, i )
			if i < 0 or idx >= count:
				return default
			return _readElement( stream, idx )
		if not name.begins_with( DataAttrPrefix ) and data_attrs.has( name ):
			return get_data_attr( name, default )
		return default

	## The packed container (or Array for Resource/Node streams) of stream
	## `name`, or null when absent. Same selectors as first().
	func container( name : String ):
		var stream = _findStreamQuiet( name )
		if stream == null:
			return null
		return stream.container

	## Set per-data attribute `name` (read back with get_data_attr, first() or
	## the "@data.<name>" selector). Type inferred when `data_type` is Invalid.
	## A data attribute holds ONE value: prefer this over
	## registerStream("@data.<name>", container), which silently keeps only
	## element 0 of a multi-element container (it now warns).
	func set_data_attr( name : String, value, data_type : DataType = DataType.Invalid ) -> void:
		if data_type == DataType.Invalid:
			data_type = _inferValueType( value )
		if data_type == DataType.Invalid:
			push_warning( "Data.set_data_attr('%s'): unsupported value type %s" % [ name, type_string( typeof( value ) ) ] )
			return
		# Store exactly what registerStream("@data.<name>", ...) would store:
		# the value coerced to the declared type (Bool as a 0/1 byte).
		var coerced = newContainerOfType( data_type )
		if coerced == null:
			return
		coerced.resize( 1 )
		writeValue( coerced, 0, value, data_type )
		var holder : Dictionary = { "container" : coerced }
		data_attrs[ name ] = { "value" : holder.container[0], "data_type" : data_type }

	func get_data_attr( name : String, default = null ):
		var rec = data_attrs.get( name, null )
		if rec == null:
			return default
		if rec.data_type == DataType.Bool and rec.value != null:
			return bool( rec.value )
		return rec.value

	func numFields() -> int:
		return streams.size()

	## Number of points: the length of the first stream, 0 without streams.
	func size() -> int:
		# Iterating the dictionary avoids building its keys() array.
		for first_name in streams:
			return streams[ first_name ].container.size()
		return 0

	func hasStream( name : StringName ) -> bool:
		return streams.has( name )

	func hasStreamOfType( name : StringName, data_type : DataType ) -> bool:
		var stream = streams.get( name )
		return stream != null and stream.data_type == data_type

	## The container of the stream stored as `name` when its type is exactly
	## `data_type`, else null. Takes stored names only, no selectors.
	func getContainerChecked( name : String, data_type : DataType ):
		var stream = streams.get( name )
		if stream == null or stream.data_type != data_type:
			return null
		return stream.container

	## The stream name a selector shorthand stands for: "@last" is the stream
	## added last, Yaw / Pitch / Roll are components of `rotation`, and a
	## "$Alias" is its canonical stream unless a stream has that literal name.
	## Any other name comes back unchanged.
	func translateStreamName( name : String ):
		# Every shorthand is three to five characters long.
		var length := name.length()
		if length >= 3 and length <= 5:
			if name == "@last":
				if last_added_stream_name.is_empty():
					push_error( "@last is not valid" )
				return last_added_stream_name
			if name == "Yaw":
				return "rotation.Y"
			if name == "Pitch":
				return "rotation.X"
			if name == "Roll":
				return "rotation.Z"
		if name.begins_with( "$" ) and not streams.has( name ):
			var canonical := LoomData.resolveSelectorAlias( name )
			if canonical != "":
				return canonical
		return name

	## True for the names findStream answers itself even when a stream is
	## stored under them: "@last", Yaw / Pitch / Roll, "index" and (in any
	## letter case) front / up / right. All are at most five characters long.
	static func _is_selector_keyword( name : String ) -> bool:
		match name.length():
			2:
				return name.to_lower() == "up"
			3:
				return name == "Yaw"
			4:
				return name == "Roll"
			5:
				if name == "@last" or name == "Pitch" or name == "index":
					return true
				var lowered := name.to_lower()
				return lowered == "front" or lowered == "right"
		return false

	## True when registerStream stores `name` under itself: a non-empty String
	## or StringName with no selector syntax ("@last", "@data.", "$alias",
	## "a.b") that is not one of the Yaw/Pitch/Roll shorthands
	## translateStreamName rewrites.
	static func _isPlainStreamName( name ) -> bool:
		if not ( name is String or name is StringName ):
			return false
		var text : String = name
		if text.is_empty() or text.contains( "." ):
			return false
		var lead := text.unicode_at( 0 )
		if lead == 0x40 or lead == 0x24:	# "@" or "$"
			return false
		var length := text.length()
		if length < 3 or length > 5:
			return true
		return text != "Yaw" and text != "Pitch" and text != "Roll"

	## Position of each component letter inside a vector or colour value.
	const _COMPONENT_SLOTS := {
		"X" : 0, "R" : 0,
		"Y" : 1, "G" : 1,
		"Z" : 2, "B" : 2,
		"W" : 3, "A" : 3,
	}

	## Index (0..3) of the component a selector suffix names, in either letter
	## case: x/y/z/w or r/g/b/a. -1 for anything else.
	func getSubStreamIndex(  sub_comp : String ):
		return _COMPONENT_SLOTS.get( sub_comp.to_upper(), -1 )

	## Number of addressable components (.x/.y/.z/.w, .r/.g/.b/.a) of a stream type.
	static func _componentCount( data_type : DataType ) -> int:
		match data_type:
			DataType.Vector:
				return 3
			DataType.Color, DataType.Vector4, DataType.Quaternion:
				return 4
			DataType.Vector2:
				return 2
		return 0

	## Why component `sub_comp` of `stream` cannot be addressed, or "" when it
	## can. The reading and the writing side word two of the messages
	## differently; `reading` picks the wording.
	func _component_problem( stream : Dictionary, sub_comp : String, reading : bool ) -> String:
		var slot : int = getSubStreamIndex( sub_comp )
		if slot == -1:
			return ( "Invalid sub_stream name %s" if reading else "Invalid sub stream name %s" ) % sub_comp
		var available := _componentCount( stream.data_type )
		if available == 0:
			return "%s.Parent stream must be of type Vector, Vector2, Vector4, Quaternion or Color" % ( "getSubStream" if reading else "setSubStream" )
		if stream.data_type == DataType.Vector and slot == 3:
			return "Vector parent does not support W/A component"
		if slot >= available:
			return "%s parent does not support component %s" % [ LoomData._data_type_label( stream.data_type ), sub_comp ]
		return ""

	## A stream that is computed on request and not stored in `streams`.
	static func _derived_stream( name : String, data_type : DataType, values ) -> Dictionary:
		return { "data_type" : data_type, "container" : values, "name" : name }

	## One component of a vector or colour stream as a Float stream named
	## "<stream>.<component>". Null, after an error, when the stream has no
	## such component.
	func getSubStream( stream : Dictionary, sub_comp : String ):
		var problem := _component_problem( stream, sub_comp, true )
		if problem != "":
			push_error( problem )
			return null
		var values := _Columns.component( stream.container, getSubStreamIndex( sub_comp ) )
		return _derived_stream( "%s.%s" % [ stream.name, sub_comp ], DataType.Float, values )

	## Replaces one component of every element of `stream` with the values of
	## `sub_container` (one per element). Returns null on success, otherwise
	## the reason as text, and then `stream` is unchanged.
	func setSubStream( stream : Dictionary, sub_comp : String, sub_container  ):
		var problem := _component_problem( stream, sub_comp, false )
		if problem != "":
			return problem
		var whole = stream.container
		if sub_container.size() != whole.size():
			return "Container sizes do not match (%d vs %d)" % [ sub_container.size(), whole.size() ]
		# The stream gets a patched copy: whoever still holds the previous
		# container (an upstream node's output, a cached result) must keep
		# seeing the values it had.
		var patched = null
		if _Columns.holds_numbers( sub_container ):
			patched = _Columns.with_component( whole, getSubStreamIndex( sub_comp ), sub_container )
		if patched == null:
			return "Component values must be numbers, not a %s" % type_string( typeof( sub_container ) )
		stream.container = patched
		return null

	## The stream a selector names, or null. A stream is a Dictionary with
	## `container`, `name` and `data_type`. Besides stored names, a selector
	## can be "@last", "@data.<attribute>" (a one-element broadcast stream),
	## Yaw / Pitch / Roll, a "$Alias", front / up / right (derived from
	## `rotation`), "index", or "<any of these>.<component>". Derived streams
	## are built on each call; changing them changes nothing in this Data.
	func findStream( name : String ):
		# Nearly every call asks for a stored stream by its plain name.
		if not name.contains( "." ):
			var stored = streams.get( name )
			if stored != null:
				if not _is_selector_keyword( name ):
					return stored
			elif name.length() > 5 and not name.begins_with( "$" ):
				# Too long for a keyword and not an alias: simply not there.
				return null
		return _resolve_selector( name )

	func _resolve_selector( selector : String ):
		var name : String = translateStreamName( selector )
		if name.length() > DataAttrPrefix.length() and name.begins_with( DataAttrPrefix ):
			return _data_attr_stream( name )
		var length := name.length()
		if length == 2 or length == 5:
			match name.to_lower():
				"right":
					return _direction_stream( name, 0, false )
				"up":
					return _direction_stream( name, 1, false )
				"front":
					return _direction_stream( name, 2, true )
			if name == "index":
				return _derived_stream( "Index", DataType.Int, _Columns.ramp( size() ) )
		var dot := name.find( "." )
		if dot == -1:
			return streams.get( name )
		if name.find( ".", dot + 1 ) != -1:
			return null
		var root_name := name.substr( 0, dot )
		var root = findStream( root_name )
		if root == null:
			push_error( "Failed to find stream root %s" % root_name )
			return null
		return getSubStream( root, name.substr( dot + 1 ) )

	## "@data.<attribute>" as a one-element stream, which reads as the same
	## value for every point under the broadcast rule. Null when the attribute
	## is not set.
	func _data_attr_stream( selector : String ):
		var record = data_attrs.get( selector.substr( DataAttrPrefix.length() ) )
		if record == null:
			return null
		var holder = newContainerOfType( record.data_type )
		if holder == null:
			return null
		holder.resize( 1 )
		writeValue( holder, 0, record.value, record.data_type )
		return _derived_stream( selector, record.data_type, holder )

	## One basis axis per point, from the Euler `rotation` stream. Null when
	## the Data has no `rotation`.
	func _direction_stream( name : String, column : int, flipped : bool ):
		var rotation = streams.get( AttrRotation )
		if rotation == null:
			return null
		return _derived_stream( name, DataType.Vector, _Columns.basis_axis( rotation.container, column, flipped ) )

	## Stores `container` as stream `name`, replacing a stream of that name.
	## `data_type` is inferred from a packed container when left Invalid.
	## The name may also be "@last", "@data.<attribute>" (sets the per-data
	## attribute from element 0), Yaw / Pitch / Roll, a "$Alias", or
	## "<stream>.<component>" (overwrites that component of a stored stream).
	## Returns null when done, or the reason as text when the write was
	## refused. An empty name or a null container is reported with push_error
	## and returns null.
	func registerStream( name : String, container, data_type : DataType = LoomData.DataType.Invalid ):
		if name.is_empty():
			push_error( "registerStream name can't be empty of data_type %d" % [ data_type ] )
			return null
		if container == null:
			push_error( "registerStream. Can't register a null container with name %s" % name )
			return null
		name = translateStreamName( name )
		if name.length() > DataAttrPrefix.length() and name.begins_with( DataAttrPrefix ):
			return _register_data_attr( name, container, data_type )
		var dot := name.find( "." )
		if dot != -1:
			if name.find( ".", dot + 1 ) != -1:
				return "Too many '.' in stream name"
			var root_name := name.substr( 0, dot )
			var root = streams.get( root_name )
			if root == null:
				return "Failed to find stream %s" % root_name
			return setSubStream( root, name.substr( dot + 1 ), container )
		var refusal = _store_stream( name, container, data_type )
		if refusal != null:
			return refusal
		last_added_stream_name = name
		return null

	## Per-data attribute write ("@data.<attribute>", UE @Data). The container
	## is read as a broadcast: element 0, if any, becomes the value.
	func _register_data_attr( selector : String, container, data_type : DataType ):
		if data_type == DataType.Invalid:
			data_type = _inferContainerType( container )
		if data_type == DataType.Invalid:
			return "Invalid container type"
		if container.size() > 1:
			# Element 0 wins; a longer container is almost always a mistake of
			# the caller, so say so.
			push_warning( "registerStream('%s'): per-data attribute got %d elements; only element 0 is kept" % [ selector, container.size() ] )
		var value = container[0] if container.size() > 0 else null
		data_attrs[ selector.substr( DataAttrPrefix.length() ) ] = { "value" : value, "data_type" : data_type }
		last_added_stream_name = selector
		return null

	## Checks and stores a per-point stream under the plain name `name`.
	## Returns null when stored, or the reason it was refused.
	func _store_stream( name : String, container, data_type : DataType ):
		if data_type == DataType.Invalid:
			data_type = _inferContainerType( container )
			if data_type == DataType.Invalid:
				return "Invalid container type"

		# Canonical attributes have one fixed type (CANONICAL_ATTRIBUTE_TYPES).
		var canonical_error := LoomData.canonical_type_error( name, data_type )
		if canonical_error != "":
			push_error( "registerStream: " + canonical_error )
			return canonical_error

		# A container that is not the declared type's storage is refused when
		# either side is an extended type (Vector2, Vector4, Transform, Int64,
		# Double), so a mistyped stream fails here instead of downstream.
		if typeof( container ) != _PACKED_STORAGE.get( data_type, TYPE_NIL ) and not containerMatchesType( container, data_type ):
			var mismatch := "registerStream: '%s' declared %s but the container is a %s; registration refused" % [
				name, LoomData._data_type_label( data_type ), type_string( typeof( container ) ) ]
			if isExtendedType( data_type ) or isExtendedType( _inferContainerType( container ) ):
				push_error( mismatch )
				return mismatch
			# Historical types keep registering (third-party nodes may rely on
			# it) but no longer silently.
			push_warning( mismatch.replace( "; registration refused", "" ) )

		var previous = streams.get( name )
		if previous != null and previous.data_type != data_type:
			push_warning("Stream name conflict: '%s' already exists with data_type %d, overwriting with data_type %d" % [name, previous.data_type, data_type])

		_warn_on_length_mismatch( name, container.size() )
		streams[ name ] = {
			"container" : container,
			"name" : name,
			"data_type" : data_type
		}
		return null

	## Stream-length invariant: once a Data carries points, every per-point
	## stream is either as long as the point count or a one-element broadcast.
	## Any other non-empty length corrupts per-point reads downstream. This
	## only warns, because nodes legitimately pass through such states while
	## they build a Data up. Empty containers are exempt (register, then fill).
	func _warn_on_length_mismatch( name : String, length : int ) -> void:
		if length <= 1:
			return
		var point_count : int = size()
		if point_count <= 0 or length == point_count:
			return
		# size() may be the length of the very stream being replaced, so the
		# point count is taken from the first other stream that has one.
		for other_name in streams:
			if other_name == name:
				continue
			var other_length : int = streams[ other_name ].container.size()
			if other_length > 1:
				if length != other_length:
					push_warning("registerStream: stream '%s' has %d elements but this Data holds %d points — per-point streams must match the point count or be length 1 (broadcast). Downstream per-point reads may be corrupted." % [name, length, other_length])
				return

	## Adds a stream of `data_type` with one default element per existing
	## point and returns its container, ready to be filled. Null after an
	## error for an empty name or a type that cannot be stored.
	func addStream( name : String, data_type : DataType):
		if name.is_empty():
			push_error( "addStream: name can't be empty" )
			return null
		var fresh = newContainerOfType( data_type )
		var point_count := size()
		if fresh != null and point_count > 0:
			fresh.resize( point_count )
		registerStream( name, fresh, data_type )
		return fresh

	## Removes the stream stored as `name`, if there is one.
	func delStream( name : String):
		streams.erase( name )

	## Gives stream `name` a private copy of its container and returns that
	## copy, so the caller can change values without touching a container
	## another Data shares. Null, after an error, when there is no such stream.
	func cloneStream( name : String ):
		var stream = findStream( name )
		if not stream:
			push_error( "cloneStream: Data does not have a stream named %s" % name )
			return null
		var packed_type : int = _PACKED_STORAGE.get( stream.data_type, TYPE_NIL )
		var copy
		if packed_type != TYPE_NIL and stream.container is Array:
			# An Array registered under a packed type becomes the packed array.
			copy = type_convert( stream.container, packed_type )
		else:
			copy = stream.container.duplicate()
		stream.container = copy
		return copy

	## The container `old_stream` has after keeping only the points `indices`
	## (in that order). A one-element stream of a Data with more points is a
	## broadcast and is copied whole.
	func filteredStream( old_stream : Dictionary, indices : PackedInt32Array ):
		var source = old_stream.container
		if size() > 1 and source.size() == 1:
			return source.duplicate()
		return _gather_stream( old_stream, indices )

	## The elements `picks` of the stream's container in a new container
	## (filteredStream without the broadcast rule). Null after an error.
	##
	## A packed container comes back as the same packed type. An Array
	## registered under a packed type is converted to that packed array first.
	## Object streams come back as an Array: typed for transforms and for
	## resources that were typed, untyped otherwise.
	func _gather_stream( stream : Dictionary, picks : PackedInt32Array ):
		var source = stream.container
		var packed_type : int = _PACKED_STORAGE.get( stream.data_type, TYPE_NIL )
		var picked
		if packed_type != TYPE_NIL and typeof( source ) == packed_type:
			picked = _Columns.pick( source, picks )
		else:
			picked = _gather_irregular( stream, packed_type, picks )
		# A loop the engine stopped (an index outside the stream, an element of
		# the wrong class) leaves a short result; the stream is then dropped
		# rather than passed on with fewer values than points.
		if picked == null or picked.size() != picks.size():
			return null
		return picked

	## The gather for everything but a packed stream in its own storage: object
	## and transform streams, and streams whose container is not the storage of
	## their declared type.
	func _gather_irregular( stream : Dictionary, packed_type : int, picks : PackedInt32Array ):
		var data_type : int = stream.data_type
		var source = stream.container
		if packed_type == TYPE_NIL and not ( data_type == DataType.Resource or data_type == DataType.NodeMesh \
				or data_type == DataType.NodePath or data_type == DataType.Transform ):
			push_error( "filteredStream: stream '%s' has unsupported data_type %d" % [ stream.get( "name", "" ), data_type ] )
			return null
		if source is Array:
			if packed_type != TYPE_NIL:
				return _Columns.pick( type_convert( source, packed_type ), picks )
			var target : Array = []
			if data_type == DataType.Transform or ( data_type == DataType.Resource and source.is_typed() ):
				target = newContainerOfType( data_type )
			return _Columns.pick_into( target, source, picks )
		if _Columns.is_packed( source ):
			return _Columns.pick( source, picks )
		push_error( "filteredStream: stream '%s' has no container to read (%s)" % [ stream.get( "name", "" ), type_string( typeof( source ) ) ] )
		return null

	## An independent copy: same streams in the same order, each with its own
	## container, plus tags, per-data attributes, kind and shape.
	func duplicate() -> Data:
		var twin := Data.new()
		var twin_streams : Dictionary = twin.streams
		for name in streams:
			var original = streams[ name ]
			var copy = original.duplicate()
			copy[ "container" ] = original[ "container" ].duplicate()
			twin_streams[ name ] = copy
		twin.last_added_stream_name = last_added_stream_name
		return twin.copy_meta_from( self )

	# Schema-preserving, row-empty clone: every stream is present with the same
	# name and DataType but zero elements (unlike filter([]), which keeps
	# broadcast/length-1 streams), plus tags/data_attrs/kind carried over. Used by
	# nodes that route a whole set elsewhere and must still emit the input's schema
	# on the other output (e.g. branch), so downstream merges/filters see the
	# expected streams instead of a bare empty Data.
	func emptyLike() -> Data:
		var schema := Data.new()
		for stream in streams.values():
			schema.registerStream( stream.name, newContainerOfType( stream.data_type ), stream.data_type )
		return schema.copy_meta_from( self )

	## A new Data holding the points `indices` of this one, in that order (an
	## index may repeat). Broadcast streams, tags, per-data attributes, kind
	## and shape carry over unchanged.
	func filter( indices : PackedInt32Array ) -> Data:
		var result := Data.new()
		var kept : Dictionary = result.streams
		var has_broadcasts : bool = size() > 1
		var wanted : int = indices.size()
		# Length of the first stream of `result`, or -1 while it has none.
		var first_length : int = -1
		for stream in streams.values():
			var source = stream.container
			var data_type : int = stream.data_type
			var picked
			if has_broadcasts and source.size() == 1:
				picked = source.duplicate()
			else:
				var packed_type : int = _PACKED_STORAGE.get( data_type, TYPE_NIL )
				if packed_type != TYPE_NIL and typeof( source ) == packed_type:
					# The usual case of _gather_stream, without the extra call.
					picked = _Columns.pick( source, indices )
					if picked != null and picked.size() != wanted:
						picked = null
				else:
					picked = _gather_stream( stream, indices )
				# Registering a gathered stream normally checks nothing that can
				# fail: the name is already a plain stored name, the type is the
				# one it had, the storage fits the type and the length is that of
				# every other gathered stream. Then the stream is stored directly;
				# registerStream would store the same and log nothing.
				if picked != null and typeof( picked ) == ( TYPE_ARRAY if packed_type == TYPE_NIL else packed_type ) \
						and _isPlainStreamName( stream.name ):
					var key : String = stream.name
					var canonical_type = LoomData.CANONICAL_ATTRIBUTE_TYPES.get( key )
					var length : int = picked.size()
					if not kept.has( key ) \
							and ( canonical_type == null or canonical_type == data_type ) \
							and ( first_length <= 0 or length <= 1 or length == first_length ):
						kept[ key ] = { "container" : picked, "name" : key, "data_type" : data_type }
						result.last_added_stream_name = key
						if first_length < 0:
							first_length = length
						continue
			result.registerStream( stream.name, picked, data_type )
			first_length = -1 if kept.is_empty() else result.size()
		return result.copy_meta_from( self )

	## Prints every stream with all its values. Debugging aid.
	func dump( title : String ):
		var lines := PackedStringArray( [ "== %s (%d streams) ==" % [ title, streams.size() ] ] )
		for stream in streams.values():
			var values = stream.container
			lines.append( "%s (%s) %d elems" % [ stream.name, stream.data_type, values.size() ] )
			for value in values:
				lines.append( "  %s" % str( value ) )
		print( "\n".join( lines ) )

	## Adds the three transform streams with `num_points` elements each:
	## `position` and `rotation` zeroed, `size` set to one.
	func addCommonStreams( num_points : int ):
		for attribute in [ AttrPosition, AttrRotation, AttrSize ]:
			var column : PackedVector3Array = addStream( attribute, DataType.Vector )
			# addStream sized it for the points already present; the requested
			# count applies from here on.
			column.resize( num_points )
			if attribute == AttrSize:
				column.fill( Vector3.ONE )

	## The container of Vector stream `stream_name`, or an empty array when
	## there is no such Vector stream.
	func getVector3Container( stream_name : StringName ) -> PackedVector3Array:
		var stream = streams.get( stream_name )
		if stream == null or stream.data_type != DataType.Vector:
			return PackedVector3Array()
		return stream.container

	## Register per-point bounds (UE BoundsMin/BoundsMax parity) from full extents,
	## as a box centered on each point: bounds_min = -extent/2, bounds_max = +extent/2.
	## Generators use this to record a sample's spatial extent (spacing, segment
	## length, surface size) WITHOUT inflating AttrSize — which would otherwise be
	## applied as a Transform scale and stretch spawned meshes. Leave AttrSize unit.
	func setSymmetricBounds( extents : PackedVector3Array ):
		var n := extents.size()
		var bmin := PackedVector3Array()
		var bmax := PackedVector3Array()
		bmin.resize( n )
		bmax.resize( n )
		for i in range( n ):
			var h : Vector3 = extents[i] * 0.5
			bmin[i] = -h
			bmax[i] = h
		registerStream( AttrBoundsMin, bmin, DataType.Vector )
		registerStream( AttrBoundsMax, bmax, DataType.Vector )

	## Per-point bounds resolution (UE PCG BoundsMin/BoundsMax parity).
	##
	## Returns a Dictionary with two PackedVector3Array entries, "min" and "max",
	## holding the LOCAL-space (relative to each point's position) min/max corners
	## of the point's bounds box, one entry per point.
	##
	## Resolution order:
	##  - When BOTH `bounds_min` and `bounds_max` streams are present, they are
	##    used directly (asymmetric bounds preserved). Broadcast (length-1) streams
	##    are honored via bcast_idx.
	##  - Otherwise bounds are derived symmetrically from `size` EXACTLY as the
	##    native broadphase does today: min = -size*0.5, max = +size*0.5. When
	##    `size` is missing, Vector3.ONE is assumed (matching existing fallbacks).
	##
	## This keeps every existing graph byte-for-byte identical: with no bounds
	## streams, "max"-"min" == size and the box center stays on the point.
	func getEffectiveBounds() -> Dictionary:
		var n := size()
		var out_min := PackedVector3Array()
		var out_max := PackedVector3Array()
		out_min.resize( n )
		out_max.resize( n )

		var has_bounds : bool = streams.has( AttrBoundsMin ) and streams.has( AttrBoundsMax )
		if has_bounds:
			var bmin : PackedVector3Array = getVector3Container( AttrBoundsMin )
			var bmax : PackedVector3Array = getVector3Container( AttrBoundsMax )
			# Defensive: if either container is empty/malformed, fall back to size.
			if bmin.size() >= 1 and bmax.size() >= 1:
				# LoomData.bcast_idx inlined (index i, or 0 for a broadcast stream).
				var bmin_bcast : bool = bmin.size() <= 1
				var bmax_bcast : bool = bmax.size() <= 1
				for i in range( n ):
					out_min[i] = bmin[ 0 if bmin_bcast else i ]
					out_max[i] = bmax[ 0 if bmax_bcast else i ]
				return { "min": out_min, "max": out_max }

		# Symmetric fallback from `size` — identical to today's center ± size*0.5.
		var sizes : PackedVector3Array = getVector3Container( AttrSize )
		var half := Vector3( 0.5, 0.5, 0.5 )
		var size_count : int = sizes.size()
		for i in range( n ):
			var s : Vector3 = Vector3.ONE
			if size_count >= 1:
				s = sizes[ i if size_count > 1 else 0 ]
			var h : Vector3 = s * half
			out_min[i] = -h
			out_max[i] = h
		return { "min": out_min, "max": out_max }

	## Per-point steepness (UE $Steepness parity). Returns a PackedFloat32Array of
	## length `size()`. When the `steepness` stream is absent, every entry is 1.0
	## (binary box — hard edge), preserving current behavior. Values are clamped
	## to 0..1. Broadcast (length-1) streams are honored.
	func getEffectiveSteepness() -> PackedFloat32Array:
		var n := size()
		var out := PackedFloat32Array()
		out.resize( n )
		var src = getContainerChecked( AttrSteepness, DataType.Float )
		if src == null or src.size() == 0:
			out.fill( 1.0 )
			return out
		var typed : PackedFloat32Array = src
		for i in range( n ):
			out[i] = clampf( typed[ LoomData.bcast_idx( typed.size(), i ) ], 0.0, 1.0 )
		return out

	func getVector4Container( stream_name : StringName ) -> PackedVector4Array:
		var container = getContainerChecked( stream_name, DataType.Quaternion )
		if container == null:
			container = PackedVector4Array()
		return container

	func getTransformsStream() -> TransformsStream:
		# Position and size are always required. Rotation can come from either the
		# Euler `rotation` stream (default) or the optional `rotation_quat`
		# quaternion stream. The quaternion stream WINS when present.
		var has_quat : bool = streams.has(AttrRotationQuat)
		if not (streams.has(AttrPosition) and streams.has(AttrSize)):
			return null
		if not (streams.has(AttrRotation) or has_quat):
			return null
		var trs := TransformsStream.new()
		trs.positions = getVector3Container( AttrPosition )
		trs.sizes = getVector3Container( AttrSize )
		if trs.positions.is_empty() or trs.sizes.is_empty():
			return null
		if trs.sizes.size() != trs.positions.size():
			return null

		if has_quat:
			# Quaternion path wins over Euler when rotation_quat is present.
			trs.quats = getVector4Container( AttrRotationQuat )
			if trs.quats.is_empty() or trs.quats.size() != trs.positions.size():
				return null
			trs.use_quats = true
			# Keep eulers populated too (derived from the quats) so consumers that
			# read trs.eulers directly still get a consistent value.
			var derived_eulers := PackedVector3Array()
			derived_eulers.resize( trs.quats.size() )
			# quatToEuler( vec4ToQuat( q ) ) inlined (same engine calls, bit-identical).
			var quats : PackedVector4Array = trs.quats
			for i in range( quats.size() ):
				var q : Vector4 = quats[i]
				var e : Vector3 = Basis( Quaternion( q.x, q.y, q.z, q.w ) ).get_euler()
				derived_eulers[i] = Vector3( rad_to_deg( e.x ), rad_to_deg( e.y ), rad_to_deg( e.z ) )
			trs.eulers = derived_eulers
			return trs

		# Euler path: unchanged from the historical behavior.
		trs.eulers = getVector3Container( AttrRotation )
		if trs.eulers.is_empty():
			return null
		if trs.sizes.size() == trs.eulers.size():
			return trs
		return null