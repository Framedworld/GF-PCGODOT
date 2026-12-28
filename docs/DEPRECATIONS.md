# Upgrade notes and deprecations

What was removed, renamed or changed in meaning in each PCGODOT release, newest
release first, so you know what to check when you update the addon in your project.
When you update, work through every section newer than the version you had. The rules
for future changes are under [Policy](#policy).

---

## 2.1.0

Adds the **Validate** button to the graph editor. Nothing was removed or renamed, saved
graphs load unchanged, and existing seeds generate the same results.

| Node / API | Before | Now |
|---|---|---|
| Input ports of your own node scripts | No way to say that an input may stay unconnected | Validate reports every unconnected input as a problem unless its port has `"optional": true` or the node overrides `is_input_required(port)`. This only affects Validate: the node runs as before. See [Custom nodes](CUSTOM_NODES.md). |

---

## 2.0.1

A bug fix. Nothing was removed or renamed.

| Node / API | Before | Now |
|---|---|---|
| `snap_to_grid` (Snap to Grid) with an input that has no points, for example after a filter that kept none | Error "Input has no position stream", and nothing downstream ran | The empty input passes through to the output, with no error |

---

## 2.0.0 (first PCGODOT release)

PCGODOT 2.0.0 is the first release under this name. It continues the Godot Flow addon:
the graph format and the node template names carry over, the script classes and the
project settings were renamed, and many nodes were fixed or extended.

### Safety, graph loading and runtime changes

The last changes before the 2.0.0 release. They protect a project against graphs from
untrusted sources (a pasted clipboard, a downloaded asset), keep graphs with missing or
newer nodes intact, and change how `LoomGraphNode3D` previews, cancels and reports.
Check them if you used development builds of PCGODOT; most only add an error where the
old behaviour was unsafe or silently wrong.

#### Safety

| Node / API | Before | Now |
|---|---|---|
| Text read as a typed value: `attribute_cast` from a String stream, `merge_attributes` type conversion, `compare_op` constant B | Parsed with Godot's `str_to_var`, so text such as `Object(Node, ...)` or `Resource("res://...")` created objects | Value literals (numbers, `true` / `false`, `Vector3(1, 2, 3)`, `Color(...)`, `"text"`, arrays and dictionaries of them, ...) give the same results as before. `Object(...)` and `Resource("...")` text is no longer accepted and is reported as a value that does not parse. |
| `expression`, function calls | Any global function could be called (`str_to_var`, `instance_from_id`, `load`, ...) | Only math, random-number, conversion and printing functions (`sin`, `lerp`, `clamp`, `randf_range`, `str`, `typeof`, `type_convert`, `var_to_str`, `hash`, `is_same`, `print`, `push_warning`, ...) and the constructors of value types (`Vector3(...)`, `Color(...)`, ...; not `Object`, `Callable`, `Signal` or `RID`) may be called. Any other call is an error: "Function 'x' can't be used in an expression". |
| `expression`, object values | Resource, Node and NodePath streams and object-valued arguments were handed to the expression, so their methods could be called | A stream of those types, or an argument holding an object, that the expression reads is an error ("Attribute 'x' holds objects ... and can't be read in an expression", "Argument 'x' holds an object ..."). Streams the expression does not name are ignored. |
| Point and instance counts: `grid`, `duplicate_point`, `copy` / `copy_points`, `grammar_expand`, `spawn_scenes`, `spawn_meshes`, `spawn_nodes` | No limit: a graph with huge counts allocated until the game ran out of memory | New project settings `pcgodot/limits/max_points` (default 10,000,000 points per node) and `pcgodot/limits/max_spawned_instances` (default 1,000,000 instances per spawner run). A node that would go over a limit reports an error naming the setting and creates nothing. `0` means unlimited. |
| Loading resources from outside the project: `get_property_from_object_path`, `load_pcg_data_asset` (Resource format), `points_from_imported_scene`, `load_alembic_file`, `compute_kernel` (shader file) | Any path was loaded, including `user://` files (downloads, saves, mods) and absolute file paths; loading a `.tres` / `.res` runs any script embedded in it | `res://` and `uid://` paths load as before. `user://` paths and absolute file paths are refused with an error ("... is a user:// path; turn on the project setting pcgodot/limits/allow_user_resource_paths to load it") unless the new project setting `pcgodot/limits/allow_user_resource_paths` is on (default off). JSON files read by `load_pcg_data_asset` are data only and stay allowed. |
| `spawn_scenes` / `spawn_nodes`: `property_overrides` paths and `assign_target_path` | A path with `..` or an absolute path could write to nodes outside the spawned instance | Writes stay inside the spawned instance. An `assign_target_path` that is absolute or contains `..` is an error and the node spawns nothing; a property override path that leads out of the instance is reported as not resolving ("Property override path ... does not resolve"). |
| `spawn_scenes`, `spawn_nodes` (`assign_attributes`, `property_overrides`), `apply_on_actor`: writing `script`, `owner`, `scene_file_path` or `metadata/flow_owner` | Allowed | Refused with an error naming the property ("... writes the 'script' property, which graphs may not set"). These properties would replace a node's code, reparent it into the saved scene or forge the tag `cleanup()` deletes by. |
| `apply_on_actor` in the editor | Wrote to any target node, also outside the edited scene (an editor node, another open scene), and the writes could not be undone | Only targets inside the edited scene are written (others are reported). The writes of one run are one entry in the editor's undo history. |
| A composite shape (`difference`, `intersection`, `union` of spatial data) with a missing operand | Stopped on an `assert` in debug builds and crashed in release builds | An error, and the missing operand counts as an empty volume. |

#### Graph loading and subgraphs

| Node / API | Before | Now |
|---|---|---|
| `subgraph` or `loop` running a graph that is already being evaluated (a graph that contains itself, directly or through other graphs) | Recursed until the depth limit, or as long as the data allowed | Fails at once with "Graph X runs itself (A -> B -> A); recursive graphs are not supported". Recursive graphs are not supported, even when the data would end the recursion. |
| Editor: a saved node whose template is not found (an uninstalled addon, a renamed script) | The node was dropped from the graph; saving lost it and its wires | The node is shown as a "Missing: <template>" placeholder that does not run. Its settings, position and wires are saved unchanged, so the graph works again once the node script is back. |
| Graph errors at run time: missing node templates, malformed node or link entries | Printed to the console only | Also listed in `last_errors` (and in the dock), so code that checks `last_errors` sees them. The missing-template message is now "Node template 'X' of node 'N' was not found; make sure the addon that provides it registered its node directory before evaluation". |
| Two nodes with the same name in a graph | The last one was used | The first one is used, and the duplicate is reported as an error. |
| A third-party node script named `input_*` or `output_*` | Shadowed by the graph parameter nodes without a message | Ignored, with an error asking to rename it: these names are reserved for graph parameter nodes. |
| Two node directories providing the same template | The editor showed the last one found, the game ran the first, with only a warning | The editor resolves templates as the game does: the first directory wins (the addon's own `nodes` folder first), and the ignored script is reported as an error. |
| Editor: saving a graph saved by a newer PCGODOT | Saved with this version's format number, dropping settings this version did not know | The graph keeps its newer format number and every unknown setting, so the newer version still reads it. The "saved by a newer PCGODOT" warning is shown once per graph (was once per session). |
| Editor: Paste and Duplicate | Not undoable | Each is one undo step. Clipboard text that is not a PCGODOT graph is ignored without an error. |
| `scans_scene` / `queries_physics` on a custom node inside a subgraph | The editor did not re-run the subgraph after a scene edit (only stock scene-reading nodes did) | The flags are honoured: the subgraph re-runs after a scene or physics change, as for stock nodes. |

#### Runtime component and exports

| Node / API | Before | Now |
|---|---|---|
| `LoomGraphNode3D.refresh_inputs` (the "Refresh Inputs" button) | Saved into every scene as `refresh_inputs = Callable()`, with a "Can't save Callables" error | Editor-only and not saved. Re-saving a scene removes the line. |
| `LoomGraphNode3D` editor preview with `generate_on_ready = true` | The preview content was saved into the scene and marked it unsaved, although the game generates it again on start | The preview is not saved and does not mark the scene unsaved (`is_output_transient()` is true in the editor). To bake content into the scene, set `generate_on_ready = false`: the preview is then saved with the scene as before. |
| A new `generate()`, `generate_async()`, `begin_cell()` or `cleanup()` while a `generate_async()` or cell run is unfinished | The unfinished run was finished synchronously first, emitting `generated` | It is cancelled: its remaining nodes do not run, no `generated` is emitted for it, and the new signal `generation_cancelled` is. New method `cancel_generation() -> bool` cancels on request. Content the cancelled run already spawned stays until the next generation replaces it or `cleanup()` frees it. |
| `generate()`, `generate_async()`, `begin_cell()` or `cleanup()` called from inside the component's own synchronous run (a spawned scene's `_ready`, a custom node) | Ran, freeing or respawning content the running spawners still held | Refused with an error; `generate()` returns `{}`. Call them after the `generated` signal. |
| `LoomGraphNode3D.last_errors` | Untyped `Array` | `Array[Dictionary]`, entries `{ "node", "template", "message" }` as before. Code that assigns an untyped Array to it must build a typed one. |
| `load_pcg_data_asset`, Resource format, in an exported game | A `.tres` asset was reported as not found (exported resources are converted and remapped) | Found through `ResourceLoader`, as in the editor. |
| Exporting a project: `.csv` / `.tsv` / `.txt` tables of `load_data_table` and `.json` assets of `load_pcg_data_asset` | Not exported (a `.csv` is imported as a translation and only the translation is exported), so exported games reported the file as not found | An export plugin adds the files that graphs name in these settings to the export. A path known only at run time (bound to a parameter, set from code) is not seen: the error in the exported game now says how to fix it (Import As "Keep File" for `.csv`, the preset's non-resource filter for other files). |
| `NoiseTexture2D` sources (`sample_terrain_layers`, `texture_sampler`, `get_surface_data`, terrain splat layers) | The image was generated on a background thread, so a graph run in `_ready` found no image ("failed to read texture image data") | The image is built synchronously when a node reads it, so results are complete in `_ready`. Graphs that hit the error before now produce their points. |
| `merge_attributes` warning about later inputs overriding attributes | Printed on every run | Printed once per node and attribute set. |
| Editor: open / save graph dialogs | Started in `res://graphs`, which most projects do not have | Start in the last folder used, else the current graph's folder, else `res://`. |
| Editor: undoing Collapse to Subgraph | The new subgraph file stayed on disk | Deleted again when it is unchanged since the collapse. |
| Scene tree icons | `LoomGraphNode3D` and `LoomWorld3D` used the generic Node3D icon | Own icons. |

### Coming from Godot Flow

- [ ] **Replace the addon folder.** Remove the old addon folder and install PCGODOT at
      `res://addons/pcgodot/` (the path is fixed). Keep your own nodes and graphs outside it.
- [ ] **Rename the classes in your scripts.** Every `Flow*` class is now `Loom*`, and every
      global class that had no prefix gained `Loom` (table below). There is no compatibility
      shim: objects created by the addon are the new classes, so code typed with an old
      name fails to parse.
- [ ] **Saved graphs and scenes need nothing.** They refer to scripts by UID and path, which
      did not change, and version-1 graph data is upgraded when it loads.
- [ ] **Unchanged names:** method names (`tagFlowContent`, `getFlowDataTypeFromObject`), the
      `flow_owner` meta and every node template name (`grid`, `spawn_meshes`, ...).
- [ ] **Project settings:** `flow_nodes/*` became `pcgodot/*`. Values saved under the old
      names are kept: the editor moves them the first time it opens the project and saves
      `project.godot` once. A script that reads or writes one of these settings by name
      must use the new name.
- [ ] **Project nodes:** keep them in a project folder listed in the project setting
      `pcgodot/node_directories`, extending `LoomNodeBase` and `LoomNodeSettings`
      ([CUSTOM_NODES.md](CUSTOM_NODES.md)).
- [ ] **Native classes:** `GDKdTree`, `GDRTree`, `GDStreamUtils` and `flow.gdextension` are
      gone; use `LoomAccel` (see *Removed or renamed symbols*).
- [ ] **Check the changed behaviour** below for the nodes your graphs use, then regenerate
      and compare.

To rename the classes in your own scripts, apply these regular-expression replacements:

```text
\bSubstractSettings\b  ->  LoomSubtractSettings
\b(AddAttributeNodeSettings|ApplyScaleToBoundsNodeSettings|AssetsNodeSettings|AttributeNoiseNodeSettings|AttributeRandomNodeSettings|BoundsFromMeshNodeSettings|BoundsModifierNodeSettings|BoundsOverlapUtil|BranchNodeSettings|BuildRotationFromUpNodeSettings|CombinePointsNodeSettings|ComposeVectorNodeSettings|ComputeKernelNodeSettings|CopyNodeSettings|CreatePointsNodeSettings|CreateSplineNodeSettings|CreateTargetNodeSettings|CullPointsOutsideBoundsNodeSettings|CurveRemapDensityNodeSettings|DecomposeVectorNodeSettings|DensityFilterNodeSettings|DensityRemapNodeSettings|DiscardPointsOnIrregularSurfaceNodeSettings|DistanceNodeSettings|DistanceToDensityNodeSettings|DungeonConnectRoomsSettings|DungeonExpandRoomsSettings|DungeonGeneratorNodeSettings|DungeonRoomCandidatesSettings|DungeonWallsAndDoorsSettings|DuplicatePointNodeSettings|ExpressionNodeSettings|FilterDataByAttributeNodeSettings|FilterDataByIndexNodeSettings|FilterDataByTagNodeSettings|FilterDataByTypeNodeSettings|FilterNodeSettings|FindConvexHull2DNodeSettings|GetAttributeFromPointIndexNodeSettings|GetExecutionBoundsNodeSettings|GetPropertyFromObjectPathNodeSettings|GetVariableNodeSettings|GrammarModuleResourceData|GridBoundaryNodeSettings|GridConnectPointsNodeSettings|GridFillBoundsNodeSettings|GridNodeSettings|GridSizeNodeSettings|InputNodeSettings|LoopNodeSettings|MakeBoundsNodeSettings|MakeVectorNodeSettings|MatchAndSetNodeSettings|MathOpNodeSettings|MergeNodeSettings|NoiseNodeSettings|NormalToDensityNodeSettings|OutputNodeSettings|PartitionNodeSettings|PrintStringNodeSettings|ProjectionNodeSettings|RandomColorNodeSettings|RayCastNodeSettings|ReduceNodeSettings|RelaxNodeSettings|RemapNodeSettings|RemoveAttributeNodeSettings|ResetPointCenterNodeSettings|RotatorOpNodeSettings|RuntimeQualityBranchNodeSettings|RuntimeQualitySelectNodeSettings|SampleMeshNodeSettings|SamplePointsNodeSettings|SampleSplineNodeSettings|SampleTerrainLayersNodeSettings|SanityCheckNodeSettings|ScanMeshesNodeSettings|ScanNodesNodeSettings|ScanSplinesNodeSettings|SelectMultiNodeSettings|SelectNodeSettings|SelectPointsNodeSettings|SelfPruningSettings|SequenceSampleNodeSettings|SetVariableNodeSettings|SizeNodeSettings|SnapToGridNodeSettings|SortNodeSettings|SpawnMeshesNodeSettings|SpawnNodesNodeSettings|SpawnScenesNodeSettings|SpawnSplineMeshSettings|SplitPointsNodeSettings|SubgraphNodeSettings|SurfaceSamplerNodeSettings|SwitchNodeSettings|TerrainLayerEntry|TransformNodeSettings|WeightedPointSamplerNodeSettings)\b  ->  Loom$1
\bGraphInputParameter\b  ->  LoomGraphParameter
\bSearchAddNodePopup\b  ->  LoomAddNodePopup
\bNodeDrawDebug\b  ->  LoomNodeDebugDraw
\b(NodeSettings|TableView)\b  ->  Loom$1
\bFlow(?=[A-Z])  ->  Loom
```

`$1` is the first capture group (`\1` in some editors). Run the lines in this order.
The last line also renames identifiers of your own that start with `Flow` followed by
a capital letter, so review its matches. Note the spelling fix: `SubstractSettings`
(the settings of the `difference` node) became `LoomSubtractSettings`, not
`LoomSubstractSettings`.

#### Class renames

| Old name | New name |
|---|---|
| `AddAttributeNodeSettings` | `LoomAddAttributeNodeSettings` |
| `ApplyScaleToBoundsNodeSettings` | `LoomApplyScaleToBoundsNodeSettings` |
| `AssetsNodeSettings` | `LoomAssetsNodeSettings` |
| `AttributeNoiseNodeSettings` | `LoomAttributeNoiseNodeSettings` |
| `AttributeRandomNodeSettings` | `LoomAttributeRandomNodeSettings` |
| `BoundsFromMeshNodeSettings` | `LoomBoundsFromMeshNodeSettings` |
| `BoundsModifierNodeSettings` | `LoomBoundsModifierNodeSettings` |
| `BoundsOverlapUtil` | `LoomBoundsOverlapUtil` |
| `BranchNodeSettings` | `LoomBranchNodeSettings` |
| `BuildRotationFromUpNodeSettings` | `LoomBuildRotationFromUpNodeSettings` |
| `CombinePointsNodeSettings` | `LoomCombinePointsNodeSettings` |
| `ComposeVectorNodeSettings` | `LoomComposeVectorNodeSettings` |
| `ComputeKernelNodeSettings` | `LoomComputeKernelNodeSettings` |
| `CopyNodeSettings` | `LoomCopyNodeSettings` |
| `CreatePointsNodeSettings` | `LoomCreatePointsNodeSettings` |
| `CreateSplineNodeSettings` | `LoomCreateSplineNodeSettings` |
| `CreateTargetNodeSettings` | `LoomCreateTargetNodeSettings` |
| `CullPointsOutsideBoundsNodeSettings` | `LoomCullPointsOutsideBoundsNodeSettings` |
| `CurveRemapDensityNodeSettings` | `LoomCurveRemapDensityNodeSettings` |
| `DecomposeVectorNodeSettings` | `LoomDecomposeVectorNodeSettings` |
| `DensityFilterNodeSettings` | `LoomDensityFilterNodeSettings` |
| `DensityRemapNodeSettings` | `LoomDensityRemapNodeSettings` |
| `DiscardPointsOnIrregularSurfaceNodeSettings` | `LoomDiscardPointsOnIrregularSurfaceNodeSettings` |
| `DistanceNodeSettings` | `LoomDistanceNodeSettings` |
| `DistanceToDensityNodeSettings` | `LoomDistanceToDensityNodeSettings` |
| `DungeonConnectRoomsSettings` | `LoomDungeonConnectRoomsSettings` |
| `DungeonExpandRoomsSettings` | `LoomDungeonExpandRoomsSettings` |
| `DungeonGeneratorNodeSettings` | `LoomDungeonGeneratorNodeSettings` |
| `DungeonRoomCandidatesSettings` | `LoomDungeonRoomCandidatesSettings` |
| `DungeonWallsAndDoorsSettings` | `LoomDungeonWallsAndDoorsSettings` |
| `DuplicatePointNodeSettings` | `LoomDuplicatePointNodeSettings` |
| `ExpressionNodeSettings` | `LoomExpressionNodeSettings` |
| `FilterDataByAttributeNodeSettings` | `LoomFilterDataByAttributeNodeSettings` |
| `FilterDataByIndexNodeSettings` | `LoomFilterDataByIndexNodeSettings` |
| `FilterDataByTagNodeSettings` | `LoomFilterDataByTagNodeSettings` |
| `FilterDataByTypeNodeSettings` | `LoomFilterDataByTypeNodeSettings` |
| `FilterNodeSettings` | `LoomFilterNodeSettings` |
| `FindConvexHull2DNodeSettings` | `LoomFindConvexHull2DNodeSettings` |
| `FlowAccel` | `LoomAccel` |
| `FlowAttributeOps` | `LoomAttributeOps` |
| `FlowBoxVolume` | `LoomBoxVolume` |
| `FlowCellRun` | `LoomCellRun` |
| `FlowColumnSplitter` | `LoomColumnSplitter` |
| `FlowCompiledGraph` | `LoomCompiledGraph` |
| `FlowCompositeShape` | `LoomCompositeShape` |
| `FlowData` | `LoomData` |
| `FlowDataTableModel` | `LoomDataTableModel` |
| `FlowDebugShapes` | `LoomDebugShapes` |
| `FlowEditor` | `LoomEditor` |
| `FlowEditorChrome` | `LoomEditorChrome` |
| `FlowEditorDock` | `LoomEditorDock` |
| `FlowEditorSettingsProxy` | `LoomEditorSettingsProxy` |
| `FlowExecutor` | `LoomExecutor` |
| `FlowGenerationSource` | `LoomGenerationSource` |
| `FlowGraphMigrations` | `LoomGraphMigrations` |
| `FlowGraphNode3D` | `LoomGraphNode3D` |
| `FlowGraphParametersEditor` | `LoomGraphParametersEditor` |
| `FlowGraphResource` | `LoomGraphResource` |
| `FlowHeightfieldSurface` | `LoomHeightfieldSurface` |
| `FlowHeightfieldTerrainAdapter` | `LoomHeightfieldTerrainAdapter` |
| `FlowHeightMapShapeTerrainAdapter` | `LoomHeightMapShapeTerrainAdapter` |
| `FlowHTerrainAdapter` | `LoomHTerrainAdapter` |
| `FlowI18n` | `LoomI18n` |
| `FlowImageTerrainAdapter` | `LoomImageTerrainAdapter` |
| `FlowInspectorPropertyPolicy` | `LoomInspectorPropertyPolicy` |
| `FlowInstancedCollision3D` | `LoomInstancedCollision3D` |
| `FlowMeshSpawnEntry` | `LoomMeshSpawnEntry` |
| `FlowMeshSurface` | `LoomMeshSurface` |
| `FlowMeshTerrainAdapter` | `LoomMeshTerrainAdapter` |
| `FlowMeshVolume` | `LoomMeshVolume` |
| `FlowNativePropertyRows` | `LoomNativePropertyRows` |
| `FlowNodeAssets` | `LoomNodeAssets` |
| `FlowNodeBase` | `LoomNodeBase` |
| `FlowNodeDebug` | `LoomNodeDebug` |
| `FlowNodeIO` | `LoomNodeIO` |
| `FlowNodeRegistry` | `LoomNodeRegistry` |
| `FlowNodesInspectorPlugin` | `LoomNodesInspectorPlugin` |
| `FlowNodeTraits` | `LoomNodeTraits` |
| `FlowNodeWidget` | `LoomNodeWidget` |
| `FlowOutputCache` | `LoomOutputCache` |
| `FlowPointEntry` | `LoomPointEntry` |
| `FlowPointsVolume` | `LoomPointsVolume` |
| `FlowPolygonSurface` | `LoomPolygonSurface` |
| `FlowPortOptions` | `LoomPortOptions` |
| `FlowPortRow` | `LoomPortRow` |
| `FlowRerouteWidget` | `LoomRerouteWidget` |
| `FlowSpatial` | `LoomSpatial` |
| `FlowSpatialSources` | `LoomSpatialSources` |
| `FlowSpawnPool` | `LoomSpawnPool` |
| `FlowSpawnUtil` | `LoomSpawnUtil` |
| `FlowSphereVolume` | `LoomSphereVolume` |
| `FlowSplineBend` | `LoomSplineBend` |
| `FlowSplineShape` | `LoomSplineShape` |
| `FlowSurfaceLayers` | `LoomSurfaceLayers` |
| `FlowTableGrid` | `LoomTableGrid` |
| `FlowTerrain3DAdapter` | `LoomTerrain3DAdapter` |
| `FlowTerrainAdapter` | `LoomTerrainAdapter` |
| `FlowTerrainSplatLayer` | `LoomTerrainSplatLayer` |
| `FlowTriangleGrid` | `LoomTriangleGrid` |
| `FlowUserResourceData` | `LoomUserResourceData` |
| `FlowVariableEval` | `LoomVariableEval` |
| `FlowWorld3D` | `LoomWorld3D` |
| `FlowWorldCell` | `LoomWorldCell` |
| `FlowWorldGrid` | `LoomWorldGrid` |
| `GetAttributeFromPointIndexNodeSettings` | `LoomGetAttributeFromPointIndexNodeSettings` |
| `GetExecutionBoundsNodeSettings` | `LoomGetExecutionBoundsNodeSettings` |
| `GetPropertyFromObjectPathNodeSettings` | `LoomGetPropertyFromObjectPathNodeSettings` |
| `GetVariableNodeSettings` | `LoomGetVariableNodeSettings` |
| `GrammarModuleResourceData` | `LoomGrammarModuleResourceData` |
| `GraphInputParameter` | `LoomGraphParameter` |
| `GridBoundaryNodeSettings` | `LoomGridBoundaryNodeSettings` |
| `GridConnectPointsNodeSettings` | `LoomGridConnectPointsNodeSettings` |
| `GridFillBoundsNodeSettings` | `LoomGridFillBoundsNodeSettings` |
| `GridNodeSettings` | `LoomGridNodeSettings` |
| `GridSizeNodeSettings` | `LoomGridSizeNodeSettings` |
| `InputNodeSettings` | `LoomInputNodeSettings` |
| `LoopNodeSettings` | `LoomLoopNodeSettings` |
| `MakeBoundsNodeSettings` | `LoomMakeBoundsNodeSettings` |
| `MakeVectorNodeSettings` | `LoomMakeVectorNodeSettings` |
| `MatchAndSetNodeSettings` | `LoomMatchAndSetNodeSettings` |
| `MathOpNodeSettings` | `LoomMathOpNodeSettings` |
| `MergeNodeSettings` | `LoomMergeNodeSettings` |
| `NodeDrawDebug` | `LoomNodeDebugDraw` |
| `NodeSettings` | `LoomNodeSettings` |
| `NoiseNodeSettings` | `LoomNoiseNodeSettings` |
| `NormalToDensityNodeSettings` | `LoomNormalToDensityNodeSettings` |
| `OutputNodeSettings` | `LoomOutputNodeSettings` |
| `PartitionNodeSettings` | `LoomPartitionNodeSettings` |
| `PrintStringNodeSettings` | `LoomPrintStringNodeSettings` |
| `ProjectionNodeSettings` | `LoomProjectionNodeSettings` |
| `RandomColorNodeSettings` | `LoomRandomColorNodeSettings` |
| `RayCastNodeSettings` | `LoomRayCastNodeSettings` |
| `ReduceNodeSettings` | `LoomReduceNodeSettings` |
| `RelaxNodeSettings` | `LoomRelaxNodeSettings` |
| `RemapNodeSettings` | `LoomRemapNodeSettings` |
| `RemoveAttributeNodeSettings` | `LoomRemoveAttributeNodeSettings` |
| `ResetPointCenterNodeSettings` | `LoomResetPointCenterNodeSettings` |
| `RotatorOpNodeSettings` | `LoomRotatorOpNodeSettings` |
| `RuntimeQualityBranchNodeSettings` | `LoomRuntimeQualityBranchNodeSettings` |
| `RuntimeQualitySelectNodeSettings` | `LoomRuntimeQualitySelectNodeSettings` |
| `SampleMeshNodeSettings` | `LoomSampleMeshNodeSettings` |
| `SamplePointsNodeSettings` | `LoomSamplePointsNodeSettings` |
| `SampleSplineNodeSettings` | `LoomSampleSplineNodeSettings` |
| `SampleTerrainLayersNodeSettings` | `LoomSampleTerrainLayersNodeSettings` |
| `SanityCheckNodeSettings` | `LoomSanityCheckNodeSettings` |
| `ScanMeshesNodeSettings` | `LoomScanMeshesNodeSettings` |
| `ScanNodesNodeSettings` | `LoomScanNodesNodeSettings` |
| `ScanSplinesNodeSettings` | `LoomScanSplinesNodeSettings` |
| `SearchAddNodePopup` | `LoomAddNodePopup` |
| `SelectMultiNodeSettings` | `LoomSelectMultiNodeSettings` |
| `SelectNodeSettings` | `LoomSelectNodeSettings` |
| `SelectPointsNodeSettings` | `LoomSelectPointsNodeSettings` |
| `SelfPruningSettings` | `LoomSelfPruningSettings` |
| `SequenceSampleNodeSettings` | `LoomSequenceSampleNodeSettings` |
| `SetVariableNodeSettings` | `LoomSetVariableNodeSettings` |
| `SizeNodeSettings` | `LoomSizeNodeSettings` |
| `SnapToGridNodeSettings` | `LoomSnapToGridNodeSettings` |
| `SortNodeSettings` | `LoomSortNodeSettings` |
| `SpawnMeshesNodeSettings` | `LoomSpawnMeshesNodeSettings` |
| `SpawnNodesNodeSettings` | `LoomSpawnNodesNodeSettings` |
| `SpawnScenesNodeSettings` | `LoomSpawnScenesNodeSettings` |
| `SpawnSplineMeshSettings` | `LoomSpawnSplineMeshSettings` |
| `SplitPointsNodeSettings` | `LoomSplitPointsNodeSettings` |
| `SubgraphNodeSettings` | `LoomSubgraphNodeSettings` |
| `SubstractSettings` | `LoomSubtractSettings` |
| `SurfaceSamplerNodeSettings` | `LoomSurfaceSamplerNodeSettings` |
| `SwitchNodeSettings` | `LoomSwitchNodeSettings` |
| `TableView` | `LoomTableView` |
| `TerrainLayerEntry` | `LoomTerrainLayerEntry` |
| `TransformNodeSettings` | `LoomTransformNodeSettings` |
| `WeightedPointSamplerNodeSettings` | `LoomWeightedPointSamplerNodeSettings` |

171 classes in all. Every other global class already had the `Loom` prefix.

### Removed or renamed symbols

| Symbol | Status | Replacement |
|---|---|---|
| Helper methods inside node scripts that nothing in the addon called: `sample_mesh.gd` (`sampleMeshSurface`, `meshVertexPoints`, `meshFaceCenterPoints`, `distance_to_segment`, `basis_from_normal`), `sample_points.gd` (`uniformDistributedSample1D`, `blue_noise_samples`, `BNSample`), `create_spline.gd` (`removeInstancedNodes`), `expression.gd` (`evaluateAndSaveResult`), `spawn_meshes.gd` (`removeInstancedComponents`, `spawnNode`), `spawn_scenes.gd` (`removeInstancedNodes`), `reduce.gd` (`addSingleValue`, `addReducedValues`), `select_points.gd` (`cmp_by_key`, `uniform_sampling`, `weighted_sampling`, `per_point_seeded_sampling`) | **Removed.** The node scripts were reimplemented; their output is unchanged (checked old against new on each node, and by the golden and seed-zero baselines). Hooks, settings and every method other code calls are unchanged. | A project node that extended one of these scripts and called a removed helper needs its own copy of it. `LoomData.basisFromNormal` replaces `basis_from_normal`; `LoomNodeBase.removeOwnFlowContent` replaces the `removeInstanced…` methods. |
| Every class named `Flow…` (`FlowData`, `FlowNodeBase`, `FlowNodeIO`, `FlowGraphNode3D`, `FlowGraphResource`, `FlowWorld3D`, `FlowNodeRegistry` and the rest), plus `NodeSettings`, `GraphInputParameter`, `TableView`, `SearchAddNodePopup`, `NodeDrawDebug`, and every global settings class without a prefix (`GridNodeSettings`, ...) | **Renamed, no shim.** A shim class would not help: an object created by the addon is the new class, so code typed with the old name would still fail. Saved graphs and scenes are not affected (they refer to scripts by UID and path, which did not change). | The same name with `Loom` in place of `Flow` (`LoomData`, `LoomNodeBase`, `LoomGraphNode3D`, ...); `LoomNodeSettings`, `LoomGraphParameter`, `LoomTableView`, `LoomAddNodePopup`, `LoomNodeDebugDraw`. Settings classes gain the prefix (`LoomGridNodeSettings`; `SubstractSettings` became `LoomSubtractSettings`). The full table and search-and-replace expressions are under [Coming from Godot Flow](#coming-from-godot-flow). Method names (`tagFlowContent`, `getFlowDataTypeFromObject`) and the `flow_owner` meta are unchanged; the project settings moved from `flow_nodes/*` to `pcgodot/*` (next row). |
| Project settings `flow_nodes/node_directories`, `flow_nodes/quality_level`, `flow_nodes/limits/*` | **Renamed.** Values saved under the old names are kept: the addon copies them to the new names when it first reads or registers a setting, and the editor plugin then removes the old names and saves `project.godot` once (`LoomProjectSettings`). | `pcgodot/node_directories`, `pcgodot/quality_level`, `pcgodot/limits/*`. `ProjectSettings.get_setting("flow_nodes/...")` in your own scripts must use the new name. |
| Native classes `GDKdTree`, `GDRTree`, `GDStreamUtils` and the `libflow` library / `flow.gdextension` | **Removed.** The native code was rewritten; the bundled `nanoflann` and `rtree.h` headers are gone. | `LoomAccel.point_index()` (`build`, `nearest`, `nearest_many`), `LoomAccel.box_index()` (`insert`, `query(centers, sizes, return_hit)`, `greedy_insert(centers, sizes, return_rejected)`, which return index arrays directly, not a Dictionary) and `LoomAccel.sort_order(values)`. They use the native `LoomPointIndex` / `LoomBoxIndex` / `LoomSort` (`libpcgodot`) when loaded and GDScript otherwise, with the same results. |
| Committed native binaries and `.gdextension` file | **Removed from the repository.** `scons` builds the library for your platform and writes `bin/pcgodot.gdextension`; the release package ships Windows and Linux (x86_64, arm64), macOS (universal), Android (arm64, x86_64) and Web (with and without threads) builds, and `bin/pcgodot.gdextension` lists only the libraries present. Without a library for the platform the addon runs on the GDScript fallback. | `scons`, or the `release_package` workflow |
| `FlowConnectorRow`, `FlowConnectorOptions` (`connectors_row.*`, `connectors_options.*`), `DataTableContainer` (`visualization/scroll_container.gd`), `visualization/draggable_separator.*` | **Replaced** by new editor widgets built in code (no `.tscn`). | `LoomPortRow` (`in_label`, `out_label`, `port_info`, `is_parameter()`, `node_widget()`), `LoomPortOptions` (`set_expanded`, `expanded_changed`), `LoomTableGrid` (`LoomTableGrid.Cell`), `LoomColumnSplitter` |
| Custom spawners tagging content with `node.set_meta("flow_owner", flowOwnerMeta(ctx))` | **Discouraged.** Still works: the meta value is unchanged, but the component cannot record where the content went, so its next `cleanup()` falls back to the old scan of the owner's or parent's whole subtree. | `LoomNodeBase.tagFlowContent(node, ctx)`: the same meta plus a record on the component, so `cleanup()` only visits the content's spawn parents. Every stock spawner uses it. |
| `grid_size` writing `ctx.variables["__grid_size__cell_size"]` (`LoomGridSizeNodeSettings.CTX_KEY`) | **Deprecated.** Still written, read by nothing. Hierarchy levels come from `LoomCompiledGraph` (`node_levels`, `level_of`, `level_plan`), not from this annotation. | `EvaluationContext.grid_size` / `hierarchy_level`, or the `grid_size` `@data` attribute of `get_execution_bounds`. |
| `GDRTreeGD` (`addons/pcgodot/gdr_tree_gd.gd`), the GDScript AABB-overlap fallback | **Removed** as dead code | `LoomAccel.box_index()` for overlap queries and `LoomAccel.point_index()` for nearest-neighbour queries (see the native classes row above; `GDRTree` and `GDKdTree` no longer exist). They work with or without the native library, so no `ClassDB.class_exists` guard is needed. |
| `LoomData.DataType.Vector3` | **Never existed.** Code that references it fails to parse. | `LoomData.DataType.Vector` (always a 3-component vector; the packed container is `PackedVector3Array`). |
| Template `grid_points` and other project-specific templates | **Never part of the addon.** They came from modified copies in other projects. A graph that uses them fails with "Node template 'X' of node 'N' was not found" (in the editor the node is kept as a "Missing" placeholder). | For `grid_points`, the stock `grid` or `grid_fill_bounds` template. For project templates like these, keep the script in a project node directory (see below) or map the old name to a stock template with `LoomNodeRegistry.template_aliases`. |
| Project-specific templates in the addon's `nodes/` | **Not part of the addon.** Earlier copies contained editor tables naming about 20 project-specific templates (colours, a project add-node category). These tables are removed. | Move project nodes to a project directory listed in `pcgodot/node_directories`, and give each node a `"category"` in its `meta_node`. |
| `MAPGEN_DEBUG_ORDER` env var (evaluation-order print for `assemble_map_plan` / `pcg_map_plan`) | **Removed** from `LoomNodeIO._build_evaluation_state` | None. Log from your own node if you need the order. |
| Category and colour tables keyed by template name (`node.gd` `_get_category_hue`, `flow_editor.gd` `cat_map`, `search_add_node_popup.gd` `_CATEGORY_MAP`) | **Changed.** Colour now comes only from `meta_node.category`. Unknown or missing categories get a hash colour. The template tables stay only as a fallback for the add-node menu. | Set `"category"` in `meta_node`. Stock nodes now all declare one. |

### Changed behaviour

These changes do not break parsing, but a graph that ran before can now produce
different output, or code written against the addon has to change. Rows marked
**Intended output change** change the output of graphs that use the node; the others
are fixes whose new behaviour is what the documentation already described.

| Node / API | Before | Now |
|---|---|---|
| Graph editor: Shift+A, Ctrl+D | Shift+A toggled the Data Inspector; Ctrl+D toggled debug draw and blocked GraphEdit's duplicate | Shift+A opens the add-node popup (as documented); Ctrl+D duplicates the selection |
| Graph editor: undo | Undoing Add Node while another node was selected brought the node back; adding a comment frame (C) recorded no undo step | Both are single, correct undo steps; so are the frame menu's Add/Remove Selected Nodes |
| Graph editor: inputs that take one wire | With auto-regenerate off, a wire drawn since the last run could be kept next to the new one | The newest wire replaces the old one |
| Graph editor: Data Inspector | Opening it re-ran the whole graph; the `#` column was 0 px wide; the selection stayed on the same screen row after sort/filter; sort and filter blocked the editor on large tables | Only the analysed node re-runs; row numbers are visible; the selection follows its data row; large tables sort and filter over several frames |
| Node widget rebuild with several wires on one input | Every other wire stayed on the old slot when the input moved, and two wires swapped order on every rebuild | All wires follow the input and keep their order |
| Viewport debug draw | No bulk, an empty bulk, a null output or missing transforms left the previous cubes and lines on screen; a negative row raised an error | They are cleared; an out-of-range row is ignored |
| Graph loading and clipboard | An unknown node type abandoned the rest of the graph; a graph of only comment frames could not be saved; pasted point-offset lists and colour palettes came back empty | The bad entry is reported and skipped; frame-only graphs save; typed vector and colour arrays survive copy/paste |
| `LoomData` | `@last` after a per-data attribute write failed; filter dropped Resource streams held in untyped Arrays and streams whose storage did not match their declared type; writing non-numbers into a component silently did nothing | All of these work or report a clear error |
| `LoomNodeBase` helpers | `set_output(port > 0)` before port 0 and negative port indices raised script errors or wrapped around; `newStream(Bool, ...)` with a bool generator raised a script error | Clear errors (`set_output`), missing-port answers (negative indices), 0/1 values (`newStream`) |
| `copy` (Linear Copies), `ray_cast`, `filter` | `rotation_quat` was not rotated with the copies; an empty source stream in `ray_cast` reported "not found"; a wrong-length `filter` operand raised a script error | `rotation_quat` rotates with the copies; the empty set passes through; `filter` sets an error naming both lengths |
| `merge` | Streams named `index`, `up`, `front` or `right` came out zero-filled or failed; tags, per-data attributes were dropped; a stream whose container did not match its type raised a script error and emitted nothing | Those streams merge like any other. Output tags are the union of all inputs' tags (first-seen order); per-data attributes are united by key, the first input winning. A mistyped stream sets an error naming it and emits nothing |
| `add_attribute` | Data type `Invalid` raised script errors in the inspector and at run time; a wired constant of the wrong type raised a script error | `Invalid` sets an error asking for a data type and the data type property stays visible. Bool, Int, Int64, Float and Double constants convert (a Float into an Int truncates); anything else sets an error naming both types |
| `select`, `select_multi` | A non-numeric attribute raised a script error (`select_multi`) or silently meant false (`select`); in attribute mode only input A was read | A Vector, Color or other non-supported attribute sets an error naming it and its type. `select` reads the attribute from A, then from B, then falls back to `select_b`, and accepts "on" as true |
| `sort` | Descending order was the ascending order reversed, so equal keys came out in reverse input order | Descending is stable: equal keys keep their input order. NaN values come first when descending |
| `filter_data_by_tag`, `filter_data_by_attribute`, `make_vector`, `tags_mutate` | Tag matching was always case-sensitive; attribute matching saw only stream names; a canonical output name of another type gave an empty Data without an error; `tags_mutate` reported "Input not found" | New `case_sensitive` setting (default on: unchanged). The attribute filter also matches per-data attributes (`name` or `@data.name`) and selectors such as `position.x`. `make_vector` sets an error naming the required type. `tags_mutate` reports "Input not connected" like its subclasses |
| `sample_spline` | Fill with a distance attribute measured every point against the last spline; a crossing at exactly (0,0) was dropped; an empty curve raised a script error; the path's local `transform` was used; two samples gave no segment centre | Each point measures to its own spline; the crossing counts; curves with fewer than two points are skipped (an error only when nothing was produced); a path inside the tree is sampled at its `global_transform` (outside the tree, `transform`); two samples give one centre |
| `sample_points` | A uniform grid with a zero or negative cap on an axis gave zero-filled rows | Any cap of zero or less gives no points |
| `math_op` | An unsupported operation for the operand types set an error but still wrote a zero stream; a numeric constant B was checked against input B's point count; only some one-element operands broadcast | An unsupported operation emits nothing. A constant B is repeated for every point. A one-element A or B of any type broadcasts; two other different lengths set an error naming both |
| `match_and_set` | The weighted draw could land on a zero-weight row and the two modes differed on rounding; any `seed` stream was used whatever its type or length | One shared draw that never returns a zero-weight row. A `seed` stream is used only if it is Int with one value per point (or one value); otherwise it is ignored with a warning. Threaded runs now execute this node one at a time (it logs) |
| `spawn_meshes`, `spawn_scenes` | A null slot in the variant list shifted the weights against the picks; `spawn_meshes` cleared previous content before validating its settings | Null slots are dropped with their weight; a list of only null slots is an error. `spawn_meshes` validates before clearing |
| `expression` | A failing point or an unidentifiable result type still emitted a partly filled stream; any stream shorter than the point count failed the node, used or not | A failing point or result type sets an error and emits nothing. Only streams the expression uses must have one value per point (or one value); unused streams are ignored |
| `reduce`, `grid_fill_bounds`, `point_offsets`, `select_points` | A stream whose length was neither the point count nor 1 raised a script error and emitted nothing | A clear error naming the stream and both lengths; a one-value stream broadcasts everywhere (also in `reduce`). The `reduce` type error now lists Int |
| `distance` | `max_distance` only divided the distance; an unconnected `In` passed through silently | With `max_distance` above 0 the normalised result is capped at 1. An unconnected `In` sets an error (silent in preview). A connected but empty `In` still passes through |
| `grid`, `grid_fill_bounds`, `grid_connect_points` | Negative counts raised engine errors; `include_input_points` off removed only some input points | Negative counts are zero. With the setting off, no cell holding an input point is emitted |
| `partition`, `noise` | `@last` stamped a data attribute literally named `@data.@last`; trace switched the grouping keys; Add onto an Int stream overrode it with a warning | `@last` resolves to the real stream name; trace only prints; Add onto an Int stream keeps it Int, rounded |
| Nearest-point queries (`distance`, `sample_spline`, `copy_attribute` NearestPoint) when two points are exactly equally near | Whichever the k-d tree reached first | The one with the lowest index. Only exact ties change. |
| `sort` on equal values | Order of equal values was unspecified and could differ between platforms | Equal values keep their input order (stable sort). NaN still sorts last. |
| `sample_points` blue-noise sampling | Positions came from the previous `bluenoise256.png` | `bluenoise256.png` is a new texture (generated by `tools/make_assets.py`), so the sampled positions differ. Counts, bounds and the well-spread property are unchanged. |
| `get_loop_key` in a Partitions loop over an Int64 or Double attribute | The key was stored as Int (low 32 bits) or Float | Stored as Int64 or Double. `loop` passes the declared type as the runtime param `iteration_key_type` (`LoopNode.PARAM_KEY_TYPE`); other key types are unchanged |
| `attribute_select` with NaN keys (Min, Max, Median) | The result depended on the input order | NaN keys are ignored when any key is finite; when every key is NaN the first entry is selected |
| `attribute_set_to_point` (attributes mode and `transform_attribute_name` mode) on data that has a `rotation_quat` stream | The old `rotation_quat` stayed and won over the new Euler rotation, so spawners and `getTransformsStream` kept the old orientation | The stream is removed; the Euler `rotation` the node writes carries the orientation |
| `LoomOutputCache.max_entries` below 0 | The first cache miss hung eviction | Behaves like 0: nothing is kept |
| Spawner fed several bulks (two edges into `In`), or inside a `loop` body or a repeated subgraph | Each bulk or iteration cleared the content of the previous one, so only the last stayed | Everything one top-level evaluation spawns stays; the next evaluation replaces it. The evaluation's spawn session (`LoomNodeBase.SPAWN_SESSION_META`) is created by `LoomExecutor` (shared with nested subgraph and loop evaluations) and by the editor dock per evaluation. A custom caller that builds its own context and runs elements directly has no session and keeps the old replace-on-every-run behaviour. |
| Spawned node whose name is already taken under its parent (`LoomSpawnUtil.add_spawned_child`) | Godot's `@<Class>@<N>` auto-name from a process-wide counter. Saved with the scene, such a name could equal a new auto-name in a later session: two siblings with one name, and `get_node(name)` returned the wrong one | The first free `<name>_<k>`, k ≥ 2 (`LoomSpawnUtil.unique_child_name`); pooled nodes are renamed through the same check. Unnamed MultiMeshInstance3Ds keep the auto-name unless a sibling could collide with it. Names change only where they used to collide. Seed-zero baseline entries regenerated for this, names only: `demos/demo_dungeon.tscn`, `graphs/graph_dungeon_stress_test.tres`, `graphs/subgraph_dungeon_upper_level.tres`. |
| Spawn parent changed between generations (`spawn_parent_path` edited, a `spawn_parent_attribute` value moved); `create_target_node` `parent_path` / `node_name` or `groups` edited | Content under a parent the run no longer used, or the previous container, stayed until `cleanup()`; groups removed from `groups` stayed on the reused container | Removed on the next generation: spawners also clear under the parents of their recorded content (`LoomGraphNode3D.recorded_content_parents`, `LoomNodeBase.previousContentParents`); `create_target_node` removes its previous container and the groups it added that are no longer listed. The matching rules are unchanged. |
| `property_overrides` with a `%Unique` path on `spawn_scenes` / `spawn_nodes`, when the spawned instance has no such unique node | Godot fell back to the owner scene, so the override silently wrote into the level's `%Unique` node | The match must lie inside the instance; otherwise the path is reported as unresolved ("Property override path ... does not resolve"). `apply_on_actor` keeps Godot's lookup, because its targets are scene nodes. |
| `LoomWorld3D.generate_cell(level, coord, true)` (forced) after changing the world's `graph`, `seed`, `args`, `params`, `overrides`, `threaded` or `output_cache`; also a cancelled cell queued again | Ran with the values the cell's component got when it was first acquired | Runs with the world's current values (`_configure_component` before every run). Coarser cells that are already generated are still not regenerated: call `cleanup_all()` after such a change if the coarse data must follow. |
| `LoomWorld3D` Runtime mode, finite `generation_radius` covering more than `MAX_RUNTIME_CELLS_PER_LEVEL` (16384) cells around a source | Every cell in range got a record in one tick (a 200 × 200 cell world queued 40 000 records; a huge world never finished) | Only the 127 × 127 cells nearest the source, clamped into the world, per level and per source, with one warning per level naming the constant. An infinite radius still selects the whole world, uncapped. Manual and OnLoad requests are not capped. |
| `grid_size` `cell_size` of 2^31 or more (also `INF`, `NaN`) as a hierarchy level | Wrapped as an int32 level id: the level was lost and its nodes were never generated | Clamped to 2^30 (`LoomWorldGrid.MAX_GRID_SIZE`, in `LoomWorldGrid.snap_grid_size`). Sizes up to 2^30 are unchanged. `LoomGridSizeNodeSettings` itself does not clamp, so the deprecated `ctx.variables` annotation (section 1) can differ above 2^30. |
| Removing a `LoomGraphNode3D` from the tree during `generate_async()` | `_exit_tree()` ran the remaining nodes to completion, spawning into a node that was leaving the tree (the content stayed marked inside the tree), and `generated` was emitted during the removal | The run is suspended and finishes, emitting `generated`, when the component re-enters the tree; a freed component drops it. `generate()`, `generate_async()` and `cleanup()` cancel the suspended run (see *Safety, graph loading and runtime changes*). |
| Editor dock preview of a component's graph | Ignored the component's `seed`, `overrides` and `params` (a component with `seed = 1234` and an override showed different points in the dock than at run time) | Uses them, as `generate()` does (`LoomEditor._sync_owner_evaluation_settings`). A change of any of them re-evaluates every node at the next dock evaluation. Components with seed 0 and no overrides or params preview as before. |
| Editor dock: nodes added from the menu, pasted, or restored by undo / redo (all through `addNodeFromTemplate`) | Started clean: a source node did not run until edited or until a full Regenerate, so after an undo every node with an incoming link ran on empty inputs | Marked dirty, so they run at the next dock evaluation |
| `get_volume_data` (Merged, its default) / `get_spline_data` (`output_mode = Merged`) | Sources joined by a Binary union (1 wherever any source is above 0), so with two or more sources `steepness` / `tube_steepness` had no effect | Joined by maximum density (`LoomSpatial.DENSITY_MINIMUM` on a union, Unreal's union density), so soft sources stay soft when merged. Hard sources are unchanged; the union's `content_hash` changes. |
| `to_point` on a union made only of splines (`get_spline_data` Merged) | Sampled as a volume: a voxel grid around the tubes | Each spline is sampled along its curve and the results are concatenated, as when sampling them one by one. Use `volume_sampler` to voxelise the tubes. |
| `difference` / `union`, Union or Symmetric Difference of a shape with an empty point Data | Returned an empty Data, so an upstream filter that matched nothing erased the shape | Returns the shape (tags and `@data` kept). Intersection with nothing stays empty. |
| `LoomCompositeShape.union_of(shapes, fn)` | Left-deep chain of operands (about 1 000 shapes overflowed GDScript's call depth on every query) | Balanced tree, same leaves in the same order and the same densities. Code that walks `.a` / `.b` of a union of four or more shapes sees a different tree; use `union_leaves()`. |
| `get_surface_data`, HeightmapImage source, `image_cell_size <= 0` | A microscopic, displaced grid without an error | Error "image_cell_size must be greater than zero" and empty surface data. `LoomHeightfieldSurface` used directly still clamps the cell size to 1e-6. |
| `compare_op`, == / != of two integer operands (Int / Int64) | Compared within `tolerance`, so integers up to the tolerance apart were equal; `absi(a - b)` also overflowed for Int64 extremes (`INT64_MAX == -1` was true) | Integers compare exactly, as the tooltip documents. Apart from the Int64 overflow cases, output changes only where the tolerance is 1 or more (the default is 0.0001). A fractional constant B (`"1.5"`) against an Int / Int64 A is now read as a Double instead of being truncated to the integer type. |
| `LoomNodeIO._coerce_input_data` (graph inputs from `args`, `generate(inputs)`, subgraph or loop feeds) | Raw Vector2 / Vector4 / Quaternion / Transform3D values were rejected with a warning and the parameter default was used | Wrapped as Vector2 / Vector4 / Quaternion / Transform streams (a Vector2i as Vector2). A raw int for an Int64 parameter, a float for a Double one and a Vector4 for a Quaternion one take the parameter's type. An int for a Float parameter still arrives as Int. |
| `LoomNodeBase.getFlowDataTypeFromObject` / `getFlowDataTypeFromGdScriptType` | Vector2, Vector4, Quaternion and Transform3D mapped to Invalid | Mapped to Vector2 (also Vector2i), Vector4, Quaternion, Transform. `scan_nodes` and `get_property_from_object_path` use the new `getLegacyFlowDataTypeFromObject`, so their output is unchanged. |
| Exposed node settings of type Vector2 / Vector4 / Quaternion / Transform3D | Untyped parameter ports (default cyan), so any output could be wired in | Typed ports with the type's colour and slot type. A wire drawn by hand follows the dock's existing rule (`LoomEditor.canConnect`): two typed ports must have the same type, and untyped flow outputs connect to anything. So a graph `input` of another type (say Vector) can no longer be wired into a Vector2 setting port by hand. Saved links still load (loading does not go through `canConnect`). |
| `LoomEditor.canConnect` (wires drawn by hand) | Two typed ports connected only when their slot types were equal | Int64 also connects with Int and Double with Float (`LoomEditor.connection_type_family`); everything else is unchanged. |
| `LoomGraphParameter` of type Color or Quaternion | No constant; the default value was `null` | `cte_color` (white) / `cte_quaternion` (identity). New constants `cte_vector2`, `cte_vector4`, `cte_transform`, `cte_int64`, `cte_double`; `LoomGraphParameter.value_property_name(type)` maps a type to its constant. Defaults are not written to `.tres` files, so existing graphs load unchanged. |
| Component `args` for an Int64 / Double parameter | An int / float value was treated as the wrong type: ignored by the editor preview and reset to the default by "Refresh Inputs" | Accepted (`LoomNodeBase.valueMatchesFlowDataType`). |
| Data inspector filter | Searched Bool, Int, Float, Vector, String, Resource and Node columns only, each with its own formatting | Searches the displayed text of every column (all types, vector components included); a Float shown as "0.123" matches "0.123" but not "0.1234". Columns come from `LoomDataTableModel`: one per component for vectors, colours, quaternions and transforms. |
| Data inspector sorting | Empty Resource / Node cells sorted as empty strings (first when ascending) | Numeric columns sort numerically; empty cells sort last in both directions. |
| `LoomNodeWidget` ports | Rebuilt only when the node itself called `initFromScript` from `onPropChanged`; a link into an input that a mode setting removed raised a script error and stayed on the port index | Rebuilt whenever the element's port layout changes; links into removed inputs (and out of removed outputs) are dropped, and the graph is marked for saving. Undoing the setting change does not restore a dropped link. |
| `LoomNodeDebugDraw` | Shape-only Data printed "setupDebugDraw failed - out_data" and drew nothing | Draws the shape as lines (plus per-point bounds boxes in EXTENDS mode), with caps on the segment count (`LoomDebugShapes`). |
| `difference`, `intersection`, `union` (point inputs carrying `bounds_min` / `bounds_max`) | The RTree broadphase used boxes half the size of the point bounds on every axis | **Intended output change.** Full point bounds. Points with bounds streams (surface sampler output, `bounds_modifier`, `bounds_from_mesh`) are now cut, intersected and merged with their real boxes; size-only points are unchanged. The `LoomWorld3D` demo (`graph_hierarchical.tres`) clears rocks up to 2.6 m from trees instead of 1.3 m. No golden or seed-zero hash changed. |
| `points_from_imported_scene`, `load_alembic_file` | Every mesh point used an identity transform: the engine logged `!is_inside_tree()` for `global_transform`, so the MeshInstance3D's own transform and its parents' (the root's included) were ignored | **Intended output change.** Positions, rotations and sizes use the mesh's transform accumulated from the instance root, as `global_transform` gives once the instance is added under an identity parent (`top_level` and plain-`Node` parents follow Node3D's rules). Scenes with offset, rotated or scaled meshes now give different points. No demo graph uses either template. |
| `bounds_from_mesh` execution traits | Pure through `meta_node` (threaded, cached), contradicting its traits row | Main thread, not cacheable (matches its row), because `PrimitiveMesh.get_aabb()` can run a lazy update. Output is unchanged. |
| `LoomNodeTraits.resolve` | A `meta_node` flag that contradicted the traits table row was applied silently | Still applied, with one `push_warning` per template (`LoomNodeTraits.override_warnings()` lists them). No stock template warns. |
| Threaded mode (`LoomGraphNode3D.threaded`) | Every ready threadable element of a wave ran in the concurrent pool batch | Elements in `LoomNodeTraits.LOGGING_TEMPLATES`, or with `meta_node["logs"] = true`, run one at a time on the calling thread before the batch. The table lists `relax`, `snap_to_grid`, `point_filter_range`, `mutate_seed`, `boolean`, `filter` and `partition`, and also `merge`, `attribute_rename`, `noise`, `copy`, `branch`, `compose_vector`, `merge_attributes`, `assets`, `create_surface_from_polygon` and `data_table_row_to_attribute_set`, whose own scripts call `push_warning` / `push_error` on ordinary inputs. Output and error order are unchanged. |
| `spawn_spline_mesh` with composite spline data | A union composite (`get_spline_data` Merged) was rejected: nothing spawned, or the "no spline shape" error | Every spline part is spawned whole (union and intersection: both operands; difference: the first operand), depth first in merge order. |
| `LoomGraphNode3D.cleanup()` | Searched the owner's or parent's whole subtree for content outside the component | Searches its own subtree (unchanged rules) and the direct children of the parents of the content it recorded through `LoomNodeBase.tagFlowContent`. A third-party spawner that stamps `flowOwnerMeta(ctx)` itself makes that component fall back to the old scan once. Content stamped by hand with `{component: id}` outside the subtree, without either call, is no longer found. |
| `dungeon_connect_rooms`, input with two or more rows and no `position` stream | SCRIPT ERROR, no output, nothing in `last_errors` | Error "Input must provide a position stream", no output. Fewer than two rows still give an empty output without an error. |
| `pcgodot/quality_level` project setting | Registered when a Runtime Quality node was first instantiated | Also registered by the plugin when it is enabled and when it enters the tree (`plugin.gd` `register_project_settings()`), so it shows in Project Settings before any quality node exists. |
| `EvaluationContext` | — | Gains `bounds`, `has_bounds`, `grid_size`, `cell_coord` and `hierarchy_level` (zero or false outside `LoomWorld3D` generation). Nested subgraph and loop evaluations copy them. |
| `LoomExecutor` | — | Gains `capture_nodes` / `captured` (additive): the generated bulks of the named nodes are kept before `finalize()` releases the elements. |
| `LoomGraphNode3D.is_generating()` | True during `generate()` and while a `generate_async()` run is unfinished | Also true while a cell run started by `begin_cell()` is unfinished; `cleanup()`, `generate()` and `generate_async()` cancel such a run. Unchanged for components that never generate cells. |
| `difference` / `intersection` / `union`, points with a shape | Each point was tested at its centre (earlier development builds) | **Intended output change.** New setting `overlap_mode`, default `BoundsBox`: each point is tested with its bounds box, so points near a shape's edge, or large points, are now removed or attenuated where the centre test kept them. Point-versus-point and shape-versus-shape are unchanged. Set `overlap_mode = PointCenter` for the previous result (byte-identical, tested against a frozen copy of the earlier script). |
| `LoomHeightfieldSurface` | — | NaN heights are holes: projection and density miss around them, and the bounds ignore them. Grids without NaN are unchanged. |
| `LoomSpatial` | — | New virtuals `box_overlap(min, max)` and `get_layers()`. A third-party shape inherits the sample-set `box_overlap` and no layers; override `box_overlap` for an exact overlap. |
| `sample_terrain_layers` in `LoomNodeBase.SCENE_DEPENDENT_TEMPLATES` | Scene independent | Listed, because its TerrainAdapter mode reads the scene: a subgraph or loop body containing it re-runs after scene edits (conservative). Its own fingerprint stays scene independent in Textures mode. Output is unchanged. |
| `loop` body evaluations | Ran with no loop runtime params | Every iteration, Points mode included, gets the runtime params `iteration_index`, `iteration_count` and `iteration_key`. A binding or node in a loop body that reads a runtime param of one of those names now sees the iteration value instead of falling back to the saved value or the graph-input default. Graphs that do not use those names produce identical output. |
| `get_loop_index` execution traits | Pure (threadable, cacheable) | Main thread, not cacheable: the new `LoopIteration` source reads `ctx.runtime_params`, which the output-cache key does not include. Output is unchanged; it is only no longer cached or run on a worker thread. |
| `LoopNode.iteration_seed(seed, index : int)` | Index only | `iteration_seed(seed, key)` takes any iteration key (`derive_seed(seed, key_seed(key))`, 0 when the graph seed is 0). The value for an int index is unchanged. |
| `loop` / `subgraph` titles | Graph name only | A non-default mode adds a suffix (`Loop (body) [Partitions, Collection]`, `Subgraph (g) [@attr]`). Default settings keep the old title, including in error messages. |
| `subgraph` pins with `graph_attribute` set | — | An extra `Graph` input pin is appended after the graph's input pins. Existing pin indices are unchanged. |
| `LoomNodeBase` base class | `extends GraphNode` (a Control); node instances had to be `free()`d | `extends RefCounted`: the node script is a runtime element, and the editor shows it through a separate `LoomNodeWidget` (a `GraphNode`). Calling `free()` on an element is an error; drop the reference. Code that created node scripts by hand and freed them (tests, tools) must stop calling `free()`. Node scripts that only implement settings and `execute()` need no change. |
| `GraphNode`/`Control` API on node scripts (`title`, `size`, `set_slot_*`, `add_child`, `tooltip_text`, `modulate`, `queue_redraw`, `_draw_port`, `_gui_input`, ...) | Available, because the node was the widget | Not available on the element. Move the code into the optional hooks `widget_init`, `widget_ready`, `widget_gui_input`, `widget_exit_tree`, `widget_refresh`, `widget_draw` or `widget_script`, which receive the `LoomNodeWidget` (documented at the top of `node.gd`). `getEditor()`, `initFromScript()`, `setupDrawDebug()`, `redrawUI()`, `setActivity()` and `setExecTime()` still exist; they forward to a bound widget and do nothing at runtime. |
| Editor `ctx.gedit_nodes_by_name` | Node name to the editor's `GraphNode` | Node name to the runtime element (`LoomEditor.get_element_map()`). `LoomEditor.gedit_nodes_by_name` still maps names to widgets. |
| Editor preview of a node saved without `random_seed` | Previewed with the settings class default seed | Previews with the same stabilized seed the runtime uses (`LoomNodeIO._stabilize_missing_seed`, now also applied when loading and pasting in the editor); saving from the dock writes it into the graph. Runtime output is unchanged. |
| Runtime debug draw of evaluator-built nodes | A runtime evaluation created a `LoomNodeDebugDraw` per node and leaked MultiMesh RIDs ("setupDebugDraw failed - no 3D scene scenario") | Runtime elements have no widget, so there is no runtime debug draw and no RID leak. The editor's debug draw is unchanged. A graph saved with `disabled = true` no longer raises the `draw_debug` script error at runtime. |
| `LoomGraphResource` | — | Gains a runtime-only member `_flow_compiled` (not exported, never saved) that holds the parsed `LoomCompiledGraph`. Graph data is migrated (`LoomGraphMigrations.migrate`) when the graph is compiled, once per change of `graph.data`, instead of on every evaluation. |
| `LoomData.Data.shape` | Untyped placeholder, always null in stock code | Typed `LoomSpatial`; assigning any other object is a script error. Setting a shape also sets `kind` to `shape.get_kind()` (setting it to null leaves `kind` alone). `copy_meta_from` copies the shape and `content_hash` includes it. To add a shape type, extend `LoomSpatial` (override `get_kind`, `get_bounds`, `sample_density`, `content_hash`, ...). |
| `filter_data_by_type`, `target_type` | Three values: PointData 0, SplineData 1, AttributeSet 2, classified by `Data.kind` or, when it is unset, by stream heuristics | SurfaceData 3, VolumeData 4 and SpatialData 5 are appended; saved values 0..2 keep their meaning. A Data carrying a shape is classified by that shape. No output change for point and attribute-set data. |
| `difference` (and `intersection`, `union`) inspector | `density_function` shown only for the operations that used it | Shown for every operation, because Intersection, Union and Symmetric Difference use it with spatial inputs. Point-only behaviour is unchanged. |
| `Data.registerStream`, container that does not match the declared type | Registered silently, producing a mistyped stream (for example a `PackedFloat32Array` declared Int) | When either side is an extended type (Vector2, Vector4, Transform, Int64, Double, including a `PackedFloat64Array` declared Float), **refused**: `push_error`, the error string is returned, nothing is registered. Between historical types, still registered, but with a warning. A later round may refuse these too. |
| `Data.registerStream` / `findStream` with a `$`-prefixed name | `"$Density"` was an ordinary stream name: registering it created a stream literally called `$Density`, and reading it found only that stream | `$Position`, `$Rotation`, `$Scale`, `$Density`, `$Seed`, `$BoundsMin`, `$BoundsMax`, `$Steepness`, `$Color` and `$Index` (any case) address the canonical streams (`$Scale` is `size`), unless a stream with that literal name already exists. Writing `$Density` now writes `density`. |
| `Data._inferContainerType` for `PackedVector2Array`, `PackedInt64Array`, `PackedFloat64Array`, `Array[Transform3D]` | Invalid: `registerStream` without a type returned "Invalid container type" | Inferred as Vector2, Int64, Double and Transform. `PackedVector4Array` still infers Quaternion; register a Vector4 stream with an explicit type. |
| `Data.scalar` / `set_data_attr` with a `Vector2` or `Transform3D` value | Warned "unsupported value type" and stored nothing | Stored as Vector2 / Transform |
| Component selectors on Vector2, Vector4 and Quaternion streams (`uv.x`, `q.w`) | `push_error` and null | Read and write the component as a Float stream. `position.w` on a Vector stream returns null without logging an error when read through `first`/`value_at`/`container`; `findStream` still logs it. |
| `filteredStream` with an unknown `data_type` | Returned null silently | Returns null with `push_error` |
| `filter`, two integer operands (Int / Int64 streams) | Compared as floats | Compared as integers, so Int64 values above 2^53 compare exactly. **No output change** for Int (32-bit) streams. Int64 and Double streams are now accepted as numeric. |
| `expression`, `$Name` that matches no stream exactly or case-insensitively | Left bare, usually a parse error | Resolved through the selector aliases (`$Scale` to `size`, `$BoundsMin` to `bounds_min`, ...) when that stream is bound. Vector2, Vector4, Quaternion and Transform3D results register with their own type; they used to fail with "Failed to identify type of expression result". A numeric result written into an existing Int64/Double stream keeps that type. |
| `decompose_vector` with a Vector2, Vector4, Quaternion or Color input | Error "is not a Vector3" | Writes per-component Float streams (x, y, and also z, w for 4-component inputs) |
| Data inspector table, columns of Color, Quaternion or the new types | Reused the previous column's formatter, which printed wrong values or raised a script error | Shown with a generic `str()` formatter (`visualization/table_view.gd`) |
| `sample_spline`, `node` input | Every entry was used as a `Path3D`: a null, freed, non-`Path3D` or curve-less entry stopped the node with a script error. A missing or wrongly typed `node` stream reported "Input are not splines" | Entries that are not a live `Path3D` with a `Curve3D` are skipped with one warning ("skipped N 'node' entries ..."); the remaining paths are sampled as before. A typed empty `node` stream (e.g. a road with no bridges) emits an empty Data with the common, `density` and `seed` streams and no error or warning. The error text is now "Input has no 'node' stream" or "'node' stream must be NodePath/Node typed (got <type>)"; update anything that matches the old message. |
| `match_and_set`, empty `In` | The empty set went through the matching path: an `In` without the `match_attr` stream (or an `Attributes` table without `match_attr`/`weight_attr`) set an error and produced no output | An empty `In` returns `In` plus a typed, zero-length stream for every `Attributes` column, without checking `match_attr`/`weight_attr`, so downstream expressions can still name the table's columns. Non-empty inputs are unchanged. |
| `$param` bindings and overrides naming a Dictionary entry | A binding named `"args/<key>"` (or, on an Expression node, a bare `args` key such as `"theme"`) logged "binds unknown setting" and was ignored; an override key `"node/args/<key>"` logged "matched no node setting" | These now write that entry of the Dictionary setting (`"<dict_property>/<key>"`, see *Overrides and bindings* in COMING_FROM_UNREAL_PCG.md), coerced to the entry's type. A graph that already carried such a binding or override starts applying it. Other names are unchanged. |
| `Data.registerStream`, canonical attribute with the wrong type (`position`, `rotation`, `size`, `normal`, `bounds_min`, `bounds_max` must be Vector; `rotation_quat` Quaternion; `density`, `steepness` Float; `seed` Int) | Overwrote the stream with a "Stream name conflict" warning, so a Float `rotation` replaced the Euler stream and broke orientation downstream | **Refused**: `push_error`, returns the error string, the existing stream is kept (`LoomData.CANONICAL_ATTRIBUTE_TYPES`). `Data.scalar` and runtime graph inputs named like a canonical attribute take its numeric type (`{"density": 1}` registers Float); the output node and the graph-input feed skip a port-name alias that would mistype a canonical attribute. Well-typed graphs are unaffected (golden and seed-0 baselines unchanged). No legacy flag: write the value to another attribute name. |
| Owner-less evaluation from `@tool` scripts in the editor (`require_input`, `reportMissingOwner`, 17 nodes that tested `ctx.owner == null and Engine.is_editor_hint()`) | Treated as an editor preview: missing inputs and the missing owner were silent and the node emitted empty Data | Only the editor dock's context sets `EvaluationContext.preview`; `LoomNodeBase.is_ownerless_preview(ctx)` (preview and no owner) is the silent case. Any other owner-less evaluation, `@tool` or not, reports the documented errors (`"<Input> not connected"`, `"<Node> needs an owner node; ..."`). The editor dock behaves as before. |
| `$param` bindings whose parameter is absent from the inputs, `runtime_params` and `variables` | Kept the saved setting value | Takes the default of the graph's own declared input of that name (`graph.in_params`), when there is one; otherwise still keeps the saved value. Only graphs that bind to a declared input change. |
| `match_and_set`, points **without** a `seed` stream | Each pick drew from the node-global RNG in point order, so adding, removing or reordering points reshuffled every later pick | Each point's pick is seeded with `LoomData.resolve_seed(null, positions, i, effective_seed())` (position hash, then index), like `transform` and `attribute_noise`. Points **with** a `seed` stream are unchanged. The stock demos feed a `seed` stream, so the baselines did not change. Set `legacy_global_rng = true` on the node for the old draw order. |
| `sample_mesh`, `normal` stream (surface samples and face centres) | Triangle normals were `(b - a) x (c - a)`, which points **into** the surface for Godot's clockwise front faces | Normals are `(c - a) x (b - a)` and point outward. The `normal` stream flips sign, and so does anything computed from it (`normal_to_density`, `build_rotation_from_up` fed the normal, ...). Hard-edge detection compares angles between normals, so it is unaffected. Golden and seed-0 baselines were regenerated for the mesh-sampling graphs. No legacy flag. |
| `match_and_set`, key matching | A value matched a key only when their strings were equal: `3` (Int) never matched a `"3.0"` key, and the point kept zero-filled attributes | After the exact string match fails, a numeric value (int, float, or a string that parses as one) matches the first numerically equal key (`is_equal_approx`). Bools are not numbers. Points whose keys differed only in formatting now get attributes. |
| `expression`, numeric result written into an existing Bool/Int/Float stream of another numeric type | The stream was re-registered with the result's type (a "Stream name conflict" warning), e.g. a bool comparison turned `density` into a Bool stream | The result is converted into the existing stream's type (`true` into a Float stream is `1.0`). Other combinations keep the result's own type as before. |
| `merge`, bulks with different column sets | New streams were registered while appending, which raised the stream-length warning | All new streams of a bulk are registered first, then values appended. **No output change**: same streams, order and values, without the warning. |
| `copy` (SourceToTargets) `attribute_inheritance`; `sample_points` `inherit_attributes` | Output carried the source attributes only; samples carried no parent attributes | New settings. The defaults (`SourceOnly`, `false`) keep the previous output; `SourceFirst` / `TargetFirst` / `TargetOnly` and `inherit_attributes = true` opt in. |
| `scan_nodes` | Returned every matching scene node, including nodes another flow component had spawned (their auto-generated names made the result non-deterministic at runtime) | Skips nodes carrying `flow_owner` meta (generated content), as its scene fingerprint already did. The editor removed generated content before each regen, so editor output is unchanged; runtime scans that ran after another component generated change. |
| Disabled node in a graph evaluated at runtime | `refreshFromSettings` raised "Nonexistent function 'cleanup_multimesh_direct' in base 'Nil'" (evaluator-built nodes have no `draw_debug`); the node still passed its input through | No script error. **No output change.** |
| Graph seed (`LoomGraphNode3D.seed`, `LoomNodeIO.evaluate(..., seed)`) | Did not exist; every node used its own `random_seed` | With `seed != 0`, every random node seeds from `LoomNodeBase.derive_seed(seed, random_seed)` = `hash([seed, random_seed]) & 0x7fffffff`; subgraphs inherit the seed and loop iteration `i` runs with `derive_seed(seed, i)`. With `seed == 0` output is identical to before (`tests/runtime/seed_zero_backcompat_test.gd`). |
| Links into a node's **parameter** ports (exposed settings) at runtime | `evaluate_graph` did not restore `args_port`, and assigning the link to `node.inputs[to_port]` past the flow inputs failed with an out-of-bounds error, so that node did not run and the wired value was never used | The wired port is restored and `node.inputs` grows; the node runs and the wired value beats overrides, bindings and the saved value, as in the editor. Graphs with such links now produce output. |
| `distance`, **unwired** Input B (`get_input(1) == null`) | Some modified copies of the addon treated it as an empty target set and passed the points through with every distance at 1.0 ("infinitely far"). | **Error**: `"Input B not connected"`. In the editor preview with no owner, the output is empty. A connected but **empty** B still takes the far-fill path (every distance 1.0). |
| `attribute_filter_range`, numeric mode, String attribute with a value that does not parse as a float | The node aborted with an error, and neither output was produced. | That point goes to **Outside**. The other points are still filtered. Non-numeric stream types (Resource, NodePath, ...) still error. |
| Default node seed | `randi()` per node | Fixed `12345`. Graphs are deterministic by default, as in UE. |
| Per-point randomness (`transform`, `attribute_noise`, `attribute_random`, `select_points`, `mutate_seed`) | Came from one node-global RNG in point-index order | Uses a per-point seed from `$Seed`, then the position hash, then the index. Results no longer shift when point order or count changes, but they differ from the old output. |
| Size→bounds generators (`sample_spline`, `sample_points`, `split_splines`, `subdivide_segment`, `create_surface_from_*`) | Wrote the sampling extent into `size`, which spawners apply as scale | Write **unit scale** and put the extent in `bounds_min`/`bounds_max`. Set `legacy_scale_from_extent = true` on the generator to get the old output byte for byte: extent in `size` and **no** `bounds_min`/`bounds_max` streams. Earlier development builds still wrote the bounds with the flag on, which `point_offsets` copied and `difference` consumed; that is fixed. |
| Spawned-node `flow_owner` meta (`spawn_meshes`, `spawn_nodes`, `spawn_scenes`, `create_spline`, ...) | A `String`: the spawning node's name | A `Dictionary` `{ "component": <LoomGraphNode3D instance id>, "node": <node name> }`, so two components that use the same graph do not clean up each other's output. Cleanup still accepts the legacy String form, so scenes saved before this change clean up. Code that **reads** the meta and compares it to a String has to handle both shapes. |
| `EvaluationContext.eval_id` | Some projects used it to pass a seed into nodes | An evaluation counter only, never a seed. Pass the seed as `LoomGraphNode3D.seed` or `LoomNodeIO.evaluate(..., seed)`. With `seed == 0`, output is identical to before. |
| `runtime_params` across nested evaluations (`subgraph`, `loop`) | The child context got the parent's params plus `__eval_depth` (the nesting depth), and nothing flowed back | After a nested evaluation, its `runtime_params` are copied back into the parent context, except the local keys (`__eval_depth`, `seed`, `debug_enabled`, `flow_analyze_node`, `flow_suppress_*`) and the keys passed to that invocation. A param set inside a subgraph is visible to the parent's later nodes; never reuse one params Dictionary for two evaluations. |
| `output` (single port), alias stream under the port name | Registered the main stream's container with the port's **declared** `data_type`, so a Float stream behind a Vector-typed port became a mistyped stream that crashed type-strict readers such as `filteredStream` | Registered with the main stream's actual type. No change where the two agree. |
| `Data.registerStream(name, container, data_type)` | The type of a packed container was always inferred from the container; the `data_type` argument was ignored (a `PackedFloat32Array` declared Int stayed Float) | The declared type is used; inference only happens when `data_type` is `Invalid`. Callers that declared a type other than their container's now get that type. |
| `noise`, `noise_type` ValueCubic / SimplexSmooth | ValueCubic produced FastNoiseLite `TYPE_VALUE` and SimplexSmooth produced `TYPE_SIMPLEX` | ValueCubic uses `TYPE_VALUE_CUBIC` and SimplexSmooth `TYPE_SIMPLEX_SMOOTH`, as named. Graphs using these two types get different noise. No legacy flag. |
| `build_rotation_from_up`, reference axis | The secondary axis passed to `basisFromNormal` was `Vector3.UP`, or `Vector3.RIGHT` when `abs(up.dot(UP)) >= 0.99` | Always `Vector3.UP`; `basisFromNormal` itself switches axis only when `abs(n.dot(UP)) > 0.999`. Up vectors between about 2.6° and 8.1° from vertical now build their yaw from UP instead of RIGHT. The node also reads a broadcast (length-1) up-vector attribute and errors on a non-Vector or wrongly sized one instead of crashing. |
| Execution roots, `subgraph` nodes | Every `subgraph` node (`is_final`) was an execution root, so it always ran, and roots were visited in node order | A subgraph that has wired inputs **and** downstream links runs only when a root (output, debug/inspect node, other final node) depends on it. A subgraph with no inputs, or with no consumers, is still a root. A subgraph whose consumers reach no output no longer runs (its spawns disappear), and execution order can change. |

### Graph format

| Change | Effect |
|---|---|
| `grid_fill_bounds` gains `world_anchored` (default `false`), appended after `max_points` | Missing key loads as `false`, today's output. Appended, so exposed-parameter port indices of saved graphs do not move. |
| `difference` / `intersection` / `union` gain `overlap_mode` (`PointCenter` 0, `BoundsBox` 1; default `BoundsBox`) | A graph saved without the key loads with `BoundsBox`, the new default (see section 2). Save `overlap_mode = PointCenter` to keep the centre test. |
| `get_surface_data` `source` gains `Terrain = 2`, plus `terrain_node_path`, `terrain_bounds`, `terrain_max_resolution`, `terrain_layer_names`, `terrain_splat_layers`; `surface_sampler` gains `write_terrain_layers` (on) and `terrain_layer_prefix`; `sample_terrain_layers` gains `layer_source` (`Textures` 0, default) and its terrain settings | Saved `source` values 0 and 1 keep their meaning; missing keys load as defaults that keep today's output (surfaces without layers write no layer streams). |
| `loop`, `subgraph` and `get_loop_index` settings gain `iteration_mode`, `partition_attribute`, `chunk_size`, `key_attribute`, `output_mode`, `graph_attribute`, `on_graph_error` (loop); `graph_attribute` (subgraph); `source` (get_loop_index) | Settings saved from the editor now include the new keys. Missing keys load as the defaults, which are today's behaviour. They were appended after the existing settings, so exposed-parameter port indices of saved graphs do not move. |
| `LoomGraphResource.data["version"]` is now `2` (was `1`; data without the key counts as `1`) | `LoomGraphMigrations.migrate` upgrades old data when the editor loads it, at runtime (in memory only) and on paste. Loading a version-1 graph in the editor marks it dirty, and the next save writes version 2. An older addon ignores the version and still loads version-2 data, because version 2 changed no settings keys. |
| Project node directories come from the project setting `pcgodot/node_directories` | `LoomNodeRegistry.register_node_directory` still works. The setting removes the need to call it before every evaluation and editor load. |

---

## Policy

1. **One release of soft deprecation, then removal.** A release is a bump of
   `version` in `plugin.cfg`. Whatever is renamed or removed keeps working for one
   release through a shim that calls `push_warning` once per process and names the
   replacement. The following release removes the shim. Every deprecation is listed
   on this page when it lands, with the release that will remove it.
2. **Renamed templates** get an entry in `LoomNodeRegistry.STOCK_TEMPLATE_ALIASES`
   (`"old_template": "new_template"`). `LoomNodeRegistry.get_node_script_path` and
   `LoomGraphMigrations.migrate` resolve the alias when the old script no longer
   exists, and warn once per old name. Re-saving the graph writes the new name.
   Projects can add their own aliases at startup:

   ```gdscript
   LoomNodeRegistry.template_aliases["my_old_points"] = "grid"
   ```

   An alias never replaces a template that still has a script, so a project that
   keeps its own copy of an old node keeps using it.
3. **Renamed or reinterpreted node settings** get a `LoomGraphMigrations` entry and a
   `CURRENT_VERSION` bump. Graphs are upgraded on load, so no setting value is
   silently dropped. See "How to add a migration" in the
   [developer notes](DEVELOPMENT.md#graph-format-versions-and-migrations).
4. **Semantic changes** (same inputs, different output) are listed in section 2 with
   the old and new behaviour. Where it is cheap, they ship with an opt-in setting
   that restores the old behaviour (as `legacy_scale_from_extent` does).
5. **Project-specific code never goes into shared addon files.** Category, colour and
   search terms come from `meta_node`. Project nodes live in project directories.
