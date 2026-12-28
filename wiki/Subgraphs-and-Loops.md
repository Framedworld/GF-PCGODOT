# Subgraphs and loops

## Subgraphs

A subgraph is a graph saved as a `.tres` file and used as a node in another graph. Use one when a group of nodes has a
name you can say out loud, such as "crate stack" or "street light row", or when you need it twice.

**To make one from nodes you have:** select them, right-click and choose **Collapse Selected to Subgraph**. The wires
that crossed the selection become its inputs and outputs.

**To use an existing graph:** add a **Subgraph** node and set its `graph`. Its parameters become inputs and its Output
nodes become outputs. Set an input that has no wire in `param_overrides`.

Double-click the node to open the graph. Select the `LoomGraphNode3D` again to come back.

A graph cannot contain itself. That fails with "Graph X runs itself (…); recursive graphs are not supported".

### Choosing the graph with data

Set `graph_attribute` and the node takes the graph from an attribute: a path to a `.tres` file or a graph resource. The
Subgraph node gains a Graph input for it. The node's own `graph` stays the default and decides the ports.

## Loops

A **Loop** node runs a graph once per iteration of its Stream input. `iteration_mode` says what one iteration is:

| Mode | One iteration is | `iteration_key` |
|---|---|---|
| Points | One point | The point's index |
| Entries | One data entry on the wire | The entry's index, or its `key_attribute` value |
| Partitions | All points with one value of `partition_attribute` | That value |
| Chunks | `chunk_size` points in a row | The chunk's index |

To set one up:

1. Make a graph with an input parameter named `item`, or set `item_input_name` to the name you use. It receives the
   points of the iteration.
2. Give it an Output node for the result.
3. Choose the graph in the Loop node and wire your points into **Stream**.

The results are merged into one data entry. Set `output_mode` to Collection to keep one entry per iteration.

### Knowing which iteration you are in

Each iteration gets the runtime parameters `iteration_index`, `iteration_count` and `iteration_key`. Read them with a
[binding](Parameters-and-Overrides.md#bindings), with **Get Loop Key**, or with **Get Loop Index** when its `source` is
LoopIteration.

### Passing a value along

Set `feedback_param_name` to the name of a graph parameter that is also an output. Each iteration then receives what the
one before it produced. A loop has one feedback value.

### Random choices in a loop

With a graph seed other than 0, each iteration gets its own seed, made from its key. With seed 0, the nodes in the loop
use their own `random_seed`, so choices that do not depend on the points repeat in every iteration.

## Do you need a loop?

Most nodes already work on every point at once, which is much faster. Use a loop when an iteration needs several nodes
working together on one group: a room, a building, a tree with its own branches.

The dungeon demo is built from nested subgraphs and loops: see [Demo scenes](Demo-Scenes.md).
