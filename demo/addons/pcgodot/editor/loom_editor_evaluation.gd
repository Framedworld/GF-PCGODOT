@tool
extends RefCounted
## Preview evaluation of the graph dock: when to re-run (the regen flags kept
## on [LoomEditor]), which nodes to re-run (dirty flags spread to everything
## downstream), and the run itself, either in one go ([method run_now]) or spread
## over frames within a time budget ([method run_spread]).
##
## A run has an id; anything that cancels or supersedes it bumps the id, and a
## spread run that sees a newer id stops where it is.

## Per-frame time a spread run may use before yielding to the editor.
const FRAME_BUDGET_USEC := 5000
## How much the wire activity glow fades per processed frame.
const ACTIVITY_FADE_PER_FRAME := 0.064

var _e: LoomEditor
## Generated content left in place for its spawner's pool; see [method _keep_for_pool].
var _pooled_content: Array[Node] = []
## [seed, overrides, params] of the owning component at the previous run.
var _owner_signature = null


func _init(editor: LoomEditor) -> void:
	_e = editor


# --- scheduling ---------------------------------------------------------------

## Called every editor frame: starts a pending regen and fades the wire glow.
func tick() -> void:
	if _e.regen_pending and not _e.regen_running:
		_e.regen_pending = false
		_e.evalGraphAsync()
	if _e.active_intensity > 0.0:
		_fade_activity()


func _fade_activity() -> void:
	_e.active_intensity = maxf(_e.active_intensity - ACTIVITY_FADE_PER_FRAME, 0.0)
	var glowing: Array = []
	for node in _e.active_nodes:
		if is_instance_valid(node):
			node.setActivity(_e.active_intensity)
			glowing.append(node)
	_e.active_nodes = glowing if _e.active_intensity > 0.0 else []
	_e.gedit.queue_redraw()


## [param forced] ignores the auto-regenerate setting.
func request(forced: bool) -> void:
	var wanted := forced or _e.auto_regen
	_e.regen_pending = wanted
	if _e.regen_running and wanted:
		_e.regen_requested_while_running = true


func cancel() -> void:
	_e.regen_run_id += 1
	_e.regen_pending = false
	_e.regen_running = false
	_e.regen_requested_while_running = false


func _open_run() -> int:
	_e.regen_run_id += 1
	_e.regen_running = true
	return _e.regen_run_id


func is_live(run_id: int) -> bool:
	return _e.regen_running and _e.regen_run_id == run_id


func _close_run(run_id: int) -> void:
	if not is_live(run_id):
		return
	_e.regen_running = false
	if _e.regen_requested_while_running:
		# An edit arrived mid-run: run again (if auto-regenerate still allows).
		_e.regen_requested_while_running = false
		_e.regen_pending = _e.auto_regen


# --- dirty flags --------------------------------------------------------------

func mark_all_dirty() -> void:
	for node in _e.getAllNodes():
		node.dirty = true


## Final nodes (spawners, outputs) rebuild the generated content that every run
## clears first, so they always run unless disabled.
func mark_finals_dirty(nodes: Array[LoomNodeWidget]) -> void:
	for node in nodes:
		if not node.settings.disabled and node.getMeta().get("is_final", false):
			node.dirty = true


## Spreads the dirty flag from [param seeds] to every node downstream of them
## (wires and set -> get variable links, as cached by [method cache_links]).
func spread_dirty(seeds: Array) -> void:
	var pending: Array = seeds.duplicate()
	while not pending.is_empty():
		var node = pending.pop_back()
		for wire in node.dependants:
			var consumer = _e.gedit_nodes_by_name.get(wire.to_node)
			if consumer != null and not consumer.dirty:
				consumer.dirty = true
				pending.append(consumer)


## Fills every node's [code]deps[/code] / [code]dependants[/code] from the drawn
## wires, plus a virtual wire from each Set Variable to the Get Variable nodes
## reading it, so the order and the dirty spread respect variables.
func cache_links(nodes: Array[LoomNodeWidget]) -> void:
	for node in nodes:
		node.deps.clear()
		node.dependants.clear()
	for wire in _e.gedit.connections:
		var src = _e.gedit_nodes_by_name.get(wire.from_node)
		var dst = _e.gedit_nodes_by_name.get(wire.to_node)
		if src != null and dst != null:
			src.dependants.append(wire)
			dst.deps.append(wire)
	_link_variables(nodes)


