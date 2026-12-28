# Working on PCGODOT

Notes for people changing the addon itself. To use the addon in a game, see the
[addon README](../demo/addons/pcgodot/README.md); to write nodes for your own
project, see [CUSTOM_NODES.md](CUSTOM_NODES.md).

The repository's Godot project is `demo/`; the addon is `demo/addons/pcgodot/`. The
addon ships 167 node templates (`nodes/*.gd` without the `*_settings.gd` resources);
[nodes_reference.md](../demo/addons/pcgodot/doc/nodes_reference.md) lists them and
`node_templates.csv` at the repository root is the template/title index.

## Architecture

| Directory / file | Role |
|---|---|
| `node.gd` (`LoomNodeBase`) | Runtime element, a `RefCounted`. Every node script extends it. Fresh elements are created for every run; never `free()` one. The optional UI hooks (`widget_init`, `widget_ready`, `widget_gui_input`, `widget_exit_tree`, `widget_refresh`, `widget_draw`, `widget_script`) are documented at the top of the file. |
| `loom_style.gd` (`LoomStyle`) | The graph editor's look in one place: canvas and grid, node cards and category header colours, ring ports, comment frames and panel chrome. Change colours or shapes here, not in the widgets. |
| `executor/flow_node_widget.gd` (`LoomNodeWidget`) | The editor's `GraphNode` for one element: ports, theming, tooltips, error text, debug draw, exec-time badge. It forwards the members the editor uses (`settings`, `deps`, `dirty`, `generated_bulks`, ...) to its element. |
| `executor/flow_compiled_graph.gd` (`LoomCompiledGraph`) | `for_graph(graph)` parses a `LoomGraphResource` once and keeps the result on the graph (`_flow_compiled`) until `graph.data` or the node registry changes. |
| `executor/flow_executor.gd` (`LoomExecutor`) | The only executor: `SYNCHRONOUS`, `TIME_SLICED` (`step(budget_ms)`) and `THREADED` modes, plus the `node_filter` and `preseeded` hooks. `LoomNodeIO.evaluate_graph`, `begin_evaluation` and `evaluate_graph_snapshot` wrap it; the editor dock runs single nodes through `LoomExecutor.execute_element`. |
| `executor/flow_node_traits.gd` (`LoomNodeTraits`) | `[main_thread, cacheable]` per stock template. `meta_node["pure"]` and `meta_node["main_thread"]` override the table; unknown templates are main-thread and not cacheable. `tests/executor/flow_node_traits_test.gd` fails when a stock template has no row. |
| `executor/flow_output_cache.gd` (`LoomOutputCache`) | Process-wide LRU cache of pure-node outputs (`max_entries`, `clear()`, `hits`, `misses`). |
| `accel/` (`LoomAccel`) | Nearest-point and box-overlap indexes and sort orders: the native `LoomPointIndex` / `LoomBoxIndex` / `LoomSort` when the library is loaded, the GDScript implementations otherwise, with the same results. |
| `native/src/` | The C++ of the optional native library (built with `scons`, see below). |
| `spatial/` | `LoomSpatial` and the shapes carried on `LoomData.Data.shape` (splines, surfaces, volumes, composites), `LoomSurfaceLayers` (paint-layer weights on a surface), plus `LoomSpatialSources` for the Get * Data nodes. |
| `terrain/` | `LoomTerrainAdapter` and its adapters: `HeightMapShape3D`, heightmap `Image` (with `LoomTerrainSplatLayer` splat images), `MeshInstance3D`, and Terrain3D / HTerrain by duck typing. The two plugin adapters call only methods they check with `has_method`, and are tested against fakes (`tests/terrain/support/fake_terrain_plugins.gd`); they were also checked once against the real plugins (Terrain3D v1.0.2, HTerrain 1.8.1, Godot 4.7.1, Windows). |
| `editor/loom_graph_validator.gd` (`LoomGraphValidator`) | The checks behind the dock's **Validate** button, without any UI: `validate(graph)` returns `{ kind, node, message }` per problem. `editor/loom_editor_validation.gd` lists them and jumps to the node. A stock input that a node works without is declared `"optional": true` (or through `is_input_required`); `tests/editor/graph_validator_test.gd` compares the declarations with what the nodes do. |
| `world/` | Hierarchical and runtime generation: `LoomWorld3D` (cells, scheduler, pool, manual API), `LoomGenerationSource`, `LoomWorldGrid` (cell math, half-open ownership), `LoomWorldCell` (one cell to evaluate) and `LoomCellRun` (a time-sliced cell run). Levels are computed by `LoomCompiledGraph` (`node_levels`, `level_plan`). |
| `visualization/` | The Data Inspector's `LoomTableView`, its pure model `LoomDataTableModel` (columns, cell text, sort keys, filter for every type, shape summaries), and `LoomDebugShapes`, the pure line builder behind the viewport debug draw of shapes and point bounds. |
| `spawn/` | `LoomMeshSpawnEntry`, `LoomSpawnUtil`, `LoomSpawnPool`, `LoomSplineBend`, `LoomInstancedCollision3D`. |
| `attributes/` | `LoomAttributeOps`, shared by the attribute-type nodes (kept outside `nodes/` so the editor does not list it as a template). |

