# PCGODOT tutorials

Eight small scenes in `demo/tutorials/`, each built around one common feature
set. They use primitive meshes only, so they work on a fresh clone, and every
graph is split into numbered comment frames that say what each step does.

**How to use them.** Open the `demo/` project in Godot 4.6 or newer, open a
tutorial scene and select its `PCG` node (a `LoomGraphNode3D`). The **PCGODOT**
panel opens at the bottom with the graph. Then:

- press `D` on a node to draw its points in the 3D viewport;
- press `A` on a node to open its data in the Data Inspector;
- change a setting in the panel's sidebar and watch the scene regenerate;
- run the scene (`F6`) to see the same graph generate at runtime.

Work through them in order: each one adds a few nodes to what the previous
ones introduced.

| # | Scene | You learn | Nodes introduced |
|---|---|---|---|
| 1 | `01_first_scatter` | The source → modify → spawn shape of every graph | Grid, Transform Points, Spawn Meshes |
| 2 | `02_surface_scatter` | Scattering on a mesh and thinning by density | Get Surface Data, Surface Sampler, Attribute Noise, Density Filter |
| 3 | `03_attributes_and_filters` | Per-point attributes, splitting a stream, driving size from an attribute | Attribute Random, Filter, Math Op |
| 4 | `04_spline_fence` | Reading a `Path3D`, placing along it, bending a mesh along it | Scan Splines, Sample Spline, Spawn Spline Mesh |
| 5 | `05_exclusion_zones` | Clearing a strip around a road and removing overlaps | Self Pruning, Bounds Modifier, Difference |
| 6 | `06_subgraphs_and_parameters` | Reusing a graph with per-use parameter values | Subgraph, Input, Copy Points, setting bindings |
| 7 | `07_weighted_variety` | Weighted mesh variants and per-instance colour | Random Color, Spawn Meshes variants |
| 8 | `08_runtime_generation` | Regenerating from a script with a seed and runtime parameters | Output, `LoomGraphNode3D` API |

---

## 1. First scatter

![First scatter](images/tutorials/01_first_scatter.jpg)

**Grid → Transform Points → Spawn Meshes.** Grid makes an 8 × 8 block of
points. Transform Points moves each one by a random offset and turns it by a
random angle. Spawn Meshes places one crate per point (as a single
`MultiMeshInstance3D`).

Try: change `x` and `z` on Grid; set `scale_min` / `scale_max` on Transform
Points; change the node's `random_seed` to get a different layout.

## 2. Surface scatter

![Surface scatter](images/tutorials/02_surface_scatter.jpg)

**Get Surface Data → Surface Sampler → Attribute Noise → Density Filter →
Spawn Meshes.** The `Ground` mesh is in the group `ground`; Get Surface Data
reads it and Surface Sampler puts points on it. Attribute Noise gives every
point a random `density`, and Density Filter keeps the points above 0.55 for
trees. The filter's second output carries the rejected points; a second filter
keeps a few of those for rocks.

Try: raise `points_per_square_meter`; move `lower_bound` on the first Density
Filter; replace the ground with your own mesh and add it to the `ground` group.

## 3. Attributes and filters

![Attributes and filters](images/tutorials/03_attributes_and_filters.jpg)

**Attribute Random → Filter → Math Op.** Points carry named attributes.
Attribute Random adds a `height` value between 0 and 1. Filter sends points
with `height > 0.6` to its True output and the rest to False. On the True
branch, Math Op writes `height * 6` into `size.y`, so each tower's height
follows its attribute.

Try: press `A` on the Attribute Random node to see the `height` column; change
the Filter condition; write to `size.x` as well.

## 4. Spline fence

![Spline fence](images/tutorials/04_spline_fence.jpg)

**Scan Splines → Sample Spline → Spawn Meshes, plus Spawn Spline Mesh.** Scan
Splines finds `Path3D` nodes in the group `fence`. Sample Spline places a point
every 1.5 m for the posts. Spawn Spline Mesh takes the same path and bends a
box mesh along each segment for the rail.

Try: move the points of `FencePath` in the 3D viewport and regenerate; change
`uniform_interval`; add a second `Path3D` to the `fence` group.

## 5. Exclusion zones

![Exclusion zones](images/tutorials/05_exclusion_zones.jpg)

**Self Pruning, Bounds Modifier, Difference.** Trees start as a jittered grid;
Self Pruning drops the ones whose bounds overlap another tree. The road is a
`Path3D` sampled every metre, and Bounds Modifier gives each road point a 5 m
wide box. Difference then removes every tree point that touches one of those
boxes. The same road points place the paving slabs.

Try: change `bounds_min` / `bounds_max` on Bounds Modifier to widen or narrow
the cleared strip; move `RoadPath` and regenerate.

## 6. Subgraphs and parameters

![Subgraphs and parameters](images/tutorials/06_subgraphs_and_parameters.jpg)

**Subgraph, graph parameters, bindings.** `tutorials/graphs/crate_stack.tres`
is a graph with two parameters: `points` (the points to build on) and `layers`
(how many crates to stack). Inside it, Copy Points has its `num_copies` bound
to `layers` (Common Settings → `bindings`). The scene's graph uses that
subgraph twice, with `layers = 1` on the left and `layers = 4` on the right.

Try: double-click a Subgraph node to open it; change a `layers` override;
select several nodes in any graph and collapse them into a new subgraph.

## 7. Weighted variety

![Weighted variety](images/tutorials/07_weighted_variety.jpg)

**Random Color → Spawn Meshes with variants.** Random Color writes a `color`
attribute from a three-colour palette. Spawn Meshes holds three mesh variants
with weights 0.6 / 0.3 / 0.1, picks one per point, and tints each instance with
the point's `color`.

Try: change the weights; add a fourth variant; turn off `use_palette` on Random
Color to use hue and saturation ranges.

## 8. Runtime generation

![Runtime generation](images/tutorials/08_runtime_generation.jpg)

**Driving a graph from code.** Run the scene. `08_runtime_generation.gd` calls
`regenerate()` every two seconds with a new `seed` and a new `rows` runtime
parameter. Grid's `x` and `z` are bound to `rows`, so the block changes size,
and the script reads the point count back from the `points` Output node.

```gdscript
pcg.seed = _round                                 # a non-zero seed reseeds every node
pcg.regenerate({}, { "rows": 4 + _round % 6 })    # cleanup() + generate()
```

Try: connect to the `generated` signal in your own script; set
`async_generation = true` on the `PCG` node to spread the work over frames.

---

## Where next

- `demo/demos/` has the larger showcase scenes (the forest, the dungeon, the
  hierarchical world).
- [COMING_FROM_UNREAL_PCG.md](COMING_FROM_UNREAL_PCG.md) maps Unreal PCG nodes
  and concepts to PCGODOT.
- The [Node Library Reference](../demo/addons/pcgodot/doc/nodes_reference.md)
  lists every node.
