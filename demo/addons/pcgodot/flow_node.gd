@tool
@icon("res://addons/pcgodot/icons/loom_graph_node_3d.svg")
extends Node3D
class_name LoomGraphNode3D

## Runs a PCG graph in a scene and owns the content it spawns.
##
## Assign a [LoomGraphResource] to [member graph]. When the scene starts, the
## graph runs once ([member generate_on_ready]); spawners add their content as
## children of this node (or of the node a spawner targets), tagged with the
## [code]flow_owner[/code] meta so [method cleanup] can find it again.
##
## [b]Running from code[/b]
## [codeblock]
## var outputs := $LoomGraphNode3D.generate({"density": 0.5})   # synchronous
## $LoomGraphNode3D.generate_async()                             # spread over frames
## $LoomGraphNode3D.cleanup()                                    # free spawned content
## $LoomGraphNode3D.regenerate()                                 # cleanup() + generate()
## [/codeblock]
## [method generate] returns the graph outputs (output name -> [code]LoomData.Data[/code]);
## [member last_outputs] and [member last_errors] hold the result of the most
## recent run, and [signal generated] fires when a run completes.
##
## [b]Editor preview and saved content[/b]
## In the editor, the PCGODOT dock previews the graph under this node. With
## [member generate_on_ready] on (the default) that preview is not saved into
## the scene: the game generates the content again when it starts. Turn
## [member generate_on_ready] off to bake: the previewed content is then saved
## with the scene and loaded as is. [member transient_output] keeps content
## out of the saved scene in every case.
##
## [b]Hierarchical generation[/b]
## [LoomWorld3D] creates one LoomGraphNode3D per generated cell and runs it
## with [method generate_cell] or [method begin_cell]; the cell's spawners use
## that component, so [method cleanup] frees exactly the cell's content.

const LoomNodeIOClass = preload("res://addons/pcgodot/flow_nodes_io.gd")

@export var graph : LoomGraphResource :
	set(new_value):
		_graph = new_value
		graph_node_changed.emit( self, "graph_resource" )

	get:
		return _graph

var _graph : LoomGraphResource = LoomGraphResource.new()
## Emitted when [member graph] is assigned, with this node and
## [code]"graph_resource"[/code] as [param prop_name]. The editor dock uses it to
## follow the selected node's graph.
signal graph_node_changed( graph_node : LoomGraphNode3D, prop_name : String )

## Emitted when a generation completes ([method generate], [method generate_async],
## [method generate_cell] or a finished [method begin_cell] run), with the graph
## outputs (output name -> [code]LoomData.Data[/code]). [member last_outputs] and
## [member last_errors] are already set. Not emitted for a cancelled run.
signal generated( outputs : Dictionary )
## Emitted when an unfinished [method generate_async] or [method begin_cell] run
## is cancelled: by a new generation, by [method cleanup], or by
## [method cancel_generation]. Its remaining nodes did not run and
## [signal generated] is not emitted for it; content it already spawned stays
## until the next generation replaces it or [method cleanup] frees it.
signal generation_cancelled
## Emitted by [method cleanup] once this component's spawned nodes are freed.
signal cleaned_up

## Custom inputs values for this instantiation
@export var args : Dictionary = {}

## Graph seed. 0 keeps the legacy behaviour (every node uses its own
## random_seed). Any other value decorrelates every random node of the graph,
## including nested subgraphs and loops, so two components running the same
## graph with different seeds produce different results.
@export var seed : int = 0

## Baseline runtime parameters (EvaluationContext.runtime_params) for every
## generation; generate(..., extra_params) entries win over these.
@export var params : Dictionary = {}

## Per-instance node setting overrides: "<node_name>/<property>" -> value, optionally
## prefixed with a graph basename ("my_subgraph:<node_name>/<property>") to target a
## node inside that subgraph only. "<node_name>/<dict_property>/<key>" targets one entry
## of a Dictionary setting (e.g. "expr/args/theme"). Beats $param bindings; a wired
## port still wins.
@export var overrides : Dictionary = {}

## Generate automatically when the node enters the running game (never in the
## editor). Disable to drive generation from code with generate().[br]
## While this is on, the editor preview of the graph is not saved into the
## scene (the game generates it again anyway). Turn it off to bake: the
## previewed content is then saved with the scene.
@export var generate_on_ready : bool = true