**Threading and caching** are options on `LoomGraphNode3D` (`threaded`, `output_cache`),
both off by default. `LoomNodeIO.make_context` turns them into the context metas
`LoomExecutor.THREADED_META` and `LoomExecutor.OUTPUT_CACHE_META`, which nested subgraph
and loop evaluations inherit. In threaded mode, main-thread elements run on the calling
thread in sequential order and never overlap pool tasks; errors are buffered per
element and appended in sequential order, so `last_errors` matches a plain run. Both
modes reproduce the plain run's output exactly. `LoomWorld3D` has the same two options
and passes them to every cell component; its time-sliced scheduler keeps each cell's
top level sequential, as `generate_async` does, so `threaded` applies to its synchronous
manual API and to nested subgraph and loop evaluations.

> **Warning: script Loggers and threaded mode.** Errors and warnings that do not go
> through a node's `setError` (a `push_error` from a `LoomData` helper such as
> `cloneStream` or `findStream`, a `push_warning`, or an engine error) are raised on the
> `WorkerThreadPool` thread that runs the node. Godot calls every registered script
> `Logger` (`OS.add_logger`) on the raising thread, so with `threaded` on, a Logger can be
> called from several threads at once. A Logger that is not thread-safe (one that appends
> to an Array or writes a file without a `Mutex`) can then corrupt memory and crash the
> process. The addon cannot make third-party Loggers thread-safe. To reduce the exposure,
> threaded mode runs the nodes known to log this way (`LoomNodeTraits.LOGGING_TEMPLATES`,
> or `meta_node["logs"] = true`) one at a time on the calling thread instead of in a
> concurrent batch, but any pure node can still print an unforeseen engine error from a
> worker. Keep `threaded` off, or make your Loggers thread-safe, when you register one.

A node script that should be threadable or cacheable must not write into an input
`Data` (duplicate it first), must not touch the scene tree, physics, rendering,
`ctx.owner`, `ctx.variables` or `ctx.runtime_params`, must guard any static cache with a
`Mutex`, and declares `"pure": true` in its `meta_node`. A new stock node also needs a
row in `LoomNodeTraits.TABLE`, and an entry in `SCENE_DEPENDENT_TEMPLATES` (`node.gd`)
if it reads the scene.

## Testing

The GdUnit4 suites live in `demo/tests` (GdUnit4 is vendored in
`demo/addons/gdUnit4`, which is not part of the package). From `demo/`:

```bash
godot --headless --path . --import                                              # once, and after adding scripts
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode -a res://tests
godot --headless --path . --script res://tests/headless_validation.gd           # every script compiles, every scene loads
godot --headless --path . -s res://tests/perf/executor_benchmark.gd             # benchmark script, not a test
godot --headless --path . -s res://tests/perf/node_benchmark.gd                 # per-node timings at 1k/10k/100k points
godot --headless --path . -s res://tests/perf/exact_fingerprint.gd              # exact output hashes of every golden graph
```

Set `FLOW_GOLDEN_TOLERANCE=noise` off the machine that recorded the baselines: a stream
that differs only by float noise within the stored budget then passes with a
`PLATFORM_NOISE` warning.

`tests/executor/conformance/` is the node conformance harness: it runs every registered
template with default settings on synthetic inputs and fails on input mutation,
non-determinism, a worker-thread result that differs from the main-thread one (threadable
templates) or a cache hit that differs from a fresh run (cacheable templates). A new node
is covered once it has its `LoomNodeTraits.TABLE` row; if its defaults only reach an error
path, add a row with working settings or fixtures to
`tests/executor/conformance/conformance_overrides.gd`. The per-template report:

