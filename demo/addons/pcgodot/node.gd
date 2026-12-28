@tool
class_name LoomNodeBase
extends RefCounted

## Runtime element of a flow graph node (Unreal's IPCGElement analogue).
##
## Every node script in nodes/ extends this class. An element holds the node's
## settings, its inputs and generated bulks for one evaluation, and the
## execute() logic. It is a RefCounted: evaluators create fresh elements per
## run and drop them afterwards (there is nothing to free()), and an element
## can run on a WorkerThreadPool thread when LoomNodeTraits says it is pure.
##
## The graph editor shows each element through a LoomNodeWidget (a GraphNode,
## executor/flow_node_widget.gd) that owns one element and hosts all UI: port
## rows, theming, tooltips, debug draw, error text, the execution-time badge,
## slot types and colours. The element never touches the scene tree or a
## Control; it talks to its widget only through the signals below and the
## optional UI hooks.
##
## Optional UI hooks. A node that builds UI implements any of these; the widget
## calls them, the runtime never does. `widget` is the LoomNodeWidget.
##
##   func widget_init(widget) -> void
##       After the widget (re)built its port rows (LoomNodeWidget.initFromScript).
##       Add extra controls (buttons, option menus) or restyle the rows here.
##   func widget_ready(widget) -> void
##       From the widget's _ready(): connect editor signals, set sizes and
##       mouse/selection flags.
##   func widget_gui_input(widget, event : InputEvent) -> bool
##       Before the widget's default input handling. Return true when the event
##       was consumed (the default click/selection handling is then skipped).
##   func widget_exit_tree(widget) -> void
##       From the widget's _exit_tree(): disconnect what widget_ready connected.
##   func widget_refresh(widget) -> void
##       At the end of every widget refresh (LoomNodeWidget.refreshFromSettings):
##       title, slot colours, option lists derived from the settings.
##   func widget_draw(widget) -> bool
##       From the widget's draw callback. Return true to replace the default
##       drawing (error text, inspect/debug markers, exec-time badge).
##   func widget_script() -> Script
##       A LoomNodeWidget subclass to use for this node instead of the default
##       widget (reroute uses it to draw its own ports).
##
## Compatibility shims: getEditor(), initFromScript(), setupDrawDebug(),
## redrawUI(), setActivity() and setExecTime() forward to the widget when one
## is bound and do nothing otherwise, so node code written for the old
## GraphNode base keeps working in the editor and is a no-op at runtime.

## The node's error text changed (setError). Empty string clears it.
signal error_changed(message : String)
## The node asks its widget to redraw (markers, error text).
signal redraw_requested
## The node asks its widget to rebuild the UI derived from its settings.
signal refresh_requested
## `settings` was replaced (e.g. the editor's scratch bindings copy).
signal settings_replaced(old_settings : LoomNodeSettings, new_settings : LoomNodeSettings)

## Node name in the graph (unique within one graph).
var name : StringName = &""

var settings : LoomNodeSettings:
	set(new_value):
		var old_value := settings
		settings = new_value
		if _widget != null and old_value != new_value:
			settings_replaced.emit(old_value, new_value)

var rng : RandomNumberGenerator = RandomNumberGenerator.new()
# Graph seed (EvaluationContext.seed) of the evaluation this node last ran in.
# 0 = legacy: every node uses its own settings.random_seed unchanged.
var graph_seed : int = 0

# Common attributes ------------------------------
var num_connected_bulks : int = 0
var input_bulks : Array
var num_generated_bulks : int = 0
var generated_bulks : Array
var inputs = []

var args_ports_by_name = {}
var num_in_ports : int = 0
var num_out_ports : int = 0
var num_ports : int = 0			 # Max of (in,out)
var meta_node: Dictionary = {}

var node_template : String
var show_disconnected_inputs : bool = false

# Editor bookkeeping: set when the node's settings or inputs changed since it
# last ran in the editor dock. The runtime ignores it.
var dirty : bool = false

# Last value returned by computeSceneFingerprint(); compared on editor scene
# changes so only nodes whose scene inputs actually changed are re-evaluated.
var scene_fingerprint : int = 0
var has_scene_fingerprint : bool = false

# Filled during runtime
var deps : Array[ Dictionary ]			# Array of graphEdit connections where I'm the target
var dependants : Array[ Dictionary ]	# Array of graphEdit connections where I'm the source
var eval_id : int = 0
var err : String

## EvaluationContext meta holding the Array that collects setError() calls for
## runtime callers (LoomNodeIO.last_errors, LoomGraphNode3D.last_errors). Set by
## LoomNodeIO.evaluate() / LoomGraphNode3D.generate(), shared by nested
## subgraph and loop evaluations. Editor contexts never carry it.
const ERROR_LOG_META := &"flow_error_log"
# The evaluation's error log while this node runs (null outside such evaluations).
var _error_log = null
# Error logs are shared by every element of an evaluation tree; threaded runs
# append from worker threads.
static var _error_log_mutex := Mutex.new()
# Threaded mode (LoomExecutor): an element running on a WorkerThreadPool thread
# queues its push_error text here instead of printing it, and the executor
# prints the queue on the main thread. Godot calls every Logger (including
# script loggers such as test harnesses) on the thread that raised the error,
# so routing node errors through the main thread keeps loggers single-threaded.
var _defer_error_push : bool = false
var _deferred_error_pushes : PackedStringArray = PackedStringArray()

# The LoomNodeWidget showing this element in the editor, or null (runtime).
# Plain Object reference: the widget owns the element, never the reverse.
var _widget : Object = null

## The widget showing this element, or null at runtime.
func get_widget():
	if _widget != null and is_instance_valid(_widget):
		return _widget
	return null

# --- Compatibility shims (forward to the widget when bound) --------------------

## The LoomEditor dock showing this node, or null (runtime / not in a dock).
func getEditor():
	var w = get_widget()
	return w.getEditor() if w != null else null

## Rebuilds the widget's port rows. No-op without a widget.
func initFromScript():
	var w = get_widget()
	if w != null:
		w.initFromScript()

## Refreshes debug draw and output summaries on the widget. No-op at runtime.
func setupDrawDebug():
	var w = get_widget()
	if w != null:
		w.setupDrawDebug()

func redrawUI():
	if _widget != null:
		redraw_requested.emit()

func refreshDebugMark():
	redrawUI()

func refreshInspectMark():
	redrawUI()

func setActivity( amount : float ):
	var w = get_widget()
	if w != null:
		w.setActivity( amount )

func setExecTime( usec : int ):
	var w = get_widget()
	if w != null:
		w.setExecTime( usec )

## Kept so node scripts that call super._ready() / super._exit_tree() /
## super._gui_input() still parse. Elements are not in the scene tree; these are
## never called by the engine. Use the widget_* hooks instead.
func _ready():
	pass

func _exit_tree():
	pass