## Spawned nodes get no owner, so they are never saved into the scene file,
## whatever [member generate_on_ready] is.
@export var transient_output : bool = false

## Spread the automatic generation ([member generate_on_ready], execute()) over
## several frames with [method generate_async] instead of running it at once.
## The output is the same; at most [member frame_budget_ms] is spent per frame
## (a single slow node can still go over it).
@export var async_generation : bool = false
## Per-frame wall-clock budget for the async path, in milliseconds. Ignored when
## async_generation is false.
@export var frame_budget_ms : float = 4.0

## Run independent pure nodes on WorkerThreadPool threads during synchronous
## generate() (LoomExecutor THREADED mode). Nodes that touch the scene, physics,
## rendering, spawn, or use graph variables stay on the main thread, in order.
## Output is identical to the sequential run. Off by default. With
## async_generation the top-level graph stays time-sliced (node by node); nested
## subgraph and loop evaluations still honour this flag.
## Warning: errors a node prints outside its own error report (helper or engine
## errors) are raised on worker threads, and Godot calls script Loggers
## (OS.add_logger) on the raising thread. A Logger that is not thread-safe can
## crash the process; keep this off when you register one. Nodes known to log
## that way run one at a time.
@export var threaded : bool = false
## Reuse the outputs of pure nodes whose settings, seed and input content did
## not change since an earlier run (LoomOutputCache, shared process-wide,
## bounded, LRU). Output is identical to running them. Off by default. Call
## LoomOutputCache.clear() after editing a resource a node setting references
## in place (a Curve, a Mesh).
@export var output_cache : bool = false

## Outputs of the most recent generation (output name -> LoomData.Data).
var last_outputs : Dictionary = {}

## Node errors raised during the most recent generation, nested subgraph and
## loop evaluations included. Each entry is a Dictionary with the keys
## [code]"node"[/code] (the node's name in its graph), [code]"template"[/code]
## (the node type, e.g. [code]"spawn_meshes"[/code]) and [code]"message"[/code]
## (the error text). Set before [signal generated] is emitted, so a handler can
## read it. Empty on success.
var last_errors : Array[Dictionary] = []
# Error log of the async evaluation in flight.
var _async_errors : Array = []

# Active resumable evaluation while async generation is in flight (null otherwise).
var _async_eval = null
# True while a synchronous generate() is running.
var _generating_sync : bool = false

## The LoomWorldCell of the most recent generate_cell()/begin_cell() (null for
## a component that never generated a cell).
var last_cell : LoomWorldCell = null
# Cell run in flight (begin_cell), null otherwise.
var _cell_run : LoomCellRun = null

## Nodes visited by the last cleanup() (tests and benchmarks).
var last_cleanup_visits : int = 0
# Instance ids of content spawned for this component since the last cleanup()
# (see note_spawned_content).
var _spawned_content : Dictionary = {}
var _spawned_content_compact_at : int = 1024
# True when content was stamped without a record (see note_untracked_content).
var _untracked_content : bool = false

# Typed return: Godot 4.7 logs an error for an untyped Array here.
# Editor usage only: a tool button is not a value, and with storage usage every
# scene saved `refresh_inputs = Callable()` and logged "Can't save Callables".
func _get_property_list() -> Array[Dictionary]:
	var props : Array[Dictionary] = [
		{
			"name": "refresh_inputs",
			"type": TYPE_CALLABLE,
			"hint": PROPERTY_HINT_TOOL_BUTTON,
			"hint_string": "Refresh Inputs",
			"usage": PROPERTY_USAGE_EDITOR,
		}
	]
	return props

func _get(property: StringName):
	match property:
		"refresh_inputs":
			return refreshInputs
	return null

## Brings `args` in line with the graph's input parameters (the "Refresh
## Inputs" inspector button): a missing argument, or one whose value does not
## fit the parameter's data type, gets the parameter's default; arguments that
## name no parameter are dropped. Without a graph, `args` is emptied.
func refreshInputs():
	if args == null:
		args = {}
	var touched := false
	if graph == null:
		touched = not args.is_empty()
		args.clear()
	else:
		var declared := {}
		for parameter in graph.in_params:
			if parameter == null:
				continue
			var arg_name : String = parameter.name
			declared[ arg_name ] = true
			if args.has( arg_name ) and LoomNodeBase.valueMatchesFlowDataType( args[ arg_name ], parameter.data_type ):
				continue
			args[ arg_name ] = parameter.get_default_value()
			touched = true
		for stale_name in args.keys():
			if not declared.has( stale_name ):
				args.erase( stale_name )
				touched = true
	if touched:
		notify_property_list_changed()