```bash
godot --headless --path . -s res://tests/executor/conformance/tools/conformance_report.gd
```

`tests/world/` covers hierarchical generation (levels, cell math, partition invariance of
the world-aligned samplers, the scheduler with an injected clock and fake sources),
`tests/terrain/` the terrain adapters, and `tests/editor/` the editor through a headless
dock. What none of them can see (drawing, mouse, the inspector, undo, the 3D viewport) is
in [MANUAL_EDITOR_CHECK.md](MANUAL_EDITOR_CHECK.md).

The golden suite (`tests/golden`, see its [README](../demo/tests/golden/README.md)) and
the seed-zero suite (`tests/runtime/seed_zero_backcompat_test.gd`) must pass without
regenerating their baselines unless an output change is intended and listed in
[DEPRECATIONS.md](DEPRECATIONS.md). `tests/executor/executor_modes_golden_test.gd` checks
that threaded and cached runs reproduce the golden baseline, and
`tests/editor/editor_smoke_harness_test.gd` runs every golden graph through the editor
dock headless and compares it with the runtime.

CI (`.github/workflows/ci.yml`) builds the native library on a few platforms, imports
the demo, runs the headless validation and the whole suite on Godot 4.6 and 4.7 with the
Linux library, and runs the golden, node and accel suites again without any library. The
`gdunit_windows` job runs the golden and seed-zero suites on Windows, also without the
library.

## Native library and release package

The native library is optional; without it `LoomAccel` uses GDScript with the same
results. To build it for your machine:

```bash
git submodule update --init   # pulls godot-cpp
scons                          # template_debug build for this platform (works in the editor)
scons target=template_release  # export-template build
```

`scons` puts the library in `demo/addons/pcgodot/bin/` and runs
`tools/make_gdextension.py`, which writes `bin/pcgodot.gdextension` listing exactly the
libraries in that folder. A platform/architecture with only one build gets a key without
`debug`/`release`, so that build serves both kinds of export. The file's
`compatibility_minimum` is 4.6.

The **Release package** workflow (`.github/workflows/release_package.yml`, run from the
Actions tab) builds debug and release libraries for Linux, Windows and Android (x86_64
and arm64), macOS (universal) and Web (threads and no threads), assembles
`package/addons/pcgodot/` without the C++ sources, writes the `.gdextension`, and then
smoke-tests the package: it copies it into an empty project, imports it with Godot 4.6,
opens the editor with the plugin enabled, and runs `tools/package_smoke_test.gd` (a
graph through a `LoomGraphNode3D` and `LoomNodeIO.evaluate`, with the Linux library
required to load). Any `ERROR` line fails the job. The `pcgodot-<version>` artifact
(root `addons/`) is the file to upload to the Asset Store. Tick **Draft a GitHub release**
when you start the workflow to also get that zip on a draft release `v<version>`. A platform whose build fails
is left out with a warning; the Linux, Windows and macOS desktop libraries are required.
iOS has no library (the GDScript fallback runs there).

The same smoke test runs locally against any assembled package:

```bash
mkdir -p /tmp/smoke/addons && cp -R demo/addons/pcgodot /tmp/smoke/addons/ && rm -rf /tmp/smoke/addons/pcgodot/native
cp tools/package_smoke_test.gd /tmp/smoke/
printf 'config_version=5\n[application]\nconfig/name="smoke"\n[editor_plugins]\nenabled=PackedStringArray("res://addons/pcgodot/plugin.cfg")\n' > /tmp/smoke/project.godot
godot --headless --path /tmp/smoke --import
godot --headless --path /tmp/smoke --script res://package_smoke_test.gd   # prints "... PASSED"
```

## Wiki

The wiki's own pages are in `wiki/`; the guides in `docs/` become wiki pages too. The **Publish wiki** workflow
(`.github/workflows/publish_wiki.yml`) replaces the GitHub wiki with them on every push to `main` that changes a
page, so edit the files here and not the wiki. Check the links before you push:

```bash
python3 tools/wiki/build_wiki.py /tmp/wiki
```

The `wiki/Node*.md` pages are generated from the node scripts. After adding a node or changing a node's settings,
write them again and commit the result:

```bash
godot --headless --path demo --import
godot --headless --path demo -s ../tools/wiki/dump_nodes.gd -- /tmp/nodes.json
python3 tools/wiki/make_node_pages.py /tmp/nodes.json
```