func _gui_input( _event ) -> void:
	pass

func onPropChanged( prop_name : String ):
	dirty = true

## Called after settings were applied (evaluator) or edited (editor). The base
## asks the widget, when there is one, to refresh its UI; overrides that derive
## state from settings call super.refreshFromSettings().
func refreshFromSettings():
	if _widget != null:
		refresh_requested.emit()

func setError( new_err : String ):
	if new_err:
		if _defer_error_push:
			_deferred_error_pushes.append( "Node.Err %s : %s" % [ name, new_err ])
		else:
			push_error( "Node.Err %s : %s" % [ name, new_err ])
		# Runtime callers read these back (LoomNodeIO.last_errors).
		if _error_log is Array:
			_error_log_mutex.lock()
			_error_log.append( { "node": String( name ), "template": node_template, "message": new_err } )
			_error_log_mutex.unlock()
	var changed := new_err != err
	err = new_err
	if _widget != null and ( changed or new_err ):
		error_changed.emit( new_err )

# Editor access without naming editor-only classes. Exported builds do not have
# EditorInterface at all, and a script that merely names it fails to PARSE there
# (even inside an `if Engine.is_editor_hint()` block), so runtime-reachable
# scripts reach it through Engine's singleton table instead.

## The EditorInterface singleton while running inside the editor, else null.
static func editor_interface() -> Object:
	if Engine.is_editor_hint() and Engine.has_singleton( &"EditorInterface" ):
		return Engine.get_singleton( &"EditorInterface" )
	return null

## Root of the scene open in the editor; null outside the editor.
static func editor_edited_scene_root() -> Node:
	var ei := editor_interface()
	if ei == null:
		return null
	return ei.call( "get_edited_scene_root" ) as Node

# Depth of editor evaluations whose spawned content is a preview that is not
# saved with the scene (LoomGraphNode3D.is_output_transient()): spawners then
# leave the scene's unsaved state alone. Main thread only, like spawners.
static var _transient_preview_depth : int = 0

## Brackets an evaluation whose spawned content is not saved with the scene:
## until the matching end_transient_preview(), editor_mark_scene_unsaved() does
## nothing.
static func begin_transient_preview() -> void:
	_transient_preview_depth += 1

static func end_transient_preview() -> void:
	_transient_preview_depth = maxi( 0, _transient_preview_depth - 1 )

## Marks the scene open in the editor as unsaved; no-op outside the editor and
## during a transient preview (see begin_transient_preview()).
static func editor_mark_scene_unsaved() -> void:
	if _transient_preview_depth > 0:
		return
	var ei := editor_interface()
	if ei != null:
		ei.call( "mark_scene_as_unsaved" )

## The one seed formula of the runtime API:
## hash([graph_seed, node_seed]) & 0x7fffffff. With graph_seed == 0 the node
## seed is returned unchanged, so graphs run without a seed keep their
## historical output bit for bit. preExecute (per node) and loop (per
## iteration, with the iteration index as node_seed) both use it; hosts that
## cross-check seeds should call it rather than copy the formula.
static func derive_seed( in_graph_seed : int, node_seed : int ) -> int:
	if in_graph_seed == 0:
		return node_seed
	return int( hash( [ in_graph_seed, node_seed ] ) & 0x7fffffff )

## Seed a node must use for its randomness in the current evaluation: the
## node's settings.random_seed decorrelated by the graph seed. Nodes build local
## RNGs and call LoomData.point_seed/resolve_seed with this, never with
## settings.random_seed directly. Returns 0 for nodes without random_seed. A
## seed obtained another way (e.g. a wired random_seed port read through
## getSettingValue) goes through derive_seed(graph_seed, value) instead.
func effective_seed() -> int:
	if settings == null or not ( "random_seed" in settings ):
		return 0
	return derive_seed( graph_seed, settings.random_seed )

const OWNER_REQUIRED_ERROR := "%s needs an owner node; generate through a LoomGraphNode3D or pass owner to LoomNodeIO.evaluate"

## True for the editor dock's preview of a graph that has no owner node
## (EvaluationContext.preview set by the editor, owner null). Nodes then emit
## empty Data instead of reporting missing inputs, so a half-wired graph does
## not spam errors while it is being edited. Every other evaluation, including
## @tool scripts that call LoomNodeIO.evaluate() without an owner, is not a
## preview and reports real errors.
static func is_ownerless_preview( ctx ) -> bool:
	return ctx != null and ctx.preview and ctx.owner == null

## Owner-less runtime guard for nodes that need a
## scene (spawners, scene scanners, apply_on_actor, physics/ray queries).
## When the evaluation has no owner outside the editor, reports the documented
## error, passes input 0 through to output 0 (an empty Data when unconnected)
## and returns true: the caller must return. Editor previews without an owner
## return false and keep the node's own editor handling.
func handleMissingOwner( ctx ) -> bool:
	if not reportMissingOwner( ctx ):
		return false
	var in_data = inputs[0] if inputs.size() > 0 else null
	set_output( 0, in_data if in_data is LoomData.Data else LoomData.Data.new() )
	return true

## Reports the documented owner-less error and returns true when the evaluation
## has no owner and is not an editor preview; emits nothing. Source nodes (scene
## scanners) use it directly and keep producing their empty-schema output.
func reportMissingOwner( ctx ) -> bool:
	if ctx != null and ctx.owner != null and is_instance_valid( ctx.owner ):
		return false
	if is_ownerless_preview( ctx ):
		return false
	var label := str( meta_node.get( "title", "" ) )
	if label == "":
		label = node_template if node_template != "" else String( name )
	setError( OWNER_REQUIRED_ERROR % label )
	return true

# --- Generated-content ownership ---------------------------------------------

## Component id to stamp on spawned content: ctx.component_id, or the owner's
## instance id for contexts built by hand (editor, legacy callers).
static func flowComponentId( ctx ) -> int:
	if ctx == null:
		return 0
	if ctx.component_id != 0:
		return ctx.component_id
	if ctx.owner != null and is_instance_valid( ctx.owner ):
		return ctx.owner.get_instance_id()
	return 0

## `flow_owner` meta value for a subtree spawned by this node. Prefer
## tagFlowContent(node, ctx), which also records the content on the component.
## A direct call cannot tell the component where the content goes, so that
## component's next cleanup() falls back to scanning its scene (see
## LoomGraphNode3D.note_untracked_content).
func flowOwnerMeta( ctx ) -> Dictionary:
	var comp = _flowComponentObject( ctx )
	if comp != null:
		comp.note_untracked_content()
	return _flowOwnerMetaValue( ctx )

