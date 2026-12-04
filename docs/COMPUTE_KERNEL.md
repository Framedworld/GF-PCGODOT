# Compute Kernel node

`compute_kernel` (title "Compute Kernel", category Utility) runs a GLSL compute shader
you supply over the incoming point streams, through a local `RenderingDevice`. It is
the equivalent of Unreal's *Custom HLSL* node: an explicit escape hatch, not a way to
run the whole graph on the GPU. One input "In", one output "Out". The demo
`demos/demo_compute_kernel.tscn` shows it.

## Settings

- **shader_mode** — `INLINE` or `FILE`.
- **shader_source** (INLINE) — multiline GLSL, passed to `RDShaderSource.source_compute`:
  it must start with `#version 450` and must **not** carry the `#[compute]` tag (that
  tag is only for `.glsl` shader files).
- **shader_file_path** (FILE) — path to a `.glsl` shader file (`RDShaderFile`); its
  compiled SPIR-V is used.
- **input_bindings** — `PackedStringArray`, each `"<stream_name>:<binding>"`
  (e.g. `"position:0"`, `"@last:0"`). The named stream is packed and bound at that
  set-0 binding.
- **output_bindings** — `PackedStringArray`, each `"<binding>:<stream_name>:<float|vec3>"`
  (e.g. `"1:result:float"`). After the dispatch the buffer is read back and registered
  as that stream.
- **bind_point_count** / **point_count_binding** — when enabled, a small std430 storage
  buffer holding `uint point_count` is bound, so the shader can stop past the last point.
- **local_size_x** — must match the shader's `layout(local_size_x = …)`. The node
  dispatches `ceil(point_count / local_size_x)` workgroups on X (1 on Y and Z).
- **vec3_packing** — `VEC4_PADDED` (default) or `VEC3_TIGHT`.

## Buffers and bindings

All buffers are **std430 storage buffers** in **set 0** at the binding indices you give.
Nothing is assigned automatically.

- Inputs are packed as 32-bit floats. Int streams are converted to float (read them as
  `float` in GLSL). Only Float, Int and Vector streams can be bound.
- Outputs are allocated zero-filled at `point_count * floats_per_point * 4` bytes, then
  read back.
- Run one invocation per point: use `gl_GlobalInvocationID.x` as the point index and
  return when it is `>= point_count` (the dispatch rounds up).

## vec3 packing

- **VEC4_PADDED (default)** — 4 floats per point `(x, y, z, 0.0)`, 16-byte stride. Read
  and write as `vec4` in GLSL and use `.xyz`. A std430 `vec3[]` array also has a 16-byte
  stride, so this is the safe default.
- **VEC3_TIGHT** — 3 floats per point, 12-byte stride. Only correct when the shader
  reads a flat `float[]` indexed by hand (`i*3+0..2`), never with a declared `vec3[]`.

`float` streams are always one float per point. Output vec3 buffers are unpacked with
the same stride.

## When something fails

On any failure the node reports an error and passes its input through unchanged, so
the rest of the graph still runs: no compute-capable GPU or driver (for example the
headless or Compatibility renderer), a shader compile error, a malformed binding
string, a missing or unsupported input stream, or a failing buffer or pipeline call.
An empty input passes through without an error. Every GPU resource the node creates
is freed after the run.
