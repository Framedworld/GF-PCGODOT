// Copyright 2026 Framedworld. Licensed under the Apache License, Version 2.0.
#include "loom_sort.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <numeric>

using namespace godot;

namespace {

template <typename Less>
PackedInt32Array stable_order(int64_t p_count, Less p_less) {
	PackedInt32Array order;
	order.resize(p_count);
	int32_t *slots = order.ptrw();
	std::iota(slots, slots + p_count, 0);
	std::stable_sort(slots, slots + p_count, p_less);
	return order;
}

} // namespace

void LoomSort::_bind_methods() {
	ClassDB::bind_static_method("LoomSort", D_METHOD("order_floats", "values"), &LoomSort::order_floats);
	ClassDB::bind_static_method("LoomSort", D_METHOD("order_ints", "values"), &LoomSort::order_ints);
	ClassDB::bind_static_method("LoomSort", D_METHOD("order_strings", "values"), &LoomSort::order_strings);
}

PackedInt32Array LoomSort::order_floats(const PackedFloat32Array &p_values) {
	const float *v = p_values.ptr();
	return stable_order(p_values.size(), [v](int32_t p_a, int32_t p_b) {
		// A number sorts before NaN; two NaN compare equal.
		if (std::isnan(v[p_a])) {
			return false;
		}
		return std::isnan(v[p_b]) || v[p_a] < v[p_b];
	});
}

PackedInt32Array LoomSort::order_ints(const PackedInt32Array &p_values) {
	const int32_t *v = p_values.ptr();
	return stable_order(p_values.size(), [v](int32_t p_a, int32_t p_b) {
		return v[p_a] < v[p_b];
	});
}

PackedInt32Array LoomSort::order_strings(const PackedStringArray &p_values) {
	const String *v = p_values.ptr();
	return stable_order(p_values.size(), [v](int32_t p_a, int32_t p_b) {
		return v[p_a] < v[p_b];
	});
}