## Stamps the `flow_owner` meta on spawned content `node` (a subtree root) and
## records it on the evaluation's component, so LoomGraphNode3D.cleanup() finds
## it through its spawn parent without scanning the scene. Every stock spawner
## tags its content through this. Also records it in the evaluation's spawn
## session (see SPAWN_SESSION_META).
func tagFlowContent( node : Node, ctx ) -> void:
	# A spawner whose instantiate() failed must not take the whole node down.
	if node == null or not is_instance_valid( node ):
		return
	node.set_meta( "flow_owner", _flowOwnerMetaValue( ctx ) )
	var comp = _flowComponentObject( ctx )
	if comp != null:
		comp.note_spawned_content( node )
	var session = _spawnSession( ctx )
	if session is Dictionary:
		session[ node.get_instance_id() ] = true

## EvaluationContext meta holding the spawn session of one top-level
## evaluation: instance id -> true for every content node tagged in it. The
## executor creates it for a top-level evaluation and hands the same Dictionary
## to nested subgraph and loop evaluations (the editor starts one per
## evaluation). A spawner's clear step skips content of the current session, so
## a spawner fed several bulks, or called once per loop iteration or subgraph
## call, keeps what it spawned earlier in the same generation and only replaces
## the content of earlier generations. Without a session (an element run by
## hand) every run replaces the previous one, as before.
const SPAWN_SESSION_META := &"flow_spawn_session"

static func _spawnSession( ctx ):
	if ctx == null or not ctx.has_meta( SPAWN_SESSION_META ):
		return null
	return ctx.get_meta( SPAWN_SESSION_META )

## True when `node` was tagged as content earlier in the current evaluation
## (see SPAWN_SESSION_META).
static func isSpawnedThisSession( node : Node, ctx ) -> bool:
	var session = _spawnSession( ctx )
	return session is Dictionary and session.has( node.get_instance_id() )

func _flowOwnerMetaValue( ctx ) -> Dictionary:
	return { "component" : flowComponentId( ctx ), "node" : String( name ) }

## The live component (an object with note_spawned_content) the evaluation
## spawns for, or null.
static func _flowComponentObject( ctx ) -> Object:
	var id := flowComponentId( ctx )
	if id == 0 or not is_instance_id_valid( id ):
		return null
	var comp = instance_from_id( id )
	if comp == null or not comp.has_method( "note_spawned_content" ):
		return null
	return comp

## A component id that no longer names the component that spawned the content:
## content saved into a scene by an earlier session (instance ids do not survive
## reloads). With `content` and `component_root` given, content inside
## `component_root`'s subtree is also stale when the id names a live object that
## is not a Node3D (a reused id), or a live component that did not spawn this
## node: a copy made together with its component (Node.duplicate(), the
## editor's Duplicate, a packed scene instanced again while the original lives),
## whose meta still names the original.
static func isStaleFlowComponent( component_id : int, content : Node = null, component_root : Node = null ) -> bool:
	if component_id == 0 or not is_instance_id_valid( component_id ):
		return true
	if content == null or component_root == null or not is_instance_valid( component_root ) \
			or component_id == component_root.get_instance_id() or not component_root.is_ancestor_of( content ):
		return false
	var comp = instance_from_id( component_id )
	if not ( comp is Node3D ):
		return true
	if comp.has_method( "owns_flow_content" ):
		return not comp.owns_flow_content( content )
	return false

## Parents of the content this node spawned for the evaluation's component in
## this session (LoomGraphNode3D.recorded_content_parents), or []. Spawners add
## them to the parents they clear, so content under a parent the current run no
## longer uses is replaced too.
func previousContentParents( ctx ) -> Array:
	var comp = _flowComponentObject( ctx )
	if comp == null or not comp.has_method( "recorded_content_parents" ):
		return []
	return comp.recorded_content_parents( String( name ) )

## True when `meta` (a `flow_owner` value) marks content spawned by this node
## for the evaluation's component. Accepts the legacy String form (node name
## only) and stale component ids, so content saved by older versions or earlier
## sessions is still cleared. Pass the content node as `content` so that a copy
## of content made together with its component is recognised (see
## isStaleFlowComponent).
func isOwnFlowContent( meta, ctx, content : Node = null ) -> bool:
	if meta is String or meta is StringName:
		return String( meta ) == String( name )
	if meta is Dictionary:
		if String( meta.get( "node", "" ) ) != String( name ):
			return false
		var comp := int( meta.get( "component", 0 ) )
		var root : Node = ctx.owner if ctx != null and ctx.owner != null and is_instance_valid( ctx.owner ) else null
		return comp == flowComponentId( ctx ) or isStaleFlowComponent( comp, content, root )
	return false

## Remove the content this node spawned under `parent` for the evaluation's
## component (see isOwnFlowContent) in earlier evaluations (content of the
## current one stays, see SPAWN_SESSION_META), optionally narrowed by `filter`.
## Nodes are detached immediately, so the fresh spawn keeps its names, and freed
## at the end of the frame.
func removeOwnFlowContent( parent : Node, ctx, filter : Callable = Callable() ) -> void:
	# A parent freed between two generations has no content left to clear.
	if parent == null or not is_instance_valid( parent ):
		return
	var narrowed := filter.is_valid()
	var doomed : Array[Node] = []
	for candidate in parent.get_children():
		if not candidate.has_meta( "flow_owner" ) or isSpawnedThisSession( candidate, ctx ):
			continue
		if not isOwnFlowContent( candidate.get_meta( "flow_owner" ), ctx, candidate ):
			continue
		if narrowed and not filter.call( candidate ):
			continue
		doomed.append( candidate )
	for node in doomed:
		parent.remove_child( node )
		node.queue_free()

## True when the evaluation's component keeps its spawned content out of the
## saved scene: LoomGraphNode3D.is_output_transient() (transient_output, or an
## editor preview of a component that generates on ready), or a
## `transient_output` property set to true on another host.
static func is_output_transient( ctx ) -> bool:
	if ctx == null or ctx.owner == null or not is_instance_valid( ctx.owner ):
		return false
	if ctx.owner.has_method( "is_output_transient" ):
		return ctx.owner.is_output_transient()
	# ctx.owner may be a plain Node3D host without the transient_output export.
	return ctx.owner.get( "transient_output" ) == true

## Assign the scene owner of a freshly spawned node, unless the component asked
## for transient output (then it stays unowned and is never saved).
static func assignSpawnOwner( spawned : Node, scene_owner : Node, ctx ) -> void:
	if is_output_transient( ctx ):
		return
	# Only an ancestor can own a node; anything else is an engine error and
	# leaves the node unowned anyway.
	if scene_owner != null and scene_owner.is_ancestor_of( spawned ):
		spawned.owner = scene_owner

