# Troubleshooting

Start with the node itself. An error shows on the node in the graph editor. Press `A` along the chain and find the first
node with no rows: the problem is there or just before it. In a game, read `last_errors` on the `LoomGraphNode3D`.

## Nothing appears

| Check | Why |
|---|---|
| Is there a spawner at the end? | Points alone are invisible. Press `D` to draw them |
| Is **Auto** on? | Otherwise press **Generate** |
| Is the node dimmed? | It is disabled. Press `E` |
| Does the first node output rows? | A node that reads the scene finds nothing if `group_name` does not match a group |
| Is `points_per_square_meter` high enough? | The default is 0.1, about one point per 10 m² |
| Does a filter remove everything? | Look at its other output |

## It looks wrong

**Lowering density removes nothing.** Spawners ignore density. Add a Density Filter before the spawner.

**Objects lie on their side.** Yaw is Y in Godot, not Z as in Unreal.

**A wall gets no points.** Surface Sampler looks straight down. Use Sample Mesh.

**A binding or a wire has no visible effect.** Something with a higher priority sets the value. See
[the order](Parameters-and-Overrides.md).

**An override does nothing.** Its key must be the node's name in the graph, not its title. The Output panel warns about
keys that match nothing.

**The editor and the game differ.** Check the generator's `seed`, `args` and `overrides`, and whether a script changes
them. If the graph reads the scene, make sure those nodes exist when it runs.

**Changing the seed does nothing.** Seed 0 uses each node's own seed. Any other value reseeds the graph. A graph with no
random nodes looks the same with every seed.

**Everything appears twice.** A script calls `generate()` while **Generate On Ready** is on, or `generate()` where
`regenerate()` is meant.

**The generated content is not saved with the scene.** That is the default. See
[Bake or generate](Generating-at-Run-Time.md#bake-or-generate).

## Error messages

| Message | Meaning |
|---|---|
| "In not connected", "Input 'In' is not connected" | The node needs that input |
| "needs an owner node; generate through a LoomGraphNode3D or pass owner to LoomNodeIO.evaluate" | A spawner or scene reader ran without a node in the scene |
| "Node template 'X' of node 'N' was not found" | The node's script is missing. Install the addon it came from, or list your folder in `pcgodot/node_directories` |
| "Graph X runs itself (…); recursive graphs are not supported" | A subgraph or loop leads back to the same graph |
| "Function 'x' can't be used in an expression" | Expression allows only maths, random, conversion and printing functions |
| "… is a user:// path; turn on the project setting …" | Loading resources from outside the project is off. See [project settings](Installation.md#project-settings) |
| "… unsupported data type …" | An older node got a Vector2, Vector4, Transform, Int64 or Double. Use Attribute Cast first |
| "No GDExtension library found for current OS and architecture" | Harmless. See [the native library](Installation.md#the-native-library) |

A node that would exceed a [limit](Installation.md#project-settings) reports the setting's name and creates nothing.

## In an exported game

**"Node template … was not found".** The folder was registered by an editor plugin, which does not run in a game. List it
in `pcgodot/node_directories`.

**A table or JSON file is missing.** Its path is only known at run time. See
[Exported games](Generating-at-Run-Time.md#exported-games).

## The editor

**The panel is missing.** Enable the plugin under **Project Settings → Plugins**, select a `LoomGraphNode3D` and click
**PCGODOT** at the bottom.

**A node says "Missing: name".** Its script cannot be found. Nothing is lost: its settings and wires are kept until the
script is back.

**Make Floating is greyed out.** Turn on multi-window mode in **Editor Settings → Interface → Multi Window**.

**The plugin does not load.** The folder must be exactly `res://addons/pcgodot/`, and Godot must be 4.6 or later.

## Questions

**Does it do 2D?** No. The generators are 3D nodes.

**Can I use it commercially?** Yes, under the Apache License 2.0.

**Will Unreal graphs import?** No. The [Unreal guide](../docs/COMING_FROM_UNREAL_PCG.md) maps each Unreal node to its
counterpart, so you can rebuild them.

**Are Godot Flow graphs compatible?** Saved graphs and scenes load unchanged. Scripts need the
[class renames](../docs/DEPRECATIONS.md#coming-from-godot-flow).

Still stuck? [Open an issue](https://github.com/Framedworld/GF-PCGODOT/issues) with your Godot version, the message and,
if you can, the graph: select its nodes, copy them and paste the text.
