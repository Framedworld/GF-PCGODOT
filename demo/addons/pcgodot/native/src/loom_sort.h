// PCGODOT native acceleration: sort orders for attribute streams.
// Copyright 2026 Framedworld. Licensed under the Apache License, Version 2.0.
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace godot {

/// Each function returns the permutation that puts `values` in ascending
/// order. Equal values keep their original order; NaN floats go last.
class LoomSort : public Object {
	GDCLASS(LoomSort, Object)

public:
	static PackedInt32Array order_floats(const PackedFloat32Array &p_values);
	static PackedInt32Array order_ints(const PackedInt32Array &p_values);
	static PackedInt32Array order_strings(const PackedStringArray &p_values);

protected:
	static void _bind_methods();
};

} // namespace godot