static func _variable_of(node: LoomNodeWidget) -> String:
	if node.settings == null or not ("variable_name" in node.settings):
		return ""
	return String(node.settings.variable_name).strip_edges()


func _link_variables(nodes: Array[LoomNodeWidget]) -> void:
	var writers := {}
	for node in nodes:
		if node.node_template == "set_variable":
			var variable := _variable_of(node)
			if not variable.is_empty():
				writers.get_or_add(variable, []).append(node)
	if writers.is_empty():
		return
	for node in nodes:
		if node.node_template != "get_variable":
			continue
		var variable := _variable_of(node)
		var setters: Array = writers.get(variable, [])
		# Latest writer first: the order the variable evaluator expects.
		for i in range(setters.size() - 1, -1, -1):
			var setter: LoomNodeWidget = setters[i]
			var link := {
				"from_node": setter.name,
				"from_port": 0,
				"to_node": node.name,
				"to_port": -1,
				"virtual_variable": true,
			}
			setter.dependants.append(link)
			node.deps.append(link)


## name -> runtime element for [param nodes] (their names synced first). This is
## what the evaluation context's gedit_nodes_by_name holds: element code reads
## its sources' bulks from it.
static func element_map(nodes: Array[LoomNodeWidget]) -> Dictionary:
	var elements := {}
	for node in nodes:
		node._sync_element_name()
		elements[node.name] = node.element
	return elements


## [param nodes] in the order the runtime runs them (LoomNodeIO.build_execution_order);
## [param elements] is their [method element_map].
static func execution_order(nodes: Array[LoomNodeWidget], elements: Dictionary) -> Array[LoomNodeWidget]:
	var widget_of := {}
	for node in nodes:
		widget_of[node.name] = node
	var ordered: Array[LoomNodeWidget] = []
	for element in LoomNodeIO.build_execution_order(elements.values(), elements):
		var widget := widget_of.get(element.name) as LoomNodeWidget
		if widget != null:
			ordered.append(widget)
	return ordered


# --- generated content --------------------------------------------------------

## Clears what the previous run generated under the owning component, except
## pooled spawner content that the coming run may hand out again.
func clear_generated() -> void:
	_pooled_content.clear()
	var owner := _e.resource_owner
	if not is_instance_valid(owner):
		return
	var discarded: Array[Node] = []
	for child in owner.get_children():
		if not child.has_meta("flow_owner"):
			continue
		if _keep_for_pool(child):
			_pooled_content.append(child)
		else:
			discarded.append(child)
	for child in discarded:
		owner.remove_child(child)
		child.queue_free()


## True when [param content] was spawned with pooling on (LoomSpawnPool.KEY_META)
## by a spawner of this graph that still pools: present, enabled, with
## reuse_instances and clear_previous_instances on. That spawner collects it
## when it runs (LoomSpawnPool.collect), as at runtime.
func _keep_for_pool(content: Node) -> bool:
	if content.is_queued_for_deletion() or not content.has_meta(LoomSpawnPool.KEY_META):
		return false
	var origin = content.get_meta("flow_owner")
	var producer_name := ""
	match typeof(origin):
		TYPE_DICTIONARY:
			producer_name = String(origin.get("node", ""))
		TYPE_STRING, TYPE_STRING_NAME:
			producer_name = String(origin)
	var producer := _e.gedit_nodes_by_name.get(StringName(producer_name)) as LoomNodeWidget
	if producer == null or not is_instance_valid(producer):
		return false
	var settings = producer.settings
	if settings == null or settings.disabled:
		return false
	if not ("reuse_instances" in settings and settings.reuse_instances):
		return false
	if "clear_previous_instances" in settings and not settings.clear_previous_instances:
		return false
	return producer.element.isOwnFlowContent(origin, _e.ctx, content)