func _ready():
	# Processing is enabled only while an async evaluation is in flight (see
	# generate_async()/_process). Disable it by default so the per-frame driver
	# never spins in the editor or before generation starts.
	set_process(false)
	if generate_on_ready and not Engine.is_editor_hint() and graph:
		execute()

## Kept for compatibility: generate() with default arguments, ignoring the
## returned outputs (generate_async() when async_generation is set, as before).
## Unlike generate(), an explicit execute() without a graph warns.
func execute() -> void:
	if not graph:
		push_warning("LoomGraphNode3D: no graph resource assigned")
		return
	if async_generation:
		generate_async()
	else:
		generate()

func _merged_inputs( inputs : Dictionary ) -> Dictionary:
	var base : Dictionary = args if args != null else {}
	return base.merged( inputs, true ) if inputs else base.duplicate()

func _make_context( extra_params : Dictionary ) -> LoomData.EvaluationContext:
	var base : Dictionary = params if params != null else {}
	var merged_params : Dictionary = base.merged( extra_params, true ) if extra_params else base
	return LoomNodeIOClass.make_context( self, seed, merged_params )

## Evaluate the graph synchronously and return its outputs (output name ->
## LoomData.Data). `inputs` are merged over `args` (graph input values);
## `extra_params` over `params` (runtime parameters). Stores last_outputs and
## emits `generated`. Does not clean up earlier output; see regenerate().
## An unfinished [method generate_async] or [method begin_cell] run is
## cancelled first (see [signal generation_cancelled]). Calling it from inside
## this component's own synchronous run (a spawned scene's [code]_ready[/code])
## is refused with an error and returns {}.
func generate( inputs : Dictionary = {}, extra_params : Dictionary = {} ) -> Dictionary:
	# A graph-less host is legal (e.g. assigned later from code): stay silent.
	if not graph:
		return {}
	if _refuse_during_sync_run( "generate()" ):
		return {}
	# A synchronous run supersedes an in-flight async one: cancel it, its
	# content is replaced by this run's spawners or freed by cleanup().
	cancel_generation()
	var ctx := _make_context( extra_params )
	_generating_sync = true
	var preview := _begin_preview()
	# Root evaluation starts the recursion guard at depth 0; nested
	# subgraph/loop nodes call evaluate_graph with depth + 1.
	var result : Dictionary = LoomNodeIOClass.evaluate_collecting_errors( graph, _merged_inputs( inputs ), ctx )
	_end_preview( preview )
	var outputs : Dictionary = result.outputs
	_generating_sync = false
	_on_generation_finished( outputs, result.errors )
	return outputs

## Time-sliced generation: the node-execution phase is spread across frames
## from _process(), at most `frame_budget_ms` per frame. On completion stores
## last_outputs and emits `generated`. An unfinished run started earlier is
## cancelled first (see [signal generation_cancelled]).
func generate_async( inputs : Dictionary = {}, extra_params : Dictionary = {} ) -> void:
	if not graph:
		return
	if _refuse_during_sync_run( "generate_async()" ):
		return
	# A previous run still in flight is superseded: cancel it (no `generated`
	# for it); its remaining nodes do not run.
	cancel_generation()
	var ctx := _make_context( extra_params )
	var input_map := _merged_inputs( inputs )
	_async_errors = LoomNodeIOClass.start_error_log( ctx )
	_async_eval = LoomNodeIOClass.begin_evaluation( graph, input_map, ctx, {}, 0 )
	# begin_evaluation returns null only on the recursion guard (depth 0 here),
	# but stay defensive: fall back to synchronous so generation still happens.
	if _async_eval == null:
		var preview := _begin_preview()
		var result : Dictionary = LoomNodeIOClass.evaluate_collecting_errors( graph, input_map, ctx )
		_end_preview( preview )
		_on_generation_finished( result.outputs, result.errors )
		return
	set_process(true)

