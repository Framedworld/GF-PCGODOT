@tool
extends LoomNodeBase
## Gives every input point the attributes of one row of a table (the
## "Attributes" input). The row is chosen at random, optionally among the rows
## whose match attribute equals the point's, and optionally weighted.

## Row index meaning "no row for this point": the point keeps default values.
const _NO_ROW := -1

func _init():
	meta_node = {
		"title": "Match And Set",
		"aliases": [ "Match And Set Attributes" ],
		"category": "Metadata",
		"settings": LoomMatchAndSetNodeSettings,
		"ins": [ { "label": "In" }, { "label": "Attributes" } ],
		"outs": [ { "label": "Out" } ],
		"tooltip": "For every point of In, picks one entry of the Attributes input and copies all of its attributes onto the point."
			+ "\nWith match_attr set, a point only picks among the entries whose match_attr value equals its own."
			+ "\nWith weight_attr set, entries with a larger weight are picked more often."
			+ "\nWith neither set, every point gets a uniformly random entry."
			+ "\nNumbers match by value when the text differs: an int, a float or a string that reads as a number are compared as floats, so 3, 3.0 and \"3\" are the same key.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var points : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if points == null:
		return
	var table : LoomData.Data = require_input( 1, ctx, "Input 'Attributes'" )
	if table == null:
		return

	if points.size() == 0:
		# Nothing to pick for, and the match / weight names cannot be checked
		# without points. Later nodes still expect the table's columns, so the
		# empty result declares them.
		var hollow : LoomData.Data = points.duplicate()
		_add_table_columns( hollow, table )
		set_output( 0, hollow )
		return

	var draw := {
		"seeds": _usable_seeds( points ),
		"positions": null,
		"node_seed": effective_seed(),
		"legacy": bool( getSettingValue( ctx, "legacy_global_rng" ) ),
		"scratch": RandomNumberGenerator.new(),
	}
	if draw.seeds == null and not draw.legacy:
		draw.positions = points.getContainerChecked( LoomData.AttrPosition, LoomData.DataType.Vector )

	var groups = null
	var point_keys = null
	var match_name : String = getSettingValue( ctx, "match_attr" )
	if match_name:
		var table_keys = table.findStream( match_name )
		if table_keys == null:
			setError( "Can't find attribute %s in Attributes input" % match_name )
			return
		var own_keys = points.findStream( match_name )
		if own_keys == null:
			setError( "Can't find attribute %s in In input" % match_name )
			return
		point_keys = own_keys.container
		groups = _group_rows_by_key( table_keys.container )

	var row_weights = null
	var weight_name : String = getSettingValue( ctx, "weight_attr" )
	if weight_name:
		var weight_column = table.findStream( weight_name )
		if weight_column == null:
			setError( "Can't find weight attribute %s in Attributes input" % weight_name )
			return
		row_weights = weight_column.container

	var result : LoomData.Data = points.duplicate()
	var columns : Array = _add_table_columns( result, table )
	var point_count : int = result.size()

	var chosen : PackedInt32Array
	if groups != null:
		chosen = _choose_matching_rows( point_count, point_keys, groups, row_weights, draw )
	else:
		chosen = _choose_any_rows( point_count, table.size(), row_weights, draw )

	for column in columns:
		var from = column[0]
		var into = column[1]
		for point in point_count:
			var row : int = chosen[point]
			if row != _NO_ROW:
				into[point] = from[row]
	set_output( 0, result )

## Declares every stream of `table` on `target` and returns, per stream,
## [ table container, new container on target ].
func _add_table_columns( target : LoomData.Data, table : LoomData.Data ) -> Array:
	var columns := []
	for column in table.streams.values():
		var fresh = target.addStream( column.name, column.data_type )
		columns.append( [ column.container, fresh ] )
	return columns

# --- Random source -----------------------------------------------------------

## The input's seed stream when points can draw from it: an Int stream with
## one seed per point, or a single seed shared by all. Any other seed stream is
## reported and ignored, and the points are seeded as if there were none.
func _usable_seeds( points : LoomData.Data ):
	var entry = points.streams.get( LoomData.AttrSeed, null )
	if entry == null:
		return null
	var held : int = entry.container.size()
	if entry.data_type == LoomData.DataType.Int and ( held == points.size() or held == 1 ):
		return entry.container
	push_warning( "Match And Set: the '%s' stream is ignored, it must be an Int stream with one value per point (%d) or a single value" % [ LoomData.AttrSeed, points.size() ] )
	return null

## The generator point `point` draws from. A seed stream gives each point its
## own sequence. Without one the seed is derived from the position, or from the
## index when there is none; the legacy switch draws everything from the node
## generator in point order.
func _generator_for( point : int, draw : Dictionary ) -> RandomNumberGenerator:
	var seeds = draw.seeds
	if seeds == null and draw.legacy:
		return rng
	var scratch : RandomNumberGenerator = draw.scratch
	if seeds != null:
		scratch.seed = ( int( seeds[ LoomData.bcast_idx( seeds.size(), point ) ] ) ^ int( draw.node_seed ) ) & 0x7fffffff
	else:
		scratch.seed = LoomData.resolve_seed( null, draw.positions, point, draw.node_seed )
	return scratch

## The slot a weighted draw lands on: the first one whose running total reaches
## `fraction` (0..1) of the total weight. Should rounding leave the mark past
## the end, the last slot that has any weight is taken.
static func _weighted_slot( fraction : float, slot_weights : PackedFloat64Array, total : float ) -> int:
	var mark : float = fraction * total
	var running : float = 0.0
	var last_weighted : int = slot_weights.size() - 1
	for slot in slot_weights.size():
		var weight : float = slot_weights[slot]
		running += weight
		if weight > 0.0:
			last_weighted = slot
			if mark <= running:
				return slot
	return last_weighted

## Weights of `rows` (every row when `rows` is null) with negatives clamped to
## zero. Returns [ weights, sum ].
static func _clamped_weights( row_weights, rows, row_count : int ) -> Array:
	var weights := PackedFloat64Array()
	var total : float = 0.0
	for slot in row_count:
		var weight : float = float( row_weights[ rows[slot] if rows != null else slot ] )
		if weight < 0.0:
			weight = 0.0
		weights.append( weight )
		total += weight
	return [ weights, total ]

# --- Choosing without a match attribute --------------------------------------

func _choose_any_rows( point_count : int, row_count : int, row_weights, draw : Dictionary ) -> PackedInt32Array:
	var chosen := PackedInt32Array()
	chosen.resize( point_count )
	chosen.fill( _NO_ROW )
	if row_count <= 0:
		return chosen

	var weights := PackedFloat64Array()
	var total : float = 0.0
	if row_weights != null:
		var summed : Array = _clamped_weights( row_weights, null, row_count )
		weights = summed[0]
		total = summed[1]
	var weighted : bool = row_weights != null and total > 0.0

	for point in point_count:
		var generator := _generator_for( point, draw )
		if weighted:
			chosen[point] = _weighted_slot( generator.randf(), weights, total )
		else:
			chosen[point] = generator.randi_range( 0, row_count - 1 )
	return chosen

# --- Choosing among rows with the same key -----------------------------------

## Builds { "by_text": key text -> group, "numeric": [ [ number, group ] ... ] }.
## A group lists the table rows sharing one key, in table order; "numeric"
## holds the groups whose key reads as a number, in first-seen order.
static func _group_rows_by_key( keys ) -> Dictionary:
	var by_text := {}
	var numeric := []
	for row in keys.size():
		var key = keys[row]
		var text := str( key )
		var group = by_text.get( text )
		if group == null:
			group = { "rows": PackedInt32Array(), "weights": null, "total": 0.0 }
			by_text[text] = group
			var number = _as_number( key )
			if number != null:
				numeric.append( [ number, group ] )
		group.rows.append( row )
	return { "by_text": by_text, "numeric": numeric }

## `value` as a float when it is an int, a float or text that parses as one;
## null otherwise. Bools do not count as numbers.
static func _as_number( value ):
	if value is int or value is float:
		return float( value )
	if value is String or value is StringName:
		var trimmed := String( value ).strip_edges()
		if trimmed.is_valid_int() or trimmed.is_valid_float():
			return float( trimmed )
	return null

## The group a point's key selects: the one with the same text, else the first
## numeric group equal in value. Null when the key selects nothing.
static func _find_group( key, groups : Dictionary ):
	var exact = groups.by_text.get( str( key ) )
	if exact != null:
		return exact
	if groups.numeric.is_empty():
		return null
	var number = _as_number( key )
	if number == null:
		return null
	for candidate in groups.numeric:
		if is_equal_approx( candidate[0], number ):
			return candidate[1]
	return null

func _choose_matching_rows( point_count : int, point_keys, groups : Dictionary, row_weights, draw : Dictionary ) -> PackedInt32Array:
	var chosen := PackedInt32Array()
	chosen.resize( point_count )
	chosen.fill( _NO_ROW )
	# Key text -> group or null, so each distinct key is resolved once.
	var resolved := {}

	for point in point_count:
		var generator := _generator_for( point, draw )
		var key = point_keys[point]
		var text := str( key )
		if not resolved.has( text ):
			resolved[text] = _find_group( key, groups )
		var group = resolved[text]
		if group == null:
			continue

		var rows : PackedInt32Array = group.rows
		var slot : int = _NO_ROW
		if row_weights != null:
			if group.weights == null:
				var summed : Array = _clamped_weights( row_weights, rows, rows.size() )
				group.weights = summed[0]
				group.total = summed[1]
			if group.total > 0.0:
				slot = _weighted_slot( generator.randf(), group.weights, group.total )
		if slot == _NO_ROW:
			slot = generator.randi_range( 0, rows.size() - 1 )
		chosen[point] = rows[slot]
	return chosen
