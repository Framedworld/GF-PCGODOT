# Spawning content

| Node | Creates | Use it for |
|---|---|---|
| [Spawn Meshes](Nodes-Spawner.md#spawn-meshes-spawn_meshes) | `MultiMeshInstance3D` nodes, one per kind of mesh | Trees, rocks, props: anything there is a lot of |
| [Spawn Scenes](Nodes-Spawner.md#spawn-scenes-spawn_scenes) | One instance of a scene per point | Things with scripts, lights or several parts |
| [Spawn Nodes](Nodes-Spawner.md#spawn-nodes-spawn_nodes) | One node of a class per point | Plain lights, markers, areas |
| [Spawn Spline Mesh](Nodes-Spawner.md#spawn-spline-mesh-spawn_spline_mesh) | A mesh bent along each segment | Rails, pipes, roads, walls |
| [Apply On Actor](Nodes-Spawner.md#apply-on-actor-apply_on_actor) | Nothing; writes values onto existing nodes | Changing nodes already in the scene |

Spawners use the point's `position`, `rotation` and `size`. They place every point they receive, so filter first.

## Several meshes

**Quick way:** fill `mesh_variants` and `mesh_variant_weights`, and turn on `randomize_mesh_variants`.

**Full control:** add entries to `mesh_entries`. As soon as the list has one, it replaces the settings above. Each
`LoomMeshSpawnEntry` has:

| Field | What it does |
|---|---|
| `mesh`, `entry_name`, `weight` | What to draw, its name for selection, and how often it is picked |
| `material_override`, `cast_shadow`, `render_layers`, `gi_mode` | Rendering |
| `visibility_range_begin`, `visibility_range_end`, and their margins and fade mode | Hide instances by distance |
| `custom_data_attributes` | Up to four numbers per instance for a shader's `INSTANCE_CUSTOM` |
| `collision_mode` | None, BoxFromBounds, Convex or Trimesh |
| `collision_bodies` | One shared body per MultiMesh (the default), or one body per instance |
| `collision_layer`, `collision_mask` | Physics layers |

`entry_selection` decides how a point picks its entry: at random by weight, by an index attribute, by a name attribute,
or in turn. A weighted pick depends on the point's seed, so a tree stays the same tree when others are added.

## Colour per instance

Write a `color` attribute, for example with **Random Color**. Spawn Meshes applies it as the instance colour while
`use_vertex_colors` is on. A material that uses vertex colour as albedo shows it.

## Values per spawned scene

`property_overrides` on Spawn Scenes and Spawn Nodes maps a point attribute to a property of the instance:

```gdscript
{
	"brightness": "Lamp/Light:light_energy",  # a property of a child node
	"lift": "position:y",                     # one component
}
```

Paths stay inside the spawned instance. For safety, a graph cannot write `script`, `owner`, `scene_file_path` or the
addon's own `flow_owner` meta.

## Where content goes

Spawned nodes become children of the `LoomGraphNode3D`. To put them elsewhere, set `spawn_parent_path`, or add
**Create Target Node** to make a named container and set `spawn_parent_attribute` to `@data.target`.

`cleanup()` removes exactly what this generator spawned, wherever it went. Two generators that share a parent never
delete each other's nodes.

If you regenerate often, turn on `reuse_instances`. The spawner then refills its nodes from the last `generate()` and
does not create new ones. `regenerate()` and `cleanup()` free everything, so they gain nothing from it.