func preExecute( ctx : LoomData.EvaluationContext ):
	eval_id = ctx.eval_id
	graph_seed = ctx.seed
	# get_meta with a null default still errors on a missing key: check first.
	_error_log = ctx.get_meta( ERROR_LOG_META ) if ctx != null and ctx.has_meta( ERROR_LOG_META ) else null
	setError("")
	if settings != null and "random_seed" in settings:
		rng.seed = effective_seed()
	num_generated_bulks = 0
	num_connected_bulks = 0
	input_bulks = []
	generated_bulks = []

	for conn in deps:
		if conn.get("virtual_variable", false):
			continue
		# The number of bulkds in the pin 0 defines how many bulks we are going to generate
		if conn.to_port == 0:
			var node = ctx.gedit_nodes_by_name.get( conn.from_node )
			if node:
				num_connected_bulks += node.num_generated_bulks
	if num_connected_bulks == 0:
		num_connected_bulks = 1

func get_deterministic_color() -> Color:
	var h_hash = node_template.hash()
	var hue = float(h_hash % 360) / 360.0
	# We want premium colors, so let's set saturation to around 0.5 and value/brightness to 0.75
	return Color.from_hsv(hue, 0.5, 0.75)

## Hue (0-1) per node category, matching Unreal PCG's visual language
## (generators/samplers green, filters red, ...). Keys are normalised category names
## (lower case, no spaces/underscores/dashes, trailing "s" dropped), so "Control Flow",
## "control_flow" and "ControlFlow" all match.
const CATEGORY_HUES := {
	"sampler": 0.33, "generator": 0.33,
	"spatial": 0.48,
	"filter": 0.0,
	"density": 0.91, "math": 0.91,
	"metadata": 0.78, "attribute": 0.78,
	"spawner": 0.58, "transform": 0.58,
	"controlflow": 0.17, "utility": 0.17, "debug": 0.17,
	"input": 0.08, "output": 0.08,
}

static func normalize_category(category: String) -> String:
	var key := category.strip_edges().to_lower()
	for separator in [" ", "_", "-"]:
		key = key.replace(separator, "")
	if key.length() > 1 and key.ends_with("s"):
		key = key.trim_suffix("s")
	return key

## Optional project colour for the node's category: `meta_node.color` (a Color).
## Returns null when the node does not declare one. Give every node of a project
## category the same `color` (or `hue`) so the category reads as one colour.
func _get_meta_node_color():
	var color = getMeta().get("color", null)
	if color is Color:
		return color
	return null

## Returns a hue value (0-1) for the node's title bar, first match wins:
## `meta_node.color` (its hue), `meta_node.hue` (a float, clamped to 0..1),
## the `category` metadata (see CATEGORY_HUES), then a stable hash of the
## template name for nodes without a known category.
func _get_category_hue() -> float:
	var meta := getMeta()
	var meta_color = _get_meta_node_color()
	if meta_color is Color:
		return meta_color.h
	var meta_hue = meta.get("hue", null)
	if typeof(meta_hue) == TYPE_FLOAT or typeof(meta_hue) == TYPE_INT:
		return clampf(float(meta_hue), 0.0, 1.0)
	var category := String(meta.get("category", ""))
	var key := normalize_category(category)
	if CATEGORY_HUES.has(key):
		return CATEGORY_HUES[key]
	return float(node_template.hash() % 360) / 360.0

func getMeta() -> Dictionary:
	return meta_node

## Whether the node has nothing to work on while flow input `port` is not
## connected: true unless the port is declared with `"optional": true`. The
## editor's Validate action reports such inputs. Override it when that depends
## on the settings (an operand that can also be a constant).
func is_input_required( port : int ) -> bool:
	var ins : Array = getMeta().get( "ins", [] )
	return port >= 0 and port < ins.size() and not ins[port].get( "optional", false )

## Whether outputs without a declared data type take the type of the node's
## `data_type` setting. Attribute nodes have such a setting for the attribute
## they write, not for the data they output.
func outputs_follow_data_type_setting() -> bool:
	return settings != null and "data_type" in settings and node_template != "add_attribute" and node_template != "attribute_random"

## A port's data type: its declared data_type, else the one of its GDScript
## `type`, else (outputs only) the node's data_type setting.
func port_data_type( port_info : Dictionary, is_output : bool ) -> int:
	var declared = port_info.get( "data_type" )
	var data_type : int = declared if declared is int else LoomData.DataType.Invalid
	if data_type == LoomData.DataType.Invalid and port_info.has( "type" ):
		data_type = getFlowDataTypeFromGdScriptType( port_info.type )
	if data_type == LoomData.DataType.Invalid and is_output and outputs_follow_data_type_setting():
		data_type = settings.data_type
	return data_type

func getTitle() -> String:
	if settings:
		return settings.title
	return str(getMeta().get("title", ""))

func getLocalizedTitle() -> String:
	return _localized_node_text(getTitle())

func getTooltip() -> String:
	return _localized_node_text(str(getMeta().get("tooltip", "")))

func _localized_node_text(text: String) -> String:
	if text.is_empty():
		return text
	return LoomI18n.tn(text)

## Fisher-Yates shuffle of `arr` in place, driven by this node's `rng` (one
## randi_range draw per element but the first, from the last index down).
func shuffleArray(arr: Array) -> void:
	var last := arr.size() - 1
	while last > 0:
		var pick := rng.randi_range(0, last)
		if pick != last:
			var moved = arr[last]
			arr[last] = arr[pick]
			arr[pick] = moved
		last -= 1

## Label shown for a settings property: every "_"-separated word capitalised
## and joined with spaces ("point_count" -> "Point Count").
static func editorDisplayName(property_name: String) -> String:
	var words := PackedStringArray()
	for word in property_name.split("_"):
		words.append(word.capitalize())
	return " ".join(words)

# --- Type mappings (ports, graph parameters, runtime values) -------------------
# Every LoomData.DataType value has a port colour. The GDScript-type mappings
# cover every type that has one Variant type of its own. Int64 and Double share
# TYPE_INT / TYPE_FLOAT with Int and Float, so a raw int or float maps to Int /
# Float; valueMatchesFlowDataType() accepts it for Int64 / Double. Resource,
# NodeMesh and NodePath have no GDScript type.

## Port (slot) colour of each data type. The historical colours are unchanged.
## The extended types: Vector2 / Vector4 / Quaternion next to Vector's purple,
## Transform orange, Int64 slate and Double lime (next to the numeric grey).
const FLOW_DATA_TYPE_COLORS := {
	LoomData.DataType.Bool: Color("ef4444"),
	LoomData.DataType.Int: Color("c8c8c8"),
	LoomData.DataType.Float: Color("c8c8c8"),
	LoomData.DataType.Vector: Color("a855f7"),
	LoomData.DataType.Color: Color("eab308"),
	LoomData.DataType.String: Color("3b82f6"),
	LoomData.DataType.Resource: Color("22c55e"),
	LoomData.DataType.NodeMesh: Color("22c55e"),
	LoomData.DataType.NodePath: Color("14b8a6"),
	LoomData.DataType.Quaternion: Color("f472b6"),
	LoomData.DataType.Vector2: Color("d8b4fe"),
	LoomData.DataType.Vector4: Color("7e22ce"),
	LoomData.DataType.Transform: Color("f97316"),
	LoomData.DataType.Int64: Color("94a3b8"),
	LoomData.DataType.Double: Color("a3e635"),
}