## Evaluates one cell of hierarchical generation synchronously and returns its
## outputs. Only the nodes of the cell's level run (cell.run_nodes); nodes of
## coarser levels whose outputs they consume are taken from `preseeded` (node
## name -> generated bulks, Array of Array of LoomData.Data) and not run. The
## context carries the cell bounds, grid size, coordinate and hierarchy level
## (EvaluationContext.bounds / has_bounds / grid_size / cell_coord /
## hierarchy_level) and the graph variables of the coarser cells. Runs threaded
## when `threaded` is set and through LoomOutputCache when `output_cache` is
## set, exactly like generate(). Stores last_outputs, last_errors and last_cell
## and emits `generated`. Does not clean up earlier output.
func generate_cell( cell : LoomWorldCell, preseeded : Dictionary = {} ) -> Dictionary:
	var run := begin_cell( cell, preseeded, false )
	if run == null:
		return {}
	return run.run()

## Starts a cell evaluation and returns its LoomCellRun without running any
## node. With `time_sliced` the caller drives it with run.step(budget_ms) (one
## element per step(0)); otherwise run.run() executes it (threaded when
## `threaded` is set). A cell run in flight on this component is cancelled
## first. Returns null without a graph.
func begin_cell( cell : LoomWorldCell, preseeded : Dictionary = {}, time_sliced : bool = false ) -> LoomCellRun:
	if not graph or cell == null:
		return null
	if _refuse_during_sync_run( "begin_cell()" ):
		return null
	cancel_generation()
	var ctx := _make_context( {} )
	cell.apply_to_context( ctx )
	var error_log := LoomNodeIOClass.start_error_log( ctx )
	var executor := LoomExecutor.new()
	if time_sliced:
		executor.mode = LoomExecutor.Mode.TIME_SLICED
	elif ctx.get_meta( LoomExecutor.THREADED_META, false ):
		executor.mode = LoomExecutor.Mode.THREADED
	executor.node_filter = cell.node_filter()
	executor.preseeded = preseeded
	executor.capture_nodes = cell.capture_nodes
	last_cell = cell
	var started := executor.begin( graph, _merged_inputs( {} ), ctx, {}, 0 )
	var run := LoomCellRun.new( self, cell, executor if started else null, ctx, error_log )
	_cell_run = run
	return run

## True while a cell evaluation started by begin_cell() is unfinished.
func is_generating_cell() -> bool:
	return _cell_run != null and not _cell_run.is_done()

## Stops an unfinished [method generate_async] or [method begin_cell] run
## without running its remaining nodes, and emits [signal generation_cancelled]
## (no [signal generated] for it). Content the run already spawned stays until
## the next generation replaces it or [method cleanup] frees it. Returns true
## when a run was cancelled. A synchronous [method generate] cannot be
## cancelled.
func cancel_generation() -> bool:
	var cancelled := _cancel_async( true )
	if _cell_run != null and not _cell_run.is_done():
		# LoomCellRun.cancel() calls back _on_cell_run_finished( run, false ),
		# which emits generation_cancelled.
		_cell_run.cancel()
		cancelled = true
	_cell_run = null
	return cancelled

# LoomCellRun callback: a finished run publishes like generate() does.
func _on_cell_run_finished( run : LoomCellRun, completed : bool ) -> void:
	if run == _cell_run:
		_cell_run = null
	if completed:
		_on_generation_finished( run.outputs, run.errors )
	else:
		generation_cancelled.emit()

## Free every spawned node this component owns (flow_owner meta naming this
## component, or content saved by an earlier session under this node) and emit
## `cleaned_up`. Safe to call when nothing was generated. An unfinished
## [method generate_async] or [method begin_cell] run is cancelled first and
## the content it spawned so far is freed too. Calling it from inside this
## component's own synchronous run is refused with an error.
func cleanup() -> void:
	if _refuse_during_sync_run( "cleanup()" ):
		return
	cancel_generation()
	var my_id := get_instance_id()
	var doomed : Array[Node] = []
	var seen := {}
	last_cleanup_visits = 0
	# The own subtree: content that names this component, legacy String metas
	# and stale component ids (content saved into the scene by an earlier
	# session).
	_collect_owned( self, my_id, true, doomed, seen )
	if _untracked_content:
		# Content stamped through flowOwnerMeta() alone (a third-party
		# spawner): its spawn parent is unknown, so scan the scene as before.
		var scan_root : Node = owner if owner != null else get_parent()
		if scan_root != null:
			_collect_owned( scan_root, my_id, false, doomed, seen )
	else:
		# Spawners may target a spawn_parent_path or a target node outside this
		# node: look only under the parents of the content this component
		# recorded (tagFlowContent), not through the whole scene.
		for parent in _external_spawn_parents():
			_collect_owned_children( parent, my_id, doomed, seen )
	_spawned_content.clear()
	_untracked_content = false
	for node in doomed:
		if not is_instance_valid( node ):
			continue
		var parent := node.get_parent()
		if parent:
			parent.remove_child( node )
		node.queue_free()
	cleaned_up.emit()

