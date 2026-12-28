# Installation

## Requirements

- **Godot 4.6 or later**, standard or .NET build. The graph editor uses an editor API that first shipped in 4.6.
- No other addon. An optional native library speeds up some nodes; everything also runs without it.

## Install

1. Download PCGODOT from the [Godot Asset Store](https://store.godotengine.org/), or the release zip from
   [Releases](https://github.com/Framedworld/GF-PCGODOT/releases).
2. Unzip it into your project. The files must end up in `res://addons/pcgodot/`. The addon loads its own scripts
   from that path, so it does not work from another folder.
3. Open **Project → Project Settings → Plugins** and enable **PCGODOT**.

You can also copy `demo/addons/pcgodot/` from a clone of the repository. That copy has no native library.

Next: [build your first graph](First-Graph.md).

## Update

1. Read the [upgrade notes](../docs/DEPRECATIONS.md) for every version newer than yours.
2. Close the editor.
3. Replace the whole `res://addons/pcgodot/` folder.
4. Reopen the project.

Keep your own nodes and graphs outside the addon folder so that replacing it cannot delete them.

## The native library

The release zip includes a small native library in `addons/pcgodot/bin/`. It speeds up nearest-point queries, overlap
tests and sorting, which nodes such as Distance, Difference, Self Pruning, Relax and Sort use. Without it, the same
nodes run in GDScript and give the same results.

| Platform | Architectures |
|---|---|
| Windows | x86_64, arm64 |
| Linux | x86_64, arm64 |
| macOS | universal (x86_64 and arm64) |
| Android | arm64, x86_64 |
| Web | wasm32, with and without threads. Enable **Extensions Support** in the Web export preset |
| iOS | none; runs in GDScript |

On a platform with no library, Godot prints "No GDExtension library found" at each start. The message is harmless. To
remove it, delete `addons/pcgodot/bin/` and restart the editor, which turns the native library off for every platform
of the project.

To build the library yourself, see [Developing PCGODOT](../docs/DEVELOPMENT.md#native-library-and-release-package).

## Project settings

They are under **Project Settings → Pcgodot**. Turn on **Advanced Settings** to see them all.

| Setting | Default | What it does |
|---|---|---|
| `pcgodot/node_directories` | empty | Folders that hold [your own nodes](../docs/CUSTOM_NODES.md) |
| `pcgodot/quality_level` | Low | Level the Runtime Quality nodes use, unless the runtime parameter `quality` is set |
| `pcgodot/limits/max_points` | 10,000,000 | Most points one node may create; 0 means no limit |
| `pcgodot/limits/max_spawned_instances` | 1,000,000 | Most instances one spawner run may create; 0 means no limit |
| `pcgodot/limits/allow_user_resource_paths` | off | Lets nodes load resources from `user://` and absolute paths |

The limits protect a project from a graph that came from somewhere else. Leave the last one off unless you trust every
file the graph can reach: loading a resource can run a script embedded in it.