## Port colour of untyped flow ports (and of Invalid).
const FLOW_DEFAULT_PORT_COLOR := Color("22d3ee")

static func getColorForFlowDataType( data_type : LoomData.DataType ) -> Color:
	return FLOW_DATA_TYPE_COLORS.get( data_type, FLOW_DEFAULT_PORT_COLOR )

## Variant type that holds one value of each data type. Types without a
## Variant type of their own (Resource, NodeMesh, NodePath) are absent.
const _LOOM_VARIANT_TYPE_OF_DATA_TYPE := {
	LoomData.DataType.Bool: TYPE_BOOL,
	LoomData.DataType.Int: TYPE_INT,
	LoomData.DataType.Int64: TYPE_INT,
	LoomData.DataType.Float: TYPE_FLOAT,
	LoomData.DataType.Double: TYPE_FLOAT,
	LoomData.DataType.String: TYPE_STRING,
	LoomData.DataType.Vector: TYPE_VECTOR3,
	LoomData.DataType.Color: TYPE_COLOR,
	LoomData.DataType.Quaternion: TYPE_QUATERNION,
	LoomData.DataType.Vector2: TYPE_VECTOR2,
	LoomData.DataType.Vector4: TYPE_VECTOR4,
	LoomData.DataType.Transform: TYPE_TRANSFORM3D,
}

## The reverse table. TYPE_INT and TYPE_FLOAT name the 32-bit types: a raw int
## or float carries no width.
const _LOOM_DATA_TYPE_OF_VARIANT_TYPE := {
	TYPE_BOOL: LoomData.DataType.Bool,
	TYPE_INT: LoomData.DataType.Int,
	TYPE_FLOAT: LoomData.DataType.Float,
	TYPE_STRING: LoomData.DataType.String,
	TYPE_VECTOR3: LoomData.DataType.Vector,
	TYPE_COLOR: LoomData.DataType.Color,
	TYPE_QUATERNION: LoomData.DataType.Quaternion,
	TYPE_VECTOR2: LoomData.DataType.Vector2,
	TYPE_VECTOR4: LoomData.DataType.Vector4,
	TYPE_TRANSFORM3D: LoomData.DataType.Transform,
}

## Variant types the mapping knew before the extended attribute types.
const _LOOM_LEGACY_VARIANT_TYPES := [ TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR3, TYPE_COLOR ]

## Variant type (TYPE_*) of one value of `data_type`, TYPE_NIL when it has none.
static func getGdScriptTypeForFlowDataType( data_type : LoomData.DataType ) -> int:
	return _LOOM_VARIANT_TYPE_OF_DATA_TYPE.get( data_type, TYPE_NIL )

## Data type stored for values of Variant type `gd_type`, Invalid when none.
static func getFlowDataTypeFromGdScriptType( gd_type : int  ) -> LoomData.DataType:
	return _LOOM_DATA_TYPE_OF_VARIANT_TYPE.get( gd_type, LoomData.DataType.Invalid )

## Data type of a runtime value: the GDScript-type mapping, plus Vector2i
## (stored as Vector2) and Resources. An int is Int and a float is Float; use
## valueMatchesFlowDataType() to accept them for Int64 / Double.
static func getFlowDataTypeFromObject( obj  ) -> LoomData.DataType:
	var variant_type := typeof( obj )
	if _LOOM_DATA_TYPE_OF_VARIANT_TYPE.has( variant_type ):
		return _LOOM_DATA_TYPE_OF_VARIANT_TYPE[ variant_type ]
	if variant_type == TYPE_VECTOR2I:
		return LoomData.DataType.Vector2
	return LoomData.DataType.Resource if obj is Resource else LoomData.DataType.Invalid

## The mapping getFlowDataTypeFromObject() had before the extended attribute
## types. scan_nodes and get_property_from_object_path import scene metas and
## properties with it, so values of type Vector2, Vector4, Quaternion or
## Transform3D are still skipped there and their output does not change.
static func getLegacyFlowDataTypeFromObject( obj ) -> LoomData.DataType:
	var variant_type := typeof( obj )
	if _LOOM_LEGACY_VARIANT_TYPES.has( variant_type ):
		return _LOOM_DATA_TYPE_OF_VARIANT_TYPE[ variant_type ]
	return LoomData.DataType.Resource if obj is Resource else LoomData.DataType.Invalid

## True when a raw runtime value can feed a value of `data_type` as is: its
## own type (getFlowDataTypeFromObject), an int for Int64, a float for Double,
## a Vector4 for Quaternion. For Bool, Int, Float, String, Vector, Color and
## Resource this is exactly the old `getFlowDataTypeFromObject( value ) ==
## data_type` test.
static func valueMatchesFlowDataType( value, data_type : LoomData.DataType ) -> bool:
	var own := getFlowDataTypeFromObject( value )
	if own == data_type:
		return true
	match data_type:
		LoomData.DataType.Int64:
			return own == LoomData.DataType.Int
		LoomData.DataType.Double:
			return own == LoomData.DataType.Float
		LoomData.DataType.Quaternion:
			return own == LoomData.DataType.Vector4
	return false

## Hook: return false to keep the settings property described by `prop` (see
## getExposedParams for its keys) from becoming a parameter port.
func exposedAsInputNode( prop ):
	return prop.name != "graph"

## Entries of the settings' property list that end the node's own section.
const _LOOM_OWN_SETTINGS_END_MARKERS := [ "node_settings.gd", "HiddenFromThisPoint" ]
const _LOOM_STORED_AND_EDITABLE := PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR

## The settings properties offered as parameter ports: the stored, editable
## properties declared from the category named after the node's title up to the
## common LoomNodeSettings block (or a "HiddenFromThisPoint" group), minus the
## ones exposedAsInputNode() rejects. Each entry is a Dictionary with `name`,
## `label`, `type` (TYPE_*), `data_type`, `is_parameter` and `port` (-1 until
## the widget assigns one). Empty with `hide_inputs` meta or without settings.
func getExposedParams():
	var meta := getMeta()
	if meta.get( "hide_inputs", false ) or settings == null:
		return []
	var trace = meta.get( "trace", false )
	var own_section := str( meta.get( "title", "" ) )
	var in_own_section := false
	var exposed := []
	for entry in settings.get_property_list():
		var prop_name : String = entry.name
		if trace:
			print( "Input.", prop_name )
		if prop_name in _LOOM_OWN_SETTINGS_END_MARKERS:
			break
		if prop_name == own_section:
			in_own_section = true
		if not in_own_section or ( entry.usage & _LOOM_STORED_AND_EDITABLE ) != _LOOM_STORED_AND_EDITABLE:
			continue
		var descriptor := {
			"name" : prop_name,
			"label" : editorDisplayName( prop_name ),
			"type" : entry.type,
			"data_type" : getFlowDataTypeFromGdScriptType( entry.type ),
			"is_parameter" : true,
			"port" : -1,
		}
		if exposedAsInputNode( descriptor ):
			exposed.append( descriptor )
	return exposed

