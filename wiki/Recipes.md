# Recipes

Short node chains for common jobs. Settings not listed keep their defaults. Each node links to its settings through the
[node reference](Node-Reference.md).

For nodes that read the scene, add your ground, road or area to a Godot group (**Node → Groups**) and use that name in
`group_name`.

## Scatter on the ground in natural clumps

`Get Surface Data → Surface Sampler → Noise → Density Filter → Transform Points → Spawn Meshes`

| Node | Setting | Value |
|---|---|---|
| Get Surface Data | `group_name` | `ground` |
| Surface Sampler | `points_per_square_meter` | 0.3 |
| Noise | `noise_type` | Perlin |
| Noise | `in_scale` | 0.05; smaller makes larger clumps |
| Density Filter | `lower_bound` | 0.5; higher leaves fewer |
| Transform Points | `rotation_max` | (0, 360, 0) |
| Transform Points | `scale_min`, `scale_max` | (0.7, 0.7, 0.7), (1.3, 1.3, 1.3) |

Use Attribute Noise in place of Noise for an even, unclumped thinning.

## Fill the gaps with something else

Wire the **Outside Filter** output of Density Filter into a second chain. It carries the points the first one rejected:
trees on one output, grass on the other.

## Keep a road clear

`Get Spline Data` into **In B** of a `Difference`, with the scattered points in **In A**, just before the spawner.

| Node | Setting | Value |
|---|---|---|
| Get Spline Data | `group_name` | `road` |
| Get Spline Data | `tube_half_width` | half the road's width |

The height of the path matters: the tube is round, so a path far above the ground misses the points. Points count as
boxes, so wide trees keep more distance.

## Leave steep slopes empty

`Surface Sampler → Normal To Density → Density Filter`

With the defaults, density is 1 on flat ground and falls to 0 on a vertical face. A `lower_bound` of 0.7 keeps slopes up
to about 45 degrees.

## Stop objects overlapping

Add **Self Pruning** before the spawner. It compares the points' boxes, so set the box to the size of the object first
with **Bounds From Mesh** or **Bounds Modifier**.

## Fill the inside of a closed path

`Get Spline Data → Sample Spline`

| Node | Setting | Value |
|---|---|---|
| Sample Spline | `fill_curve` | on |
| Sample Spline | `fill_mode` | Poisson for a natural look, Grid for rows |
| Sample Spline | `uniform_interval` | distance between points |

The `distance` attribute holds each point's distance to the outline, so you can thin or shrink things near the edge.

## Posts and rails along a path

`Get Spline Data → Sample Spline → Spawn Meshes` for the posts, and the same Get Spline Data into `Spawn Spline Mesh` for
the rail. Set `uniform_interval` to the distance between posts.
[Tutorial 4](../docs/TUTORIALS.md#4-spline-fence) is this graph.

## A different height for each object

`Attribute Random → Math → Spawn Meshes`

| Node | Setting | Value |
|---|---|---|
| Attribute Random | `attribute_name` | `height` |
| Attribute Random | `min_value`, `max_value` | 2 and 8 |
| Math | `in_nameA`, `operation`, `in_nameB` | `height`, Multiply, `1.0` |
| Math | `out_name` | `size.y` |

## Pick from a weighted table

`Assets` into the **Attributes** input of `Match And Set`, with your points in **In**.

Each row of Assets is one choice, and its properties become attributes of the points that pick it: a mesh, a scale, a
name. Set `weight_attr` to the property that holds the weight. Then set `mesh_attribute` on Spawn Meshes to the property
that holds the mesh. For meshes alone, [mesh entries](Spawning-Content.md#several-meshes) are simpler.

## Plant only on one terrain layer

`Get Surface Data → Surface Sampler → Attribute Filter Range`, with `attribute_name` set to `layer_` plus the layer's
name and `min_value` to 0.5. See [Terrain](Spatial-Data-and-Terrain.md#terrain).

## Give each group its own treatment

Use a **Loop** with `iteration_mode` on Partitions and `partition_attribute` on the attribute that names the group. The
loop's graph gets one group at a time. See [Loops](Subgraphs-and-Loops.md#loops).

## A new layout for every play

```gdscript
func _ready() -> void:
	$LoomGraphNode3D.seed = randi_range(1, 1_000_000)
	$LoomGraphNode3D.regenerate()
```

Turn **Generate On Ready** off, or the graph runs twice. Avoid seed 0: it means "use each node's own seed".
