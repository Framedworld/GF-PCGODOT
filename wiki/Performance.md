# Performance

## Find the slow node

A node that took more than 0.1 ms shows its time in its lower right corner. From 10 ms, the time turns orange. The
status line at the bottom shows the whole graph.

Measure in an exported release build before you decide anything about the game. The editor also draws, inspects and
saves.

## Make the graph do less

- **Filter early.** Every node after a filter works on fewer points.
- **Cut shapes before sampling.** Subtract the road from the terrain, then sample. See
  [Spatial data and terrain](Spatial-Data-and-Terrain.md).
- **Avoid a loop over points** when a node can do the job on all points at once.
- **Prefer Spawn Meshes to Spawn Scenes** for anything repeated a lot.
- **Use the shared collision body** (`collision_bodies` on PerMultiMesh, the default). One body per instance adds two
  nodes per instance.
- **Bake** content that never changes. See [Bake or generate](Generating-at-Run-Time.md#bake-or-generate).

## Options on the generator

All are off by default. None of them changes the result.

| Option | What it does | Worth it when |
|---|---|---|
| `async_generation` | Spreads the work over frames | A hitch matters more than total time |
| `output_cache` | Reuses the output of nodes whose settings, seed and inputs did not change | You regenerate and only part of the graph changes |
| `threaded` | Runs independent branches on worker threads | The graph has separate, heavy branches |

`reuse_instances` on a spawner keeps its nodes between `generate()` calls. See
[Where content goes](Spawning-Content.md#where-content-goes).

### Threading

Only nodes that calculate can run on threads. Anything that reads or changes the scene stays on the main thread, and so
do graph variables. A graph of many small nodes does not get faster. The project's benchmark measured about 2.9 times on
four cores with heavy, independent branches.

**Do not combine `threaded` with a script Logger** (`OS.add_logger`) unless that Logger is thread-safe. Godot calls it on
the thread that raised the message, and an unsafe Logger can crash the game.

### Cache

The cache is shared by the whole game and holds up to 1024 entries (`LoomOutputCache.max_entries`). Call
`LoomOutputCache.clear()`:

- when you change level, to free the data it keeps alive;
- after you edit a Curve or Mesh in place, because the cache cannot see that change.

## Native library

The release zip includes a [native library](Installation.md#the-native-library) that speeds up distance queries, set
operations, self-pruning and sorting. A copy from a repository clone does not have it. Per-point work in other nodes is
GDScript either way.

For heavy maths on many points, a [Compute Kernel](../docs/COMPUTE_KERNEL.md) node runs your own shader on the GPU.