## Current value of setting `in_name` for this bulk: the first element of the
## single stream wired into the setting's parameter port when there is one,
## else the value stored in the settings, else `default_value`. A wired value
## of another Variant type than the stored one is used as is, with a warning.
## Wired Data with no stream, several streams or an empty stream is ignored.
func getSettingValue( ctx : LoomData.EvaluationContext, in_name : String, default_value = null):
	var trace = getMeta().get( "trace", false )
	var stored = settings.get( in_name ) if settings != null else null
	if stored == null:
		stored = default_value
	if trace:
		print( "Searching the current value of input %s in %d inputs at node %s. ByName:%s vs %s.   Meta:%s" % [ in_name, inputs.size(), name, args_ports_by_name, inputs, getMeta() ] )
	var wired_stream = _loom_wired_setting_stream( in_name, trace )
	if wired_stream == null:
		return stored
	if wired_stream.container.size() == 0:
		if trace:
			print( "  -> Input %s has an empty container, keeping %s" % [ in_name, stored ])
		return stored
	# Parameters carry one element; a longer stream broadcasts its first.
	var wired = wired_stream.container[0]
	if trace:
		print( "  -> Using %s = %s" % [ in_name, wired ] )
	if typeof( wired ) != typeof( stored ):
		push_warning( "  Type of %s (%d) does not match the expected type (%d)" % [ in_name, typeof(wired), typeof(stored) ])
	return wired

## The stream feeding the parameter port of setting `in_name`, or null when the
## setting has no port, nothing usable is wired to it, or the wired Data does
## not hold exactly one stream.
func _loom_wired_setting_stream( in_name : String, trace ):
	var port_info = args_ports_by_name.get( in_name )
	if port_info == null:
		return null
	var port : int = port_info.port
	if port < 0 or port >= inputs.size():
		return null
	var wired = inputs[ port ]
	if not ( wired is LoomData.Data ):
		return null
	var streams = wired.streams
	if trace:
		print( "Got the input for %s : %s" % [ in_name, streams.keys() ] )
	if not ( streams is Dictionary ) or streams.size() != 1:
		return null
	for only_stream in streams.values():
		return only_stream
	return null

## Data types whose values newStream() stores as they come, by plain element
## assignment / fill().
const _LOOM_NEW_STREAM_PLAIN_TYPES := [
	LoomData.DataType.Bool, LoomData.DataType.Int, LoomData.DataType.Float,
	LoomData.DataType.Vector, LoomData.DataType.Color, LoomData.DataType.String,
	LoomData.DataType.Resource,
]
## Data types a generator callback fills through LoomData.Data.writeValue, which
## converts (Quaternion to its Vector4 storage, Vector2i to Vector2, Basis to
## Transform3D) and reports values the container cannot hold.
const _LOOM_NEW_STREAM_CONVERTED_TYPES := [
	LoomData.DataType.Quaternion, LoomData.DataType.Vector2, LoomData.DataType.Vector4,
	LoomData.DataType.Transform, LoomData.DataType.Int64, LoomData.DataType.Double,
	LoomData.DataType.NodeMesh, LoomData.DataType.NodePath,
]
## Of those, the ones whose constant fill value is converted the same way (the
## others keep their plain fill()).
const _LOOM_NEW_STREAM_CONVERTED_FILL := [
	LoomData.DataType.Quaternion, LoomData.DataType.Vector2, LoomData.DataType.Vector4,
	LoomData.DataType.Transform,
]

## Builds a stream Dictionary (`data_type`, `container`, `name`) of `size`
## elements. `init_value` is either the value every element gets or a Callable
## taking the element index and returning its value. Returns null, after an
## error, for a data type that has no container.
func newStream( size : int, new_name : String, init_value, data_type : LoomData.DataType ):
	var plain := _LOOM_NEW_STREAM_PLAIN_TYPES.has( data_type )
	if not plain and not _LOOM_NEW_STREAM_CONVERTED_TYPES.has( data_type ):
		push_error( "newStream(%d) type not supported" % [ data_type ])
		return null
	var storage = LoomData.Data.newContainerOfType( data_type )
	storage.resize( size )
	if init_value is Callable:
		var generator : Callable = init_value
		if data_type == LoomData.DataType.Bool:
			# Bool streams are bytes, and a byte array takes no bool: store
			# what a predicate returns as 0 / 1. Numbers go in unchanged.
			for index in size:
				var flag = generator.call( index )
				storage[ index ] = int( flag ) if flag is bool else flag
		elif plain:
			for index in size:
				storage[ index ] = generator.call( index )
		else:
			for index in size:
				LoomData.Data.writeValue( storage, index, generator.call( index ), data_type )
	elif not _LOOM_NEW_STREAM_CONVERTED_FILL.has( data_type ):
		storage.fill( init_value )
	elif size > 0:
		LoomData.Data.writeValue( storage, 0, init_value, data_type )
		storage.fill( storage[0] )
	return {
		"data_type" : data_type,
		"container" : storage,
		"name" : new_name
	}

## newStream() for a Float stream.
func newFloatStream( size : int, new_name : String, init_value ):
	return newStream( size, new_name, init_value, LoomData.DataType.Float )

## Topmost Node3D above `current` along an unbroken chain of Node3D parents
## (`current` itself when its parent is not a Node3D); null for null.
func getSceneRootNode3d( current : Node3D ) -> Node3D:
	if not is_instance_valid( current ):
		return current
	var top := current
	var above := top.get_parent_node_3d()
	while above != null:
		top = above
		above = top.get_parent_node_3d()
	return top

# --- Scene fingerprints --------------------------------------------------
# When the edited scene changes (any undo/redo history entry: moving a light,
# a camera, an unrelated node...) the editor asks every graph node for a
# fingerprint of the scene data it reads. Only nodes whose fingerprint changed
# are marked dirty, so edits that do not affect the graph never trigger a
# regen. Return values of computeSceneFingerprint():
#   SCENE_INDEPENDENT - node never reads the scene, scene edits can be ignored
#   null              - node reads the scene but cannot cheaply summarize it,
#                       assume it changed (conservative full re-eval)
#   int               - hash of the scene data the node depends on

const SCENE_INDEPENDENT := &"scene_independent"