## Records spawned content of this component (called by
## LoomNodeBase.tagFlowContent), so cleanup() can find content spawned outside
## this node's subtree through its parent. Released by cleanup().
func note_spawned_content( node : Node ) -> void:
	if node == null:
		return
	_spawned_content[ node.get_instance_id() ] = true
	if _spawned_content.size() >= _spawned_content_compact_at:
		for id in _spawned_content.keys():
			if not is_instance_id_valid( id ):
				_spawned_content.erase( id )
		_spawned_content_compact_at = maxi( 1024, _spawned_content.size() * 2 )

## Content was stamped for this component without a record (flowOwnerMeta()
## called directly): the next cleanup() scans the scene for it.
func note_untracked_content() -> void:
	_untracked_content = true

## True when `node` is content this component spawned in this session (recorded
## by note_spawned_content), or when it stamped content without records. A copy
## of the content (Node.duplicate(), a packed scene instanced again) is not.
func owns_flow_content( node : Node ) -> bool:
	return _untracked_content or ( node != null and _spawned_content.has( node.get_instance_id() ) )

## Distinct parents of the live content recorded for this component whose
## flow_owner meta names spawner `node_name`. A spawner clears and pools under
## these too, so content it spawned under a parent it no longer uses (a moved
## spawn_parent_attribute value, an edited spawn_parent_path) does not stay.
func recorded_content_parents( node_name : String ) -> Array:
	var parents := {}
	for id in _spawned_content:
		if not is_instance_id_valid( id ):
			continue
		var node := instance_from_id( id ) as Node
		if node == null or node.is_queued_for_deletion() or not node.has_meta( "flow_owner" ):
			continue
		var meta = node.get_meta( "flow_owner" )
		if not ( meta is Dictionary ) or String( meta.get( "node", "" ) ) != node_name:
			continue
		var parent := node.get_parent()
		if parent != null:
			parents[ parent ] = true
	return parents.keys()

## Number of content records cleanup() will look through (tests, diagnostics).
func recorded_content_count() -> int:
	return _spawned_content.size()

# Distinct parents of the recorded content that lie outside this node's subtree.
func _external_spawn_parents() -> Array:
	var parents := {}
	for id in _spawned_content:
		if not is_instance_id_valid( id ):
			continue
		var node := instance_from_id( id ) as Node
		if node == null:
			continue
		var parent := node.get_parent()
		if parent == null or parent == self or is_ancestor_of( parent ) or parents.has( parent ):
			continue
		parents[ parent ] = true
	return parents.keys()

# Direct children of `parent` that belong to component `my_id` (content roots sit
# directly under their spawn parent).
func _collect_owned_children( parent : Node, my_id : int, doomed : Array[Node], seen : Dictionary ) -> void:
	for child in parent.get_children():
		last_cleanup_visits += 1
		if child == self or seen.has( child ) or not child.has_meta( "flow_owner" ):
			continue
		var meta = child.get_meta( "flow_owner" )
		if meta is Dictionary and int( meta.get( "component", 0 ) ) == my_id:
			seen[ child ] = true
			doomed.append( child )

## cleanup() followed by generate(); returns the new outputs.
func regenerate( inputs : Dictionary = {}, extra_params : Dictionary = {} ) -> Dictionary:
	cleanup()
	return generate( inputs, extra_params )

## True while a generate() call or an async generation is in progress.
func is_generating() -> bool:
	return _generating_sync or ( _async_eval != null and not _async_eval.is_done() ) or is_generating_cell()

# Collects spawned subtree roots under `node` that belong to component `my_id`.
# Inside this component's own subtree (`own_subtree`), legacy String metas and
# metas naming a component that no longer exists (content saved into the scene
# by an earlier session) also belong to it.
func _collect_owned( node : Node, my_id : int, own_subtree : bool, doomed : Array[Node], seen : Dictionary ) -> void:
	for child in node.get_children():
		last_cleanup_visits += 1
		if not own_subtree and child == self:
			continue
		if child.has_meta( "flow_owner" ):
			var meta = child.get_meta( "flow_owner" )
			var mine := false
			if meta is Dictionary:
				var comp := int( meta.get( "component", 0 ) )
				mine = comp == my_id or ( own_subtree and LoomNodeBase.isStaleFlowComponent( comp, child, self ) )
			else:
				mine = own_subtree
			if mine:
				if not seen.has( child ):
					seen[ child ] = true
					doomed.append( child )
				continue
		_collect_owned( child, my_id, own_subtree, doomed, seen )

