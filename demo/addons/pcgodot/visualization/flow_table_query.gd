@tool
class_name LoomTableQuery
extends RefCounted
## The rows a LoomDataTableModel table shows: the rows whose text matches a
## filter, optionally ordered by one column.
##
## The order is the one LoomDataTableModel.sort_less() defines (numbers
## numerically, text as text, empty cells last in both directions, ties by row
## number), but a column whose keys are all numbers that a Vector2 holds
## exactly, or all plain text, is sorted by the engine's own sort over packed
## keys instead of a script comparator, which is many times faster. Any other
## column falls back to sort_less() itself.
##
## The work runs in steps: run() does everything at once; step() does at most a
## time budget's worth, so a caller can spread a large table over frames and
## hand the final sort to a worker thread.

## Sort by the row number instead of a model column.
const SORT_BY_ROW := -2
## Sort nothing.
const NO_SORT := -1

# Rows per unit of work: filtering formats every cell of a row, the other
# stages touch one value per row.
const _FILTER_CHUNK := 256
const _ROW_CHUNK := 4096
# Text sort entries are "<key><SEP><10-digit row>"; SEP sorts before every
# character a key can hold, so a key that is a prefix of another stays first.
const _TEXT_SEP := "\u0001"
const _ROW_DIGITS := 10
const _ROW_LIMIT := 9999999999

enum _Stage { FILTER, KEYS, SORT, EXTRACT, DONE }
enum _Plan { NONE, PACKED_NUMBERS, PACKED_TEXT, COMPARATOR }

## The result, valid once done() is true.
var rows : Array[int] = []

var _model : LoomDataTableModel
var _needle : String
var _sort_col : int
var _ascending : bool
var _input
var _stage : int = _Stage.FILTER
var _cursor := 0
var _matched : Array[int] = []
var _plan : int = _Plan.NONE
var _numbers := PackedVector2Array()
var _texts := PackedStringArray()
var _empty_rows : Array[int] = []
var _keys := {}
var _task := -1
var _abandoned := false
var _extracted : Array[int] = []

## `filter_text` is matched case-insensitively against the row number and every
## cell. `sort_col` is a model column, SORT_BY_ROW or NO_SORT. `input_rows`
## (default: every row of the model) is filtered and sorted instead of all rows.
func _init( model : LoomDataTableModel, filter_text : String = "", sort_col : int = NO_SORT, ascending : bool = true, input_rows = null ) -> void:
	_model = model
	_needle = filter_text.to_lower()
	_sort_col = sort_col
	_ascending = ascending
	_input = input_rows
	if _model == null:
		_stage = _Stage.DONE
	elif _input == null and _needle.is_empty():
		_matched.assign( range( _model.row_count ) )
		_stage = _Stage.KEYS
	elif _input != null and _needle.is_empty():
		_matched.assign( _input )
		_stage = _Stage.KEYS

## Runs the whole query on the calling thread and returns the rows.
func run() -> Array[int]:
	while not step( -1, false ):
		pass
	return rows

## Does work for about `budget_usec` microseconds (all of it when negative).
## With `threaded`, the final sort runs on the WorkerThreadPool; step() then
## returns false until it finished. Returns true when the result is ready.
func step( budget_usec : int, threaded : bool ) -> bool:
	var deadline := Time.get_ticks_usec() + budget_usec
	while _stage != _Stage.DONE:
		match _stage:
			_Stage.FILTER:
				_filter_chunk()
			_Stage.KEYS:
				_keys_chunk()
			_Stage.SORT:
				if not _sort( threaded ):
					return false
			_Stage.EXTRACT:
				_extract_chunk()
		if budget_usec >= 0 and Time.get_ticks_usec() >= deadline:
			break
	return _stage == _Stage.DONE

func done() -> bool:
	return _stage == _Stage.DONE

## Rough share of the work done, 0..1.
func progress() -> float:
	var total := _total_rows()
	match _stage:
		_Stage.FILTER:
			return 0.5 * _cursor / maxf( 1.0, total ) if _sort_col != NO_SORT else float( _cursor ) / maxf( 1.0, total )
		_Stage.KEYS:
			return 0.5 + 0.4 * _cursor / maxf( 1.0, _matched.size() )
		_Stage.SORT:
			return 0.9
		_Stage.EXTRACT:
			return 0.95
	return 1.0

## True while a worker thread still sorts for this query.
func is_sorting_on_thread() -> bool:
	return _task >= 0

## Gives the query up: the result will not be used. A sort already running on
## a worker still has to be collected with collect_abandoned().
func abandon() -> void:
	_abandoned = true

## For an abandoned query: true once nothing of it runs any more.
func collect_abandoned( wait : bool ) -> bool:
	if _task < 0:
		return true
	if not wait and not WorkerThreadPool.is_task_completed( _task ):
		return false
	WorkerThreadPool.wait_for_task_completion( _task )
	_task = -1
	return true

# --- Filter ---------------------------------------------------------------------------

func _total_rows() -> int:
	return _input.size() if _input != null else _model.row_count

func _filter_chunk() -> void:
	var total := _total_rows()
	var to := mini( _cursor + _FILTER_CHUNK, total )
	if _input != null:
		for i in range( _cursor, to ):
			if _model.row_matches( _input[i], _needle ):
				_matched.append( _input[i] )
	else:
		var hits := PackedByteArray()
		hits.resize( to - _cursor )
		for r in range( _cursor, to ):
			if _needle in str( r ):
				hits[r - _cursor] = 1
		for col in range( _model.column_count() ):
			_model.mark_matches( col, _needle, _cursor, to, hits )
		for i in range( hits.size() ):
			if hits[i] != 0:
				_matched.append( _cursor + i )
	_cursor = to
	if _cursor >= total:
		_cursor = 0
		_stage = _Stage.KEYS

