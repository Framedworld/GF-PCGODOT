@tool
extends LoomNodeBase
class_name LoomNodeAssets
## Source node that turns a list of user resources into a table: one row per
## list entry and one attribute stream per exported property.

func _init():
	meta_node = {
		"title": "Assets",
		"aliases": [ "Asset List", "Weighted Assets", "Mesh Entries" ],
		"category": "Input",
		"settings": LoomAssetsNodeSettings,
		"ins": [],
		"outs": [ { "label": "Out" } ],
		"hide_inputs": true,
		"tooltip": "Outputs a table of assets: one row per entry of the list and one attribute per exported property (a mesh, a tag, a weight...).\nTypically feeds the Match And Set node, which picks an entry for each point.",
	}

## Resource properties that never become a stream. Other files test names
## against this table as well, so it stays public.
const discarded_props = {
	"resource_local_to_scene": 1,
	"resource_name": 1,
	"metadata/_custom_type_script": 1,
	"script": 1,
	"data": 1,
}

## Variant type of an exported property -> type of the stream that holds it.
## Colours are stored as RGB vectors.
const _STREAM_TYPE_OF := {
	TYPE_BOOL: LoomData.DataType.Bool,
	TYPE_INT: LoomData.DataType.Int,
	TYPE_FLOAT: LoomData.DataType.Float,
	TYPE_VECTOR3: LoomData.DataType.Vector,
	TYPE_COLOR: LoomData.DataType.Vector,
	TYPE_STRING: LoomData.DataType.String,
	TYPE_OBJECT: LoomData.DataType.Resource,
}

const _EXPORTED_AND_STORED : int = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_STORAGE

func execute( _ctx : LoomData.EvaluationContext ):
	var entries : Array = settings.assets
	var table := LoomData.Data.new()
	var columns : Dictionary = _collect_columns( entries )
	for column in columns:
		var column_type : LoomData.DataType = columns[column]
		if settings.trace:
			print( "Stream: Type:%d Name:%s" % [ column_type, column ] )
		_fill_column( table, entries, column, column_type )
	set_output( 0, table )

## Property name -> stream type over every entry, in order of first appearance.
func _collect_columns( entries : Array ) -> Dictionary:
	var columns := {}
	for entry in entries:
		if entry == null:
			continue
		for info in entry.get_property_list():
			if ( info.usage & _EXPORTED_AND_STORED ) != _EXPORTED_AND_STORED:
				continue
			if discarded_props.has( info.name ):
				continue
			if settings.trace:
				print( "Prop: %d Name:%s" % [ info.type, info.name ] )
			if not _STREAM_TYPE_OF.has( info.type ):
				push_error( "Property %s has unsupported type (%d)" % [ info.name, info.type ] )
				continue
			var stream_type : LoomData.DataType = _STREAM_TYPE_OF[ info.type ]
			if columns.get( info.name, stream_type ) != stream_type:
				push_warning( "Assets: property '%s' is exposed with different types across assets — the last type wins" % info.name )
			columns[ info.name ] = stream_type
	return columns

## Adds the stream `column` to `table` and writes one value per entry.
func _fill_column( table : LoomData.Data, entries : Array, column : String, column_type : LoomData.DataType ) -> void:
	var cells = table.addStream( column, column_type )
	var row_count : int = entries.size()
	cells.resize( row_count )
	for row in row_count:
		var entry = entries[row]
		var held = entry.get( column ) if entry != null else null
		cells[row] = _to_cell( held, column_type )

## Converts a property value to what the stream stores. A null `held` means the
## entry is missing or does not have the property (lists may mix resource
## types): packed containers cannot hold null, so each type has a fallback.
static func _to_cell( held, column_type : LoomData.DataType ):
	match column_type:
		LoomData.DataType.Bool:
			return 1 if held != null and held else 0
		LoomData.DataType.Int:
			return 0 if held == null else int( held )
		LoomData.DataType.Float:
			return 0.0 if held == null else float( held )
		LoomData.DataType.String:
			return "" if held == null else str( held )
		LoomData.DataType.Vector:
			if held is Color:
				return Vector3( held.r, held.g, held.b )
			if held is Vector3:
				return held
			return Vector3.ZERO
	return held