## Project node directories

`LoomNodeRegistry` resolves a template `foo` to the first `<dir>/foo.gd` found in:

1. `res://addons/pcgodot/nodes` (stock; cannot be shadowed at run time),
2. the project setting `pcgodot/node_directories` (a `PackedStringArray` of
   `res://` directories, shown under **Project Settings → Pcgodot**; the plugin
   registers it with its empty default when enabled, so `project.godot` only changes
   once you add a directory),
3. directories added at runtime with `LoomNodeRegistry.register_node_directory()`.

The setting is re-read whenever it changes, so the add-node menu refreshes after an
edit in Project Settings, and exported games need no startup code. Node category,
colour and search terms come only from the node's `meta_node`; there are no
per-project tables in the addon. Project-specific code never goes into shared addon
files.

## Graph format versions and migrations

`LoomGraphResource.data` carries `"version"` (`LoomGraphMigrations.CURRENT_VERSION`,
currently `2`; data without the key counts as `1`). `LoomGraphMigrations.migrate(data)`
upgrades older data and is called in exactly these places:

| Where | What happens to the resource |
|---|---|
| `LoomNodeIO.loadFromResource` / `loadFromResourceWithProgress` (editor load, through `migrate_resource_for_editor`) | `resource.data` is replaced by the upgraded copy and the graph is marked dirty, so the next save writes the current version |
| `LoomCompiledGraph.compile` (every `LoomNodeIO` evaluation, including nested subgraphs and loops in the editor; once per change of `graph.data`) | nothing — the upgraded copy is kept on the compiled graph only |
| `LoomNodeIO.create_nodes_from_dict` / `create_nodes_from_dict_with_progress` (clipboard paste and editor load) | pasted JSON is upgraded before nodes are created |

`migrate()` returns the same dictionary when there is nothing to do, so current
graphs pay no copy. It also replaces templates listed in
`LoomNodeRegistry.template_aliases` (old name → new name) when the old script no
longer exists.

### How to add a migration

Do this whenever you rename or remove a settings property of a stock node, or change
what a stored value means.

1. Bump `CURRENT_VERSION` in `flow_graph_migrations.gd` (for example `2` → `3`).
2. Add an entry for the new version to `MIGRATIONS`, keyed by the node template's
   **current** name:

   ```gdscript
   static var MIGRATIONS : Dictionary = {
       2: {},
       3: {
           # rename a settings key; the value is kept
           "distance": { "in_nameA": "source_attribute" },
           # transform a value: called when the old key is present; mutate the
           # dictionary in place or return a replacement
           "grid": { "count": _split_grid_count },
           # "*" as the template applies to every node, "*" as the key always runs
           "*": { "legacy_debug": "debug_enabled" },
       },
   }

   static func _split_grid_count(settings: Dictionary) -> Dictionary:
       settings["x"] = settings["count"]
       settings["z"] = settings["count"]
       settings.erase("count")
       return settings
   ```

   A rename never overwrites a value already stored under the new key. Migrations
   run in version order, so a graph saved at version 1 receives every step.
3. If a template was renamed, keep the old graphs loading by adding
   `"old_template": "new_template"` to `LoomNodeRegistry.STOCK_TEMPLATE_ALIASES`
   (projects add their own to `LoomNodeRegistry.template_aliases`).
4. Add a test next to `demo/tests/pcgodot/FlowGraphMigrationsTest.gd`: a
   dictionary at the previous version migrates and evaluates, and one at the new
   version is returned untouched.
5. List the change in [DEPRECATIONS.md](DEPRECATIONS.md).

Never edit `.tres` graphs by hand to "migrate" them; open and save them in the editor
(or run `LoomGraphMigrations.migrate` over `resource.data` in a tool script and save
with `ResourceSaver`).

Settings properties and enum members of stock nodes are append-only for the same
reasons as in project nodes ([CUSTOM_NODES.md](CUSTOM_NODES.md#keeping-saved-graphs-loading)).

## Open items

- Re-check the HTerrain and Terrain3D adapters (`terrain/`) on other plugin versions
  and on Linux and macOS (one Windows run against Terrain3D v1.0.2 and HTerrain 1.8.1
  passed; the suite uses fakes).
- The known gaps against Unreal PCG are listed in [ROADMAP.md](ROADMAP.md).