# Node templates whose output may read live scene state although their
# meta_node has no scans_scene / queries_physics flag (they read the scene only
# in some modes, or run other graphs). Used, together with those flags (see
# isSceneDependentTemplate), to decide whether a nested graph (subgraph/loop)
# must re-run after a scene edit. The flagged stock templates stay listed so
# the answer does not depend on loading their scripts.
const SCENE_DEPENDENT_TEMPLATES := [
	"scan_meshes", "scan_splines", "scan_nodes", "points_from_scene",
	"points_from_gridmap", "points_from_tilemap", "point_from_player_pawn",
	"navigation_region_sampler", "ray_cast", "physics_overlap_query",
	"physics_shape_sweep", "projection", "subgraph", "loop",
	"get_property_from_object_path", "get_spline_data", "get_surface_data", "get_volume_data",
	"sample_terrain_layers",	# layer_source = TerrainAdapter reads the terrain node
	"create_points",	# Local coordinate space reads the owner transform
]

# script path -> true when its meta_node sets scans_scene or queries_physics.
static var _scene_flag_by_script : Dictionary = {}
static var _scene_flag_mutex := Mutex.new()

## True when nodes of [param template] may read live scene state: a template
## of SCENE_DEPENDENT_TEMPLATES, or one whose node script's meta_node sets
## `scans_scene` or `queries_physics` (third-party nodes included). Unknown
## templates count as scene independent.
static func isSceneDependentTemplate( template : String ) -> bool:
	if template in SCENE_DEPENDENT_TEMPLATES:
		return true
	var script_path := LoomNodeRegistry.get_node_script_path( template )
	if script_path.is_empty():
		return false
	_scene_flag_mutex.lock()
	var known = _scene_flag_by_script.get( script_path )
	_scene_flag_mutex.unlock()
	if known != null:
		return known
	var flagged := false
	var script = load( script_path )
	if script is Script and script.can_instantiate():
		var instance = script.new()
		if instance is LoomNodeBase:
			var meta : Dictionary = instance.getMeta()
			flagged = bool( meta.get( "scans_scene", false ) ) or bool( meta.get( "queries_physics", false ) )
		if instance is Object and not ( instance is RefCounted ):
			instance.free()
	_scene_flag_mutex.lock()
	_scene_flag_by_script[ script_path ] = flagged
	_scene_flag_mutex.unlock()
	return flagged

func computeSceneFingerprint( ctx : LoomData.EvaluationContext ) -> Variant:
	var meta := getMeta()
	if meta.get( "queries_physics", false ):
		return physicsSceneFingerprint( ctx )
	if meta.get( "scans_scene", false ):
		return null
	return SCENE_INDEPENDENT

# Nodes spawned by a flow graph carry the "flow_owner" meta on their subtree
# root. They are removed before every evaluation, so fingerprints must skip
# them or the spawn/compare cycle would report a phantom scene change.
func isGeneratedSceneNode( node : Node ) -> bool:
	var current := node
	while current:
		if current.has_meta( "flow_owner" ):
			return true
		current = current.get_parent()
	return false

func filterOutGeneratedNodes( nodes : Array ) -> Array:
	return nodes.filter( func( n ): return n != null and not isGeneratedSceneNode( n ) )

func hashSceneNodesForFingerprint( ctx : LoomData.EvaluationContext, nodes : Array, extra : Array = [] ) -> int:
	var items := []
	# Generated output is parented under the graph owner, so the owner's own
	# transform is an implicit input of every scene-dependent node.
	if ctx and ctx.owner and is_instance_valid( ctx.owner ):
		items.append( ctx.owner.global_transform )
	for node in nodes:
		if node == null or not is_instance_valid( node ) or not node.is_inside_tree():
			continue
		items.append( String( node.get_path() ) )
		items.append( node.get( "global_transform" ) )
		items.append( node.get( "visible" ) )
	items.append_array( extra )
	return items.hash()

# Summary of everything the editor-world physics queries can hit. Colliders,
# shapes, gridmaps and CSG transforms are included; lights/cameras are not,
# so moving those never re-triggers raycast/overlap/sweep nodes.
func physicsSceneFingerprint( ctx : LoomData.EvaluationContext ) -> Variant:
	if ctx == null or ctx.owner == null or not is_instance_valid( ctx.owner ):
		return null
	var root := getSceneRootNode3d( ctx.owner )
	if root == null:
		return null
	var items := []
	items.append( ctx.owner.global_transform )
	_appendPhysicsFingerprintItems( root, items )
	return items.hash()

func _appendPhysicsFingerprintItems( node : Node, items : Array ) -> void:
	if node.has_meta( "flow_owner" ):
		return
	if node is CollisionObject3D:
		items.append( String( node.get_path() ) )
		items.append( node.global_transform )
		items.append( node.collision_layer )
		items.append( node.visible )
	elif node is CollisionShape3D:
		items.append( node.transform )
		items.append( node.disabled )
		var shape : Shape3D = node.shape
		if shape:
			items.append( shape.get_instance_id() )
			# Cover in-place edits of the common primitive shapes
			for prop in [ "size", "radius", "height" ]:
				var value = shape.get( prop )
				if value != null:
					items.append( value )
	elif node is CollisionPolygon3D:
		items.append( node.transform )
		items.append( node.disabled )
		items.append( node.polygon )
		items.append( node.depth )
	elif node.is_class( "GridMap" ):
		items.append( String( node.get_path() ) )
		items.append( node.get( "global_transform" ) )
		items.append( node.get( "cell_size" ) )
		items.append( node.call( "get_used_cells" ) )
	elif node.is_class( "CSGShape3D" ):
		items.append( String( node.get_path() ) )
		items.append( node.get( "global_transform" ) )
		items.append( node.get( "use_collision" ) )
	for child in node.get_children():
		_appendPhysicsFingerprintItems( child, items )

# Fingerprint helper for nodes that evaluate a nested graph resource: scene
# edits only matter when the nested graph itself contains scene-reading nodes.
func nestedGraphSceneFingerprint( graph_resource ) -> Variant:
	if graph_resource == null:
		return SCENE_INDEPENDENT
	var data = graph_resource.get( "data" )
	if not ( data is Dictionary ) or not ( data.get( "nodes" ) is Array ):
		return SCENE_INDEPENDENT
	for n_data in data["nodes"]:
		if n_data is Dictionary and isSceneDependentTemplate( str( n_data.get( "template", "" ) ) ):
			return null
	return SCENE_INDEPENDENT

## Node3Ds of the scene this node may scan: the members of the group named by
## the `group_name` setting when it is set, else the children of the owner's
## topmost Node3D ancestor; narrowed to `filter_by_class_name` (an engine class
## name, "" for any). Empty when the evaluation has no owner in a scene tree.
func findNodesMatchingFilters( ctx : LoomData.EvaluationContext, filter_by_class_name : String ) -> Array[ Node3D ]:
	var trace : bool = settings != null and settings.trace
	var candidates := _loom_scan_candidates( ctx, getSettingValue( ctx, "group_name" ) )
	if trace:
		print( "all_nodes", candidates )
	var matches : Array[ Node3D ] = []
	for candidate in candidates:
		var spatial := candidate as Node3D
		if spatial == null:
			continue
		if filter_by_class_name and not spatial.is_class( filter_by_class_name ):
			if trace:
				print( "%s.%s discarted by class_name %s" % [ spatial.name, spatial.get_class(), filter_by_class_name ])
			continue
		matches.append( spatial )
	return matches

