# Core concepts

## A graph makes points and spends them

A graph usually does four things in order:

1. **Get or make points.** A sampler places them on a surface, along a spline, in a volume or on a grid.
2. **Change them.** Move, turn and scale them, and give them attributes.
3. **Filter them.** Drop the ones you do not want.
4. **Spawn.** Put a mesh or a scene on each point that is left.

A point is a position with data attached. Nothing exists in the scene until a spawner runs.

## Attributes

Every point carries named values, one column per name. The Data Inspector (`A`) shows them as a table. These names have
a meaning to the nodes:

| Attribute | Type | Meaning |
|---|---|---|
| `position` | Vector | Where the point is |
| `rotation` | Vector | Euler angles in degrees; Y is the turn on the ground |
| `rotation_quat` | Quaternion | Optional. Used instead of `rotation` when present |
| `size` | Vector | The point's scale, which spawners apply |
| `density` | Float | 0 to 1, how much the point should exist |
| `seed` | Int | The point's own random seed |
| `normal` | Vector | The surface direction, written by surface and mesh samplers |
| `bounds_min`, `bounds_max` | Vector | Optional. The box the point takes up, in its own space |
| `steepness` | Float | Optional. How hard the edge of that box is; 1 is hard |
| `color` | Color | Per-instance colour that Spawn Meshes reads |

You can add any others: `height`, `kind`, `room_id`. A name must not contain a dot, because a dot selects a component.

When a point has no bounds, its box is `size`, centred on the point.

### Attribute selectors

Wherever a setting asks for an attribute name, you can also write:

| Write | To mean |
|---|---|
| `position.x`, `color.r` | One component |
| `$Position`, `$Rotation`, `$Scale`, `$Density`, `$Seed`, `$Color` | Unreal's names; `$Scale` is `size` |
| `$BoundsMin`, `$BoundsMax`, `$Steepness`, `$Index` | The same, for bounds, steepness and the point's index |
| `@last` | The attribute the previous node wrote last |
| `@Source` | The node's input attribute, as an output name: overwrite it |
| `@data.name` | A value stored once for the whole data, not per point |
| `index`, `front`, `up`, `right` | The point's index, and directions worked out from its rotation |

The Math node can write to a component too. Writing to `size.y`, for example, makes each point taller.

### Types

Bool, Int, Int64, Float, Double, Vector2, Vector (three components), Vector4, Color, Quaternion, Transform, String, and
references to resources, meshes and nodes. [Attribute Cast](Nodes-Metadata.md#attribute-cast-attribute_cast) converts
between them. Some older nodes, such as Math and Sort, refuse Vector2, Vector4, Transform, Int64 and Double: cast
first.

## Density

Density says how much a point should exist. Samplers start it at 1. Noise, distance, slope and overlap nodes lower it,
and **Density Filter** then keeps the points in a range.

**Spawners place every point they get, whatever its density.** If you lower density and nothing disappears, add a
Density Filter before the spawner.

A point with no `density` counts as 1.

## Seeds: random, but repeatable

The same graph with the same seed always gives the same result.

- Each node has a `random_seed`.
- Samplers give each point its own `seed`, worked out from its position. Random nodes combine the two, so adding or
  removing points does not reshuffle the others.
- `LoomGraphNode3D.seed` reseeds the whole graph, subgraphs included. At 0, each node uses its own `random_seed`.

To get another layout, change the generator's `seed`. To change one step only, change that node's `random_seed`.
[Mutate Seed](Nodes-Metadata.md#mutate-seed-mutate_seed) gives points new seeds inside a graph.

## Data entries

A wire can carry several separate sets of points, called data entries (or bulks). Wire two nodes into one input and the
receiving node runs once for each. The Data Inspector pages through them. **Merge** joins them into one,
**Partition** splits one by an attribute's value, and **Loop** can run a graph once for each.

An entry can also carry **tags** and per-data attributes (`@data.name`). Filter Data By Tag, By Attribute, By Index and
By Type route whole entries.

An **attribute set** is an entry with no points, such as a row of a table. Load Data Table makes one per file, and Match
And Set copies its values onto points.

## Points and shapes

Splines, surfaces and volumes also travel on wires, as shapes. You can cut a road out of a terrain before any point
exists, then sample what is left. See [Spatial data and terrain](Spatial-Data-and-Terrain.md).

## What runs

Nodes run when something needs them. A spawner always runs; a node that leads to no spawner, output or inspected node is
skipped. A graph cannot contain itself, directly or through other graphs.