## Frees pooled content the run did not hand out again (its spawner errored,
## got no points or did not run).
func _release_unclaimed_pool() -> void:
	for content in _pooled_content:
		if not is_instance_valid(content) or content.is_queued_for_deletion():
			continue
		if LoomNodeBase.isSpawnedThisSession(content, _e.ctx):
			continue
		var parent := content.get_parent()
		if parent != null:
			parent.remove_child(content)
		content.queue_free()
	_pooled_content.clear()


# --- the run ------------------------------------------------------------------

## The dock previews a component's graph under that component, so it evaluates
## with what the component's generate() uses (LoomNodeIO.make_context): its seed,
## per-instance overrides and runtime params. A change in any of them since the
## previous run re-runs every node.
func _sync_owner_settings() -> void:
	var ctx := _e.ctx
	var owner: Node = _e.resource_owner if is_instance_valid(_e.resource_owner) else null
	var seed_value = owner.get("seed") if owner != null else null
	var overrides = owner.get("overrides") if owner != null else null
	var params = owner.get("params") if owner != null else null
	if not (params is Dictionary):
		params = {}
	ctx.seed = seed_value if seed_value is int else 0
	ctx.overrides = overrides.duplicate() if overrides is Dictionary else {}
	# The dock runs the top-level nodes itself, so no nested subgraph or loop is
	# the outermost evaluation: a shared hit set keeps them from reporting the
	# top-level overrides as unmatched (a partial run cannot judge that anyway).
	ctx.set_meta(LoomNodeIO.OVERRIDE_HITS_META, {})
	ctx.runtime_params.merge(params, true)
	ctx.runtime_params["seed"] = ctx.seed
	var signature := [ctx.seed, ctx.overrides.duplicate(true), params.duplicate(true)]
	if _owner_signature != null and signature != _owner_signature:
		mark_all_dirty()
	_owner_signature = signature


## Prepares a run and returns its plan: the nodes to run, in order.
func _plan() -> Dictionary:
	var ctx := _e.ctx
	ctx.eval_id += 1
	ctx.variables.clear()
	_sync_owner_settings()
	# A fresh spawn session per run (LoomNodeBase.SPAWN_SESSION_META).
	ctx.set_meta(LoomNodeBase.SPAWN_SESSION_META, {})
	var started := Time.get_ticks_usec()
	clear_generated()
	var nodes := _e.getAllNodes()
	cache_links(nodes)
	var elements := element_map(nodes)
	ctx.gedit_nodes_by_name = elements
	# The generated content was just cleared, so every final producer runs again,
	# or branches nothing else touched would disappear from the scene.
	mark_finals_dirty(nodes)
	_e.active_intensity = 1.0
	_e.active_nodes.clear()
	spread_dirty(nodes.filter(func(node: LoomNodeWidget) -> bool: return node.dirty))
	# The whole order, not only the nodes dirty now: an edit during a spread run
	# can dirty a node further down, which then still runs in this run.
	return {"started": started, "queue": execution_order(nodes, elements), "next": 0, "timings": []}


## Runs one node of the plan if it still needs it.
func _run_node(node: LoomNodeWidget, plan: Dictionary) -> void:
	var ctx := _e.ctx
	if node.eval_id == ctx.eval_id or not node.dirty:
		return
	var started := Time.get_ticks_usec()
	_e.active_nodes.append(node)
	# Overrides and $param bindings run against a scratch copy of the settings,
	# so the authored resource (inspector, save and undo state) never changes.
	var authored_settings := LoomNodeIO.begin_scratch_setting_bindings( node, _e.current_resource, ctx, {} )
	# The runtime's per-element core: preExecute, disabled pass-through, variable
	# fast path or run(), then the debug draw refresh.
	# The preview of a component that generates on ready is not saved with the
	# scene (LoomGraphNode3D.is_output_transient): its spawners must not mark
	# the scene unsaved.
	var transient_preview := LoomNodeBase.is_output_transient(ctx)
	if transient_preview:
		LoomNodeBase.begin_transient_preview()
	LoomExecutor.execute_element(node.element, ctx, ctx.gedit_nodes_by_name)
	if transient_preview:
		LoomNodeBase.end_transient_preview()
	if node.settings.inspect_enabled and node == _e.current_analyzed_node and _e._analyze_panel_shown():
		_e.data_inspector_refresh_pending = true
	node.dirty = false
	# Baseline for LoomEditor.onEditorSceneChanged(): the scene state this run read.
	var fingerprint = node.computeSceneFingerprint(ctx)
	if typeof(fingerprint) == TYPE_INT:
		node.scene_fingerprint = fingerprint
		node.has_scene_fingerprint = true
	LoomNodeIO.end_scratch_setting_bindings( node, authored_settings )
	var elapsed := Time.get_ticks_usec() - started
	node.setExecTime(elapsed)
	if _e.dump_performance:
		plan.timings.append({"name": node.name, "time": elapsed})


