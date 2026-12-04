@tool
extends LoomNodeBase

## Keeps an arithmetic progression of input rows: the row at 'start', then every
## 'step'-th row after it, for at most 'count' rows (all of them when count is
## not positive). The walk ends as soon as it leaves the input.

func _init():
	meta_node = {
		"title" : "Sequence Sample",
		"settings" : LoomSequenceSampleNodeSettings,
		"aliases" : ["Filter Data By Index", "Slice", "Stride"],
		"category" : "Filter",
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Picks every 'Step'-th element of the input, beginning at 'Start', until 'Count' elements are taken or the input ends.\nA Count of zero or less takes as many as fit.\nNegative Start is measured from the last element; negative Step moves towards the first one.",
	}

## Row indices selected from a table of `total` rows.
static func _progression( total : int, start : int, step : int, limit : int ) -> PackedInt32Array:
	var picked := PackedInt32Array()
	if total == 0 or step == 0:
		return picked
	var first := start
	if start < 0:
		first = total + start
	if first < 0 or first >= total:
		return picked
	# How many rows the walk visits before it runs past either end.
	var room : int
	if step > 0:
		room = ( total - 1 - first ) / step + 1
	else:
		room = first / -step + 1
	var wanted := limit if limit > 0 else total
	var taken := mini( wanted, room )
	picked.resize( taken )
	for k in taken:
		picked[k] = first + k * step
	return picked

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source == null:
		return
	var start : int = getSettingValue( ctx, "start" )
	var count : int = getSettingValue( ctx, "count" )
	var step : int = getSettingValue( ctx, "step" )
	set_output( 0, source.filter( _progression( source.size(), start, step, count ) ) )