# --- Sort keys ----------------------------------------------------------------------------

func _keys_chunk() -> void:
	if _sort_col == NO_SORT or _matched.is_empty():
		_finish( _matched )
		return
	if _sort_col == SORT_BY_ROW:
		_matched.sort()
		if not _ascending:
			_matched.reverse()
		_finish( _matched )
		return
	if _sort_col < 0 or _sort_col >= _model.column_count():
		# Every key is empty: row order, as sort_less() orders empty cells.
		_matched.sort()
		_finish( _matched )
		return
	if _plan == _Plan.NONE:
		_plan = _Plan.PACKED_NUMBERS if _model.is_numeric_column( _sort_col ) else _Plan.COMPARATOR
	var to := mini( _cursor + _ROW_CHUNK, _matched.size() )
	if _plan == _Plan.PACKED_NUMBERS:
		var sign := 1.0 if _ascending else -1.0
		if not _model.pack_sort_keys( _sort_col, _matched, _cursor, to, sign, _numbers, _empty_rows ):
			# A key a Vector2 cannot hold exactly: start over with generic keys.
			_plan = _Plan.COMPARATOR
			_numbers = PackedVector2Array()
			_empty_rows.clear()
			_cursor = 0
			return
	else:
		for i in range( _cursor, to ):
			_keys[ _matched[i] ] = _model.sort_value( _sort_col, _matched[i] )
	_cursor = to
	if _cursor < _matched.size():
		return
	if _plan == _Plan.COMPARATOR:
		_choose_plan_for_keys()
	_stage = _Stage.SORT

# Generic keys: plain text, or numbers a Vector2 holds exactly, still get a
# packed engine sort; anything mixed keeps the script comparator.
func _choose_plan_for_keys() -> void:
	var numbers := 0
	var texts := 0
	for key in _keys.values():
		if key == null:
			continue
		if key is int or key is float:
			numbers += 1
		elif key is String and not key.is_valid_float() and not key.contains( _TEXT_SEP ):
			texts += 1
		else:
			return
	if numbers > 0 and texts > 0:
		return
	if texts > 0:
		_plan = _Plan.PACKED_TEXT
		for r in _matched:
			var key = _keys[r]
			if key == null:
				_empty_rows.append( r )
			elif r > _ROW_LIMIT:
				_plan = _Plan.COMPARATOR
				return
			else:
				var order := r if _ascending else _ROW_LIMIT - r
				_texts.append( key + _TEXT_SEP + str( order ).lpad( _ROW_DIGITS, "0" ) )
		return
	var sign := 1.0 if _ascending else -1.0
	for r in _matched:
		var key = _keys[r]
		if key == null:
			_empty_rows.append( r )
			continue
		var entry := Vector2( sign * key, r )
		if entry.x != sign * key or r > 16777216:
			_numbers = PackedVector2Array()
			_empty_rows.clear()
			return
		_numbers.append( entry )
	_plan = _Plan.PACKED_NUMBERS

# --- Sort ---------------------------------------------------------------------------------

# Sorts (on a worker when `threaded`); false while the worker still runs.
func _sort( threaded : bool ) -> bool:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed( _task ):
			return false
		WorkerThreadPool.wait_for_task_completion( _task )
		_task = -1
	elif threaded:
		_task = WorkerThreadPool.add_task( _sort_now, false, "Loom table sort" )
		return false
	else:
		_sort_now()
	if _plan == _Plan.COMPARATOR:
		_finish( _matched )
	else:
		_cursor = 0
		_extracted.resize( _numbers.size() if _plan == _Plan.PACKED_NUMBERS else _texts.size() )
		_stage = _Stage.EXTRACT
	return true

func _sort_now() -> void:
	if _abandoned:
		return
	match _plan:
		_Plan.PACKED_NUMBERS:
			_numbers.sort()
		_Plan.PACKED_TEXT:
			_texts.sort()
			if not _ascending:
				_texts.reverse()
		_:
			var keys := _keys
			var ascending := _ascending
			_matched.sort_custom( func( a : int, b : int ) -> bool:
				return LoomDataTableModel.sort_less( keys[a], keys[b], ascending, a, b ) )

# Reads the row numbers back out of the sorted entries.
func _extract_chunk() -> void:
	var to := mini( _cursor + _ROW_CHUNK, _extracted.size() )
	if _plan == _Plan.PACKED_NUMBERS:
		for i in range( _cursor, to ):
			_extracted[i] = int( _numbers[i].y )
	else:
		for i in range( _cursor, to ):
			var order := _texts[i].right( _ROW_DIGITS ).to_int()
			_extracted[i] = order if _ascending else _ROW_LIMIT - order
	_cursor = to
	if _cursor < _extracted.size():
		return
	# Empty cells last whatever the direction, in row order.
	_empty_rows.sort()
	_extracted.append_array( _empty_rows )
	_finish( _extracted )

func _finish( result : Array[int] ) -> void:
	rows = result
	_matched = []
	_keys = {}
	_numbers = PackedVector2Array()
	_texts = PackedStringArray()
	_extracted = []
	_empty_rows = []
	_stage = _Stage.DONE