## Runs plan entries until the plan is done (true) or [param deadline_usec]
## passes (false). Nodes freed meanwhile are skipped.
func _advance(plan: Dictionary, run_id: int, deadline_usec: int) -> bool:
	var queue: Array[LoomNodeWidget] = plan.queue
	while plan.next < queue.size():
		if not is_live(run_id):
			return false
		var node := queue[plan.next]
		plan.next += 1
		if is_instance_valid(node):
			_run_node(node, plan)
		if Time.get_ticks_usec() >= deadline_usec:
			return plan.next >= queue.size()
	return true


func _conclude(plan: Dictionary) -> void:
	_release_unclaimed_pool()
	_e.regen_pending = false
	if _e.data_inspector_refresh_pending and _e._analyze_panel_shown():
		_e.data_inspector.refresh()
	_e.data_inspector_refresh_pending = false
	var elapsed_ms: float = (Time.get_ticks_usec() - plan.started) / 1000.0
	_e.update_status_bar("%d evals in %.3f ms" % [_e.ctx.eval_id, elapsed_ms])
	if _e.dump_performance:
		for timing in plan.timings:
			print("%s usecs %s" % ["%8.1s" % String.num(timing.time, 1), timing.name])
		_e.dump_performance = false


## Evaluates the dirty part of the graph before returning.
func run_now() -> void:
	if _e.regen_running:
		_e.regen_requested_while_running = true
		return
	var run_id := _open_run()
	var plan := _plan()
	if _advance(plan, run_id, 9223372036854775807) and is_live(run_id):
		_conclude(plan)
		_close_run(run_id)


## Evaluates the dirty part of the graph, yielding a frame whenever a frame's
## budget is used up, so large graphs keep the editor responsive.
func run_spread() -> void:
	if _e.regen_running:
		_e.regen_requested_while_running = true
		return
	var run_id := _open_run()
	var plan := _plan()
	while not _advance(plan, run_id, Time.get_ticks_usec() + FRAME_BUDGET_USEC):
		if not is_live(run_id):
			return
		await _e.get_tree().process_frame
		if not is_live(run_id):
			return
	if is_live(run_id):
		_conclude(plan)
		_close_run(run_id)


## The Regenerate button: a full run that also prints per-node timings.
func regenerate_all() -> void:
	_e.dump_performance = true
	cancel()
	mark_all_dirty()
	run_now()


# --- scene edits --------------------------------------------------------------

## A scene edit only affects nodes that read the live scene. Each such node's
## scene fingerprint is compared with the one its last run saw, so unrelated
## edits (camera moves, other docks' undo entries) cause no regen at all.
func on_scene_changed() -> void:
	var ctx := _e.ctx
	ctx.owner = _e.resource_owner if is_instance_valid(_e.resource_owner) else null
	var stale := false
	for node in _e.getAllNodes():
		if node.settings and node.settings.disabled:
			continue
		var fingerprint = node.computeSceneFingerprint(ctx)
		if typeof(fingerprint) == TYPE_STRING_NAME:	# LoomNodeBase.SCENE_INDEPENDENT
			continue
		if fingerprint == null or not node.has_scene_fingerprint or fingerprint != node.scene_fingerprint:
			node.dirty = true
			stale = true
		if fingerprint != null:
			node.scene_fingerprint = fingerprint
			node.has_scene_fingerprint = true
	if stale:
		_e.queueRegen()
