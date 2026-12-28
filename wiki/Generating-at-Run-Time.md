# Generating at run time

A `LoomGraphNode3D` generates its graph once when the game starts. This page covers doing it yourself. The full list of
members is in the [scripting API](../docs/API.md#loomgraphnode3d).

## From a script

```gdscript
@onready var pcg: LoomGraphNode3D = $LoomGraphNode3D

func new_level(level_seed: int) -> void:
	pcg.seed = level_seed
	var outputs := pcg.regenerate({}, { "rows": 8 })
	if not pcg.last_errors.is_empty():
		push_warning(str(pcg.last_errors))
	if outputs.has("points"):
		print("Made %d points" % outputs["points"].size())
```

- `generate()` runs the graph and returns its outputs. It does not remove earlier output.
- `regenerate()` removes earlier output, then generates.
- `cleanup()` removes what this node spawned.
- The first argument holds graph inputs, the second runtime parameters. See
  [Parameters and overrides](Parameters-and-Overrides.md).

Turn **Generate On Ready** off if the script should decide when the first generation happens, and call `generate()`.

## Reading results

Outputs are `LoomData.Data` objects, by the name of the Output node:

```gdscript
var spots: LoomData.Data = outputs["spawn_points"]
for i in spots.size():
	var where: Vector3 = spots.value_at("position", i)
	var kind = spots.value_at("kind", i, "default")
```

`container("position")` returns the whole column as a packed array, which is faster for many points.

## Over several frames

```gdscript
pcg.generated.connect(_on_level_ready)
pcg.cleanup()
pcg.generate_async()
```

At most `frame_budget_ms` is spent per frame, 4 ms by default. A node is never interrupted, so one slow node can still
take longer. Set `async_generation` to do the same for the automatic generation at start.

`cancel_generation()`, `cleanup()` or a new generation stops an unfinished run, which then emits `generation_cancelled`
and not `generated`. Do not call `generate()` or `cleanup()` from the `_ready` of something the graph spawns: it is
refused with an error. Wait for `generated`.

## Without a node in the scene

```gdscript
var outputs := LoomNodeIO.evaluate(load("res://graphs/loot.tres"), { "tier": 2 }, 1234)
```

This suits graphs that calculate something. Spawners and nodes that read the scene need an owner: pass a `Node3D` as the
fifth argument. Errors are in `LoomNodeIO.last_errors`.

## Bake or generate

| | Generate at start | Bake into the scene |
|---|---|---|
| **Generate On Ready** | on (default) | off |
| What the scene file holds | The graph only | The graph and everything it spawned |
| Start of the game | Runs the graph | Loads nodes |
| Choose it when | Content varies, or the scene file should stay small | Content is fixed, or the graph is slow |

To bake, turn **Generate On Ready** off, let the graph run in the editor and save the scene. **Transient Output** keeps
spawned nodes out of the saved scene in every case.

## Exported games

Graphs and your own nodes work in exports without extra steps when:

- Your node folders are listed in the project setting `pcgodot/node_directories`.
- Table and JSON files are named in the settings of Load Data Table or Load PCG Data Asset. The addon adds those to the
  export. If a path is only known at run time, export the file yourself: import a `.csv` as **Keep File (exported as
  is)**, and add other files to the preset's **Filters to export non-resource files**.

## Quality levels

**Runtime Quality Branch** and **Runtime Quality Select** choose a path by quality, from Low (0) to Cinematic (4). Set
the level with the project setting `pcgodot/quality_level`, or per generation:

```gdscript
pcg.regenerate({}, { "quality": 2 })
```