func _on_generation_finished( outputs : Dictionary, errors : Array = [] ) -> void:
	last_outputs = outputs if outputs != null else {}
	var typed_errors : Array[Dictionary] = []
	if errors != null:
		for entry in errors:
			if entry is Dictionary:
				typed_errors.append( entry )
	last_errors = typed_errors
	generated.emit( last_outputs )

# Cancels an in-flight async evaluation: the executor is finalized (elements
# released, variables published) without running the remaining nodes. Returns
# true when there was one.
func _cancel_async( notify : bool ) -> bool:
	if _async_eval == null:
		return false
	var evaluation = _async_eval
	_async_eval = null
	set_process(false)
	if evaluation.is_done():
		return false
	var executor : LoomExecutor = evaluation.executor
	# The skipped nodes never looked up their overrides: do not report the
	# overrides as unmatched.
	executor.state["owns_override_hits"] = false
	executor.finalize()
	if notify:
		generation_cancelled.emit()
	return true

# Runs an in-flight async evaluation to completion now (tests drive async runs
# with it). Generation code paths cancel instead (_cancel_async).
func _finish_async_now( emit_generated : bool ) -> void:
	if _async_eval == null:
		return
	var evaluation = _async_eval
	_async_eval = null
	set_process(false)
	if not evaluation.is_done():
		var preview := _begin_preview()
		evaluation.run_to_completion()
		_end_preview( preview )
	if emit_generated:
		_on_generation_finished( evaluation.outputs, _async_errors )

## True when the content this component spawns is kept out of the saved scene:
## [member transient_output] is on, or this is an editor preview of a component
## that generates on ready (the game spawns it again at start, so saving it
## would only bloat the scene). Spawners leave such content without a scene
## owner and do not mark the edited scene unsaved.
func is_output_transient() -> bool:
	return output_transient_in( Engine.is_editor_hint() )

## [method is_output_transient] in the editor ([param in_editor] true) or in a
## running game.
func output_transient_in( in_editor : bool ) -> bool:
	return transient_output or ( generate_on_ready and in_editor )

# Editor runs of a transient component must not mark the scene unsaved; see
# LoomNodeBase.begin_transient_preview(). Returns whether it began one.
func _begin_preview() -> bool:
	if not Engine.is_editor_hint() or not is_output_transient():
		return false
	LoomNodeBase.begin_transient_preview()
	return true

func _end_preview( began : bool ) -> void:
	if began:
		LoomNodeBase.end_transient_preview()

# generate()/cleanup() from inside this component's own synchronous run (a
# spawned scene's _ready, a custom node) would free or respawn content the
# running spawners still hold.
func _refuse_during_sync_run( what : String ) -> bool:
	if not _generating_sync:
		return false
	push_error( "LoomGraphNode3D '%s': %s was called while this component is generating; call it after the `generated` signal instead" % [ name, what ] )
	return true

func _notification( what : int ) -> void:
	# A component freed mid-run releases its evaluation's elements at once
	# instead of leaving them to reference counting.
	if what == NOTIFICATION_PREDELETE:
		_cancel_async( false )

func _process(_delta: float) -> void:
	if _async_eval == null:
		set_process(false)
		return
	var preview := _begin_preview()
	var finished : bool = _async_eval.step(frame_budget_ms)
	_end_preview( preview )
	if finished:
		# Finished this frame: outputs collected, instances freed inside the
		# evaluator. Stop processing until the next generation.
		var evaluation = _async_eval
		_async_eval = null
		set_process(false)
		_on_generation_finished( evaluation.outputs, _async_errors )

func _exit_tree() -> void:
	# An in-flight async evaluation is NOT finished here: its spawners would add
	# content to this node while it leaves the tree, and such content enters
	# the tree and is never told it left. The run stays suspended (_process
	# only runs inside the tree) and resumes when the node re-enters the tree;
	# generate(), generate_async() and cleanup() cancel it, and freeing the
	# node releases it (NOTIFICATION_PREDELETE).
	pass
