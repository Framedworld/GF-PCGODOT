# Large worlds

`LoomWorld3D` runs one graph over a large area in square cells. It can generate everything at once, or only the cells
near the player and remove them again when the player leaves. It is the counterpart of Unreal's partitioned PCG
component.

![Trees and rocks streamed around a moving source](../docs/images/demo_hierarchical.jpg)

Open `demo/demos/demo_hierarchical.tscn` to see it work.

## Set it up

1. Add a **LoomWorld3D** at the origin, with no rotation or scale.
2. Set `world_bounds` to the area to cover.
3. Assign a `graph` that is built for cells (next section).
4. Choose a `generation_mode`.

| Mode | What happens |
|---|---|
| Manual | Nothing until you call a method or press **Generate All** in the Inspector |
| OnLoad | Every cell is generated over the first frames of the game |
| Runtime | Cells appear around generation sources and are removed behind them |

## Build the graph for cells

The **Grid Size** node marks where a graph becomes per cell. Everything downstream of it runs once per cell of its
`cell_size`. Nodes with no Grid Size upstream run once for the whole world.

A per-cell scatter looks like this:

`Grid Size → Get Execution Bounds → Surface Sampler (Bounding Shape) → Cull Points Outside Bounds → Spawn Meshes`

- **Get Execution Bounds** gives the current cell as a volume.
- Turn on `use_bounding_shape` on Surface Sampler and wire the cell into **Bounding Shape**. Wire Get Surface Data into
  **In**.
- **Cull Points Outside Bounds** makes sure that each point belongs to one cell only.

Use several Grid Size nodes for several scales, such as 64 m cells for trees and 16 m cells for grass. Larger cells run
first, and smaller cells can use their results.

Two details to know:

- Sizes are powers of two, and are read from the saved graph. Overrides and bindings do not change them.
- A Grid Size inside a subgraph has no effect. Put it in the top graph.

### Seams

For a scatter that lines up across cells, use a sampler that is aligned to the world:

| Aligned | Not aligned |
|---|---|
| Surface Sampler on a surface, by `points_per_square_meter` | Surface Sampler by count, or on points |
| Volume Sampler on a volume | Sample Points |
| To Point on the cell's bounds | |
| Grid Fill Bounds with `world_anchored` on | Grid Fill Bounds with it off |

## Follow the player

In Runtime mode, cells are generated around **generation sources**. Any of these is one:

- A `LoomGenerationSource` node. Add it as a child of the player. It has `enabled` and `radius_scale`.
- Any `Node3D` in the group `flow_generation_source`.
- A node listed in the world's `sources`.

Set how far each level reaches with `generation_radius`, a Dictionary from cell size to distance:

```gdscript
$LoomWorld3D.generation_radius = { 64: 200.0, 16: 60.0 }
```

A level that is not listed reaches one cell. Cells are removed once they are farther than the radius times
`cleanup_radius_multiplier` (1.1).

| Setting | Default | Effect |
|---|---|---|
| `frame_budget_ms` | 4 | Time spent per frame. One slow node can go over it |
| `max_concurrent_cells` | 2 | Cells in progress at the same time |
| `cell_pool_size` | 32 | Removed cells kept for reuse |

## From a script

```gdscript
var world: LoomWorld3D = $LoomWorld3D
world.cell_generated.connect(func(level, coord): print("cell ", coord, " of size ", level))
world.generate_bounds(AABB(Vector3(-64, -10, -64), Vector3(128, 20, 128)))
world.cleanup_all()
```

The [scripting API](../docs/API.md#loomworld3d) lists every method and signal.

## What it does not do

Cells are never saved with the scene, so this is not a World Partition. Nothing generates around the editor camera. A
small cell sees only the larger cell it lies in, so a rock near a large cell's edge can miss a tree just across it.
Frame times with heavy graphs have not been measured: profile yours.