func _loom_scan_candidates( ctx : LoomData.EvaluationContext, group_name ) -> Array[Node]:
	var none : Array[Node] = []
	if ctx == null or ctx.owner == null or not is_instance_valid( ctx.owner ):
		return none
	var host : Node = ctx.owner
	if group_name:
		if not host.is_inside_tree():
			return none
		return host.get_tree().get_nodes_in_group( group_name )
	return getSceneRootNode3d( host ).get_children()

# --- Bulks: outputs written and inputs read during one evaluation ---------------

## Stores `data` as output `port_idx` of the bulk being generated. Writing
## output 0 starts a new bulk, so a node sets output 0 first and the other
## outputs of the same bulk after it.
func set_output( port_idx : int, data : LoomData.Data ):
	if port_idx < 0:
		setError( "Output %d does not exist" % port_idx )
		return
	if port_idx == 0:
		num_generated_bulks += 1
		generated_bulks.append( [] )
	elif num_generated_bulks <= 0 or num_generated_bulks > generated_bulks.size():
		setError( "Output %d set before output 0, which starts the bulk" % port_idx )
		return
	var bulk : Array = generated_bulks[ num_generated_bulks - 1 ]
	if bulk.size() <= port_idx:
		bulk.resize( port_idx + 1 )
	bulk[ port_idx ] = data

## Input `idx` of the bulk being executed (null when the port is declared but
## not connected). A port the node does not have is an error and returns [].
func get_input( idx : int ):
	if idx < 0 or idx >= inputs.size():
		push_error( "Input.%d does not exists in node %s" % [ idx, name ])
		return []
	return inputs[ idx ]

## Like get_input(), but a missing port quietly reads as null.
func get_optional_input( idx : int ):
	if idx < 0 or idx >= inputs.size():
		return null
	return inputs[ idx ]

## Input guard: returns the LoomData.Data connected at `port`,
## or null after handling the error path. Handles every failure shape an input
## read can produce: null (not connected), [] (out-of-range port) and any other
## non-Data value. In an owner-less editor preview (is_ownerless_preview: the
## editor set ctx.preview and there is no owner) it emits an empty Data on
## output 0 and stays silent so disconnected graphs don't spam errors;
## otherwise it reports "<error_label> not connected".
func require_input( port : int, ctx, error_label := "Input" ) -> LoomData.Data:
	var raw = inputs[ port ] if port >= 0 and port < inputs.size() else null
	if raw is LoomData.Data:
		return raw
	if is_ownerless_preview( ctx ):
		set_output( 0, LoomData.Data.new() )
		return null
	setError( "%s not connected" % error_label )
	return null

## Input `port_idx` (a declared input port) as it was read for bulk `bulk_idx`
## of this evaluation, or null when there is no such bulk or port.
func get_bulk_input( bulk_idx : int, port_idx : int ):
	if bulk_idx < 0 or bulk_idx >= input_bulks.size():
		return null
	if port_idx < 0 or port_idx >= _loom_declared_input_count():
		return null
	var row : Array = input_bulks[ bulk_idx ]
	return row[ port_idx ] if port_idx < row.size() else null

## Output `port_idx` of generated bulk `bulk_idx`. A bulk or output the node
## did not generate is an error and reads as an empty Data.
func get_bulk_output( bulk_idx : int, port_idx : int ):
	var problem := ""
	if bulk_idx < 0 or bulk_idx >= generated_bulks.size():
		problem = "Node %s has not generated bulk %d" % [ name, bulk_idx ]
	elif port_idx < 0 or port_idx >= generated_bulks[ bulk_idx ].size():
		problem = "Node %s bulk %d has not generated output %d" % [ name, bulk_idx, port_idx ]
	if problem.is_empty():
		return generated_bulks[ bulk_idx ][ port_idx ]
	push_error( problem )
	return LoomData.Data.new()

func execute( ctx ):
	pass

func _loom_declared_input_count() -> int:
	var declared = getMeta().get( "ins" )
	return declared.size() if declared is Array else 0

## What feeds input `port_idx` for bulk `bulk_idx`: the bulks generated by the
## nodes connected to that port are numbered in connection order, across
## sources; null when the port has fewer bulks than that (or no connection).
func _loom_upstream_bulk_output( ctx : LoomData.EvaluationContext, bulk_idx : int, port_idx : int ):
	if bulk_idx < 0:
		return null
	var remaining := bulk_idx
	for link in deps:
		if link.to_port != port_idx:
			continue
		var source = ctx.gedit_nodes_by_name.get( link.from_node )
		if not source:
			continue
		var available : int = source.generated_bulks.size()
		if remaining < available:
			return source.get_bulk_output( remaining, link.from_port )
		remaining -= available
	return null

## Fills `inputs` for bulk `bulk_idx` and records it in `input_bulks`: one entry
## per declared input port, then the wired parameter ports at their own port
## index. Parameter ports are not bulked: they always read bulk 0 of their source.
func readAllInputsForBulk( ctx : LoomData.EvaluationContext, bulk_idx : int ):
	var declared := _loom_declared_input_count()
	var row := []
	row.resize( declared )
	for port in declared:
		row[ port ] = _loom_upstream_bulk_output( ctx, bulk_idx, port )
	for link in deps:
		var port : int = link.to_port
		if port < declared:
			continue
		if port >= row.size():
			row.resize( port + 1 )
		row[ port ] = _loom_upstream_bulk_output( ctx, 0, port )
	inputs = row
	input_bulks.append( row )

## What a disabled node does instead of run(): for every bulk, input 0 goes
## through to output 0 unchanged. Override for another bypass behaviour.
func executedDisabled( ctx : LoomData.EvaluationContext ):
	var bulk_count := num_connected_bulks
	for bulk in bulk_count:
		readAllInputsForBulk( ctx, bulk )
		if not inputs.is_empty():
			set_output( 0, inputs[0] )

## Runs the node: execute() once per connected bulk, with `inputs` holding
## that bulk's inputs.
func run( ctx : LoomData.EvaluationContext ):
	var trace : bool = settings != null and settings.trace
	var bulk_count := num_connected_bulks
	for bulk in bulk_count:
		readAllInputsForBulk( ctx, bulk )
		if trace:
			print( "%s Inputs for bulk %d/%d are %s" % [ name, bulk, bulk_count, inputs ])
		execute( ctx )
