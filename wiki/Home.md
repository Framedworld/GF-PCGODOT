![PCGODOT](../docs/images/logo.svg)

**Procedural generation for Godot 4. You wire a graph; it builds the level.**

PCGODOT is an editor plugin for building 3D content as graphs of nodes and wires, modelled on Unreal Engine's PCG
framework. Add a `LoomGraphNode3D` to a scene, wire samplers, filters and spawners together, and the result appears
in the 3D viewport as you edit. The same graph runs in the shipped game.

![A city built step by step from one graph](../docs/images/city.gif)

It needs **Godot 4.6 or later**. This wiki describes version 2.1.0.

## Start here

| If you want to | Read |
|---|---|
| Install it and see something in the viewport | [Installation](Installation.md), then [Your first graph](First-Graph.md) |
| Learn by example | [Tutorials](../docs/TUTORIALS.md) and [Demo scenes](Demo-Scenes.md) |
| Move over from Unreal PCG | [Coming from Unreal PCG](../docs/COMING_FROM_UNREAL_PCG.md) |
| Move over from Godot Flow | [Upgrade notes](../docs/DEPRECATIONS.md#coming-from-godot-flow) |
| Look up a node or a setting | [Node reference](Node-Reference.md) |
| Fix something that does not work | [Troubleshooting](Troubleshooting.md) |

## Building graphs

- [The graph editor](Graph-Editor.md): the canvas, hotkeys, the Details panel, the Data Inspector and debug drawing.
- [Core concepts](Core-Concepts.md): points, attributes, density, seeds and what travels on a wire.
- [Parameters and overrides](Parameters-and-Overrides.md): one graph, many variations.
- [Subgraphs and loops](Subgraphs-and-Loops.md): reuse a graph, or run it once per point, group or chunk.
- [Spatial data and terrain](Spatial-Data-and-Terrain.md): combine splines, surfaces and volumes before sampling them.
- [Spawning content](Spawning-Content.md): meshes, scenes, collision, materials and per-instance data.
- [Recipes](Recipes.md): short node chains for common jobs.

## Using graphs in a game

- [Generating at run time](Generating-at-Run-Time.md): seeds, parameters, async generation, baking and exports.
- [Large worlds](Large-Worlds.md): `LoomWorld3D` and generation in grid cells around the player.
- [Performance](Performance.md): what costs time, and the threading and cache options.
- [Schematic integration](Schematic-Integration.md): drive a generator from visual scripting.

## Extending and contributing

- [Writing your own nodes](../docs/CUSTOM_NODES.md) and the [Compute Kernel node](../docs/COMPUTE_KERNEL.md).
- [Scripting API](../docs/API.md): the classes, members and signals that stay stable.
- [Developing PCGODOT](../docs/DEVELOPMENT.md): architecture, tests and the release package.
- [Known gaps](../docs/ROADMAP.md) against Unreal PCG.

PCGODOT is free under the Apache License 2.0. It is a fork and substantial expansion of
[Godot Flow](https://github.com/yabadabu/godot_flow) by Juan Abadia.
